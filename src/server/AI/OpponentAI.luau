--!strict
-- Computer opponent. Strategy only: reads Sim state and acts through Sim.execute with the same
-- commands a player has. Unit micro is the Sim's job. Contract: docs/CONTRACTS.md "Server API".
-- States: BuildUp -> Attack (stage outside keep arrow range, then siege the enemy Statue) -> Regroup -> BuildUp;
-- Defend overrides while enemies are near the own keep.
-- The army is driven with group AttackMove/Move/Formation instead of the Stance command, because
-- Stance empties the keep (healing units, garrisoned archers) and sends reinforcements in one by one.
-- Fortification: a defence line planned once (Brain.planLine) and raised from a capped share of income.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Game = require(Shared.Config.Game)
local Units = require(Shared.Config.Units)
local Upgrades = require(Shared.Config.Upgrades)
local Brain = require(script.Parent.Brain)
local SimModule = require(script.Parent.Parent.Sim) -- for its types; the live Sim is passed to start()

type Entity = SimModule.Entity
type SimApi = typeof(SimModule)
type Difficulty = {
	interval: number, maxMiners: number, minerEvery: number, attackValue: number, siegeValue: number,
	margin: number, reaction: number, counter: number, incomeMult: number,
	fort: { after: number, stakeSpan: number, postSpan: number, towers: number, builders: number, rebuild: boolean, outpost: boolean },
}
type Plan = { stakes: { Vector3 }, posts: { Vector3 }, towers: { number }, hold: Vector3 }
type AI = {
	Sim: SimApi, teamId: number, d: Difficulty, byRole: { [string]: string },
	state: string, stateAt: number, startAt: number, siege: boolean, wantMana: boolean,
	since: { [string]: number? }, alive: boolean, forward: number, plan: Plan, dead: { [string]: boolean? },
	defBudget: number, lastGold: number, pressedUntil: number, saving: boolean, manaGoal: number,
	progressAt: number, best: number?, focusId: number?, barracksTries: number,
}

local OpponentAI = {}

local FULL = Game.Map.halfWidth -- a span this wide is clamped to the whole lane: no gap at the edges

-- interval: seconds between decisions. minerEvery: seconds per extra miner, up to maxMiners.
-- attackValue: army value (gold + mana cost, scaled by health) needed to leave home.
-- siegeValue: value needed to walk into the enemy keep's arrows. margin: needed lead over the
-- enemy army in the field. reaction: seconds a threat must last before the AI responds.
-- counter: 0..1, how much the enemy's mix steers what is trained.
-- fort: after = seconds before the first structure; stakeSpan / postSpan = half-width of the stake
-- row / walled line (0 = none); towers = posts upgraded; builders = miners per site;
-- rebuild = destroyed pieces are replaced; outpost = drop-off near the mid crystals while attacking.
OpponentAI.Difficulty = {
	Easy = { interval = 2.5, maxMiners = 4, minerEvery = 60, attackValue = 1400, siegeValue = 2600, margin = 1.6, reaction = 4, counter = 0.2, incomeMult = 1,
		fort = { after = 240, stakeSpan = 20, postSpan = 0, towers = 0, builders = 1, rebuild = false, outpost = false } },
	Normal = { interval = 1.5, maxMiners = 6, minerEvery = 40, attackValue = 1200, siegeValue = 2200, margin = 1.3, reaction = 2, counter = 0.6, incomeMult = 1,
		fort = { after = 90, stakeSpan = 30, postSpan = 12, towers = 1, builders = 2, rebuild = false, outpost = false } },
	Hard = { interval = 1, maxMiners = 8, minerEvery = 30, attackValue = 1100, siegeValue = 2000, margin = 1.15, reaction = 0.8, counter = 0.9, incomeMult = 1,
		fort = { after = 60, stakeSpan = FULL, postSpan = FULL, towers = 2, builders = 3, rebuild = true, outpost = true } },
	-- incomeMult is the ONLY cheat, applied through Sim.setIncomeMult.
	Brutal = { interval = 0.5, maxMiners = 9, minerEvery = 22, attackValue = 1000, siegeValue = 1900, margin = 1.1, reaction = 0, counter = 1, incomeMult = 1.25,
		fort = { after = 45, stakeSpan = FULL, postSpan = FULL, towers = 2, builders = 3, rebuild = true, outpost = true } },
} :: { [string]: Difficulty }

