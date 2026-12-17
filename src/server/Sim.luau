--!strict
-- Authoritative match simulation: entities, orders (move / attack / attack-move / gather /
-- garrison / hold), combat, mining, training. Clients and the AI both go through Sim.execute.
-- Contract for everything replicated from here: docs/CONTRACTS.md
-- shortcut: straight-line steering + O(n^2) scans, fine to ~200 units; add a spatial grid and
-- pathfinding when walls land (M3).

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Game = require(Shared.Config.Game)
local Units = require(Shared.Config.Units)
local Upgrades = require(Shared.Config.Upgrades)
local Net = require(Shared.Net)
local Stats = require(script.Parent.Stats)
local Formations = require(Shared.Formations)
local Possession = require(script.Parent.Possession) -- direct control of one unit (P): docs/CONTRACTS.md "Possession"

-- A unit, structure or resource (docs/CONTRACTS.md "Server API"). The first line exists on every
-- entity (team is nil on resources: every reader checks it or only sees units and structures). The
-- second line is per kind: read it only where the kind guarantees it (`def` on units, `sdef` on built
-- or placed structures, `garrison` on the keep and finished towers, `links` on posts and towers,
-- `camp` on Wildkin, `buff` while an overseer power holds). Anything else goes through the indexer.
export type Entity = {
	id: number, kind: string, team: number, typeId: string, pos: Vector3, hp: number, maxHp: number, part: BasePart, radius: number,
	def: Units.UnitDef, sdef: Game.StructureDef, garrison: { Entity }, links: { Entity }, camp: Camp,
	buff: { damage: number, speed: number, expires: number },
	[string]: any,
}
-- A playing team (1 or 2). Open for the same reason.
export type Team = {
	id: number, def: Game.TeamDef, gold: number, mana: number, pop: number, popCap: number, queue: { any },
	stance: string, folder: Instance, tier: number, upgrade: { t: number, total: number }?, keepId: number,
	dropoffs: { number }, [string]: any,
}
export type Camp = { def: Game.CampDef, pos: Vector3, members: { Entity }, respawnAt: number? }

local STEP = 1 / 15
local SEPARATION = 1.1
local blockers: { Entity } = {} -- built walls
local underAttack: { [number]: Entity } = {} -- structures an enemy unit hit lately (see damage, defendTarget)
local heartOwner = 0 -- team holding the Heart (0 = nobody), see stepHeart
local alertAt: { [string]: number } = {} -- "team/kind" -> Sim.time of the last Alert event (see alert)

local Sim = {
	entities = {} :: { [number]: Entity },
	teams = {} :: { [number]: Team },
	running = false,
	winner = nil :: number?,
	time = 0, -- simulated seconds since the start
	camps = {} :: { Camp }, -- Wildkin camps
}

local nextId = 0
local folders = {}
local stateFolder: Instance

local function dist(a: Vector3, b: Vector3): number
	local dx, dz = a.X - b.X, a.Z - b.Z
	return math.sqrt(dx * dx + dz * dz)
end

-- Closest point of a footprint: walls are segments (e.a .. e.b), everything else is a disc.
local function closest(e: Entity, pos: Vector3): Vector3
	if not e.a then
		return e.pos
	end
	local ab = e.b - e.a
	return e.a + ab * math.clamp((pos - e.a):Dot(ab) / ab:Dot(ab), 0, 1)
end

local function edgeDist(pos: Vector3, e: Entity): number
	return dist(pos, closest(e, pos)) - e.radius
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

local function register(kind: string, team: number?, typeId: string, pos: Vector3, hp: number, part: BasePart): Entity
	nextId += 1
	-- the per-kind fields are filled in by the caller
	local e: Entity = { id = nextId, kind = kind, team = team, typeId = typeId, pos = pos, hp = hp, maxHp = hp, part = part, radius = 0 } :: any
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

local function setState(u: Entity, state: string)
	if u.state ~= state then
		u.state = state
		u.part:SetAttribute("State", state)
	end
end

-- Castle upgrades (Config.Upgrades) ----------------------------------------------------------------
-- team.upgrades[id] = tier bought, team.research[building] = the one under way, team.mods = the
-- multipliers the rules below read (rebuilt by refreshMods when a tier lands).
local function refreshMods(team: Team)
	local mods: { [string]: number } = {}
	for id, tier in team.upgrades do
		local def = Upgrades.Defs[id]
		if tier > 0 then
			mods[if def.target then `{def.kind}:{def.target}` else def.kind] = def.tiers[tier].value
		end
	end
	team.mods = mods
end

local function mod(teamId: number?, kind: string, target: string?): number
	local team = if teamId then Sim.teams[teamId] else nil
	return team and team.mods[if target then `{kind}:{target}` else kind] or 1
end

-- Max HP of a structure type for a team: its upgrade tier times, for walls, the material tier's bonus.
local function structureHpMult(teamId: number, typeId: string): number
	return mod(teamId, "hp", typeId) * (if typeId == "Wall" then mod(teamId, "wallTier", "Wall") else 1)
end

-- Unit def HP with the team's Armory bonus (army units only: miners are not soldiers).
local function unitMaxHp(teamId: number, def: Units.UnitDef): number
	return math.ceil(def.hp * (if def.role == "Miner" then 1 else mod(teamId, "unitHp")))
end

-- Raise (never lower) an entity's max HP, giving it the difference as current HP.
local function setMaxHp(e: Entity, maxHp: number)
	if maxHp ~= e.maxHp then
		if e.built ~= false then -- a site still rising keeps its partial HP: building fills the new maximum
			e.hp = math.clamp(e.hp + maxHp - e.maxHp, 1, maxHp)
			e.part:SetAttribute("HP", math.ceil(e.hp))
		end
		e.maxHp = maxHp
		e.part:SetAttribute("MaxHP", maxHp)
	end
end

-- Walls wear the material of the team's WallTier (tier 0 = the prefab as shipped).
local function skinWall(part: BasePart, tier: number)
	part:SetAttribute("WallTier", tier)
	local skin = Upgrades.WallSkins[tier + 1]
	if tier > 0 and skin then
		for _, d in part:GetDescendants() do
			if d:IsA("BasePart") then
				d.Material, d.Color = (Enum.Material :: any)[skin.material], skin.color
				if d:IsA("MeshPart") then
					d.TextureID = skin.texture or "" -- the baked wood texture would hide the material
				end
			end
		end
	end
end

-- A yard building shows its level (0..3, the highest tier researched there): parts with attribute MinLevel = n
-- appear once the level reaches n (banners, glow, trim; attribute Shown = their visible Transparency, default 0).
local function showLevel(part: BasePart, level: number)
	part:SetAttribute("Level", level)
	for _, d in part:GetDescendants() do
		local need = d:GetAttribute("MinLevel")
		if type(need) == "number" and d:IsA("BasePart") then
			local shown = d:GetAttribute("Shown")
			d.Transparency = if level >= need then (if type(shown) == "number" then shown else 0) else 1
		end
	end
end

-- Archers visibly standing on a structure (attribute `Archers`, read by client Render/StructureArchers):
-- the keep's built-in tier archers + garrisoned archers; a Tower's own lookout + archers inside;
-- an Outpost shows the archers sheltering in it.
local function syncArchers(s: Entity)
	local n = 0
	for _, u in s.garrison or {} do
		if u.def.ranged then
			n += 1
		end
	end
	if s.typeId == "Keep" then
		n += Game.KeepTiers[Sim.teams[s.team].tier].arrows
	elseif s.typeId == "Tower" then
		n += 1
	end
	s.part:SetAttribute("Archers", n)
end

