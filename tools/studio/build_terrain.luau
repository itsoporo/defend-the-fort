-- One-off authoring script: sculpts the battlefield terrain in the open place (run in Studio's
-- Edit datamodel; it clears and rewrites Workspace.Terrain). The lane is flat at Y = 0 because the
-- sim is flat; mountains wall in both flanks so nobody goes around. Sizes and positions come from
-- ReplicatedStorage.Shared.Config.Game (Rojo-synced), so the terrain follows the map constants.
local Game = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared").Config.Game)
local terrain = workspace.Terrain
local M = Enum.Material
local LX, LZ = Game.Map.halfLength + 6, Game.Map.halfWidth + 2 -- playable half extents plus a margin
local function grid(v: number): number
	return 4 * math.ceil(v / 4)
end
local X1, Z1, Y0, Y1 = grid(LX + 100), grid(LZ + 154), -24, 120
local X0, Z0 = -X1, -Z1
local KEEP_X = Game.Teams[2].keep.X
local KEEPS = { Game.Teams[1].keep, Game.Teams[2].keep }
local NODES = {} -- { x, z, isGold }
for _, r in Game.Resources do
	table.insert(NODES, { r.pos.X, r.pos.Z, r.type == "Gold" })
end

local function smooth(a, b, x)
	local t = math.clamp((x - a) / (b - a), 0, 1)
	return t * t * (3 - 2 * t)
end

-- road centre line: a gentle S that crosses z = 0 at both keeps and at the Heart (x = 0, +-KEEP_X / 2)
local function roadZ(x: number): number
	return 5 * math.sin(2 * math.pi * x / KEEP_X) + 1 * math.noise(x / 23, 0.3, 2.2)
end

-- per-voxel dither in [0, 1) for feathered material edges
local function hash(x: number, z: number): number
	return (math.sin(x * 12.9898 + z * 78.233) * 43758.5453) % 1
end

local function height(x, z)
	-- the valley floor's edge wanders so the playfield does not read as a rectangle
	local edge = LZ + 7 + 6 * math.noise(x / 44, 0.5, 4.2)
	local dx, dz = math.max(0, math.abs(x) - LX - 6), math.max(0, math.abs(z) - edge)
	local d = math.sqrt(dx * dx + dz * dz)
	if d <= 0 then
		return 0, 0
	end
	local ridge = 1 - math.abs(math.noise(x / 120, z / 120, 3.7)) * 1.7
	local h = smooth(0, 12, d) * 6 -- a bank right at the edge so it reads as a wall
		+ smooth(10, 44, d) * (10 + 6 * math.noise(x / 30, z / 30, 2.4)) -- wooded foothill shelf
		+ smooth(40, 120, d) * (30 + 44 * ridge + 16 * math.noise(x / 40, z / 40, 9.1))
		+ smooth(0, 30, d) * 3 * math.noise(x / 13, z / 13, 1.3)
	return math.clamp(h, 0.5, Y1 - 10), d
end

terrain:Clear()
task.wait()
for cx = X0, X1 - 1, 48 do
	local x1 = math.min(cx + 48, X1)
	local region = Region3.new(Vector3.new(cx, Y0, Z0), Vector3.new(x1, Y1, Z1))
	local nx, ny, nz = (x1 - cx) / 4, (Y1 - Y0) / 4, (Z1 - Z0) / 4
	local mats, occ = table.create(nx), table.create(nx)
	for ix = 1, nx do
		local x = cx + ix * 4 - 2
		mats[ix], occ[ix] = table.create(ny), table.create(ny)
		for iy = 1, ny do
			mats[ix][iy], occ[ix][iy] = table.create(nz, M.Air), table.create(nz, 0)
		end
		for iz = 1, nz do
			local z = Z0 + iz * 4 - 2
			local h, d = height(x, z)
			local hx = height(x + 4, z) - h
			local hz = height(x, z + 4) - h
			local slope = math.sqrt(hx * hx + hz * hz) / 4
			local top
			if d <= 0 then
				-- LeafyGrass has no grass blades: units are under 2 studs tall and must stay readable.
				-- One packed-dirt road (Ground) from keep to keep, ~11 studs wide, its edge dithered so
				-- the voxel blend feathers it. No rock or slate anywhere on the lane floor.
				top = M.LeafyGrass
				if math.abs(x) <= KEEP_X + 6 then
					local rd = math.abs(z - roadZ(x))
					if rd < 4.5 or (rd < 7.5 and hash(x, z) < (7.5 - rd) / 3) then
						top = M.Ground
					end
				end
				if math.abs(z) > LZ + 2 then
					top = M.Grass
				end
				for _, k in KEEPS do
					local kd = math.sqrt((x - k.X) ^ 2 + (z - k.Z) ^ 2)
					if kd < 25 + 3 * math.noise(x / 7, z / 7, 8) then -- the courtyard keep is 30 x 26 (corner 20, 23 at tier 3)
						top = M.Cobblestone
					elseif kd < 31 and top == M.LeafyGrass and hash(x, z) < (31 - kd) / 6 then
						top = M.Ground
					end
				end
				for _, n in NODES do -- miners have worn the ground bare around each gold vein
					local nd = math.sqrt((x - n[1]) ^ 2 + (z - n[2]) ^ 2)
					if n[3] and nd < 4 + 2 * hash(x, z) then
						top = M.Ground
					end
				end
			elseif h > 76 + 8 * math.noise(x / 20, z / 20, 7) then
				top = slope > 1.5 and M.Rock or M.Snow
			elseif slope > 1.25 then
				top = M.Rock
			elseif h > 52 then
				top = M.Slate
			elseif slope > 0.95 then
				top = M.Mud -- soft band between the rock faces and the grass; Ground is kept for the road
			else
				top = M.Grass
			end
			for iy = 1, ny do
				local yc = Y0 + iy * 4 - 2
				local o = math.clamp((h - yc) / 4, 0, 1) -- the surface sits half a voxel above the last full one
				if o > 0 then
					occ[ix][iy][iz] = o
					-- two voxels deep: a half-full surface voxel lets the one below show through the blend
					mats[ix][iy][iz] = (h - yc) < 10 and top or M.Rock
				end
			end
		end
	end
	terrain:WriteVoxels(region:ExpandToGrid(4), 4, mats, occ)
	task.wait()
end

-- battleground palette (dust, ash, scorched grass; same values as tools/studio/bake_look.luau, which also sets the Lighting)
for m, c in {
	[M.Grass] = Color3.fromRGB(96, 96, 68), [M.LeafyGrass] = Color3.fromRGB(88, 88, 64), [M.Ground] = Color3.fromRGB(118, 102, 82),
	[M.Mud] = Color3.fromRGB(70, 60, 52), [M.Rock] = Color3.fromRGB(66, 64, 62), [M.Slate] = Color3.fromRGB(52, 53, 58),
	[M.Cobblestone] = Color3.fromRGB(108, 102, 94), [M.Snow] = Color3.fromRGB(184, 186, 190),
} do
	terrain:SetMaterialColor(m, c)
end
terrain.Decoration = false -- no native grass blades: the shrubs are grass-material blocks (bake_shrubs.luau)
local L = game:GetService("Lighting")
L.GeographicLatitude = 8
L.ClockTime = 15.2
return "terrain built"
