--!nocheck
-- Builds the two hero Statue prefabs (ReplicatedStorage.Assets.Models.Structures.Statue1 / Statue2) as a real R6
-- character carved in stone: the six R6 parts (Head, Torso, Left/Right Arm, Left/Right Leg) plus HumanoidRootPart,
-- joined by the standard R6 Motor6Ds (Neck, shoulders, hips, RootJoint) and posed through their C0, at 2.2x scale, with
-- a spear, round shield, helmet and cape on a stepped plinth. Oathbound = pale marble, Gravemark = dark basalt.
-- Replaces the Blender mesh statues (kept in Assets.Models._Replaced as Statue<N>_blender).
-- Run in Edit mode: loadstring(game:GetService("HttpService"):GetAsync("http://127.0.0.1/tools/studio/bake_r6_statues.luau"))()
-- (or paste into execute_luau), then save the place.
--
-- Same prefab shape as the keeps: an invisible root Part (6 x H x 6, the entity part at runtime) with the visible
-- parts inside, authored in ground space (y = 0 at the plinth foot); the front is -Z, MapBuilder turns it to the enemy.
local Structures = game.ReplicatedStorage.Assets.Models.Structures
local Models = Structures.Parent

local S = 2.2 -- R6 character scale: 5 studs -> 11
local PLINTH = 1.2

local STYLE = {
	[1] = { -- Oathbound: pale marble, blue-stone inlay
		mat = Enum.Material.Marble, stone = Color3.fromRGB(212, 210, 202), trim = Color3.fromRGB(168, 166, 160),
		plinth = Color3.fromRGB(150, 150, 154), inlay = Color3.fromRGB(70, 104, 170),
	},
	[2] = { -- Gravemark: dark basalt, blood-red inlay
		mat = Enum.Material.Basalt, stone = Color3.fromRGB(70, 68, 76), trim = Color3.fromRGB(46, 44, 52),
		plinth = Color3.fromRGB(54, 52, 58), inlay = Color3.fromRGB(132, 36, 46),
	},
}

local function aabbTop(parts): number -- the body and plinth; the spear may stand proud of the selection box
	local top = 0
	for _, p in parts do
		if string.sub(p.Name, 1, 5) == "Spear" then
			continue
		end
		local r = p.CFrame.Rotation
		local h = (math.abs(r.RightVector.Y) * p.Size.X + math.abs(r.UpVector.Y) * p.Size.Y + math.abs(r.LookVector.Y) * p.Size.Z) / 2
		top = math.max(top, p.Position.Y + h)
	end
	return top
end

