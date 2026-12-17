--!strict
-- Bakes the curated effect set ReplicatedStorage.Assets.Vfx.<Name> from the owner's pack in ServerStorage.VfxDump.
-- Run in Studio, Edit mode, in the command bar / execute_luau, then save the place. Nothing in VfxDump is changed.
-- docs/VFX_CATALOG.md says what each source is. src/client/Vfx/Fx.luau plays the result.
--
-- The pack is made for a 5 stud dummy, the game's units are ~1.8 studs, so every effect is scaled here (Size, Speed,
-- Acceleration and attachment offsets) and the emitters are set to Rate 0 with an EmitCount attribute, to be triggered
-- with :Emit. Auras keep their rate (they ride a unit) and are merged onto one attachment set per template.
-- Emitters with an (almost) white colour get attribute Tint = true, so Fx.play can recolour them (team colours).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local dump = ServerStorage:WaitForChild("VfxDump")

-- from: path inside VfxDump. k: size scale, sk: speed scale (default k), only: keep emitters whose name contains
-- one of these, counts: EmitCount per emitter name (else the source attribute, else a share of its rate).
type Spec = {
	name: string, from: { string }, k: number, sk: number?, only: { string }?, count: number?,
	counts: { [string]: number }?, aura: boolean?, rateK: number?, lifeK: number?,
	tint: boolean?, color: Color3?, spread: number?, speed: NumberRange?, -- tint: recolourable at runtime; color/spread/speed override the source (after scaling)
}
local SPECS: { Spec } = {
	{ name = "HitLight", from = { "HitFX", "HitFX" }, k = 0.22 },
	{ name = "HitHeavy", from = { "HitFX", "Hit wind" }, k = 0.22 },
	{ name = "HitCrit", from = { "HitFX", "blackflashimpact" }, k = 0.2 },
	{ name = "HitArrow", from = { "Explosions", "explosion (invis me)" }, k = 0.25, sk = 0.07, only = { "spark" }, count = 4 },
	{ name = "Dust", from = { "HitFX", "CraterDust" }, k = 0.25, count = 6 },
	{
		name = "Boom", from = { "Explosions", "Boom 1" }, k = 0.28, lifeK = 0.6,
		counts = { sparks = 8, smoke = 6, orange = 5, glow = 1, shockwave = 1, glare = 2 },
	},
	-- Blood and chips (V3 VFX 2): Blood-02 is a one-sprite droplet fountain, Blood-Punch-01 a 4x4 splat flipbook, Smoke-01 a grey puff
	-- flipbook. All Tint = true: Hits.luau recolours blood to ichor (Gravemark), chips to the structure's own colour.
	{ name = "BloodDrops", from = { "ParticleSamples", "Anime", "Blood-02" }, k = 1.6, sk = 0.4, lifeK = 0.45, count = 8, tint = true, spread = 55 },
	{ name = "BloodSplat", from = { "ParticleSamples", "Anime", "Blood-Punch-01" }, k = 0.45, count = 1, tint = true },
	{ name = "Smoke", from = { "ParticleSamples", "Anime", "Smoke-01" }, k = 0.4, lifeK = 1.4, count = 3, tint = true, speed = NumberRange.new(0.4, 1.2) },
	{
		name = "Chips", from = { "ParticleSamples", "Anime", "Blood-02" }, k = 1.6, sk = 0.5, lifeK = 0.4, count = 7, tint = true,
		spread = 80, color = Color3.fromRGB(150, 145, 135), speed = NumberRange.new(2.5, 6),
	},
	{ name = "AuraRage", from = { "ParticleSamples", "Auras", "Fire-Aura-01" }, k = 0.36, aura = true, rateK = 0.5 },
	{ name = "AuraHeal", from = { "ParticleSamples", "Auras", "RNG-Aura-03" }, k = 0.18, aura = true, rateK = 0.5 },
}

local function find(path: { string }): Instance
	local node: Instance = dump
	for _, step in path do
		node = node:FindFirstChild(step) :: Instance
		assert(node, "missing " .. table.concat(path, "/"))
	end
	return node
