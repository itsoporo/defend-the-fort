--!nocheck
-- Builds the castle yard prefabs (place-only content, not synced by Rojo): ReplicatedStorage.Assets.Models.Structures.
-- Forge1 / Fletcher1 / Armory1 / MasonYard1 (Oathbound: ochre stone, blue, gold) and the same four ...2 (Gravemark:
-- basalt, black, crimson). Run in Edit mode with execute_luau or the command bar, then save the place.
--
-- Same prefab shape as the keeps and statues: an invisible root Part (5 x 5.2 x 5 footprint, carries the entity
-- attributes at runtime, CanQuery true so it can be clicked) with the visible parts inside, authored in ground
-- space (y = 0 at the plinth foot, front = -Z, the side with the door). Sim.start / MapBuilder place them at
-- Game.Teams[n].yard[building] facing the enemy like the keep.
--
-- Tier display: parts with attribute MinLevel = n are hidden until the building's level (highest tier researched
-- there) reaches n (Sim showLevel): Banner<n>(+Pole) = the n-th banner, Glow* windows light up at level 1,
-- the roof's gilt/crimson TrimRing at 2, a finial orb at 3. Attribute Shown = their visible Transparency.
-- Re-running replaces the old prefabs.

local Structures = game.ReplicatedStorage.Assets.Models.Structures
local rgb = Color3.fromRGB
local M = Enum.Material
local H = 5.2

local PAL = {
	[1] = { -- Oathbound: ochre stone, blue roofs, gold trim
		wall = rgb(207, 172, 112), wall2 = rgb(172, 138, 88), base = rgb(142, 122, 90), roof = rgb(44, 84, 160), roof2 = rgb(34, 64, 130),
		trim = rgb(232, 190, 70), cloth = rgb(60, 110, 210), dark = rgb(52, 42, 34), glow = rgb(255, 196, 96), metal = rgb(92, 98, 112),
		stone = rgb(176, 170, 156), wallMat = M.Sandstone, roofMat = M.Slate,
	},
	[2] = { -- Gravemark: basalt, black roofs, crimson trim
		wall = rgb(58, 56, 64), wall2 = rgb(40, 39, 46), base = rgb(30, 30, 34), roof = rgb(26, 24, 30), roof2 = rgb(16, 15, 19),
		trim = rgb(176, 34, 48), cloth = rgb(150, 24, 40), dark = rgb(12, 10, 12), glow = rgb(255, 80, 64), metal = rgb(70, 70, 78),
		stone = rgb(84, 82, 90), wallMat = M.Basalt, roofMat = M.Slate,
	},
}

