--!nocheck
-- Shrubs and hedges as plain rectangle Parts (Material.Grass, a muted dry-grass colour, slightly rotated) in
-- Workspace.Map.Props.Shrubs. They replace the Blender grass tufts (dress_map.luau no longer places "Tuft") and the old
-- bright brush patches (bake_territory.luau no longer places Brush_*). Terrain stays plain. Run in Edit mode (execute_luau or
--     loadstring(game:GetService("HttpService"):GetAsync("http://127.0.0.1/tools/studio/bake_shrubs.luau"))()
-- ) after the terrain / dress_map, then save the place. Re-running replaces the folder; the layout is deterministic.
--
-- Anchored, CanCollide / CanQuery / CanTouch off, so nothing blocks units or clicks. Kept off the lane road, every crystal
-- node, the Heart, the Wildkin dens, the keeps (courtyard 30 x 26 plus the Statue and rally line in front) and the playable
-- edge. Needs Game.Map (halfLength x halfWidth) and Game.Resources from ReplicatedStorage.Shared.Config.Game.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Game = require(ReplicatedStorage:WaitForChild("Shared").Config.Game)
local L, W = Game.Map.halfLength, Game.Map.halfWidth
local KEEP_X = Game.Teams[2].keep.X
local rng = Random.new(8812)

local function roadZ(x: number): number -- same centre line as tools/studio/build_terrain.luau
	return 5 * math.sin(2 * math.pi * x / KEEP_X) + 1 * math.noise(x / 23, 0.3, 2.2)
end

local avoid = {}
for _, t in Game.Teams do -- the keep, its Statue and the rally line stand on this side
	table.insert(avoid, { pos = t.keep + (t.rally - t.keep) * 0.5, r = 34 })
end
for _, r in Game.Resources do
	table.insert(avoid, { pos = r.pos, r = 7 })
end
table.insert(avoid, { pos = Vector3.zero, r = 20 }) -- the Heart
for _, c in Game.Wildkin.camps do
	table.insert(avoid, { pos = c.pos, r = 12 })
end
local function free(x: number, z: number, margin: number): boolean
	if math.abs(z - roadZ(x)) < 9 + margin or math.abs(x) > L - 3 or math.abs(z) > W + 3 then
		return false
	end
	for _, a in avoid do
		if (Vector3.new(x, 0, z) - a.pos).Magnitude < a.r + margin then
			return false
		end
	end
	return true
end

-- dry, dull grass: olive, straw and scorched brown (Color tints the Grass texture)
local COLORS = {
	Color3.fromRGB(96, 100, 66), Color3.fromRGB(86, 90, 62), Color3.fromRGB(108, 104, 70),
	Color3.fromRGB(98, 88, 62), Color3.fromRGB(78, 82, 58),
}

local map = workspace:WaitForChild("Map")
local props = map:WaitForChild("Props")
local old = props:FindFirstChild("Shrubs")
if old then
	old:Destroy()
end
local folder = Instance.new("Folder")
folder.Name = "Shrubs"
folder.Parent = props
local count = 0

local function block(x: number, z: number, sx: number, sy: number, sz: number, yaw: number, color: Color3)
	local p = Instance.new("Part")
	p.Name = "Shrub"
	p.Size = Vector3.new(sx, sy, sz)
	p.CFrame = CFrame.new(x, sy / 2 - 0.15, z) * CFrame.Angles(0, yaw, 0)
	p.Material, p.Color = Enum.Material.Grass, color
	p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.Massless = true, false, false, false, true
	p.CastShadow = true
	p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
	p.Parent = folder
	count += 1
end

-- a bush: 2-4 overlapping blocks of different sizes around a point
local function bush(x: number, z: number)
	local color = COLORS[rng:NextInteger(1, #COLORS)]
	for _ = 1, rng:NextInteger(2, 4) do
		block(x + rng:NextNumber(-1.2, 1.2), z + rng:NextNumber(-1.2, 1.2), rng:NextNumber(1.6, 3.6), rng:NextNumber(0.8, 1.9),
			rng:NextNumber(1.4, 3.0), rng:NextNumber(0, math.pi), color:Lerp(COLORS[rng:NextInteger(1, #COLORS)], 0.4))
	end
end

-- a hedge: a run of blocks end to end along a heading, each a little off line
local function hedge(x: number, z: number, heading: number)
	local color = COLORS[rng:NextInteger(1, #COLORS)]
	for k = 0, rng:NextInteger(2, 5) do
		local d = k * 3.6
		local px, pz = x + math.cos(heading) * d + rng:NextNumber(-0.25, 0.25), z + math.sin(heading) * d + rng:NextNumber(-0.25, 0.25)
		if free(px, pz, 0) then
			block(px, pz, rng:NextNumber(3.4, 4.6), rng:NextNumber(1.0, 1.7), rng:NextNumber(1.3, 2.0), -heading + rng:NextNumber(-0.14, 0.14), color)
		end
	end
end

-- along both lane edges: bushes between hedge runs
for _, side in { -1, 1 } do
	local x = -L + 8 + rng:NextNumber(0, 8)
	while x < L - 8 do
		local z = side * (W - rng:NextNumber(2, 9))
		if free(x, z, 1.5) then
			if rng:NextNumber() < 0.38 then
				hedge(x, z, rng:NextNumber(-0.2, 0.2) + (if rng:NextNumber() < 0.5 then 0 else math.pi))
			else
				bush(x, z)
			end
		end
		x += rng:NextNumber(7, 15)
	end
end
-- tucked beside the outer face of each crystal node (the old brush spots)
for _, r in Game.Resources do
	if math.abs(r.pos.Z) > 10 then
		local out = if r.pos.Z > 0 then 1 else -1
		for _, dx in { -5.5, 5.5 } do
			local x, z = r.pos.X + dx + rng:NextNumber(-0.8, 0.8), r.pos.Z + out * rng:NextNumber(7.5, 9.5)
			if math.abs(z) < W and math.abs(x) < L - 3 and (Vector3.new(x, 0, z) - r.pos).Magnitude > 7 then
				bush(x, z)
			end
		end
	end
end
-- a few lone bushes inside the field, well away from the road
for _ = 1, 26 do
	local x, z = rng:NextNumber(-L + 12, L - 12), rng:NextNumber(-W + 4, W - 4)
	if math.abs(z) > 14 and free(x, z, 3) then
		bush(x, z)
	end
end

game:GetService("ChangeHistoryService"):SetWaypoint("Shrubs")
return string.format("Shrubs: %d blocks in Workspace.Map.Props.Shrubs", count)
