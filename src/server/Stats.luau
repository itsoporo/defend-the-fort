--!strict
-- Match statistics for the results graph page: one sample of every team every INTERVAL seconds of sim time.
-- Sim calls sample() from its step and export() when the match ends (MatchEnd event, see docs/CONTRACTS.md).

local Stats = {}

Stats.INTERVAL = 5
local MAX_SAMPLES = 720 -- one hour; a longer match stops recording rather than growing without bound

export type Series = { gold: { number }, pop: { number }, army: { number }, structures: { number } }
local times: { number } = {}
local series: { [number]: Series } = {}
local nextAt = 0

-- `sim` is the Sim module (passed in so Stats has no dependency on it).
function Stats.sample(sim: any, force: boolean?)
	if (sim.time < nextAt and not force) or #times >= MAX_SAMPLES then
		return
	end
	nextAt = sim.time + Stats.INTERVAL
	table.insert(times, math.floor(sim.time))
	local army, structures = { 0, 0 }, { 0, 0 }
	for _, e in sim.entities do
		if e.team == 1 or e.team == 2 then
			if e.kind == "Unit" and e.typeId ~= "Miner" then
				army[e.team] += 1
			elseif e.kind == "Structure" then
				structures[e.team] += 1
			end
		end
	end
	for teamId, team in sim.teams do
		local s = series[teamId]
		if not s then
			s = { gold = {}, pop = {}, army = {}, structures = {} }
			series[teamId] = s
		end
		table.insert(s.gold, math.floor(team.gold))
		table.insert(s.pop, team.pop)
		table.insert(s.army, army[teamId] or 0)
		table.insert(s.structures, structures[teamId] or 0)
	end
end

function Stats.export(): { times: { number }, teams: { [number]: Series } }
	return { times = times, teams = series }
end

return Stats
