--!strict
-- Tooltip and controls copy for the HUD. Pure data plus two formatters that read stats from Config,
-- so numbers never go stale. Each entry is { title, text }; text may use "\n" for lines. Entries may
-- also carry what the tooltip draws around the text: icon (manifest key), role line, price.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = require(ReplicatedStorage.Shared.Config.Game)
local Defs = require(script.Parent.Defs)

local Descriptions = {}

export type Entry = { title: string, text: string, icon: string?, role: string?, gold: number?, mana: number?, per: string? }

-- What a role is for, in one line. New units pick this up from their role.
local ROLE_TEXT = {
	Miner = "Mines crystal nodes and carries each load home. Raises structures. Cannot fight.",
	Sword = "Fast line infantry. Runs down archers and miners before they can get away.",
	Archer = "Shoots from far off. Fragile up close; adds arrows to the keep's volleys when garrisoned.",
	Spear = "Slow, heavily armoured shield line. Soaks arrows and breaks swordsmen.",
	Mage = "Shrine caster. Its bolts burst where they land, hurting every enemy close together.",
	Healer = "Shrine caster. Never fights: mends the most hurt ally in reach and keeps behind the line.",
}
local ROLE_TITLE = { Miner = "Worker", Sword = "Infantry", Archer = "Ranged", Spear = "Shield line", Mage = "Caster", Healer = "Healer" }
local ROLE_PLURAL = { Miner = "miners", Sword = "swordsmen", Archer = "archers", Spear = "spearmen", Mage = "mages", Healer = "healers" }

-- Each unit's own twist, one line. Numbers come from Config.Units.
local TWIST: { [string]: (def: any) -> string } = {
	Lumen = function(def)
		return `Blinding light: everyone the burst strikes loses {def.blind} s before their next blow.`
	end,
	Mender = function(def)
		return `Chain heal: jumps to {def.chain} more hurt allies within {def.chainRange} studs, weaker each jump.`
	end,
	Hexer = function(def)
		return `Hex: everyone the burst strikes takes {math.round((def.curse - 1) * 100)}% more damage for {def.curseTime} s.`
	end,
	Leech = function(def)
		return `Drains {def.damage} from an enemy in reach to heal an ally. Without a victim it cannot heal.`
	end,
}

-- One entry per passive id (Config.Units passive): the unit tooltip lists it, the HUD may also show it alone.
Descriptions.Passives = {} :: { [string]: Entry }
for _, def in Defs.Units do
	Descriptions.Passives[def.passive.id] = { title = def.passive.name, text = def.passive.text, role = "Passive" }
end

local function plural(roles: { string }): string
	local names = {}
	for _, role in roles do
		table.insert(names, ROLE_PLURAL[role] or role)
	end
	return table.concat(names, " and ")
end

-- Reads Config.Units.Counters both ways: what this role hits hard or weakly, and what hits it hard or weakly.
local function matchups(role: string): string?
	local strong, weak, fears, shrugs = {}, {}, {}, {}
	for target, mult in Defs.Counters[role] or {} do
		table.insert(if mult > 1 then strong else weak, target)
	end
	for attacker, targets in Defs.Counters do
		local mult = targets[role]
		if mult then
			table.insert(if mult > 1 then fears else shrugs, attacker)
		end
	end
	local parts = {}
	local groups: { { label: string, roles: { string } } } = {
		{ label = "Strong against", roles = strong }, { label = "Weak against", roles = weak },
		{ label = "Beaten by", roles = fears }, { label = "Resists", roles = shrugs },
	}
	for _, group in groups do
		if #group.roles > 0 then
			table.sort(group.roles)
			table.insert(parts, `{group.label} {plural(group.roles)}.`)
		end
	end
	return if #parts > 0 then table.concat(parts, " ") else nil
end

local function cost(gold: number, mana: number?): string
	local text = `{gold} gold`
	if mana and mana > 0 then
		text ..= `, {mana} mana`
	end
	return text
