--!native
--!strict
-- Builds unit rigs: the six limbs cloned from the owner's R6 rig asset, coloured per unit type, plus
-- a hat and held items from UnitLooks.
-- One template Model per unit type, cloned per unit and pooled. Every part is anchored and inert;
-- the renderer moves them with BulkMoveTo.
--
-- Nothing about the body is hard-coded: limb sizes, joint pivots (hips, shoulders, neck) and the
-- gear scale (Rig.unit) are measured from the asset, so swapping or rescaling it just works.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Looks = require(script.Parent.UnitLooks)
local Animations = require(script.Parent.Animations)
local UnitDefs = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("Units")).Defs

local Rig = {}

-- World studs per "rig stud" (the unit UnitLooks is written in): torso height / 2. 0.365 for the
-- supplied rig; set for real when the body loads.
Rig.unit = 0.365

local MIN_THICK = 0.08 -- world studs; thinner than this flickers at overseer distance

local JOINT = { Torso = 1, Head = 2, RightArm = 3, LeftArm = 4, RightLeg = 5, LeftLeg = 6 }
local R6 = { "Torso", "Head", "Right Arm", "Left Arm", "Right Leg", "Left Leg" } -- asset names, JOINT order
local TORSO, HEAD = 1, 2

local AXES = { Vector3.xAxis, Vector3.yAxis, Vector3.zAxis }
local function comp(v: Vector3, i: number): number
	return if i == 1 then v.X elseif i == 2 then v.Y else v.Z
end

local function find(path: { string }): Instance?
	local inst: Instance? = ReplicatedStorage
	for _, step in path do
		inst = inst and inst:FindFirstChild(step)
	end
	return inst
end

local function inert(part: BasePart)
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
end

-- ---------------------------------------------------------------------------------------------
-- Body

-- Only used when the rig asset is missing: plain blocks in standard R6 x 0.365 layout.
local function plainRig(): Model
	local s = 0.365
	local model = Instance.new("Model")
	local spec: { [string]: { Vector3 } } = {
		Torso = { Vector3.new(2, 2, 1), Vector3.new(0, 3, 0) },
		Head = { Vector3.new(1.25, 1.25, 1.25), Vector3.new(0, 4.6, 0) },
		["Right Arm"] = { Vector3.new(1, 2, 1), Vector3.new(1.5, 3, 0) },
		["Left Arm"] = { Vector3.new(1, 2, 1), Vector3.new(-1.5, 3, 0) },
		["Right Leg"] = { Vector3.new(1, 2, 1), Vector3.new(0.5, 1, 0) },
		["Left Leg"] = { Vector3.new(1, 2, 1), Vector3.new(-0.5, 1, 0) },
	}
	for name, d in spec do
		local part = Instance.new("Part")
		part.Name = name
		part.Size = d[1] * s
		part.CFrame = CFrame.new(d[2] * s)
		part.Parent = model
	end
	return model
end

local function sixParts(model: Instance?): { BasePart }?
	local out = {}
	for j, name in R6 do
		local part = model and model:FindFirstChild(name)
		if not (part and part:IsA("BasePart")) then
			return nil
		end
		out[j] = part
	end
	return out
end

local bodyParts: { BasePart }? = nil -- stripped limb templates, JOINT order
local hip = Vector3.zero -- lean pivot (bottom of the torso), above the feet point
local PIVOT: { CFrame } = {} -- joint pivot relative to the hips (neck, shoulders, leg tops)
local CENTRE: { CFrame } = {} -- part centre relative to its pivot (torso: relative to the hips)