local function build(team: number): Part
	local st = STYLE[team]
	local root = Instance.new("Part")
	root.Name = "Statue" .. team
	root.Anchored, root.CanCollide, root.CanTouch, root.CanQuery, root.Transparency = true, false, false, true, 1
	local all = {}

	local function part(name: string, size: Vector3, cf: CFrame, color: Color3, mat: Enum.Material?, shape: Enum.PartType?): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.CFrame = cf
		p.Color = color
		p.Material = mat or st.mat
		p.Shape = shape or Enum.PartType.Block
		p.Anchored, p.CanCollide, p.CanTouch, p.CanQuery, p.CastShadow, p.Massless = true, false, false, false, true, true
		p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
		p.Parent = root
		table.insert(all, p)
		return p
	end

	-- plinth (ground space)
	part("PlinthBase", Vector3.new(6, 0.7, 6), CFrame.new(0, 0.35, 0), st.plinth, Enum.Material.Granite)
	part("PlinthTop", Vector3.new(5, 0.5, 5), CFrame.new(0, 0.95, 0), st.trim, Enum.Material.Granite)
	part("InlayFront", Vector3.new(3.2, 0.22, 0.14), CFrame.new(0, 0.42, -3.02), st.inlay, Enum.Material.Slate)
	part("InlayFrontSmall", Vector3.new(1.4, 0.16, 0.14), CFrame.new(0, 0.18, -3.02), st.inlay, Enum.Material.Slate)

	-- stance: legs set a stride, hips low enough that the lower foot corner rests on the plinth
	local legA = { L = 0.45, R = -0.32 } -- left leg steps forward (-Z), right leg trails
	local hh = 0
	for _, a in legA do
		hh = math.max(hh, 2 * math.cos(a) + 0.5 * math.abs(math.sin(a)))
	end
	local twist = -0.32
	local torsoCF = CFrame.new(0, PLINTH / S + hh + 1, 0) * CFrame.Angles(0.04, twist, 0) -- figure units, scaled below

	local function sc(cf: CFrame): CFrame -- figure units -> ground space (scale the translation, lift onto the plinth)
		return CFrame.new(cf.Position * S) * cf.Rotation
	end
	local function v(x: number, y: number, z: number): Vector3
		return Vector3.new(x, y, z) * S
	end

	local torso = part("Torso", v(2, 2, 1), sc(torsoCF), st.stone)
	local hrp = part("HumanoidRootPart", v(2, 2, 1), sc(torsoCF), st.stone)
	hrp.Transparency = 1

	local headCF = torsoCF * CFrame.new(0, 1.5, 0) * CFrame.Angles(-0.08, 0.18, 0)
	local head = part("Head", v(2, 1, 1), sc(headCF), st.stone)
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Head
	mesh.Scale = Vector3.new(1.25, 1.25, 1.25)
	mesh.Parent = head

	local function limb(name: string, pivot: CFrame, rot: CFrame): Part
		local cf = pivot * rot * CFrame.new(0, -1, 0)
		return part(name, v(1, 2, 1), sc(cf), st.stone), cf
	end
	local lLeg = limb("Left Leg", torsoCF * CFrame.new(-0.5, -1, 0), CFrame.Angles(legA.L, 0, 0.03))
	local rLeg = limb("Right Leg", torsoCF * CFrame.new(0.5, -1, 0), CFrame.Angles(legA.R, 0, -0.03))
	local lShoulder = torsoCF * CFrame.new(-1.5, 1, 0)
	local rShoulder = torsoCF * CFrame.new(1.5, 1, 0)
	local lRot = CFrame.Angles(1.2, 0, -0.28) -- shield arm: forward, slightly out
	local rRot = CFrame.Angles(2.1, 0, -0.12) -- spear arm: raised forward-up
	local lArm, lArmCF = limb("Left Arm", lShoulder, lRot)
	local rArm, rArmCF = limb("Right Arm", rShoulder, rRot)

	-- R6 joints, posed through C0 (Part1 = Part0 * C0 * C1^-1)
	local function joint(name: string, p0: Part, p1: Part, c1: CFrame)
		local m = Instance.new("Motor6D")
		m.Name = name
		m.Part0, m.Part1 = p0, p1
		m.C1 = c1
		m.C0 = p0.CFrame:ToObjectSpace(p1.CFrame) * c1
		m.Parent = p0
	end
	joint("RootJoint", hrp, torso, CFrame.identity)
	joint("Neck", torso, head, CFrame.new(0, -0.5 * S, 0))
	joint("Left Shoulder", torso, lArm, CFrame.new(0, 1 * S, 0))
	joint("Right Shoulder", torso, rArm, CFrame.new(0, 1 * S, 0))
	joint("Left Hip", torso, lLeg, CFrame.new(0, 1 * S, 0))
	joint("Right Hip", torso, rLeg, CFrame.new(0, 1 * S, 0))

	-- armour carved onto the body
	local function onTorso(name: string, size: Vector3, offset: CFrame, color: Color3, mat: Enum.Material?)
		return part(name, size, sc(torsoCF * offset), color, mat)
	end
	onTorso("Belt", v(2.15, 0.35, 1.15), CFrame.new(0, -0.85, 0), st.trim, Enum.Material.Granite)
	onTorso("Cape", v(1.9, 3.4, 0.2), CFrame.new(0, -0.5, 0.68) * CFrame.Angles(0.16, 0, 0), st.trim)
	onTorso("Gorget", v(2.2, 0.35, 1.2), CFrame.new(0, 0.95, 0), st.trim, Enum.Material.Granite)
	onTorso("ChestEmblem", v(0.75, 0.75, 0.12), CFrame.new(0, 0.2, -0.56) * CFrame.Angles(0, 0, math.pi / 4), st.inlay, Enum.Material.Slate)
	onTorso("PauldronL", v(1.35, 0.45, 1.35), CFrame.new(-1.5, 1.05, 0), st.trim, Enum.Material.Granite)
	onTorso("PauldronR", v(1.35, 0.45, 1.35), CFrame.new(1.5, 1.05, 0), st.trim, Enum.Material.Granite)

	-- helmet
	local function onHead(name: string, size: Vector3, offset: CFrame)
		return part(name, size, sc(headCF * offset), st.trim, Enum.Material.Granite)
	end
	onHead("HelmetDome", v(2.15, 0.6, 1.2), CFrame.new(0, 0.3, 0.02))
	onHead("HelmetCrest", v(0.28, 0.75, 1.5), CFrame.new(0, 0.85, 0.1))
	onHead("NoseGuard", v(0.26, 0.85, 0.14), CFrame.new(0, -0.05, -0.62))
	onHead("CheekL", v(0.16, 0.7, 0.95), CFrame.new(-1.0, -0.15, -0.02))
	onHead("CheekR", v(0.16, 0.7, 0.95), CFrame.new(1.0, -0.15, -0.02))

	-- spear in the raised right hand
	local hand = sc(rArmCF * CFrame.new(0, -1, 0)).Position
	local spearCF = CFrame.new(hand + Vector3.new(0, 1.1 * S, 0)) * CFrame.Angles(-0.06, 0, 0.1)
	part("SpearShaft", v(0.3, 5.6, 0.3), spearCF, st.trim, Enum.Material.Granite)
	part("SpearHead", v(0.34, 1.7, 0.14), spearCF * CFrame.new(0, 3.5 * S, 0) * CFrame.Angles(0, 0, math.pi / 4), st.stone)
	part("SpearHeadFlat", v(0.7, 0.7, 0.14), spearCF * CFrame.new(0, 2.95 * S, 0) * CFrame.Angles(0, 0, math.pi / 4), st.stone)

	-- round shield on the left forearm, facing forward (the cylinder's local +X is the world's -Z, the front)
	local lHand = sc(lArmCF * CFrame.new(0, -1, 0)).Position
	local shieldCF = CFrame.new(lHand + Vector3.new(0.1 * S, 0.1 * S, -0.75 * S)) * CFrame.Angles(0, math.pi / 2, 0)
	part("ShieldRim", v(0.26, 2.9, 2.9), shieldCF * CFrame.new(-0.12 * S, 0, 0), st.trim, Enum.Material.Granite, Enum.PartType.Cylinder)
	part("Shield", v(0.32, 2.55, 2.55), shieldCF, st.stone, nil, Enum.PartType.Cylinder)
	part("ShieldRing", v(0.38, 1.6, 1.6), shieldCF * CFrame.new(0.05 * S, 0, 0), st.inlay, Enum.Material.Slate, Enum.PartType.Cylinder)
	part("ShieldBoss", v(0.5, 0.7, 0.7), shieldCF * CFrame.new(0.12 * S, 0, 0), st.trim, Enum.Material.Granite, Enum.PartType.Cylinder)

	local top = aabbTop(all)
	root.Size = Vector3.new(6, top, 6)
	root.CFrame = CFrame.new(0, top / 2, 0)
	return root
end

local replaced = Models:FindFirstChild("_Replaced")
if not replaced then
	replaced = Instance.new("Folder")
	replaced.Name = "_Replaced"
	replaced.Parent = Models
end
local out = {}
for team = 1, 2 do
	local name = "Statue" .. team
	local old = Structures:FindFirstChild(name)
	if old then
		if old:FindFirstChildWhichIsA("MeshPart") then -- the Blender prefab: keep one archived copy
			local stale = replaced:FindFirstChild(name .. "_blender")
			if stale then
				stale:Destroy()
			end
			old.Name = name .. "_blender"
			old.Parent = replaced
		else
			old:Destroy() -- a previous run of this script
		end
	end
	local root = build(team)
	root.Parent = Structures
	table.insert(out, `{name}: {#root:GetChildren()} parts, height {root.Size.Y}`)
end
return table.concat(out, " | ")
