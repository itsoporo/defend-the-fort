--!nocheck
-- Builds the Barracks prefab `ReplicatedStorage.Assets.Models.Structures.Barracks` from primitives: a long timber
-- hall on a stone footing with a stepped gable roof, a door, a weapon rack and a banner pole. Same shape as the other
-- structure prefabs: an invisible footprint root Part (Game.Structures.Barracks.size, carries the attributes) with the
-- visible parts inside it, front = -Z (toward the enemy). Parts named "Banner" are tinted with the team colour by
-- Sim.createSite. Run in Edit mode (execute_luau or the command bar), then save the place. Re-running replaces it.
-- Reads ReplicatedStorage.Shared.Config.Game for the footprint.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Game = require(ReplicatedStorage.Shared.Config.Game:Clone()) -- a clone: execute_luau caches the real module per session
local def = Game.Structures.Barracks
local size = def.size -- 8 x 5 x 6 footprint

local structures = ReplicatedStorage.Assets.Models.Structures
local old = structures:FindFirstChild("Barracks")
if old then
	old:Destroy()
end

local STAGE = CFrame.new(-5, 30, -300) -- off in the sky like the other prefabs: only relative offsets matter
local root = Instance.new("Part")
root.Name = "Barracks"
root.Size = size
root.CFrame = STAGE
root.Transparency = 1
root.Anchored = true
root.CanCollide = false
root.CanQuery = true
root.CanTouch = false

local function part(name: string, partSize: Vector3, at: Vector3, color: Color3, material: Enum.Material, rot: Vector3?, shape: Enum.PartType?)
	local p = Instance.new("Part")
	p.Name = name
	p.Size = partSize
	p.CFrame = STAGE * CFrame.new(at) * CFrame.Angles(math.rad(rot and rot.X or 0), math.rad(rot and rot.Y or 0), math.rad(rot and rot.Z or 0))
	p.Color = color
	p.Material = material
	if shape then
		p.Shape = shape
	end
	p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, true
	p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
	p.Parent = root
	return p
end

local STONE, TIMBER, DARK, ROOF, IRON = Color3.fromRGB(122, 118, 110), Color3.fromRGB(122, 92, 62), Color3.fromRGB(58, 42, 30), Color3.fromRGB(88, 64, 48), Color3.fromRGB(80, 82, 90)
local floorY = -size.Y / 2 -- the footprint's bottom: the model stands on the ground

-- stone footing, timber hall
part("Footing", Vector3.new(size.X + 0.2, 0.7, size.Z + 0.2), Vector3.new(0, floorY + 0.35, 0), STONE, Enum.Material.Cobblestone)
local wallH = 2.6
local wallY = floorY + 0.7 + wallH / 2
part("Hall", Vector3.new(size.X - 0.6, wallH, size.Z - 0.6), Vector3.new(0, wallY, 0), TIMBER, Enum.Material.WoodPlanks)
-- corner posts and a dark beam under the roof
for _, sx in { -1, 1 } do
	for _, sz in { -1, 1 } do
		part("Post", Vector3.new(0.5, wallH + 0.2, 0.5), Vector3.new(sx * (size.X / 2 - 0.35), wallY, sz * (size.Z / 2 - 0.35)), DARK, Enum.Material.Wood)
	end
end
local topY = floorY + 0.7 + wallH
part("Beam", Vector3.new(size.X, 0.3, size.Z), Vector3.new(0, topY + 0.05, 0), DARK, Enum.Material.Wood)

-- gable roof: two sloped slabs along X, with a stepped triangle closing each end
local pitch = 30
local halfRun = size.Z / 2 + 0.3
local slabLen = halfRun / math.cos(math.rad(pitch))
local rise = math.tan(math.rad(pitch)) * halfRun
for _, side in { -1, 1 } do
	part("Roof", Vector3.new(size.X + 0.5, 0.35, slabLen), Vector3.new(0, topY + 0.2 + rise / 2, side * halfRun / 2), ROOF, Enum.Material.WoodPlanks, Vector3.new(side * pitch, 0, 0))
end
part("Ridge", Vector3.new(size.X + 0.6, 0.3, 0.45), Vector3.new(0, topY + 0.2 + rise + 0.1, 0), DARK, Enum.Material.Wood)
for _, sx in { -1, 1 } do
	for step = 1, 3 do
		local w = (size.Z - 0.6) * (1 - (step - 1) * 0.33)
		part("Gable", Vector3.new(0.3, rise / 3, w), Vector3.new(sx * (size.X / 2 - 0.3), topY + 0.2 + (step - 0.5) * rise / 3, 0), TIMBER, Enum.Material.WoodPlanks)
	end
end

-- front (-Z): door and a weapon rack
local frontZ = -(size.Z / 2 - 0.3)
part("Door", Vector3.new(1.6, 1.9, 0.25), Vector3.new(0, floorY + 0.7 + 0.95, frontZ - 0.1), DARK, Enum.Material.Wood)
part("DoorFrame", Vector3.new(2, 0.25, 0.3), Vector3.new(0, floorY + 0.7 + 2, frontZ - 0.1), STONE, Enum.Material.Cobblestone)
part("Rack", Vector3.new(2.2, 0.2, 0.3), Vector3.new(-2.4, floorY + 0.7 + 1.5, frontZ - 0.25), DARK, Enum.Material.Wood)
for i = -2, 2 do
	part("RackSpear", Vector3.new(0.12, 2.6, 0.12), Vector3.new(-2.4 + i * 0.4, floorY + 0.7 + 1.3, frontZ - 0.4), IRON, Enum.Material.Metal, Vector3.new(0, 0, i * 4))
end

-- banner pole at the front right corner; the cloth is tinted per team
local poleX, poleZ = size.X / 2 - 0.2, -(size.Z / 2 + 0.25)
part("Pole", Vector3.new(0.2, 4.4, 0.2), Vector3.new(poleX, floorY + 2.2, poleZ), DARK, Enum.Material.Wood)
part("Banner", Vector3.new(0.08, 1.5, 1.1), Vector3.new(poleX, floorY + 3.55, poleZ - 0.6), Game.TeamColors[1], Enum.Material.Fabric)
part("Finial", Vector3.new(0.4, 0.4, 0.4), Vector3.new(poleX, floorY + 4.5, poleZ), Color3.fromRGB(217, 173, 66), Enum.Material.Metal, nil, Enum.PartType.Ball)

root.Parent = structures
print(`Barracks prefab baked: {#root:GetChildren()} parts`)
