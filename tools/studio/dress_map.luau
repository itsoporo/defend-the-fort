--!strict
-- Authoring script (Studio Edit datamodel, command bar or MCP execute_luau): dresses the lane from
-- Config.Game so it follows the map constants. Rebuilds two folders and touches nothing else:
--   Workspace.Map.Heart       the mid-map landmark: a rune dais under the rich mana crystal and a ring
--                             of standing stones, kept off the road and clear of every crystal node
--   Workspace.Map.Props.Lane  unit-scale clutter (fences, carts, crates, banners, waymarkers, tufts,
--                             rocks) along the lane edges and the road side, never on the walking line
-- Every prop is a clone of a MeshPart in ReplicatedStorage.Assets.Models.Props, anchored and with
-- CanCollide / CanQuery / CanTouch off, so it never blocks units or clicks. Deterministic (fixed seed).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Game = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("Game")) :: any

local PROPS = (ReplicatedStorage :: any).Assets.Models.Props -- place-only content, not in the sourcemap
local L, W = Game.Map.halfLength, Game.Map.halfWidth
local KEEP_X = Game.Teams[2].keep.X
local rng = Random.new(1207)

-- same road centre line as tools/studio/build_terrain.luau
local function roadZ(x: number): number
	return 5 * math.sin(2 * math.pi * x / KEEP_X) + 1 * math.noise(x / 23, 0.3, 2.2)
end

local function folder(name: string, parent: Instance): Folder
	local old = parent:FindFirstChild(name)
	if old then
		old:Destroy()
	end
	local f = Instance.new("Folder")
	f.Name = name
	f.Parent = parent
	return f
end

-- clone prop `name`, scaled by `scale`, standing on the ground (Y = 0) at x, z
local function place(parent: Instance, name: string, x: number, z: number, yaw: number, scale: number, tilt: number?, sink: number?): MeshPart
	local p = (PROPS:FindFirstChild(name) :: MeshPart):Clone()
	p.Size *= scale
	p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch = true, false, false, false
	p.CFrame = CFrame.new(x, p.Size.Y / 2 - (sink or 0.05), z) * CFrame.Angles(0, yaw, 0) * CFrame.Angles(tilt or 0, 0, (tilt or 0) * 0.5)
	p.Parent = parent
	return p
end

-- spots the clutter must leave alone: keeps (courtyard and gate), crystal nodes, the Heart, Wildkin dens
local avoid: { { pos: Vector3, r: number } } = {}
for _, t in Game.Teams do
	table.insert(avoid, { pos = t.keep, r = 24 })
end
for _, r in Game.Resources do
	table.insert(avoid, { pos = r.pos, r = 8 })
end
table.insert(avoid, { pos = Vector3.zero, r = 18 })
for _, c in Game.Wildkin.camps do
	table.insert(avoid, { pos = c.pos, r = 12 })
end
local function free(x: number, z: number): boolean
	if math.abs(z - roadZ(x)) < 9 or math.abs(x) > L - 2 then
		return false
	end
	for _, a in avoid do
		if (Vector3.new(x, 0, z) - a.pos).Magnitude < a.r then
			return false
		end
	end
	return true
end

-- The Heart ---------------------------------------------------------------------------------------
local map = workspace:WaitForChild("Map")
local heart = folder("Heart", map)
local dais = place(heart, "HeartDais", 0, 0, 0, 1.05, 0, 0.62) -- sunk so only ~0.4 studs stand proud
local glow = Instance.new("PointLight")
glow.Color, glow.Range, glow.Brightness, glow.Shadows = Color3.fromRGB(110, 175, 255), 16, 1.2, false
glow.Parent = dais
-- 8 stones on a ring; angles keep them off the road (|z| > 7) and > 6 studs from the rich veins
local RING = 14
for i, deg in { 45, 70, 110, 135, -45, -70, -110, -135 } do
	local a = math.rad(deg)
	local x, z = RING * math.cos(a), RING * math.sin(a)
	for _, r in Game.Resources do
		assert((Vector3.new(x, 0, z) - r.pos).Magnitude > 6, "Heart stone too close to a crystal node")
	end
	assert(math.abs(z - roadZ(x)) > 6, "Heart stone on the road")
	local broken = i == 3 or i == 8
	local face = math.atan2(-x, -z) -- carved face toward the crystal
	place(heart, if broken then "HeartStoneBroken" else "HeartStone", x, z, face + rng:NextNumber(-0.25, 0.25),
		if broken then 1.5 else rng:NextNumber(1.45, 1.75), rng:NextNumber(-0.06, 0.06), 0.2)
