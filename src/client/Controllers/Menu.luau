--!strict
-- The main menu (baked: StarterGui.Menu, tools/studio/bake_menu.luau). Shown until a match exists: picks the mode and
-- AI difficulty, then asks the server to start the match (Net.Match). A server with a match already running (Studio
-- SkipMenu, or someone else started it) just hides the menu.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Net = require(ReplicatedStorage:WaitForChild("Shared").Net)
local MatchConfig = require(ReplicatedStorage.Shared.Config.Match)

local Menu = {}

-- Modes that can start today; the rest show SOON until their phase lands (docs/MASTER_PLAN.md).
local PLAYABLE: { [string]: string } = {
	Skirmish = "One keep against the AI. Win by destroying their Keep.",
}
local COMING: { [string]: string } = {
	TwoVsTwo = "Two keeps a side. Bring a friend or an AI ally.",
	Campaign = "Fight your way across the realm, unlock a unit with every win.",
	Custom = "Pick the arena, rules and starting gold.",
	Ranked = "Climb the ladder against other players.",
}
local SLATE, SELECTED = Color3.fromRGB(28, 32, 44), Color3.fromRGB(86, 62, 20)

function Menu.start()
	local gui: any = Players.LocalPlayer:WaitForChild("PlayerGui"):WaitForChild("Menu") -- baked: found by name, so untyped
	local main = gui.Main
	local setup = main.Setup
	local camera = Workspace.CurrentCamera :: Camera
	local MODES = { "Skirmish", "TwoVsTwo", "Campaign", "Custom", "Ranked" }
	local config = MatchConfig.default()
	local starting = false

	local function fit()
		local view = camera.ViewportSize
		local s = math.clamp(math.min(view.X / 1280, view.Y / 720), 0.4, 1.6)
		main.Scale.Scale = s
		main.Size = UDim2.fromScale(1 / s, 1 / s)
	end
	fit()
	camera:GetPropertyChangedSignal("ViewportSize"):Connect(fit)

	local function paint()
		for _, d in MatchConfig.Difficulties do
			local b = setup.Diff[d]
			local on = config.difficulty == d
			b.BackgroundColor3 = if on then SELECTED else SLATE
			b.Rim.Transparency = if on then 0 else 0.5
		end
		setup.Fog.Text = if config.fog then "FOG OF WAR: ON" else "FOG OF WAR: OFF"
		for _, mode in MODES do
			local b = main.Modes[mode]
			b.BackgroundColor3 = if mode == config.mode then SELECTED else SLATE
			b.Rim.Transparency = if mode == config.mode then 0 else 0.45
			b.Tag.Text = if PLAYABLE[mode] then "" else "SOON"
			b.TextTransparency = if PLAYABLE[mode] then 0 else 0.35
		end
		setup.Heading.Text = string.upper(config.mode)
		setup.Blurb.Text = PLAYABLE[config.mode] or COMING[config.mode] or ""
		setup.Start.TextTransparency = if PLAYABLE[config.mode] then 0 else 0.5
	end

	for _, mode in MODES do
		main.Modes[mode].Activated:Connect(function()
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
		if not PLAYABLE[config.mode] then
			setup.Status.Text = "That mode is not ready yet."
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

	-- The match exists (we started it, someone else did, or Studio skipped the menu): get out of the way.
	ReplicatedStorage:WaitForChild("MatchState")
	gui.Enabled = false
end

return Menu