local function loadBody(): { BasePart }
	if bodyParts then
		return bodyParts
	end
	local src = find(Looks.RigPath)
	if not sixParts(src) then
		warn(`[UnitRenderer] rig asset ReplicatedStorage.{table.concat(Looks.RigPath, ".")} is missing or incomplete; using plain parts`)
		src = plainRig()
	end
	local found = sixParts(src) :: { BasePart }

	-- Everything is measured in the rig's own frame, with the origin on the ground under its root.
	local rootPart = (src :: Instance):FindFirstChild("HumanoidRootPart")
	local ref = if rootPart and rootPart:IsA("BasePart") then rootPart.CFrame else found[TORSO].CFrame
	local rest: { CFrame } = {}
	local feet = math.huge
	for j, part in found do
		rest[j] = ref:ToObjectSpace(part.CFrame)
		feet = math.min(feet, rest[j].Position.Y - part.Size.Y / 2)
	end
	local size: { Vector3 } = {}
	for j, part in found do
		rest[j] = CFrame.new(0, -feet, 0) * rest[j]
		size[j] = part.Size
	end

	Rig.unit = size[TORSO].Y / 2
	hip = rest[TORSO] * Vector3.new(0, -size[TORSO].Y / 2, 0)
	CENTRE[TORSO] = CFrame.new(hip):ToObjectSpace(rest[TORSO])
	for j = 2, 6 do
		local s = size[j]
		local up = if j == HEAD then -s.Y / 2 -- neck: bottom of the head
			elseif j <= JOINT.LeftArm then s.Y / 2 - s.X / 2 -- shoulder: half an arm-width below the top
			else s.Y / 2 -- hip joint: top of the leg
		local pivot = rest[j] * Vector3.new(0, up, 0)
		PIVOT[j] = CFrame.new(pivot - hip)
		CENTRE[j] = CFrame.new(pivot):ToObjectSpace(rest[j])
	end

	local parts: { BasePart } = {}
	for j, original in found do
		local part = original:Clone()
		for _, child in part:GetChildren() do -- keep meshes everywhere and the face on the head
			if not (child:IsA("DataModelMesh") or (j == HEAD and child:IsA("Decal"))) then
				child:Destroy()
			end
		end
		inert(part)
		part.Material = Enum.Material.SmoothPlastic
		for _, face in { "Top", "Bottom", "Left", "Right", "Front", "Back" } do -- studs-free
			(part :: any)[face .. "Surface"] = Enum.SurfaceType.Smooth
		end
		part.Transparency = 0
		part.CastShadow = j == TORSO and Looks.TorsoShadow
		parts[j] = part
	end
	bodyParts = parts
	return parts
end

-- ---------------------------------------------------------------------------------------------
-- Gear

local function newPart(piece: Looks.Piece, s: number?): BasePart
	local part = Instance.new(if piece.shape == "Wedge" then "WedgePart" else "Part") :: BasePart
	if piece.shape == "Ball" or piece.shape == "Cylinder" then
		(part :: Part).Shape = (Enum.PartType :: any)[piece.shape]
	end
	inert(part)
	part.Material = if piece.neon then Enum.Material.Neon else Enum.Material.SmoothPlastic
	part.Color = piece.color or Color3.new(1, 1, 1)
	part.Size = ((piece.size or Vector3.one) * Rig.unit * (s or 1)):Max(Vector3.one * MIN_THICK)
	return part
end

-- UnitLooks offsets are in rig studs: scale the position, keep the rotation. s = unit size (Config scale).
local function scaled(at: CFrame, s: number?): CFrame
	return CFrame.new(at.Position * Rig.unit * (s or 1)) * at.Rotation
end

-- Clones one of the owner's Studio models, scales it so its longest side is `fit` world studs and
-- works out how it sits in the hand. Returns { { part, offset } } (offset relative to the piece's
-- `at`), or nil when the model is missing.
local function loadAsset(name: string, fit: number): { { part: BasePart, offset: CFrame } }?
	local def = Looks.Assets[name]
	local src = find(def.path)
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
	local lo: Vector3, hi: Vector3 = Vector3.one * math.huge, Vector3.one * -math.huge
	local big, bigVol = handle, 0
	for _, p in parts do
		local cf = base:ToObjectSpace(p.CFrame)
		local h = p.Size / 2
		local e = cf.XVector:Abs() * h.X + cf.YVector:Abs() * h.Y + cf.ZVector:Abs() * h.Z
		lo, hi = lo:Min(cf.Position - e) :: Vector3, hi:Max(cf.Position + e) :: Vector3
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
		p.Size = p.Size:Max(Vector3.one * MIN_THICK) -- a full-size spear shaft is a hair at this scale
		out[n] = { part = p, offset = frame:ToObjectSpace(p.CFrame) }
	end
	return out
end

-- ---------------------------------------------------------------------------------------------
-- Templates and pooling

-- One per unit type: the model every rig of it is cloned from, and how each of its parts hangs off a
-- joint (joint[i] / rel[i], shared by all its rigs). scale = Config.Units scale; hip / pivot / centre
-- = the body's joints at that scale.
type Template = {
	model: Model, joint: { number }, rel: { CFrame | false }, count: number, carry: number, pool: { RigT },
	scale: number, hip: Vector3, pivot: { CFrame }, centre: { CFrame },
}
-- One drawn unit. The caller parents model.
export type RigT = { model: Model, parts: { BasePart }, tpl: Template, fade: number, carrying: boolean }

local templates: { [string]: Template } = {}

