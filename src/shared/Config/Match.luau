--!strict
-- The one object that describes a match. The menu builds it, the server validates it (Match.validate) and Sim/AI read it.
-- Sim has no reset, so one server = one match; "play again" / back to menu teleports to a fresh server (docs/MATCH_FLOW.md).

local Match = {}

Match.Modes = { "Skirmish", "TwoVsTwo", "Campaign", "Ranked", "Custom" }
Match.Maps = { "Heart" } -- more maps arrive with P1.3 (Config/Maps)
Match.Difficulties = { "Easy", "Medium", "Hard", "Insane" }
Match.AIDifficulty = { Easy = "Easy", Medium = "Normal", Hard = "Hard", Insane = "Brutal" } :: { [string]: string } -- OpponentAI keys

export type Loadout = { units: { string }, buildings: { string }, powers: { string }, passives: { string } }
export type Config = {
	mode: string,
	map: string,
	difficulty: string, -- the AI's
	stageId: string?, -- campaign only
	fog: boolean,
	startGold: number?,
	loadout: Loadout?, -- nil = everything available (current behaviour)
}

function Match.default(): Config
	return { mode = "Skirmish", map = "Heart", difficulty = "Medium", fog = true }
end

local function listOf(v: any, max: number): { string }?
	if type(v) ~= "table" or #v > max then
		return nil
	end
	for _, s in v do
		if type(s) ~= "string" or #s > 32 then
			return nil
		end
	end
	return v
end

-- Clamps untrusted client input into a Config (never errors; unknown values fall back to the defaults).
function Match.validate(raw: any): Config
	local c = Match.default()
	if type(raw) ~= "table" then
		return c
	end
	if table.find(Match.Modes, raw.mode) then
		c.mode = raw.mode
	end
	if table.find(Match.Maps, raw.map) then
		c.map = raw.map
	end
	if table.find(Match.Difficulties, raw.difficulty) then
		c.difficulty = raw.difficulty
	end
	if type(raw.stageId) == "string" and #raw.stageId <= 32 then
		c.stageId = raw.stageId -- the server checks it against the slot (Config/Campaign) before using it
	end
	if type(raw.fog) == "boolean" then
		c.fog = raw.fog
	end
	if type(raw.startGold) == "number" then
		c.startGold = math.clamp(math.floor(raw.startGold), 0, 5000)
	end
	local l = raw.loadout
	if type(l) == "table" then
		local units, buildings, powers, passives = listOf(l.units, 12), listOf(l.buildings, 12), listOf(l.powers, 8), listOf(l.passives, 8)
		if units and buildings and powers and passives then
			c.loadout = { units = units, buildings = buildings, powers = powers, passives = passives }
		end
	end
	return c
end

return Match