local T = {
	-- composition weights with no enemy in sight (a role is only picked once the keep tier / castle upgrade its unit needs is there)
	base = { Sword = 1, Archer = 0.9, Spear = 0.8, Mage = 0.7, Flyer = 0.55, Giant = 0.4 },
	barracksAfter = 120, -- a Barracks is built from surplus gold once the match is this old (s)...
	barracksReserve = 100, -- ...and only with this much gold left over
	fightersPerHealer = 5, -- one healer per this many other army units...
	maxHealers = 3, -- ...up to this many
	defendRadius = 60, -- enemies this close to the own keep trigger Defend
	lineRadius = 32, -- ...or this close to the army's post behind the defence line (stakes are 14 ahead of it)
	homeRadius = 100, -- "home" nodes and miners: within this of the own keep
	raidRadius = 25, -- an enemy this close to a miner is a raid
	nodeSafe = 40, -- a node or building site with an enemy this close is not used
	stageMargin = 15, -- staging point: this far outside the enemy keep's arrow range
	strayRadius = 25, -- idle army units farther than this from the objective are sent to it
	wave = 3, -- while attacking, reinforcements leave home in groups of at least this
	retreatRatio = 0.7, -- Attack -> Regroup when own value < this x enemy value
	regroupTime = 12,
	hurt = 0.4, -- garrison army units below this health fraction (when not attacking)
	healed = 0.9, -- empty the keep once everyone inside is above this
	manaReserve = 150, -- mine mana while below this, once a mana unit is wanted
	richGold = 800, -- above this, fill the whole queue instead of 2 slots
	homeLowGold = 600, -- home gold left below this: part of the miners go to the rich mid nodes
	-- Share of gold miners sent mid. `controlled` (army is out attacking) is 0 because without a
	-- drop-off a mid trip earns ~2.6 gold/s against ~4.8 at home. With an own Outpost there it pays.
	midShare = { low = 0.6, controlled = 0, outpost = 0.5 },

	-- Defence line geometry (Brain.planLine): posts lineDist in front of the rally point, stakes
	-- stakeAhead in front of them. stakeSpacing > 2 x Stakes radius or the Sim calls it overlapping.
	line = { lineDist = 24, stakeAhead = 6, stakeSpacing = 6.2, maxGap = 24 },
	defShare = 0.25, -- share of income the defence may spend...
	defSharePressed = 0.5, -- ...and for pressTime seconds after having to Defend or Regroup
	pressTime = 90,
	defCap = 400, -- unspent defence allowance never grows past this
	outpostBack = 10, -- Outpost this far on the own side of the centre crystal
	stall = 20, -- siege making no ground for this long: focus one piece of the wall in the way
	breachRadius = 35,
	-- Wildkin dens (Sim.camps): a node with a den member this close is not mined; in BuildUp an army
	-- worth clearRatio x a den's value (and at least clearMin units) clears the nearest den first.
	wildSafe = 20,
	clearRatio = 2,
	clearMin = 5,
	-- Keep tiers: upgrade once the population is within tierPopGap of the cap, or after
	-- tierAfter[current tier] seconds; meanwhile training pauses (except when defending) to save up.
	tierPopGap = 4,
	tierAfter = { 300, 540 },
	tierReserve = 100, -- gold kept back on top of the price
	upgradeReserve = 250, -- castle upgrades (Config.Upgrades) are bought only with this much gold left over
}

local function near(units: { Entity }, pos: Vector3, radius: number): { Entity }
	local out = {}
	for _, u in units do
		if (u.pos - pos).Magnitude <= radius then
			table.insert(out, u)
		end
	end
	return out
end

local function ids(units: { Entity }): { number }
	local out = {}
	for i, u in units do
		out[i] = u.id
	end
	return out
end

-- Distance to a structure's footprint centre line: walls are segments (a .. b), the rest points.
local function reach(pos: Vector3, s: Entity): number
	if not s.a then
		return (s.pos - pos).Magnitude
	end
	local ab = s.b - s.a
	return (s.a + ab * math.clamp((pos - s.a):Dot(ab) / ab:Dot(ab), 0, 1) - pos).Magnitude
end

-- True once `active` has held for the difficulty's reaction delay.
local function sustained(ai: AI, key: string, active: boolean, now: number): boolean
	if not active then
		ai.since[key] = nil
		return false
	end
	local since = ai.since[key] or now
	ai.since[key] = since
	return now - since >= ai.d.reaction
end

