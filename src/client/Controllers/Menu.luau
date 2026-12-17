--!strict
-- The main menu (baked: StarterGui.Menu, tools/studio/bake_menu.luau). Shown until a match exists: picks the mode and
-- AI difficulty, then asks the server to start the match (Net.Match). A server with a match already running (Studio
-- SkipMenu, or someone else started it) just hides the menu. Two layouts: desktop (1280x720 design box) and compact
-- phone landscape (1000x380: mode tiles in a row, setup under them).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Net = require(ReplicatedStorage:WaitForChild("Shared").Net)
local MatchConfig = require(ReplicatedStorage.Shared.Config.Match)
local Fx = require(script.Parent.Parent.UI.Fx)
local CampaignMap = require(script.Parent.CampaignMap)

local Menu = {}

-- Modes that can start today; the rest show LOCKED until their phase lands (docs/NEXT_SLICES.md).
local PLAYABLE: { [string]: string } = {
	Skirmish = "One keep against the AI. Win by destroying their Keep.",
	Campaign = "Fight across the realm. Every first win unlocks a new unit.",
}
local COMING: { [string]: string } = {
	TwoVsTwo = "Two keeps a side. Bring a friend or an AI ally.",
	Custom = "Pick the arena, rules and starting gold.",
	Ranked = "Climb the ladder against other players.",
}
local MODES = { "Skirmish", "Campaign", "TwoVsTwo", "Custom", "Ranked" }
local SLATE, SELECTED = Color3.fromRGB(36, 42, 60), Color3.fromRGB(64, 74, 104)
local GOLD, GOLD_HI = Color3.fromRGB(255, 196, 64), Color3.fromRGB(255, 226, 140)

