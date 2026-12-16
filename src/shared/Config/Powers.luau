--!strict
-- Overseer powers: ground-targeted, paid in mana, long cooldowns. Pure data: both factions share the
-- mechanics and only the names differ. radius = studs; delay / duration / cooldown = seconds.
-- Mana comes from crystal nodes carried home by miners, so the first cast takes a few trips.

export type Def = {
	hotkey: string, -- KeyCode name
	mana: number,
	cooldown: number,
	radius: number,
	names: { [string]: string }, -- by faction
	delay: number?, -- Strike: warning time before the hit
	damage: number?,
	structureMult: number?,
	duration: number?, -- Rally: buff length; Mend: heal spread over this long
	damageMult: number?,
	speedMult: number?,
	heal: number?,
}

local Powers = {}

Powers.Order = { "Strike", "Rally", "Mend" } :: { string } -- bar order

Powers.Defs = {
	-- Heavy damage in a small circle after a visible warning, so the target can step out of it.
	Strike = { hotkey = "Q", mana = 75, cooldown = 35, radius = 6, delay = 0.6, damage = 150, structureMult = 0.4,
		names = { Oathbound = "Stormcall", Gravemark = "Bone Hail" } },
	-- Allies inside hit harder and move faster for a while.
	Rally = { hotkey = "E", mana = 60, cooldown = 40, radius = 12, duration = 10, damageMult = 1.3, speedMult = 1.2,
		names = { Oathbound = "War Banner", Gravemark = "Dread Banner" } },
	-- Allies inside regain health over a few seconds.
	Mend = { hotkey = "T", mana = 50, cooldown = 30, radius = 10, heal = 60, duration = 4,
		names = { Oathbound = "Mending Light", Gravemark = "Grave Tithe" } },
} :: { [string]: Def }

return Powers