local function make(kind, team)
	local pal = PAL[team]
	local root = Instance.new("Part")
	root.Name = kind .. team
	root.Size = Vector3.new(5, H, 5)
	root.CFrame = CFrame.new(0, H / 2, 0)
	root.Anchored, root.CanCollide, root.CanTouch, root.CanQuery, root.Transparency = true, false, false, true, 1

	local function part(name, size, at, color, material, extra)
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.CFrame = if typeof(at) == "Vector3" then CFrame.new(at) else at
		p.Color, p.Material = color, material
		p.Anchored, p.CanCollide, p.CanTouch, p.CanQuery, p.CastShadow = true, false, false, false, true
		p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
		for k, v in extra or {} do
			if k == "MinLevel" or k == "Shown" then
				p:SetAttribute(k, v)
			else
				p[k] = v
			end
		end
		p.Parent = root
		return p
	end
	local function disc(name, diameter, thick, at, color, material, extra) -- a round plate facing the front (-Z)
		local cf = (if typeof(at) == "Vector3" then CFrame.new(at) else at) * CFrame.Angles(0, math.pi / 2, 0)
		local e = extra or {}
		e.Shape = Enum.PartType.Cylinder
		return part(name, Vector3.new(thick, diameter, diameter), cf, color, material, e)
	end

	-- Shared body: plinth, walls, corner posts, door, windows, stepped roof, tier parts ------------
	part("Plinth", Vector3.new(5, 0.3, 5), Vector3.new(0, 0.15, 0), pal.base, M.Cobblestone)
	part("Body", Vector3.new(3.6, 2.2, 3.6), Vector3.new(0, 1.4, 0), pal.wall, pal.wallMat)
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			part("Post", Vector3.new(0.45, 2.4, 0.45), Vector3.new(sx * 1.8, 1.5, sz * 1.8), pal.wall2, pal.wallMat)
		end
	end
	part("Door", Vector3.new(1.1, 1.6, 0.14), Vector3.new(0, 1.1, -1.83), pal.dark, M.Wood)
	part("DoorLintel", Vector3.new(1.4, 0.18, 0.2), Vector3.new(0, 1.99, -1.84), pal.trim, M.Metal)
	for _, sx in { -1, 1 } do
		part("Window", Vector3.new(0.08, 0.62, 0.72), Vector3.new(sx * 1.82, 1.7, 0), pal.dark, M.Wood)
		part("GlowWindow", Vector3.new(0.05, 0.5, 0.6), Vector3.new(sx * 1.86, 1.7, 0), pal.glow, M.Neon, { MinLevel = 1 })
	end
	part("RoofLow", Vector3.new(4.6, 0.3, 4.6), Vector3.new(0, 2.65, 0), pal.roof, pal.roofMat)
	part("RoofMid", Vector3.new(3.4, 0.3, 3.4), Vector3.new(0, 2.95, 0), pal.roof2, pal.roofMat)
	part("RoofTop", Vector3.new(2.0, 0.3, 2.0), Vector3.new(0, 3.25, 0), pal.roof, pal.roofMat)
	part("TrimRing", Vector3.new(4.8, 0.1, 4.8), Vector3.new(0, 2.52, 0), pal.trim, M.Metal, { MinLevel = 2 })
	part("FinialPole", Vector3.new(0.1, 0.5, 0.1), Vector3.new(0, 3.65, 0), pal.trim, M.Metal, { MinLevel = 3 })
	part("Finial", Vector3.new(0.5, 0.5, 0.5), Vector3.new(0, 4.05, 0), pal.trim, M.Neon, { MinLevel = 3, Shape = Enum.PartType.Ball })
	for i, x in { -1.8, 0, 1.8 } do -- one more banner per level, hung from the eave
		part("Banner" .. i .. "Pole", Vector3.new(0.1, 1.5, 0.1), Vector3.new(x, 3.3, -2.0), pal.metal, M.Metal, { MinLevel = i })
		part("Banner" .. i, Vector3.new(0.7, 1.0, 0.06), Vector3.new(x + 0.4, 3.5, -2.0), pal.cloth, M.Fabric, { MinLevel = i })
	end

	-- What makes each building itself -------------------------------------------------------------
	if kind == "Forge" then
		part("Chimney", Vector3.new(0.9, 2.5, 0.9), Vector3.new(1.0, 3.5, 1.0), pal.wall2, M.Cobblestone)
		part("ChimneyCap", Vector3.new(1.15, 0.2, 1.15), Vector3.new(1.0, 4.85, 1.0), pal.dark, M.Metal)
		part("AnvilFoot", Vector3.new(0.4, 0.5, 0.36), Vector3.new(-1.3, 0.55, -2.15), pal.dark, M.Wood)
		part("Anvil", Vector3.new(0.9, 0.3, 0.45), Vector3.new(-1.3, 0.95, -2.15), pal.metal, M.Metal)
		part("AnvilHorn", Vector3.new(0.4, 0.2, 0.3), Vector3.new(-1.85, 0.93, -2.15), pal.metal, M.Metal)
		part("Embers", Vector3.new(0.7, 0.14, 0.5), Vector3.new(1.2, 0.37, -2.1), pal.glow, M.Neon, { MinLevel = 1 })
		part("Trough", Vector3.new(0.9, 0.35, 0.6), Vector3.new(1.2, 0.47, -2.1), pal.dark, M.Metal)
	elseif kind == "Fletcher" then
		part("TargetLegL", Vector3.new(0.1, 1.2, 0.1), Vector3.new(1.0, 0.9, -2.05), pal.dark, M.Wood)
		part("TargetLegR", Vector3.new(0.1, 1.2, 0.1), Vector3.new(1.8, 0.9, -2.05), pal.dark, M.Wood)
		disc("TargetOuter", 1.3, 0.12, Vector3.new(1.4, 1.5, -2.2), rgb(236, 232, 220), M.Fabric)
		disc("TargetMid", 0.9, 0.14, Vector3.new(1.4, 1.5, -2.26), pal.cloth, M.Fabric)
		disc("TargetBull", 0.4, 0.16, Vector3.new(1.4, 1.5, -2.32), pal.trim, M.Metal)
		part("HayBale", Vector3.new(0.9, 0.6, 0.6), Vector3.new(-1.35, 0.6, -2.15), rgb(214, 182, 96), M.Fabric)
		for i = 0, 3 do -- arrows stuck in the bale
			part("Arrow", Vector3.new(0.05, 0.05, 0.7), CFrame.new(-1.6 + i * 0.22, 0.75, -2.45) * CFrame.Angles(0.15, 0, 0), pal.dark, M.Wood)
		end
		part("BowRackBar", Vector3.new(1.1, 0.1, 0.1), Vector3.new(0, 2.05, -1.9), pal.dark, M.Wood)
		part("Bow", Vector3.new(0.08, 1.5, 0.08), CFrame.new(-0.3, 1.5, -1.92) * CFrame.Angles(0, 0, 0.12), pal.wall2, M.Wood)
	elseif kind == "Armory" then
		disc("ShieldL", 0.95, 0.12, Vector3.new(-1.2, 1.55, -1.88), pal.cloth, M.Metal)
		disc("ShieldLBoss", 0.3, 0.2, Vector3.new(-1.2, 1.55, -1.95), pal.trim, M.Metal)
		disc("ShieldR", 0.95, 0.12, Vector3.new(1.2, 1.55, -1.88), pal.cloth, M.Metal)
		disc("ShieldRBoss", 0.3, 0.2, Vector3.new(1.2, 1.55, -1.95), pal.trim, M.Metal)
		part("RackBar", Vector3.new(1.7, 0.1, 0.1), Vector3.new(-1.3, 0.7, -2.2), pal.dark, M.Wood)
		for i = 0, 2 do
			part("Spear", Vector3.new(0.07, 1.9, 0.07), CFrame.new(-1.9 + i * 0.35, 1.2, -2.2) * CFrame.Angles(0, 0, 0.08), pal.wall2, M.Wood)
			part("SpearHead", Vector3.new(0.12, 0.3, 0.05), CFrame.new(-1.9 + i * 0.35 + 0.08, 2.25, -2.2), pal.metal, M.Metal)
		end
		part("StandBody", Vector3.new(0.6, 0.8, 0.35), Vector3.new(1.4, 1.0, -2.15), pal.metal, M.Metal)
		part("StandHead", Vector3.new(0.38, 0.38, 0.38), Vector3.new(1.4, 1.62, -2.15), pal.metal, M.Metal, { Shape = Enum.PartType.Ball })
		part("StandPole", Vector3.new(0.1, 1.0, 0.1), Vector3.new(1.4, 0.55, -2.15), pal.dark, M.Wood)
	else -- MasonYard
		part("BlockLarge", Vector3.new(0.95, 0.95, 0.95), Vector3.new(-1.3, 0.78, -2.1), pal.stone, M.Slate)
		part("SlabLow", Vector3.new(1.3, 0.4, 0.8), Vector3.new(1.1, 0.5, -2.1), pal.stone, M.Slate)
		part("SlabHigh", Vector3.new(1.0, 0.4, 0.7), CFrame.new(1.15, 0.9, -2.1) * CFrame.Angles(0, 0.3, 0), pal.wall, pal.wallMat)
		part("CranePost", Vector3.new(0.22, 3.4, 0.22), Vector3.new(-2.25, 2.0, -1.4), pal.dark, M.Wood)
		part("CraneArm", Vector3.new(2.0, 0.18, 0.18), Vector3.new(-1.3, 3.65, -1.4), pal.dark, M.Wood)
		part("CraneBrace", Vector3.new(0.12, 1.1, 0.12), CFrame.new(-1.75, 3.2, -1.4) * CFrame.Angles(0, 0, -0.7), pal.dark, M.Wood)
		part("CraneRope", Vector3.new(0.05, 0.9, 0.05), Vector3.new(-0.55, 3.15, -1.4), pal.wall2, M.Fabric)
		part("CraneStone", Vector3.new(0.5, 0.5, 0.5), Vector3.new(-0.55, 2.55, -1.4), pal.stone, M.Slate)
		part("ChiselBlock", Vector3.new(0.5, 0.35, 0.5), Vector3.new(0.1, 0.48, -2.3), pal.wall, pal.wallMat)
		part("Mallet", Vector3.new(0.3, 0.15, 0.15), CFrame.new(0.1, 0.72, -2.3) * CFrame.Angles(0, 0.5, 0), pal.dark, M.Wood)
	end
	return root
end

local out = {}
for team = 1, 2 do
	for _, kind in { "Forge", "Fletcher", "Armory", "MasonYard" } do
		local name = kind .. team
		local old = Structures:FindFirstChild(name)
		if old then
			old:Destroy()
		end
		local root = make(kind, team)
		root.Parent = Structures
		table.insert(out, `{name}: {#root:GetChildren()} parts`)
	end
end
return table.concat(out, " | ")
