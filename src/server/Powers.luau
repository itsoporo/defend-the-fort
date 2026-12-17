--!strict
-- Overseer powers (Config.Powers): the Cast command and what each power does. Sim owns the
-- entities; this module reads them, deals damage through Sim.damage, heals, and hands out the
-- unit buff Sim reads in combat and movement (u.buff = { damage, speed, expires }, os.clock time).
-- Replicates cooldowns as MatchState.TeamN.PowerReady_<id> (server time when ready again) and fires
-- the "Power" event (Strike: Telegraph / Storm / Bolt / End; Rally, Mend: Impact) for VFX and sound. Contract: docs/CONTRACTS.md

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config.Powers)
local Net = require(Shared.Net)

local HEAL_TICKS = 8
local STORM_TICK = 0.1 -- Strike's update step
local STORM_SEND = 0.25 -- how often clients get the storm's position
local stormId = 0

type Def = Config.Def
type Buff = { damage: number, speed: number, expires: number }
-- The slice of Sim's entity / team rows this module touches (see Sim.luau).
type Entity = { id: number, kind: string, team: number?, hp: number, maxHp: number, part: BasePart, pos: Vector3, garrisonedIn: number?, untargetable: boolean?, buff: Buff?, def: { flying: boolean? }? }
type Team = { mana: number, folder: Instance, powerReady: { [string]: number }? }
type SimApi = {
	entities: { [number]: Entity },
	teams: { [number]: Team },
	running: boolean,
	damage: (target: Entity, amount: number, attacker: Entity?) -> (),
	edgeDist: (pos: Vector3, e: Entity) -> number,
	validPos: (p: any) -> Vector3?,
}

local Powers = {}

-- Living, ungarrisoned entities within `radius` of pos (edge distance, so walls and keeps count by
-- their footprint). hostile: units and structures not of teamId; otherwise teamId's own units.
local function inside(Sim: SimApi, teamId: number, pos: Vector3, radius: number, hostile: boolean): { Entity }
	local out = {}
	for _, e in Sim.entities do
		local wanted = if hostile then e.team ~= nil and e.team ~= teamId and (e.kind == "Unit" or e.kind == "Structure")
			else e.team == teamId and e.kind == "Unit"
		if wanted and e.hp > 0 and not e.garrisonedIn and Sim.edgeDist(pos, e) <= radius then
			table.insert(out, e)
		end
	end
	return out
end

local function ids(list: { Entity }): { number }
	local out = {}
	for i, e in list do
		out[i] = e.id
	end
	return out
end

local function fire(teamId: number, id: string, pos: Vector3, radius: number, phase: string, extra: { [string]: any }?)
	local data: { [string]: any } = { team = teamId, power = id, position = pos, radius = radius, phase = phase }
	for k, v in extra or {} do
		data[k] = v
	end
	Net.Event:FireAllClients("Power", data)
end

local effects: { [string]: (Sim: SimApi, teamId: number, def: Def, pos: Vector3) -> () } = {}

