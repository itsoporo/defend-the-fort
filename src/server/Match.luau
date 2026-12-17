--!strict
-- Starts the (single) match of this server from a Config.Match config; the AI difficulty and start gold come from it.
-- Later: the menu's StartMatch request arrives here (via TeleportData in a live server, directly in Studio).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MatchConfig = require(ReplicatedStorage.Shared.Config.Match)
local MapBuilder = require(script.Parent.MapBuilder)
local Sim = require(script.Parent.Sim)

local Match = {}
Match.config = MatchConfig.default() :: MatchConfig.Config
Match.started = false

function Match.start(raw: any?): MatchConfig.Config
	assert(not Match.started, "Sim has no reset: one match per server")
	Match.started = true
	Match.config = MatchConfig.validate(raw)
	Sim.start(MapBuilder.build())
	ReplicatedStorage:WaitForChild("MatchState"):SetAttribute("Fog", Match.config.fog) -- read by client Controllers/Fog
	if Match.config.startGold then
		for _, team in Sim.teams do
			team.gold = Match.config.startGold
		end
	end
	return Match.config
end

-- Runs cb(winnerTeamId) once when the match ends (the player is the starter, team 1).
function Match.onFinish(cb: (number) -> ())
	table.insert(Sim.finishListeners, cb)
end

-- OpponentAI difficulty key for the current config.
function Match.aiDifficulty(): string
	return MatchConfig.AIDifficulty[Match.config.difficulty] or "Normal"
end

return Match
