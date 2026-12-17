--!strict
-- A structure shakes on every hit it takes (not only when destroyed): ~0.2 s damped wobble about its base, amplitude
-- scaled by the share of MaxHP lost. Like Vfx/Destruction, the client moves the structure's visible parts itself with one
-- BulkMoveTo per frame. Every frame the pose is root.CFrame * (rest relative to the root) * the wobble, so nothing
-- drifts and the last frame is exactly the rest pose. A second hit while shaking refreshes the same job (no new tables).
-- Not for unfinished sites (Built == false) or a structure at 0 HP (Destruction owns those: Shake.cancel before it).

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Stuck = require(script.Parent.Stuck)

local DURATION = 0.22 -- s
local FREQ = 12 -- Hz
local MAX_JOBS = 16
local MAX_PARTS = 40
local rng = Random.new()

type Job = { root: BasePart, parts: { BasePart }, rel: { CFrame }, t0: number, amp: number, dir: Vector3 }

local Shake = {}

local jobs: { Job } = {}
local byRoot: { [BasePart]: Job } = {}
local moveParts: { BasePart } = {}
local moveCFs: { CFrame } = {}
local started = false

local function pose(job: Job, w: number)
	local root = job.root
	local pivot = root.CFrame * CFrame.new(0, -root.Size.Y / 2, 0)
	local offset = CFrame.identity
	if w ~= 0 then
		local perp = Vector3.yAxis:Cross(job.dir)
		offset = CFrame.new(job.dir * (job.amp * w)) * CFrame.fromAxisAngle(perp, job.amp * w * 0.07)
	end
	local base = pivot * offset * pivot:Inverse() * root.CFrame
	for i, p in job.parts do
		if p.Parent then
			table.insert(moveParts, p)
			table.insert(moveCFs, base * job.rel[i])
		end
	end
end

local function finish(i: number)
	local job = jobs[i]
	byRoot[job.root] = nil
	jobs[i] = jobs[#jobs]
	jobs[#jobs] = nil
end

local function step()
	if #jobs == 0 then
		return
	end
	local now = os.clock()
	table.clear(moveParts)
	table.clear(moveCFs)
	for i = #jobs, 1, -1 do
		local job = jobs[i]
		local t = (now - job.t0) / DURATION
		if not job.root.Parent then
			finish(i)
		elseif t >= 1 then
			pose(job, 0) -- exactly the rest pose
			finish(i)
		else
			pose(job, math.sin(t * DURATION * FREQ * 2 * math.pi) * (1 - t) ^ 2)
		end
	end
	if #moveParts > 0 then
		Workspace:BulkMoveTo(moveParts, moveCFs, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

-- `root` (a structure's root part) lost `share` of its MaxHP.
function Shake.hit(root: BasePart, share: number)
	if root:GetAttribute("Built") == false or (root:GetAttribute("HP") :: number? or 1) <= 0 then
		return
	end
	local amp = math.clamp(0.05 + share * 1.5, 0.05, 0.28)
	local job = byRoot[root]
	if job then
		job.amp = math.max(amp, job.amp * (1 - (os.clock() - job.t0) / DURATION)) -- keep the bigger of what is left and the new one
		job.t0 = os.clock()
		return
	end
	if #jobs >= MAX_JOBS then
		return
	end
	local parts: { BasePart } = {}
	local rel: { CFrame } = {}
	local inv = root.CFrame:Inverse()
	for _, p in Stuck.visibleParts(root) do
		if p.Parent and #parts < MAX_PARTS then
			table.insert(parts, p)
			table.insert(rel, inv * p.CFrame)
		end
	end
	if #parts == 0 then
		return
	end
	local a = rng:NextNumber(0, 2 * math.pi)
	job = { root = root, parts = parts, rel = rel, t0 = os.clock(), amp = amp, dir = Vector3.new(math.cos(a), 0, math.sin(a)) }
	byRoot[root] = job
	table.insert(jobs, job :: Job)
	if not started then
		started = true
		RunService.PreRender:Connect(step)
	end
end

-- Puts the structure back at rest at once (call before Destruction takes over its parts).
function Shake.cancel(root: BasePart)
	local job = byRoot[root]
	if not job then
		return
	end
	table.clear(moveParts)
	table.clear(moveCFs)
	pose(job, 0)
	Workspace:BulkMoveTo(moveParts, moveCFs, Enum.BulkMoveMode.FireCFrameChanged)
	finish(table.find(jobs, job) :: number)
end

return Shake