local function syncTeam(team: Team)
	local f = team.folder
	for _, r in team.research do
		f:SetAttribute("UpgradeProgress_" .. r.id, math.floor(math.clamp(1 - r.t / r.total, 0, 1) * 100) / 100)
	end
	f:SetAttribute("Gold", math.floor(team.gold))
	f:SetAttribute("Mana", math.floor(team.mana))
	f:SetAttribute("Pop", team.pop)
	f:SetAttribute("PopCap", team.popCap)
	f:SetAttribute("Stance", team.stance)
	local q = team.queue[1]
	f:SetAttribute("QueueCount", #team.queue)
	f:SetAttribute("QueueType", q and q.typeId or "")
	f:SetAttribute("QueueProgress", q and math.clamp(1 - q.t / q.total, 0, 1) or 0)
	local queued = table.create(#team.queue)
	for i, item in team.queue do
		queued[i] = item.typeId
	end
	f:SetAttribute("Queue", table.concat(queued, ",")) -- every queued TypeId in order (HUD queue row)
	local q2 = team.queue2[1] -- the Barracks queue (BarracksId = 0 until one is built)
	local queued2 = table.create(#team.queue2)
	for i, item in team.queue2 do
		queued2[i] = item.typeId
	end
	f:SetAttribute("BarracksId", team.barracksId)
	f:SetAttribute("BarracksQueueCount", #team.queue2)
	f:SetAttribute("BarracksQueueType", q2 and q2.typeId or "")
	f:SetAttribute("BarracksQueueProgress", q2 and math.clamp(1 - q2.t / q2.total, 0, 1) or 0)
	f:SetAttribute("BarracksQueue", table.concat(queued2, ","))
	f:SetAttribute("KeepTier", team.tier)
	local statue = Sim.entities[team.statueId]
	f:SetAttribute("StatueHP", if statue then math.ceil(statue.hp) else 0)
	local up = team.upgrade
	f:SetAttribute("KeepUpgradeProgress", up and math.clamp(1 - up.t / up.total, 0, 1) or 0)
end

function Sim.enemyTeam(teamId: number): number
	return teamId == 1 and 2 or 1
end

function Sim.getTeam(teamId: number): Team
	return Sim.teams[teamId]
end

-- Brutal AI handicap; never called for player teams.
function Sim.setIncomeMult(teamId: number, mult: number)
	Sim.teams[teamId].incomeMult = mult
end

function Sim.unitsOf(teamId: number): { Entity }
	local out = {}
	for _, e in Sim.entities do
		if e.kind == "Unit" and e.team == teamId then
			table.insert(out, e)
		end
	end
	return out
end

function Sim.resources(): { Entity }
	local out = {}
	for _, e in Sim.entities do
		if e.kind == "Resource" then
			table.insert(out, e)
		end
	end
	return out
end

-- Melee units (swords, spears, giants, miners) cannot reach a flyer: only archers, mages, drain casters and arrows can.
local function isMelee(def: Units.UnitDef): boolean
	return not (def.ranged or def.bolt or def.heal or def.flying)
end

-- Height of the entity's body above the ground, added to the Y of projectile endpoints.
local function air(e: Entity): Vector3
	return Vector3.new(0, e.hover or 0, 0)
end

-- groundOnly: the seeker is a melee unit, which skips flyers.
local function nearestEnemy(pos: Vector3, teamId: number, radius: number, groundOnly: boolean?): Entity?
	local best, bestD
	for _, e in Sim.entities do
		if e.team and e.team ~= teamId and e.hp > 0 and not e.garrisonedIn and not e.untargetable and not (groundOnly and e.def and e.def.flying) then
			local d = edgeDist(pos, e)
			if d <= radius and (not bestD or d < bestD) then
				best, bestD = e, d
			end
		end
	end
	return best
end

local function nearestResource(pos: Vector3, resType: string): Entity?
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
	Stats.sample(Sim, true) -- one last point so the graph ends at the finish
	Net.Event:FireAllClients("MatchEnd", { winner = winner, stats = Stats.export() })
	for _, listener in Sim.finishListeners do
		task.spawn(listener, winner) -- Match.onFinish: campaign progress, rewards, stats
	end
end
Sim.finishListeners = {} :: { (number) -> () }
Sim.finish = finish -- DevSim win/lose

local function ungarrison(structure: Entity)
	local team = Sim.teams[structure.team]
	-- the keep empties at the spawn; a tower empties on its home side
	local out = structure.typeId == "Keep" and team.def.spawn
		or structure.pos + Vector3.new((structure.team == 1 and -1 or 1) * (structure.radius + 1.5), 0, 0)
	for i, u in structure.garrison do
		u.garrisonedIn = nil
		u.part:SetAttribute("Healing", nil)
		u.pos = clampToMap(out + Vector3.new(0, 0, (i - (#structure.garrison + 1) / 2) * 2))
		u.moved = true
		u.order = nil
		setState(u, "Idle")
	end
	table.clear(structure.garrison)
	structure.part:SetAttribute("GarrisonCount", 0)
	syncArchers(structure)
end

local kill
-- by = the entity that dealt the killing blow, if known (pays Wildkin bounties).
function kill(e: Entity, by: Entity?)
	Sim.entities[e.id] = nil
	if e.possessedBy then
		Possession.died(Sim :: any, e)
	end
	Net.Event:FireAllClients("Death", { id = e.id, kind = e.kind, typeId = e.typeId, team = e.team, position = e.pos })
	if e.kind == "Unit" then
		local team = Sim.teams[e.team] -- nil for the Wildkin: they have no economy
		if team then
			team.pop -= e.def.pop
		end
		local bounty = e.def.bounty
		local payee = if bounty and by then Sim.teams[by.team] else nil
		if bounty and payee then
			payee.gold += bounty
			Net.Event:FireAllClients("Bounty", { team = payee.id, amount = bounty, position = e.pos })
		end
		setState(e, "Dead")
		Debris:AddItem(e.part, 7 + math.random() * 3) -- the body lies there 7-10 s (the client plays the fall at once)
	elseif e.kind == "Structure" then
		if e.garrison then
			ungarrison(e)
		end
		local i = table.find(blockers, e)
		if i then
			table.remove(blockers, i)
		end
		if e.posts then -- a wall: its posts forget it
			for _, p in e.posts do
				local j = p.links and table.find(p.links, e)
				if j then
					table.remove(p.links, j)
				end
			end
		elseif e.links then -- a post or tower: its walls fall with it
			for _, w in table.clone(e.links) do
				if Sim.entities[w.id] == w then
					kill(w)
				end
			end
		end
		if e.typeId == "Barracks" then -- its queue goes with it: everything queued there is refunded
			local team = Sim.teams[e.team]
			if team.barracksId == e.id then
				team.barracksId = 0
				for _, q in team.queue2 do
					local qdef = Units.Defs[q.typeId]
					team.gold += qdef.gold
					team.mana += qdef.mana
					team.pop -= qdef.pop
				end
				table.clear(team.queue2)
			end
		end
		Debris:AddItem(e.part, 3)
		if e.typeId == "Statue" then -- the win condition; losing the keep only stops production
			Sim.teams[e.team].folder:SetAttribute("StatueHP", 0) -- the sim stops stepping once the match is over
			finish(Sim.enemyTeam(e.team))
		end
	else
		e.part:Destroy()
	end
end

-- Tells the hit team's players that something of theirs is under attack (Alert event), at most every 8 s
-- per kind (10 s for the Statue).
local function alert(target: Entity, attacker: Entity?)
	if not (attacker and attacker.team and attacker.team ~= target.team and Sim.teams[target.team]) then
		return
	end
	local kind = if target.typeId == "Statue" then "Statue"
		elseif target.kind == "Structure" then "Structure"
		elseif target.def.role == "Miner" then "Miners"
		else "Army"
	local key = `{target.team}/{kind}`
	if Sim.time < (alertAt[key] or -math.huge) + (if kind == "Statue" then 10 else 8) then
		return
	end
	alertAt[key] = Sim.time
	for _, player in Players:GetPlayers() do
		if player:GetAttribute("Team") == target.team then
			Net.Event:FireClient(player, "Alert", { team = target.team, kind = kind, position = target.pos })
		end
	end
end

local function damage(target: Entity, amount: number, attacker: Entity?)
	if target.hp <= 0 or Sim.entities[target.id] ~= target or target.untargetable then -- yard buildings cannot be hurt
		return
	end
	if target.def and target.def.flying and attacker and attacker.kind == "Unit" and attacker.def and isMelee(attacker.def) then
		return -- a melee swing cannot reach a flyer
	end
	if attacker and attacker.kind == "Unit" and attacker.def then -- castle upgrades (Config.Upgrades)
		local role = attacker.def.role
		if role == "Sword" or role == "Spear" then
			amount *= mod(attacker.team, "meleeDamage")
		elseif role == "Archer" then
			amount *= mod(attacker.team, "archerDamage")
		end
	elseif attacker and attacker.kind == "Structure" and (attacker.typeId == "Keep" or (attacker.sdef and attacker.sdef.range)) then
		amount *= mod(attacker.team, "archerDamage") -- keep and tower arrows
	end
	if target.kind == "Unit" and target.def.role ~= "Miner" then
		amount *= mod(target.team, "damageTaken")
	end
	if attacker and attacker.def and target.def then
		local row = Units.Counters[attacker.def.role]
		amount *= row and row[target.def.role] or 1
	end
	if attacker and attacker.buff and attacker.buff.expires > os.clock() then -- overseer Rally (Powers.luau)
		amount *= attacker.buff.damage
	end
	if target.curseUntil and target.curseUntil > os.clock() then -- hexed: takes more from everything
		amount *= target.curseMult
	end
	if attacker and attacker.def and attacker.def.structureMult and target.kind == "Structure" then
		amount *= attacker.def.structureMult
	end
	if attacker and attacker.kind == "Unit" and attacker.team == heartOwner and dist(attacker.pos, Vector3.zero) <= Game.Heart.radius then
		amount *= Game.Heart.damageMult -- the Heart's holder fights harder on its ground
	end
	if attacker and attacker.def then -- passives (Config.Units): see Passive
		local ap = attacker.def.passive
		if ap.woundedBonus and target.hp < target.maxHp / 2 then
			amount *= ap.woundedBonus
		end
	end
	local tp = if target.def then target.def.passive else nil
	if tp then
		if tp.stillTaken and target.state ~= "Move" then
			amount *= tp.stillTaken
		end
		if tp.rangedTaken and attacker and attacker.def and (attacker.def.ranged or attacker.def.bolt) then
			amount *= tp.rangedTaken
		end
		if tp.reflect and attacker and attacker.kind == "Unit" and attacker.def and not attacker.def.ranged and not attacker.def.bolt then
			damage(attacker, amount * tp.reflect, nil) -- no attacker: a reflection never reflects again
		end
	end
	if target.camp and attacker and attacker.team and attacker.team ~= target.team then
		-- a Wildkin camp answers whoever hits one of its own, even from beyond its aggro range
		for _, m in target.camp.members do
			if not (m.autoTarget and Sim.entities[m.autoTarget]) then
				m.autoTarget = attacker.id
			end
		end
	end
	if target.guardUntil and target.guardUntil > os.clock() then -- a possessed Brace, or a healer's Ward
		amount *= target.guardMult
	end
	if target.blockMult and (not attacker or target.facing:Dot(attacker.pos - target.pos) >= 0) then -- F held: shield up, front only
		amount *= target.blockMult
	end
	if target.def and target.def.role == "Miner" and attacker and attacker.kind == "Unit" and attacker.def and isMelee(attacker.def) then
		target.hitBy, target.hitAt = attacker, os.clock() -- a miner hit in melee fights back (minerFight)
	end
	if target.kind == "Structure" and attacker and attacker.kind == "Unit" and attacker.team ~= target.team then
		target.lastAttacker, target.lastHitAt = attacker.id, os.clock() -- nearby idle units answer it (defendTarget)
		underAttack[target.id] = target
	end
	if amount > 0 then
		alert(target, attacker)
	end
	target.hp = math.max(0, target.hp - amount)
	target.part:SetAttribute("HP", math.ceil(target.hp))
	if target.hp == 0 then
		kill(target, attacker)
	end
end

local function fireProjectile(from: Entity, target: Entity, count: number, dmg: number)
	local t = math.max(0.1, dist(from.pos, target.pos) / Game.ProjectileSpeed)
	Net.Event:FireAllClients("Projectile", {
		from = from.id, to = target.id, fromPos = from.pos + air(from), toPos = target.pos + air(target), kind = "Arrow", time = t, count = count,
	})
	task.delay(t, damage, target, dmg, from)
end

-- Hits every enemy within `radius` of `at` for def.damage x mult, applying a mage's blind / curse. The bolt's
-- burst, and the possessed mage's Nova and Meteor.
local function burst(u: Entity, at: Vector3, radius: number, mult: number)
	local def = u.def
	local now = os.clock()
	for _, e in Sim.entities do
		if e.team and e.team ~= u.team and e.hp > 0 and not e.garrisonedIn and edgeDist(at, e) <= radius then
			damage(e, def.damage * mult, u)
			if def.curse then -- from the next hit on
				e.curseUntil, e.curseMult = now + (def.curseTime or 0) * (def.passive.curseTimeMult or 1), def.curse
			end
			if def.blind and e.def then
				e.cooldown = math.max(e.cooldown, (def.blind :: number) * (def.passive.blindMult or 1))
			end
		end
	end
end

-- A mage's bolt: flies like a slow arrow, then bursts and hits every enemy within def.splash of where
-- it lands, never allies. Lumen bolts dazzle (the struck lose their next swing), Hexer bolts curse.
-- `target` homes on an entity; without it the bolt lands on `aimAt` (a possessed mage shooting along the mouse).
local BOLT_SPEED = 36
local function castBolt(u: Entity, target: Entity?, aimAt: Vector3?)
	local def = u.def
	local aim = if target then closest(target, u.pos) else aimAt :: Vector3
	local t = math.max(0.1, dist(u.pos, aim) / BOLT_SPEED)
	Net.Event:FireAllClients("Projectile", {
		from = u.id, to = if target then target.id else 0, fromPos = u.pos + air(u), toPos = aim + (if target then air(target) else Vector3.zero), kind = def.bolt, time = t, count = 1,
	})
	task.delay(t, function()
		local at = if target and Sim.entities[target.id] == target then closest(target, u.pos) else aim
		burst(u, at, def.splash or 0, 1)
	end)
end

local function spawnUnit(teamId: number, typeId: string, pos: Vector3): Entity
	local def = Units.Defs[typeId]
	local part = Instance.new("Part")
	part.Size = Game.UnitSize * (def.scale or 1) -- big units get a big root: clients size the rig from it
	part.Anchored = true
	part.CanCollide = false
	part.Transparency = 1 -- clients draw the rig
	part.CFrame = CFrame.new(pos + Vector3.new(0, part.Size.Y / 2 + (def.hover or 0), 0)) -- flyers hover: feet `hover` studs up
	local u = register("Unit", teamId, typeId, pos, unitMaxHp(teamId, def), part) -- Armory tiers raise it
	u.def = def
	u.hover = def.hover or 0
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

local function moveToward(u: Entity, dest: Vector3, dt: number, stopDist: number?): boolean
	local d = Vector3.new(dest.X - u.pos.X, 0, dest.Z - u.pos.Z)
	local m = d.Magnitude
	if m <= (stopDist or 0.5) then
		return true
	end
	local dir = d / m
	local speed = u.dashSpeed or u.def.speed * (u.def.passive.speed or 1) * (u.speedMult or 1) * (if u.buff and u.buff.expires > os.clock() then u.buff.speed else 1) -- overseer Rally; speedMult / dashSpeed: possession
	local nextPos = clampToMap(u.pos + dir * math.min(speed * dt, m))
	if not u.def.flying then
		for _, w in blockers do -- enemy walls stop ground units; they have to break through
			if w.team ~= u.team and edgeDist(nextPos, w) < 0.7 and edgeDist(nextPos, w) < edgeDist(u.pos, w) then
				return false
			end
		end
	end
	u.pos = nextPos
	u.facing = dir
	u.moved = true
	return false
end

local function face(u: Entity, pos: Vector3)
	local d = Vector3.new(pos.X - u.pos.X, 0, pos.Z - u.pos.Z)
	if d.Magnitude > 0.01 then
		u.facing = d.Unit
		u.moved = true
	end
end

local function engage(u: Entity, target: Entity, dt: number, holdGround: boolean)
	local def = u.def
	local at = closest(target, u.pos)
	local d = dist(u.pos, at) - target.radius
	local reach = def.range * (if holdGround then def.passive.holdRange or 1 else 1) * (if def.role == "Archer" then mod(u.team, "archerRange") else 1)
	if d <= reach then
		face(u, at)
		setState(u, "Attack")
		if u.cooldown <= 0 then
			u.cooldown = def.cooldown
			u.tick += 1
			u.part:SetAttribute("AttackTick", u.tick) -- clients play one swing/shot per change
			if def.ranged then
				fireProjectile(u, target, 1, def.damage)
			elseif def.bolt then
				castBolt(u, target)
			else
				damage(target, def.damage, u)
				if def.cleave then -- a Giant's blow splashes everything around the target
					for _, e in Sim.entities do
						if e ~= target and e.team and e.team ~= u.team and e.hp > 0 and not e.garrisonedIn and not e.untargetable
							and edgeDist(at, e) <= def.cleave then
							damage(e, def.damage * 0.6, u)
						end
					end
				end
			end
		end
	elseif holdGround then
		setState(u, "Idle")
	else
		moveToward(u, at, dt)
		setState(u, "Move")
	end
end

-- Healers ---------------------------------------------------------------------------------------
-- They never fight. Each scan is one pass over the units: the most hurt ally in reach (aggro), the
-- nearest own fighter to stay behind, and the nearest enemy in range (to drain, or to stop short of).
local function healerScan(u: Entity)
	local def = u.def
	local patient, worst, lead, leadD, foe, foeD = nil, 1, nil, 40, nil, def.range
	for _, e in Sim.entities do
		if e.kind == "Unit" and e.hp > 0 and not e.garrisonedIn then
			local d = dist(u.pos, e.pos)
			if e.team ~= u.team then
				if d <= foeD then
					foe, foeD = e, d
				end
			else
				if e.hp / e.maxHp < worst and d <= def.aggro then
					patient, worst = e, e.hp / e.maxHp
				end
				if d < leadD and e ~= u and not e.def.heal and e.def.role ~= "Miner" then
					lead, leadD = e, d
				end
			end
		end
	end
	u.patient, u.lead, u.foe = patient, lead, foe
end

local function present(e: Entity?): boolean
	return e ~= nil and Sim.entities[e.id] == e and not e.garrisonedIn
end

local function restore(e: Entity, amount: number): number
	local gained = math.min(amount, e.maxHp - e.hp)
	if gained > 0 then
		e.hp += gained
		e.part:SetAttribute("HP", math.ceil(e.hp))
	end
	return gained
end

-- One cast: heal the patient, then (Mender) jump to the most hurt ally near the last one healed.
-- `foe` (Leech) is drained for def.damage. Fires one Heal event per jump for the VFX.
local function healCast(u: Entity, patient: Entity, foe: Entity?)
	local def = u.def
	u.cooldown = def.cooldown
	u.tick += 1
	u.part:SetAttribute("AttackTick", u.tick)
	face(u, (foe or patient).pos)
	if foe then
		damage(foe, def.damage, u)
		if def.passive.siphon then
			restore(u, def.damage * def.passive.siphon)
		end
	end
	local from, cur, amount = u, patient, def.heal or 0
	local done = { [patient] = true }
	for jump = 0, def.chain or 0 do
		Net.Event:FireAllClients("Heal", {
			from = from.id, to = cur.id, amount = restore(cur, amount), team = u.team,
			drain = if jump == 0 and foe then foe.id else nil,
		})
		local nextE, worst = nil, 1
		for _, e in Sim.entities do
			if e.kind == "Unit" and e.team == u.team and not done[e] and e.hp > 0 and not e.garrisonedIn
				and e.hp / e.maxHp < worst and dist(cur.pos, e.pos) <= (def.chainRange or 0) then
				nextE, worst = e, e.hp / e.maxHp
			end
		end
		if not nextE then
			break
		end
		done[nextE] = true
		from, cur, amount = cur, nextE, amount * 0.7
	end
end

local function stepHealer(u: Entity, order: any, dt: number)
	local def = u.def
	u.scan -= dt
	if u.scan <= 0 then
		u.scan = 0.3
		healerScan(u)
	end
	local patient = if present(u.patient) and u.patient.hp < u.patient.maxHp then u.patient else nil
	local foe = if present(u.foe) and dist(u.pos, u.foe.pos) <= def.range then u.foe else nil
	local inReach = patient ~= nil and dist(u.pos, patient.pos) <= def.range
	if def.drain then -- the Leech mends only through a victim: itself when no ally in reach is hurt
		if foe then
			if u.cooldown <= 0 then
				healCast(u, if inReach then patient else u, foe)
			end
			setState(u, "Attack")
			return
		end
	elseif inReach then
		if u.cooldown <= 0 then
			healCast(u, patient, nil)
		end
		setState(u, "Attack")
		return
	elseif patient and not u.hold then
		moveToward(u, patient.pos, dt, def.range - 1)
		setState(u, "Move")
		return
	end

	-- Nothing to mend: follow the order, a few studs behind the nearest fighter, stopping short of enemies.
	local goal
	if order and order.type == "Attack" then
		local t = Sim.entities[order.target]
		goal = t and t.pos
		if not t then
			u.order = nil
		end
	elseif order and order.type == "Follow" then
		local t = Sim.entities[order.target]
		goal = t and t.pos
		if not t then
			u.order = nil
		end
	elseif order then
		goal = order.pos
	end
	local lead = u.lead
	if not goal or u.hold or foe or (present(lead) and dist(u.pos, goal) < dist(lead.pos, goal) + 3) then
		setState(u, "Idle")
	elseif moveToward(u, goal, dt, 1) then
		u.order = nil
		setState(u, "Idle")
	else
		setState(u, "Move")
	end
end

local function stepGather(u: Entity, order: any, dt: number)
	local team = Sim.teams[u.team]
	if u.carry > 0 then
		local keep: Entity?, keepD: number?
		for _, id in team.dropoffs do
			local d = Sim.entities[id]
			if d and (not keepD or dist(u.pos, d.pos) < keepD) then
				keep, keepD = d, dist(u.pos, d.pos)
			end
		end
		if not keep then
			return
		end
		-- miners unload just outside the keep's front wall (never inside the castle model), other drop-offs at their edge
		local at, reach = keep.pos, keep.radius + 1.5
		if keep.typeId == "Keep" then
			local fwd = team.def.gate - team.def.keep
			at, reach = keep.pos + Vector3.new(fwd.X, 0, fwd.Z).Unit * (keep.radius + 2.5), 1.2
		end
		if moveToward(u, at, dt, reach) then
			if u.carryType == "Gold" then
				team.gold += u.carry
			else
				team.mana += u.carry
			end
			Net.Event:FireAllClients("Deposit", { id = u.id, team = u.team, amount = u.carry, resType = u.carryType, position = u.pos })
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
	-- stand right beside the node (its visual edge plus the miner's half-width), not at its far-flung hit radius
	local size = res.part.Size
	if not moveToward(u, res.pos, dt, math.max(size.X, size.Z) / 2 + 0.8) then
		u.mineT = 0
		setState(u, "Move")
		return
	end
	face(u, res.pos)
	setState(u, "Gather")
	u.mineT += dt
	local fill = math.floor(math.min(u.mineT / u.def.mineTime, 1) * 6) / 6 -- the cart fills as the miner swings
	if u.part:GetAttribute("Fill") ~= fill then
		u.part:SetAttribute("Fill", fill)
		u.part:SetAttribute("FillType", res.resType)
	end
	if u.mineT >= u.def.mineTime then
		u.mineT = 0
		local amount = math.min(res.amount, (u.def.carry :: number) * (u.def.passive.carry or 1) * (res.rich and Game.RichMult or 1))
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

local function gatherNearest(u: Entity)
	local res = nearestResource(u.pos, "Gold")
	u.order = res and { type = "Gather", resource = res.id, resType = "Gold" } or nil
end

-- Miners keep working until a fight is forced on them (Game.MinerFight): a melee unit hit them, an enemy
-- swordsman is within `sense`, or (idle: the node ran dry and there is no other) any enemy within `aggro`.
-- Returns true while it fought this step; the order is kept, so mining resumes by itself afterwards.
local function minerFight(u: Entity, dt: number, idle: boolean): boolean
	local F = Game.MinerFight
	local foe: Entity? = u.fightFoe
	if foe and not (present(foe) and foe.hp > 0 and dist(u.pos, foe.pos) <= F.chase) then
		foe, u.fightFoe = nil, nil
	end
	if not foe then
		local hit: Entity? = u.hitBy
		if hit and present(hit) and hit.hp > 0 and os.clock() - (u.hitAt :: number) < F.memory and dist(u.pos, hit.pos) <= F.chase then
			foe = hit
		else
			u.scan -= dt
			if u.scan <= 0 then
				u.scan = 0.3
				local best, bestD
				for _, e in Sim.entities do
					if e.kind == "Unit" and e.team ~= u.team and e.hp > 0 and not e.garrisonedIn and not e.def.flying then
						local d = dist(u.pos, e.pos)
						if ((e.def.role == "Sword" and d <= F.sense) or (idle and d <= F.aggro)) and (not bestD or d < bestD) then
							best, bestD = e, d
						end
					end
				end
				u.fightFoe = best
			end
			foe = u.fightFoe
		end
	end
	if not foe then
		return false
	end
	engage(u, foe, dt, false)
	return true
end

-- Unfinished structures are see-through. A prefab is a root part with its looks inside it.
local function fade(part: BasePart, transparency: number)
	local inner = false
	for _, d in part:GetDescendants() do
		if d:IsA("BasePart") then
			d.Transparency = transparency
			inner = true
		end
	end
	if not inner then
		part.Transparency = transparency
	end
end

local function advanceBuild(s: Entity, dt: number)
	local def = s.sdef
	local gain = dt / def.buildTime
	s.progress = math.min(1, s.progress + gain)
	s.hp = math.min(s.maxHp, s.hp + s.maxHp * 0.9 * gain)
	s.part:SetAttribute("Progress", s.progress)
	s.part:SetAttribute("HP", math.ceil(s.hp))
	if s.progress >= 1 then
		s.built = true
		s.part:SetAttribute("Built", true)
		fade(s.part, 0)
		if def.blocks then
			table.insert(blockers, s)
		end
		if def.dropoff then
			table.insert(Sim.teams[s.team].dropoffs, s.id)
		end
		if def.capacity then
			s.garrison = {}
			s.part:SetAttribute("GarrisonCount", 0)
		end
		if def.barracks then -- the team's second production queue opens; its own rally point, movable (SetRally)
			Sim.teams[s.team].barracksId = s.id
			s.rally = clampToMap(s.pos + Vector3.new(if s.team == 1 then 1 else -1, 0, 0) * (def.rallyAhead or 12))
			s.part:SetAttribute("Rally", s.rally)
		end
		syncArchers(s)
		Net.Event:FireAllClients("Built", { id = s.id, typeId = s.typeId, team = s.team, position = s.pos })
	end
end

-- Miners raise a placed structure; more miners build faster. Finished builders go back to gold.
local function stepBuild(u: Entity, order: any, dt: number)
	local s = Sim.entities[order.structure]
	if not s or s.built then
		-- next queued job (Build with queue = true), else back to gold
		local queued = order.next
		while queued and #queued > 0 do
			local nxt = Sim.entities[table.remove(queued, 1) :: number]
			if nxt and nxt.built == false and nxt.team == u.team then
				order.structure = nxt.id
				return
			end
		end
		gatherNearest(u) -- never grab another site by itself: only an explicit (or queued) Build order moves a builder on
		return
	end
	local at = closest(s, u.pos)
	if not moveToward(u, at, dt, s.radius + 3.2) then
		setState(u, "Move")
		return
	end
	face(u, at)
	setState(u, "Gather") -- same swing as mining
	advanceBuild(s, dt)
end

local function stepGarrison(u: Entity, order: any, dt: number)
	local s = Sim.entities[order.structure]
	-- towers take archers only: they are firing platforms, not shelters
	if not s or s.team ~= u.team or not s.garrison or (s.sdef and s.sdef.range and not u.def.ranged) then
		u.order = nil
		return
	end
	if not moveToward(u, s.pos, dt, s.radius + 3) then
		setState(u, "Move")
		return
	end
	u.order = nil
	if #s.garrison >= (s.sdef and s.sdef.capacity or Game.Keep.capacity) then
		if s.typeId == "Keep" then -- full: the rest wait at the rally point (Retreat)
			u.order = { type = "Move", pos = Sim.teams[u.team].def.rally + Vector3.new(math.random(-5, 5), 0, math.random(-12, 12)) }
		end
		setState(u, "Idle")
		return
	end
	table.insert(s.garrison, u)
	u.garrisonedIn = s.id
	setState(u, "Garrisoned") -- clients hide the rig
	s.part:SetAttribute("GarrisonCount", #s.garrison)
	syncArchers(s)
end

-- Structure defence (Game.Leash): `s.defendId` is the unit hitting structure `s` that its idle neighbours should chase, unless it
-- is fleeing. Refreshed at most every 0.3 s per structure, and only by a unit that asks.
local function refreshAttacker(s: Entity, now: number)
	if now < (s.checkAt or 0) then
		return
	end
	s.checkAt = now + 0.3
	local L = Game.Leash
	local a = Sim.entities[s.lastAttacker]
	if Sim.entities[s.id] ~= s or not a or a.hp <= 0 or now - s.lastHitAt > L.memory then
		underAttack[s.id], s.defendId = nil, nil
		return
	end
	local d = edgeDist(a.pos, s)
	local hitting = now - s.lastHitAt < 0.8
	if hitting or d <= (s.prevD or d) + 0.3 then
		s.farSince = nil
	elseif not s.farSince then
		s.farSince = now -- receding and not attacking
	end
	s.prevD = d
	if s.farSince and (now - s.farSince >= L.fleeTime or d > L.fleeGiveUp) then
		s.fledAt = now
	end
	s.defendId = if s.fledAt and s.lastHitAt <= s.fledAt then nil else a.id -- a fled attacker is let go until it hits again
end

-- The nearest attacker of a structure of u's team within Game.Leash.defendRadius of u, or nil.
local function defendTarget(u: Entity): Entity?
	local now, best: Entity?, bestD = os.clock(), nil, Game.Leash.defendRadius
	for _, s in underAttack do
		if s.team == u.team then
			refreshAttacker(s, now)
			local a = s.defendId and Sim.entities[s.defendId]
			if a and a.hp > 0 and not a.garrisonedIn and not (a.def.flying and isMelee(u.def)) then
				local d = edgeDist(u.pos, s)
				if d <= bestD then
					best, bestD = a, d
				end
			end
		end
	end
	return best
end

-- Scan tick of an idle (leashed) unit: `found` is the aggro hit. Returns what to fight, and sets u.post (where the fight began) and
-- u.leash (how far it may stray). Walking home (u.back) only takes what is in reach; a target that just outran the unit is ignored for Leash.truce.
local function leashFind(u: Entity, found: Entity?): Entity?
	if u.back then
		return found
	end
	local L = Game.Leash
	if found and found.id == u.skipId and os.clock() < u.skipUntil then
		found = nil
	end
	local drafted = false
	if not found then
		found = defendTarget(u)
		drafted = found ~= nil
	end
	if found then
		u.post = u.post or u.pos
		u.leash = (if drafted then L.defendRadius else L.chaseMax) * (if u.def.ranged or u.def.bolt then L.rangedMult else 1)
	end
	return found
end

local function stepUnit(u: Entity, dt: number)
	u.cooldown = math.max(0, u.cooldown - dt)
	if u.garrisonedIn then
		local home = Sim.entities[u.garrisonedIn]
		local mending = u.hp < u.maxHp
		if mending then
			restore(u, u.maxHp * (Game.GarrisonHeal[home and home.typeId or ""] or Game.GarrisonHeal.default) * dt)
		end
		u.part:SetAttribute("Healing", mending)
		return
	end
	local pp = u.def.passive
	if pp.pulse then -- Mender: a soft heal pulse around it
		u.pulseT = (u.pulseT or pp.pulseEvery) - dt
		if u.pulseT <= 0 then
			u.pulseT = pp.pulseEvery
			for _, e in Sim.entities do
				if e.kind == "Unit" and e.team == u.team and e.hp > 0 and not e.garrisonedIn and dist(u.pos, e.pos) <= (pp.pulseRadius or 0) then
					local gained = restore(e, pp.pulse)
					if gained > 0 then
						Net.Event:FireAllClients("Heal", { from = u.id, to = e.id, amount = gained, team = u.team })
					end
				end
			end
		end
	end

	if u.stunUntil and u.stunUntil > os.clock() then -- Shield Bash, Quake...: cannot move or act
		setState(u, "Idle")
		return
	end
	if u.possessedBy then -- a player drives it directly
		u.post, u.back = nil, nil
		Possession.step(Sim :: any, u, dt)
		return
	end

	local order = u.order
	local leashed = not order and not u.hold and not u.camp and u.def.role ~= "Miner" -- nothing ordered: fight on a leash (Game.Leash)
	if not leashed then
		u.post, u.back = nil, nil -- any order of its own, or Hold, cancels the walk home
	end
	if u.def.role == "Miner" then
		u.part:SetAttribute("Building", (order ~= nil and order.type == "Build") or nil) -- client: auto-picked crews skip busy builders
	end
	if u.def.role == "Miner" and (not order or order.type == "Gather" or order.type == "Build") and minerFight(u, dt, order == nil) then
		return
	end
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
				local nextPoint = if order.path then table.remove(order.path, 1) else nil -- waypoint path: on to the next point
				if nextPoint then
					order.pos = nextPoint
					setState(u, "Move")
					return
				end
				if order.face then
					u.facing = order.face
					u.moved = true
				end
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
	if u.def.heal then
		stepHealer(u, order, dt)
		return
	end

	local camp = u.camp -- Wildkin: hold the den, leash home past Game.Wildkin.leash
	if camp and (u.leashing or dist(u.pos, camp.pos) > Game.Wildkin.leash) then
		u.leashing, u.autoTarget = true, nil
		if moveToward(u, u.home, dt) then
			u.leashing = false
			setState(u, "Idle")
		else
			setState(u, "Move")
		end
		return
	end

	if order and order.type == "Follow" then -- the owner's Follow state: stay by an own unit, fighting what comes near
		local leader = Sim.entities[order.target]
		if not leader or leader.hp <= 0 then
			u.order, order = nil, nil
		end
	end

	local target
	if order and order.type == "Attack" then
		target = Sim.entities[order.target]
		if not target or target.garrisonedIn or (target.def and target.def.flying and isMelee(u.def)) then
			u.order, order, target = nil, nil, nil
		end
	end
	if not target then
		u.scan -= dt
		if u.scan <= 0 then
			u.scan = 0.3
			local found = nearestEnemy(u.pos, u.team, if u.back then u.def.range + 1 else u.def.aggro, isMelee(u.def)) -- walking home: only what is in reach
			if leashed then
				found = leashFind(u, found)
			end
			local held = if camp and u.autoTarget then Sim.entities[u.autoTarget :: number] else nil
			-- Wildkin keep chasing whoever hit them (see damage) until the leash snaps
			u.autoTarget = if found then found.id elseif held and not held.garrisonedIn then held.id else nil
		end
		target = u.autoTarget and Sim.entities[u.autoTarget]
		if target and (target.garrisonedIn or (target.def and target.def.flying and isMelee(u.def))) then
			target = nil
		end
	end

	if target and leashed and u.post and not u.back and dist(u.pos, u.post :: Vector3) > u.leash and edgeDist(u.pos, target) > u.def.range then
		u.back, u.autoTarget, u.skipId, u.skipUntil = true, nil, target.id, os.clock() + Game.Leash.truce -- too far from the post: give up
		target = nil
	end
	if target then
		engage(u, target, dt, u.hold and not order)
	elseif u.post and leashed then -- fight over (or given up): walk back to the post, then stand down
		if moveToward(u, u.post, dt, 1) then
			u.post, u.back = nil, nil
			setState(u, "Idle")
		else
			u.back = true
			setState(u, "Move")
		end
	elseif order and order.type == "AttackMove" then
		if moveToward(u, order.pos, dt, 1) then
			u.order = nil
			setState(u, "Idle")
		else
			setState(u, "Move")
		end
	elseif order and order.type == "Follow" then
		setState(u, if moveToward(u, Sim.entities[order.target].pos, dt, 3) then "Idle" else "Move")
	elseif camp then -- nothing to fight: back to its spot (no healing)
		setState(u, if moveToward(u, u.home, dt) then "Idle" else "Move")
	else
		setState(u, "Idle")
	end
end

local function stepKeep(s: Entity, dt: number)
	s.cooldown = math.max(0, s.cooldown - dt)
	if s.cooldown > 0 then
		return
	end
	local K = Game.Keep
	local target = nearestEnemy(s.pos, s.team, K.range * mod(s.team, "archerRange"))
	if not target then
		return
	end
	s.cooldown = K.cooldown
	local team = Sim.teams[s.team]
	local archer = Units.archerOf(team.def.faction) :: Units.UnitDef
	local arrows = Game.KeepTiers[team.tier].arrows -- built-in garrison archers, by keep tier
	local dmg = arrows * archer.damage * K.garrisonDamageMult
	for _, u in s.garrison do
		if u.def.ranged then
			dmg += u.def.damage
			arrows += 1
		end
	end
	fireProjectile(s, target, arrows, dmg)
end

-- Keep tiers -------------------------------------------------------------------------------------
-- The keep model grows a little per tier and gains corner watchtowers cloned by name from the Tower
-- prefab at runtime (new art for either prefab is picked up as is)
-- per Game.KeepTiers[tier].scale / .towers. building = the upgrade to `tier` is under way: the old
-- scale stays and the new towers stand see-through until it completes.
local TOWER_SCALE = 1.7 -- a corner tower next to a 25-stud keep
local CORNERS = { Vector3.new(-1, 0, -1), Vector3.new(1, 0, -1), Vector3.new(-1, 0, 1), Vector3.new(1, 0, 1) } -- gate (-Z) first
local function dressKeep(keep: Entity, tier: number, building: boolean)
	local T = Game.KeepTiers[tier]
	local scale = Game.KeepTiers[if building then tier - 1 else tier].scale
	local solid = if building then Game.KeepTiers[tier - 1].towers else T.towers
	local root: BasePart = keep.part
	local base = root.CFrame * CFrame.new(0, -root.Size.Y / 2, 0)
	local look: { { part: BasePart, at: CFrame, size: Vector3 } } = keep.look
	if not look then -- the model as first placed
		look = {}
		for _, d in root:GetDescendants() do
			if d:IsA("BasePart") then
				table.insert(look, { part = d, at = base:ToObjectSpace(d.CFrame), size = d.Size })
			end
		end
		keep.look = look
	end
	for _, l in look do
		l.part.Size = l.size * scale
		l.part.CFrame = base * CFrame.new(l.at.Position * scale) * l.at.Rotation
	end
	for _, old in root:GetChildren() do
		if old.Name == "TierTower" then
			old:Destroy()
		end
	end
	local src: Instance? = ReplicatedStorage
	for _, name in { "Assets", "Models", "Structures", "Tower" } do
		src = src and src:FindFirstChild(name)
	end
	if not (src and src:IsA("BasePart")) then
		return
	end
	for i = 1, T.towers do
		local c = CORNERS[i]
		local at = base * CFrame.new(c.X * root.Size.X / 2 * scale, 0, c.Z * root.Size.Z / 2 * scale) -- footprint corners
		local tower = src:Clone()
		local tb = tower.CFrame * CFrame.new(0, -tower.Size.Y / 2, 0)
		for _, d in tower:GetDescendants() do
			if d:IsA("BasePart") then
				local rel = tb:ToObjectSpace(d.CFrame)
				d.Size *= TOWER_SCALE
				d.CFrame = at * CFrame.new(rel.Position * TOWER_SCALE) * rel.Rotation
				d.Anchored = true
				d.Transparency = if i <= solid then 0 else 0.55
				d.Name = "TierTower"
				d.Parent = root
			end
		end
		tower:Destroy()
	end
end

-- The upgrade finished: more population, a tougher keep, more built-in archers.
local function raiseKeep(team: Team)
	team.tier += 1
	local T = Game.KeepTiers[team.tier]
	team.popCap = T.popCap
	local keep = Sim.entities[team.keepId]
	if keep then
		keep.hp += T.hp - keep.maxHp
		keep.maxHp = T.hp
		keep.part:SetAttribute("MaxHP", T.hp)
		keep.part:SetAttribute("HP", math.ceil(keep.hp))
		keep.part:SetAttribute("Tier", team.tier)
		syncArchers(keep)
		dressKeep(keep, team.tier, false)
		Net.Event:FireAllClients("KeepUpgrade", { team = team.id, tier = team.tier, done = true, position = keep.pos })
	end
end

-- Wildkin camps --------------------------------------------------------------------------------------
local function spawnCamp(camp: Camp)
	camp.respawnAt = nil
	table.clear(camp.members)
	for _, m in camp.def.members do
		local u = spawnUnit(Game.Wildkin.team, m.typeId, clampToMap(camp.pos + m.at))
		u.camp, u.home = camp, u.pos
		u.facing = Vector3.new(0, 0, if m.at.Z < 0 then -1 else 1) -- looking out from the den
		table.insert(camp.members, u)
	end
end

-- A cleared camp comes back after Game.Wildkin.respawn s, but never on top of anyone.
local function stepCamp(camp: Camp)
	for _, m in camp.members do
		if Sim.entities[m.id] == m then
			return
		end
	end
	if not camp.respawnAt then
		camp.respawnAt = Sim.time + Game.Wildkin.respawn
		return
	end
	if Sim.time < camp.respawnAt then
		return
	end
	for _, e in Sim.entities do
		if e.team and e.team ~= Game.Wildkin.team and not e.garrisonedIn and edgeDist(camp.pos, e) < Game.Wildkin.leash then
			return
		end
	end
	spawnCamp(camp)
end

local RESEARCH_QUEUE = 3 -- upgrades that may wait behind the one under way in one yard building

-- team.researchQ[building] = the paid-for upgrades waiting their turn; the folder shows how many of each (UpgradeQueued_<id>).
local function syncResearchQueue(team: Team, building: string)
	local counts: { [string]: number } = {}
	for _, item in team.researchQ[building] or {} do
		counts[item.id] = (counts[item.id] or 0) + 1
	end
	for _, id in Upgrades.of(building) do
		team.folder:SetAttribute("UpgradeQueued_" .. id, counts[id])
	end
end

local function beginResearch(team: Team, building: string, item: any)
	local yard: Entity = team.yard[building]
	team.research[building] = { id = item.id, tier = item.tier, t = item.time, total = item.time, gold = item.gold, mana = item.mana }
	yard.part:SetAttribute("Researching", item.id)
	Net.Event:FireAllClients("Upgrade", { team = team.id, id = item.id, tier = item.tier, building = building, done = false, position = yard.pos })
end

-- A yard research finished: record the tier, rebuild the multipliers and apply it to everything standing
-- (units and structures made later read the multipliers when they are created).
local function finishResearch(team: Team, building: string)
	local r = team.research[building]
	team.research[building] = nil
	team.upgrades[r.id] = r.tier
	refreshMods(team)
	local def = Upgrades.Defs[r.id]
	team.folder:SetAttribute("Upgrade_" .. r.id, r.tier)
	team.folder:SetAttribute("UpgradeProgress_" .. r.id, 0)
	for _, e in Sim.entities do
		if e.team ~= team.id then
			continue
		elseif def.kind == "unitHp" and e.kind == "Unit" and e.def.role ~= "Miner" then
			setMaxHp(e, unitMaxHp(team.id, e.def))
		elseif (def.kind == "hp" or def.kind == "wallTier") and e.kind == "Structure" and e.typeId == def.target and e.baseHp then
			setMaxHp(e, math.ceil((e.baseHp :: number) * structureHpMult(team.id, e.typeId)))
			if def.kind == "wallTier" then
				skinWall(e.part, r.tier)
			end
		end
	end
	local yard: Entity = team.yard[building]
	local level = 0
	for _, id in Upgrades.of(building) do
		level = math.max(level, team.upgrades[id] or 0)
	end
	showLevel(yard.part, level)
	yard.part:SetAttribute("Researching", "")
	Net.Event:FireAllClients("Upgrade", { team = team.id, id = r.id, tier = r.tier, building = building, done = true, position = yard.pos })
	local waiting = team.researchQ[building]
	local following = if waiting then table.remove(waiting, 1) else nil
	if following then
		beginResearch(team, building, following)
		syncResearchQueue(team, building)
	end
end

-- Defend stance: the army stands in one block in front of the keep, 8 wide, extra ranks stacked behind the first. Slot s (1-based)
-- is a fixed spot, so a unit trained later takes the next free place instead of landing somewhere random.
local DEFEND_COLS, DEFEND_GAP = 8, 2
local function defendSlot(team: Team, s: number): Vector3
	local fwd = team.def.rally - team.def.keep
	fwd = Vector3.new(fwd.X, 0, fwd.Z).Unit
	local row, col = math.floor((s - 1) / DEFEND_COLS), (s - 1) % DEFEND_COLS
	return clampToMap(team.def.rally - fwd * (row * DEFEND_GAP) + Vector3.new(0, 0, (col - (DEFEND_COLS - 1) / 2) * DEFEND_GAP))
end

-- When a Move / AttackMove sends EVERY living fighter of a unit type somewhere, that spot becomes the type's rally: units of that
-- type trained later walk there too (a 6-wide block behind the spot), so the formation does not end up split in two.
-- Any stance command forgets the rally points.
local TYPE_COLS, TYPE_GAP = 6, 2
local function noteTypeRally(team: Team, sent: { Entity }, pos: Vector3)
	local rallies: { [string]: Vector3 } = team.typeRally or {}
	team.typeRally = rallies
	local inCmd: { [string]: number } = {}
	for _, u in sent do
		if u.def.role ~= "Miner" then
			inCmd[u.typeId] = (inCmd[u.typeId] or 0) + 1
		end
	end
	local all: { [string]: number } = {}
	for _, u in Sim.unitsOf(team.id) do
		if inCmd[u.typeId] then
			all[u.typeId] = (all[u.typeId] or 0) + 1
		end
	end
	for typeId, n in inCmd do
		if n == all[typeId] then
			rallies[typeId] = pos
		end
	end
end

local function typeSlot(team: Team, center: Vector3, s: number): Vector3
	local fwd = team.def.rally - team.def.keep
	fwd = Vector3.new(fwd.X, 0, fwd.Z).Unit
	local row, col = math.floor((s - 1) / TYPE_COLS), (s - 1) % TYPE_COLS
	return clampToMap(center - fwd * (row * TYPE_GAP) + Vector3.new(0, 0, (col - (TYPE_COLS - 1) / 2) * TYPE_GAP))
end

-- Center stance: the army gathers on the Heart, spread over a 6 x 6 grid so it does not stack on one point.
local function heartSpot(s: number): Vector3
	return Vector3.new(((s - 1) % 6 - 2.5) * 2.5, 0, (math.floor((s - 1) / 6) % 6 - 2.5) * 2.5)
end

-- Trains the head of `queue`; the finished unit appears at `spawn` and follows the team's stance (or walks to `rally`).
-- `slots`: under Defend the unit takes the next place in the army block (the keep's queue) instead of a random spot at `rally`.
local function stepQueue(team: Team, queue: { any }, spawn: Vector3, rally: Vector3, dt: number, slots: boolean?)
	local q = queue[1]
	if not q then
		return
	end
	q.t -= dt
	if q.t > 0 then
		return
	end
	table.remove(queue, 1)
	local u = spawnUnit(team.id, q.typeId, spawn)
	if u.def.role == "Miner" then
		local res = nearestResource(u.pos, "Gold")
		u.order = res and { type = "Gather", resource = res.id, resType = "Gold" } or nil
	elseif team.stance == "Advance" then
		u.order = { type = "AttackMove", pos = Game.Teams[Sim.enemyTeam(team.id)].statue }
	elseif team.stance == "Center" then
		u.order = { type = "AttackMove", pos = heartSpot(math.random(1, 36)) }
	elseif team.stance == "Retreat" then
		u.order = { type = "Garrison", structure = team.keepId }
	elseif team.typeRally and team.typeRally[u.typeId] then
		local n = 0 -- its place in the block: how many of its type there are now (itself included)
		for _, mate in Sim.unitsOf(team.id) do
			if mate.typeId == u.typeId then
				n += 1
			end
		end
		u.order = { type = "Move", pos = typeSlot(team, team.typeRally[u.typeId], n) }
	elseif slots and team.stance == "Defend" then
		local n = 0
		for _, mate in Sim.unitsOf(team.id) do
			if mate.def.role ~= "Miner" then
				n += 1
			end
		end
		u.order = { type = "Move", pos = defendSlot(team, n) }
	else
		u.order = { type = "Move", pos = rally }
	end
end

local function stepTeam(team: Team, dt: number)
	local holdsHeart = heartOwner == team.id
	local ramp = math.min(1 + Sim.time / Game.Start.passiveRamp, Game.Start.passiveMax)
	team.gold += Game.Start.passiveGold * ramp * (team.incomeMult or 1) * (if holdsHeart then Game.Heart.goldMult else 1) * dt
	if holdsHeart then
		team.mana += Game.Heart.manaPerSec * dt
	end
	-- Two production queues: the keep's (anything) and the Barracks' (infantry). No keep / barracks, no training there.
	if Sim.entities[team.keepId] then
		stepQueue(team, team.queue, team.def.spawn + Vector3.new(0, 0, math.random(-2, 2)), -- inside the courtyard, in line with the gate
			team.def.rally + Vector3.new(math.random(-5, 5), 0, math.random(-12, 12)), dt, true)
	end
	local barracks = Sim.entities[team.barracksId]
	if barracks then
		local ahead = Vector3.new(if team.id == 1 then 1 else -1, 0, 0)
		stepQueue(team, team.queue2, clampToMap(barracks.pos + ahead * (barracks.sdef.spawnAhead or 6) + Vector3.new(0, 0, math.random(-2, 2))),
			barracks.rally + Vector3.new(math.random(-4, 4), 0, math.random(-8, 8)), dt)
	end
	local up = team.upgrade
	if up then
		up.t -= dt
		if up.t <= 0 then
			team.upgrade = nil
			raiseKeep(team)
		end
	end
	for building, r in team.research do -- yard research: clearing a field mid-loop is fine
		r.t -= dt
		if r.t <= 0 then
			finishResearch(team, building)
		end
	end
	syncTeam(team)
end

-- The Heart: more fighters of one team than the other within Game.Heart.radius pull heartP (+1 = team 1,
-- -1 = team 2) toward that team over Game.Heart.holdTime s; at either end that team holds it. Ties and an
-- empty Heart change nothing. MatchState: HeartOwner (0 = nobody), HeartClaimant, HeartProgress 0..1.
local heartP = 0
local function stepHeart(dt: number)
	local n = { 0, 0 }
	for _, e in Sim.entities do
		if e.kind == "Unit" and (e.team == 1 or e.team == 2) and e.hp > 0 and not e.garrisonedIn and e.def.role ~= "Miner"
			and dist(e.pos, Vector3.zero) <= Game.Heart.radius then
			n[e.team] += 1
		end
	end
	if n[1] ~= n[2] then
		heartP = math.clamp(heartP + (if n[1] > n[2] then 1 else -1) * dt / Game.Heart.holdTime, -1, 1)
	end
	local claimant = if heartP > 0 then 1 elseif heartP < 0 then 2 else 0
	local owner = if math.abs(heartP) >= 1 then claimant else 0
	stateFolder:SetAttribute("HeartClaimant", claimant)
	stateFolder:SetAttribute("HeartProgress", math.floor(math.abs(heartP) * 100) / 100)
	if owner ~= heartOwner then
		local previous = heartOwner
		heartOwner = owner
		stateFolder:SetAttribute("HeartOwner", owner)
		Net.Event:FireAllClients("Heart", { owner = owner, previous = previous, position = Vector3.zero, radius = Game.Heart.radius })
	end
end

local function separate(units: { Entity })
	for i = 1, #units do
		local a = units[i]
		for j = i + 1, #units do
			local b = units[j]
			local dx, dz = b.pos.X - a.pos.X, b.pos.Z - a.pos.Z
			local d2 = dx * dx + dz * dz
			if d2 < SEPARATION * SEPARATION and a.def.flying == b.def.flying then -- flyers drift over the ground army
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
	local active: { Entity } = {}
	for _, e in Sim.entities do
		if e.kind == "Unit" then
			stepUnit(e, dt)
			if not e.garrisonedIn and Sim.entities[e.id] then
				table.insert(active, e)
			end
		elseif e.kind == "Structure" then
			if e.typeId == "Keep" then
				stepKeep(e, dt)
			elseif not e.built then
				if e.selfBuild then -- upgrades raise themselves
					advanceBuild(e, dt)
				end
			elseif e.sdef.range then -- tower: one lookout, plus every archer manning it
				e.cooldown = math.max(0, e.cooldown - dt)
				if e.cooldown <= 0 then
					local target = nearestEnemy(e.pos, e.team, e.sdef.range * mod(e.team, "archerRange"))
					if target then
						e.cooldown = e.sdef.cooldown
						local dmg, arrows = e.sdef.damage or 0, 1
						for _, u in e.garrison do
							dmg += u.def.damage * (e.sdef.garrisonMult or 1)
							arrows += 1
						end
						fireProjectile(e, target, arrows, dmg)
					end
				end
			elseif e.sdef.thorns then
				e.cooldown -= dt
				if e.cooldown <= 0 then
					e.cooldown = 0.5
					for _, o in Sim.entities do
						if o.kind == "Unit" and o.team ~= e.team and not o.garrisonedIn and not o.def.flying and edgeDist(o.pos, e) < 0.9 then
							damage(o, e.sdef.thorns * 0.5, e)
						end
					end
				end
			end
		end
	end
	separate(active)
	for _, u in active do
		if u.moved then
			u.moved = false
			local p = u.pos + Vector3.new(0, u.part.Size.Y / 2 + u.hover, 0)
			u.part.CFrame = CFrame.lookAt(p, p + u.facing)
		end
	end
	for _, team in Sim.teams do
		stepTeam(team, dt)
	end
	stepHeart(dt)
	Sim.time += dt
	Stats.sample(Sim)
	for _, camp in Sim.camps do
		stepCamp(camp)
	end
end

-- Commands ---------------------------------------------------------------------------------

local function ownUnits(teamId: number, ids: any): { Entity }
	local out = {}
	if typeof(ids) ~= "table" then
		return out
	end
	for i, id in ipairs(ids) do
		if i > 300 then
			break
		end
		local e = typeof(id) == "number" and Sim.entities[id]
		if e and e.kind == "Unit" and e.team == teamId and not e.garrisonedIn and not e.possessedBy then -- a possessed unit takes no orders
			table.insert(out, e)
		end
	end
	return out
end

-- The entity a command names by id, if any.
local function entityAt(id: any): Entity?
	return if typeof(id) == "number" then Sim.entities[id] else nil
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

local handlers: { [string]: (teamId: number, cmd: any) -> (boolean, any) } = {}

function handlers.Move(teamId: number, cmd: any): (boolean, any)
	local pos = validPos(cmd.position)
	if not pos then
		return false, "bad position"
	end
	-- optional `path` (UI waypoints, <= 16 points): walked in order, each point spread like a plain Move
	local path: { Vector3 } = {}
	if typeof(cmd.path) == "table" then
		for i, point in cmd.path do
			local valid = i <= 16 and validPos(point)
			if valid then
				table.insert(path, valid)
			end
		end
	end
	local units = ownUnits(teamId, cmd.unitIds)
	for i, u in units do
		local legs: { Vector3 } = {}
		for _, point in path do
			table.insert(legs, formation(point, i, #units))
		end
		u.order = { type = "Move", pos = table.remove(legs, 1) or formation(pos, i, #units), path = legs }
		u.hold = false
	end
	noteTypeRally(Sim.teams[teamId], units, pos)
	return true
end

function handlers.AttackMove(teamId: number, cmd: any): (boolean, any)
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
	noteTypeRally(Sim.teams[teamId], units, pos)
	return true
end

function handlers.Attack(teamId: number, cmd: any): (boolean, any)
	local target = entityAt(cmd.targetId)
	if not target or not target.team or target.team == teamId or target.untargetable then
		return false, "bad target"
	end
	for _, u in ownUnits(teamId, cmd.unitIds) do
		if u.def.role ~= "Miner" and not (target.def and target.def.flying and isMelee(u.def)) then
			u.order = { type = "Attack", target = target.id }
			u.hold = false
		end
	end
	return true
end

-- The owner's Follow state (ReplicatedStorage.Modules.Utils.Unit.States): the selected fighters trail cmd.targetId, one of
-- their own units, and fight what comes near. Guard = Hold and GoTo = Move below are the owner's names for the same orders.
function handlers.Follow(teamId: number, cmd: any): (boolean, any)
	local leader = entityAt(cmd.targetId)
	if not leader or leader.kind ~= "Unit" or leader.team ~= teamId then
		return false, "bad target"
	end
	for _, u in ownUnits(teamId, cmd.unitIds) do
		if u ~= leader and u.def.role ~= "Miner" then
			u.order = { type = "Follow", target = leader.id }
			u.hold = false
		end
	end
	return true
end

function handlers.Gather(teamId: number, cmd: any): (boolean, any)
	-- cmd.resType ("Gold" / "Mana") instead of resourceId: each miner goes to the nearest node of that kind
	local byType = cmd.resType == "Gold" or cmd.resType == "Mana"
	local res = if byType then nil else entityAt(cmd.resourceId)
	if not byType and (not res or res.kind ~= "Resource") then
		return false, "bad resource"
	end
	for _, u in ownUnits(teamId, cmd.unitIds) do
		if u.def.role == "Miner" then
			local node = res or nearestResource(u.pos, cmd.resType)
			if node then
				u.order = { type = "Gather", resource = node.id, resType = node.resType }
			end
		end
	end
	return true
end

function handlers.Garrison(teamId: number, cmd: any): (boolean, any)
	local s = entityAt(cmd.structureId)
	if not s or not s.garrison or s.team ~= teamId then
		return false, "bad structure"
	end
	for _, u in ownUnits(teamId, cmd.unitIds) do
		u.order = { type = "Garrison", structure = s.id }
	end
	return true
end

function handlers.Ungarrison(teamId: number, cmd: any): (boolean, any)
	local s = entityAt(cmd.structureId)
	if not s or not s.garrison or s.team ~= teamId then
		return false, "bad structure"
	end
	ungarrison(s)
	return true
end

-- Line up the selected units in ranks at cmd.position (or where they stand): shields and blades in
-- front, archers behind, everyone facing the enemy keep and holding ground. cmd.perRow / cmd.gap
-- (optional) shape it: units per rank and studs between them (hold F, Q/E on the client).
local RANK: { [string]: number } = { Giant = 1, Spear = 1, Sword = 2, Archer = 3, Mage = 3, Healer = 3, Flyer = 3, Miner = 4 } -- casters stand with the archers
function handlers.Formation(teamId: number, cmd: any): (boolean, any)
	local units = ownUnits(teamId, cmd.unitIds)
	if #units == 0 then
		return false, "no units"
	end
	local sum = Vector3.zero
	for _, u in units do
		sum += u.pos
	end
	local centre = validPos(cmd.position) or sum / #units
	table.sort(units, function(a: Entity, b: Entity)
		local ra, rb = RANK[a.def.role] or 3, RANK[b.def.role] or 3
		return if ra ~= rb then ra < rb else a.id < b.id
	end)
	local forward = Vector3.new(teamId == 1 and 1 or -1, 0, 0)
	local perRow = if type(cmd.perRow) == "number" and cmd.perRow == cmd.perRow then math.clamp(math.floor(cmd.perRow), 1, 30) else Game.FormationRow
	local gap = if type(cmd.gap) == "number" and cmd.gap == cmd.gap then math.clamp(cmd.gap, 1, 8) else Game.FormationSpacing
	-- slots come back front rank first, so the sorted units fill them shields-first (Shared/Formations)
	local spots = Formations.world(Formations.valid(cmd.formation), #units, perRow, gap, centre, forward)
	for i, u in units do
		u.order = { type = "Move", pos = clampToMap(spots[i]), face = forward }
		u.hold = true
	end
	return true
end

-- Spread the selected units out from their centre (repeatable): against splash damage, or to cover
-- more ground. Keeps their arrangement; a unit standing on the centre takes a spot on a ring.
function handlers.Disperse(teamId: number, cmd: any): (boolean, any)
	local units = ownUnits(teamId, cmd.unitIds)
	if #units < 2 then
		return false, "select at least two units"
	end
	local sum = Vector3.zero
	for _, u in units do
		sum += u.pos
	end
	local centre = sum / #units
	for i, u in units do
		local d = (u.pos - centre) * Vector3.new(1, 0, 1)
		local dir = if d.Magnitude > 0.3 then d.Unit else Vector3.new(math.cos(i * 2.4), 0, math.sin(i * 2.4))
		u.order = { type = "Move", pos = clampToMap(centre + dir * (d.Magnitude * 1.8 + Game.DisperseStep)) }
	end
	return true
end

function handlers.Stop(teamId: number, cmd: any): (boolean, any)
	for _, u in ownUnits(teamId, cmd.unitIds) do
		u.order = nil
		u.hold = false
		u.post, u.back = nil, nil
	end
	return true
end

function handlers.Hold(teamId: number, cmd: any): (boolean, any)
	for _, u in ownUnits(teamId, cmd.unitIds) do
		u.order = nil
		u.hold = true -- attacks what comes into range, never chases
	end
	return true
end

handlers.Guard = handlers.Hold -- the owner's state names (Modules.Utils.Unit.States): Guard = Hold, GoTo = Move
handlers.GoTo = handlers.Move

-- Army-wide stance, for one-tap control, applied to EVERY unit of the team whatever it is doing (moving,
-- holding, garrisoned): Defend (rally in front of the keep), Center (attack-move to the Heart), Advance (attack-move to the enemy Statue),
-- Retreat (garrison the keep; those that do not fit walk to the rally point). Miners keep mining except
-- on Retreat. Trained units follow the stance too (stepTeam).
function handlers.Stance(teamId: number, cmd: any): (boolean, any)
	local team = Sim.teams[teamId]
	local stance = cmd.stance
	if stance ~= "Defend" and stance ~= "Advance" and stance ~= "Retreat" and stance ~= "Center" then
		return false, "bad stance"
	end
	team.stance = stance
	team.typeRally = nil -- the army is re-sent as a whole: per-type rally points no longer apply
	if stance ~= "Retreat" then
		for _, s in Sim.entities do -- keep, towers, outposts: everyone comes out
			if s.kind == "Structure" and s.team == teamId and s.garrison and #s.garrison > 0 then
				ungarrison(s)
			end
		end
	end
	local army: { Entity } = {}
	for _, u in Sim.unitsOf(teamId) do
		if u.def.role ~= "Miner" then
			table.insert(army, u)
		elseif stance ~= "Retreat" then
			if not u.order then
				local res = nearestResource(u.pos, "Gold")
				u.order = res and { type = "Gather", resource = res.id, resType = "Gold" } or nil
			end
		elseif not u.garrisonedIn then
			table.insert(army, u)
		end
	end
	local target = Game.Teams[Sim.enemyTeam(teamId)].statue
	for i, u in army do
		u.hold = false
		if u.garrisonedIn then -- Retreat: already sheltered
			continue
		elseif stance == "Advance" then
			u.order = { type = "AttackMove", pos = target }
		elseif stance == "Center" then
			u.order = { type = "AttackMove", pos = heartSpot(i) }
		elseif stance == "Defend" then
			u.order = { type = "Move", pos = defendSlot(team, i) } -- a plain move: it drops the fight and walks home, like Retreat
		else
			u.order = { type = "Garrison", structure = team.keepId }
		end
	end
	return true
end

-- One-shot retreat of one group (cmd.who = "Army" or "Miners"): they garrison the keep, the others carry on. Not a stance:
-- units trained later are unaffected.
function handlers.FallBack(teamId: number, cmd: any): (boolean, any)
	local team = Sim.teams[teamId]
	if cmd.who ~= "Army" and cmd.who ~= "Miners" then
		return false, "bad group"
	end
	local miners = cmd.who == "Miners"
	if not Sim.entities[team.keepId] then
		return false, "your keep has fallen"
	end
	for _, u in Sim.unitsOf(teamId) do
		if (u.def.role == "Miner") == miners and not u.garrisonedIn then
			u.hold = false
			u.order = { type = "Garrison", structure = team.keepId }
		end
	end
	return true
end

-- Raise an unfinished structure from its prefab (Assets.Models.Structures.<TypeId>: a root part
-- with its looks inside). cf = ground position and heading. length = a wall's span: the prefab's
-- "Segment" child is repeated along it.
local function createSite(teamId: number, typeId: string, cf: CFrame, hp: number, length: number?): Entity
	local def = Game.Structures[typeId]
	local baseHp = hp
	hp = math.ceil(hp * structureHpMult(teamId, typeId)) -- Mason's Yard tiers
	local prefab: Instance? = ReplicatedStorage:FindFirstChild("Assets")
	for _, step in { "Models", "Structures", typeId } do
		prefab = prefab and prefab:FindFirstChild(step)
	end
	local part: BasePart
	if prefab and prefab:IsA("BasePart") then
		part = prefab:Clone()
	else -- shortcut: plain timber block until a prefab exists in Assets.Models.Structures
		part = Instance.new("Part")
		part.Size = def.size
		part.Material = Enum.Material.WoodPlanks
		part.Color = Color3.fromRGB(122, 92, 62)
	end
	part.Anchored = true
	local teamColor = Game.TeamColors[teamId]
	for _, d in part:GetDescendants() do
		if d.Name == "Banner" and d:IsA("BasePart") and teamColor then
			d.Color = teamColor -- team banner on structures that have one (Barracks)
		end
	end
	if length then
		local tile = part.Size.X
		local seg = part:FindFirstChild("Segment")
		part.Size = Vector3.new(length, part.Size.Y, part.Size.Z)
		if seg then
			-- N / ceil(N / segment) studs each, stretched to fill the span: no gaps, no overlaps (client ghost: Input/Build)
			local n = math.max(1, math.ceil(length / def.size.X - 1e-4))
			local f = length / n / tile
			for i = 1, n do
				local c = seg:Clone()
				local shift = (i - (n + 1) / 2) * (length / n)
				for _, d in { c, table.unpack(c:GetDescendants()) } do
					if d:IsA("BasePart") then
						local rel = part.CFrame:ToObjectSpace(d.CFrame)
						d.Size = Vector3.new(d.Size.X * f, d.Size.Y, d.Size.Z)
						d.CFrame = part.CFrame * CFrame.new(rel.X * f + shift, rel.Y, rel.Z) * rel.Rotation
					end
				end
				c.Parent = part
			end
			seg:Destroy()
		end
	end
	local old, new = part.CFrame, cf * CFrame.new(0, part.Size.Y / 2, 0)
	for _, d in part:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CFrame = new * old:ToObjectSpace(d.CFrame)
		end
	end
	part.CFrame = new
	fade(part, 0.55)

	local site = register("Structure", teamId, typeId, cf.Position, hp, part)
	site.sdef = def
	site.radius = def.radius
	site.baseHp = baseHp
	if typeId == "Wall" then
		skinWall(part, Sim.teams[teamId].upgrades.WallTier or 0)
	end
	site.cooldown = 0
	site.built = false
	site.progress = 0
	site.hp = hp * 0.1
	site.links = (if def.post then {} else nil) :: any
	part:SetAttribute("HP", math.ceil(site.hp))
	part:SetAttribute("Built", false)
	part:SetAttribute("Progress", 0)
	part.Parent = folders.Structures
	return site
end

-- Place a structure (cmd.structureType + cmd.position, optional cmd.yaw), wall two posts together
-- (structureType "Wall" + cmd.fromId + cmd.toId), or send miners to an unfinished one
-- (cmd.structureId). cmd.unitIds = the miners that will build it.
function handlers.Build(teamId: number, cmd: any): (boolean, any)
	local team = Sim.teams[teamId]
	local site = entityAt(cmd.structureId)
	if not site then
		local typeId = cmd.structureType
		local def = if typeof(typeId) == "string" then Game.Structures[typeId] else nil
		if not def or def.from then
			return false, "bad build"
		end
		if def.link then
			local a = entityAt(cmd.fromId)
			local b = entityAt(cmd.toId)
			if not a or not b or a == b or a.team ~= teamId or b.team ~= teamId or not a.links or not b.links then
				return false, "walls go between two of your posts"
			end
			local length = dist(a.pos, b.pos)
			if length > (def.maxLength or 0) then
				return false, "posts too far apart"
			end
			for _, w in a.links do
				if w.posts[1] == b or w.posts[2] == b then
					return false, "already walled"
				end
			end
			local cost = math.ceil(length * (def.goldPerStud or 0))
			if team.gold < cost then
				return false, "not enough resources"
			end
			team.gold -= cost
			-- lookAt points -Z down the wall; a quarter turn lays the prefab's X along it
			local cf = CFrame.lookAt((a.pos + b.pos) / 2, b.pos) * CFrame.Angles(0, math.pi / 2, 0)
			site = createSite(teamId, typeId, cf, math.ceil(length * (def.hpPerStud or 0)), length)
			site.a, site.b, site.posts = a.pos, b.pos, { a, b }
			table.insert(a.links, site)
			table.insert(b.links, site)
		else
			local pos = validPos(cmd.position)
			if not pos then
				return false, "bad build"
			end
			if dist(pos, Game.Teams[Sim.enemyTeam(teamId)].keep) < Game.BuildExclusion then
				return false, "too close to the enemy keep"
			end
			for _, e in Sim.entities do
				if e.kind ~= "Unit" and edgeDist(pos, e) < def.radius then
					return false, "blocked"
				end
				if def.unique and e.team == teamId and e.typeId == typeId then
					return false, `you already have a {def.name}`
				end
			end
			if team.gold < def.gold then
				return false, "not enough resources"
			end
			team.gold -= def.gold
			local yaw = cmd.yaw
			-- default: front (-Z) toward the enemy, so stakes span the lane and point at them
			local cf = if typeof(yaw) == "number" and yaw == yaw and math.abs(yaw) < 100
				then CFrame.new(pos) * CFrame.Angles(0, yaw, 0)
				else CFrame.lookAt(pos, pos + Vector3.new(teamId == 1 and 1 or -1, 0, 0))
			site = createSite(teamId, typeId, cf, def.hp or 1)
		end
	elseif site.kind ~= "Structure" or site.team ~= teamId or site.built ~= false then
		return false, "bad site"
	end
	local siteId = (site :: Entity).id -- placed above, or validated
	for _, u in ownUnits(teamId, cmd.unitIds) do
		local o = u.order
		if u.def.role ~= "Miner" then
			continue
		elseif not (cmd.queue == true and o and o.type == "Build") then -- a carried load is kept and banked after the job
			u.order = { type = "Build", structure = siteId, next = {} }
		elseif o.structure ~= siteId and not table.find(o.next, siteId) and #o.next < 24 then
			table.insert(o.next, siteId) -- queue = true: build it after the jobs already held
		end
	end
	return true, siteId
end

-- Turn a finished Post into its upgrade (a Tower). It raises itself; walls stay attached.
function handlers.Upgrade(teamId: number, cmd: any): (boolean, any)
	local team = Sim.teams[teamId]
	local s = entityAt(cmd.structureId)
	if s and s.id == team.keepId then -- the keep's next tier: it raises itself and keeps fighting meanwhile
		local nxt = Game.KeepTiers[team.tier + 1]
		if not nxt then
			return false, "keep fully upgraded"
		elseif team.upgrade then
			return false, "already upgrading"
		elseif team.gold < nxt.gold or team.mana < nxt.mana then
			return false, "not enough resources"
		end
		team.gold -= nxt.gold
		team.mana -= nxt.mana
		team.upgrade = { t = nxt.buildTime, total = nxt.buildTime }
		dressKeep(s, team.tier + 1, true)
		Net.Event:FireAllClients("KeepUpgrade", { team = teamId, tier = team.tier + 1, done = false, position = s.pos })
		return true, s.id
	end
	local to = s and s.kind == "Structure" and s.team == teamId and s.built and s.sdef and s.sdef.upgradeTo
	if not s or not to then
		return false, "bad structure"
	end
	local def = Game.Structures[to]
	if team.gold < def.gold then
		return false, "not enough resources"
	end
	team.gold -= def.gold
	local up = createSite(teamId, to, CFrame.new(s.pos) * s.part.CFrame.Rotation, def.hp or 1)
	up.selfBuild = true
	up.links = s.links
	for _, w in up.links do
		w.posts[if w.posts[1] == s then 1 else 2] = up
	end
	Sim.entities[s.id] = nil
	s.part:Destroy()
	Net.Event:FireAllClients("Upgraded", { from = s.id, to = up.id, typeId = to, team = teamId, position = up.pos })
	return true, up.id
end

function handlers.Train(teamId: number, cmd: any): (boolean, any)
	local team = Sim.teams[teamId]
	local def = if typeof(cmd.unitType) == "string" then Units.Defs[cmd.unitType] else nil
	if not def or def.faction ~= team.def.faction then
		return false, "bad unit"
	end
	-- Infantry (bay = "Barracks") go to the Barracks queue once one stands (cmd.at = "Keep" / "Barracks" forces a queue).
	local queue = team.queue
	local barracks = Sim.entities[team.barracksId]
	if cmd.at == "Barracks" or (def.bay == "Barracks" and cmd.at ~= "Keep" and barracks and #team.queue2 < Game.MaxQueue) then
		if not barracks then
			return false, "you have no Barracks"
		elseif def.bay ~= "Barracks" then
			return false, "the Barracks trains infantry only"
		end
		queue = team.queue2
	elseif not Sim.entities[team.keepId] then
		return false, "your keep has fallen"
	end
	if (def.tier or 1) > team.tier then
		return false, `needs the {Game.KeepTiers[def.tier :: number].name} (keep tier {def.tier})`
	end
	if def.requires and (team.upgrades[def.requires] or 0) < 1 then
		return false, `needs {Upgrades.Defs[def.requires].name}`
	end
	if #queue >= Game.MaxQueue then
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
	table.insert(queue, { typeId = cmd.unitType, t = def.trainTime, total = def.trainTime })
	return true
end

-- Drop the queued unit at cmd.index (1 = the one in training) for a full refund.
function handlers.CancelTrain(teamId: number, cmd: any): (boolean, any)
	local team = Sim.teams[teamId]
	local queue = if cmd.barracks == true then team.queue2 else team.queue -- barracks = true: the Barracks queue
	local q = typeof(cmd.index) == "number" and queue[cmd.index]
	if not q then
		return false, "bad index"
	end
	local def = Units.Defs[q.typeId]
	table.remove(queue, cmd.index)
	team.gold += def.gold
	team.mana += def.mana
	team.pop -= def.pop
	return true
end

-- Move the Barracks' rally point (cmd.position): its newly trained units walk there.
function handlers.SetRally(teamId: number, cmd: any): (boolean, any)
	local team = Sim.teams[teamId]
	local b = Sim.entities[team.barracksId]
	local pos = validPos(cmd.position)
	if not b or not pos then
		return false, if b then "bad position" else "you have no Barracks"
	end
	b.rally = pos
	b.part:SetAttribute("Rally", pos)
	return true
end

-- Abandon an unfinished structure you placed: refunds the unbuilt share of its price (all of it
-- before any work is done). Not for a tower rising from a post: that would take its walls with it.
function handlers.CancelBuild(teamId: number, cmd: any): (boolean, any)
	local s = entityAt(cmd.structureId)
	if not s or s.kind ~= "Structure" or s.team ~= teamId or s.built ~= false or s.selfBuild then
		return false, "bad site"
	end
	local cost = if s.sdef.link then math.ceil(dist(s.a, s.b) * (s.sdef.goldPerStud or 0)) else s.sdef.gold
	Sim.teams[teamId].gold += math.floor(cost * (1 - s.progress))
	kill(s)
	return true
end

-- Research the next tier of a yard upgrade (Config.Upgrades). One research per building at a time; the
-- price is paid up front and CancelUpgrade returns all of it. The tier lands after its `time` s (Upgrade event).
function handlers.BuyUpgrade(teamId: number, cmd: any): (boolean, any)
	local team = Sim.teams[teamId]
	local def = if typeof(cmd.upgradeId) == "string" then Upgrades.Defs[cmd.upgradeId] else nil
	if not def then
		return false, "bad upgrade"
	end
	local yard = team.yard[def.building]
	local waiting = team.researchQ[def.building] or {}
	team.researchQ[def.building] = waiting
	local pending = if team.research[def.building] and team.research[def.building].id == def.id then 1 else 0
	for _, item in waiting do
		if item.id == def.id then
			pending += 1
		end
	end
	local tier = (team.upgrades[def.id] or 0) + 1 + pending
	local t = def.tiers[tier]
	if not yard or not Sim.entities[team.keepId] then
		return false, "your keep has fallen"
	elseif not t then
		return false, "fully upgraded"
	elseif team.research[def.building] and #waiting >= RESEARCH_QUEUE then
		return false, `the {Upgrades.Buildings[def.building].name} queue is full`
	elseif team.tier < t.keepTier then
		return false, `needs the {Game.KeepTiers[t.keepTier].name} (keep tier {t.keepTier})`
	elseif team.gold < t.gold or team.mana < t.mana then
		return false, "not enough resources"
	end
	team.gold -= t.gold
	team.mana -= t.mana
	local item = { id = def.id, tier = tier, time = t.time, gold = t.gold, mana = t.mana }
	if team.research[def.building] then
		table.insert(waiting, item) -- paid now, starts when the ones before it finish
		syncResearchQueue(team, def.building)
	else
		beginResearch(team, def.building, item)
	end
	return true
end

-- Abandon the research under way for `upgradeId` and get its whole price back.
function handlers.CancelUpgrade(teamId: number, cmd: any): (boolean, any)
	local team = Sim.teams[teamId]
	local def = if typeof(cmd.upgradeId) == "string" then Upgrades.Defs[cmd.upgradeId] else nil
	local r = def and team.research[def.building]
	local waiting = if def then team.researchQ[def.building] else nil
	if def and waiting then -- the latest waiting copy goes first: tiers behind it would be wrong otherwise
		for i = #waiting, 1, -1 do
			if waiting[i].id == def.id then
				local item: any = table.remove(waiting, i)
				team.gold += item.gold
				team.mana += item.mana
				syncResearchQueue(team, def.building)
				return true
			end
		end
	end
	if not def or not r or r.id ~= def.id then
		return false, "not researching"
	end
	team.research[def.building] = nil
	team.gold += r.gold
	team.mana += r.mana
	team.folder:SetAttribute("UpgradeProgress_" .. def.id, 0)
	team.yard[def.building].part:SetAttribute("Researching", "")
	local following = if waiting then table.remove(waiting, 1) else nil
	if following then
		beginResearch(team, def.building, following)
		syncResearchQueue(team, def.building)
	end
	return true
end

function handlers.Cast(teamId: number, cmd: any): (boolean, any) -- overseer powers: src/server/Powers.luau
	return require(script.Parent.Powers).cast(Sim :: any, teamId, cmd) -- Powers types the slice of Sim it uses
end

-- Possession (P): src/server/Possession.luau. Any unit, own or enemy; one per team.
function handlers.Possess(teamId: number, cmd: any): (boolean, any)
	return Possession.possess(Sim :: any, teamId, cmd)
end

function handlers.Unpossess(teamId: number, _cmd: any): (boolean, any)
	return Possession.release(Sim :: any, teamId)
end

function handlers.PossessMove(teamId: number, cmd: any): (boolean, any)
	return Possession.input(Sim :: any, teamId, cmd)
end

function handlers.PossessAbility(teamId: number, cmd: any): (boolean, any)
	return Possession.ability(Sim :: any, teamId, cmd)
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

Sim.spawnUnit = spawnUnit
Sim.damage, Sim.edgeDist, Sim.validPos = damage, edgeDist, validPos -- for Powers.luau
Sim.closest, Sim.clampToMap, Sim.moveToward, Sim.restore, Sim.healCast, Sim.castBolt, Sim.burst, Sim.setState, Sim.mod = -- for Possession.luau
	closest, clampToMap, moveToward, restore, healCast, castBolt, burst, setState, mod

-- map = { keeps = { [teamId] = BasePart }, statues = { [teamId] = BasePart }, resources = { { part = BasePart, def = Game.Resources[i] } } }
function Sim.start(map: { keeps: { [number]: BasePart }, statues: { [number]: BasePart }, yard: { [number]: { [string]: BasePart } }, resources: { { part: BasePart, def: Game.ResourceDef } } })
	folders.Units = folder("Units", Workspace)
	folders.Structures = folder("Structures", Workspace)
	folders.Resources = folder("Resources", Workspace)
	stateFolder = folder("MatchState", ReplicatedStorage)
	stateFolder:SetAttribute("StartTime", Workspace:GetServerTimeNow()) -- for the HUD's match clock
	stateFolder:SetAttribute("HeartOwner", 0)
	stateFolder:SetAttribute("HeartClaimant", 0)
	stateFolder:SetAttribute("HeartProgress", 0)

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
		local team: Team = {
			id = teamId, def = def, gold = Game.Start.gold, mana = Game.Start.mana, pop = 0, popCap = Game.Start.popCap,
			queue = {}, queue2 = {}, barracksId = 0, stance = "Defend", folder = folder("Team" .. teamId, stateFolder), tier = 1, keepId = 0, dropoffs = {},
			upgrades = {}, research = {}, researchQ = {}, mods = {}, yard = {}, -- castle upgrades (Config.Upgrades)
		}
		team.folder:SetAttribute("Faction", def.faction)
		Sim.teams[teamId] = team

		local keep = register("Structure", teamId, "Keep", def.keep, Game.Keep.hp, map.keeps[teamId])
		keep.radius = Game.Keep.radius
		keep.untargetable = true -- the Statue is the win condition: the castle is a production base, not a target
		keep.part:SetAttribute("Invulnerable", true)
		keep.cooldown = 0
		keep.garrison = {}
		keep.part:SetAttribute("GarrisonCount", 0)
		keep.part:SetAttribute("Tier", 1)
		keep.part.Parent = folders.Structures
		team.keepId = keep.id
		team.dropoffs = { keep.id }
		team.folder:SetAttribute("KeepId", keep.id)

		local statue = register("Structure", teamId, "Statue", def.statue, Game.Statue.hp, map.statues[teamId])
		statue.radius = Game.Statue.radius
		statue.part.Parent = folders.Structures
		team.statueId = statue.id
		team.folder:SetAttribute("StatueId", statue.id)
		team.folder:SetAttribute("StatueMaxHP", Game.Statue.hp)
		syncArchers(keep)

		-- The castle yard: one invulnerable, selectable building per Config.Upgrades.Buildings (not targets, no HP bar)
		for building, part in map.yard[teamId] do
			local y = register("Structure", teamId, building, def.yard[building], 1, part)
			y.radius = Game.Yard.radius
			y.untargetable = true
			part:SetAttribute("Invulnerable", true)
			showLevel(part, 0)
			part:SetAttribute("Researching", "")
			part:SetAttribute("Upgrades", table.concat(Upgrades.of(building), ","))
			part.Parent = folders.Structures
			team.yard[building] = y
		end
		for id in Upgrades.Defs do
			team.folder:SetAttribute("Upgrade_" .. id, 0)
			team.folder:SetAttribute("UpgradeProgress_" .. id, 0)
		end

		local minerType = Units.Roster[def.faction][1]
		for i = 1, Game.Start.miners do
			local u = spawnUnit(teamId, minerType, def.spawn + Vector3.new(0, 0, (i - 1.5) * 4))
			team.pop += u.def.pop
			local res = nearestResource(u.pos, "Gold")
			u.order = res and { type = "Gather", resource = res.id, resType = "Gold" } or nil
		end
		syncTeam(team)
	end

	for _, def in Game.Wildkin.camps do
		local camp: Camp = { def = def, pos = def.pos, members = {} }
		table.insert(Sim.camps, camp)
		spawnCamp(camp)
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
