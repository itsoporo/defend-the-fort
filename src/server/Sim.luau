-- Authoritative match simulation: entities, orders (move / attack / attack-move / gather /
-- garrison / hold), combat, mining, training. Clients and the AI both go through Sim.execute.
-- Contract for everything replicated from here: docs/CONTRACTS.md
-- shortcut: straight-line steering + O(n^2) scans, fine to ~200 units; add a spatial grid and
-- pathfinding when walls land (M3).

local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Game = require(Shared.Config.Game)
local Units = require(Shared.Config.Units)
local Net = require(Shared.Net)

local STEP = 1 / 15
local SEPARATION = 1.4
local blockers = {} -- built walls

local Sim = {
	entities = {}, -- [id] = entity
	teams = {}, -- [teamId] = team
	running = false,
	winner = nil :: number?,
}

local nextId = 0
local folders = {}
local stateFolder

local function dist(a: Vector3, b: Vector3): number
	local dx, dz = a.X - b.X, a.Z - b.Z
	return math.sqrt(dx * dx + dz * dz)
end

local function clampToMap(p: Vector3): Vector3
	local m = Game.Map
	return Vector3.new(math.clamp(p.X, -m.halfLength, m.halfLength), 0, math.clamp(p.Z, -m.halfWidth, m.halfWidth))
end

local function folder(name: string, parent: Instance): Instance
	local f = parent:FindFirstChild(name) or Instance.new("Folder")
	f.Name = name
	f.Parent = parent
	return f
end

local function register(kind: string, team: number?, typeId: string, pos: Vector3, hp: number, part: BasePart)
	nextId += 1
	local e = { id = nextId, kind = kind, team = team, typeId = typeId, pos = pos, hp = hp, maxHp = hp, part = part, radius = 0 }
	Sim.entities[e.id] = e
	part.Name = tostring(e.id)
	part:SetAttribute("EntityId", e.id)
	part:SetAttribute("Kind", kind)
	part:SetAttribute("Team", team or 0)
	part:SetAttribute("TypeId", typeId)
	part:SetAttribute("HP", hp)
	part:SetAttribute("MaxHP", hp)
	return e
end

local function setState(u, state: string)
	if u.state ~= state then
		u.state = state
		u.part:SetAttribute("State", state)
	end
end

