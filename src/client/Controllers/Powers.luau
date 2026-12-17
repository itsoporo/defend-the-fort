--!strict
-- Overseer powers on the client: the aiming ring, and the feedback for the "Power" event (warning
-- ring, impact effects, the Strike storm cloud and its bolts) plus a glow under rallied units. There is no power bar and no hotkey here any
-- more: the powers live in the Hud's Spell panel (C, then slot 1-3), which arms one through PowerMode;
-- the Input controller turns the click / tap into the Cast command. Contract: docs/CONTRACTS.md

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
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
local Overlays = require(script.Parent.Parent.Render.Overlays)

local C = Theme.Color
local rgb = Color3.fromRGB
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
type PowerEvent = {
	team: number, power: string, position: Vector3, radius: number, phase: string, delay: number?, targets: { number }?,
	id: number?, duration: number?, -- Strike: the storm's id and lifetime
}
-- The Strike storm: one client-only cloud per cast that glides to the latest reported position.
type Cloud = { part: Part, light: PointLight, emitter: ParticleEmitter, goal: Vector3, flash: number, expireAt: number, endAt: number? }
local CLOUD_HEIGHT = 14 -- studs above the ground
local CLOUD_FADE = 2.5 -- seconds the smoke takes to thin out after the storm ends
local SMOKE = "rbxasset://textures/particles/smoke_main.dds"
local SMOKE_GRAY = rgb(48, 50, 58)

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
	if data.power == "Rally" then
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

-- A short thin streak from the cloud to the victim, a flash and a small strike there.
local function bolt(from: Vector3, at: Vector3, faction: string)
	local tint = tintOf("Strike", faction)
	Flipbook.beam(from, at, tint, 0.12)
	if faction == "Gravemark" then -- Bone Hail: a shard splinters
		Flipbook.emit("dust_puff", at, { always = true, scale = 0.5, color = BONE })
		Flipbook.emit("impact_spark", at, { always = true, scale = 0.8, color = BONE })
	else -- Stormcall
		Flipbook.emit("lightning_strike", at, { always = true, scale = 0.3 })
		Flipbook.emit("impact_spark", at, { always = true, scale = 0.9, color = tint })
	end
end

local function newCloud(world: Folder, at: Vector3, tint: Color3, expireAt: number): Cloud
	local part = Instance.new("Part")
	part.Name = "StormCloud"
	part.Anchored, part.CanCollide, part.CanQuery, part.CanTouch, part.CastShadow = true, false, false, false, false
	part.Transparency = 1
	part.Size = Vector3.new(7, 1.5, 7)
	part.Position = Vector3.new(at.X, at.Y + CLOUD_HEIGHT, at.Z)
	local emitter = Instance.new("ParticleEmitter")
	emitter.Texture = SMOKE
	emitter.Color = ColorSequence.new(SMOKE_GRAY:Lerp(tint, 0.12))
	emitter.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 3), NumberSequenceKeypoint.new(1, 5) })
	emitter.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.2, 0.35), NumberSequenceKeypoint.new(1, 1) })
	emitter.Lifetime = NumberRange.new(1.4, 2.2)
	emitter.Rate = 16
	emitter.Speed = NumberRange.new(0.5, 1.5)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.RotSpeed = NumberRange.new(-25, 25)
	emitter.Rotation = NumberRange.new(0, 360)
	emitter.LightEmission = 0
	emitter.Parent = part
	local light = Instance.new("PointLight")
	light.Color, light.Range, light.Brightness = tint, 26, 0
	light.Parent = part
	part.Parent = world
	return { part = part, light = light, emitter = emitter, goal = part.Position, flash = 0, expireAt = expireAt }
end

-- Warning rings and impacts for every player (spectators too), and the glow under rallied units.
local function startFeedback(world: Folder)
	local warnings: { [string]: Ring } = {} -- one per "team/power", removed on impact
	local clouds: { [number]: Cloud } = {} -- Strike storms by their server id
	local function cloudFor(data: PowerEvent): Cloud?
		local id = data.id
		if not id then
			return nil
		end
		local cloud = clouds[id]
		if not cloud then
			cloud = newCloud(world, data.position, tintOf("Strike", factionOf(data.team)), os.clock() + (data.duration or 8) + CLOUD_FADE)
			clouds[id] = cloud
		end
		return cloud
	end
	RunService.RenderStepped:Connect(function(dt)
		local now, alpha = os.clock(), 1 - math.exp(-dt * 6)
		for id, cloud in clouds do
			local endAt = cloud.endAt
			if now > (endAt or cloud.expireAt) then -- expireAt: failsafe if End never arrives
				cloud.part:Destroy()
				clouds[id] = nil
				continue
			end
			cloud.part.Position = cloud.part.Position:Lerp(cloud.goal, alpha)
			cloud.flash = math.max(0, cloud.flash - dt * 5)
			local fade = if endAt then math.max(0, (endAt - now) / CLOUD_FADE) else 1
			cloud.light.Brightness = (0.5 + 0.5 * math.noise(now * 9, id) + cloud.flash * 5) * fade
		end
	end)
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
			cloudFor(data)
		elseif data.phase == "Storm" then
			local cloud = cloudFor(data)
			if cloud then
				cloud.goal = Vector3.new(data.position.X, data.position.Y + CLOUD_HEIGHT, data.position.Z)
			end
		elseif data.phase == "Bolt" then
			local cloud = cloudFor(data)
			if cloud then
				cloud.flash = 1
				bolt(cloud.part.Position - Vector3.yAxis * 1.5, data.position + Vector3.yAxis, factionOf(data.team))
			end
		elseif data.phase == "End" then
			local cloud = data.id and clouds[data.id]
			if cloud then
				cloud.emitter.Enabled = false
				cloud.endAt = os.clock() + CLOUD_FADE
			end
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
	while player:GetAttribute("Team") == nil do
		player:GetAttributeChangedSignal("Team"):Wait()
	end
	local teamId = player:GetAttribute("Team") :: number
	local world = Instance.new("Folder") -- holds cloned adornments only
	world.Name = "PowerFx"
	world.Parent = Workspace
	startFeedback(world)

	if teamId ~= 1 and teamId ~= 2 then
		return -- spectators cast nothing
	end
	local myFaction = factionOf(teamId)
	local matchState = ReplicatedStorage:WaitForChild("MatchState")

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
		if id and matchState:GetAttribute("Winner") ~= nil then
			PowerMode.set(nil)
		end
	end)
end

return Powers
