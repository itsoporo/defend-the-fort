--!strict
-- Possession (P): a player drives ONE unit directly, own or enemy (never a structure or the Statue), one
-- per team. Sim owns the entities; while `u.possessedBy` is set Sim.stepUnit hands the unit to `step` here
-- instead of orders and AI. Commands (Sim handlers): Possess / Unpossess / PossessMove / PossessAbility.
-- The unit keeps its `order` and `hold`, so releasing it returns it to what it was doing.
-- Replicated: unit part attributes Possessed, PossessedBy, Blocking, Cd_Q / Cd_E / Cd_R (server time the
-- slot is ready again); MatchState.TeamN.PossessedId (entity id, 0 = none). Event "Ability" for the VFX.
-- Kits and numbers: Shared/Config/Abilities. Contract: docs/CONTRACTS.md "Possession".
-- shortcut: an aimed arrow is resolved on the ray at fire time (targets that walk 2.5 studs off the
-- line before it lands dodge it); upgrade to stepping real projectiles if that ever feels wrong.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Abilities = require(Shared.Config.Abilities)
local Game = require(Shared.Config.Game)
local Net = require(Shared.Net)

local HIT_R = 1 -- studs: how fat a unit is to an arrow
local MELEE_GRACE = 0.6 -- studs past def.range a swing still connects
local FRONT = 0.2 -- dot(facing, toTarget) a melee target must beat (about 78 degrees each side)
local DASH_HIT_R = 1.8 -- studs: who a charge strikes
local MIN_PAUSE = 0.35 -- s between two abilities

-- Loose views of Sim's entity rows and of the slice of Sim used here (see Sim.luau).
type E = { [string]: any }
type SimApi = {
	entities: { [number]: E }, teams: { [number]: E }, running: boolean,
	damage: (E, number, E?) -> (), edgeDist: (Vector3, E) -> number, closest: (E, Vector3) -> Vector3,
	clampToMap: (Vector3) -> Vector3, moveToward: (E, Vector3, number, number?) -> boolean, restore: (E, number) -> number,
	healCast: (E, E, E?) -> (), castBolt: (E, E?, Vector3?) -> (), burst: (E, Vector3, number, number) -> (),
	setState: (E, string) -> (), validPos: (any) -> Vector3?, mod: (number?, string, string?) -> number,
}
type Input = { dir: Vector3, aim: Vector3, attack: boolean, block: boolean, at: number }
type Dash = { dir: Vector3, left: number, speed: number, damage: number?, stun: number?, struck: { [E]: boolean } }

local Possession = {}

local possessed: { [number]: E } = {} -- [teamId] = the unit

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

-- Unit direction on the ground, or nil when there is none.
local function heading(v: Vector3): Vector3?
	local f = flat(v)
	return if f.Magnitude > 0.05 then f.Unit else nil
end

local function alive(Sim: SimApi, e: E?): boolean
	return e ~= nil and Sim.entities[e.id] == e and e.hp > 0 and not e.garrisonedIn
end

local function setFolder(Sim: SimApi, teamId: number, id: number)
	local team = Sim.teams[teamId]
	if team then
		local folder: Instance = team.folder
		folder:SetAttribute("PossessedId", id)
	end
end

-- Drops all per-possession state of a unit whose part still exists.
local function clear(u: E)
	u.possessedBy, u.pIn, u.blockMult, u.speedMult, u.dash, u.dashSpeed, u.guardSpeed = nil, nil, nil, nil, nil, nil, nil
	local part: BasePart = u.part
	for _, name in { "Possessed", "PossessedBy", "Blocking", "Cd_Q", "Cd_E", "Cd_R" } do
		part:SetAttribute(name, nil)
	end
end

function Possession.release(Sim: SimApi, teamId: number): (boolean, string?)
	local u = possessed[teamId]
	possessed[teamId] = nil
	setFolder(Sim, teamId, 0)
	if not u then
		return false, "not possessing"
	end
	if Sim.entities[u.id] == u then
		clear(u)
		Sim.setState(u, "Idle")
	end
	return true, nil
end

-- Sim.kill: the possessed unit died; its part is about to go, so only the team's record is cleared.
function Possession.died(Sim: SimApi, u: E)
	local teamId = u.possessedBy
	if teamId and possessed[teamId] == u then
		possessed[teamId] = nil
		setFolder(Sim, teamId, 0)
	end
	u.possessedBy = nil
end

