--!strict
-- A destroyed structure shakes, then crumbles: the server keeps its part for 3 s after the Death event, so the
-- client animates that very model (client-side only): ~0.4 s of jitter, then the pieces sink and tilt while debris
-- chunks fly, with dust and an explosion puff scaled to the structure's size (Fx: Dust, Boom).
-- Debris is a pool of anchored, collision-free parts moved by one BulkMoveTo per frame; nothing is created per hit.

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Fx = require(script.Parent.Fx)

local SHAKE = 0.4 -- s
local SINK = 0.55 -- s the pieces take to drop out of sight
local MAX_DEBRIS = 70
local MAX_PIECES = 40
local GRAVITY = -70
local REST, FADE = 0.5, 0.35 -- s a chunk lies on the ground, then fades

type Piece = { part: BasePart, cf: CFrame, tilt: Vector3, transparency: number }
type Job = { root: BasePart, pivot: CFrame, pieces: { Piece }, t0: number, height: number, amp: number, crumbled: boolean }
type Chunk = { part: Part, vel: Vector3, spin: Vector3, rest: number?, born: number, half: number }

-- Per structure type: explosion puff scale (nil = dust only) and how many chunks, per stud of footprint.
local CFG: { [string]: { boom: number?, chunks: number } } = {
	Stakes = { boom = nil, chunks = 1.5 },
	Post = { boom = 0.5, chunks = 2 },
	Wall = { boom = 0.45, chunks = 0.8 },
	Tower = { boom = 1, chunks = 1.6 },
	Outpost = { boom = 1.1, chunks = 1.2 },
	Keep = { boom = 2.2, chunks = 0.6 },
	Statue = { boom = 1.4, chunks = 1.4 },
}

local Destruction = {}

local rng = Random.new()
local jobs: { Job } = {}
local chunks: { Chunk } = {}
local freeChunks: { Part } = {}
local folder: Folder? = nil
local moveParts: { BasePart } = {}
local moveCFs: { CFrame } = {}
local PARKED = CFrame.new(0, -500, 0)
local started = false

local function chunkPart(): Part
	if not folder then
		local f = Instance.new("Folder")
		f.Name = "Debris"
		f.Parent = Workspace
		folder = f
	end
	local p = Instance.new("Part")
	p.Name = "Chunk"
	p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
	p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
	p.CFrame = PARKED
	p.Parent = folder
	return p
end

local function spawnChunk(from: Vector3, source: BasePart, scale: number, groundY: number)
	if #chunks >= MAX_DEBRIS then
		return
	end
	local part = table.remove(freeChunks) or chunkPart()
	local s = rng:NextNumber(0.18, 0.42) * scale
	part.Size = Vector3.new(s * rng:NextNumber(0.7, 1.4), s * rng:NextNumber(0.5, 1), s * rng:NextNumber(0.7, 1.4))
	part.Color = source.Color
	part.Material = source.Material
	part.Transparency = 0
	local dir = Vector3.new(rng:NextNumber(-1, 1), 0, rng:NextNumber(-1, 1))
	dir = if dir.Magnitude > 0.01 then dir.Unit else Vector3.xAxis
	part.CFrame = CFrame.new(from) * CFrame.Angles(rng:NextNumber(0, 6), rng:NextNumber(0, 6), 0)
	table.insert(chunks, {
		part = part,
		vel = dir * rng:NextNumber(3, 9) * math.sqrt(scale) + Vector3.new(0, rng:NextNumber(7, 15) * math.sqrt(scale), 0),
		spin = Vector3.new(rng:NextNumber(-8, 8), rng:NextNumber(-8, 8), rng:NextNumber(-8, 8)),
		rest = nil, born = os.clock(), half = math.max(s * 0.35, 0.05) + groundY,
	})
end

-- Visible BaseParts of a structure, biggest first (capped).
local function collect(root: BasePart): { BasePart }
	local list: { BasePart } = {}
	for _, d in root:GetDescendants() do
		if d:IsA("BasePart") and d.Transparency < 1 then
			table.insert(list, d)
		end
	end
	if root.Transparency < 1 then
		table.insert(list, root)
	end
	table.sort(list, function(a: BasePart, b: BasePart)
		return a.Size.X * a.Size.Y * a.Size.Z > b.Size.X * b.Size.Y * b.Size.Z
	end)
	while #list > MAX_PIECES do
		table.remove(list)
	end
	return list
end

local function endJob(job: Job)
	for _, p in job.pieces do
		if p.part.Parent then
			p.part.Transparency = 1
		end
	end
end

