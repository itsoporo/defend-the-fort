--!strict
-- The Heart on the ground: a ring of thin glowing segments around its dais that fills clockwise from the north
-- in the colour of the team pulling it (MatchState.HeartClaimant / HeartProgress). Full = that team holds it.
-- Client-only parts, no billboard: it reads as a circle painted on the map.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Looks = require(script.Parent.Parent.Render.UnitLooks)

local SEGMENTS = 64
local WIDTH, HEIGHT = 0.5, 0.12 -- studs: how thick the outline is
local DIM, LIT = 0.8, 0.1 -- transparency of an empty / filled segment
local EMPTY = Color3.fromRGB(200, 205, 220)

local HeartRing = {}

function HeartRing.start()
	local state = ReplicatedStorage:WaitForChild("MatchState")
	-- around the Heart's dais (the mesh at the map centre), not the whole capture area
	local map = Workspace:WaitForChild("Map", 10)
	local heart = map and map:FindFirstChild("Heart")
	local dais = heart and heart:FindFirstChild("HeartDais")
	local radius = if dais and dais:IsA("BasePart") then math.max(dais.Size.X, dais.Size.Z) / 2 + 1.2 else 7.5
	local folder = Instance.new("Folder")
	folder.Name = "HeartRing"
	folder.Parent = Workspace

	local ignore: { Instance } = { folder }
	for _, name in { "Units", "Structures", "UnitRender" } do
		local f = Workspace:FindFirstChild(name)
		if f then
			table.insert(ignore, f)
		end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore

	local segs: { BasePart } = {}
	local len = 2 * math.pi * radius / SEGMENTS
	local function ground(x: number, z: number): number
		local hit = Workspace:Raycast(Vector3.new(x, 200, z), Vector3.new(0, -400, 0), params)
		return if hit then hit.Position.Y else 0
	end
	local function lay() -- (re)seat every segment on the ground
		for i = 1, SEGMENTS do
			local a0, a1 = (i - 1) / SEGMENTS * 2 * math.pi - math.pi / 2, i / SEGMENTS * 2 * math.pi - math.pi / 2
			local am = (a0 + a1) / 2
			local x, z = math.cos(am) * radius, math.sin(am) * radius
			local seg = segs[i]
			if not seg then
				seg = Instance.new("Part")
				seg.Anchored, seg.CanCollide, seg.CanQuery, seg.CanTouch, seg.CastShadow = true, false, false, false, false
				seg.Material = Enum.Material.Neon
				seg.Size = Vector3.new(WIDTH, HEIGHT, len * 1.04)
				seg.Parent = folder
				segs[i] = seg
			end
			local at = Vector3.new(x, ground(x, z) + 0.25, z)
			seg.CFrame = CFrame.lookAt(at, at + Vector3.new(-math.sin(am), 0, math.cos(am)))
		end
	end
	lay()
	task.delay(4, lay) -- the map may still be streaming in at first

	local shown = ""
	RunService.Heartbeat:Connect(function()
		local claimant = (state:GetAttribute("HeartClaimant") :: number?) or 0
		local progress = (state:GetAttribute("HeartProgress") :: number?) or 0
		local key = `{claimant}:{progress}`
		if key == shown then
			return
		end
		shown = key
		local color = Looks.TeamColor[claimant] or EMPTY
		local lit = if claimant == 0 then 0 else math.floor(progress * SEGMENTS + 0.5)
		for i, seg in segs do
			local on = i <= lit
			seg.Color = if on then color else EMPTY
			seg.Transparency = if on then LIT else DIM
		end
	end)
end

return HeartRing
