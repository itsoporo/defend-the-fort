--!strict
-- Arrows that hit a unit or structure stay in it for 4-6 s, then fade. The flying arrow Part is handed over here
-- (Stuck.stick) and follows the part it hit: every frame it is moved to target.CFrame * the offset it landed at (all
-- parts in this game are anchored and moved with BulkMoveTo, so a Weld would not follow; this is the same thing).
-- Cleaned up when the lifetime ends, the owner (unit root / structure root) is destroyed, or the hit part leaves the
-- Workspace (a pooled rig is parked with Parent = nil, a garrisoned unit's rig too). Parts go back to `free`.
-- Caps: 8 per owner, 200 in total (the oldest is recycled).

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local MAX_TOTAL = 200
local MAX_PER_OWNER = 8
local LIFE_MIN, LIFE_MAX = 4, 6
local FADE = 0.9 -- s of fading at the end
local LENGTH = 1.3 -- drawn shorter than in flight
local SINK = 0.35 -- studs of the shaft that are inside the body
local PARKED = CFrame.new(0, -500, 0)
local FLIGHT_SIZE = Vector3.new(0.15, 0.15, 1.8)
local STRUCTURE_PARTS_TTL = 10 -- s a structure's list of visible parts is reused (tier-ups re-skin walls)

type Stuck = { part: Part, target: BasePart, owner: BasePart, offset: CFrame, dies: number, shown: number }

local Stuck = {}

local rng = Random.new()
local list: { Stuck } = {}
local counts: { [Instance]: number } = setmetatable({}, { __mode = "k" }) :: any
local structureParts: { [Instance]: { at: number, parts: { BasePart } } } = setmetatable({}, { __mode = "k" }) :: any
local free: { Part } = {}
local moveParts: { BasePart } = {}
local moveCFrames: { CFrame } = {}
local started = false

-- Where released arrow Parts go (the controller's flight pool, so one Part serves flight and rest).
function Stuck.init(pool: { Part })
	free = pool
end

-- The drawn parts of a structure (its root is an invisible footprint box).
function Stuck.visibleParts(root: BasePart): { BasePart }
	local c = structureParts[root]
	if c and os.clock() - c.at < STRUCTURE_PARTS_TTL then
		return c.parts
	end
	local parts: { BasePart } = {}
	for _, d in root:GetDescendants() do
		if d:IsA("BasePart") and d.Transparency < 0.9 then
			table.insert(parts, d)
		end
	end
	structureParts[root] = { at = os.clock(), parts = parts }
	return parts
end

-- First point where the ray origin + dir * t (t >= 0) enters the box of `p`, as a distance t; nil on a miss.
local function boxHit(p: BasePart, origin: Vector3, dir: Vector3): number?
	local cf = p.CFrame
	local o, d, h = cf:PointToObjectSpace(origin), cf:VectorToObjectSpace(dir), p.Size / 2
	local tmin: number, tmax: number = -math.huge, math.huge
	for _, axis in { "X", "Y", "Z" } do
		local oa, da, ha = (o :: any)[axis] :: number, (d :: any)[axis] :: number, (h :: any)[axis] :: number
		if math.abs(da) < 1e-6 then
			if math.abs(oa) > ha then
				return nil
			end
		else
			local t1, t2 = (-ha - oa) / da, (ha - oa) / da
			tmin = math.max(tmin, math.min(t1, t2))
			tmax = math.min(tmax, math.max(t1, t2))
		end
	end
	if tmin <= tmax and tmax > 0 then
		return math.max(tmin, 0)
	end
	return nil
end

local function release(i: number)
	local s = list[i]
	counts[s.owner] = (counts[s.owner] or 1) - 1
	s.part.Size = FLIGHT_SIZE
	s.part.Transparency = 0
	s.part.CFrame = PARKED
	table.insert(free, s.part)
	list[i] = list[#list]
	list[#list] = nil
end

-- Frees the oldest arrow (of `owner` when given, else of all).
local function evict(owner: Instance?)
	-- list is not ordered after swap-removes, so look for the soonest-to-expire instead of "oldest"
	local best, bestDies = 0, math.huge
	for i, s in list do
		if (not owner or s.owner == owner) and s.dies < bestDies then
			best, bestDies = i, s.dies
		end
	end
	if best > 0 then
		release(best)
	end
end

local function step()
	local n = #list
	if n == 0 then
		return
	end
	local now = os.clock()
	table.clear(moveParts)
	table.clear(moveCFrames)
	for i = n, 1, -1 do
		local s = list[i]
		if now >= s.dies or s.owner.Parent == nil or s.owner:GetAttribute("State") == "Dead" or not s.target:IsDescendantOf(Workspace) then
			release(i)
		else
			table.insert(moveParts, s.part)
			table.insert(moveCFrames, s.target.CFrame * s.offset)
			local left = s.dies - now
			if left < FADE then
				local t = math.floor((1 - left / FADE) * 8) / 8
				if t ~= s.shown then
					s.shown = t
					s.part.Transparency = t
				end
			end
		end
	end
	if #moveParts > 0 then
		Workspace:BulkMoveTo(moveParts, moveCFrames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

-- An arrow flying along `dir` reaches `owner` (a unit root or a structure root) whose drawn parts are `parts`.
-- Returns true when the Part was taken over (it stays in the target), false when the caller keeps it.
function Stuck.stick(part: Part, owner: BasePart, parts: { BasePart }, dir: Vector3): boolean
	if owner.Parent == nil or next(parts) == nil or dir.Magnitude < 1e-3 then
		return false
	end
	dir = dir.Unit
	local centre, size = owner.Position, owner.Size
	local right = dir:Cross(Vector3.yAxis)
	right = if right.Magnitude > 1e-3 then right.Unit else Vector3.xAxis
	local best: BasePart?, bestT = nil, math.huge
	local point = centre
	for attempt = 1, 2 do -- a random spot on the body; if that misses every part, straight at the middle
		local jitter = Vector3.zero
		if attempt == 1 then
			jitter = right * rng:NextNumber(-0.3, 0.3) * math.max(size.X, size.Z) + Vector3.yAxis * rng:NextNumber(-0.25, 0.3) * size.Y
		end
		local origin = centre + jitter - dir * 60
		for _, p in parts do
			local t = if p.Parent then boxHit(p, origin, dir) else nil
			if t and t < bestT then
				best, bestT = p, t
			end
		end
		if best then
			point = origin + dir * bestT
			break
		end
	end
	if not best then
		return false
	end
	if (counts[owner] or 0) >= MAX_PER_OWNER then
		evict(owner)
	end
	if #list >= MAX_TOTAL then
		evict(nil)
	end
	local cf = CFrame.lookAlong(point - dir * (LENGTH / 2 - SINK), dir)
	part.Size = Vector3.new(FLIGHT_SIZE.X, FLIGHT_SIZE.Y, LENGTH)
	part.CFrame = cf
	counts[owner] = (counts[owner] or 0) + 1
	table.insert(list, {
		part = part, target = best, owner = owner, offset = best.CFrame:ToObjectSpace(cf),
		dies = os.clock() + rng:NextNumber(LIFE_MIN, LIFE_MAX), shown = 0,
	})
	if not started then
		started = true
		RunService.PreRender:Connect(step)
	end
	return true
end

return Stuck