local function syncTeam(team)
	local f = team.folder
	f:SetAttribute("Gold", math.floor(team.gold))
	f:SetAttribute("Mana", math.floor(team.mana))
	f:SetAttribute("Pop", team.pop)
	f:SetAttribute("PopCap", team.popCap)
	f:SetAttribute("Stance", team.stance)
	local q = team.queue[1]
	f:SetAttribute("QueueCount", #team.queue)
	f:SetAttribute("QueueType", q and q.typeId or "")
	f:SetAttribute("QueueProgress", q and math.clamp(1 - q.t / q.total, 0, 1) or 0)
end

function Sim.enemyTeam(teamId: number): number
	return teamId == 1 and 2 or 1
end

function Sim.getTeam(teamId: number)
	return Sim.teams[teamId]
end

-- Brutal AI handicap; never called for player teams.
function Sim.setIncomeMult(teamId: number, mult: number)
	Sim.teams[teamId].incomeMult = mult
end

function Sim.unitsOf(teamId: number)
	local out = {}
	for _, e in Sim.entities do
		if e.kind == "Unit" and e.team == teamId then
			table.insert(out, e)
		end
	end
	return out
end

function Sim.resources()
	local out = {}
	for _, e in Sim.entities do
		if e.kind == "Resource" then
			table.insert(out, e)
		end
	end
	return out
end

local function nearestEnemy(pos: Vector3, teamId: number, radius: number)
	local best, bestD
	for _, e in Sim.entities do
		if e.team and e.team ~= teamId and e.hp > 0 and not e.garrisonedIn then
			local d = dist(pos, e.pos) - e.radius
			if d <= radius and (not bestD or d < bestD) then
				best, bestD = e, d
			end
		end
	end
	return best
end

local function nearestResource(pos: Vector3, resType: string)
	local best, bestD
	for _, e in Sim.entities do
		if e.kind == "Resource" and e.resType == resType and e.amount > 0 then
			local d = dist(pos, e.pos)
			if not bestD or d < bestD then
				best, bestD = e, d
			end
		end
	end
	return best
end
Sim.nearestResource = nearestResource

local function finish(winner: number)
	if not Sim.running then
		return
	end
	Sim.running = false
	Sim.winner = winner
	stateFolder:SetAttribute("Winner", winner)
	Net.Event:FireAllClients("MatchEnd", { winner = winner })
end

local function ungarrison(structure)
	local team = Sim.teams[structure.team]
	for i, u in structure.garrison do
		u.garrisonedIn = nil
		u.pos = clampToMap(team.def.spawn + Vector3.new(0, 0, (i - (#structure.garrison + 1) / 2) * 2))
		u.moved = true
		u.order = nil
		setState(u, "Idle")
	end
	table.clear(structure.garrison)
	structure.part:SetAttribute("GarrisonCount", 0)
end

local function kill(e)
	Sim.entities[e.id] = nil
	Net.Event:FireAllClients("Death", { id = e.id, kind = e.kind, typeId = e.typeId, team = e.team, position = e.pos })
	if e.kind == "Unit" then
		local team = Sim.teams[e.team]
		team.pop -= e.def.pop
		setState(e, "Dead")
		Debris:AddItem(e.part, 1.5) -- leaves time for the client death animation
	elseif e.kind == "Structure" then
		if e.garrison then
			ungarrison(e)
		end
		local i = table.find(blockers, e)
		if i then
			table.remove(blockers, i)
		end
		Debris:AddItem(e.part, 3)
		if e.typeId == "Keep" then
			finish(Sim.enemyTeam(e.team))
		end
	else
		e.part:Destroy()
	end
end

local function damage(target, amount: number, attacker)
	if target.hp <= 0 or Sim.entities[target.id] ~= target then
		return
	end
	if attacker and attacker.def and target.def then
		local row = Units.Counters[attacker.def.role]
		amount *= row and row[target.def.role] or 1
	end
	target.hp = math.max(0, target.hp - amount)
	target.part:SetAttribute("HP", math.ceil(target.hp))
	if target.hp == 0 then
		kill(target)
	end
end

local function fireProjectile(from, target, count: number, dmg: number)
	local t = math.max(0.1, dist(from.pos, target.pos) / Game.ProjectileSpeed)
	Net.Event:FireAllClients("Projectile", {
		from = from.id, to = target.id, fromPos = from.pos, toPos = target.pos, kind = "Arrow", time = t, count = count,
	})
	task.delay(t, damage, target, dmg, from)
end

local function spawnUnit(teamId: number, typeId: string, pos: Vector3)
	local def = Units.Defs[typeId]
	local part = Instance.new("Part")
	part.Size = Vector3.new(1.5, 3, 1.5)
	part.Anchored = true
	part.CanCollide = false
	part.Transparency = 1 -- clients draw the rig
	part.CFrame = CFrame.new(pos + Vector3.new(0, 1.5, 0))
	local u = register("Unit", teamId, typeId, pos, def.hp, part)
	u.def = def
	u.cooldown = 0
	u.scan = math.random() * 0.3
	u.tick = 0
	u.carry = 0
	u.mineT = 0
	u.facing = Vector3.new(teamId == 1 and 1 or -1, 0, 0)
	u.moved = true
	setState(u, "Idle")
	part.Parent = folders.Units
	return u
end

local function moveToward(u, dest: Vector3, dt: number, stopDist: number?): boolean
	local d = Vector3.new(dest.X - u.pos.X, 0, dest.Z - u.pos.Z)
	local m = d.Magnitude
	if m <= (stopDist or 0.5) then
		return true
	end
	local dir = d / m
	local nextPos = clampToMap(u.pos + dir * math.min(u.def.speed * dt, m))
	for _, w in blockers do -- enemy walls stop ground units; they have to break through
		if w.team ~= u.team and dist(nextPos, w.pos) < w.radius + 0.7 and dist(nextPos, w.pos) < dist(u.pos, w.pos) then
			return false
		end
	end
	u.pos = nextPos
	u.facing = dir
	u.moved = true
	return false
end

local function face(u, pos: Vector3)
	local d = Vector3.new(pos.X - u.pos.X, 0, pos.Z - u.pos.Z)
	if d.Magnitude > 0.01 then
		u.facing = d.Unit
		u.moved = true
	end
end

local function engage(u, target, dt: number, holdGround: boolean)
	local def = u.def
	local d = dist(u.pos, target.pos) - target.radius
	if d <= def.range then
		face(u, target.pos)
		setState(u, "Attack")
		if u.cooldown <= 0 then
			u.cooldown = def.cooldown
			u.tick += 1
			u.part:SetAttribute("AttackTick", u.tick) -- clients play one swing/shot per change
			if def.ranged then
				fireProjectile(u, target, 1, def.damage)
			else
				damage(target, def.damage, u)
			end
		end
	elseif holdGround then
		setState(u, "Idle")
	else
		moveToward(u, target.pos, dt)
		setState(u, "Move")
	end
end

local function stepGather(u, order, dt: number)
	local team = Sim.teams[u.team]
	if u.carry > 0 then
		local keep, keepD
		for _, id in team.dropoffs do
			local d = Sim.entities[id]
			if d and (not keepD or dist(u.pos, d.pos) < keepD) then
				keep, keepD = d, dist(u.pos, d.pos)
			end
		end
		if not keep then
			return
		end
		if moveToward(u, keep.pos, dt, keep.radius + 1.5) then
			if u.carryType == "Gold" then
				team.gold += u.carry
			else
				team.mana += u.carry
			end
			u.carry = 0
			u.carryType = nil
			u.part:SetAttribute("Carry", nil)
		else
			setState(u, "Return")
		end
		return
	end
	local res = Sim.entities[order.resource]
	if not res or res.amount <= 0 then
		local nxt = nearestResource(u.pos, order.resType)
		if nxt then
			order.resource = nxt.id
		else
			u.order = nil
			setState(u, "Idle")
		end
		return
	end
	if not moveToward(u, res.pos, dt, res.radius + 1) then
		u.mineT = 0
		setState(u, "Move")
		return
	end
	face(u, res.pos)
	setState(u, "Gather")
	u.mineT += dt
	if u.mineT >= u.def.mineTime then
		u.mineT = 0
		local amount = math.min(res.amount, u.def.carry * (res.rich and Game.RichMult or 1))
		res.amount -= amount
		res.part:SetAttribute("Amount", res.amount)
		u.carry = amount
		u.carryType = res.resType
		u.part:SetAttribute("Carry", res.resType)
		if res.amount <= 0 then
			kill(res)
		end
	end
end

local function gatherNearest(u)
	local res = nearestResource(u.pos, "Gold")
	u.order = res and { type = "Gather", resource = res.id, resType = "Gold" } or nil
end

-- Miners raise a placed structure; more miners build faster. Finished builders go back to gold.
local function stepBuild(u, order, dt: number)
	local s = Sim.entities[order.structure]
	if not s or s.built then
		-- carry on with the nearest unfinished site (a dragged wall line), else back to gold
		local nextSite, nextD
		for _, e in Sim.entities do
			if e.built == false and e.team == u.team then
				local d = dist(u.pos, e.pos)
				if d < 40 and (not nextD or d < nextD) then
					nextSite, nextD = e, d
				end
			end
		end
		if nextSite then
			order.structure = nextSite.id
		else
			gatherNearest(u)
		end
		return
	end
	if not moveToward(u, s.pos, dt, s.radius + 1.5) then
		setState(u, "Move")
		return
	end
	face(u, s.pos)
	setState(u, "Gather") -- same swing as mining
	local def = s.sdef
	local gain = dt / def.buildTime
	s.progress = math.min(1, s.progress + gain)
	s.hp = math.min(s.maxHp, s.hp + s.maxHp * 0.9 * gain)
	s.part:SetAttribute("Progress", s.progress)
	s.part:SetAttribute("HP", math.ceil(s.hp))
	if s.progress >= 1 then
		s.built = true
		s.part:SetAttribute("Built", true)
		if def.blocks then
			table.insert(blockers, s)
		end
		if def.dropoff then
			table.insert(Sim.teams[s.team].dropoffs, s.id)
		end
		Net.Event:FireAllClients("Built", { id = s.id, typeId = s.typeId, team = s.team, position = s.pos })
	end
end

local function stepGarrison(u, order, dt: number)
	local s = Sim.entities[order.structure]
	if not s or s.team ~= u.team then
		u.order = nil
		return
	end
	if not moveToward(u, s.pos, dt, s.radius + 1.5) then
		setState(u, "Move")
		return
	end
	u.order = nil
	if #s.garrison >= Game.Keep.capacity then
		setState(u, "Idle")
		return
	end
	table.insert(s.garrison, u)
	u.garrisonedIn = s.id
	setState(u, "Garrisoned") -- clients hide the rig
	s.part:SetAttribute("GarrisonCount", #s.garrison)
end

local function stepUnit(u, dt: number)
	u.cooldown = math.max(0, u.cooldown - dt)
	if u.garrisonedIn then
		if u.hp < u.maxHp then
			u.hp = math.min(u.maxHp, u.hp + Game.Keep.healPerSec * dt)
			u.part:SetAttribute("HP", math.ceil(u.hp))
		end
		return
	end

	local order = u.order
	if order then
		if order.type == "Gather" then
			stepGather(u, order, dt)
			return
		elseif order.type == "Build" then
			stepBuild(u, order, dt)
			return
		elseif order.type == "Garrison" then
			stepGarrison(u, order, dt)
			return
		elseif order.type == "Move" then -- plain move ignores enemies, like a retreat
			if moveToward(u, order.pos, dt) then
				u.order = nil
				setState(u, "Idle")
			else
				setState(u, "Move")
			end
			return
		end
	end
	if u.def.role == "Miner" then
		u.order = nil
		setState(u, "Idle")
		return
	end

	local target
	if order and order.type == "Attack" then
		target = Sim.entities[order.target]
		if not target or target.garrisonedIn then
			u.order, order, target = nil, nil, nil
		end
	end
	if not target then
		u.scan -= dt
		if u.scan <= 0 then
			u.scan = 0.3
			local found = nearestEnemy(u.pos, u.team, u.def.aggro)
			u.autoTarget = found and found.id or nil
		end
		target = u.autoTarget and Sim.entities[u.autoTarget]
		if target and target.garrisonedIn then
			target = nil
		end
	end

	if target then
		engage(u, target, dt, u.hold and not order)
	elseif order and order.type == "AttackMove" then
		if moveToward(u, order.pos, dt, 1) then
			u.order = nil
			setState(u, "Idle")
		else
			setState(u, "Move")
		end
	else
		setState(u, "Idle")
	end
end

local function stepKeep(s, dt: number)
	s.cooldown = math.max(0, s.cooldown - dt)
	if s.cooldown > 0 then
		return
	end
	local K = Game.Keep
	local target = nearestEnemy(s.pos, s.team, K.range)
	if not target then
		return
	end
	s.cooldown = K.cooldown
	local archer = Units.archerOf(Sim.teams[s.team].def.faction)
	local dmg = K.baseArrows * archer.damage * K.garrisonDamageMult
	local arrows = K.baseArrows
	for _, u in s.garrison do
		if u.def.ranged then
			dmg += u.def.damage
			arrows += 1
		end
	end
	fireProjectile(s, target, arrows, dmg)
end

local function stepTeam(team, dt: number)
	team.gold += Game.Start.passiveGold * (team.incomeMult or 1) * dt
	local q = team.queue[1]
	if q then
		q.t -= dt
		if q.t <= 0 then
			table.remove(team.queue, 1)
			local u = spawnUnit(team.id, q.typeId, team.def.spawn + Vector3.new(0, 0, math.random(-6, 6)))
			if u.def.role == "Miner" then
				local res = nearestResource(u.pos, "Gold")
				u.order = res and { type = "Gather", resource = res.id, resType = "Gold" } or nil
			elseif team.stance == "Advance" then
				u.order = { type = "AttackMove", pos = Game.Teams[Sim.enemyTeam(team.id)].keep }
			else
				u.order = { type = "Move", pos = team.def.rally + Vector3.new(math.random(-5, 5), 0, math.random(-12, 12)) }
			end
		end
	end
	syncTeam(team)
end

local function separate(units)
	for i = 1, #units do
		local a = units[i]
		for j = i + 1, #units do
			local b = units[j]
			local dx, dz = b.pos.X - a.pos.X, b.pos.Z - a.pos.Z
			local d2 = dx * dx + dz * dz
			if d2 < SEPARATION * SEPARATION then
				local d = math.sqrt(d2)
				if d < 0.01 then
					dx, dz, d = math.random() - 0.5, math.random() - 0.5, 0.5
				end
				local push = (SEPARATION - d) * 0.5 / d
				local off = Vector3.new(dx * push, 0, dz * push)
				if a.state ~= "Gather" then
					a.pos = clampToMap(a.pos - off)
					a.moved = true
				end
				if b.state ~= "Gather" then
					b.pos = clampToMap(b.pos + off)
					b.moved = true
				end
			end
		end
	end
end

local function step(dt: number)
	local active = {}
	for _, e in Sim.entities do
		if e.kind == "Unit" then
			stepUnit(e, dt)
			if not e.garrisonedIn and Sim.entities[e.id] then
				table.insert(active, e)
			end
		elseif e.kind == "Structure" then
			if e.typeId == "Keep" then
				stepKeep(e, dt)
			elseif e.built and e.sdef.range then
				e.cooldown = math.max(0, e.cooldown - dt)
				if e.cooldown <= 0 then
					local target = nearestEnemy(e.pos, e.team, e.sdef.range)
					if target then
						e.cooldown = e.sdef.cooldown
						fireProjectile(e, target, 1, e.sdef.damage)
					end
				end
			end
		end
	end
	separate(active)
	for _, u in active do
		if u.moved then
			u.moved = false
			local p = u.pos + Vector3.new(0, 1.5, 0)
			u.part.CFrame = CFrame.lookAt(p, p + u.facing)
		end
	end
	for _, team in Sim.teams do
		stepTeam(team, dt)
	end
end

-- Commands ---------------------------------------------------------------------------------

local function ownUnits(teamId: number, ids: any)
	local out = {}
	if typeof(ids) ~= "table" then
		return out
	end
	for i, id in ipairs(ids) do
		if i > 300 then
			break
		end
		local e = typeof(id) == "number" and Sim.entities[id]
		if e and e.kind == "Unit" and e.team == teamId and not e.garrisonedIn then
			table.insert(out, e)
		end
	end
	return out
end

local function validPos(p: any): Vector3?
	if typeof(p) ~= "Vector3" or p ~= p then -- p ~= p rejects NaN
		return nil
	end
	return clampToMap(p)
end

-- Units keep a loose grid around the clicked point instead of stacking on it.
local function formation(center: Vector3, i: number, n: number): Vector3
	local cols = math.ceil(math.sqrt(n))
	local row, col = math.floor((i - 1) / cols), (i - 1) % cols
	return clampToMap(center + Vector3.new((row - (math.ceil(n / cols) - 1) / 2) * 2, 0, (col - (cols - 1) / 2) * 2))
end

local handlers = {}

function handlers.Move(teamId, cmd)
	local pos = validPos(cmd.position)
	if not pos then
		return false, "bad position"
	end
	local units = ownUnits(teamId, cmd.unitIds)
	for i, u in units do
		u.order = { type = "Move", pos = formation(pos, i, #units) }
		u.hold = false
	end
	return true
end

function handlers.AttackMove(teamId, cmd)
	local pos = validPos(cmd.position)
	if not pos then
		return false, "bad position"
	end
	local units = ownUnits(teamId, cmd.unitIds)
	for i, u in units do
		-- miners can't fight: they just walk
		u.order = { type = u.def.role == "Miner" and "Move" or "AttackMove", pos = formation(pos, i, #units) }
		u.hold = false
	end
	return true
end

function handlers.Attack(teamId, cmd)
	local target = typeof(cmd.targetId) == "number" and Sim.entities[cmd.targetId]
	if not target or not target.team or target.team == teamId then
		return false, "bad target"
	end
	for _, u in ownUnits(teamId, cmd.unitIds) do
		if u.def.role ~= "Miner" then
			u.order = { type = "Attack", target = target.id }
			u.hold = false
		end
	end
	return true
end

function handlers.Gather(teamId, cmd)
	local res = typeof(cmd.resourceId) == "number" and Sim.entities[cmd.resourceId]
	if not res or res.kind ~= "Resource" then
		return false, "bad resource"
	end
	for _, u in ownUnits(teamId, cmd.unitIds) do
		if u.def.role == "Miner" then
			u.order = { type = "Gather", resource = res.id, resType = res.resType }
		end
	end
	return true
end

function handlers.Garrison(teamId, cmd)
	local s = typeof(cmd.structureId) == "number" and Sim.entities[cmd.structureId]
	if not s or not s.garrison or s.team ~= teamId then
		return false, "bad structure"
	end
	for _, u in ownUnits(teamId, cmd.unitIds) do
		u.order = { type = "Garrison", structure = s.id }
	end
	return true
end

function handlers.Ungarrison(teamId, cmd)
	local s = typeof(cmd.structureId) == "number" and Sim.entities[cmd.structureId]
	if not s or not s.garrison or s.team ~= teamId then
		return false, "bad structure"
	end
	ungarrison(s)
	return true
end

function handlers.Stop(teamId, cmd)
	for _, u in ownUnits(teamId, cmd.unitIds) do
		u.order = nil
		u.hold = false
	end
	return true
end

function handlers.Hold(teamId, cmd)
	for _, u in ownUnits(teamId, cmd.unitIds) do
		u.order = nil
		u.hold = true -- attacks what comes into range, never chases
	end
	return true
end

-- Army-wide stance, for one-tap control: Defend (rally at home), Advance (attack-move to the
-- enemy keep), Retreat (garrison). Miners keep mining except on Retreat.
function handlers.Stance(teamId, cmd)
	local team = Sim.teams[teamId]
	local stance = cmd.stance
	if stance ~= "Defend" and stance ~= "Advance" and stance ~= "Retreat" then
		return false, "bad stance"
	end
	team.stance = stance
	local enemyKeep = Game.Teams[Sim.enemyTeam(teamId)].keep
	local army = {}
	for _, u in Sim.unitsOf(teamId) do
		if not u.garrisonedIn and (u.def.role ~= "Miner" or stance == "Retreat") then
			table.insert(army, u)
		end
	end
	if stance ~= "Retreat" then
		local keep = Sim.entities[team.keepId]
		if keep then
			ungarrison(keep)
			for _, u in Sim.unitsOf(teamId) do
				if u.def.role == "Miner" and not u.order then
					local res = nearestResource(u.pos, "Gold")
					u.order = res and { type = "Gather", resource = res.id, resType = "Gold" } or nil
				end
			end
			army = {}
			for _, u in Sim.unitsOf(teamId) do
				if u.def.role ~= "Miner" then
					table.insert(army, u)
				end
			end
		end
	end
	for i, u in army do
		u.hold = false
		if stance == "Advance" then
			u.order = { type = "AttackMove", pos = enemyKeep }
		elseif stance == "Defend" then
			u.order = { type = "AttackMove", pos = formation(team.def.rally, i, #army) }
		else
			u.order = { type = "Garrison", structure = team.keepId }
		end
	end
	return true
end

-- Place a structure (cmd.structureType + cmd.position) or send miners to an unfinished one
-- (cmd.structureId). cmd.unitIds = the miners that will build it.
function handlers.Build(teamId, cmd)
	local team = Sim.teams[teamId]
	local site = typeof(cmd.structureId) == "number" and Sim.entities[cmd.structureId]
	if not site then
		local def = typeof(cmd.structureType) == "string" and Game.Structures[cmd.structureType]
		local pos = validPos(cmd.position)
		if not def or not pos then
			return false, "bad build"
		end
		if dist(pos, Game.Teams[Sim.enemyTeam(teamId)].keep) < Game.BuildExclusion then
			return false, "too close to the enemy keep"
		end
		for _, e in Sim.entities do
			if e.kind ~= "Unit" and dist(pos, e.pos) < e.radius + def.radius then
				return false, "blocked"
			end
		end
		if team.gold < def.gold then
			return false, "not enough resources"
		end
		team.gold -= def.gold

		local prefab: Instance? = ReplicatedStorage:FindFirstChild("Assets")
		for _, step in { "Models", "Structures", cmd.structureType } do
			prefab = prefab and prefab:FindFirstChild(step)
		end
		local part: BasePart
		if prefab and prefab:IsA("BasePart") then
			part = prefab:Clone()
		else -- shortcut: plain block until a prefab exists in Assets.Models.Structures
			part = Instance.new("Part")
			part.Size = def.size
			part.Material = Enum.Material.Cobblestone
			part.MaterialVariant = "FortStone"
			part.Color = teamId == 1 and Color3.fromRGB(120, 130, 150) or Color3.fromRGB(110, 80, 84)
		end
		part.Anchored = true
		part.CFrame = CFrame.new(pos + Vector3.new(0, part.Size.Y / 2, 0))
		site = register("Structure", teamId, cmd.structureType, pos, def.hp, part)
		site.sdef = def
		site.radius = def.radius
		site.cooldown = 0
		site.built = false
		site.progress = 0
		site.hp = def.hp * 0.1
		part:SetAttribute("HP", math.ceil(site.hp))
		part:SetAttribute("Built", false)
		part:SetAttribute("Progress", 0)
		part.Parent = folders.Structures
	elseif site.kind ~= "Structure" or site.team ~= teamId or site.built ~= false then
		return false, "bad site"
	end
	for _, u in ownUnits(teamId, cmd.unitIds) do
		if u.def.role == "Miner" and u.carry == 0 then
			u.order = { type = "Build", structure = site.id }
		end
	end
	return true, site.id
end

function handlers.Train(teamId, cmd)
	local team = Sim.teams[teamId]
	local def = typeof(cmd.unitType) == "string" and Units.Defs[cmd.unitType]
	if not def or def.faction ~= team.def.faction then
		return false, "bad unit"
	end
	if #team.queue >= Game.MaxQueue then
		return false, "queue full"
	end
	if team.pop + def.pop > team.popCap then
		return false, "population cap"
	end
	if team.gold < def.gold or team.mana < def.mana then
		return false, "not enough resources"
	end
	team.gold -= def.gold
	team.mana -= def.mana
	team.pop += def.pop -- reserved at purchase so the cap can't be overshot through the queue
	table.insert(team.queue, { typeId = cmd.unitType, t = def.trainTime, total = def.trainTime })
	return true
end

-- The single entry point for players and AI. Returns ok, reason.
function Sim.execute(teamId: number, cmd: any): (boolean, string?)
	if not Sim.running or not Sim.teams[teamId] or typeof(cmd) ~= "table" then
		return false, "not running"
	end
	local handler = typeof(cmd.type) == "string" and handlers[cmd.type]
	if not handler then
		return false, "unknown command"
	end
	return handler(teamId, cmd)
end

-- map = { keeps = { [teamId] = BasePart }, resources = { { part = BasePart, def = Game.Resources[i] } } }
function Sim.start(map)
	folders.Units = folder("Units", Workspace)
	folders.Structures = folder("Structures", Workspace)
	folders.Resources = folder("Resources", Workspace)
	stateFolder = folder("MatchState", ReplicatedStorage)

	for _, r in map.resources do
		local e = register("Resource", nil, r.def.type, r.def.pos, 1, r.part)
		e.resType = r.def.type
		e.amount = r.def.amount
		e.rich = r.def.rich
		e.radius = Game.ResourceRadius
		r.part:SetAttribute("Amount", e.amount)
		r.part:SetAttribute("Rich", r.def.rich or false)
		r.part.Parent = folders.Resources
	end

	for teamId, def in Game.Teams do
		local team = {
			id = teamId, def = def, gold = Game.Start.gold, mana = Game.Start.mana, pop = 0, popCap = Game.Start.popCap,
			queue = {}, stance = "Defend", folder = folder("Team" .. teamId, stateFolder),
		}
		team.folder:SetAttribute("Faction", def.faction)
		Sim.teams[teamId] = team

		local keep = register("Structure", teamId, "Keep", def.keep, Game.Keep.hp, map.keeps[teamId])
		keep.radius = Game.Keep.radius
		keep.cooldown = 0
		keep.garrison = {}
		keep.part:SetAttribute("GarrisonCount", 0)
		keep.part.Parent = folders.Structures
		team.keepId = keep.id
		team.dropoffs = { keep.id }
		team.folder:SetAttribute("KeepId", keep.id)

		local minerType = Units.Roster[def.faction][1]
		for i = 1, Game.Start.miners do
			local u = spawnUnit(teamId, minerType, def.spawn + Vector3.new(0, 0, (i - 1.5) * 4))
			team.pop += u.def.pop
			local res = nearestResource(u.pos, "Gold")
			u.order = res and { type = "Gather", resource = res.id, resType = "Gold" } or nil
		end
		syncTeam(team)
	end

	Sim.running = true
	local acc = 0
	RunService.Heartbeat:Connect(function(dt)
		if not Sim.running then
			return
		end
		acc = math.min(acc + dt, STEP * 4)
		while acc >= STEP do
			acc -= STEP
			step(STEP)
		end
	end)
end

return Sim