local function crumble(job: Job)
	job.crumbled = true
	local root = job.root
	local size = root.Size
	local footprint = math.max(size.X, size.Z)
	local cfg = CFG[root:GetAttribute("TypeId") :: string] or { boom = 0.8, chunks = 1.5 }
	local scale = math.clamp(math.max(footprint, size.Y * 0.6) / 5, 0.5, 3)
	local base = job.pivot.Position - Vector3.new(0, size.Y / 2, 0)
	local ground = Vector3.new(job.pivot.Position.X, 0.2, job.pivot.Position.Z)
	-- dust along the footprint, an explosion puff up the body
	local along = job.pivot.RightVector * (size.X >= size.Z and 1 or 0) + job.pivot.LookVector * (size.X < size.Z and 1 or 0)
	local dusts = if footprint > 12 then 3 else 1
	for i = 1, dusts do
		local offset = along * ((i - (dusts + 1) / 2) * footprint / dusts)
		Fx.play("Dust", ground + offset, { scale = math.clamp(scale, 0.7, 2.2), count = 1 + scale })
	end
	if cfg.boom then
		Fx.play("Boom", base + Vector3.new(0, size.Y * 0.35, 0), { scale = cfg.boom * math.clamp(scale * 0.8, 0.6, 2) })
	end
	-- chunks come off the visible pieces
	local n = math.clamp(math.round(footprint * cfg.chunks) + 6, 6, 26)
	for _ = 1, n do
		local piece = job.pieces[rng:NextInteger(1, math.max(1, #job.pieces))]
		if piece then
			local p = piece.part
			local from = (piece.cf * CFrame.new(rng:NextNumber(-0.4, 0.4) * p.Size.X, rng:NextNumber(-0.4, 0.4) * p.Size.Y, rng:NextNumber(-0.4, 0.4) * p.Size.Z)).Position
			spawnChunk(from, p, scale, 0)
		end
	end
end

local function step(dt: number)
	local now = os.clock()
	local n = 0
	table.clear(moveParts)
	table.clear(moveCFs)

	local i = 1
	while i <= #jobs do
		local job = jobs[i]
		local t = now - job.t0
		if not job.root.Parent or t >= SHAKE + SINK then
			endJob(job)
			jobs[i] = jobs[#jobs]
			jobs[#jobs] = nil
			continue
		end
		local offset: CFrame
		if t < SHAKE then
			local k = 1 - t / SHAKE
			local a = job.amp * k
			-- a common wobble about the base, so the structure shakes as one body
			offset = CFrame.new(rng:NextNumber(-a, a), 0, rng:NextNumber(-a, a))
				* CFrame.Angles(rng:NextNumber(-a, a) * 0.07, 0, rng:NextNumber(-a, a) * 0.07)
		else
			if not job.crumbled then
				crumble(job)
			end
			offset = CFrame.identity
		end
		local sink = if t > SHAKE then math.min((t - SHAKE) / SINK, 1) else 0
		sink *= sink
		local fall = CFrame.new(0, -job.height * 1.15 * sink, 0)
		for _, p in job.pieces do
			local tilt = p.tilt * sink
			local cf = fall * job.pivot * offset * job.pivot:Inverse() * p.cf * CFrame.Angles(tilt.X, tilt.Y, tilt.Z)
			n += 1
			moveParts[n], moveCFs[n] = p.part, cf
		end
		i += 1
	end

	local c = 1
	while c <= #chunks do
		local ch = chunks[c]
		local part = ch.part
		if ch.rest then
			local f = (now - ch.rest - REST) / FADE
			if f >= 1 then
				n += 1
				moveParts[n], moveCFs[n] = part, PARKED
				table.insert(freeChunks, part)
				chunks[c] = chunks[#chunks]
				chunks[#chunks] = nil
				continue
			end
			part.Transparency = math.max(0, f)
		else
			ch.vel += Vector3.new(0, GRAVITY * dt, 0)
			local pos = part.Position + ch.vel * dt
			local cf = part.CFrame.Rotation * CFrame.Angles(ch.spin.X * dt, ch.spin.Y * dt, ch.spin.Z * dt)
			if pos.Y <= ch.half then
				pos = Vector3.new(pos.X, ch.half, pos.Z)
				ch.rest = now
			end
			n += 1
			moveParts[n], moveCFs[n] = part, CFrame.new(pos) * cf
		end
		c += 1
	end
	if n > 0 then
		Workspace:BulkMoveTo(moveParts, moveCFs, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

-- Call on the Death event of a structure: { id, position, typeId, ... }.
function Destruction.collapse(data: { id: number, position: Vector3, typeId: string })
	if not started then
		started = true
		RunService.PreRender:Connect(step)
	end
	local structures = Workspace:FindFirstChild("Structures")
	local root = structures and structures:FindFirstChild(tostring(data.id))
	if not (root and root:IsA("BasePart")) then
		Fx.play("Dust", data.position + Vector3.new(0, 0.3, 0), { scale = 1.5, count = 2 })
		return
	end
	if root:GetAttribute("Built") == false then -- an abandoned site: a puff, no show
		Fx.play("Dust", root.Position - Vector3.new(0, root.Size.Y / 2 - 0.3, 0), { scale = 0.8 })
		return
	end
	local list = collect(root)
	if #list == 0 then
		list = { root }
	end
	local pieces: { Piece } = {}
	for _, p in list do
		table.insert(pieces, {
			part = p, cf = p.CFrame, transparency = p.Transparency,
			tilt = Vector3.new(rng:NextNumber(-0.5, 0.5), rng:NextNumber(-0.3, 0.3), rng:NextNumber(-0.5, 0.5)),
		})
	end
	local size = root.Size
	table.insert(jobs, {
		root = root, pivot = root.CFrame, pieces = pieces, t0 = os.clock(), height = size.Y, crumbled = false,
		amp = math.clamp(math.max(size.X, size.Z) * 0.04, 0.1, 0.45),
	})
end

return Destruction
