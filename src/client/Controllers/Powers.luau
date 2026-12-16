--!strict
-- Overseer powers on the client: the power bar (StarterGui.Powers, baked by tools/studio/bake_powers.luau),
-- hotkeys, the aiming ring, and the feedback for the "Power" event (warning ring, impact
-- effects) plus a glow under rallied units. Casting goes through PowerMode: the Input controller turns
-- the click / tap into the Cast command. Contract: docs/CONTRACTS.md

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config.Powers)
local Game = require(Shared.Config.Game)
local Net = require(Shared.Net)
local PowerMode = require(script.Parent.Parent.PowerMode)
local BuildMode = require(script.Parent.Parent.BuildMode)
local Camera = require(script.Parent.Parent.Input.Camera)
local Flipbook = require(script.Parent.Parent.Vfx.Flipbook)
local Theme = require(script.Parent.Parent.UI.Theme)
local Descriptions = require(script.Parent.Parent.UI.Descriptions)
local Overlays = require(script.Parent.Parent.Render.Overlays)

local C = Theme.Color
local rgb = Color3.fromRGB
local GAP = 8 -- px between the bar and the HUD below it
local RING_ROT = CFrame.Angles(math.pi / 2, 0, 0) -- cylinder adornment axis (Z) up
local BAND = 0.35 -- ring band thickness in studs at NEAR studs from the camera; thicker further away
local NEAR = 40
local ARCANE_SIZE = 14 -- Vfx/Manifest arcane_ring size; the drawn ring spans about 2x Size, so scale = radius / this
local BONE = rgb(232, 224, 196)
-- Per power and faction: the tint of rings and effects.
local TINT: { [string]: { [string]: Color3 } } = {
	Strike = { Oathbound = rgb(150, 205, 255), Gravemark = rgb(200, 236, 150) },
	Rally = { Oathbound = rgb(255, 204, 90), Gravemark = rgb(225, 60, 60) },
	Mend = { Oathbound = rgb(140, 245, 160), Gravemark = rgb(175, 120, 255) },
}

type Ring = { band: Overlays.DashRing, disc: CylinderHandleAdornment }
type Slot = {
	button: GuiButton,
	icon: ImageLabel,
	cooldown: Frame,
	cooldownLabel: TextLabel,
	reason: TextLabel,
	manaLabel: TextLabel,
	active: GuiObject,
}
type PowerEvent = { team: number, power: string, position: Vector3, radius: number, phase: string, delay: number?, targets: { number }? }

local Powers = {}

local function factionOf(team: number): string
	local def = Game.Teams[team]
	return if def then def.faction else "Oathbound"
end

local function tintOf(power: string, faction: string): Color3
	local row = TINT[power]
	return row and row[faction] or C.Title
end

local function child(parent: Instance, path: { string }): Instance
	local node = parent
	for _, name in path do
		node = node:WaitForChild(name)
	end
	return node
end

-- A flat solid band (cloned from Assets.Templates.Ring): the rally glow under a unit, and the fill disc.
local function newBand(parent: Instance, color: Color3): CylinderHandleAdornment
	local template = child(ReplicatedStorage, { "Assets", "Templates", "Ring" }) :: CylinderHandleAdornment
	local a = template:Clone()
	a.Adornee = Workspace.Terrain -- at the origin, so CFrame is a world CFrame
	a.AlwaysOnTop = false -- flat AlwaysOnTop adornments do not draw at all
	a.ZIndex = 0
	a.Height = 0.06
	a.Color3 = color
	a.Parent = parent
	return a
end

-- A power circle: a dashed edge (Render/Overlays, slowly turning) and a faint disc inside it.
local function newRing(parent: Instance, color: Color3): Ring
	local disc = newBand(parent, color)
	disc.InnerRadius = 0
	disc.Transparency = 0.75
	return { band = Overlays.dashRing(color, 1, { width = BAND, transparency = 0.05 }), disc = disc }
end

