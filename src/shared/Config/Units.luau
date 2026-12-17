--!strict
-- Unit stats. Pure data: add a unit by adding an entry. Numbers are playtest starting points.
-- speed = studs/s, range/aggro = studs, cooldown/trainTime/mineTime = seconds.
-- tier = Keep tier needed to train it (default 1; MatchState.TeamN.KeepTier).

-- A unit's always-on trait, shown in its tooltip (Descriptions). id/name/text are the display; the
-- optional fields are the server effect (src/server/Sim.luau), numbers as multipliers unless noted.
export type Passive = {
	id: string, name: string, text: string,
	carry: number?, -- x load per mining trip
	holdRange: number?, -- x attack range while holding ground
	stillTaken: number?, -- x damage taken while not walking
	rangedTaken: number?, -- x damage taken from ranged units
	reflect: number?, -- share of a melee hit's damage dealt back to the attacker
	woundedBonus: number?, -- x damage against targets below half health
	speed: number?, -- x walking speed
	blindMult: number?, -- x the time a mage's blind lasts
	curseTimeMult: number?, -- x the time a mage's curse lasts
	siphon: number?, -- share of drained damage the healer heals itself
	pulse: number?, pulseEvery: number?, pulseRadius: number?, -- HP healed to every ally in radius, each `pulseEvery` s
}

export type UnitDef = {
	name: string, faction: string, role: string, gold: number, mana: number, pop: number, hp: number,
	damage: number, range: number, cooldown: number, speed: number, aggro: number,
	bay: string?, hotkey: number?, trainTime: number?, tier: number?, carry: number?, mineTime: number?,
	ranged: boolean?, bolt: string?, splash: number?, blind: number?, curse: number?, curseTime: number?,
	heal: number?, chain: number?, chainRange: number?, drain: boolean?,
	bounty: number?, structureMult: number?, scale: number?,
	passive: Passive,
}

local Units = {}

local P: { [string]: Passive } = {
	DeepPockets = { id = "DeepPockets", name = "Deep Pockets", carry = 1.1, text = "Carries 10% more crystal on every trip." },
	GraveHaul = { id = "GraveHaul", name = "Grave Haul", carry = 1.1, text = "Carries 10% more crystal on every trip." },
	Oathkeeper = { id = "Oathkeeper", name = "Oathkeeper", woundedBonus = 1.2, text = "Deals 20% more damage to enemies below half health." },
	SteadyAim = { id = "SteadyAim", name = "Steady Aim", holdRange = 1.1, text = "Shoots 10% farther while holding ground." },
	ShieldWall = { id = "ShieldWall", name = "Shield Wall", stillTaken = 0.8, text = "Takes 20% less damage while standing still." },
	Radiance = { id = "Radiance", name = "Radiance", blindMult = 1.3, text = "Its blinding flash lasts 30% longer." },
	Mending = { id = "Mending", name = "Mending Aura", pulse = 4, pulseEvery = 5, pulseRadius = 10,
		text = "Every 5 s a soft pulse heals every ally within 10 studs for 4 HP." },
	Bloodrush = { id = "Bloodrush", name = "Bloodrush", speed = 1.1, text = "Runs 10% faster." },
	DeadEye = { id = "DeadEye", name = "Dead Eye", holdRange = 1.1, text = "Shoots 10% farther while holding ground." },
	BoneArmour = { id = "BoneArmour", name = "Bone Armour", reflect = 0.15, text = "Reflects 15% of melee damage back at the attacker." },
	Withering = { id = "Withering", name = "Withering", curseTimeMult = 1.25, text = "Its curse lasts 25% longer." },
	Siphon = { id = "Siphon", name = "Siphon", siphon = 0.5, text = "Heals itself for half of what it drains." },
	Frenzy = { id = "Frenzy", name = "Frenzy", speed = 1.1, text = "Runs 10% faster." },
	Brambles = { id = "Brambles", name = "Brambles", reflect = 0.1, text = "Reflects 10% of melee damage back at the attacker." },
	ThickHide = { id = "ThickHide", name = "Thick Hide", rangedTaken = 0.8, text = "Takes 20% less damage from arrows and other ranged attacks." },
}

