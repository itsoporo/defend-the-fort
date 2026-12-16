-- Tooltip and controls copy for the HUD. Pure data plus two formatters that read stats from Config,
-- so numbers never go stale. Each entry is { title, text }; text may use "\n" for lines.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = require(ReplicatedStorage.Shared.Config.Game)
local Units = require(ReplicatedStorage.Shared.Config.Units)

local Descriptions = {}

export type Entry = { title: string, text: string }

-- What a role is for, in one line. New units pick this up from their role.
local ROLE_TEXT = {
	Miner = "Mines crystal nodes and carries each load home. Raises structures. Cannot fight.",
	Sword = "Fast line infantry. Runs down archers and miners before they can get away.",
	Archer = "Shoots from far off. Fragile up close; adds arrows to the keep's volleys when garrisoned.",
	Spear = "Slow, heavily armoured shield line. Soaks arrows and breaks swordsmen.",
}
local ROLE_PLURAL = { Miner = "miners", Sword = "swordsmen", Archer = "archers", Spear = "spearmen" }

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
	for target, mult in Units.Counters[role] or {} do
		table.insert(if mult > 1 then strong else weak, target)
	end
	for attacker, targets in Units.Counters do
		local mult = targets[role]
		if mult then
			table.insert(if mult > 1 then fears else shrugs, attacker)
		end
	end
	local parts = {}
	for _, item in { { "Strong against", strong }, { "Weak against", weak }, { "Beaten by", fears }, { "Resists", shrugs } } do
		if #item[2] > 0 then
			table.sort(item[2])
			table.insert(parts, `{item[1]} {plural(item[2])}.`)
		end
	end
	return if #parts > 0 then table.concat(parts, " ") else nil
end

local function cost(def): string
	local text = `{def.gold} gold`
	if (def.mana or 0) > 0 then
		text ..= `, {def.mana} mana`
	end
	return text
end

function Descriptions.unit(unitType: string): Entry
	local def = Units.Defs[unitType]
	local lines = { ROLE_TEXT[def.role] or def.role }
	local versus = matchups(def.role)
	if versus then
		table.insert(lines, versus)
	end
	if def.role == "Miner" then
		table.insert(lines, `HP {def.hp}   Carries {def.carry}   Speed {def.speed}`)
	else
		table.insert(lines, `HP {def.hp}   Damage {def.damage}   Range {def.range}   Speed {def.speed}`)
	end
	table.insert(lines, `Cost {cost(def)}, {def.pop} population. Trains in {def.trainTime} s.`)
	table.insert(lines, `Hotkey {def.hotkey}`)
	return { title = def.name, text = table.concat(lines, "\n") }
end

-- The defence line. Each returns its lines; every number comes from Config.Game.Structures.
local S = Game.Structures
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
			table.insert(lines, `Cost {cost(def)}. Upgraded from a {S[def.from].name}; raises itself in about {def.buildTime} s.`)
		else
			table.insert(lines, `Cost {cost(def)}. Miners build it in about {def.buildTime} s.`)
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
	return { title = S[structureType].name, text = table.concat(lines, "\n") }
end

-- The upgrade button on a structure of this type (Post -> Tower).
function Descriptions.upgrade(structureType: string): Entry
	local to = S[structureType].upgradeTo
	local lines = structureLines(to)
	table.insert(lines, "Walls stay attached while it rises.")
	table.insert(lines, "Hotkey U")
	return { title = `Upgrade to {S[to].name}`, text = table.concat(lines, "\n") }
end

Descriptions.Stances = {
	Defend = { title = "Defend", text = "The army rallies in front of your keep and fights whatever comes to it.\nUse it to regroup and hold while your economy grows." },
	Advance = { title = "Advance", text = "The whole army attack-moves down the lane to the enemy keep, fighting everything on the way." },
	Retreat = { title = "Retreat", text = `Everyone falls back and garrisons inside the keep. Units heal there and archers shoot from it.\nThe keep holds {Game.Keep.capacity}.` },
} :: { [string]: Entry }

Descriptions.Commands = {
	Stop = { title = "Stop", text = "Selected units drop their orders and stand where they are.\nHotkey R" },
	Hold = { title = "Hold ground", text = "Selected units stay put: they attack anything in range but never chase.\nHotkey H" },
	Formation = { title = "Form ranks", text = "Selected units line up facing the enemy and hold: shields and blades in front, archers behind.\nHotkey F (forms at the pointer)" },
	Garrison = { title = "Garrison", text = `Selected units enter your keep. They heal inside and archers add arrows to its volleys.\nThe keep holds {Game.Keep.capacity}. Archers can also man a {Game.Structures.Tower.name}: right-click it.` },
	Ungarrison = { title = "Empty", text = "Everyone inside comes out." },
	SelectArmy = { title = "Select army", text = "Selects every fighting unit you own. Miners are left alone.\nHotkey Ctrl+A" },
} :: { [string]: Entry }

Descriptions.Resources = {
	Gold = { title = "Gold", text = `Miners carry it home from gold crystals, {Units.Defs[Units.Roster.Oathbound[1]].carry} a trip. Crystals in the middle of the lane give {Game.RichMult}x.\nYou also earn {Game.Start.passiveGold} a second. Pays for units and structures.` },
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
	{ "F", "Form ranks" },
	{ "1-4", "Train" },
	{ "Z X C V", "Build" },
	{ "U", "Upgrade post" },
	{ "Esc", "Cancel" },
	{ "F1", "Hide this card" },
}

Descriptions.KeysNote = "Walls: pick Wall, click two posts"

return Descriptions
