--!nocheck
-- Builds the two hero Statue prefabs at ReplicatedStorage.Assets.Models.Structures.Statue1 / Statue2
-- (place-only content, not synced by Rojo) from the Blender-modelled pieces in assets/statue/
-- (tools/blender/statue/build_statue.py). Run in Edit mode via execute_luau, then save the place.
--
-- Mesh transport: Open Cloud upload (open_cloud_invoke) is broken here ("x-api-key too long"), so the meshes are
-- built in Studio as EditableMeshes from assets/statue/mesh_data.json and published once as Mesh assets with
-- AssetService:CreatePlatformContentAsync (works from the command bar / MCP under the asset:write permission).
-- The data is fetched from a local server (Studio's HTTP allowlist needs 127.0.0.1, port 80, no ports in the list):
--     python -m http.server 80 --bind 127.0.0.1        (from the repo root)
-- The returned asset ids are cached in assets/statue/mesh_ids.json (piece name -> {sig, id}); a piece whose
-- geometry signature is unchanged reuses its id, so re-running does not upload again. Run this script with
--     loadstring(game:GetService("HttpService"):GetAsync("http://127.0.0.1/tools/studio/bake_statues.luau"))()
-- It returns the JSON of any NEW ids: merge them into mesh_ids.json.
--
-- Same prefab shape as the keeps: an invisible root Part (the 6 x H x 6 footprint, carries the entity
-- attributes at runtime) with the visible parts inside, authored in ground space (y = 0 at the plinth foot).
-- Sim.start / MapBuilder place them at Game.Teams[n].statue facing the enemy (-Z is the front).
-- The previous prefab is moved to Assets.Models._Replaced as Statue<N>_old.

local HttpService = game:GetService("HttpService")
local AssetService = game:GetService("AssetService")
local Models = game.ReplicatedStorage.Assets.Models
local Structures = Models.Structures
local BASE = "http://127.0.0.1/assets/statue/"

local data = HttpService:JSONDecode(HttpService:GetAsync(BASE .. "mesh_data.json"))
local manifest = HttpService:JSONDecode(HttpService:GetAsync(BASE .. "manifest.json"))
local H = manifest.footprint[2]

local replaced = Models:FindFirstChild("_Replaced")
if not replaced then
	replaced = Instance.new("Folder")
	replaced.Name = "_Replaced"
	replaced.Parent = Models
end

local okIds, idsRaw = pcall(HttpService.GetAsync, HttpService, BASE .. "mesh_ids.json")
local known = okIds and HttpService:JSONDecode(idsRaw) or {}
local fresh = {}

local function signature(piece): string
	local sum = 0
	for _, x in piece.v do
		sum += x
	end
	return string.format("%d:%d:%.2f", #piece.v, #piece.f, sum)
end

-- Content for one dumped piece: the cached asset, or a new Mesh asset built from an EditableMesh (recentred on
-- its bounding-box centre; flat colours and face normals)
local function meshContent(name, piece, palette): Content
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
	for i, hex in palette do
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

local function meshPart(name, piece, palette): MeshPart
	local mp = AssetService:CreateMeshPartAsync(meshContent(name, piece, palette), { CollisionFidelity = Enum.CollisionFidelity.Box })
	mp.CFrame = CFrame.new(piece.o[1], piece.o[2], piece.o[3])
	return mp
end

local out = {}
for team = 1, 2 do
	local name = "Statue" .. team
	local old = Structures:FindFirstChild(name)
	if old and old:FindFirstChildWhichIsA("MeshPart") then
		old:Destroy() -- a previous run of this script: nothing to archive
	elseif old then
		local stale = replaced:FindFirstChild(name .. "_old")
		if stale then
			stale:Destroy()
		end
		old.Name = name .. "_old"
		old.Parent = replaced
	end
	local root = Instance.new("Part")
	root.Name = name
	root.Size = Vector3.new(6, H, 6)
	root.CFrame = CFrame.new(0, H / 2, 0) -- ground space: y measured from the foot of the plinth
	root.Anchored, root.CanCollide, root.CanTouch, root.CanQuery, root.Transparency = true, false, false, true, 1
	for _, p in manifest.pieces do
		if p.team == team then
			local mp = meshPart(p.name, data.pieces[p.name], data.palette)
			mp.Name = p.piece
			mp.Color = Color3.new(1, 1, 1)
			mp.Material = Enum.Material[p.material]
			mp.Anchored, mp.CanCollide, mp.CanTouch, mp.CanQuery, mp.CastShadow = true, false, false, false, true
			mp.Massless = true
			mp.Parent = root
		end
	end
	root.Parent = Structures
	table.insert(out, `{name}: {#root:GetChildren()} meshes`)
end
return table.concat(out, " | ") .. " | new ids: " .. HttpService:JSONEncode(fresh)