Units.Defs = {
	-- The Oathbound
	Delver = { name = "Delver", faction = "Oathbound", role = "Miner", bay = "MineOffice", hotkey = 1,
		gold = 150, mana = 0, pop = 1, hp = 100, damage = 0, range = 2, cooldown = 1, speed = 6.1, aggro = 0,
		trainTime = 6, carry = 50, mineTime = 3, passive = P.DeepPockets },
	Bladesworn = { name = "Bladesworn", faction = "Oathbound", role = "Sword", bay = "Barracks", hotkey = 2,
		gold = 125, mana = 0, pop = 1, hp = 120, damage = 15, range = 2.5, cooldown = 1, speed = 7.4, aggro = 22,
		trainTime = 5, passive = P.Oathkeeper },
	Longbow = { name = "Longbow", faction = "Oathbound", role = "Archer", bay = "Range", hotkey = 3,
		gold = 300, mana = 0, pop = 1, hp = 80, damage = 12, range = 34, cooldown = 1.4, speed = 6.1, aggro = 36,
		trainTime = 8, ranged = true, passive = P.SteadyAim },
	Bulwark = { name = "Bulwark", faction = "Oathbound", role = "Spear", bay = "Barracks", hotkey = 4,
		gold = 450, mana = 50, pop = 2, hp = 350, damage = 20, range = 4, cooldown = 1.3, speed = 5.1, aggro = 22,
		trainTime = 10, tier = 2, passive = P.ShieldWall },
	-- Shrine casters. Mage: bolt = projectile kind, splash = burst radius (enemies only), blind = s the
	-- struck lose before their next swing, curse = damage taken x this for curseTime s.
	-- Healer: heal per cast on the most hurt ally in range; chain = extra jumps within chainRange
	-- (each 0.7x the last); drain = only casts while draining `damage` from an enemy in range.
	Lumen = { name = "Lumen", faction = "Oathbound", role = "Mage", bay = "Shrine", hotkey = 5, tier = 2,
		gold = 350, mana = 150, pop = 2, hp = 110, damage = 18, range = 26, cooldown = 2.4, speed = 5.4, aggro = 30,
		trainTime = 12, bolt = "Bolt", splash = 4, blind = 0.8, passive = P.Radiance },
	Mender = { name = "Mender", faction = "Oathbound", role = "Healer", bay = "Shrine", hotkey = 6, tier = 2,
		gold = 250, mana = 125, pop = 2, hp = 90, damage = 0, range = 18, cooldown = 2, speed = 5.8, aggro = 30,
		trainTime = 10, heal = 12, chain = 2, chainRange = 8, passive = P.Mending },

	-- The Gravemark
	Thrall = { name = "Thrall", faction = "Gravemark", role = "Miner", bay = "MineOffice", hotkey = 1,
		gold = 125, mana = 0, pop = 1, hp = 80, damage = 0, range = 2, cooldown = 1, speed = 6.1, aggro = 0,
		trainTime = 5, carry = 50, mineTime = 2.7, passive = P.GraveHaul },
	Reaver = { name = "Reaver", faction = "Gravemark", role = "Sword", bay = "Barracks", hotkey = 2,
		gold = 100, mana = 0, pop = 1, hp = 90, damage = 14, range = 2.5, cooldown = 0.9, speed = 8.2, aggro = 22,
		trainTime = 4, passive = P.Bloodrush },
	Bonebow = { name = "Bonebow", faction = "Gravemark", role = "Archer", bay = "Range", hotkey = 3,
		gold = 275, mana = 0, pop = 1, hp = 70, damage = 11, range = 30, cooldown = 1.3, speed = 6.1, aggro = 32,
		trainTime = 8, ranged = true, passive = P.DeadEye },
	Dreadguard = { name = "Dreadguard", faction = "Gravemark", role = "Spear", bay = "Barracks", hotkey = 4,
		gold = 450, mana = 50, pop = 2, hp = 320, damage = 24, range = 4, cooldown = 1.3, speed = 5.1, aggro = 22,
		trainTime = 10, tier = 2, passive = P.BoneArmour },
	Hexer = { name = "Hexer", faction = "Gravemark", role = "Mage", bay = "Shrine", hotkey = 5, tier = 2,
		gold = 325, mana = 150, pop = 2, hp = 100, damage = 15, range = 26, cooldown = 2.2, speed = 5.4, aggro = 30,
		trainTime = 12, bolt = "Hex", splash = 4, curse = 1.2, curseTime = 5, passive = P.Withering },
	Leech = { name = "Leech", faction = "Gravemark", role = "Healer", bay = "Shrine", hotkey = 6, tier = 2,
		gold = 225, mana = 125, pop = 2, hp = 90, damage = 8, range = 18, cooldown = 2, speed = 5.8, aggro = 30,
		trainTime = 10, heal = 18, drain = true, passive = P.Siphon },

	-- The Wildkin: neutral camp guards (Config.Game.Wildkin), never trained. gold = what one is worth
	-- (AI threat maths); bounty = gold paid once to the team that kills it.
	Gnasher = { name = "Gnasher", faction = "Wildkin", role = "Sword",
		gold = 100, mana = 0, pop = 0, hp = 85, damage = 7, range = 2.2, cooldown = 0.8, speed = 8.8, aggro = 14,
		bounty = 25, passive = P.Frenzy },
	Thornslinger = { name = "Thornslinger", faction = "Wildkin", role = "Archer",
		gold = 120, mana = 0, pop = 0, hp = 65, damage = 7, range = 16, cooldown = 1.4, speed = 6.1, aggro = 16,
		ranged = true, bounty = 30, passive = P.Brambles },
	OldTusk = { name = "Old Tusk", faction = "Wildkin", role = "Giant",
		gold = 450, mana = 0, pop = 0, hp = 600, damage = 20, range = 3.2, cooldown = 1.6, speed = 5.4, aggro = 14,
		bounty = 120, structureMult = 3, scale = 1.5, passive = P.ThickHide }, -- hits structures hard; scale = body size (root part + rig)
} :: { [string]: UnitDef }

-- One knob for walking pace: every speed above is multiplied by this (rounded to 0.1 for the unit cards).
local SPEED_SCALE = 0.87
for _, def in Units.Defs do
	def.speed = math.round(def.speed * SPEED_SCALE * 10) / 10
end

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