function Possession.possess(Sim: SimApi, teamId: number, cmd: { [string]: any }): (boolean, string?)
	local u = if typeof(cmd.unitId) == "number" then Sim.entities[cmd.unitId] else nil
	if not u or u.kind ~= "Unit" or u.hp <= 0 or u.garrisonedIn then
		return false, "cannot possess that"
	end
	if u.possessedBy and u.possessedBy ~= teamId then
		return false, "already possessed"
	end
	if possessed[teamId] == u then
		return true, nil
	end
	if possessed[teamId] then
		Possession.release(Sim, teamId) -- one per team: switching drops the old one
	end
	possessed[teamId] = u
	u.possessedBy = teamId
	u.pIn = { dir = Vector3.zero, aim = u.pos + u.facing * 10, attack = false, block = false, at = os.clock() } :: Input
	u.abReady = {}
	u.dash, u.stunUntil = nil, nil
	local part: BasePart = u.part
	part:SetAttribute("Possessed", true)
	part:SetAttribute("PossessedBy", teamId)
	local kit = Abilities.of(u.typeId)
	for _, slot in Abilities.Slots do
		part:SetAttribute("Cd_" .. slot, if (kit :: any)[slot] then 0 else nil)
	end
	setFolder(Sim, teamId, u.id)
	return true, nil
end

-- cmd = { dir = Vector3 (world, flat; zero = stand), aim = Vector3 (world point under the mouse), attack, block }
function Possession.input(Sim: SimApi, teamId: number, cmd: { [string]: any }): (boolean, string?)
	local u = possessed[teamId]
	if not u or Sim.entities[u.id] ~= u then
		return false, "not possessing"
	end
	local dir = cmd.dir
	if typeof(dir) ~= "Vector3" or dir ~= dir then
		return false, "bad direction"
	end
	local inp: Input = u.pIn
	inp.dir = heading(dir) or Vector3.zero
	local aim = cmd.aim
	if typeof(aim) == "Vector3" and aim == aim then -- not clamped to the map: aiming past the edge must still point the right way
		inp.aim = Vector3.new(math.clamp(aim.X, -400, 400), 0, math.clamp(aim.Z, -400, 400))
	end
	inp.attack, inp.block, inp.at = cmd.attack == true, cmd.block == true, os.clock()
	return true, nil
end

---- Shared helpers for attacks and abilities ----

-- Living enemy units and structures whose footprint reaches within `radius` of `at`.
local function enemiesIn(Sim: SimApi, u: E, at: Vector3, radius: number): { E }
	local out = {}
	for _, e in Sim.entities do
		if e.team and e.team ~= u.team and e.hp > 0 and not e.garrisonedIn and not e.untargetable and Sim.edgeDist(at, e) <= radius then
			table.insert(out, e)
		end
	end
	return out
end

local function alliesIn(Sim: SimApi, u: E, radius: number): { E }
	local out = {}
	for _, e in Sim.entities do
		if e.kind == "Unit" and e.team == u.team and e.hp > 0 and not e.garrisonedIn and flat(e.pos - u.pos).Magnitude <= radius then
			table.insert(out, e)
		end
	end
	return out
end

-- The nearest enemy in front of u within `reach` studs of its edge.
local function foeInFront(Sim: SimApi, u: E, reach: number): E?
	local best, bestD
	for _, e in enemiesIn(Sim, u, u.pos, reach) do
		local to = flat(Sim.closest(e, u.pos) - u.pos)
		local d = Sim.edgeDist(u.pos, e)
		if (to.Magnitude < 0.6 or u.facing:Dot(to.Unit) > FRONT) and (not bestD or d < bestD) then
			best, bestD = e, d
		end
	end
	return best
end

local function stun(e: E, seconds: number)
	if e.kind == "Unit" then
		e.stunUntil = math.max(e.stunUntil or 0, os.clock() + seconds)
	end
end

local function swing(u: E)
	u.tick += 1
	;(u.part :: BasePart):SetAttribute("AttackTick", u.tick)
end

local function announce(u: E, slot: Abilities.Slot, extra: { [string]: any }?)
	local data: { [string]: any } = { unit = u.id, team = u.team, typeId = u.typeId, name = slot.name, kind = slot.kind, position = u.pos, radius = slot.radius, aim = nil }
	for k, v in extra or {} do
		data[k] = v
	end
	Net.Event:FireAllClients("Ability", data)
end