-- fill = disc radius as a share of the ring (the warning fills up). The band thickens with camera
-- distance so the edge stays readable from a high RTS view.
local function placeRing(ring: Ring, pos: Vector3, radius: number, fill: number?)
	local cf = CFrame.new(pos.X, 0.12, pos.Z) * RING_ROT
	local cam = Workspace.CurrentCamera
	local depth = if cam then (cam.CFrame.Position - pos).Magnitude else NEAR
	ring.disc.CFrame = cf
	Overlays.resizeDash(ring.band, radius)
	Overlays.placeDash(ring.band, pos, Overlays.scaleAt(depth))
	if fill then
		ring.disc.Radius = math.max(radius * fill, 0.05)
	end
end

local function destroyRing(ring: Ring)
	Overlays.freeDash(ring.band)
	ring.disc:Destroy()
end

local function impact(data: PowerEvent)
	local pos, faction = data.position, factionOf(data.team)
	local tint = tintOf(data.power, faction)
	local wave: Flipbook.Opts = { always = true, color = tint, scale = data.radius * 1.1 / ARCANE_SIZE }
	Flipbook.emit("arcane_ring", pos, wave)
	if data.power == "Strike" then
		if faction == "Gravemark" then -- Bone Hail: shards burst across the circle
			for i = 1, 7 do
				local a, r = math.random() * math.pi * 2, math.sqrt(math.random()) * data.radius * 0.8
				task.delay((i - 1) * 0.05, function()
					local at = pos + Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
					Flipbook.emit("dust_puff", at, { always = true, scale = 0.8, color = BONE })
					Flipbook.emit("impact_spark", at, { always = true, color = BONE })
				end)
			end
		else -- Stormcall
			Flipbook.emit("lightning_strike", pos, { always = true })
			Flipbook.emit("impact_spark", pos, { always = true, scale = 2.2, color = tint })
			Flipbook.emit("dust_puff", pos, { always = true, scale = 1.4 })
		end
	elseif data.power == "Rally" then
		Flipbook.emit("impact_spark", pos + Vector3.yAxis, { always = true, scale = 1.6, color = tint })
	elseif data.power == "Mend" then
		for round = 0, 1 do -- heal_motes runs 2 s; the heal lasts about 4
			task.delay(round * 2, function()
				Flipbook.emit("heal_motes", pos + Vector3.yAxis, { always = true, scale = 1.5, color = tint })
				local units = Workspace:FindFirstChild("Units")
				for i, id in data.targets or {} do
					local part = if units then units:FindFirstChild(tostring(id)) else nil
					if part and part:IsA("BasePart") and i <= 12 then
						Flipbook.emit("heal_motes", part.Position, { scale = 0.45, color = tint })
					end
				end
			end)
		end
	end
end

-- Warning rings and impacts for every player (spectators too), and the glow under rallied units.
local function startFeedback(world: Folder)
	local warnings: { [string]: Ring } = {} -- one per "team/power", removed on impact
	Net.Event.OnClientEvent:Connect(function(name: string, raw: any)
		if name ~= "Power" or typeof(raw) ~= "table" or typeof(raw.position) ~= "Vector3" or typeof(raw.radius) ~= "number" then
			return
		end
		local data = raw :: PowerEvent
		local key = `{data.team}/{data.power}`
		if data.phase == "Telegraph" then
			local delay = data.delay or 0.6
			local ring = newRing(world, tintOf(data.power, factionOf(data.team)))
			ring.disc.Transparency = 0.5
			placeRing(ring, data.position, data.radius, 0)
			-- the disc fills the circle as the strike comes due
			TweenService:Create(ring.disc, TweenInfo.new(delay, Enum.EasingStyle.Linear), { Radius = data.radius }):Play()
			warnings[key] = ring
			task.delay(delay + 0.3, destroyRing, ring) -- in case the impact never comes
		elseif data.phase == "Impact" then
			local ring = warnings[key]
			if ring then
				destroyRing(ring)
				warnings[key] = nil
			end
			impact(data)
		end
	end)

	-- Rallied units (attribute Buff = "Rally"): a pulsing ring at their feet, never on the rig itself.
	local glows: { [BasePart]: CylinderHandleAdornment } = {}
	local function drop(part: BasePart)
		local ring = glows[part]
		if ring then
			ring:Destroy()
			glows[part] = nil
		end
	end
	local function watch(inst: Instance)
		if not inst:IsA("BasePart") then
			return
		end
		local part = inst
		local function update()
			if part.Parent and part:GetAttribute("Buff") == "Rally" and part:GetAttribute("State") ~= "Dead" then
				if not glows[part] then
					local band = newBand(world, tintOf("Rally", factionOf((part:GetAttribute("Team") :: number?) or 1)))
					band.Radius, band.InnerRadius, band.Height = 1.15, 0.8, 0.05
					glows[part] = band
				end
			else
				drop(part)
			end
		end
		part:GetAttributeChangedSignal("Buff"):Connect(update)
		part:GetAttributeChangedSignal("State"):Connect(update)
		part.AncestryChanged:Connect(update)
		update()
	end
	local units = Workspace:WaitForChild("Units")
	units.ChildAdded:Connect(watch)
	for _, part in units:GetChildren() do
		watch(part)
	end
	RunService.RenderStepped:Connect(function()
		local pulse = 0.2 + 0.2 * math.sin(os.clock() * 6)
		for part, ring in glows do
			local p = part.Position
			ring.CFrame = CFrame.new(p.X, 0.1, p.Z) * RING_ROT
			ring.Transparency = pulse
		end
	end)
