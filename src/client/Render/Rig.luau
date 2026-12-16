--!native
-- Builds the miniature blocky rigs from UnitLooks: one template Model per unit type, cloned per unit
-- and pooled. Every part is anchored and non-colliding; the renderer moves them with BulkMoveTo.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Looks = require(script.Parent.UnitLooks)
local Animations = require(script.Parent.Animations)

local Rig = {}

local JOINT = { Torso = 1, Head = 2, RightArm = 3, LeftArm = 4, RightLeg = 5, LeftLeg = 6 }

-- Body, in the root part's space (root centre = origin, feet at -1.5, faces -Z). 2.9 studs tall.
local BODY = {
	{ "Torso", Vector3.new(1.05, 1.1, 0.55) },
	{ "Head", Vector3.new(0.8, 0.8, 0.8) },
	{ "RightArm", Vector3.new(0.4, 1.05, 0.4) },
	{ "LeftArm", Vector3.new(0.4, 1.05, 0.4) },
	{ "RightLeg", Vector3.new(0.48, 1, 0.48) },
	{ "LeftLeg", Vector3.new(0.48, 1, 0.48) },
}
local HIP_Y = -0.5
local TORSO_C = CFrame.new(0, 0.55, 0) -- from the hips
local NECK, HEAD_C = CFrame.new(0, 1.1, 0), CFrame.new(0, 0.4, 0)
local R_SHOULDER, L_SHOULDER, ARM_C = CFrame.new(0.73, 1, 0), CFrame.new(-0.73, 1, 0), CFrame.new(0, -0.45, 0)
local R_HIP, L_HIP, LEG_C = CFrame.new(0.27, 0, 0), CFrame.new(-0.27, 0, 0), CFrame.new(0, -0.5, 0)

local AXES = { Vector3.xAxis, Vector3.yAxis, Vector3.zAxis }
local function comp(v: Vector3, i: number): number
	return if i == 1 then v.X elseif i == 2 then v.Y else v.Z
end

local function inert(part: BasePart)
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
end

local function newPart(piece: Looks.Piece): BasePart
	local part = Instance.new(if piece.shape == "Wedge" then "WedgePart" else "Part") :: BasePart
	if piece.shape == "Ball" or piece.shape == "Cylinder" then
		(part :: Part).Shape = (Enum.PartType :: any)[piece.shape]
	end
	inert(part)
	part.Material = if piece.neon then Enum.Material.Neon else Enum.Material.SmoothPlastic
	part.Color = piece.color or Looks.Body
	part.Size = piece.size or Vector3.one
	return part
end

-- Clones one of the owner's Studio models, scales it to `fit` and works out how it sits in the hand.
-- Returns { { part, offset } } with offset relative to the piece's `at`, or nil when it is missing.
local function loadAsset(name: string, fit: number): { { part: BasePart, offset: CFrame } }?
	local def = Looks.Assets[name]
	local src: Instance? = ReplicatedStorage
	for _, step in def.path do
		src = src and src:FindFirstChild(step)
	end
	if not (src and src:IsA("Model")) then
		return nil
	end

	local model = src:Clone()
	local parts: { BasePart } = {}
	local handle: BasePart? = nil
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			inert(d)
			table.insert(parts, d)
			if not handle or string.find(d.Name, "Handle") then
				handle = d
			end
		elseif d:IsA("JointInstance") or d:IsA("WeldConstraint") or d:IsA("Constraint") or d:IsA("LuaSourceContainer") then
			d:Destroy()
		end
	end
	if not handle then
		return nil
	end

	-- Bounding box in the handle's own axes (the axes the mesh was authored in).
	local base = handle.CFrame
	local lo, hi = Vector3.one * math.huge, Vector3.one * -math.huge
	local big, bigVol = handle, 0
	for _, p in parts do
		local cf = base:ToObjectSpace(p.CFrame)
		local h = p.Size / 2
		local e = cf.XVector:Abs() * h.X + cf.YVector:Abs() * h.Y + cf.ZVector:Abs() * h.Z
		lo, hi = lo:Min(cf.Position - e), hi:Max(cf.Position + e)
		if h.X * h.Y * h.Z > bigVol then
			big, bigVol = p, h.X * h.Y * h.Z
		end
	end
	local size, centre = hi - lo, (hi + lo) / 2
	local longest = math.max(size.X, size.Y, size.Z)
	local pick = if def.axis == "long" then longest else math.min(size.X, size.Y, size.Z)
	local i = 1
	for k = 1, 3 do
		if comp(size, k) == pick then
			i = k
		end
	end

	local x: Vector3, y: Vector3, z: Vector3, origin: Vector3
	if def.axis == "long" then -- tip = the end further from the handle; it becomes +Y
		local d = AXES[i] * (if comp(centre, i) < 0 then -1 else 1)
		y, x = d, AXES[i % 3 + 1]
		z = x:Cross(y)
		origin = centre + d * (longest * ((def.grip or 0.35) - 0.5))
	else -- front = the face on the far side of the handle; it becomes -Z
		local ref = if big == handle then centre else base:PointToObjectSpace(big.Position)
		local d = AXES[i] * (if comp(ref, i) < 0 then -1 else 1)
		local j, k = i % 3 + 1, (i + 1) % 3 + 1
		if comp(size, k) > comp(size, j) then
			j = k
		end
		z, y = -d, AXES[j]
		x = y:Cross(z)
		origin = centre + d * (comp(size, i) / 2)
	end

	local scale = fit / longest
	model:ScaleTo(model:GetScale() * scale)
	local frame = handle.CFrame * CFrame.fromMatrix(origin * scale, x, y, z)
	local out = {}
	for n, p in parts do
		out[n] = { part = p, offset = frame:ToObjectSpace(p.CFrame) }
	end
	return out
