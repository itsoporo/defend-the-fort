-- Computer opponent. Strategy only: reads Sim state and acts through Sim.execute with the same
-- commands a player has. Unit micro is the Sim's job. Contract: docs/CONTRACTS.md "Server API".
-- States: BuildUp -> Attack (stage outside keep arrow range, then siege) -> Regroup -> BuildUp;
-- Defend overrides while enemies are near the own keep.
-- The army is driven with group AttackMove/Move instead of the Stance command, because Stance
-- empties the keep (healing units, garrisoned archers) and sends reinforcements in one by one.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Game = require(Shared.Config.Game)
local Units = require(Shared.Config.Units)
local Brain = require(script.Parent.Brain)

local OpponentAI = {}

-- interval: seconds between decisions. minerEvery: seconds per extra miner, up to maxMiners.
-- attackValue: army value (gold + mana cost, scaled by health) needed to leave home.
-- siegeValue: value needed to walk into the enemy keep's arrows. margin: needed lead over the
-- enemy army in the field. reaction: seconds a threat must last before the AI responds.
-- counter: 0..1, how much the enemy's mix steers what is trained.
OpponentAI.Difficulty = {
	Easy = { interval = 2.5, maxMiners = 4, minerEvery = 60, attackValue = 1400, siegeValue = 2600, margin = 1.6, reaction = 4, counter = 0.2, incomeMult = 1 },
	Normal = { interval = 1.5, maxMiners = 6, minerEvery = 40, attackValue = 1200, siegeValue = 2200, margin = 1.3, reaction = 2, counter = 0.6, incomeMult = 1 },
	Hard = { interval = 1, maxMiners = 8, minerEvery = 30, attackValue = 1100, siegeValue = 2000, margin = 1.15, reaction = 0.8, counter = 0.9, incomeMult = 1 },
	-- incomeMult is the ONLY cheat and is NOT APPLIED unless Sim exposes Sim.setIncomeMult(teamId, mult).
	Brutal = { interval = 0.5, maxMiners = 9, minerEvery = 22, attackValue = 1000, siegeValue = 1900, margin = 1.1, reaction = 0, counter = 1, incomeMult = 1.25 },
}

local T = {
	base = { Sword = 1, Archer = 0.9, Spear = 0.8 }, -- composition weights with no enemy in sight
	defendRadius = 60, -- enemies this close to the own keep trigger Defend
	homeRadius = 100, -- "home" nodes and miners: within this of the own keep
	raidRadius = 25, -- an enemy this close to a miner is a raid
	nodeSafe = 40, -- a node with an enemy this close is not used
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
	-- Share of gold miners sent mid. `controlled` (army is out attacking) is 0 because with the
	-- current Config numbers a mid trip earns ~2.6 gold/s against ~4.8 at home; raise it if that changes.
	midShare = { low = 0.6, controlled = 0 },
}

local function near(units: { any }, pos: Vector3, radius: number): { any }
	local out = {}
	for _, u in units do
		if (u.pos - pos).Magnitude <= radius then
			table.insert(out, u)
		end
	end
	return out
end

local function ids(units: { any }): { number }
	local out = {}
	for i, u in units do
		out[i] = u.id
	end
	return out
end

-- True once `active` has held for the difficulty's reaction delay.
local function sustained(ai: any, key: string, active: boolean, now: number): boolean
	if not active then
		ai.since[key] = nil
		return false
	end
	ai.since[key] = ai.since[key] or now
	return now - ai.since[key] >= ai.d.reaction
end