end

local function scaleSeq(seq: NumberSequence, k: number): NumberSequence
	local keys = {}
	for i, kp in seq.Keypoints do
		keys[i] = NumberSequenceKeypoint.new(kp.Time, kp.Value * k, kp.Envelope * k)
	end
	return NumberSequence.new(keys)
end

local function nearWhite(seq: ColorSequence): boolean
	for _, kp in seq.Keypoints do
		local _, s, v = kp.Value:ToHSV()
		if s > 0.15 or v < 0.7 then
			return false
		end
	end
	return true
end

local function newRoot(name: string): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = Vector3.one * 0.2
	p.Transparency = 1
	p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
	return p
end

local function wanted(spec: Spec, e: ParticleEmitter): boolean
	if not spec.only then
		return true
	end
	for _, s in spec.only do
		if e.Name:find(s) then
			return true
		end
	end
	return false
end

local function bake(spec: Spec): (Part, number)
	local src = find(spec.from)
	local root = newRoot(spec.name)
	local sk = spec.sk or spec.k
	local origin = Vector3.zero
	if spec.aura then
		local torso = src:FindFirstChild("Torso") :: BasePart
		origin = torso.Position
	elseif src:IsA("Model") then
		src = src:FindFirstChildWhichIsA("BasePart") :: Instance -- Boom N: one hidden part carries the attachment
	end
	local attachments: { [Instance]: Attachment } = {}
	local n = 0
	for _, e in src:GetDescendants() do
		if e:IsA("ParticleEmitter") and wanted(spec, e) then
			local holder = e.Parent :: Instance
			local at = attachments[holder]
			if not at then
				at = Instance.new("Attachment")
				at.Name = holder.Name
				if spec.aura then
					local world = if holder:IsA("Attachment") then holder.WorldPosition else (holder :: BasePart).Position
					at.Position = (world - origin) * spec.k
				elseif holder:IsA("Attachment") then
					at.Position = holder.Position * spec.k
				end
				at.Parent = root
				attachments[holder] = at
			end
			local c = e:Clone()
			local rate = e.Rate
			c.Size = scaleSeq(e.Size, spec.k)
			c.Speed = NumberRange.new(e.Speed.Min * sk, e.Speed.Max * sk)
			c.Acceleration = e.Acceleration * sk
			if spec.lifeK then
				c.Lifetime = NumberRange.new(e.Lifetime.Min * spec.lifeK, e.Lifetime.Max * spec.lifeK)
			end
			c.Enabled = false
			if spec.aura then
				c.Rate = rate * (spec.rateK or 1)
				c.LockedToPart = true
			else
				local count = (spec.counts and spec.counts[e.Name]) or spec.count or e:GetAttribute("EmitCount")
				c:SetAttribute("EmitCount", count or math.clamp(math.round(rate * 0.12), 1, 12))
				c.Rate = 0
			end
			if spec.color then
				c.Color = ColorSequence.new(spec.color)
			end
			if spec.spread then
				c.SpreadAngle = Vector2.new(spec.spread, spec.spread)
			end
			if spec.speed then
				c.Speed = spec.speed
			end
			c:SetAttribute("Tint", if spec.tint then true else (nearWhite(e.Color) or nil))
			c.Parent = at
			n += 1
		end
	end
	if spec.aura then
		root:SetAttribute("Aura", true)
	end
	return root, n
end

local assets = ReplicatedStorage:FindFirstChild("Assets") or Instance.new("Folder")
assets.Name = "Assets"
assets.Parent = ReplicatedStorage
local old = assets:FindFirstChild("Vfx")
if old then
	old:Destroy()
end
local folder = Instance.new("Folder")
folder.Name = "Vfx"
local report = {}
for _, spec in SPECS do
	local root, n = bake(spec)
	root.Parent = folder
	table.insert(report, `{spec.name}={n}`)
end
folder.Parent = assets
return "baked Assets.Vfx: " .. table.concat(report, " ")
