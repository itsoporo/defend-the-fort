-- Greybox lane map built in code so the prototype runs before the Blender map is imported.
-- MaterialVariants (FortGrass/FortRoad/FortStone) are AI-generated in Studio's MaterialService;
-- a missing variant just falls back to the base material.
-- shortcut: placeholder geometry, replace with the imported map model (assets/map) in M3.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Game = require(ReplicatedStorage:WaitForChild("Shared").Config.Game)

local TEAM_COLOR = { [1] = Color3.fromRGB(52, 96, 190), [2] = Color3.fromRGB(170, 30, 40) }
local RES_COLOR = { Gold = Color3.fromRGB(255, 200, 40), Mana = Color3.fromRGB(70, 170, 255) }

local MapBuilder = {}

local function part(props): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	for k, v in props do
		(p :: any)[k] = v
	end
	return p
end

local function buildKeep(teamId: number, pos: Vector3): Part
	local dir = teamId == 1 and 1 or -1
	local keep = part({ Size = Vector3.new(16, 16, 16), CFrame = CFrame.new(pos + Vector3.new(0, 8, 0)),
		Material = Enum.Material.Cobblestone, MaterialVariant = "FortStone", Color = Color3.fromRGB(120, 118, 112) })
	-- battlements, banner and the wall the garrison archers stand on
	for _, o in { Vector3.new(6, 9.5, 6), Vector3.new(-6, 9.5, 6), Vector3.new(6, 9.5, -6), Vector3.new(-6, 9.5, -6) } do
		part({ Size = Vector3.new(4, 3, 4), CFrame = keep.CFrame + o, Material = Enum.Material.Cobblestone, MaterialVariant = "FortStone",
			Color = Color3.fromRGB(100, 98, 94), CanQuery = false, Parent = keep })
	end
	part({ Size = Vector3.new(0.4, 9, 5), CFrame = keep.CFrame + Vector3.new(dir * 8.3, 1, 0), Material = Enum.Material.Fabric,
		Color = TEAM_COLOR[teamId], CanCollide = false, CanQuery = false, Parent = keep })
	part({ Size = Vector3.new(3, 6, 44), CFrame = CFrame.new(pos + Vector3.new(dir * 14, 3, 0)), Material = Enum.Material.Cobblestone, MaterialVariant = "FortStone",
		Color = Color3.fromRGB(110, 108, 102), CanQuery = false, Parent = keep })
	return keep
end

local function buildCrystal(def): Part
	local rich = def.rich
	local size = rich and 6 or 4
	local node = part({ Size = Vector3.new(1, size, size), CFrame = CFrame.new(def.pos + Vector3.new(0, 0.5, 0)),
		Material = Enum.Material.Slate, Color = Color3.fromRGB(70, 70, 78), Shape = Enum.PartType.Cylinder })
	node.CFrame *= CFrame.Angles(0, 0, math.rad(90))
	local rng = Random.new(def.pos.X * 31 + def.pos.Z)
	for _ = 1, rich and 7 or 4 do
		local h = rng:NextNumber(2, rich and 6 or 4)
		local shard = part({ Size = Vector3.new(0.9, h, 0.9), Material = Enum.Material.Neon, Color = RES_COLOR[def.type],
			CanCollide = false, CanQuery = false, Parent = node })
		shard.CFrame = CFrame.new(def.pos + Vector3.new(rng:NextNumber(-1.5, 1.5), h / 2 + 0.5, rng:NextNumber(-1.5, 1.5)))
			* CFrame.Angles(rng:NextNumber(-0.35, 0.35), rng:NextNumber(0, 6), rng:NextNumber(-0.35, 0.35))
	end
	return node
end

function MapBuilder.build()
	local m = Game.Map
	local base = Workspace:FindFirstChild("Baseplate")
	if base then
		base:Destroy()
	end
	local ground = Instance.new("Folder")
	ground.Name = "Map"
	ground.Parent = Workspace
	part({ Name = "Ground", Size = Vector3.new(m.halfLength * 2 + 40, 4, m.halfWidth * 2 + 40), CFrame = CFrame.new(0, -2, 0),
		Material = Enum.Material.Grass, MaterialVariant = "FortGrass", Color = Color3.fromRGB(86, 124, 70), Parent = ground })
	part({ Name = "Road", Size = Vector3.new(m.halfLength * 2, 0.1, 18), CFrame = CFrame.new(0, 0.05, 0),
		Material = Enum.Material.Ground, MaterialVariant = "FortRoad", Color = Color3.fromRGB(128, 104, 76), CanCollide = false, CanQuery = false, Parent = ground })

	local map = { keeps = {}, resources = {} }
	for teamId, def in Game.Teams do
		map.keeps[teamId] = buildKeep(teamId, def.keep)
	end
	for _, def in Game.Resources do
		table.insert(map.resources, { part = buildCrystal(def), def = def })
	end
	return map
end

return MapBuilder
