-- Unit stats. Pure data: add a unit by adding an entry. Numbers are playtest starting points.
-- speed = studs/s, range/aggro = studs, cooldown/trainTime/mineTime = seconds.

local Units = {}

Units.Defs = {
	-- The Oathbound
	Delver = { name = "Delver", faction = "Oathbound", role = "Miner", bay = "MineOffice", hotkey = 1,
		gold = 150, mana = 0, pop = 1, hp = 100, damage = 0, range = 2, cooldown = 1, speed = 9, aggro = 0,
		trainTime = 6, carry = 50, mineTime = 3 },
	Bladesworn = { name = "Bladesworn", faction = "Oathbound", role = "Sword", bay = "Barracks", hotkey = 2,
		gold = 125, mana = 0, pop = 1, hp = 120, damage = 15, range = 2.5, cooldown = 1, speed = 11, aggro = 22,
		trainTime = 5 },
	Longbow = { name = "Longbow", faction = "Oathbound", role = "Archer", bay = "Range", hotkey = 3,
		gold = 300, mana = 0, pop = 1, hp = 80, damage = 12, range = 34, cooldown = 1.4, speed = 9, aggro = 36,
		trainTime = 8, ranged = true },
	Bulwark = { name = "Bulwark", faction = "Oathbound", role = "Spear", bay = "Barracks", hotkey = 4,
		gold = 450, mana = 50, pop = 2, hp = 350, damage = 20, range = 4, cooldown = 1.3, speed = 7.5, aggro = 22,
		trainTime = 10 },

	-- The Gravemark
	Thrall = { name = "Thrall", faction = "Gravemark", role = "Miner", bay = "MineOffice", hotkey = 1,
		gold = 125, mana = 0, pop = 1, hp = 80, damage = 0, range = 2, cooldown = 1, speed = 9, aggro = 0,
		trainTime = 5, carry = 50, mineTime = 2.7 },
	Reaver = { name = "Reaver", faction = "Gravemark", role = "Sword", bay = "Barracks", hotkey = 2,
		gold = 100, mana = 0, pop = 1, hp = 90, damage = 14, range = 2.5, cooldown = 0.9, speed = 12, aggro = 22,
		trainTime = 4 },
	Bonebow = { name = "Bonebow", faction = "Gravemark", role = "Archer", bay = "Range", hotkey = 3,
		gold = 275, mana = 0, pop = 1, hp = 70, damage = 11, range = 30, cooldown = 1.3, speed = 9, aggro = 32,
		trainTime = 8, ranged = true },
	Dreadguard = { name = "Dreadguard", faction = "Gravemark", role = "Spear", bay = "Barracks", hotkey = 4,
		gold = 450, mana = 50, pop = 2, hp = 320, damage = 24, range = 4, cooldown = 1.3, speed = 7.5, aggro = 22,
		trainTime = 10 },
}

-- Train-button order per faction.
Units.Roster = {
	Oathbound = { "Delver", "Bladesworn", "Longbow", "Bulwark" },
	Gravemark = { "Thrall", "Reaver", "Bonebow", "Dreadguard" },
}

-- Damage multiplier: Counters[attackerRole][targetRole]. Missing = 1.
Units.Counters = {
	Sword = { Archer = 1.5, Miner = 1.5 },
	Spear = { Sword = 1.5 },
	Archer = { Spear = 0.5 },
}

function Units.archerOf(faction: string)
	for _, id in Units.Roster[faction] do
		if Units.Defs[id].role == "Archer" then
			return Units.Defs[id]
		end
	end
	return nil
end

return Units