local function template(typeId: string): Template
	local cached = templates[typeId]
	if cached then
		return cached
	end
	local body = loadBody()
	local look: Looks.Look = Looks.Units[typeId] or Looks.Default
	local model = Instance.new("Model")
	model.Name = typeId
	-- Config.Units scale: a bigger body (the server sizes the unit's root part to match).
	local s = UnitDefs[typeId] and UnitDefs[typeId].scale or 1
	local function grow(cf: CFrame): CFrame
		return CFrame.new(cf.Position * s) * cf.Rotation
	end
	-- joint[i] / rel[i] describe part i and are shared by every rig of this type.
	local tpl: Template = { model = model, joint = {}, rel = {}, count = 0, carry = 0, pool = {},
		scale = s, hip = hip * s, pivot = table.create(6, CFrame.identity), centre = table.create(6, CFrame.identity) }
	for j = 1, 6 do
		tpl.pivot[j] = grow(PIVOT[j] or CFrame.identity)
		tpl.centre[j] = grow(CENTRE[j])
	end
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
		local at = scaled(piece.at, s)
		if piece.asset then
			local found = loadAsset(piece.asset, (piece.fit or 1) * Rig.unit * s)
			if found then
				for _, a in found do
					if piece.tint then
						a.part.Color = piece.tint
						local skin = a.part:FindFirstChildOfClass("SurfaceAppearance")
						if skin then
							skin.Color = piece.tint
						end
					end
					add(a.part, piece.on, at * a.offset)
				end
			else
				for _, f in piece.fallback or {} do
					addPiece(f)
				end
			end
			return
		end
		add(newPart(piece, s), piece.on, at)
	end

	-- BodyColors style: the limbs themselves carry the unit's identity.
	local c = look.colors
	for name, j in JOINT do
		local part = body[j]:Clone()
		part.Size *= s
		part.Color = if j == TORSO then c.torso elseif j == HEAD then c.head elseif j <= JOINT.LeftArm then c.arms else c.legs
		add(part, name, nil)
	end
	if look.hat then
		addPiece(look.hat)
	end
	for _, piece in look.held do
		addPiece(piece)
	end
	if look.carryAt then
		local crystal = newPart({ on = "LeftArm", at = look.carryAt, size = Looks.Carry.size }, s) -- no glow on the body
		crystal.Transparency = 1
		add(crystal, "LeftArm", scaled(look.carryAt, s))
		tpl.carry = tpl.count
	end
	return tpl
end

-- A rig is { model, parts, tpl, fade, carrying }. The caller parents rig.model.
function Rig.acquire(typeId: string): RigT
	local tpl = template(typeId)
	local pooled = table.remove(tpl.pool)
	if pooled then
		return pooled
	end
	local model = tpl.model:Clone()
	local parts: { BasePart } = {}
	for _, child in model:GetChildren() do
		parts[tonumber(child.Name) :: number] = child :: BasePart
	end
	return { model = model, parts = parts, tpl = tpl, fade = 0, carrying = false }
end

function Rig.setFade(rig: RigT, fade: number)
	rig.fade = fade
	local carry = rig.tpl.carry
	for i, part in rig.parts do
		part.Transparency = if i == carry and not rig.carrying then 1 else fade
	end
end

-- kind: "Gold" | "Mana" | nil. Shows the crystal chunk in the left hand.
function Rig.setCarry(rig: RigT, kind: string?)
	local crystal = rig.parts[rig.tpl.carry]
	if crystal then
		rig.carrying = kind ~= nil
		crystal.Transparency = if kind then rig.fade else 1
		crystal.Color = (Looks.Carry :: any)[kind] or Looks.Carry.Gold
	end
end

function Rig.release(rig: RigT)
	rig.model.Parent = nil
	Rig.setCarry(rig, nil)
	if rig.fade ~= 0 then
		Rig.setFade(rig, 0)
	end
	table.insert(rig.tpl.pool, rig)
end

local J: { CFrame } = table.create(6, CFrame.identity)
local angles = CFrame.Angles

-- Appends this rig's parts and their world CFrames to the two arrays that go to BulkMoveTo.
-- `feet` = the point on the ground under the unit, facing its look direction. Returns the new count.
function Rig.place(rig: RigT, feet: CFrame, p: Animations.Pose, parts: { BasePart }, cfs: { CFrame }, n: number): number
	local tpl = rig.tpl
	local u, hp, PV, CE = Rig.unit * tpl.scale, tpl.hip, tpl.pivot, tpl.centre
	local hips = feet * CFrame.new(hp.X, hp.Y + p.y * u, hp.Z - p.z * u)
	local body = hips * angles(p.lean, p.twist, 0)
	J[1] = body * CE[1]
	J[2] = body * PV[2] * angles(p.head, 0, 0) * CE[2]
	J[3] = body * PV[3] * angles(p.ra, 0, p.raz) * CE[3]
	J[4] = body * PV[4] * angles(p.la, 0, -p.laz) * CE[4]
	J[5] = hips * PV[5] * angles(p.rl, 0, 0) * CE[5]
	J[6] = hips * PV[6] * angles(p.ll, 0, 0) * CE[6]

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