end

function Descriptions.unit(unitType: string): Entry
	local def = Defs.Units[unitType]
	local lines = { ROLE_TEXT[def.role] or def.role }
	if TWIST[unitType] then
		table.insert(lines, TWIST[unitType](def))
	end
	table.insert(lines, `Passive \u{B7} {def.passive.name}: {def.passive.text}`)
	local versus = matchups(def.role)
	if versus then
		table.insert(lines, versus)
	end
	if def.role == "Miner" then
		table.insert(lines, `HP {def.hp}   Carries {def.carry}   Speed {def.speed}`)
	elseif def.heal then
		table.insert(lines, `HP {def.hp}   Heal {def.heal}   Range {def.range}   Speed {def.speed}`)
	elseif def.splash then
		table.insert(lines, `HP {def.hp}   Damage {def.damage} in {def.splash} studs   Range {def.range}   Speed {def.speed}`)
	else
		table.insert(lines, `HP {def.hp}   Damage {def.damage}   Range {def.range}   Speed {def.speed}`)
	end
	table.insert(lines, `Cost {cost(def.gold, def.mana)}, {def.pop} population. Trains in {def.trainTime} s.`)
	table.insert(lines, `Hotkey {def.hotkey}`)
	local role = `{ROLE_TITLE[def.role] or def.role} \u{B7} {def.pop} population{if (def.tier or 1) > 1 then ` \u{B7} keep tier {def.tier}` else ""}`
	return { title = def.name, text = table.concat(lines, "\n"), icon = "icon_unit_" .. unitType, role = role, gold = def.gold, mana = def.mana }
end

-- The defence line. Each returns its lines; every number comes from Config.Game.Structures.
local S = Defs.Structures
local STRUCTURE_TEXT: { [string]: () -> { string } } = {
	Stakes = function()
		return {
			"Cheap sharpened stakes. Blocks enemy ground units and wounds anything pressed against it.",
			`Deals {S.Stakes.thorns} damage a second to enemies touching it. Drag to lay a row.`,
		}
	end,
	Post = function()
		return {
			"Anchor for palisade walls: a wall runs between two posts.",
			`Upgrades into a {S.Tower.name} for {S.Tower.gold} gold.`,
		}
	end,
	Wall = function()
		return {
			`Pick Wall, then click one post and another to wall the gap (at most {S.Wall.maxLength} studs).`,
			"Enemies must break it; your own troops pass through. Falls if either post falls.",
		}
	end,
	Tower = function()
		return {
			`Archers garrison inside, up to {S.Tower.capacity}: right-click it with archers selected.`,
			`Shoots one lookout arrow plus one per archer, at {S.Tower.garrisonMult}x damage.`,
		}
	end,
	Outpost = function()
		return { "Forward drop-off: miners unload here instead of walking back to the keep." }
	end,
}

local function structureLines(structureType: string): { string }
	local def = S[structureType]
	local lines = if STRUCTURE_TEXT[structureType] then STRUCTURE_TEXT[structureType]() else { "A structure raised by miners." }
	if def.link then
		table.insert(lines, `HP {def.hpPerStud} per stud`)
		table.insert(lines, `Cost {def.goldPerStud} gold per stud. Miners build it in about {def.buildTime} s.`)
	else
		table.insert(lines, if def.damage then `HP {def.hp}   Damage {def.damage}   Range {def.range}` else `HP {def.hp}`)
		if def.from then
			table.insert(lines, `Cost {cost(def.gold)}. Upgraded from a {S[def.from].name}; raises itself in about {def.buildTime} s.`)
		else
			table.insert(lines, `Cost {cost(def.gold)}. Miners build it in about {def.buildTime} s.`)
		end
	end
	return lines
end

