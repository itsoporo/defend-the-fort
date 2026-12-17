--!strict
-- Pooled one-shot and attached effects built from ReplicatedStorage.Assets.Vfx.<Name> (baked by
-- tools/studio/bake_vfx.luau from the owner's pack in ServerStorage.VfxDump, already scaled to ~1.8 stud units).
--
-- A template is an invisible anchored Part holding Attachments with ParticleEmitters (Rate 0). Emitter attributes:
--   EmitCount (default 10)  particles per play      EmitDelay (default 0)  seconds after play
--   Tint (bool)             recoloured by opts.color   Fixed (bool)  ignores opts.scale/count
-- Root attributes: Life (seconds until everything has faded; computed by the bake).
-- A template with attribute Aura = true holds emitters with Rate > 0 and is used with Fx.attach.
--
-- Everything is pooled and capped: at most MAX_EMITTERS emitters live, nothing beyond MAX_DIST studs from the camera
-- or off screen, no Instance creation after warm-up, one Heartbeat loop for all of it.

local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Flipbook = require(script.Parent.Flipbook)

local MAX_EMITTERS = 90 -- live emitters across all one-shots (extra plays are dropped)
local MAX_AURAS = 14 -- attached aura sets alive at once
local MAX_DIST = 150 -- studs from the camera
local PARKED = CFrame.new(0, -500, 0)
local SCALE_STEP = 0.25 -- runtime scale is rounded to this so Size sequences are rebuilt rarely

export type Opts = {
	scale: number?, -- size multiplier on top of the baked size
	count: number?, -- multiplier on EmitCount
	color: Color3?, -- tint for emitters flagged Tint
	always: boolean?, -- ignore the camera cull and the budget
}

type Em = {
	e: ParticleEmitter, count: number, delay: number, tint: boolean, fixed: boolean, rate: number,
	size: NumberSequence, speed: NumberRange, accel: Vector3, life: number,
}
type Entry = { part: Part, ems: { Em }, t0: number, fired: { boolean }, left: number, scale: number, life: number, name: string, opts: Opts? }
type AuraEntry = { atts: { Attachment }, ems: { ParticleEmitter }, on: BasePart? }

local Fx = {}

local templates: Instance? = nil
local host: Folder? = nil
local pools: { [string]: { Entry } } = {}
local auraPools: { [string]: { AuraEntry } } = {}
local live: { Entry } = {}
local liveEmitters = 0
local liveAuras = 0
local missing: { [string]: boolean } = {}
local started = false

local function template(name: string): Instance?
	if not templates then
		local assets = ReplicatedStorage:FindFirstChild("Assets")
		templates = assets and assets:FindFirstChild("Vfx")
	end
	local t = templates and templates:FindFirstChild(name)
	if not t and not missing[name] then
		missing[name] = true
		warn(`[Fx] Assets.Vfx.{name} is missing (run tools/studio/bake_vfx.luau)`)
	end
	return t
end

local function getHost(): Folder
	if not host then
		local h = Instance.new("Folder")
		h.Name = "FxPool"
		h.Parent = Workspace
		host = h
	end
	return host :: Folder
end

local function maxLife(e: ParticleEmitter): number
	return e.Lifetime.Max
end

local function build(name: string, src: Instance): Entry
	local part = src:Clone() :: Part
	part.Name = name
	part.Anchored, part.CanCollide, part.CanQuery, part.CanTouch, part.CastShadow = true, false, false, false, false
	part.CFrame = PARKED
	local ems: { Em } = {}
	local life = 0
	for _, d in part:GetDescendants() do
		if d:IsA("ParticleEmitter") then
			d.Enabled = false
			local delay = (d:GetAttribute("EmitDelay") :: number?) or 0
			table.insert(ems, {
				e = d, count = (d:GetAttribute("EmitCount") :: number?) or 10, delay = delay,
				tint = d:GetAttribute("Tint") == true, fixed = d:GetAttribute("Fixed") == true, rate = d.Rate,
				size = d.Size, speed = d.Speed, accel = d.Acceleration, life = maxLife(d),
			})
			d.Rate = 0
			life = math.max(life, delay + maxLife(d))
		end
	end
	part.Parent = getHost()
	return { part = part, ems = ems, t0 = 0, fired = table.create(#ems, true), left = 0, scale = 1, life = life, name = name, opts = nil }
end

local function scaled(seq: NumberSequence, k: number): NumberSequence
	local keys = table.create(#seq.Keypoints) :: { NumberSequenceKeypoint }
	for i, kp in seq.Keypoints do
		keys[i] = NumberSequenceKeypoint.new(kp.Time, kp.Value * k, kp.Envelope * k)
	end
	return NumberSequence.new(keys)
end

local function apply(entry: Entry, opts: Opts?)
	local k = math.max(SCALE_STEP, math.round(((opts and opts.scale) or 1) / SCALE_STEP) * SCALE_STEP)
	if k ~= entry.scale then
		entry.scale = k
		for _, em in entry.ems do
			if not em.fixed then
				em.e.Size = scaled(em.size, k)
				em.e.Speed = NumberRange.new(em.speed.Min * k, em.speed.Max * k)
				em.e.Acceleration = em.accel * k
			end
		end
	end
	local tint = opts and opts.color
	for _, em in entry.ems do
		if em.tint then
			em.e.Color = ColorSequence.new(tint or Color3.new(1, 1, 1))
		end
	end
end

local function fire(entry: Entry, i: number)
	local em = entry.ems[i]
	local mult = if em.fixed then 1 else ((entry.opts and entry.opts.count) or 1)
	em.e:Emit(math.max(1, math.round(em.count * mult)))
end

local function visible(pos: Vector3): boolean
	local cam = Workspace.CurrentCamera
	return cam ~= nil and (cam.CFrame.Position - pos).Magnitude <= MAX_DIST and Flipbook.visible(pos)
end

local function step()
	local now = os.clock()
	local i = 1
	while i <= #live do
		local entry = live[i]
		local t = now - entry.t0
		for j, done in entry.fired do
			if not done and t >= entry.ems[j].delay then
				entry.fired[j] = true
				fire(entry, j)
			end
		end
		if t >= entry.life + 0.1 then
			entry.part.CFrame = PARKED
			liveEmitters -= #entry.ems
			table.insert(pools[entry.name], entry)
			live[i] = live[#live]
			live[#live] = nil
		else
			i += 1
		end
	end
end

local function ensureStarted()
	if not started then
		started = true
		RunService.Heartbeat:Connect(step)
	end
end

local function positionOf(target: CFrame | BasePart | Vector3): CFrame
	if typeof(target) == "CFrame" then
		return target
	elseif typeof(target) == "Vector3" then
		return CFrame.new(target)
	end
	return (target :: BasePart).CFrame
end

-- Plays Assets.Vfx.<name> at a CFrame, Vector3 or the current CFrame of a part. Returns false when dropped.
function Fx.play(name: string, target: CFrame | BasePart | Vector3, opts: Opts?): boolean
	local cf = positionOf(target)
	local always = opts ~= nil and opts.always == true
	if not always and not visible(cf.Position) then
		return false
	end
	local pool = pools[name]
	if not pool then
		pool = {}
		pools[name] = pool
	end
	local entry = table.remove(pool)
	if not entry then
		local src = template(name)
		if not src or not src:IsA("BasePart") then
			return false
		end
		entry = build(name, src)
	end
	assert(entry)
	if not always and liveEmitters + #entry.ems > MAX_EMITTERS then
		table.insert(pool, entry) -- over budget: drop it
		return false
	end
	ensureStarted()
	entry.opts = opts
	apply(entry, opts)
	entry.part.CFrame = cf
	entry.t0 = os.clock()
	liveEmitters += #entry.ems
	for j, em in entry.ems do
		local now = em.delay <= 0
		entry.fired[j] = now
		if now then
			fire(entry, j)
		end
	end
	table.insert(live, entry)
	return true
end

-- True when a one-shot at this point would be drawn (on screen, in range): lets callers skip their own work.
function Fx.canPlay(position: Vector3): boolean
	return visible(position)
end

export type Aura = AuraEntry & { name: string }

-- Switches an aura template on for a part (it rides the part, no per-frame work). Returns nil over budget / out of range.
function Fx.attach(name: string, part: BasePart): Aura?
	if liveAuras >= MAX_AURAS or not visible(part.Position) then
		return nil
	end
	local pool = auraPools[name]
	if not pool then
		pool = {}
		auraPools[name] = pool
	end
	local entry = table.remove(pool)
	if not entry then
		local src = template(name)
		if not src then
			return nil
		end
		entry = { atts = {}, ems = {}, on = nil }
		for _, d in src:GetDescendants() do
			if d:IsA("Attachment") then
				local a = d:Clone()
				table.insert((entry :: AuraEntry).atts, a)
				for _, c in a:GetDescendants() do
					if c:IsA("ParticleEmitter") then
						c.Enabled = false
						table.insert((entry :: AuraEntry).ems, c)
					end
				end
			end
		end
	end
	local e = entry :: AuraEntry
	for _, a in e.atts do
		a.Parent = part
	end
	for _, em in e.ems do
		em.Enabled = true
	end
	e.on = part
	liveAuras += 1
	local aura = e :: any
	aura.name = name
	return aura :: Aura
end

function Fx.detach(aura: Aura)
	if not aura.on then
		return
	end
	aura.on = nil
	liveAuras -= 1
	for _, em in aura.ems do
		em.Enabled = false
	end
	for _, a in aura.atts do
		a.Parent = nil
	end
	table.insert(auraPools[aura.name], aura)
end

return Fx
