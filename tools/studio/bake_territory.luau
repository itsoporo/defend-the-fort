--!nocheck
-- Stylized "jungle canyon" territory: places the Blender-modelled kit (tools/blender/map/build_territory.py ->
-- assets/territory/) around the flat lane. Run in Edit mode via execute_luau, then save the place:
--     loadstring(game:GetService("HttpService"):GetAsync("http://127.0.0.1/tools/studio/bake_territory.luau"))()
-- (needs `python -m http.server 80 --bind 127.0.0.1` in the repo root and 127.0.0.1 in Studio's HTTP allowlist).
--
-- 1. Meshes: each kit piece is built as an EditableMesh from assets/territory/mesh_data.json and published once as
--    a Mesh asset (AssetService:CreatePlatformContentAsync; Open Cloud upload is broken here). Ids are cached in
--    assets/territory/mesh_ids.json ({piece = {sig, id}}); the script returns the JSON of any NEW ids, merge them
--    in. Source MeshParts live in ReplicatedStorage.Assets.Models.Territory (attribute Center = bbox centre).
-- 2. Placement (deterministic, fixed seed) into Workspace.Map.Territory.{Walls,Brush,Landmarks,Trees}: jungle wall
--    along both long sides outside the lane (and across both ends), brush patches, braziers / rune stones /
--    obelisks with soft lights, trees behind the walls. Everything is anchored with CanCollide / CanQuery /
--    CanTouch off, so nothing blocks units or clicks. The playable rectangle (Game.Map) is never entered.
-- 3. World-art props that clash with the wall band (Props.Edge and any Chunk prop in the band) are moved, not
--    deleted, to Assets.Models._Replaced.PropsClash_old.
local HttpService = game:GetService("HttpService")
local AssetService = game:GetService("AssetService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Game = require(ReplicatedStorage.Shared.Config.Game)
local BASE = "http://127.0.0.1/assets/territory/"
local L, W = Game.Map.halfLength, Game.Map.halfWidth
local KEEP_X = Game.Teams[2].keep.X
local rng = Random.new(5151)

-- ---------------------------------------------------------------- 1. meshes
local data = HttpService:JSONDecode(HttpService:GetAsync(BASE .. "mesh_data.json"))
local manifest = HttpService:JSONDecode(HttpService:GetAsync(BASE .. "manifest.json"))
local okIds, idsRaw = pcall(HttpService.GetAsync, HttpService, BASE .. "mesh_ids.json")
local known = okIds and HttpService:JSONDecode(idsRaw) or {}
local fresh = {}

local function signature(piece): string -- geometry AND colours (a recolour must re-upload)
	local sum, ch = 0, 0
	for _, x in piece.v do
		sum += x
	end
	for _, ci in piece.c do
		ch = (ch * 31 + tonumber(string.sub(data.palette[ci + 1], 2), 16)) % 1000003
	end
	return string.format("%d:%d:%.2f:%d", #piece.v, #piece.f, sum, ch)
end

local function meshContent(name: string, piece): Content
	local sig = signature(piece)
	if known[name] and known[name].sig == sig then
		return Content.fromAssetId(known[name].id)
	end
	local em = AssetService:CreateEditableMesh()
	local o, v, f, c = piece.o, piece.v, piece.f, piece.c
	local pos, ids = {}, {}
	for i = 1, #v, 3 do
		local p = Vector3.new(v[i] - o[1], v[i + 1] - o[2], v[i + 2] - o[3])
		table.insert(pos, p)
		table.insert(ids, em:AddVertex(p))
	end
	local colors = {}
	for i, hex in data.palette do
		colors[i] = em:AddColor(Color3.fromHex(hex), 1)
	end
	for t = 1, #c do
		local a, b, d = f[3 * t - 2] + 1, f[3 * t - 1] + 1, f[3 * t] + 1
		local n = (pos[b] - pos[a]):Cross(pos[d] - pos[a])
		if n.Magnitude > 1e-9 then
			local face = em:AddTriangle(ids[a], ids[b], ids[d])
			local nid = em:AddNormal(n.Unit)
			em:SetFaceNormals(face, { nid, nid, nid })
			local cid = colors[c[t] + 1]
			em:SetFaceColors(face, { cid, cid, cid })
		end
	end
	local content = AssetService:CreatePlatformContentAsync(em, Enum.AssetType.Mesh, { Name = "DTF_" .. name })
	em:Destroy()
	fresh[name] = { sig = sig, id = tonumber(string.match(content.Uri, "rbxassetid://(%d+)")) }
	return Content.fromAssetId(fresh[name].id)
end

local Assets = ReplicatedStorage.Assets
local models = Assets.Models
local kit = models:FindFirstChild("Territory")
if kit then
	kit:Destroy()
end
kit = Instance.new("Folder")
kit.Name = "Territory"
kit.Parent = models
local center, glowOf = {}, {}
for _, p in manifest.pieces do
	local piece = data.pieces[p.name]
	local mp = AssetService:CreateMeshPartAsync(meshContent(p.name, piece), { CollisionFidelity = Enum.CollisionFidelity.Box })
	mp.Name = p.name
	mp.Color = Color3.new(1, 1, 1)
	mp.Material = Enum.Material[p.material]
	mp.Anchored, mp.CanCollide, mp.CanTouch, mp.CanQuery, mp.Massless = true, false, false, false, true
	mp.CastShadow = not p.glow and p.group ~= "brush"
	mp.CFrame = CFrame.new(piece.o[1], piece.o[2], piece.o[3])
	mp:SetAttribute("Center", Vector3.new(p.center[1], p.center[2], p.center[3]))
	mp.Parent = kit
	center[p.name] = Vector3.new(p.center[1], p.center[2], p.center[3])
end

-- ---------------------------------------------------------------- 2. placement
local function roadZ(x: number): number -- same centre line as tools/studio/build_terrain.luau
	return 5 * math.sin(2 * math.pi * x / KEEP_X) + 1 * math.noise(x / 23, 0.3, 2.2)
end
local rp = RaycastParams.new()
rp.FilterType = Enum.RaycastFilterType.Include
rp.FilterDescendantsInstances = { workspace.Terrain }
local function ground(x: number, z: number): number
	local r = workspace:Raycast(Vector3.new(x, 200, z), Vector3.new(0, -400, 0), rp)
	return if r then r.Position.Y else 0
end

local map = workspace:WaitForChild("Map")
local old = map:FindFirstChild("Territory")
if old then
	old:Destroy()
end
local root = Instance.new("Folder")
root.Name = "Territory"
root.Parent = map
local groups = {}
for _, n in { "Walls", "Brush", "Landmarks", "Trees" } do
	local f = Instance.new("Folder")
	f.Name = n
	f.Parent = root
	groups[n] = f
end
local count = 0

-- clone piece `name` so its base origin lands at (x, y, z) with yaw, uniformly scaled
local function put(group: string, name: string, x: number, y: number, z: number, yaw: number, scale: number?): MeshPart
	local s = scale or 1
	local p = kit[name]:Clone()
	p.Size *= s
	p.CFrame = CFrame.new(x, y, z) * CFrame.Angles(0, yaw, 0) * CFrame.new(center[name] * s)
	p.Parent = groups[group]
	count += 1
	return p
end

-- 2a. jungle walls: modules end to end, the canyon floor lit in between. Bases are buried to the lowest ground
-- sample under the footprint so a bank never shows a gap.
local variants = { "Wall_A", "Wall_B", "Wall_C", "Wall_D" }
local function wallRun(x0: number, z0: number, dx: number, dz: number, n: number, yaw: number, first: string?)
	local last = first
	for i = 0, n - 1 do
		local name
		repeat
			name = variants[rng:NextInteger(1, #variants)]
		until name ~= last
		last = name
		local x, z = x0 + dx * i + rng:NextNumber(-0.6, 0.6), z0 + dz * i + rng:NextNumber(-0.6, 0.6)
		local minY = math.huge
		for k = -1, 1 do
			minY = math.min(minY, ground(x + k * 6 * math.abs(dz == 0 and 1 or 0), z + k * 6 * math.abs(dx == 0 and 1 or 0)))
		end
		put("Walls", name, x, minY - 0.5, z, yaw + rng:NextNumber(-0.05, 0.05), rng:NextNumber(0.82, 1.0)) -- a little under 1: the RTS camera must see the lane edge
	end
end
local WZ = W + 7 -- wall centre line: lane-facing boulders reach ~ W + 3, clear of the playable edge
local EX = L + 9
local nSide = math.ceil((2 * L + 8) / 12)
wallRun(-L - 2, -WZ, 12, 0, nSide, 0) -- south side faces +Z
wallRun(-L - 2, WZ, 12, 0, nSide, math.pi) -- north side faces -Z
local nEnd = math.ceil((2 * WZ - 24) / 12)
wallRun(-EX, -WZ + 12, 0, 12, nEnd, math.pi / 2) -- west end faces +X
wallRun(EX, -WZ + 12, 0, 12, nEnd, -math.pi / 2) -- east end faces -X
for _, sx in { -1, 1 } do
	for _, sz in { -1, 1 } do
		put("Walls", "Wall_Corner", sx * EX, ground(sx * EX, sz * WZ) - 0.5, sz * WZ, rng:NextNumber(0, 6.28), 1.0)
	end
end

-- spots to keep clear: keeps, crystal nodes, the Heart, Wildkin dens, the road
local avoid = {}
for _, t in Game.Teams do
	table.insert(avoid, { pos = t.keep, r = 22 })
end
for _, r in Game.Resources do
	table.insert(avoid, { pos = r.pos, r = 5 })
end
table.insert(avoid, { pos = Vector3.zero, r = 16 })
for _, c in Game.Wildkin.camps do
	table.insert(avoid, { pos = c.pos, r = 9 })
end
local function free(x: number, z: number, margin: number?): boolean
	if math.abs(z - roadZ(x)) < 9 + (margin or 0) or math.abs(x) > L - 3 then
		return false
	end
	for _, a in avoid do
		if (Vector3.new(x, 0, z) - a.pos).Magnitude < a.r + (margin or 0) then
			return false
		end
	end
	return true
end
local function light(parent: BasePart, color: Color3, range: number, brightness: number)
	local l = Instance.new("PointLight")
	l.Color, l.Range, l.Brightness, l.Shadows = color, range, brightness, false
	l.Parent = parent
end

-- 2b. brush: bright tall-grass patches along the lane sides and tucked beside the crystal nodes
local function brush(name: string, x: number, z: number, s: number?)
	put("Brush", name, x, ground(x, z), z, rng:NextNumber(0, 6.28), s or rng:NextNumber(0.9, 1.25))
end
for _, side in { -1, 1 } do
	local x = -L + 14 + rng:NextNumber(0, 12)
	while x < L - 14 do
		local z = side * (W - rng:NextNumber(2.5, 6))
		if free(x, z, 1) then
			brush("Brush_A", x, z)
			brush("Brush_B", x + rng:NextNumber(-4.5, 4.5), z + side * rng:NextNumber(0.5, 2.5) * -1)
		end
		x += rng:NextNumber(30, 44)
	end
	local wx = -L + 8 + rng:NextNumber(0, 10) -- tall brush at the foot of the wall
	while wx < L - 8 do
		if math.abs(wx) < L - 6 then
			put("Brush", "Brush_Tall", wx, ground(wx, side * (W + 1.5)), side * (W + 1.5), rng:NextNumber(0, 6.28), rng:NextNumber(0.85, 1.1))
		end
		wx += rng:NextNumber(48, 64)
	end
end
for i, r in Game.Resources do
	if math.abs(r.pos.Z) > 10 then
		local out = if r.pos.Z > 0 then 1 else -1
		for k = 1, 2 do
			local x, z = r.pos.X + (k == 1 and -4.5 or 4.5), r.pos.Z + out * rng:NextNumber(5.5, 7)
			if math.abs(z) < W - 1 then
				brush("Brush_B", x, z, rng:NextNumber(0.9, 1.15))
			end
		end
	end
end

-- 2c. landmarks: braziers flanking each base, rune stones along the lane edge, obelisks near the Heart
local FIRE, RUNE = Color3.fromRGB(255, 170, 70), Color3.fromRGB(120, 255, 235)
local function brazier(x: number, z: number)
	local y = ground(x, z)
	local stone = put("Landmarks", "Brazier_Stone", x, y, z, rng:NextNumber(0, 6.28), 1.0)
	local flame = put("Landmarks", "Brazier_Flame", x, y, z, 0, 1.0)
	light(flame, FIRE, 13, 0.7)
	return stone
end
for _, t in Game.Teams do
	local fwd = if t.keep.X < 0 then 1 else -1
	for _, dx in { 10, 26 } do
		for _, sz in { -1, 1 } do
			brazier(t.keep.X + fwd * dx, sz * 15)
		end
	end
end
for i = 1, 14 do -- rune stones, alternating sides, face the lane
	local side = if i % 2 == 0 then 1 else -1
	local x = -L + 18 + (i - 1) * (2 * L - 36) / 13 + rng:NextNumber(-3, 3)
	local z = side * (W - 3.5)
	if free(x, z, 2) then
		local y = ground(x, z)
		local yaw = if side > 0 then math.pi else 0
		put("Landmarks", "RuneStone_Stone", x, y, z, yaw, 1.1)
		put("Landmarks", "RuneStone_Glow", x, y, z, yaw, 1.1)
	end
end
for _, sx in { -1, 1 } do
	for _, sz in { -1, 1 } do
		local x, z = sx * 34, sz * 33
		local y = ground(x, z)
		put("Landmarks", "Obelisk_Stone", x, y, z, rng:NextNumber(0, 6.28), 1.0)
		local g = put("Landmarks", "Obelisk_Glow", x, y, z, 0, 1.0)
		light(g, RUNE, 15, 0.6)
	end
end

-- 2d. chunky trees behind the walls
local treeNames = { "Tree_Round", "Tree_Pine", "Tree_Twisted" }
for _, side in { -1, 1 } do
	local x = -L + rng:NextNumber(0, 14)
	while x < L + 6 do
		local z = side * rng:NextNumber(W + 17, W + 30)
		put("Trees", treeNames[rng:NextInteger(1, 3)], x, ground(x, z) - 0.3, z, rng:NextNumber(0, 6.28), rng:NextNumber(1.0, 1.45))
		x += rng:NextNumber(20, 34)
	end
end

-- ---------------------------------------------------------------- 3. clashing world-art props
local replaced = models:FindFirstChild("_Replaced")
local clash = replaced:FindFirstChild("PropsClash_old") or Instance.new("Folder")
clash.Name = "PropsClash_old"
clash.Parent = replaced
local moved = 0
local function posOf(i: Instance): Vector3?
	if i:IsA("BasePart") then
		return i.Position
	elseif i:IsA("Model") then
		return i:GetPivot().Position
	end
	return nil
end
for _, folder in map.Props:GetChildren() do
	if folder.Name ~= "Lane" then
		for _, c in folder:GetChildren() do
			local p = posOf(c)
			if p and (folder.Name == "Edge" or (math.abs(p.Z) >= W - 1 and math.abs(p.Z) <= W + 19 and math.abs(p.X) <= EX + 12)) then
				c.Parent = clash
				moved += 1
			end
		end
	end
end
game:GetService("ChangeHistoryService"):SetWaypoint("Territory kit")
return string.format("Territory: %d MeshParts (walls %d, brush %d, landmarks %d, trees %d); %d props moved to _Replaced.PropsClash_old | new ids: %s",
	count, #groups.Walls:GetChildren(), #groups.Brush:GetChildren(), #groups.Landmarks:GetChildren(), #groups.Trees:GetChildren(), moved,
	HttpService:JSONEncode(fresh))