function Descriptions.structure(structureType: string, hotkey: string?): Entry
	local lines = structureLines(structureType)
	if not S[structureType].from then
		table.insert(lines, `Needs a miner. Not allowed within {Game.BuildExclusion} studs of the enemy keep.`)
	end
	if hotkey and hotkey ~= "" then
		table.insert(lines, `Hotkey {hotkey}`)
	end
	local def = S[structureType]
	return { title = def.name, text = table.concat(lines, "\n"), icon = "icon_structure_" .. structureType, role = "Structure", gold = def.goldPerStud or def.gold, per = if def.goldPerStud then "/stud" else nil }
end

-- The upgrade button on a structure of this type (Post -> Tower).
function Descriptions.upgrade(structureType: string): Entry
	local to = S[structureType].upgradeTo :: string
	local lines = structureLines(to)
	table.insert(lines, "Walls stay attached while it rises.")
	table.insert(lines, "Hotkey U")
	return { title = `Upgrade to {S[to].name}`, text = table.concat(lines, "\n"), icon = "icon_structure_" .. to, role = "Upgrade", gold = S[to].gold }
end

Descriptions.KeepUpgrade = { title = "Upgrade keep", text = "Raises your keep a tier: more population, a tougher keep with more arrows, and the units that need that tier.\nIt keeps fighting and training meanwhile.\nHotkey U" } :: Entry
Descriptions.CancelBuild = { title = "Cancel build", text = "Tears down this unfinished structure and refunds the part of its price not yet built: all of it if no work has been done." } :: Entry
Descriptions.IdleMiners = { title = "Idle miners", text = "Selects every miner of yours with nothing to do.\nThen right-click a crystal to mine, or pick a structure to build." } :: Entry
Descriptions.Keeps = { title = "Statues", text = "Health of your Statue and the enemy's. Break theirs to win; lose yours and the match is over.\nThe keep is only your production base: losing it stops training but does not end the match." } :: Entry
Descriptions.Statue = { title = "Hero Statue", text = `Your side's monument, {Game.Statue.hp} HP, standing before the keep. Defend it: the match ends when it falls.\nBreak the enemy's to win.` } :: Entry
Descriptions.Heart = { title = "The Heart", text = `Hold more fighters than the enemy within {Game.Heart.radius} studs of the centre for {Game.Heart.holdTime} s to claim it.\nThe holder earns +{math.round((Game.Heart.goldMult - 1) * 100)}% passive gold, +{Game.Heart.manaPerSec} mana a second and deals +{math.round((Game.Heart.damageMult - 1) * 100)}% damage there.` } :: Entry
Descriptions.Queue = { title = "Queued unit", text = "Click to cancel it. The full price and its population come back." } :: Entry

-- Defend / Advance / Retreat (and Hold) always command the WHOLE army, not the selection.
Descriptions.Stances = {
	Defend = { title = "Defend", text = "The army rallies in front of your keep and fights whatever comes to it.\nUse it to regroup and hold while your economy grows.\nHotkey J" },
	Advance = { title = "Advance", text = "The whole army attack-moves down the lane to the enemy Statue, fighting everything on the way.\nHotkey K" },
	Retreat = { title = "Retreat", text = `Everyone falls back and garrisons inside the keep (it holds {Game.Keep.capacity}); the rest wait before it. Units heal inside and archers shoot from it.\nHotkey L` },
} :: { [string]: Entry }

