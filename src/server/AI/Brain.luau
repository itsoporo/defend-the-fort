--!strict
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

-- Defence line across the lane (lane runs along X, the line along Z), `lineDist` in front of the
-- rally point. forward = +1 / -1: the X direction of the enemy.
-- o = { lineDist, stakeAhead, stakeSpacing, stakeSpan, postSpan, towers, maxGap, halfWidth, halfLength }
-- (spans are half-widths, clamped to the lane; postSpan 0 = no posts).
-- Returns stakes (centre first, then outwards), posts (in Z order, neighbours at most maxGap apart:
-- wall them pairwise), towers (indices into posts to upgrade) and hold (where the army lines up).
function Brain.planLine(rally: Vector3, forward: number, o: any)
	local edge = o.halfWidth - 1 -- a post this close to the edge leaves no way round its wall
	local function at(ahead: number, z: number): Vector3
		return Vector3.new(math.clamp(rally.X + forward * ahead, -o.halfLength, o.halfLength), 0, z)
	end
	local plan: { stakes: { Vector3 }, posts: { Vector3 }, towers: { number }, hold: Vector3 } = { stakes = {}, posts = {}, towers = {}, hold = at(o.lineDist - 8, rally.Z) }

	local stakeSpan = math.min(o.stakeSpan, edge)
	for k = 0, math.floor(stakeSpan / o.stakeSpacing) do
		table.insert(plan.stakes, at(o.lineDist + o.stakeAhead, k * o.stakeSpacing))
		if k > 0 then
			table.insert(plan.stakes, at(o.lineDist + o.stakeAhead, -k * o.stakeSpacing))
		end
	end

	local postSpan = math.min(o.postSpan, edge)
	if postSpan > 0 then
		local n = math.max(1, math.ceil(2 * postSpan / o.maxGap))
		for i = 0, n do
			table.insert(plan.posts, at(o.lineDist, -postSpan + i * 2 * postSpan / n))
		end
		local m = #plan.posts
		if o.towers == 1 then
			plan.towers = { math.ceil(m / 2) }
		elseif o.towers >= 2 then
			plan.towers = { m // 3 + 1, m - m // 3 }
		end
	end
	return plan
end

function Brain.selfTest()
	local o = { lineDist = 24, stakeAhead = 6, stakeSpacing = 6.2, maxGap = 24, halfWidth = 60, halfLength = 230 }
	for _, case in { { 20, 0, 0, 0 }, { 30, 12, 1, 2 }, { 999, 999, 2, 6 } } do -- stakeSpan, postSpan, towers, posts expected
		for _, forward in { 1, -1 } do
			o.stakeSpan, o.postSpan, o.towers = case[1], case[2], case[3]
			local rally = Vector3.new(-168 * forward, 0, 0)
			local plan = Brain.planLine(rally, forward, o)
			assert(#plan.posts == case[4] and #plan.towers == case[3], "planLine counts")
			assert(#plan.stakes >= 3, "planLine stakes")
			for _, list in { plan.stakes, plan.posts, { plan.hold } } do
				for _, p in list do
					assert(math.abs(p.X) <= o.halfLength and math.abs(p.Z) <= o.halfWidth and p.Y == 0, "planLine inside the map")
					assert((p.X - rally.X) * forward > 0, "planLine in front of the rally point")
				end
			end
			for i = 2, #plan.posts do
				local gap = (plan.posts[i] - plan.posts[i - 1]).Magnitude
				assert(gap >= 14 and gap <= o.maxGap and gap < 28, "planLine post gap") -- 28 = Wall maxLength
			end
			for i, a in plan.stakes do
				for j = i + 1, #plan.stakes do
					assert((a - plan.stakes[j]).Magnitude >= 6, "planLine stakes overlap") -- 2 x Stakes radius
				end
				for _, p in plan.posts do
					assert((a - p).Magnitude >= 4.2, "planLine stake on a post") -- Stakes + Post radius
				end
			end
			for _, i in plan.towers do
				assert(plan.posts[i], "planLine tower index")
			end
			if case[3] == 2 then
				assert(plan.towers[1] ~= plan.towers[2], "planLine distinct towers")
				assert(plan.posts[1].Z == -59 and plan.posts[#plan.posts].Z == 59, "planLine full width")
			end
		end
	end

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
