--!strict
-- Unit stats. Pure data: add a unit by adding an entry. Numbers are playtest starting points.
-- speed = studs/s, range/aggro = studs, cooldown/trainTime/mineTime = seconds.
-- tier = Keep tier needed to train it (default 1; MatchState.TeamN.KeepTier).

export type UnitDef = {
	name: string, faction: string, role: string, gold: number, mana: number, pop: number, hp: number,
	damage: number, range: number, cooldown: number, speed: number, aggro: number,
	bay: string?, hotkey: number?, trainTime: number?, tier: number?, carry: number?, mineTime: number?,
	ranged: boolean?, bolt: string?, splash: number?, blind: number?, curse: number?, curseTime: number?,
	heal: number?, chain: number?, chainRange: number?, drain: boolean?,
	bounty: number?, structureMult: number?, scale: number?,
}

local Units = {}

Units.Defs = {
	-- The Oathbound
	Delver = { name = "Delver", faction = "Oathbound", role = "Miner", bay = "MineOffice", hotkey = 1,
		gold = 150, mana = 0, pop = 1, hp = 100, damage = 0, range = 2, cooldown = 1, speed = 7.6, aggro = 0,
		trainTime = 6, carry = 50, mineTime = 3 },
	Bladesworn = { name = "Bladesworn", faction = "Oathbound", role = "Sword", bay = "Barracks", hotkey = 2,
		gold = 125, mana = 0, pop = 1, hp = 120, damage = 15, range = 2.5, cooldown = 1, speed = 9.3, aggro = 22,
		trainTime = 5 },
	Longbow = { name = "Longbow", faction = "Oathbound", role = "Archer", bay = "Range", hotkey = 3,
		gold = 300, mana = 0, pop = 1, hp = 80, damage = 12, range = 34, cooldown = 1.4, speed = 7.6, aggro = 36,
		trainTime = 8, ranged = true },
	Bulwark = { name = "Bulwark", faction = "Oathbound", role = "Spear", bay = "Barracks", hotkey = 4,
		gold = 450, mana = 50, pop = 2, hp = 350, damage = 20, range = 4, cooldown = 1.3, speed = 6.4, aggro = 22,
		trainTime = 10, tier = 2 },
	-- Shrine casters. Mage: bolt = projectile kind, splash = burst radius (enemies only), blind = s the
	-- struck lose before their next swing, curse = damage taken x this for curseTime s.
	-- Healer: heal per cast on the most hurt ally in range; chain = extra jumps within chainRange
	-- (each 0.7x the last); drain = only casts while draining `damage` from an enemy in range.
	Lumen = { name = "Lumen", faction = "Oathbound", role = "Mage", bay = "Shrine", hotkey = 5, tier = 2,
		gold = 350, mana = 150, pop = 2, hp = 110, damage = 18, range = 26, cooldown = 2.4, speed = 6.8, aggro = 30,
		trainTime = 12, bolt = "Bolt", splash = 4, blind = 0.8 },
	Mender = { name = "Mender", faction = "Oathbound", role = "Healer", bay = "Shrine", hotkey = 6, tier = 2,
		gold = 250, mana = 125, pop = 2, hp = 90, damage = 0, range = 18, cooldown = 2, speed = 7.2, aggro = 30,
		trainTime = 10, heal = 12, chain = 2, chainRange = 8 },

	-- The Gravemark
	Thrall = { name = "Thrall", faction = "Gravemark", role = "Miner", bay = "MineOffice", hotkey = 1,
		gold = 125, mana = 0, pop = 1, hp = 80, damage = 0, range = 2, cooldown = 1, speed = 7.6, aggro = 0,
		trainTime = 5, carry = 50, mineTime = 2.7 },
	Reaver = { name = "Reaver", faction = "Gravemark", role = "Sword", bay = "Barracks", hotkey = 2,
		gold = 100, mana = 0, pop = 1, hp = 90, damage = 14, range = 2.5, cooldown = 0.9, speed = 10.2, aggro = 22,
		trainTime = 4 },
	Bonebow = { name = "Bonebow", faction = "Gravemark", role = "Archer", bay = "Range", hotkey = 3,
		gold = 275, mana = 0, pop = 1, hp = 70, damage = 11, range = 30, cooldown = 1.3, speed = 7.6, aggro = 32,
		trainTime = 8, ranged = true },
	Dreadguard = { name = "Dreadguard", faction = "Gravemark", role = "Spear", bay = "Barracks", hotkey = 4,
		gold = 450, mana = 50, pop = 2, hp = 320, damage = 24, range = 4, cooldown = 1.3, speed = 6.4, aggro = 22,
		trainTime = 10, tier = 2 },
	Hexer = { name = "Hexer", faction = "Gravemark", role = "Mage", bay = "Shrine", hotkey = 5, tier = 2,
		gold = 325, mana = 150, pop = 2, hp = 100, damage = 15, range = 26, cooldown = 2.2, speed = 6.8, aggro = 30,
		trainTime = 12, bolt = "Hex", splash = 4, curse = 1.2, curseTime = 5 },
	Leech = { name = "Leech", faction = "Gravemark", role = "Healer", bay = "Shrine", hotkey = 6, tier = 2,
		gold = 225, mana = 125, pop = 2, hp = 90, damage = 8, range = 18, cooldown = 2, speed = 7.2, aggro = 30,
		trainTime = 10, heal = 18, drain = true },

	-- The Wildkin: neutral camp guards (Config.Game.Wildkin), never trained. gold = what one is worth
	-- (AI threat maths); bounty = gold paid once to the team that kills it.
	Gnasher = { name = "Gnasher", faction = "Wildkin", role = "Sword",
		gold = 100, mana = 0, pop = 0, hp = 85, damage = 7, range = 2.2, cooldown = 0.8, speed = 11, aggro = 14,
		bounty = 25 },
	Thornslinger = { name = "Thornslinger", faction = "Wildkin", role = "Archer",
		gold = 120, mana = 0, pop = 0, hp = 65, damage = 7, range = 16, cooldown = 1.4, speed = 7.6, aggro = 16,
		ranged = true, bounty = 30 },
	OldTusk = { name = "Old Tusk", faction = "Wildkin", role = "Giant",
		gold = 450, mana = 0, pop = 0, hp = 600, damage = 20, range = 3.2, cooldown = 1.6, speed = 6.8, aggro = 14,
		bounty = 120, structureMult = 3, scale = 1.5 }, -- hits structures hard; scale = body size (root part + rig)
} :: { [string]: UnitDef }

-- Train-button order per faction.
Units.Roster = {
	Oathbound = { "Delver", "Bladesworn", "Longbow", "Bulwark", "Lumen", "Mender" },
	Gravemark = { "Thrall", "Reaver", "Bonebow", "Dreadguard", "Hexer", "Leech" },
} :: { [string]: { string } }

-- Damage multiplier: Counters[attackerRole][targetRole]. Missing = 1.
Units.Counters = {
	Sword = { Archer = 1.5, Miner = 1.5, Mage = 1.5, Healer = 1.5 },
	Spear = { Sword = 1.5 },
	Archer = { Spear = 0.5, Mage = 1.25 },
	Mage = { Spear = 1.5 },
} :: { [string]: { [string]: number } }

function Units.archerOf(faction: string): UnitDef?
	for _, id in Units.Roster[faction] do
		if Units.Defs[id].role == "Archer" then
			return Units.Defs[id]
		end
	end
	return nil
end

return Units
