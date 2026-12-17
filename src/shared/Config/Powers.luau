--!strict
-- Overseer powers: ground-targeted, paid in mana, long cooldowns. Pure data: both factions share the
-- mechanics and only the names differ. radius = studs (Strike: the storm's reach); delay / interval /
-- duration / cooldown = seconds.
-- Mana comes from crystal nodes carried home by miners, so the first cast takes a few trips.

export type Def = {
	hotkey: string, -- KeyCode name
	mana: number,
	cooldown: number,
	radius: number, -- Strike: how far from the storm a bolt can pick a target
	names: { [string]: string }, -- by faction
	delay: number?, -- Strike: warning time before the storm starts
	interval: number?, -- Strike: seconds between bolts
	damage: number?, -- Strike: per bolt
	followRange: number?, -- Strike: the storm drifts toward enemy units within this
	followSpeed: number?, -- Strike: studs per second
	structureMult: number?,
	duration: number?, -- Strike: storm lifetime; Rally: buff length; Mend: heal spread over this long
	damageMult: number?,
	speedMult: number?,
	heal: number?,
}

local Powers = {}

Powers.Order = { "Strike", "Rally", "Mend" } :: { string } -- bar order

Powers.Defs = {
	-- A storm that follows enemy units and strikes them one at a time: ~150 over its life (10 bolts of
	-- 15), deadly to a lone unit, weak against a blob.
	Strike = { hotkey = "Q", mana = 75, cooldown = 35, radius = 14, delay = 0.5, duration = 7, interval = 0.7, damage = 15,
		followRange = 30, followSpeed = 5, structureMult = 0.4,
		names = { Oathbound = "Stormcall", Gravemark = "Bone Hail" } },
	-- Allies inside hit harder and move faster for a while.
	Rally = { hotkey = "E", mana = 60, cooldown = 40, radius = 12, duration = 10, damageMult = 1.3, speedMult = 1.2,
		names = { Oathbound = "War Banner", Gravemark = "Dread Banner" } },
	-- Allies inside regain health over a few seconds.
	Mend = { hotkey = "T", mana = 50, cooldown = 30, radius = 10, heal = 60, duration = 4,
		names = { Oathbound = "Mending Light", Gravemark = "Grave Tithe" } },
} :: { [string]: Def }

return Powers
