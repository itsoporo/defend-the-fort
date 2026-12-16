--!strict
-- Plays the generated flipbook sheets (tools/vfx/flipbooks.py) at world positions.
-- Everything is pooled, capped and culled to the camera view. While an effect's asset id in
-- Assets.luau is 0 it plays a fallback made of default particle textures / tweened neon Parts.

local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Assets = require(script.Parent.Assets) :: { [string]: number }
local Manifest = require(script.Parent.Manifest) :: { [string]: Def }

type Def = { fps: number, lifetime: number, size: number, additive: boolean, loop: boolean }
type Look = { texture: string, count: number, speed: number, life: number, size: number, color: Color3, emission: number, rise: number? }
type Entry = { attachment: Attachment, emitter: ParticleEmitter }
export type Opts = {
	scale: number?, -- size multiplier
	color: Color3?, -- tint
	always: boolean?, -- ignore the camera cull and the emitter cap (rare, important effects)
	transparency: number?, -- starting see-through, 0..1 (uploaded sheets only)
	life: number?, -- shorter than the sheet's lifetime cuts it early (uploaded sheets only)
}

local MAX_ACTIVE = 40 -- emitters alive at once; extra effects are dropped
local MAX_PARTS = 12 -- tweened neon parts alive at once

local SPARK = "rbxasset://textures/particles/sparkles_main.dds"
local SMOKE = "rbxasset://textures/particles/smoke_main.dds"
local FIRE = "rbxasset://textures/particles/fire_main.dds"

-- Looks used while the sheet is not uploaded.
local FALLBACK: { [string]: Look } = {
	impact_spark = { texture = SPARK, count = 5, speed = 9, life = 0.25, size = 0.9, color = Color3.fromRGB(255, 205, 80), emission = 1 },
	dust_puff = { texture = SMOKE, count = 5, speed = 3, life = 0.7, size = 2.2, color = Color3.fromRGB(196, 178, 146), emission = 0 },
	fire_burst = { texture = FIRE, count = 14, speed = 10, life = 0.7, size = 6, color = Color3.fromRGB(255, 140, 40), emission = 1 },
	lightning_strike = { texture = SPARK, count = 10, speed = 14, life = 0.35, size = 2, color = Color3.fromRGB(150, 200, 255), emission = 1 },
	heal_motes = { texture = SPARK, count = 6, speed = 2, life = 1.2, size = 0.8, color = Color3.fromRGB(110, 235, 130), emission = 1, rise = 4 },
	crystal_glint = { texture = SPARK, count = 2, speed = 1.5, life = 0.4, size = 0.8, color = Color3.fromRGB(220, 240, 255), emission = 1 },
	arrow_trail_wisp = { texture = SMOKE, count = 1, speed = 0, life = 0.3, size = 0.8, color = Color3.fromRGB(230, 235, 240), emission = 0 },
	-- arcane_ring: neon disc only, see emit()
}

local FLAT: { [string]: boolean } = { arcane_ring = true } -- lies on the ground instead of facing the camera
local FOOT: { [string]: number } = { lightning_strike = 0.43 } -- sheet's ground line sits this far (x size) below its centre
local VIOLET = Color3.fromRGB(170, 120, 255)
local PARKED = CFrame.new(0, -500, 0)

local Flipbook = {}

local host: Part? = nil
local free: { [string]: { Entry } } = {}
local active = 0
local freeParts: { Part } = {}
local activeParts = 0

local function plainPart(): Part
	local part = Instance.new("Part")
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.CFrame = PARKED
	return part
end

local function create(name: string, def: Def): Entry
	if not host then
		local h = plainPart()
		h.Name = "VfxHost"
		h.Transparency = 1
		h.Size = Vector3.one
		h.CFrame = CFrame.identity
		h.Parent = Workspace
		host = h
	end
	local attachment = Instance.new("Attachment")
	local emitter = Instance.new("ParticleEmitter")
	emitter.Enabled = false
	emitter.Rate = 0
	emitter.LightInfluence = 0
	emitter.Rotation = NumberRange.new(0)
	local id = Assets[name] or 0
	if id ~= 0 then
		emitter.Texture = `rbxassetid://{id}`
		emitter.FlipbookLayout = Enum.ParticleFlipbookLayout.Grid8x8
		emitter.FlipbookMode = if def.loop then Enum.ParticleFlipbookMode.Loop else Enum.ParticleFlipbookMode.OneShot
		emitter.FlipbookFramerate = NumberRange.new(def.fps)
		emitter.FlipbookStartRandom = false
		emitter.Lifetime = NumberRange.new(def.lifetime)
		emitter.LightEmission = if def.additive then 1 else 0
		emitter.Transparency = NumberSequence.new(0) -- the sheet does its own fade
		emitter.Speed = NumberRange.new(0)
		if FLAT[name] then
			-- a hair of upward velocity so VelocityPerpendicular lays the quad on the ground
			emitter.Orientation = Enum.ParticleOrientation.VelocityPerpendicular
			emitter.EmissionDirection = Enum.NormalId.Top
			emitter.Speed = NumberRange.new(0.01)
		elseif FOOT[name] then
			emitter.Orientation = Enum.ParticleOrientation.FacingCameraWorldUp
		end
	else
		local look = FALLBACK[name]
		emitter.Texture = look.texture
		emitter.Lifetime = NumberRange.new(look.life * 0.7, look.life)
		emitter.LightEmission = look.emission
		emitter.Speed = NumberRange.new(look.speed * 0.5, look.speed)
		emitter.SpreadAngle = Vector2.new(180, 180)
		emitter.Drag = 3
		emitter.Acceleration = Vector3.new(0, look.rise or 0, 0)
		emitter.Rotation = NumberRange.new(0, 360)
		emitter.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(0.6, 0.2),
			NumberSequenceKeypoint.new(1, 1),
		})
	end
	emitter.Parent = attachment
	attachment.Parent = host
	return { attachment = attachment, emitter = emitter }
