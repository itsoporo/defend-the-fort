--!strict
-- Archer characters standing on structures: the keep's corner towers, Watchtowers, Outposts and a sentry on
-- every Post. Pure client dressing: plain R6 rigs from Render/Rig (the team's archer type: Longbow / Bonebow),
-- placed on the roof, idle with the bow up, drawn and released when the structure fires (the arrow starts at
-- the archer's hand, see StructureArchers.volley, called by Controllers/Vfx on the Projectile event).
-- How many stand there comes from the server: structure attribute `Archers` (Sim.syncArchers: keep = tier arrows +
-- garrisoned archers, Tower = 1 + garrisoned archers, Outpost = garrisoned archers). When a structure dies the
-- archers topple and drop with it (Death event; the server keeps the part for 3 s, Vfx/Destruction crumbles it).
-- UnitRenderer appends the rigs to its own BulkMoveTo batch (StructureArchers.place).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config")
local Units = require(Config:WaitForChild("Units"))
local Net = require(ReplicatedStorage.Shared:WaitForChild("Net"))
local Looks = require(script.Parent.UnitLooks)
local Animations = require(script.Parent.Animations)
local Rig = require(script.Parent.Rig)

type RigInst = { model: Model, parts: { BasePart }, tpl: { joint: { number } }, fade: number }
local R = {
	acquire = Rig.acquire :: (string) -> RigInst,
	release = Rig.release :: (RigInst) -> (),
	setFade = Rig.setFade :: (RigInst, number) -> (),
	place = Rig.place :: (RigInst, CFrame, Animations.Pose, { BasePart }, { CFrame }, number, boolean?) -> number,
}

-- Where the archers' feet are, as a share of the root part's height (the prefab's deck: a Watchtower's roof sits above its platform).
local DECK = { Tower = 0.45, Post = 0.84, Outpost = 0.95 } :: { [string]: number }
local SENTRY = { Post = 1 } :: { [string]: number } -- structures that show lookouts without any garrison (set to {} to drop them)
local MAX_SLOTS = 8 -- archers drawn on one structure
local WALKWAY_INSET = 0.6 -- studs: the walkway sits this far below the top of a battlemented part (merlons stand higher)
local POLL_EVERY = 8 -- frames between attribute reads
local PLACE_EVERY = 3 -- frames between pose updates of an idle archer (shooting and falling ones update every frame)
local AIM_HOLD = 1.2 -- s an archer keeps facing its last target
local FALL_DELAY, FALL_TIME = 0.4, 1.6 -- s: the structure shakes first, then they topple, then they are gone (matches Vfx/Destruction)
local HAND = Vector3.new(0, 1.4, 0) -- bow height above the feet

type Archer = {
	rig: RigInst, pose: Animations.Pose, seed: number, at: Vector3, cf: CFrame, aim: Vector3?, aimUntil: number, attackAt: number,
	shown: boolean, -- false until its first placement: the rig stays unparented so it never flashes at the origin
}
type Entry = {
	part: BasePart, id: number, typeId: string, team: number, archers: { Archer }, typeOfArcher: string?,
	dead: number?, slots: { Vector3 }, tier: number,
}

local StructureArchers = {}

local container: Instance? = nil
local entries: { [BasePart]: Entry } = {}
local byId: { [number]: Entry } = {}
local frame = 0
local scratch = Animations.new()
local rng = Random.new()

local function archerOf(team: number): string?
	local state = ReplicatedStorage:FindFirstChild("MatchState")
	local folder = state and state:FindFirstChild(`Team{team}`)
	local faction = folder and folder:GetAttribute("Faction")
	local roster = if type(faction) == "string" then Units.Roster[faction] else nil
	if roster then
		for _, id in roster do
			if Units.Defs[id].role == "Archer" then
				return id
			end
		end
	end
	return nil
end

-- World positions (feet) the archers stand on, in filling order, for `n` of them.
local function slotsFor(part: BasePart, typeId: string, n: number): { Vector3 }
	local out: { Vector3 } = {}
	if typeId == "Keep" then
		-- the battlements of the model, read from its live parts so tier scaling and re-art just work: the gatehouse roof
		-- (4 spots) and the two side curtain walls (2 each). The corner towers have cone roofs, nobody can stand there.
		local gate: BasePart? = nil
		local walls: { BasePart } = {}
		local base = part.CFrame
		for _, d in part:GetDescendants() do
			if d:IsA("BasePart") and d.Transparency < 1 then
				if d.Name == "Gate" then
					gate = d
				elseif d.Name == "Wall" and math.abs(base:PointToObjectSpace(d.Position).X) > math.abs(base:PointToObjectSpace(d.Position).Z) then
					table.insert(walls, d)
				end
			end
		end
		table.sort(walls, function(a: BasePart, b: BasePart)
			return base:PointToObjectSpace(a.Position).X < base:PointToObjectSpace(b.Position).X
		end)
		local function along(p: BasePart, k: number): Vector3 -- k = -0.5..0.5 of its long side, on the walkway
			local axis = if p.Size.X > p.Size.Z then p.CFrame.RightVector else p.CFrame.LookVector
			local len = math.max(p.Size.X, p.Size.Z)
			return p.Position + axis * (k * len) + Vector3.yAxis * (p.Size.Y / 2 - WALKWAY_INSET)
		end
		local g = gate
		local order: { Vector3 } = {}
		if g then
			table.insert(order, along(g, -0.3))
			table.insert(order, along(g, 0.3))
		end
		if walls[1] then
			table.insert(order, along(walls[1], 0.22))
		end
		if walls[2] then
			table.insert(order, along(walls[2], 0.22))
		end
		if g then
			table.insert(order, along(g, -0.1))
			table.insert(order, along(g, 0.1))
		end
		if walls[1] then
			table.insert(order, along(walls[1], -0.22))
		end
		if walls[2] then
			table.insert(order, along(walls[2], -0.22))
		end
		if #order == 0 then -- unknown model: along the front edge of the footprint
			for i = 1, 4 do
				table.insert(order, part.CFrame * Vector3.new((i - 2.5) * part.Size.X / 5, part.Size.Y / 2, -part.Size.Z * 0.4))
			end
		end
		for i = 1, math.min(n, #order) do
			out[i] = order[i]
		end
		return out
	end
	local roof = part.CFrame * CFrame.new(0, part.Size.Y * ((DECK[typeId] or 1) - 0.5), 0)
	if n <= 1 then
		return { roof.Position }
	end
	if typeId == "Outpost" then -- a pitched thatch roof: stand in a row along the ridge (the long side)
		for i = 1, n do
			table.insert(out, (roof * CFrame.new((i - (n + 1) / 2) * 1.25, 0, 0)).Position)
		end
		return out
	end
	local r = math.clamp(math.min(part.Size.X, part.Size.Z) * 0.3, 0.9, 2.2)
	for i = 1, n do
		local a = (i - 1) / n * math.pi * 2 + math.pi / 4
		table.insert(out, (roof * CFrame.new(math.cos(a) * r, 0, math.sin(a) * r)).Position)
	end
	return out
end

local function count(part: BasePart, typeId: string): number
	if part:GetAttribute("Built") == false then
		return 0
	end
	local n = part:GetAttribute("Archers")
	return math.min(MAX_SLOTS, math.max(if type(n) == "number" then n else 0, SENTRY[typeId] or 0))
end

local function enemyDir(team: number): Vector3
	return Vector3.new(if team == 1 then 1 else -1, 0, 0)
end

local function addArcher(e: Entry, typeId: string): Archer
	local rig = R.acquire(typeId)
	local face = enemyDir(e.team)
	local a: Archer = {
		rig = rig, pose = Animations.new(), seed = rng:NextNumber() * 10, at = Vector3.zero,
		cf = CFrame.lookAlong(Vector3.zero, face), aim = nil, aimUntil = 0, attackAt = -math.huge, shown = false,
	}
	return a
end

local function removeArcher(a: Archer)
	R.release(a.rig)
end

-- Reads the structure's attributes and fits the number of archers and their spots.
local function poll(e: Entry)
	if e.dead then
		return
	end
	local part = e.part
	local want = count(part, e.typeId)
	local tier = part:GetAttribute("Tier")
	e.tier = if type(tier) == "number" then tier else 0
	e.slots = if want > 0 then slotsFor(part, e.typeId, want) else {}
	local typeId = e.typeOfArcher or archerOf(e.team)
	e.typeOfArcher = typeId
	if not typeId then
		return
	end
	while #e.archers > #e.slots do
		removeArcher(table.remove(e.archers) :: Archer)
	end
	while #e.archers < #e.slots do
		local a = addArcher(e, typeId)
		a.at = e.slots[#e.archers + 1]
		a.cf = CFrame.lookAlong(a.at, enemyDir(e.team))
		table.insert(e.archers, a)
	end
	for i, a in e.archers do
		a.at = e.slots[i]
	end
end

local function addStructure(part: Instance)
	if not part:IsA("BasePart") or entries[part] then
		return
	end
	local typeId = part:GetAttribute("TypeId")
	local team = part:GetAttribute("Team")
	if type(typeId) ~= "string" or type(team) ~= "number" or not (typeId == "Keep" or typeId == "Tower" or typeId == "Outpost" or SENTRY[typeId]) then
		return
	end
	local e: Entry = { part = part, id = (part:GetAttribute("EntityId") :: number?) or 0, typeId = typeId, team = team, archers = {}, slots = {}, tier = 0 }
	entries[part] = e
	byId[e.id] = e
	poll(e)
end

local function removeStructure(part: Instance)
	local e = if part:IsA("BasePart") then entries[part] else nil
	if e then
		entries[e.part] = nil
		byId[e.id] = nil
		for _, a in e.archers do
			removeArcher(a)
		end
	end
end

-- The structure fires at toPos: every archer takes the shot, the arrows start at their hands. Returns the hand
-- positions (one per archer, cycle through them for more arrows) or nil when nobody stands there.
function StructureArchers.volley(fromId: number, toPos: Vector3): { Vector3 }?
	local e = byId[fromId]
	if not e or e.dead or #e.archers == 0 then
		return nil
	end
	local now = os.clock()
	local out: { Vector3 } = {}
	for _, a in e.archers do
		local dir = Vector3.new(toPos.X - a.at.X, 0, toPos.Z - a.at.Z)
		a.aim = if dir.Magnitude > 0.1 then dir.Unit else nil
		a.aimUntil, a.attackAt = now + AIM_HOLD, now + rng:NextNumber(0, 0.12)
		table.insert(out, a.at + HAND + (a.aim or Vector3.zero) * 0.5)
	end
	return out
end

-- Appends every visible archer's parts to the BulkMoveTo batch. Returns the new count.
function StructureArchers.place(moveParts: { BasePart }, moveCFs: { CFrame }, n: number, dt: number): number
	local cam = Workspace.CurrentCamera
	if not cam then
		return n
	end
	frame += 1
	local now = os.clock()
	local ease = math.min(dt * 22, 1)
	local view = cam.ViewportSize
	for part, e in entries do
		if (frame + e.id) % POLL_EVERY == 0 then
			poll(e)
		end
		local deadT = if e.dead then now - e.dead else 0
		if e.dead and deadT > FALL_DELAY + FALL_TIME then
			removeStructure(part)
			continue
		end
		for i, a in e.archers do
			if part:GetAttribute("Fog") == 2 then -- fog of war: a structure never seen shows no archers
				if a.shown then
					a.shown = false
					a.rig.model.Parent = nil
				end
				continue
			end
			local firing = now - a.attackAt < 0.9
			if a.shown and not firing and not e.dead and (frame + e.id + i) % PLACE_EVERY ~= 0 then
				continue
			end
			local sp = cam:WorldToViewportPoint(a.at)
			if not (e.dead or (sp.Z > 0 and sp.X > -80 and sp.X < view.X + 80 and sp.Y > -80 and sp.Y < view.Y + 80)) then
				continue
			end
			local look = if a.aim and now < a.aimUntil then a.aim else enemyDir(e.team)
			a.cf = a.cf:Lerp(CFrame.lookAlong(a.at, look), math.min(dt * 8 * PLACE_EVERY, 1))
			local fall = math.max(deadT - FALL_DELAY, 0)
			local pos = a.at
			if e.dead then -- topple and drop with the crumbling roof, then fade
				local ground = Vector3.new(a.at.X, 0.3, a.at.Z)
				pos = Vector3.new(a.at.X, math.max(a.at.Y - 0.5 * 40 * fall * fall, ground.Y), a.at.Z)
			end
			Animations.pose(scratch, if e.dead and fall > 0 then "Dead" else "Idle", "Bow", now + a.seed, 0, 0, now - a.attackAt, fall,
				(Looks.Units[e.typeOfArcher :: string] or Looks.Default).stance)
			Animations.blend(a.pose, scratch, ease)
			local feet = CFrame.new(pos) * a.cf.Rotation
			if e.dead and fall > 0 then
				local f = a.pose.fall
				feet = feet * CFrame.new(0, Rig.unit * 0.5 * f, 0) * CFrame.Angles(f * 1.5, 0, 0)
				local fade = math.floor(math.clamp((fall - 0.5) / 0.6, 0, 1) * 8) / 8
				if fade ~= a.rig.fade then
					R.setFade(a.rig, fade)
				end
			end
			n = R.place(a.rig, feet, a.pose, moveParts, moveCFs, n)
			if not a.shown then
				a.shown = true
				a.rig.model.Parent = container
			end
		end
	end
	return n
end

function StructureArchers.init(host: Instance)
	container = host
	local structures = Workspace:WaitForChild("Structures")
	structures.ChildAdded:Connect(addStructure)
	structures.ChildRemoved:Connect(removeStructure)
	for _, child in structures:GetChildren() do
		addStructure(child)
	end
	Net.Event.OnClientEvent:Connect(function(name: string, data: any)
		if name == "Death" and data.kind == "Structure" then
			local e = byId[data.id]
			if e and not e.dead then
				e.dead = os.clock()
			end
		end
	end)
end

return StructureArchers
