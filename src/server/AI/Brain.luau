-- Pure decision helpers for OpponentAI: no services, no Sim access. Brain.selfTest() checks them.

local Brain = {}

function Brain.unitValue(def: any): number
	return def.gold + def.mana
end

-- Fighting value of a group: cost scaled by remaining health. Miners count for nothing.
function Brain.armyValue(units: { any }): number
	local v = 0
	for _, u in units do
		if u.def.role ~= "Miner" then
			v += Brain.unitValue(u.def) * u.hp / u.maxHp
		end
	end
	return v
end

-- Share of army cost per role, summing to 1 (empty table for no army).
function Brain.roleShares(units: { any }): { [string]: number }
	local shares: { [string]: number } = {}
	local total = 0
	for _, u in units do
		local role = u.def.role
		if role ~= "Miner" then
			local v = Brain.unitValue(u.def)
			shares[role] = (shares[role] or 0) + v
			total += v
		end
	end
	for role, v in shares do
		shares[role] = v / total
	end
	return shares
end

-- Role to train next. base = { [role] = weight } (only roles that may be picked),
-- counters = Config.Units.Counters, skill 0..1 = how much the enemy mix matters.
-- A role scores for the bonus damage it deals and, at half weight, the damage it avoids;
-- the share already owned is subtracted so the army stays mixed.
function Brain.pickRole(base: { [string]: number }, counters: any, enemyShares: { [string]: number }, ownShares: { [string]: number }, skill: number): string?
	local best, bestScore
	for role, weight in base do
		local matchup = 0
		for enemyRole, share in enemyShares do
			local deal = counters[role] and counters[role][enemyRole] or 1
			local take = counters[enemyRole] and counters[enemyRole][role] or 1
			matchup += share * (deal - 1 + 0.5 * (1 - take))
		end
		local score = weight * (1 + skill * matchup) - 0.3 * (ownShares[role] or 0)
		if not bestScore or score > bestScore then
			best, bestScore = role, score
		end
	end
	return best
end

function Brain.selfTest()
	local counters = { Sword = { Archer = 1.5, Miner = 1.5 }, Spear = { Sword = 1.5 }, Archer = { Spear = 0.5 } }
	local base = { Sword = 1, Archer = 0.9, Spear = 0.8 }
	local sword = { role = "Sword", gold = 100, mana = 0 }
	local spear = { role = "Spear", gold = 450, mana = 50 }
	local miner = { role = "Miner", gold = 150, mana = 0 }
	local units = {
		{ def = sword, hp = 50, maxHp = 100 },
		{ def = spear, hp = 10, maxHp = 10 },
		{ def = miner, hp = 10, maxHp = 10 },
	}
	assert(Brain.armyValue(units) == 550, "armyValue")
	assert(Brain.armyValue({}) == 0, "armyValue empty")
	local shares = Brain.roleShares(units)
	assert(math.abs(shares.Sword - 100 / 600) < 1e-6 and shares.Miner == nil, "roleShares")
	assert(next(Brain.roleShares({})) == nil, "roleShares empty")

	assert(Brain.pickRole(base, counters, { Sword = 1 }, {}, 1) == "Spear", "spears vs swords")
	assert(Brain.pickRole(base, counters, { Archer = 1 }, {}, 1) == "Sword", "swords vs archers")
	assert(Brain.pickRole(base, counters, { Spear = 1 }, {}, 1) ~= "Archer", "no archers vs spears")
	assert(Brain.pickRole(base, counters, { Sword = 1 }, {}, 0) == "Sword", "skill 0 ignores the enemy")
	assert(Brain.pickRole(base, counters, {}, { Sword = 1 }, 1) == "Archer", "mixes when mono")
	assert(Brain.pickRole({ Sword = 1 }, counters, { Sword = 1 }, {}, 1) == "Sword", "restricted base")
	assert(Brain.pickRole({}, counters, {}, {}, 1) == nil, "empty base")
	return true
end

return Brain