end

-- True when a world position is on screen (with a 15% margin).
function Flipbook.visible(position: Vector3): boolean
	local camera = Workspace.CurrentCamera
	if not camera then
		return false
	end
	local p = camera:WorldToViewportPoint(position)
	local view = camera.ViewportSize
	local mx, my = view.X * 0.15, view.Y * 0.15
	return p.Z > 0 and p.X > -mx and p.X < view.X + mx and p.Y > -my and p.Y < view.Y + my
end

-- One pooled neon part tweened from one size to another while fading out.
local function flash(shape: Enum.PartType, cframe: CFrame, from: Vector3, to: Vector3, color: Color3, duration: number)
	if activeParts >= MAX_PARTS then
		return
	end
	activeParts += 1
	local part = table.remove(freeParts) or plainPart()
	part.Material = Enum.Material.Neon
	part.Shape = shape
	part.Color = color
	part.Size = from
	part.Transparency = 0.35
	part.CFrame = cframe
	part.Parent = Workspace
	local tween = TweenService:Create(part, TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Size = to, Transparency = 1 })
	tween:Play()
	task.delay(duration, function()
		tween:Destroy()
		part.Parent = nil
		activeParts -= 1
		table.insert(freeParts, part)
	end)
end

-- Flat neon disc on the ground growing to `radius` over `duration`. Used as the power warning.
function Flipbook.ring(position: Vector3, radius: number, duration: number, color: Color3?)
	local cframe = CFrame.new(position.X, position.Y + 0.15, position.Z) * CFrame.Angles(0, 0, math.pi / 2) -- cylinder axis is X
	flash(Enum.PartType.Cylinder, cframe, Vector3.new(0.1, radius * 0.5, radius * 0.5), Vector3.new(0.1, radius * 2, radius * 2), color or VIOLET, duration)
end

-- Thin neon streak from a to b that thins and fades over `duration` (heal links, drains).
function Flipbook.beam(a: Vector3, b: Vector3, color: Color3, duration: number)
	local length = (b - a).Magnitude
	if length < 0.1 or not (Flipbook.visible(a) or Flipbook.visible(b)) then
		return
	end
	flash(Enum.PartType.Block, CFrame.lookAt((a + b) / 2, b), Vector3.new(0.22, 0.22, length), Vector3.new(0.05, 0.05, length), color, duration)
end

function Flipbook.emit(name: string, position: Vector3, opts: Opts?)
	local def = Manifest[name]
	if not def then
		warn(`[Vfx] unknown effect "{name}"`)
		return
	end
	local always = opts ~= nil and opts.always == true
	if not always and (active >= MAX_ACTIVE or not Flipbook.visible(position)) then
		return
	end
	local scale = if opts and opts.scale then opts.scale else 1
	local size = def.size * scale
	local sheet = (Assets[name] or 0) ~= 0

	if not sheet then
		if name == "arcane_ring" then
			Flipbook.ring(position, size / 2, def.lifetime, if opts then opts.color else nil)
			return
		elseif name == "lightning_strike" then
			local bolt = Vector3.new(0.7 * scale, size, 0.7 * scale)
			flash(Enum.PartType.Block, CFrame.new(position + Vector3.new(0, size / 2, 0)), bolt, Vector3.new(0.05, size, 0.05), Color3.fromRGB(200, 230, 255), 0.35)
		end
	end

	local pool = free[name]
	if not pool then
		pool = {}
		free[name] = pool
	end
	local entry = table.remove(pool) or create(name, def)
	local emitter = entry.emitter
	local life = def.lifetime
	if sheet then
		entry.attachment.WorldPosition = position + Vector3.new(0, if FLAT[name] then 0.15 else size * (FOOT[name] or 0), 0)
		emitter.Size = NumberSequence.new(size)
		emitter.Color = ColorSequence.new(if opts and opts.color then opts.color else Color3.new(1, 1, 1))
		emitter.Transparency = NumberSequence.new(if opts and opts.transparency then opts.transparency else 0)
		emitter.Lifetime = NumberRange.new(if opts and opts.life then opts.life else def.lifetime)
		emitter:Emit(1)
	else
		local look = FALLBACK[name]
		local s = look.size * scale
		life = look.life
		entry.attachment.WorldPosition = position
		emitter.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, s * 0.5),
			NumberSequenceKeypoint.new(0.3, s),
			NumberSequenceKeypoint.new(1, s * 0.3),
		})
		emitter.Color = ColorSequence.new(if opts and opts.color then opts.color else look.color)
		emitter:Emit(look.count)
	end

	active += 1
	task.delay(life + 0.05, function()
		active -= 1
		table.insert(pool, entry)
	end)
end

return Flipbook