Descriptions.Commands = {
	Stop = { title = "Stop", text = "Selected units drop their orders and stand where they are.\nHotkey R" },
	Hold = { title = "Hold ground", text = "Selected units stay put: they attack anything in range but never chase.\nHotkey H" },
	Formation = { title = "Form ranks", text = "Selected units line up facing the enemy and hold: shields and blades in front, archers behind.\nHotkey F (forms at the pointer). Hold F and press Q / E for fewer / more units per rank.\nB spreads the selection out (press again to spread further)." },
	Disperse = { title = "Disperse", text = "Selected units spread out from their centre, keeping their arrangement: less splash damage taken.\nPress again to spread further.\nHotkey B" },
	Garrison = { title = "Garrison", text = `Selected units enter your keep. They heal inside ({math.round(Game.GarrisonHeal.Keep * 100)}% of max HP a second) and archers add arrows to its volleys.\nThe keep holds {Game.Keep.capacity}. Archers can also man a {Game.Structures.Tower.name}: right-click it.` },
	Ungarrison = { title = "Empty", text = "Everyone inside comes out." },
	SelectArmy = { title = "Select army", text = "Selects every fighting unit you own. Miners are left alone.\nHotkey Ctrl+A" },
} :: { [string]: Entry }

Descriptions.Resources = {
	Gold = { title = "Gold", text = `Miners carry it home from gold crystals, {Defs.Units[Defs.Roster.Oathbound[1]].carry} a trip. Crystals in the middle of the lane give {Game.RichMult}x.\nYou also earn {Game.Start.passiveGold} a second. Pays for units and structures.` },
	Mana = { title = "Mana", text = `Miners carry it home from mana crystals; the rich one sits in the middle of the lane.\nHeavy units cost mana on top of gold.` },
	Pop = { title = "Population", text = `Units alive against your cap of {Game.Start.popCap}. Heavy units take 2.\nAt the cap nothing new can be trained until something falls.` },
} :: { [string]: Entry }

Descriptions.Minimap = { title = "Map", text = "The whole lane. Dots are units, squares are structures, diamonds are crystals.\nClick or drag to travel there." } :: Entry
Descriptions.Controls = { title = "Controls", text = "Show or hide the key list.\nHotkey F1" } :: Entry

-- The key map, in the order the controls card lists it.
Descriptions.Keys = {
	{ "LMB", "Select" },
	{ "Drag", "Box-select" },
	{ "Ctrl+LMB", "Add / remove" },
	{ "Ctrl+A", "Whole army" },
	{ "RMB", "Order (drag: rotate camera)" },
	{ "G+click", "Attack-move" },
	{ "R", "Stop" },
	{ "H", "Hold ground" },
	{ "F", "Form ranks (hold: Q / E per rank)" },
	{ "B", "Disperse" },
	{ "1-6", "Train" },
	{ "Z X C V", "Build" },
	{ "U", "Upgrade post / keep" },
	{ "J K L", "Defend / Advance / Retreat" },
	{ "Q E T", "Overseer powers" },
	{ "Esc", "Cancel" },
	{ "F1", "Hide this card" },
}

Descriptions.KeysNote = "Walls: pick Wall, click two posts"

-- Overseer powers (Config.Powers): the faction's name, then what it does, every number from the def.
-- The power bar shows the mana cost itself, large, beside the title.
local POWER_TEXT: { [string]: (def: any) -> string } = {
	Strike = function(def)
		return `A warning ring marks the spot; {def.delay} s later every enemy inside takes {def.damage} damage.\nStructures take {math.round(def.structureMult * 100)}% of it.`
	end,
	Rally = function(def)
		return `Your units inside deal +{math.round((def.damageMult - 1) * 100)}% damage and move +{math.round((def.speedMult - 1) * 100)}% faster for {def.duration} s.`
	end,
	Mend = function(def)
		return `Your units inside regain {def.heal} HP over {def.duration} s.`
	end,
}

function Descriptions.power(powerId: string, faction: string): Entry
	local def = require(ReplicatedStorage.Shared.Config.Powers).Defs[powerId]
	local lines = {
		POWER_TEXT[powerId](def),
		`Radius {def.radius}   Cooldown {def.cooldown} s`,
		`Costs {def.mana} mana, mined from mana crystals.`,
		`Hotkey {def.hotkey}: then click the ground (right-click or Esc cancels)`,
	}
	return { title = def.names[faction] or powerId, text = table.concat(lines, "\n") }
end

return Descriptions
