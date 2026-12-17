--!strict
-- A structure that has just been placed (a new site in Workspace.Structures) puffs dust at its base and settles:
-- the model grows from squashed and fat to full size with an overshoot over ~0.35 s (client-side Size/CFrame only,
-- restored exactly at the end). Structures that were already there when the client joined are left alone.

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Fx = require(script.Parent.Fx)

local TIME = 0.35
local JOIN_GRACE = 4 -- s after start during which new children are the world loading, not placements
local MAX_PARTS = 40

type Piece = { part: BasePart, size: Vector3, local_: CFrame }
type Job = { root: BasePart, base: CFrame, pieces: { Piece }, t0: number }

local Placement = {}

local jobs: { Job } = {}
local startedAt = 0
local moveParts: { BasePart } = {}
local moveCFs: { CFrame } = {}

-- easeOutBack: 0 -> 1 with an overshoot of ~10%
local function back(t: number): number
	local c1, c3 = 1.2, 2.2
	local u = t - 1
	return 1 + c3 * u * u * u + c1 * u * u
end

local function settle(root: BasePart)
	local list: { BasePart } = {}
	for _, d in root:GetDescendants() do
		if d:IsA("BasePart") and #list < MAX_PARTS then
			table.insert(list, d)
		end
	end
	table.insert(list, root)
	local base = root.CFrame * CFrame.new(0, -root.Size.Y / 2, 0) -- ground under the footprint
	local pieces: { Piece } = {}
	for _, p in list do
		table.insert(pieces, { part = p, size = p.Size, local_ = base:ToObjectSpace(p.CFrame) })
	end
	table.insert(jobs, { root = root, base = base, pieces = pieces, t0 = os.clock() })
end

local function step()
	local now = os.clock()
	local n = 0
	table.clear(moveParts)
	table.clear(moveCFs)
	local i = 1
	while i <= #jobs do
		local job = jobs[i]
		local t = (now - job.t0) / TIME
		local done = t >= 1 or not job.root.Parent
		local sy = if done then 1 else 0.3 + 0.7 * back(t)
		local sxz = if done then 1 else 1 + (1 - math.min(sy, 1)) * 0.45 + math.max(sy - 1, 0) * -1.2
		for _, p in job.pieces do
			if p.part.Parent then
				local lp = p.local_.Position
				p.part.Size = p.size * Vector3.new(sxz, sy, sxz)
				n += 1
				moveParts[n] = p.part
				moveCFs[n] = job.base * CFrame.new(lp.X * sxz, lp.Y * sy, lp.Z * sxz) * p.local_.Rotation
			end
		end
		if done then
			jobs[i] = jobs[#jobs]
			jobs[#jobs] = nil
		else
			i += 1
		end
	end
	if n > 0 then
		Workspace:BulkMoveTo(moveParts, moveCFs, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

local function onAdded(child: Instance)
	if not child:IsA("BasePart") or os.clock() - startedAt < JOIN_GRACE then
		return
	end
	task.defer(function() -- attributes and the prefab's children arrive with the part
		if child.Parent == nil or child:GetAttribute("Built") ~= false then
			return -- the keep, or a finished structure that appears whole (e.g. an upgrade in place)
		end
		local size = child.Size
		local ground = child.Position - Vector3.new(0, size.Y / 2, 0)
		local isWall = child:GetAttribute("TypeId") == "Wall"
		local puffs = if isWall and size.X > 12 then 3 else 1
		local along = child.CFrame.RightVector
		for k = 1, puffs do
			local at = ground + along * ((k - (puffs + 1) / 2) * size.X / puffs) + Vector3.new(0, 0.25, 0)
			Fx.play("Dust", at, { scale = math.clamp(math.max(size.X, size.Z) / (4 * puffs), 0.5, 1.6), count = 0.6 })
		end
		settle(child)
	end)
end

function Placement.start()
	startedAt = os.clock()
	local folder = Workspace:WaitForChild("Structures")
	folder.ChildAdded:Connect(onAdded)
	RunService.PreRender:Connect(step)
end

return Placement