end

-- Prefab rigs: a Model in ReplicatedStorage.Assets.Models.Units named after the unit type, split
-- into child Models (head, torso, left/right arm, left/right leg, plus gear such as sword, shield,
-- bow, quiver). When present it replaces the code-built body and gear and is animated by the same
-- six joints. Attribute FrontYaw (degrees, default 180) turns it to face the root's -Z.
local HIPS = CFrame.new(0, HIP_Y, 0)
local REST = {
	Torso = HIPS * TORSO_C,
	Head = HIPS * NECK * HEAD_C,
	RightArm = HIPS * R_SHOULDER * ARM_C,
	LeftArm = HIPS * L_SHOULDER * ARM_C,
	RightLeg = HIPS * R_HIP * LEG_C,
	LeftLeg = HIPS * L_HIP * LEG_C,
}
local BODY_HEIGHT = 2.9

local function loadPrefab(typeId: string): { { part: BasePart, on: string, rel: CFrame } }?
	local src: Instance? = ReplicatedStorage
	for _, step in { "Assets", "Models", "Units", typeId } do
		src = src and src:FindFirstChild(step)
	end
	if not (src and src:IsA("Model")) then
		return nil
	end
	local model = src:Clone()

	-- Scale by the body (feet to top of head), not by a tall spear or plume.
	local function bodySpan(): (number, number)
		local lo, hi = math.huge, -math.huge
		for _, group in model:GetChildren() do
			local name = string.lower(group.Name)
			if group:IsA("Model") and (name == "head" or string.find(name, "leg")) then
				local cf, size = group:GetBoundingBox()
				lo, hi = math.min(lo, cf.Position.Y - size.Y / 2), math.max(hi, cf.Position.Y + size.Y / 2)
			end
		end
		if hi <= lo then
			local cf, size = model:GetBoundingBox()
			lo, hi = cf.Position.Y - size.Y / 2, cf.Position.Y + size.Y / 2
		end
		return lo, hi
	end
	local lo, hi = bodySpan()
	model:ScaleTo(model:GetScale() * BODY_HEIGHT / (hi - lo))
	lo, hi = bodySpan()
	local centre = model:GetBoundingBox().Position
	local yaw = math.rad((src:GetAttribute("FrontYaw") :: number?) or 180)
	local toRoot = CFrame.new(0, -1.5, 0) * CFrame.Angles(0, yaw, 0) * CFrame.new(-centre.X, -lo, -centre.Z)

	local out = {}
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			local group: Instance = d
			while group.Parent and group.Parent ~= model do
				group = group.Parent
			end
			local name = string.lower(group.Name)
			local cf = toRoot * d.CFrame
			local right = cf.Position.X > 0 -- the root faces -Z, so +X is the unit's right
			local on
			if name == "head" then
				on = "Head"
			elseif string.find(name, "arm") then
				on = if right then "RightArm" else "LeftArm"
			elseif string.find(name, "leg") then
				on = if right then "RightLeg" else "LeftLeg"
			elseif name == "torso" or name == "quiver" or name == "backpack" then
				on = "Torso"
			else -- held gear follows the nearer hand
				on = if right then "RightArm" else "LeftArm"
			end
			inert(d)
			table.insert(out, { part = d, on = on, rel = REST[on]:ToObjectSpace(cf) })
		end
	end
	return if #out > 0 then out else nil
end

local templates = {}