end

function Powers.start()
	local player = Players.LocalPlayer
	local playerGui = player:WaitForChild("PlayerGui")
	while player:GetAttribute("Team") == nil do
		player:GetAttributeChangedSignal("Team"):Wait()
	end
	local teamId = player:GetAttribute("Team") :: number
	local world = Instance.new("Folder") -- holds cloned adornments only
	world.Name = "PowerFx"
	world.Parent = Workspace
	startFeedback(world)

	if teamId ~= 1 and teamId ~= 2 then
		local baked = playerGui:FindFirstChild("Powers")
		if baked then
			baked:Destroy() -- spectators cast nothing
		end
		return
	end
	local myFaction = factionOf(teamId)
	local matchState = ReplicatedStorage:WaitForChild("MatchState")
	local team = matchState:WaitForChild("Team" .. teamId)

	---- The bar ----

	-- Roblox copies StarterGui.Powers into PlayerGui; take our own copy only if that never happens.
	local gui = playerGui:WaitForChild("Powers", 10)
	if not gui then
		local baked = StarterGui:FindFirstChild("Powers")
		if not baked then
			warn("[Powers] StarterGui.Powers is not baked; run tools/studio/bake_powers.luau")
			return
		end
		gui = baked:Clone()
		gui.Parent = playerGui
	end
	local root = child(gui :: Instance, { "Root" }) :: Frame
	local bar = child(root, { "Bar" }) :: ImageLabel
	local barScale = child(bar, { "Scale" }) :: UIScale
	local hint = child(root, { "Hint" }) :: ImageLabel
	local hintScale = child(hint, { "Scale" }) :: UIScale
	local hintLabel = child(hint, { "Label" }) :: TextLabel
	local tooltip = child(root, { "Tooltip" }) :: ImageLabel
	local tipIcon = child(tooltip, { "Top", "Icon" }) :: ImageLabel
	local tipHeader = child(tooltip, { "Top", "Header" }) :: TextLabel
	local tipMana = child(tooltip, { "Top", "ManaLabel" }) :: TextLabel
	local tipBody = child(tooltip, { "Body" }) :: TextLabel

	local slots: { [string]: Slot } = {}
	local tipOwner: GuiObject? = nil

	local function touch(): boolean
		return UserInputService.PreferredInput == Enum.PreferredInput.Touch
	end

	local function matchOver(): boolean
		return matchState:GetAttribute("Winner") ~= nil
	end

	-- Seconds until ready (0 = ready) and why it cannot be cast now, if it cannot.
	local function status(id: string): (number, string?)
		local left = math.max(0, ((team:GetAttribute("PowerReady_" .. id) :: number?) or 0) - Workspace:GetServerTimeNow())
		if left > 0 then
			return left, "RECHARGING"
		elseif ((team:GetAttribute("Mana") :: number?) or 0) < Config.Defs[id].mana then
			return 0, "NO MANA"
		end
		return 0, nil
	end

	-- Pinned to its slot: centred above it (below when there is no room), never at the pointer.
	local function placeTip()
		local owner = tipOwner
		if not owner then
			return
		end
		local size, screen = tooltip.AbsoluteSize, root.AbsoluteSize
		local at, own = owner.AbsolutePosition - root.AbsolutePosition, owner.AbsoluteSize
		local y = at.Y - size.Y - 10
		if y < 4 then
			y = at.Y + own.Y + 10
		end
		tooltip.Position = UDim2.fromOffset(
			math.clamp(at.X + (own.X - size.X) / 2, 4, math.max(4, screen.X - size.X - 4)),
			math.clamp(y, 4, math.max(4, screen.Y - size.Y - 4))
		)
	end

	local function showTip(id: string?)
		local slot = if id then slots[id] else nil
		tipOwner = if slot then slot.button else nil
		tooltip.Visible = slot ~= nil
		if not id or not slot then
			return
		end
		local entry = Descriptions.power(id, myFaction)
		tipIcon.Image, tipIcon.ImageRectOffset, tipIcon.ImageRectSize = slot.icon.Image, slot.icon.ImageRectOffset, slot.icon.ImageRectSize
		tipHeader.Text = string.upper(entry.title)
		tipMana.Text = tostring(Config.Defs[id].mana)
		local left, why = status(id)
		local note = if why == "NO MANA" then `\n<font color="#FF6E64">Not enough mana yet.</font>`
			elseif why then `\n<font color="#FF6E64">Ready in {math.ceil(left)} s.</font>`
			else ""
		tipBody.Text = entry.text .. note
		placeTip()
		task.defer(placeTip) -- again once the automatic height has settled
	end

	local function toggle(id: string)
		if PowerMode.current == id then
			PowerMode.set(nil) -- the same key or slot again cancels
			return
		end
		local _, why = status(id)
		if why then
			showTip(id) -- says why: recharging or no mana
			return
		end
		BuildMode.set(nil)
		if touch() then
			PowerMode.pointer = nil -- no hover on touch: the ring appears where the finger lands
		end
		PowerMode.set(id)
	end

	for _, id in Config.Order do
		local button = child(bar, { "Slots", id }) :: GuiButton
		local slot: Slot = {
			button = button,
			icon = child(button, { "Icon" }) :: ImageLabel,
			cooldown = child(button, { "Cooldown" }) :: Frame,
			cooldownLabel = child(button, { "CooldownLabel" }) :: TextLabel,
			reason = child(button, { "Reason" }) :: TextLabel,
			manaLabel = child(button, { "Cost", "ManaLabel" }) :: TextLabel,
			active = child(button, { "ActiveFrame" }) :: GuiObject,
		}
		slots[id] = slot
		local art = slot.icon:GetAttribute("Image_" .. myFaction) :: string?
		if art then -- baked per-faction icon replaces the shared one
			slot.icon.Image, slot.icon.ImageRectOffset, slot.icon.ImageRectSize = art, Vector2.zero, Vector2.zero
		end
		button.Activated:Connect(function()
			toggle(id)
		end)
		button.MouseEnter:Connect(function()
			if not touch() then
				showTip(id)
			end
		end)
		button.MouseLeave:Connect(function()
			if tipOwner == button then
				showTip(nil)
			end
		end)
	end

	-- Hotkeys from the defs (Q / E / T). Never while typing; `processed` is ignored like the HUD does.
	UserInputService.InputBegan:Connect(function(input: InputObject)
		if input.UserInputType ~= Enum.UserInputType.Keyboard or UserInputService:GetFocusedTextBox() then
			return
		end
		if UserInputService:IsKeyDown(Enum.KeyCode.F) then
			return -- F held: Q / E reshape the formation (Controllers/Input)
		end
		for _, id in Config.Order do
			if input.KeyCode.Name == Config.Defs[id].hotkey then
				toggle(id)
			end
		end
	end)

	-- Aiming: a ring under the pointer (the Input controller swaps the cursor). Building and aiming exclude each other.
	local aim = newRing(world, C.Title)
	Overlays.showDash(aim.band, false)
	aim.disc.Visible = false
	BuildMode.Changed:Connect(function(structure: string?)
		if structure then
			PowerMode.set(nil)
		end
	end)
	PowerMode.Changed:Connect(function(id: string?)
		if id then
			local def = Config.Defs[id]
			hintLabel.Text = if touch() then `{def.names[myFaction]}: tap the ground to cast \u{2014} tap the slot again to cancel`
				else `Click to cast \u{2014} Right-click / Esc / {def.hotkey} to cancel`
			Overlays.colorDash(aim.band, tintOf(id, myFaction))
			aim.disc.Color3 = tintOf(id, myFaction)
		end
	end)
	RunService.RenderStepped:Connect(function()
		local id, p = PowerMode.current, PowerMode.pointer
		local ground = if id and p then Camera.groundAt(p.X, p.Y) else nil
		if aim.disc.Visible ~= (ground ~= nil) then
			Overlays.showDash(aim.band, ground ~= nil)
			aim.disc.Visible = ground ~= nil
		end
		if id and ground then
			placeRing(aim, ground, Config.Defs[id].radius, 1)
		end
		if id and matchOver() then
			PowerMode.set(nil)
		end
	end)

	-- Centred above the HUD's bottom-centre cluster (stance / army / minimap) wherever the HUD puts
	-- it on this screen; scaled down on small screens and phones.
	local function layout()
		local cam = Workspace.CurrentCamera
		local view = if cam then cam.ViewportSize else Vector2.new(1920, 1080)
		local scale = if touch() or view.Y < 500 then 0.6 else math.clamp(view.Y / 1080, 0.7, 1)
		barScale.Scale, hintScale.Scale = scale, scale
		local origin, size = root.AbsolutePosition, root.AbsoluteSize
		local top = origin.Y + size.Y
		local span = Vector2.new(math.huge, -math.huge) -- min X, max X of the cluster
		local hud = playerGui:FindFirstChild("Hud")
		local main = hud and hud:FindFirstChild("MainFrame")
		for _, name in { "StanceBar", "ArmyBar", "Minimap" } do
			local f = main and main:FindFirstChild(name)
			if f and f:IsA("GuiObject") and f.Visible and f.AbsolutePosition.Y > origin.Y + size.Y / 2 then
				top = math.min(top, f.AbsolutePosition.Y)
				span = Vector2.new(math.min(span.X, f.AbsolutePosition.X), math.max(span.Y, f.AbsolutePosition.X + f.AbsoluteSize.X))
			end
		end
		local x = (if span.X < span.Y then (span.X + span.Y) / 2 else origin.X + size.X / 2) - origin.X
		local y = top - origin.Y - GAP
		bar.Position = UDim2.fromOffset(x, y)
		hint.Position = UDim2.fromOffset(x, y - bar.AbsoluteSize.Y - GAP)
	end

	while true do -- 10 Hz: cooldown wipes, affordability, layout
		for id, slot in slots do
			local left, why = status(id)
			local frac = math.clamp(left / Config.Defs[id].cooldown, 0, 1)
			slot.cooldown.Visible = left > 0
			slot.cooldown.Size = UDim2.new(1, -10, frac, -10 * frac) -- drains from the top
			slot.cooldown.BackgroundTransparency = 0.15 + 0.45 * (1 - frac) -- and fades as it comes back
			slot.cooldownLabel.Visible = left > 0
			slot.cooldownLabel.Text = tostring(math.ceil(left))
			slot.reason.Visible = why == "NO MANA"
			slot.manaLabel.TextColor3 = if why == "NO MANA" then C.Bad else C.Mana
			slot.icon.ImageColor3 = if why then rgb(110, 110, 118) else rgb(255, 255, 255)
			slot.active.Visible = PowerMode.current == id
		end
		hint.Visible = PowerMode.current ~= nil and not tooltip.Visible
		bar.Visible = not matchOver()
		layout()
		placeTip()
		task.wait(0.1)
	end
end

return Powers