-- One arrow along `dir` (a unit vector on the ground). Stops at the first thing it meets, or, piercing, passes
-- through all of them. Damage lands when the arrow does, on whoever is still near the impact point.
local function shoot(Sim: SimApi, u: E, dir: Vector3, range: number, mult: number, pierce: boolean)
	local from: Vector3 = u.pos
	local hits: { { t: number, e: E } } = {}
	for _, e in Sim.entities do
		if e.team and e.team ~= u.team and e.hp > 0 and not e.garrisonedIn and not e.untargetable then
			local p: Vector3 = if e.a then Sim.closest(e, from + dir * math.max((e.pos - from):Dot(dir), 0)) else e.pos
			local t = (p - from):Dot(dir)
			if t > 0 and t <= range + e.radius and (p - (from + dir * t)).Magnitude <= e.radius + (if e.kind == "Unit" then HIT_R else 0.3) then
				table.insert(hits, { t = t, e = e })
			end
		end
	end
	table.sort(hits, function(a: { t: number, e: E }, b: { t: number, e: E }): boolean
		return a.t < b.t
	end)
	local reach = if not pierce and hits[1] then hits[1].t else range
	Net.Event:FireAllClients("Projectile", {
		from = u.id, to = if hits[1] then hits[1].e.id else 0, fromPos = from, toPos = from + dir * reach, kind = "Arrow",
		time = math.max(0.1, reach / Game.ProjectileSpeed), count = 1,
	})
	for i, h in hits do
		if i > 1 and not pierce then
			break
		end
		local landing = from + dir * h.t
		task.delay(math.max(0.1, h.t / Game.ProjectileSpeed), function()
			if alive(Sim, h.e) and flat(h.e.pos - landing).Magnitude <= 2.5 + h.e.radius then
				Sim.damage(h.e, u.def.damage * mult, u)
			end
		end)
	end
end

---- Ability kinds: (Sim, unit, slot, aim direction, aim point) ----

local kinds: { [string]: (Sim: SimApi, u: E, s: Abilities.Slot, aimDir: Vector3, aim: Vector3) -> () } = {}

function kinds.bash(Sim, u, s)
	swing(u)
	local foe = foeInFront(Sim, u, u.def.range + (s.reach or 0))
	if foe then
		Sim.damage(foe, u.def.damage * (s.damage or 1), u)
		stun(foe, s.stun or 0)
	end
	announce(u, s, { position = if foe then foe.pos else u.pos + u.facing * 2 })
end

function kinds.warcry(Sim, u, s)
	local duration = s.duration or 5
	local buff = { damage = s.damage or 1, speed = s.speed or 1, expires = os.clock() + duration }
	local allies = alliesIn(Sim, u, s.radius or 10)
	for _, e in allies do
		e.buff = buff
		;(e.part :: BasePart):SetAttribute("Buff", "Rally") -- the client draws the rage aura on it
	end
	task.delay(duration, function()
		for _, e in allies do
			if e.buff == buff and Sim.entities[e.id] == e then -- a later buff replaced it and clears itself
				e.buff = nil
				;(e.part :: BasePart):SetAttribute("Buff", nil)
			end
		end
	end)
	announce(u, s)
end

function kinds.spin(Sim, u, s)
	swing(u)
	for _, e in enemiesIn(Sim, u, u.pos, s.radius or 4) do
		Sim.damage(e, u.def.damage * (s.damage or 1), u)
	end
	announce(u, s)
end

function kinds.slam(Sim, u, s)
	swing(u)
	for _, e in enemiesIn(Sim, u, u.pos, s.radius or 6) do
		Sim.damage(e, u.def.damage * (s.damage or 1), u)
		stun(e, s.stun or 0)
	end
	announce(u, s)
end

function kinds.dash(Sim, u, s, aimDir)
	local dir = if s.dir == "back" then -aimDir else aimDir
	u.dash = { dir = dir, left = s.dist or 8, speed = s.speed or 30, damage = if s.damage then u.def.damage * s.damage else nil, stun = s.stun, struck = {} } :: Dash
	announce(u, s, { dir = dir })
end

function kinds.brace(_Sim, u, s)
	u.guardUntil, u.guardMult, u.guardSpeed = os.clock() + (s.duration or 4), s.taken or 0.5, s.speed
	announce(u, s)
end

function kinds.volley(Sim, u, s, aimDir)
	local n = math.max(s.arrows or 3, 1)
	local range = u.def.range * Sim.mod(u.team, "archerRange")
	for i = 1, n do
		local angle = if n == 1 then 0 else math.rad(((i - 1) / (n - 1) - 0.5) * (s.spread or 30))
		shoot(Sim, u, (CFrame.Angles(0, angle, 0) * aimDir) :: Vector3, range, s.damage or 1, false)
	end
	swing(u)
	announce(u, s)
end