function Menu.start()
	local gui: any = Players.LocalPlayer:WaitForChild("PlayerGui"):WaitForChild("Menu", 10) -- baked: found by name, so untyped
	if not gui then
		warn("[Menu] StarterGui.Menu is not baked; the match will not start from a menu")
		return
	end
	if ReplicatedStorage:GetAttribute("Preview") then
		gui.Enabled = false -- previewing another screen (Controllers/Preview)
		return
	end
	local main = gui.Main.Content
	local setup = main.Setup
	local camera = Workspace.CurrentCamera :: Camera
	local config = MatchConfig.default()
	local starting = false

	-- Re-lays the baked desktop layout out for a short (phone landscape) screen and sizes the design box to the viewport.
	local function fit()
		local view = camera.ViewportSize
		local compact = view.Y < 520
		local w, h = if compact then 1000 else 1280, if compact then 380 else 720
		main.Size = UDim2.fromOffset(w, h)
		main.Scale.Scale = math.clamp(math.min(view.X / w, view.Y / h), 0.4, 1.6)
		main.Tagline.Visible = not compact
		setup.Blurb.Visible = not compact
		setup.DiffLabel.Visible = not compact
		main.Title.Position = if compact then UDim2.fromOffset(24, 4) else UDim2.fromOffset(80, 70)
		main.Title.Size = if compact then UDim2.fromOffset(420, 50) else UDim2.fromOffset(700, 80)
		main.Title.TextSize = if compact then 42 else 76
		local modes = main.Modes
		modes.Position = if compact then UDim2.fromOffset(24, 60) else UDim2.fromOffset(80, 214)
		modes.Size = if compact then UDim2.fromOffset(952, 84) else UDim2.fromOffset(400, 430)
		modes.UIListLayout.FillDirection = if compact then Enum.FillDirection.Horizontal else Enum.FillDirection.Vertical
		for _, m in MODES do
			local b = modes[m]
			b.Size = if compact then UDim2.new(0.2, -8, 1, 0) else UDim2.new(1, 0, 0, 76)
			b.TextXAlignment = if compact then Enum.TextXAlignment.Center else Enum.TextXAlignment.Left
			b.TextSize = if compact then 22 else 28
			b.UIPadding.PaddingLeft = UDim.new(0, if compact then 0 else 24)
			local tag = b.Tag
			tag.AnchorPoint = if compact then Vector2.new(0.5, 1) else Vector2.new(1, 0.5)
			tag.Position = if compact then UDim2.new(0.5, 0, 1, -6) else UDim2.new(1, -16, 0.5, 0)
			tag.TextXAlignment = if compact then Enum.TextXAlignment.Center else Enum.TextXAlignment.Right
			tag.TextSize = if compact then 16 else 20
		end
		setup.Position = if compact then UDim2.fromOffset(24, 156) else UDim2.fromOffset(540, 214)
		setup.Size = if compact then UDim2.fromOffset(952, 208) else UDim2.fromOffset(660, 430)
		setup.Heading.Position = if compact then UDim2.fromOffset(20, 10) else UDim2.fromOffset(36, 28)
		setup.Heading.TextSize = if compact then 28 else 36
		setup.Diff.Position = if compact then UDim2.fromOffset(20, 52) else UDim2.fromOffset(36, 172)
		setup.Diff.Size = if compact then UDim2.fromOffset(560, 64) else UDim2.fromOffset(588, 64)
		setup.Fog.Position = if compact then UDim2.fromOffset(20, 130) else UDim2.fromOffset(36, 244)
		setup.Start.AnchorPoint = if compact then Vector2.new(1, 1) else Vector2.new(0.5, 1)
		setup.Start.Position = if compact then UDim2.new(1, -20, 1, -16) else UDim2.new(0.5, 0, 1, -32)
		setup.Start.Size = if compact then UDim2.fromOffset(340, 96) else UDim2.fromOffset(588, 84)
		setup.Status.AnchorPoint = if compact then Vector2.new(1, 0) else Vector2.new(0.5, 1)
		setup.Status.Position = if compact then UDim2.new(1, -20, 0, 12) else UDim2.new(0.5, 0, 1, -122)
		setup.Status.Size = if compact then UDim2.fromOffset(340, 26) else UDim2.fromOffset(588, 26)
	end
	fit()
	camera:GetPropertyChangedSignal("ViewportSize"):Connect(fit)

	Fx.wireAll(gui) -- hover lift + press squash on every baked button
	local pulse = TweenService:Create(setup.Start, TweenInfo.new(1.2, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { BackgroundColor3 = GOLD_HI })

	local paint: () -> ()

	function paint()
		for _, d in MatchConfig.Difficulties do
			local b = setup.Diff[d]
			local on = config.difficulty == d
			b.BackgroundColor3 = if on then SELECTED else SLATE
			b.Rim.Transparency = if on then 0 else 0.6
			b.Rim.Thickness = if on then 3 else 2
		end
		setup.Fog.Text = if config.fog then "FOG OF WAR: ON" else "FOG OF WAR: OFF"
		for _, mode in MODES do
			local b = main.Modes[mode]
			local on = mode == config.mode
			b.BackgroundColor3 = if on then SELECTED else SLATE
			b.Rim.Transparency = if on then 0 else 0.6
			b.Rim.Thickness = if on then 3 else 2
			b.Tag.Text = if PLAYABLE[mode] then "" else "SOON"
			b.TextTransparency = if PLAYABLE[mode] then 0 else 0.4
		end
		setup.Heading.Text = string.upper(config.mode)
		setup.Blurb.Text = PLAYABLE[config.mode] or COMING[config.mode] or ""
		local ready = PLAYABLE[config.mode] ~= nil
		setup.Diff.Visible, setup.DiffLabel.Visible, setup.Fog.Visible = true, main.Tagline.Visible, true
		if ready then
			setup.Start.BackgroundColor3 = GOLD
			pulse:Play()
		else
			pulse:Cancel()
			setup.Start.BackgroundColor3 = Color3.fromRGB(52, 58, 76)
		end
		setup.Start.TextColor3 = if ready then Color3.fromRGB(40, 28, 8) else Color3.fromRGB(160, 166, 180)
		if not starting then
			setup.Start.Text = if ready then "START BATTLE" else "COMING SOON"
		end
	end

	for _, mode in MODES do
		main.Modes[mode].Activated:Connect(function()
			if mode == "Campaign" then
				gui.Enabled = false -- the map takes the screen; Back returns here
				CampaignMap.open(function()
					gui.Enabled = true
				end)
				return
			end
			config.mode = mode
			setup.Status.Text = ""
			paint()
		end)
	end
	for _, d in MatchConfig.Difficulties do
		setup.Diff[d].Activated:Connect(function()
			config.difficulty = d
			paint()
		end)
	end
	setup.Fog.Activated:Connect(function()
		config.fog = not config.fog
		paint()
	end)
	setup.Start.Activated:Connect(function()
		if starting then
			return
		end
		if not PLAYABLE[config.mode] or config.mode == "Campaign" then
			setup.Status.Text = "That mode is coming soon."
			Fx.shake(setup.Start)
			return
		end
		starting = true
		setup.Start.Text = "STARTING..."
		local ok, started = pcall(function()
			return Net.Match:InvokeServer(config)
		end)
		if not ok or not started then
			starting = false
			setup.Start.Text = "START BATTLE"
			setup.Status.Text = "Could not start. Try again."
		end
	end)
	paint()

	-- The in-match HUD is baked enabled: keep it hidden behind the menu.
	local hud = gui.Parent:FindFirstChild("Hud")
	local hudGuard: any = nil
	if hud and hud:IsA("ScreenGui") then
		hud.Enabled = false
		hudGuard = hud:GetPropertyChangedSignal("Enabled"):Connect(function()
			if hud.Enabled then
				hud.Enabled = false -- another controller re-enabled it behind the menu
			end
		end)
	end

	-- Living backdrop: the camera drifts around the (already built) map while the menu is up; client-only.
	local t0 = os.clock()
	RunService:BindToRenderStep("MenuOrbit", Enum.RenderPriority.Camera.Value + 2, function()
		local a = (os.clock() - t0) * 0.06
		camera.CameraType = Enum.CameraType.Scriptable
		camera.CFrame = CFrame.lookAt(Vector3.new(math.cos(a) * 70, 34 + math.sin(a * 1.7) * 4, math.sin(a) * 40), Vector3.new(0, 4, 0))
	end)

	-- The match exists (we started it, someone else did, or Studio skipped the menu): get out of the way.
	ReplicatedStorage:WaitForChild("MatchState")
	RunService:UnbindFromRenderStep("MenuOrbit")
	if hudGuard then
		hudGuard:Disconnect()
	end
	if hud and hud:IsA("ScreenGui") then
		hud.Enabled = true
	end
	gui.Enabled = false
end

return Menu