local function tick(ai: any)
	local Sim, teamId, d = ai.Sim, ai.teamId, ai.d
	local team = Sim.teams[teamId]
	local keep = Sim.entities[team.keepId]
	if not keep then
		return
	end
	local now = os.clock()
	local home = team.def
	local enemyKeepPos = Game.Teams[Sim.enemyTeam(teamId)].keep
	local function exec(cmd: any): boolean
		return (Sim.execute(teamId, cmd))
	end

	-- Read the world --------------------------------------------------------------------------
	local miners, army, field, foes = {}, {}, {}, {}
	local pendingGarrison = 0
	for _, u in Sim.unitsOf(teamId) do
		if u.order and u.order.type == "Garrison" then
			pendingGarrison += 1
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
	for _, u in Sim.unitsOf(Sim.enemyTeam(teamId)) do
		if not u.garrisonedIn and u.def.role ~= "Miner" then -- garrisoned enemies are not visible
			table.insert(foes, u)
		end
	end
	local threats = near(foes, keep.pos, T.defendRadius)
	local ownValue, foeValue = Brain.armyValue(army), Brain.armyValue(foes)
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
	local changed = state ~= ai.state or siege ~= ai.siege
	if state ~= ai.state then
		ai.state, ai.stateAt = state, now
	end
	ai.siege = siege

	local objective = home.rally
	if state == "Defend" and threats[1] then
		objective = threats[1].pos
	elseif siege then
		objective = enemyKeepPos
	elseif state == "Attack" then
		local K = Game.Keep
		objective = enemyKeepPos + (home.keep - enemyKeepPos).Unit * (K.range + K.radius + T.stageMargin)
	end

	-- Keep: garrison and release ----------------------------------------------------------------
	local free = Game.Keep.capacity - #keep.garrison - pendingGarrison
	local function garrison(units: { any })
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
		local archers = {} -- garrisoned archers add their arrows to the keep's volley
		for _, u in near(field, keep.pos, T.defendRadius) do
			if u.def.ranged then
				table.insert(archers, u)
			end
		end
		garrison(archers)
	end
	if state ~= "Attack" then
		local hurt = {}
		for _, u in field do
			if u.hp < T.hurt * u.maxHp and (state == "Regroup" or (u.pos - keep.pos).Magnitude <= T.defendRadius) then
				table.insert(hurt, u)
			end
		end
		garrison(hurt)
	end

	local raided, idle, goldM, manaM = {}, {}, {}, {}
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
	local function safeNode(resType: string, rich: boolean?): any
		local best, bestD
		for _, r in Sim.resources() do
			if r.resType == resType and r.amount > 0 and (not rich or r.rich) and #near(foes, r.pos, T.nodeSafe) == 0 then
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

	local wantMana = ai.wantMana and team.mana < T.manaReserve and math.max(1, #miners // 4) or 0
	if #manaM < wantMana and #goldM > 1 then
		local node = safeNode("Mana")
		if node then
			exec({ type = "Gather", unitIds = { table.remove(goldM).id }, resourceId = node.id })
		end
	elseif #manaM > wantMana and goldNode then
		exec({ type = "Gather", unitIds = { manaM[1].id }, resourceId = goldNode.id })
	end

	local homeGold, atMid, homeMiner = 0, 0, nil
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
	local share = homeGold < T.homeLowGold and T.midShare.low or (state == "Attack" and T.midShare.controlled or 0)
	if homeMiner and atMid < math.floor(#goldM * share) then
		local node = safeNode("Gold", true)
		if node then
			exec({ type = "Gather", unitIds = { homeMiner.id }, resourceId = node.id }) -- one per tick
		end
	end

	-- Training ----------------------------------------------------------------------------------
	local minerCount = #miners
	local planned = table.clone(army) -- queued units count towards the mix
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
	for _ = 1, Game.MaxQueue do
		if #team.queue >= (team.gold > T.richGold and Game.MaxQueue or 2) then
			break
		end
		local typeId
		if minerCount < minerTarget and not urgent then
			typeId = ai.byRole.Miner
		else
			local ownShares = Brain.roleShares(planned)
			local wanted = Brain.pickRole(T.base, Units.Counters, enemyShares, ownShares, d.counter)
			if wanted and Units.Defs[ai.byRole[wanted]].mana > 0 then
				ai.wantMana = true -- miners are sent to mana from the next tick
			end
			-- Train the best role mana allows now; when defending, the best one affordable at all.
			local allowed = {}
			for role, weight in T.base do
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
			table.insert(planned, { def = Units.Defs[typeId] })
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
			exec({ type = "Move", unitIds = group, position = home.rally }) -- Move ignores enemies: a clean retreat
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
end

function OpponentAI.start(Sim: any, teamId: number, difficulty: string?): () -> ()
	local d = OpponentAI.Difficulty[difficulty or "Normal"] or OpponentAI.Difficulty.Normal
	local byRole = {}
	for _, typeId in Units.Roster[Game.Teams[teamId].faction] do
		byRole[Units.Defs[typeId].role] = typeId
	end
	local ai = {
		Sim = Sim, teamId = teamId, d = d, byRole = byRole,
		state = "BuildUp", stateAt = os.clock(), startAt = os.clock(),
		siege = false, wantMana = false, since = {}, alive = true,
	}
	if d.incomeMult ~= 1 and Sim.setIncomeMult then -- requested hook; without it Brutal plays fair
		Sim.setIncomeMult(teamId, d.incomeMult)
	end

	local warned = {}
	task.spawn(function()
		while ai.alive and Sim.running do
			local ok, err = pcall(tick, ai)
			if not ok and not warned[err] then
				warned[err] = true
				warn(`[OpponentAI team {teamId}] {err}`)
			end
			task.wait(d.interval)
		end
	end)

	return function()
		ai.alive = false
	end
end

return OpponentAI
