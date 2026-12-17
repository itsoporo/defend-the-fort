--!strict
-- Shape of a player's saved data (ProfileStore, src/server/Data/Profiles). Slots are keyed "1".."3" as strings
-- (ProfileStore cannot save numeric tables with gaps). Bump `version` and add a step to Save.migrate for any change.

local Save = {}

Save.Version = 1
Save.MaxSlots = 3
Save.Difficulties = { "Easy", "Medium", "Hard", "Insane" }
Save.StartUnits = { "Delver", "Bladesworn" } -- campaign starts with a miner and a swordsman (Oathbound ids; Gravemark mirrors by role)

export type Slot = {
	difficulty: string,
	stage: number, -- highest campaign stage unlocked (1 = first)
	done: { [string]: { best: number } }, -- stageId -> best clear time in seconds
	units: { string }, -- unlocked unit ids (a list: ordered)
	skillPoints: number,
	skills: { [string]: number }, -- "<unitId>.<node>" -> rank
	playTime: number, -- seconds
	created: number,
}

export type Data = {
	version: number,
	activeSlot: number, -- 0 = none picked yet
	slots: { [string]: Slot },
	settings: { music: number, sfx: number },
	ranked: { rating: number, games: number },
}

Save.Template = {
	version = Save.Version,
	activeSlot = 0,
	slots = {},
	settings = { music = 0.6, sfx = 0.8 },
	ranked = { rating = 1000, games = 0 },
}

function Save.newSlot(difficulty: string): Slot
	return {
		difficulty = difficulty,
		stage = 1,
		done = {},
		units = table.clone(Save.StartUnits),
		skillPoints = 0,
		skills = {},
		playTime = 0,
		created = os.time(),
	}
end

-- Brings data written by an older version up to Save.Version (called after ProfileStore's Reconcile).
function Save.migrate(data: Data)
	-- no older versions yet; future steps go here: if data.version < 2 then ... data.version = 2 end
	data.version = Save.Version
end

return Save