function kinds.pierce(Sim, u, s, aimDir)
	swing(u)
	shoot(Sim, u, aimDir, u.def.range * Sim.mod(u.team, "archerRange") * (s.range or 1), s.damage or 1, true)
	announce(u, s)
end

function kinds.nova(Sim, u, s)
	swing(u)
	Sim.burst(u, u.pos, s.radius or 8, s.damage or 1)
	announce(u, s)
end

function kinds.meteor(Sim, u, s, aimDir, aim)
	local to = flat(aim - u.pos)
	local at = Sim.clampToMap(u.pos + aimDir * math.min(to.Magnitude, s.range or 30))
	local delay = s.delay or 1
	swing(u)
	announce(u, s, { position = at, phase = "Telegraph", delay = delay })
	task.delay(delay, function()
		if Sim.running then
			announce(u, s, { position = at, phase = "Impact" })
			Sim.burst(u, at, s.radius or 6, s.damage or 1) -- if the caster fell meanwhile, it still lands (u.def stays)
		end
	end)
end

function kinds.mend(Sim, u, s)
	swing(u)
	for _, e in alliesIn(Sim, u, s.radius or 10) do
		local gained = Sim.restore(e, (u.def.heal or 0) * (s.damage or 1))
		Net.Event:FireAllClients("Heal", { from = u.id, to = e.id, amount = gained, team = u.team })
	end
	announce(u, s)
end

function kinds.ward(Sim, u, s)
	local until_ = os.clock() + (s.duration or 5)
	for _, e in alliesIn(Sim, u, s.radius or 10) do
		e.guardUntil, e.guardMult = until_, s.taken or 0.6
	end
	announce(u, s)
end

function kinds.drainAll(Sim, u, s)
	swing(u)
	local total = 0
	for _, e in enemiesIn(Sim, u, u.pos, s.radius or 8) do
		local amount = u.def.damage * (s.damage or 1)
		Sim.damage(e, amount, u)
		total += amount
	end
	local gained = Sim.restore(u, total * (s.siphon or 0))
	Net.Event:FireAllClients("Heal", { from = u.id, to = u.id, amount = gained, team = u.team })
	announce(u, s)
end

function kinds.wither(Sim, u, s)
	local now = os.clock()
	for _, e in enemiesIn(Sim, u, u.pos, s.radius or 10) do
		if e.kind == "Unit" then
			e.curseUntil, e.curseMult = now + (s.duration or 5), s.curse or 1.2
		end
	end
	announce(u, s)
end

-- cmd = { slot = "Q" | "E" | "R" }
function Possession.ability(Sim: SimApi, teamId: number, cmd: { [string]: any }): (boolean, string?)
	local u = possessed[teamId]
	if not u or Sim.entities[u.id] ~= u then
		return false, "not possessing"
	end
	local name = cmd.slot
	local slot: Abilities.Slot? = if name == "Q" or name == "E" or name == "R" then (Abilities.of(u.typeId) :: any)[name] else nil
	if not slot then
		return false, "no such ability"
	end
	local now = os.clock()
	if now < (u.abReady[name] or 0) or u.dash or (u.stunUntil or 0) > now then
		return false, "not ready"
	end
	local inp: Input = u.pIn
	local aimDir = heading(inp.aim - u.pos) or u.facing
	u.abReady[name] = now + slot.cooldown
	;(u.part :: BasePart):SetAttribute("Cd_" .. name, Workspace:GetServerTimeNow() + slot.cooldown)
	u.cooldown = math.max(u.cooldown, MIN_PAUSE)
	kinds[slot.kind](Sim, u, slot, aimDir, inp.aim)
	return true, nil
end

---- The per-step drive (called from Sim.stepUnit) ----

local function melee(Sim: SimApi, u: E)
	local foe = foeInFront(Sim, u, u.def.range + MELEE_GRACE)
	u.cooldown = u.def.cooldown
	swing(u)
	if foe then
		Sim.damage(foe, u.def.damage, u)
	end
end

