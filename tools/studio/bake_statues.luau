--!nocheck
-- Builds the two hero Statue prefabs at ReplicatedStorage.Assets.Models.Structures.Statue1 / Statue2
-- (place-only content, not synced by Rojo). Run in Edit mode via the command bar or execute_luau, then
-- save the place. Same prefab shape as the keeps: an invisible root Part (the footprint, carries the
-- entity attributes at runtime) with the visible parts inside. Sim.start / MapBuilder place them at
-- Game.Teams[n].statue facing the enemy (-Z is the front).
--
-- A Spartan-style hero in marble on a plinth: crested helmet, spear raised overhead in the right hand,
-- round shield forward on the left arm, cloak behind. Marble stays neutral; the cloak, plume, shield
-- emblem, greaves, belt and plinth plaque carry the team colour (Oathbound blue/gold, Gravemark
-- crimson/black). Deletes and rebuilds existing prefabs of the same names.

local Structures = game.ReplicatedStorage.Assets.Models.Structures
local H = 11.4 -- footprint height (spear tip included); footprint 6 x 6 matches Game.Statue.radius = 3

local LOOKS = {
	[1] = { name = "Statue1", cloth = Color3.fromRGB(34, 86, 190), metal = Color3.fromRGB(214, 176, 64), trim = Color3.fromRGB(236, 206, 110) },
	[2] = { name = "Statue2", cloth = Color3.fromRGB(150, 22, 40), metal = Color3.fromRGB(34, 30, 38), trim = Color3.fromRGB(178, 40, 56) },
}
local MARBLE = Color3.fromRGB(232, 230, 224)
local MARBLE_DARK = Color3.fromRGB(196, 194, 190)