local function tick(ai: AI)
	local Sim, teamId, d = ai.Sim, ai.teamId, ai.d
	local team = Sim.teams[teamId]
	-- a fallen keep is a setback, not the end: the AI keeps playing (and defending) from where it stood
	local keep: Entity = Sim.entities[team.keepId] or ({ id = -1, pos = team.def.keep, garrison = {} } :: any)
	local now = os.clock()
	local home = team.def
	local enemyId = Sim.enemyTeam(teamId)
	local enemyKeepPos = Game.Teams[enemyId].keep
	local enemyStatuePos = Game.Teams[enemyId].statue -- the win condition: breaking it ends the match
	local function exec(cmd: any): (boolean, any)
		return Sim.execute(teamId, cmd)
	end

	-- Read the world --------------------------------------------------------------------------
	local miners: { Entity }, army: { Entity }, field: { Entity }, foes: { Entity } = {}, {}, {}, {}
	local pending: { [number]: number } = {} -- [structureId] = units on their way in
	local builders = 0
	for _, u in Sim.unitsOf(teamId) do
		local o = u.order
		if o and o.type == "Garrison" then
			pending[o.structure] = (pending[o.structure] or 0) + 1
		elseif o and o.type == "Build" then
			builders += 1
		end
		if u.def.role == "Miner" then
			table.insert(miners, u)
		else
			table.insert(army, u)
			if not u.garrisonedIn then
				table.insert(field, u)
			end
		end
	end
	for _, u in Sim.unitsOf(enemyId) do
		if not u.garrisonedIn and u.def.role ~= "Miner" then -- garrisoned enemies are not visible
			table.insert(foes, u)
		end
	end
	local works: { Entity }, barriers: { Entity } = {}, {} -- own built/unbuilt structures (not the keep); finished enemy blockers
	for _, e in Sim.entities do
		if e.kind == "Structure" and e.sdef then
			if e.team == teamId then
				table.insert(works, e)
			elseif e.built and e.sdef.blocks then
				table.insert(barriers, e)
			end
		end
	end
	local threats: { Entity } = {} -- enemies at the keep, or at the defence line once there is one to hold
	for _, u in foes do
		if (u.pos - keep.pos).Magnitude <= T.defendRadius or (u.pos - home.statue).Magnitude <= T.defendRadius or (#works > 0 and (u.pos - ai.plan.hold).Magnitude <= T.lineRadius) then
			table.insert(threats, u)
		end
	end
	local ownValue, foeValue = Brain.armyValue(army), Brain.armyValue(foes)
	local wild, den, denValue = {}, nil, 0 -- Wildkin den members; the nearest den still standing
	for _, camp in Sim.camps or {} do
		local alive = {}
		for _, m in camp.members do
			if Sim.entities[m.id] == m then
				table.insert(alive, m)
				table.insert(wild, m)
			end
		end
		if #alive > 0 and (not den or (camp.pos - keep.pos).Magnitude < (den.pos - keep.pos).Magnitude) then
			den, denValue = camp, Brain.armyValue(alive)
		end
	end
	local alarmed = sustained(ai, "threat", #threats > 0, now)
	local popCapped = team.pop >= team.popCap - 1

	-- State machine ---------------------------------------------------------------------------
	local state = ai.state
	if alarmed and (state ~= "Attack" or Brain.armyValue(threats) > 0.25 * ownValue) then
		state = "Defend" -- a small raid does not recall a whole attack: the keep's arrows handle it
	elseif state == "Defend" then
		if #threats == 0 then
			state = "BuildUp"
		end
	elseif state == "BuildUp" then
		if ownValue >= math.max(d.attackValue, d.margin * foeValue) or (popCapped and ownValue > foeValue) then
			state = "Attack"
		end
	elseif state == "Attack" then
		if ownValue < T.retreatRatio * foeValue or ownValue < 0.35 * d.attackValue then
			state = "Regroup"
		end
	elseif now - ai.stateAt >= T.regroupTime then -- Regroup
		state = "BuildUp"
	end

	-- Siege is sticky: stepping back out through the arrows costs more than finishing or retreating.
	local siege = state == "Attack"
		and (ai.siege or ((ownValue >= d.siegeValue or popCapped) and ownValue >= d.margin * foeValue))
	-- Regroup -> BuildUp gives no new orders: the army keeps the formation it regrouped into.
	local changed = (state ~= ai.state and not (ai.state == "Regroup" and state == "BuildUp")) or siege ~= ai.siege
	if state ~= ai.state then
		ai.state, ai.stateAt = state, now
		if state == "Defend" or state == "Regroup" then
			ai.pressedUntil = now + T.pressTime
		end
	end
	ai.siege = siege
	if not siege then
		ai.best, ai.progressAt, ai.focusId = nil, now, nil -- breach tracking restarts with each siege
	end

	local objective = ai.plan.hold -- behind the stakes
	if state == "Defend" and threats[1] then
		objective = threats[1].pos
	elseif siege then
		objective = enemyStatuePos
	elseif state == "Attack" then
		local K = Game.Keep
		objective = enemyKeepPos + (home.keep - enemyKeepPos).Unit * (K.range + K.radius + T.stageMargin)
	elseif state == "BuildUp" and den and #field >= T.clearMin and ownValue >= T.clearRatio * denValue then
		objective = den.pos -- clear a den for its bounty and the rich vein; strays walk back after
	end

	-- Towers: man them when on the back foot, empty them to attack ----------------------------------
	for _, s in works do
		if s.typeId ~= "Tower" or not s.garrison then
			continue
		end
		if state == "Attack" then
			if #s.garrison > 0 then
				table.move(s.garrison, 1, #s.garrison, #field + 1, field) -- they join this tick's orders
				exec({ type = "Ungarrison", structureId = s.id })
			end
		elseif state == "Defend" or state == "Regroup" then
			local room = (s.sdef.capacity or 0) - #s.garrison - (pending[s.id] or 0)
			local group = {}
			for _, u in field do
				if #group >= room then
					break
				end
				if u.def.ranged and not (u.order and u.order.type == "Garrison") and (u.pos - s.pos).Magnitude <= T.defendRadius then
					table.insert(group, u.id)
				end
			end
			if #group > 0 then
				exec({ type = "Garrison", unitIds = group, structureId = s.id })
			end
		end
	end

	-- Keep: garrison and release ----------------------------------------------------------------
	local free = Game.Keep.capacity - #keep.garrison - (pending[keep.id] or 0)
	local function garrison(units: { Entity })
		local group = {}
		for _, u in units do
			if free <= 0 then
				break
			end
			if not u.garrisonedIn and not (u.order and u.order.type == "Garrison") then
				free -= 1
				table.insert(group, u.id)
			end
		end
		if #group > 0 then
			exec({ type = "Garrison", unitIds = group, structureId = keep.id })
		end
	end

	if alarmed and #near(threats, keep.pos, Game.Keep.range + Game.Keep.radius) > 0 then
		local archers: { Entity } = {} -- garrisoned archers add their arrows to the keep's volley
		for _, u in near(field, keep.pos, T.defendRadius) do
			if u.def.ranged then
				table.insert(archers, u)
			end
		end
		garrison(archers)
	end
	if state ~= "Attack" then
		local hurt: { Entity } = {}
		for _, u in field do
			if u.hp < T.hurt * u.maxHp and (state == "Regroup" or (u.pos - keep.pos).Magnitude <= T.defendRadius) then
				table.insert(hurt, u)
			end
		end
		garrison(hurt)
	end

	local raided: { Entity }, idle: { Entity }, goldM: { Entity }, manaM: { Entity } = {}, {}, {}, {}
	for _, m in miners do
		local o = m.order
		if m.garrisonedIn or (o and o.type == "Garrison") then
			continue
		end
		if #near(foes, m.pos, T.raidRadius) > 0 then
			table.insert(raided, m)
		elseif not o then
			table.insert(idle, m)
		elseif o.type == "Gather" then
			table.insert(o.resType == "Mana" and manaM or goldM, m)
		end
	end

	-- Nearest node to the keep with no enemy on it.
	local function safeNode(resType: string, rich: boolean?): Entity?
		local best, bestD
		for _, r in Sim.resources() do
			if r.resType == resType and r.amount > 0 and (not rich or r.rich) and #near(foes, r.pos, T.nodeSafe) == 0 and #near(wild, r.pos, T.wildSafe) == 0 then
				local dd = (r.pos - keep.pos).Magnitude
				if not bestD or dd < bestD then
					best, bestD = r, dd
				end
			end
		end
		return best
	end
	local goldNode = safeNode("Gold")

	if sustained(ai, "raid", #raided > 0, now) then
		local atHome = near(raided, keep.pos, T.homeRadius)
		garrison(atHome)
		local away = {}
		for _, m in raided do
			if not table.find(atHome, m) then
				table.insert(away, m.id)
			end
		end
		if #away > 0 then -- pull mid-map miners back to a home node, or just out of the fight
			if goldNode and (goldNode.pos - keep.pos).Magnitude <= T.homeRadius then
				exec({ type = "Gather", unitIds = away, resourceId = goldNode.id })
			else
				exec({ type = "Move", unitIds = away, position = home.rally })
			end
		end
	end

	-- homeRadius, not defendRadius: raiders at the nodes sit outside the latter and miners would flap in and out
	if #keep.garrison > 0 and #near(foes, keep.pos, T.homeRadius) == 0 then
		local allHealed = true
		for _, u in keep.garrison do
			if u.hp < T.healed * u.maxHp then
				allHealed = false
				break
			end
		end
		if allHealed then
			exec({ type = "Ungarrison", structureId = keep.id }) -- they are idle next tick and get re-tasked below
		end
	end

	-- Economy -----------------------------------------------------------------------------------
	if goldNode and #idle > 0 then
		exec({ type = "Gather", unitIds = ids(idle), resourceId = goldNode.id })
	end

	local wantMana = (ai.wantMana or ai.manaGoal > 0) and team.mana < math.max(T.manaReserve, ai.manaGoal) and math.max(1, #miners // 4) or 0
	if #manaM < wantMana and #goldM > 1 then
		local node = safeNode("Mana")
		if node then
			exec({ type = "Gather", unitIds = { (table.remove(goldM) :: Entity).id }, resourceId = node.id })
		end
	elseif #manaM > wantMana and goldNode then
		exec({ type = "Gather", unitIds = { manaM[1].id }, resourceId = goldNode.id })
	end

	local homeGold, atMid, homeMiner: Entity?, outpost: Entity? = 0, 0, nil, nil
	for _, r in near(Sim.resources(), keep.pos, T.homeRadius) do
		if r.resType == "Gold" then
			homeGold += r.amount
		end
	end
	for _, m in goldM do
		local r = Sim.entities[m.order.resource]
		if r and r.rich then
			atMid += 1
		else
			homeMiner = m
		end
	end
	for _, s in works do
		if s.typeId == "Outpost" then
			outpost = s
		end
	end
	local share = homeGold < T.homeLowGold and T.midShare.low or (state == "Attack" and T.midShare.controlled or 0)
	if outpost and outpost.built then
		share = math.max(share, T.midShare.outpost)
	end
	if homeMiner and atMid < math.floor(#goldM * share) then
		local node = safeNode("Gold", true)
		if node then
			exec({ type = "Gather", unitIds = { homeMiner.id }, resourceId = node.id }) -- one per tick
		end
	end

	-- Fortification -------------------------------------------------------------------------------
	-- Runs before training so its allowance is real, but the allowance is only a share of income:
	-- the rest always reaches the army. At most one order per tick, one hand-built site at a time.
	local F = d.fort
	local defShare = now < ai.pressedUntil and T.defSharePressed or T.defShare
	ai.defBudget = math.min(T.defCap, ai.defBudget + math.max(0, team.gold - ai.lastGold) * defShare)

	local function fortify()
		if now - ai.startAt < F.after or #threats > 0 then
			return
		end
		local function buildersFor(pos: Vector3): { number }
			local hands: { Entity } = {}
			for _, m in miners do
				if not m.garrisonedIn and (not m.order or m.order.type == "Gather") then
					table.insert(hands, m)
				end
			end
			table.sort(hands, function(a: Entity, b: Entity)
				local da, db = (a.pos - pos).Magnitude, (b.pos - pos).Magnitude
				return if da ~= db then da < db else a.id < b.id
			end)
			return ids(table.move(hands, 1, math.min(F.builders, #hands), 1, {}))
		end
		for _, s in works do
			if s.built == false and not s.selfBuild then
				if builders == 0 and #near(foes, s.pos, T.nodeSafe) == 0 then -- its builders died or were called away
					exec({ type = "Build", structureId = s.id, unitIds = buildersFor(s.pos) })
				end
				return
			end
		end
		local function at(pos: Vector3): Entity?
			for _, s in works do
				if (s.pos - pos).Magnitude < 1 then
					return s
				end
			end
			return nil
		end
		-- Returns true when the tick's one fortification step is used up (order given, or saving for it).
		local function place(key: string, cost: number, pos: Vector3, cmd: any): boolean
			if ai.dead[key] then
				return false
			end
			if ai.defBudget < cost or team.gold < cost or #near(foes, pos, T.nodeSafe) > 0 then
				return true
			end
			if cmd.type == "Build" then
				cmd.unitIds = buildersFor(pos)
			end
			local ok, why = exec(cmd)
			if ok then
				ai.defBudget -= cost
				ai.dead[key] = not F.rebuild or nil -- without rebuild every piece is placed once
			elseif why ~= "not enough resources" then
				ai.dead[key] = true -- e.g. "blocked": never retry that spot
			end
			return true
		end

		local S = Game.Structures
		if F.outpost and state == "Attack" and not outpost then -- the army holds the middle
			local pos = Vector3.new(-ai.forward * T.outpostBack, 0, 0)
			if #near(foes, pos, T.homeRadius / 2) == 0 and place("Outpost", S.Outpost.gold, pos, { type = "Build", structureType = "Outpost", position = pos }) then
				return
			end
		end
		local plan = ai.plan
		for i, pos in plan.stakes do
			if not at(pos) and place("S" .. i, S.Stakes.gold, pos, { type = "Build", structureType = "Stakes", position = pos }) then
				return
			end
		end
		local posts: { Entity? } = {}
		for i, pos in plan.posts do
			posts[i] = at(pos)
			if not posts[i] and place("P" .. i, S.Post.gold, pos, { type = "Build", structureType = "Post", position = pos }) then
				return
			end
		end
		for i = 1, #plan.posts - 1 do
			local a, b = posts[i], posts[i + 1]
			local walled = false
			for _, w in a and b and a.links or {} do
				walled = walled or w.posts[1] == b or w.posts[2] == b
			end
			if a and b and not walled then
				local cost = math.ceil((a.pos - b.pos).Magnitude * (S.Wall.goldPerStud or 0))
				if place("W" .. i, cost, (a.pos + b.pos) / 2, { type = "Build", structureType = "Wall", fromId = a.id, toId = b.id }) then
					return
				end
			end
		end
		for _, i in plan.towers do
			local p = posts[i]
			if p and p.built and p.sdef.upgradeTo and place("T" .. i, S[p.sdef.upgradeTo].gold, p.pos, { type = "Upgrade", structureId = p.id }) then
				return
			end
		end
	end
	fortify()

	-- Keep tier --------------------------------------------------------------------------------------
	local nextTier = Game.KeepTiers[team.tier + 1]
	ai.saving = false
	ai.manaGoal = 0
	if nextTier and not team.upgrade and state ~= "Defend" and #threats == 0
		and (team.pop >= team.popCap - T.tierPopGap or now - ai.startAt >= T.tierAfter[team.tier]) then
		ai.manaGoal = nextTier.mana -- miners go to mana until it is there
		if team.gold >= nextTier.gold + T.tierReserve and team.mana >= nextTier.mana then
			exec({ type = "Upgrade", structureId = keep.id })
		else
			ai.saving = true
		end
	end

	-- Castle upgrades: the cheapest next tier whose building is free, bought only from surplus gold (never while
	-- saving for a keep tier or with enemies at the gates). Soldier upgrades need an army, Mason's ones a line.
	if not ai.saving and #threats == 0 then
		local best: Upgrades.UpgradeDef?, bestTier: Upgrades.Tier? = nil, nil
		for _, id in Upgrades.Order do
			local def = Upgrades.Defs[id]
			local tier = (team.upgrades[id] or 0) + 1
			local t = def.tiers[tier]
			local useful = if def.building == "MasonYard" then #works >= 3 else #army >= 3
			if t and useful and not team.research[def.building] and team.tier >= t.keepTier and team.mana >= t.mana
				and team.gold >= t.gold + T.upgradeReserve and (not bestTier or t.gold < bestTier.gold) then
				best, bestTier = def, t
			end
		end
		if best then
			exec({ type = "BuyUpgrade", upgradeId = best.id })
		end
	end

	-- Barracks: a second infantry queue near the front, built once from surplus gold (never while saving or under attack).
	local barracksSite: Entity? = nil
	for _, s in works do
		if s.typeId == "Barracks" then
			barracksSite = s
		end
	end
	local function buildHands(pos: Vector3): { number }
		local hands: { Entity } = {}
		for _, m in miners do
			if not m.garrisonedIn and (not m.order or m.order.type == "Gather") then
				table.insert(hands, m)
			end
		end
		table.sort(hands, function(a: Entity, b: Entity)
			return (a.pos - pos).Magnitude < (b.pos - pos).Magnitude
		end)
		return ids(table.move(hands, 1, math.min(2, #hands), 1, {}))
	end
	if barracksSite and barracksSite.built == false and builders == 0 and #threats == 0 then -- its builders died or were called away
		exec({ type = "Build", structureId = barracksSite.id, unitIds = buildHands(barracksSite.pos) })
	elseif not barracksSite and not ai.saving and #threats == 0 and ai.barracksTries < 4 and now - ai.startAt >= T.barracksAfter
		and team.gold >= Game.Structures.Barracks.gold + T.barracksReserve then
		ai.barracksTries += 1
		-- beside the lane, a little in front of the keep; the other side when that spot is taken
		local pos = Vector3.new(home.rally.X, 0, if ai.barracksTries % 2 == 1 then 20 else -20)
		exec({ type = "Build", structureType = "Barracks", position = pos, unitIds = buildHands(pos) })
	end

	-- Training ----------------------------------------------------------------------------------
	local minerCount = #miners
	local planned: { { def: Units.UnitDef } } = {} -- the army plus the queue: queued units count towards the mix
	for _, u in army do
		table.insert(planned, u)
	end
	for _, q in team.queue do
		local def = Units.Defs[q.typeId]
		if def.role == "Miner" then
			minerCount += 1
		else
			table.insert(planned, { def = def })
		end
	end
	local minerTarget = math.min(d.maxMiners, Game.Start.miners + 1 + math.floor((now - ai.startAt) / d.minerEvery))
	local urgent = state == "Defend"
	local enemyShares = Brain.roleShares(foes)
	-- Only roles the Keep tier unlocks; healers are added by ratio below instead of by matchup.
	local stateFolder = ReplicatedStorage:FindFirstChild("MatchState")
	local teamFolder = stateFolder and stateFolder:FindFirstChild("Team" .. ai.teamId)
	local keepTier: number = teamFolder and teamFolder:GetAttribute("KeepTier") :: number? or 1
	local base: { [string]: number } = {}
	local function unlocked(def: Units.UnitDef): boolean -- keep tier and, for Giants, the castle upgrade
		return (def.tier or 1) <= keepTier and (not def.requires or (team.upgrades[def.requires] or 0) > 0)
	end
	for role, weight in T.base :: { [string]: number } do
		local def = ai.byRole[role] and Units.Defs[ai.byRole[role]]
		if def and unlocked(def) then
			base[role] = weight
		end
	end
	local healerDef = ai.byRole.Healer and Units.Defs[ai.byRole.Healer]
	local healers = 0
	for _, u in planned do
		healers += if u.def.heal then 1 else 0
	end
	for _ = 1, Game.MaxQueue do
		if ai.saving and not urgent then
			break -- saving for the keep tier
		end
		if #team.queue + #team.queue2 >= (team.gold > T.richGold and Game.MaxQueue or 2) then
			break
		end
		local typeId
		local wantHealer = healerDef and (healerDef.tier or 1) <= keepTier and not urgent
			and healers < math.min(T.maxHealers, (#planned - healers) // T.fightersPerHealer)
		if minerCount < minerTarget and not urgent then
			typeId = ai.byRole.Miner
		elseif wantHealer and healerDef.mana <= team.mana then
			typeId = ai.byRole.Healer
		else
			if wantHealer then
				ai.wantMana = true
			end
			local ownShares = Brain.roleShares(planned)
			local wanted = Brain.pickRole(base, Units.Counters, enemyShares, ownShares, d.counter)
			if wanted and Units.Defs[ai.byRole[wanted]].mana > 0 then
				ai.wantMana = true -- miners are sent to mana from the next tick
			end
			-- Train the best role mana allows now; when defending, the best one affordable at all.
			local allowed = {}
			for role, weight in base do
				local def = ai.byRole[role] and Units.Defs[ai.byRole[role]]
				if def and def.mana <= team.mana and (not urgent or def.gold <= team.gold) then
					allowed[role] = weight
				end
			end
			local role = Brain.pickRole(allowed, Units.Counters, enemyShares, ownShares, d.counter)
			typeId = role and ai.byRole[role]
		end
		-- A failed Train (gold, pop) ends the loop: the AI saves up for what it wants.
		if not typeId or not exec({ type = "Train", unitType = typeId }) then
			break
		end
		if typeId == ai.byRole.Miner then
			minerCount += 1
		else
			healers += if typeId == ai.byRole.Healer then 1 else 0
			table.insert(planned, { def = Units.Defs[typeId :: string] })
		end
	end

	-- Army orders -------------------------------------------------------------------------------
	if state == "Regroup" then
		if changed then
			local group = {}
			for _, u in field do
				if not (u.order and u.order.type == "Garrison") then
					table.insert(group, u.id)
				end
			end
			-- Formation walks like Move (ignores enemies: a clean retreat), then holds a line behind the stakes.
			exec({ type = "Formation", unitIds = group, position = ai.plan.hold })
		end
		return
	end
	local group = {}
	for _, u in field do
		local o = u.order
		local stray = not o and u.state ~= "Attack" and (u.pos - objective).Magnitude > T.strayRadius
		if (changed or stray) and not (o and o.type == "Garrison") then
			table.insert(group, u.id)
		end
	end
	if #group > 0 and (changed or state ~= "Attack" or #group >= T.wave) then
		exec({ type = "AttackMove", unitIds = group, position = objective })
	end

	-- Breach: the enemy Statue stays the goal, but a siege stuck at a wall focuses the weakest piece in its way.
	local front = siege and near(field, enemyStatuePos, T.homeRadius) or {}
	if #front == 0 then
		return
	end
	local centre = Vector3.zero
	for _, u in front do
		centre += u.pos / #front
	end
	local toKeep = (centre - enemyStatuePos).Magnitude
	if not ai.best or toKeep < ai.best - 4 then
		ai.best, ai.progressAt = toKeep, now
	end
	if ai.focusId and not Sim.entities[ai.focusId] then
		ai.focusId, ai.progressAt = nil, now - T.stall + 6 -- broken: 6 s to walk through before the next target
	end
	if ai.focusId or now - ai.progressAt < T.stall then
		return
	end
	-- Candidates: blocking pieces near the army, plus the posts of those walls (a post takes its
	-- walls down with it). Only what is about as close as the closest counts, since anything
	-- farther stands behind another barrier; among those, the one with the least health.
	local cands: { { s: Entity, d: number } }, minD = {}, math.huge
	local function add(s: any)
		local dd = reach(centre, s)
		if dd <= T.breachRadius then
			table.insert(cands, { s = s, d = dd })
			minD = math.min(minD, dd)
		end
	end
	for _, s in barriers do
		add(s)
		for _, p in s.posts or {} do
			add(p)
		end
	end
	local target
	for _, c in cands do
		if c.d <= minD + 3 and (not target or c.s.hp < target.hp or (c.s.hp == target.hp and c.s.id < target.id)) then
			target = c.s
		end
	end
	if target then
		ai.focusId = target.id
		exec({ type = "Attack", unitIds = ids(near(front, centre, T.breachRadius + 10)), targetId = target.id })
	end
end

function OpponentAI.start(Sim: SimApi, teamId: number, difficulty: string?): () -> ()
	local d = OpponentAI.Difficulty[difficulty or "Normal"] or OpponentAI.Difficulty.Normal
	local home = Game.Teams[teamId]
	local byRole: { [string]: string } = {}
	for _, typeId in Units.Roster[home.faction] do
		byRole[Units.Defs[typeId].role] = typeId
	end
	local forward = math.sign(Game.Teams[Sim.enemyTeam(teamId)].keep.X - home.keep.X)
	local line = table.clone(T.line)
	line.stakeSpan, line.postSpan, line.towers = d.fort.stakeSpan, d.fort.postSpan, d.fort.towers
	line.halfWidth, line.halfLength = Game.Map.halfWidth, Game.Map.halfLength
	local now = os.clock()
	local ai: AI = {
		Sim = Sim, teamId = teamId, d = d, byRole = byRole,
		state = "BuildUp", stateAt = now, startAt = now,
		siege = false, wantMana = false, since = {}, alive = true,
		forward = forward, plan = Brain.planLine(home.rally, forward, line) :: Plan,
		dead = {}, -- [plan slot key] = true: never (re)build that piece
		defBudget = 0, lastGold = Sim.teams[teamId].gold, pressedUntil = 0, saving = false, manaGoal = 0,
		progressAt = now, best = nil :: number?, focusId = nil :: number?, barracksTries = 0,
	}
	if d.incomeMult ~= 1 and Sim.setIncomeMult then
		Sim.setIncomeMult(teamId, d.incomeMult)
	end

	local warned: { [string]: boolean } = {}
	task.spawn(function()
		while ai.alive and Sim.running do
			local ok, err = pcall(tick, ai)
			if not ok and not warned[tostring(err)] then
				warned[tostring(err)] = true
				warn(`[OpponentAI team {teamId}] {err}`)
			end
			ai.lastGold = Sim.teams[teamId].gold -- only the AI spends this team's gold: the rise until next tick is income
			task.wait(d.interval)
		end
	end)

	return function()
		ai.alive = false
	end
end

return OpponentAI
