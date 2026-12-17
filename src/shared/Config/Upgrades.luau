--!strict
-- Castle upgrades: the four yard buildings beside each keep (Game.Yard) research tiers that buff the whole
-- team. Pure data: add an upgrade by adding an entry to Defs (and its id to Order). Server rules:
-- src/server/Sim.luau (BuyUpgrade / CancelUpgrade), contract: docs/CONTRACTS.md "Castle upgrades".
--
-- kind says what the tier's `value` means (Sim reads the highest tier researched, 1 when none):
--   meleeDamage  x damage of Sword and Spear units      archerDamage  x damage of Archers, tower and keep arrows
--   archerRange  x reach of Archers, tower and keep      unitHp        x max HP of every army unit (not miners)
--   damageTaken  x damage taken by every army unit       hp (+ target) x max HP of that structure type
--   unlock       trains the units whose def has `requires` = this id (Giant's Rite)
--   wallTier     x max HP of walls AND the wall material (tier 0 Timber, 1 Reinforced, 2 Stone: Upgrades.WallSkins)
-- keepTier = Keep tier needed to start the tier (MatchState.TeamN.KeepTier).

export type Tier = { gold: number, mana: number, time: number, keepTier: number, value: number }
export type UpgradeDef = {
	id: string, name: string, building: string, kind: string, target: string?, icon: string,
	text: string, -- one line for the tooltip; each tier adds its own "+X%" line (Upgrades.tierText)
	tiers: { Tier },
}
export type Skin = { name: string, material: string, color: Color3, texture: string? }

local Upgrades = {}

-- Yard buildings (TypeId of the entity in Workspace.Structures; prefabs Assets.Models.Structures.<TypeId><team>).
Upgrades.Buildings = {
	Forge = { name = "Forge", text = "Smiths hammer your Sword and Spear units' blades." },
	Fletcher = { name = "Fletcher", text = "Bowyers keep your archers and arrow slits deadly." },
	Armory = { name = "Armory", text = "Plate and padding for every soldier you train." },
	MasonYard = { name = "Mason's Yard", text = "Stonecutters toughen your defence line, wall by wall." },
} :: { [string]: { name: string, text: string } }
Upgrades.BuildingOrder = { "Forge", "Fletcher", "Armory", "MasonYard" }

local TIME_SCALE = 1.5 -- V3 pacing: every research takes longer
local function tiers(rows: { { number } }): { Tier } -- { gold, mana, time, keepTier, value }
	local out = {}
	for i, r in rows do
		out[i] = { gold = r[1], mana = r[2], time = r[3] * TIME_SCALE, keepTier = r[4], value = r[5] }
	end
	return out
end

-- Costs scale ~x2 per tier; tier III needs the Bastion (keep tier 2).
local HP_COST = { { 100, 0, 20, 1, 1.25 }, { 200, 0, 35, 1, 1.5 }, { 350, 50, 50, 2, 1.85 } }

Upgrades.Defs = {
	MeleeDamage = { id = "MeleeDamage", name = "Sharper Blades", building = "Forge", kind = "meleeDamage", icon = "upgrade_MeleeDamage",
		text = "Sword and Spear units hit harder.",
		tiers = tiers({ { 150, 0, 25, 1, 1.10 }, { 300, 0, 40, 1, 1.20 }, { 500, 100, 60, 2, 1.35 } }) },
	ArcherDamage = { id = "ArcherDamage", name = "Barbed Arrows", building = "Fletcher", kind = "archerDamage", icon = "upgrade_ArcherDamage",
		text = "Archers, watchtowers and the keep's arrows deal more damage.",
		tiers = tiers({ { 150, 0, 25, 1, 1.10 }, { 300, 0, 40, 1, 1.20 }, { 500, 100, 60, 2, 1.35 } }) },
	ArcherRange = { id = "ArcherRange", name = "Longer Bows", building = "Fletcher", kind = "archerRange", icon = "upgrade_ArcherRange",
		text = "Archers, watchtowers and the keep shoot farther.",
		tiers = tiers({ { 120, 0, 25, 1, 1.08 }, { 250, 0, 40, 1, 1.16 }, { 450, 75, 60, 2, 1.25 } }) },
	UnitHp = { id = "UnitHp", name = "Tempered Mail", building = "Armory", kind = "unitHp", icon = "upgrade_UnitHp",
		text = "Every army unit has more health, now and when trained.",
		tiers = tiers({ { 150, 0, 25, 1, 1.10 }, { 300, 0, 40, 1, 1.20 }, { 500, 100, 60, 2, 1.35 } }) },
	Armor = { id = "Armor", name = "Plate Armor", building = "Armory", kind = "damageTaken", icon = "upgrade_Armor",
		text = "Every army unit takes less damage.",
		tiers = tiers({ { 175, 0, 30, 1, 0.94 }, { 325, 0, 45, 1, 0.87 }, { 550, 100, 65, 2, 0.78 } }) },
	-- unlock: value is unused; it lets the team train every unit with `requires = id` (the Giants, Config.Units).
	GiantsRite = { id = "GiantsRite", name = "Giant's Rite", building = "Armory", kind = "unlock", icon = "upgrade_GiantsRite",
		text = "Unlocks the Giant at your keep: a towering brute that smashes everything around its target and wrecks structures.",
		tiers = tiers({ { 800, 300, 60, 3, 1 } }) },
	StakesHp = { id = "StakesHp", name = "Iron-tipped Stakes", building = "MasonYard", kind = "hp", target = "Stakes", icon = "upgrade_StakesHp",
		text = "Spike Barricades have more health.", tiers = tiers(HP_COST) },
	PostHp = { id = "PostHp", name = "Braced Posts", building = "MasonYard", kind = "hp", target = "Post", icon = "upgrade_PostHp",
		text = "Timber Posts have more health.", tiers = tiers(HP_COST) },
	WallHp = { id = "WallHp", name = "Thicker Palisade", building = "MasonYard", kind = "hp", target = "Wall", icon = "upgrade_WallHp",
		text = "Walls have more health per stud.", tiers = tiers(HP_COST) },
	TowerHp = { id = "TowerHp", name = "Stout Watchtowers", building = "MasonYard", kind = "hp", target = "Tower", icon = "upgrade_TowerHp",
		text = "Watchtowers have more health.", tiers = tiers(HP_COST) },
	OutpostHp = { id = "OutpostHp", name = "Fortified Outposts", building = "MasonYard", kind = "hp", target = "Outpost", icon = "upgrade_OutpostHp",
		text = "Outposts have more health.", tiers = tiers(HP_COST) },
	WallTier = { id = "WallTier", name = "Wall Material", building = "MasonYard", kind = "wallTier", target = "Wall", icon = "upgrade_WallTier",
		text = "Timber walls become iron-bound, then solid stone. New and standing walls change at once.",
		tiers = tiers({ { 200, 0, 40, 1, 1.4 }, { 450, 100, 60, 2, 2.0 } }) },
} :: { [string]: UpgradeDef }

-- Display order (also the order the HUD lists them under their building).
Upgrades.Order = { "MeleeDamage", "ArcherDamage", "ArcherRange", "UnitHp", "Armor", "GiantsRite", "StakesHp", "PostHp", "WallHp", "TowerHp", "OutpostHp", "WallTier" }

-- Wall look by material tier (index = tier + 1: 1 = Timber, as the prefab ships). Tier 0 is left untouched. The
-- prefab's mesh carries a baked wood texture (MeshPart.TextureID), which would hide Material and Color, so a tier
-- above 0 swaps it for `texture` (a rbxassetid, e.g. a stone atlas for the same UVs) or clears it: then the plain
-- mesh shows `material` tinted `color`.
Upgrades.WallSkins = {
	{ name = "Timber", material = "WoodPlanks", color = Color3.fromRGB(122, 92, 62) },
	{ name = "Reinforced", material = "CorrodedMetal", color = Color3.fromRGB(116, 98, 84) },
	{ name = "Stone", material = "Cobblestone", color = Color3.fromRGB(150, 148, 140) },
} :: { Skin }

-- Upgrade ids of one yard building, in display order.
function Upgrades.of(building: string): { string }
	local out = {}
	for _, id in Upgrades.Order do
		if Upgrades.Defs[id].building == building then
			table.insert(out, id)
		end
	end
	return out
end

-- One line saying what a tier does, from its value (so tooltips never go stale).
function Upgrades.tierText(def: UpgradeDef, tier: number): string
	local t = def.tiers[tier]
	if not t then
		return ""
	end
	local pct = math.round((t.value - 1) * 100)
	local k = def.kind
	if k == "damageTaken" then
		return `{math.round((1 - t.value) * 100)}% less damage taken`
	elseif k == "archerRange" then
		return `+{pct}% range`
	elseif k == "unlock" then
		return "Unlocks the Giant"
	elseif k == "wallTier" then
		return `{Upgrades.WallSkins[tier + 1].name} walls, +{pct}% wall health`
	elseif k == "hp" or k == "unitHp" then
		return `+{pct}% health`
	end
	return `+{pct}% damage`
end

-- Highest tier researched for `kind` (and `target`), as the multiplier the sim applies; 1 when none.
-- have = { [upgradeId] = tier }.
function Upgrades.value(have: { [string]: number }, kind: string, target: string?): number
	local best = 1
	for id, tier in have do
		local def = Upgrades.Defs[id]
		if def and def.kind == kind and def.target == target and tier > 0 then
			best = def.tiers[tier].value
		end
	end
	return best
end

return Upgrades