local function template(typeId: string)
	local tpl = templates[typeId]
	if tpl then
		return tpl
	end
	local look: Looks.Look = Looks.Units[typeId] or Looks.Default
	local model = Instance.new("Model")
	model.Name = typeId
	-- joint[i] / rel[i] describe part i and are shared by every rig of this type.
	tpl = { model = model, joint = {} :: { number }, rel = {} :: { CFrame | false }, count = 0, carry = 0, pool = {} }
	templates[typeId] = tpl

	local function add(part: BasePart, on: string, at: CFrame?)
		local j = JOINT[on]
		assert(j, `UnitLooks.{typeId}: unknown body part "{on}"`)
		tpl.count += 1
		tpl.joint[tpl.count] = j
		tpl.rel[tpl.count] = at or false
		part.Name = tostring(tpl.count)
		part.Parent = model
	end

	local function addPiece(piece: Looks.Piece)
		if piece.asset then
			local found = loadAsset(piece.asset, piece.fit or 1)
			if found then
				for _, a in found do
					if piece.tint then
						a.part.Color = piece.tint
						local skin = a.part:FindFirstChildOfClass("SurfaceAppearance")
						if skin then
							skin.Color = piece.tint
						end
					end
					add(a.part, piece.on, piece.at * a.offset)
				end
			else
				for _, f in piece.fallback or {} do
					addPiece(f)
				end
			end
			return
		end
		add(newPart(piece), piece.on, piece.at)
	end

	local prefab = loadPrefab(typeId)
	if prefab then
		for _, e in prefab do
			add(e.part, e.on, e.rel)
		end
	else
		for _, b in BODY do
			local part = newPart({ on = b[1], at = CFrame.identity, size = b[2] })
			part.CastShadow = b[1] == "Torso" and Looks.TorsoShadow
			add(part, b[1], nil)
		end
		for _, piece in look.gear do
			addPiece(piece)
		end
	end
	if look.carryAt then
		local crystal = newPart({ on = "Torso", at = look.carryAt, size = Looks.Carry.size, neon = true })
		crystal.Transparency = 1
		add(crystal, "Torso", look.carryAt)
		tpl.carry = tpl.count
	end
	return tpl
end

-- A rig is { model, parts, tpl, fade, carrying }. The caller parents rig.model.
function Rig.acquire(typeId: string)
	local tpl = template(typeId)
	local rig = table.remove(tpl.pool)
	if not rig then
		local model = tpl.model:Clone()
		local parts: { BasePart } = table.create(tpl.count)
		for _, child in model:GetChildren() do
			parts[tonumber(child.Name) :: number] = child :: BasePart
		end
		rig = { model = model, parts = parts, tpl = tpl, fade = 0, carrying = false }
	end
	return rig
end

function Rig.setFade(rig, fade: number)
	rig.fade = fade
	local carry = rig.tpl.carry
	for i, part in rig.parts do
		part.Transparency = if i == carry and not rig.carrying then 1 else fade
	end
end

-- kind: "Gold" | "Mana" | nil. Shows the glowing chunk on the back.
function Rig.setCarry(rig, kind: string?)
	local crystal = rig.parts[rig.tpl.carry]
	if crystal then
		rig.carrying = kind ~= nil
		crystal.Transparency = if kind then rig.fade else 1
		crystal.Color = (Looks.Carry :: any)[kind] or Looks.Carry.Gold
	end
end

function Rig.release(rig)
	rig.model.Parent = nil
	Rig.setCarry(rig, nil)
	if rig.fade ~= 0 then
		Rig.setFade(rig, 0)
	end
	table.insert(rig.tpl.pool, rig)
end

local J: { CFrame } = table.create(6, CFrame.identity)
local angles = CFrame.Angles

-- Appends this rig's parts and their world CFrames (root CFrame `base` + pose) to the two arrays
-- that go to BulkMoveTo. Returns the new count.
function Rig.place(rig, base: CFrame, p: Animations.Pose, parts: { BasePart }, cfs: { CFrame }, n: number): number
	local hips = base * CFrame.new(0, HIP_Y + p.y, -p.z)
	local body = hips * angles(p.lean, p.twist, 0)
	J[1] = body * TORSO_C
	J[2] = body * NECK * angles(p.head, 0, 0) * HEAD_C
	J[3] = body * R_SHOULDER * angles(p.ra, 0, p.raz) * ARM_C
	J[4] = body * L_SHOULDER * angles(p.la, 0, -p.laz) * ARM_C
	J[5] = hips * R_HIP * angles(p.rl, 0, 0) * LEG_C
	J[6] = hips * L_HIP * angles(p.ll, 0, 0) * LEG_C

	local tpl = rig.tpl
	local joint, rel = tpl.joint, tpl.rel
	for i, part in rig.parts do
		n += 1
		parts[n] = part
		local r = rel[i]
		cfs[n] = if r then J[joint[i]] * r else J[joint[i]]
	end
	return n
end

return Rig
