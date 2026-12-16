--!strict
-- Overseer powers (Config.Powers): the Cast command and what each power does. Sim owns the
-- entities; this module reads them, deals damage through Sim.damage, heals, and hands out the
-- unit buff Sim reads in combat and movement (u.buff = { damage, speed, expires }, os.clock time).
-- Replicates cooldowns as MatchState.TeamN.PowerReady_<id> (server time when ready again) and fires
-- the "Power" event (Telegraph / Impact) for VFX and sound. Contract: docs/CONTRACTS.md

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config.Powers)
local Net = require(Shared.Net)

local HEAL_TICKS = 8

type Def = Config.Def
type Buff = { damage: number, speed: number, expires: number }
-- The slice of Sim's entity / team rows this module touches (see Sim.luau).
type Entity = { id: number, kind: string, team: number?, hp: number, maxHp: number, part: BasePart, garrisonedIn: number?, buff: Buff? }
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

function effects.Strike(Sim, teamId, def, pos)
	local delay = def.delay or 0.6
	fire(teamId, "Strike", pos, def.radius, "Telegraph", { delay = delay })
	task.delay(delay, function()
		if not Sim.running then
			return
		end
		fire(teamId, "Strike", pos, def.radius, "Impact")
		for _, e in inside(Sim, teamId, pos, def.radius, true) do -- collected first: damage can kill and remove
			Sim.damage(e, (def.damage or 0) * (if e.kind == "Structure" then def.structureMult or 1 else 1))
		end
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