-- Left click / Space: the unit's ordinary attack, aimed by hand. Returns true when it was used.
local function attack(Sim: SimApi, u: E, kit: Abilities.Kit, inp: Input, aimDir: Vector3): boolean
	local def = u.def
	local style = kit.attack
	if style == "melee" then
		melee(Sim, u)
	elseif style == "arrow" then
		u.cooldown = def.cooldown
		swing(u)
		shoot(Sim, u, aimDir, def.range * Sim.mod(u.team, "archerRange"), 1, false)
	elseif style == "bolt" then
		u.cooldown = def.cooldown
		swing(u)
		local at = Sim.clampToMap(u.pos + aimDir * math.clamp(flat(inp.aim - u.pos).Magnitude, 3, def.range))
		Sim.castBolt(u, nil, at)
	elseif style == "heal" then
		local patient, bestD
		for _, e in Sim.entities do
			if e.kind == "Unit" and e.team == u.team and e.hp > 0 and e.hp < e.maxHp and not e.garrisonedIn and flat(e.pos - u.pos).Magnitude <= def.range then
				local d = flat(e.pos - inp.aim).Magnitude
				if not bestD or d < bestD then
					patient, bestD = e, d
				end
			end
		end
		if not patient then
			return false -- nobody hurt in reach: no cast, no cooldown
		end
		Sim.healCast(u, patient, nil)
	elseif style == "drain" then
		local foe, bestD
		for _, e in Sim.entities do
			if e.kind == "Unit" and e.team ~= u.team and e.hp > 0 and not e.garrisonedIn and flat(e.pos - u.pos).Magnitude <= def.range then
				local d = flat(e.pos - inp.aim).Magnitude
				if not bestD or d < bestD then
					foe, bestD = e, d
				end
			end
		end
		if not foe then
			return false
		end
		Sim.healCast(u, u, foe)
	else
		return false
	end
	return true
end

local function stepDash(Sim: SimApi, u: E, d: Dash, dt: number)
	local before: Vector3 = u.pos
	u.dashSpeed = d.speed
	Sim.moveToward(u, before + d.dir * 6, dt, 0)
	local moved = flat(u.pos - before).Magnitude
	d.left -= moved
	if moved < d.speed * dt * 0.5 then
		d.left = 0 -- blocked by a wall
	end
	if d.damage then
		for _, e in enemiesIn(Sim, u, u.pos, DASH_HIT_R) do
			if not d.struck[e] then
				d.struck[e] = true
				Sim.damage(e, d.damage, u)
				if d.stun then
					stun(e, d.stun)
				end
			end
		end
	end
	if d.left <= 0.05 then
		u.dash, u.dashSpeed = nil, nil
	end
end

-- Keeps a possessed unit out of the other teams' bases (Game.Base.noGo around their keeps). A unit already inside may
-- only move outward.
local function keepOutOfBases(Sim: SimApi, u: E, before: Vector3)
	for id, team in Sim.teams do
		if id ~= u.team then
			local c: Vector3 = team.def.keep
			local flatNew, flatOld = Vector3.new(u.pos.X - c.X, 0, u.pos.Z - c.Z), Vector3.new(before.X - c.X, 0, before.Z - c.Z)
			local r = Game.Base.noGo
			if flatNew.Magnitude < r and flatNew.Magnitude < flatOld.Magnitude then
				local edge = if flatOld.Magnitude >= r and flatNew.Magnitude > 0.01 then c + flatNew.Unit * r else before
				u.pos = Vector3.new(edge.X, before.Y, edge.Z)
				if u.dash then
					u.dash.left = 0 -- a dash that hits the boundary ends there
				end
			end
		end
	end
end

function Possession.step(Sim: SimApi, u: E, dt: number)
	local kit = Abilities.of(u.typeId)
	local before: Vector3 = u.pos
	local inp: Input = u.pIn
	local now = os.clock()
	local live = now - inp.at < Abilities.Stale
	local dir = if live then inp.dir else Vector3.zero
	local aimDir = heading(inp.aim - u.pos) or u.facing

	local blocking = live and inp.block and kit.block ~= nil and u.dash == nil
	if blocking ~= (u.blockMult ~= nil) then
		u.blockMult = if blocking then kit.block else nil
		;(u.part :: BasePart):SetAttribute("Blocking", if blocking then true else nil)
	end
	local guarded = u.guardUntil and u.guardUntil > now and u.guardSpeed
	u.speedMult = (if blocking then Abilities.BlockSpeed else 1) * (guarded or 1)

	local d: Dash? = u.dash
	if d then
		stepDash(Sim, u, d, dt)
		Sim.setState(u, "Move")
	elseif dir.Magnitude > 0 then
		Sim.moveToward(u, u.pos + dir * 6, dt, 0)
		Sim.setState(u, "Move")
	else
		Sim.setState(u, "Idle")
	end
	keepOutOfBases(Sim, u, before)
	u.facing, u.moved = aimDir, true -- it looks where the mouse points, whatever way it walks

	if live and inp.attack and not blocking and not u.dash and u.cooldown <= 0 then
		attack(Sim, u, kit, inp, aimDir)
	end
end

return Possession
