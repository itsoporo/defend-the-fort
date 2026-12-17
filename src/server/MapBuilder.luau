-- Puts the match pieces on the map. The battlefield itself (terrain, mountains, props, lighting)
-- is authored in the place (tools/studio/build_terrain.luau); this only clones the keeps and
-- crystal nodes from ReplicatedStorage.Assets.Models. Prefab = invisible root part (the footprint,
-- carries the entity attributes) with the visible mesh inside it.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = require(ReplicatedStorage:WaitForChild("Shared").Config.Game)

local MapBuilder = {}

local function spawn(prefab: BasePart, cf: CFrame): BasePart
	local part = prefab:Clone()
	local old, new = part.CFrame, cf * CFrame.new(0, part.Size.Y / 2, 0)
	for _, d in part:GetDescendants() do
		if d:IsA("BasePart") then
			d.CFrame = new * old:ToObjectSpace(d.CFrame)
		end
	end
	part.CFrame = new
	return part
end

function MapBuilder.build()
	local models = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Models")
	local map = { keeps = {}, statues = {}, resources = {} }
	for teamId, def in Game.Teams do
		-- gate (-Z, the prefab's front) toward the enemy
		local enemy = Game.Teams[teamId == 1 and 2 or 1].keep
		map.keeps[teamId] = spawn(models.Structures["Keep" .. teamId], CFrame.lookAt(def.keep, enemy))
		-- the Statue faces the enemy too; a plain plinth until Statue<N> exists (tools/studio/bake_statues.luau)
		local statue = models.Structures:FindFirstChild("Statue" .. teamId)
		if not (statue and statue:IsA("BasePart")) then
			local plinth = Instance.new("Part")
			plinth.Size = Vector3.new(5, 12, 5)
			plinth.Anchored = true
			plinth.Material = Enum.Material.Marble
			statue = plinth
		end
		map.statues[teamId] = spawn(statue :: BasePart, CFrame.lookAt(def.statue, enemy))
	end
	for i, def in Game.Resources do
		local prefab = models.Resources[def.type .. (def.rich and "Rich" or "")]
		table.insert(map.resources, { part = spawn(prefab, CFrame.new(def.pos) * CFrame.Angles(0, i * 2.4, 0)), def = def })
	end
	return map
end

return MapBuilder