-- A storm at `pos` for def.duration s: drifts toward the enemy units near it and calls one bolt at a
-- time on the nearest (not the one it just hit). Structures only when no unit is in reach.
function effects.Strike(Sim, teamId, def, pos)
	stormId += 1
	local id, reach, delay, duration = stormId, def.radius, def.delay or 0.5, def.duration or 7
	local interval, follow, speed = def.interval or 0.7, def.followRange or 30, def.followSpeed or 5
	fire(teamId, "Strike", pos, reach, "Telegraph", { delay = delay, duration = duration, id = id })
	task.spawn(function()
		task.wait(delay)
		local storm, last = pos, nil :: Entity?
		local now = os.clock()
		local endAt, nextBolt, nextSend = now + duration, now, now
		while Sim.running and now < endAt do
			local sum, n = Vector3.zero, 0
			local best: Entity?, bestD, spare: Entity?, spareD, structure: Entity?, structureD = nil, math.huge, nil, math.huge, nil, math.huge
			for _, e in inside(Sim, teamId, storm, math.max(follow, reach), true) do
				local d = Sim.edgeDist(storm, e)
				if e.kind == "Unit" then
					sum += Vector3.new(e.pos.X, 0, e.pos.Z)
					n += 1
					if d <= reach then
						if e ~= last and d < bestD then
							best, bestD = e, d
						elseif e == last and d < spareD then
							spare, spareD = e, d
						end
					end
				elseif d <= reach and d < structureD and not e.untargetable then
					structure, structureD = e, d
				end
			end
			if now >= nextBolt then
				local victim = best or spare or structure
				if victim then
					nextBolt = now + interval
					last = victim
					fire(teamId, "Strike", victim.pos, reach, "Bolt", { id = id, from = storm })
					Sim.damage(victim, (def.damage or 0) * (if victim.kind == "Structure" then def.structureMult or 1 else 1))
				end
			end
			if n > 0 then -- follow them, never overshoot the centroid
				local to = Vector3.new(sum.X / n - storm.X, 0, sum.Z / n - storm.Z)
				local step = math.min(to.Magnitude, speed * STORM_TICK)
				if step > 0.01 then
					storm += to.Unit * step
				end
			end
			if now >= nextSend then
				nextSend = now + STORM_SEND
				fire(teamId, "Strike", storm, reach, "Storm", { id = id })
			end
			task.wait(STORM_TICK)
			now = os.clock()
		end
		fire(teamId, "Strike", storm, reach, "End", { id = id })
	end)
end

function effects.Rally(Sim, teamId, def, pos)
	local duration = def.duration or 10
	local allies = inside(Sim, teamId, pos, def.radius, false)
	local buff: Buff = { damage = def.damageMult or 1, speed = def.speedMult or 1, expires = os.clock() + duration }
	for _, u in allies do
		u.buff = buff
		u.part:SetAttribute("Buff", "Rally")
	end
	fire(teamId, "Rally", pos, def.radius, "Impact", { targets = ids(allies), duration = duration })
	task.delay(duration, function()
		for _, u in allies do
			if u.buff == buff then -- a later rally replaced it and clears it itself
				u.buff = nil
				u.part:SetAttribute("Buff", nil)
			end
		end
	end)
end

function effects.Mend(Sim, teamId, def, pos)
	local duration, perTick = def.duration or 4, (def.heal or 0) / HEAL_TICKS
	local allies = inside(Sim, teamId, pos, def.radius, false)
	fire(teamId, "Mend", pos, def.radius, "Impact", { targets = ids(allies), duration = duration })
	task.spawn(function()
		for _ = 1, HEAL_TICKS do
			task.wait(duration / HEAL_TICKS)
			for _, u in allies do
				if Sim.entities[u.id] == u and u.hp > 0 then
					u.hp = math.min(u.maxHp, u.hp + perTick)
					u.part:SetAttribute("HP", math.ceil(u.hp))
				end
			end
		end
	end)
end

-- cmd = { power = id, position = Vector3 }. Returns ok, reason like every Sim handler.
function Powers.cast(Sim: SimApi, teamId: number, cmd: { [string]: any }): (boolean, string?)
	local id = cmd.power
	local def = if typeof(id) == "string" then Config.Defs[id] else nil
	local pos = if def then Sim.validPos(cmd.position) else nil
	if not def or not pos or not effects[id] then
		return false, "bad power"
	end
	local team = Sim.teams[teamId]
	local ready = team.powerReady or {}
	team.powerReady = ready
	local now = Workspace:GetServerTimeNow()
	if now < (ready[id] or 0) then
		return false, "not ready"
	end
	if team.mana < def.mana then
		return false, "not enough mana"
	end
	team.mana -= def.mana
	ready[id] = now + def.cooldown
	team.folder:SetAttribute("PowerReady_" .. id, ready[id])
	effects[id](Sim, teamId, def, pos)
	return true, nil
end

return Powers