local function build(team: number)
	local look = LOOKS[team]
	local old = Structures:FindFirstChild(look.name)
	if old then
		old:Destroy()
	end
	local root = Instance.new("Part")
	root.Name = look.name
	root.Size = Vector3.new(6, H, 6)
	root.CFrame = CFrame.new(0, H / 2, 0) -- ground space: y measured from the foot of the plinth
	root.Anchored, root.CanCollide, root.CanTouch, root.CanQuery, root.Transparency = true, false, false, true, 1

	local function part(name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material, shape: Enum.PartType?): Part
		local p = Instance.new("Part")
		p.Name, p.Size, p.CFrame, p.Color, p.Material = name, size, cf, color, material
		p.Shape = shape or Enum.PartType.Block
		p.Anchored, p.CanCollide, p.CanTouch, p.CanQuery, p.CastShadow = true, false, false, false, true
		p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
		p.Parent = root
		return p
	end
	-- a limb / shaft between two ground-space points
	local function limb(name: string, a: Vector3, b: Vector3, thick: number, color: Color3, material: Enum.Material)
		return part(name, Vector3.new(thick, thick, (b - a).Magnitude), CFrame.lookAt((a + b) / 2, b), color, material)
	end
	local function ball(name: string, at: Vector3, d: number, color: Color3, material: Enum.Material)
		return part(name, Vector3.new(d, d, d), CFrame.new(at), color, material, Enum.PartType.Ball)
	end
	local V, CF = Vector3.new, CFrame.new
	local STONE, METAL, CLOTH = Enum.Material.Marble, Enum.Material.Metal, Enum.Material.Fabric

	-- plinth: wide base, plinth body with a team-coloured band and plaque, capital
	part("PlinthBase", V(6, 0.6, 6), CF(0, 0.3, 0), MARBLE_DARK, STONE)
	part("PlinthBody", V(4.6, 1.4, 4.6), CF(0, 1.3, 0), MARBLE, STONE)
	part("PlinthBand", V(4.8, 0.22, 4.8), CF(0, 1.0, 0), look.metal, METAL)
	part("PlinthCap", V(5.2, 0.4, 5.2), CF(0, 2.2, 0), MARBLE_DARK, STONE)
	part("PlaqueFrame", V(3.3, 1.0, 0.1), CF(0, 1.45, -2.33), look.trim, METAL)
	part("Plaque", V(3.0, 0.7, 0.14), CF(0, 1.45, -2.35), look.cloth, CLOTH)

	-- legs: the right one strides forward and bends, the left trails; gilded greaves, boots on the capital
	local hipR, kneeR, footR = V(0.65, 5.3, 0), V(0.75, 3.95, -1.0), V(0.7, 2.65, -0.6)
	local hipL, kneeL, footL = V(-0.65, 5.3, 0), V(-0.8, 3.8, 0.45), V(-0.95, 2.65, 1.1)
	limb("ThighR", hipR, kneeR, 0.95, MARBLE, STONE)
	limb("ShinR", kneeR, footR, 0.8, look.metal, METAL)
	limb("ThighL", hipL, kneeL, 0.95, MARBLE, STONE)
	limb("ShinL", kneeL, footL, 0.8, look.metal, METAL)
	part("BootR", V(0.95, 0.4, 1.5), CF(0.7, 2.6, -0.85), MARBLE_DARK, STONE)
	part("BootL", V(0.95, 0.4, 1.5), CF(-0.95, 2.6, 1.0), MARBLE_DARK, STONE)
	ball("KneeR", kneeR, 0.95, MARBLE, STONE)
	ball("KneeL", kneeL, 0.95, MARBLE, STONE)

	-- torso: twisted a little toward the raised arm, chest plate, belt, short kilt with tassets
	local torso = CF(0, 6.45, 0) * CFrame.Angles(0, math.rad(-10), 0)
	part("Torso", V(2.3, 2.1, 1.35), torso, MARBLE, STONE)
	part("PecR", V(1.05, 0.9, 0.35), torso * CF(0.6, 0.45, -0.7), MARBLE, STONE)
	part("PecL", V(1.05, 0.9, 0.35), torso * CF(-0.6, 0.45, -0.7), MARBLE, STONE)
	part("Abs", V(1.2, 0.8, 0.25), torso * CF(0, -0.55, -0.68), MARBLE_DARK, STONE)
	part("Belt", V(2.5, 0.35, 1.55), CF(0, 5.45, 0) * CFrame.Angles(0, math.rad(-10), 0), look.metal, METAL)
	part("Kilt", V(2.6, 0.9, 1.6), CF(0, 4.95, -0.05), MARBLE_DARK, STONE)
	for i = -1, 1 do
		part("Tasset", V(0.7, 1.15, 0.14), CF(i * 0.85, 4.45, -0.85) * CFrame.Angles(math.rad(8), 0, 0), look.cloth, CLOTH)
	end
	ball("PauldronR", V(1.45, 7.15, 0), 1.0, look.metal, METAL)
	ball("PauldronL", V(-1.45, 7.15, 0), 1.0, look.metal, METAL)

	-- right arm raised, spear overhead (blade is a squashed gilded sphere)
	local shoulderR, elbowR, fistR = V(1.45, 7.1, 0), V(2.15, 7.9, -0.55), V(1.95, 9.0, -0.85)
	limb("UpperArmR", shoulderR, elbowR, 0.7, MARBLE, STONE)
	limb("ForearmR", elbowR, fistR, 0.62, MARBLE, STONE)
	ball("FistR", fistR, 0.7, MARBLE, STONE)
	limb("Spear", V(1.85, 6.6, -0.9), V(2.05, 10.4, -1.0), 0.2, look.metal, METAL)
	local blade = part("SpearHead", V(0.45, 1.5, 0.14), CF(2.07, 10.75, -1.0), look.trim, METAL, Enum.PartType.Ball)
	blade.Name = "SpearHead"
	part("SpearCollar", V(0.34, 0.2, 0.34), CF(2.05, 10.15, -1.0), look.metal, METAL, Enum.PartType.Cylinder).CFrame = CF(2.05, 10.15, -1.0) * CFrame.Angles(0, 0, math.rad(90))

	-- left arm braced forward behind the round shield
	local shoulderL, elbowL, handL = V(-1.45, 7.1, 0), V(-1.9, 6.15, -0.65), V(-1.5, 6.55, -1.5)
	limb("UpperArmL", shoulderL, elbowL, 0.7, MARBLE, STONE)
	limb("ForearmL", elbowL, handL, 0.62, MARBLE, STONE)
	local face = CF(-1.5, 6.7, -2.0) * CFrame.Angles(0, math.rad(90), 0) -- cylinder axis (X) turned to point along Z
	-- local +X is the front (-Z): rim behind, then the marble face, the emblem and the boss proud of it
	part("ShieldRim", V(0.3, 3.2, 3.2), face * CF(-0.1, 0, 0), look.metal, METAL, Enum.PartType.Cylinder)
	part("Shield", V(0.34, 2.8, 2.8), face * CF(0.02, 0, 0), MARBLE, STONE, Enum.PartType.Cylinder)
	part("ShieldEmblem", V(0.4, 1.7, 1.7), face * CF(0.08, 0, 0), look.cloth, CLOTH, Enum.PartType.Cylinder)
	part("ShieldBoss", V(0.5, 0.6, 0.6), face * CF(0.16, 0, 0), look.trim, METAL, Enum.PartType.Cylinder)

	-- head: neck, face, crested helm with nose guard
	part("Neck", V(0.55, 0.5, 0.55), CF(0, 7.65, 0), MARBLE, STONE)
	ball("Head", V(0, 8.2, -0.05), 1.1, MARBLE, STONE)
	ball("Helm", V(0, 8.45, 0.02), 1.3, look.metal, METAL)
	part("NoseGuard", V(0.16, 0.65, 0.12), CF(0, 8.2, -0.62), look.metal, METAL)
	part("Crest", V(0.3, 0.7, 1.9), CF(0, 9.1, 0.15) * CFrame.Angles(math.rad(-8), 0, 0), look.cloth, CLOTH)

	-- cloak: hangs from the shoulders and streams out behind
	part("CloakUpper", V(2.6, 2.4, 0.2), CF(0, 6.3, 0.85) * CFrame.Angles(math.rad(-6), 0, 0), look.cloth, CLOTH)
	part("CloakLower", V(2.9, 2.0, 0.2), CF(0.05, 4.35, 1.2) * CFrame.Angles(math.rad(-16), math.rad(6), 0), look.cloth, CLOTH)
	part("CloakHem", V(3.0, 0.22, 0.24), CF(0.1, 3.4, 1.55) * CFrame.Angles(math.rad(-18), math.rad(6), 0), look.trim, METAL)

	root.Parent = Structures
	local n = #root:GetChildren()
	return `{look.name}: {n} parts`
end

return build(1) .. " | " .. build(2)