end

-- Lane clutter ------------------------------------------------------------------------------------
local props = map:WaitForChild("Props")
local lane = folder("Lane", props)
local count = 0
local function try(name: string, x: number, z: number, yaw: number, scale: number, tilt: number?): boolean
	if not free(x, z) then
		return false
	end
	place(lane, name, x, z, yaw, scale, tilt)
	count += 1
	return true
end

-- waymarkers every 30 studs, alternating road sides, 10 studs off the centre line
local side = 1
for x = -KEEP_X + 30, KEEP_X - 30, 30 do
	try("Waymarker", x, roadZ(x) + side * 10, rng:NextNumber(-0.4, 0.4) + (if side > 0 then math.pi else 0), 1.35)
	side = -side
end
-- fence runs along both lane edges, with gaps; a run is 2-4 rails end to end
for _, s in { -1, 1 } do
	local x = -L + 20 + rng:NextNumber(0, 10)
	while x < L - 20 do
		local n = rng:NextInteger(2, 4)
		local z = s * (W - rng:NextNumber(3, 6))
		for k = 0, n - 1 do
			try("Fence", x + k * 2.6, z + rng:NextNumber(-0.3, 0.3), rng:NextNumber(-0.08, 0.08), 1.1, if k == n - 1 then 0.12 else 0)
		end
		x += n * 2.6 + rng:NextNumber(18, 34)
	end
end
-- a cart and a few supply piles and broken banners per side, by the lane edge
for _, s in { -1, 1 } do
	for _, cx in { -0.62, 0.38 } do
		try("Cart", cx * L * s, s * (W - 9), rng:NextNumber(0, 2 * math.pi), 1)
	end
	for i = 1, 4 do
		local x = rng:NextNumber(-L + 30, L - 30)
		local z = s * (W - rng:NextNumber(6, 12))
		if try("Crates", x, z, rng:NextNumber(0, 2 * math.pi), rng:NextNumber(0.95, 1.15)) and i % 2 == 0 then
			try("Crates", x + 2.2, z + rng:NextNumber(-1, 1), rng:NextNumber(0, 2 * math.pi), 0.8)
		end
	end
	for _ = 1, 4 do
		try("Banner", rng:NextNumber(-L + 25, L - 25), s * (W - rng:NextNumber(4, 14)), rng:NextNumber(0, 2 * math.pi), rng:NextNumber(1, 1.2), rng:NextNumber(-0.15, 0.15))
	end
end
-- grass tufts and small rocks: thick near the lane edges, sparse up to the road side
for _ = 1, 260 do
	local x = rng:NextNumber(-L + 4, L - 4)
	local edge = rng:NextNumber() < 0.7
	local z = if edge then (if rng:NextNumber() < 0.5 then -1 else 1) * (W - rng:NextNumber(-2, 10)) else rng:NextNumber(-W, W)
	if rng:NextNumber() < 0.78 then
		try("Tuft", x, z, rng:NextNumber(0, 2 * math.pi), rng:NextNumber(0.8, 1.3))
	else
		try("Rocks", x, z, rng:NextNumber(0, 2 * math.pi), rng:NextNumber(0.7, 1.3))
	end
end

return string.format("Heart: %d parts, Lane: %d props", #heart:GetChildren(), count)
