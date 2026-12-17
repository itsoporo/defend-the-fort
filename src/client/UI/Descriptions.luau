--!strict
-- Tooltip and controls copy for the HUD. Pure data plus two formatters that read stats from Config,
-- so numbers never go stale. Each entry is { title, text }; text may use "\n" for lines. Entries may
-- also carry what the tooltip draws around the text: icon (manifest key), role line, price.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = require(ReplicatedStorage.Shared.Config.Game)
local Keys = require(ReplicatedStorage.Shared.Config.Keys)
local Upgrades = require(ReplicatedStorage.Shared.Config.Upgrades)
local Defs = require(script.Parent.Defs)
local Theme = require(script.Parent.Theme)

local Descriptions = {}

-- A Config/Keys binding as it reads on a key tab ("Z", "Ctrl+A", "/"): copy never hard-codes a key.
local function K(bind: string): string
	return assert(Keys.text(bind), bind) -- a removed binding fails loudly here, not as a wrong tooltip
end

export type Entry = { title: string, text: string, icon: string?, role: string?, gold: number?, mana: number?, per: string? }

-- A disabled control's tooltip opens with the reason, in red.
function Descriptions.because(entry: Entry, why: string?): Entry
	local copy = table.clone(entry)
	if why then
		copy.text = `<font color="#{Theme.Color.Bad:ToHex()}">{why}</font>\n{entry.text}`
	end
	return copy
end

-- What a role is for, in one line. New units pick this up from their role.
local ROLE_TEXT = {
	Miner = "Mines crystal nodes and carries each load home. Raises structures. Fights back only when cornered, struck by a melee unit, or when a swordsman is on top of it.",
	Sword = "Fast line infantry. Runs down archers and miners before they can get away.",
	Archer = "Shoots from far off. Fragile up close; adds arrows to the keep's volleys when garrisoned.",
	Spear = "Slow, heavily armoured shield line. Soaks arrows and breaks swordsmen.",
	Mage = "Shrine caster. Its bolts burst where they land, hurting every enemy close together.",
	Healer = "Shrine caster. Never fights: mends the most hurt ally in reach and keeps behind the line.",
	Flyer = "Hovers above the ground and flies over walls and stakes. Melee units cannot reach it: only archers, mages, towers and the keep's arrows can.",
	Giant = "A towering siege brute. Slow, enormous health, and each blow splashes everything around the target. Wrecks structures.",
}
local ROLE_TITLE = { Miner = "Worker", Sword = "Infantry", Archer = "Ranged", Spear = "Shield line", Mage = "Caster", Healer = "Healer", Flyer = "Flyer", Giant = "Giant" }
local ROLE_PLURAL = { Miner = "miners", Sword = "swordsmen", Archer = "archers", Spear = "spearmen", Mage = "mages", Healer = "healers", Flyer = "flyers", Giant = "giants" }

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
	Angel = function(def)
		return `Smite: a bolt that bursts for {def.damage} within {def.splash} studs. Hovers {def.hover} studs up; only ranged units and arrows can hit it.`
	end,
	Demon = function(def)
		return `Fire bolt: bursts for {def.damage} within {def.splash} studs. Hovers {def.hover} studs up; only ranged units and arrows can hit it.`
	end,
	Colossus = function(def)
		return `Each blow splashes {def.cleave} studs for 60% damage and deals {def.structureMult}x to structures. Needs the Giant's Rite (Armory).`
	end,
	Gravelord = function(def)
		return `Each blow splashes {def.cleave} studs for 60% damage and deals {def.structureMult}x to structures. Needs the Giant's Rite (Armory).`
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

-- `slot`: the digit that trains it in the open Unit panel.
function Descriptions.unit(unitType: string, slot: number?): Entry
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
	table.insert(lines, `Press {K("PanelUnit")}, then {slot or def.hotkey}`)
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
	Barracks = function()
		return {
			"A second production queue for your infantry (swords and shield line), nearer the front, with its own rally point.",
			"Only one per team. Trained units gather in front of it; swords and spears queue here instead of at the keep.",
		}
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

-- `slot`: the digit that picks it in the open Building panel.
function Descriptions.structure(structureType: string, slot: number?): Entry
	local lines = structureLines(structureType)
	if not S[structureType].from then
		table.insert(lines, `Needs a miner. Not allowed within {Game.BuildExclusion} studs of the enemy keep.`)
	end
	if slot then
		table.insert(lines, `Press {K("PanelBuilding")}, then {slot}`)
	end
	local def = S[structureType]
	return { title = def.name, text = table.concat(lines, "\n"), icon = "icon_structure_" .. structureType, role = "Structure", gold = def.goldPerStud or def.gold, per = if def.goldPerStud then "/stud" else nil }
end

-- The upgrade button on a structure of this type (Post -> Tower).
function Descriptions.upgrade(structureType: string): Entry
	local to = S[structureType].upgradeTo :: string
	local lines = structureLines(to)
	table.insert(lines, "Walls stay attached while it rises.")
	return { title = `Upgrade to {S[to].name}`, text = table.concat(lines, "\n"), icon = "icon_structure_" .. to, role = "Upgrade", gold = S[to].gold }
end

Descriptions.KeepUpgrade = { title = "Upgrade keep", text = "Raises your keep a tier: more population, a tougher keep with more arrows, and the units that need that tier.\nIt keeps fighting and training meanwhile." } :: Entry
Descriptions.CancelBuild = { title = "Cancel build", text = "Tears down this unfinished structure and refunds the part of its price not yet built: all of it if no work has been done." } :: Entry
Descriptions.IdleMiners = { title = "Idle miners", text = "Selects every miner of yours with nothing to do.\nThen right-click a crystal to mine, or pick a structure to build." } :: Entry
Descriptions.Keeps = { title = "Statues", text = "Health of your Statue and the enemy's. Break theirs to win; lose yours and the match is over.\nThe keep is only your production base: losing it stops training but does not end the match." } :: Entry
-- Castle yard (Config.Upgrades). `Descriptions.Buildings[typeId]`: the Forge / Fletcher / Armory / MasonYard panel title and
-- blurb. `Descriptions.castleUpgrade(id, tier)`: the tooltip of an upgrade button, tier = the tier it would buy next
-- (nil / past the last = fully upgraded). Each carries gold / mana / time so the HUD can draw the price.
Descriptions.Buildings = {} :: { [string]: Entry }
for id, b in Upgrades.Buildings do
	Descriptions.Buildings[id] = { title = b.name, text = `{b.text}\nSelect it to buy upgrades. One research at a time.`, icon = "icon_structure_" .. id, role = "Castle building" }
end

function Descriptions.castleUpgrade(id: string, tier: number?): Entry
	local def = Upgrades.Defs[id]
	local lines = { def.text }
	for i = 1, #def.tiers do
		local mark = if tier and i < tier then "[x]" elseif i == tier then ">" else "   "
		table.insert(lines, `{mark} {i}: {Upgrades.tierText(def, i)}`)
	end
	local t = if tier then def.tiers[tier] else nil
	if not t then
		return { title = def.name, text = def.text .. "\nFully upgraded.", icon = def.icon, role = "Castle upgrade" }
	end
	table.insert(lines, `Takes {t.time} s.` .. (if t.keepTier > 1 then ` Needs the {Game.KeepTiers[t.keepTier].name}.` else ""))
	return { title = `{def.name} {({ "I", "II", "III" })[tier :: number]}`, text = table.concat(lines, "\n"), icon = def.icon, role = "Castle upgrade", gold = t.gold, mana = if t.mana > 0 then t.mana else nil }
end
Descriptions.CancelUpgrade = { title = "Cancel research", text = "Stops this research and returns its whole price." } :: Entry

Descriptions.Statue = { title = "Hero Statue", text = `Your side's monument, {Game.Statue.hp} HP, standing before the keep. Defend it: the match ends when it falls.\nBreak the enemy's to win.` } :: Entry
Descriptions.Heart = { title = "The Heart", text = `Hold more fighters than the enemy within {Game.Heart.radius} studs of the centre for {Game.Heart.holdTime} s to claim it.\nThe holder earns +{math.round((Game.Heart.goldMult - 1) * 100)}% passive gold, +{Game.Heart.manaPerSec} mana a second and deals +{math.round((Game.Heart.damageMult - 1) * 100)}% damage there.` } :: Entry
-- Short form of the Heart's reward for the top bar.
Descriptions.HeartBonus = `+{math.round((Game.Heart.goldMult - 1) * 100)}% gold`
Descriptions.Queue = { title = "Queued unit", text = `Click to cancel it, or press {K("CancelLast")} to cancel the latest. The full price and its population come back.` } :: Entry
Descriptions.CancelRefund = { title = "Cancel", text = "Cancel and refund 100%" } :: Entry -- the round X on queue and research slots
Descriptions.BarracksQueue = { title = "Barracks queue", text = "Click a unit to cancel it: the full price and its population come back. Select the Barracks to set its rally point." } :: Entry

-- Defend / Advance / Retreat (and Hold) always command the WHOLE army, not the selection.
Descriptions.Stances = {
	Defend = { title = "Defend", text = `The army rallies in front of your keep and fights whatever comes to it.\nUse it to regroup and hold while your economy grows.\nHotkey {K("Defend")}` },
	Center = { title = "Center", text = `The whole army attack-moves to the Heart in the middle of the map and holds it. Holding the Heart pays extra gold and mana.\nHotkey {K("Center")}` },
	Advance = { title = "Advance", text = `The whole army attack-moves all the way to the enemy Statue, fighting everything on the way.\nHotkey {K("Advance")}` },
	Retreat = { title = "Retreat", text = `Everyone falls back and garrisons inside the keep (it holds {Game.Keep.capacity}); the rest wait before it. Units heal inside and archers shoot from it.\nHotkey {K("Retreat")}` },
} :: { [string]: Entry }

Descriptions.Groups = {
	FallBack = { title = "Fall back", text = `Every fighter garrisons inside the keep; miners keep working. Units trained later are not affected.` },
	MinersHome = { title = "Miners home", text = `Every miner drops what it is doing and shelters in the keep; the army stays where it is.` },
} :: { [string]: Entry }

Descriptions.StanceWheel = { title = "Stance wheel", text = `Hold {K("StanceWheel")} or the middle mouse button, point at a command and let go. Let go in the centre, or press {K("Cancel")} / right click, to cancel.` } :: Entry

Descriptions.Commands = {
	Stop = { title = "Stop", text = `Selected units drop their orders and stand where they are.\nHotkey {K("Stop")}` },
	Hold = { title = "Hold ground", text = `Selected units stay put: they attack anything in range but never chase.\nHotkey {K("Hold")}` },
	Formation = { title = "Form ranks", text = `Selected units line up facing the enemy and hold: shields and blades in front, archers behind.\nHold {K("Formation")} (forms at the pointer) and press {K("FormationPrev")} / {K("FormationNext")} for another formation. The Disperse button spreads the selection out.` },
	Disperse = { title = "Disperse", text = `Selected units spread out from their centre, keeping their arrangement: less splash damage taken.\nPress again to spread further.` },
	Garrison = { title = "Garrison", text = `Selected units enter your keep. They heal inside ({math.round(Game.GarrisonHeal.Keep * 100)}% of max HP a second) and archers add arrows to its volleys.\nThe keep holds {Game.Keep.capacity}. Archers can also man a {Game.Structures.Tower.name}: right-click it.` },
	Ungarrison = { title = "Empty", text = "Everyone inside comes out." },
	SelectArmy = { title = "Select army", text = `Selects every fighting unit you own. Miners are left alone.\nHotkey {K("SelectAll")}` },
	FightersOnly = { title = "Fighters only", text = `While on, drag-select, double click and {K("SelectAll")} leave miners and builders out, so a box over the army never grabs a worker.\nClicking one unit still selects it. On from the start; click to turn it off for the match.` },
} :: { [string]: Entry }

Descriptions.Resources = {
	Gold = { title = "Gold", text = `Miners carry it home from gold crystals, {Defs.Units[Defs.Roster.Oathbound[1]].carry} a trip. Crystals in the middle of the lane give {Game.RichMult}x.\nYou also earn {Game.Start.passiveGold} a second. Pays for units and structures.` },
	Mana = { title = "Mana", text = `Miners carry it home from mana crystals; the rich one sits in the middle of the lane.\nHeavy units cost mana on top of gold.` },
	Pop = { title = "Population", text = `Units alive against your cap of {Game.Start.popCap}. Heavy units take 2.\nAt the cap nothing new can be trained until something falls.` },
} :: { [string]: Entry }

-- Billboard buttons (UI/Billboard, UI/EntityMenus): shown as the button's own caption; the text is for the controls card.
Descriptions.Crystal = { title = "Crystal", text = "Click it to see how much is left. Right-click it with miners to mine, or use Send miner." } :: Entry

Descriptions.Minimap = { title = "Map", text = "The whole lane. Dots are units, squares are structures, diamonds are crystals.\nClick or drag to travel there." } :: Entry
Descriptions.Controls = { title = "Controls", text = `Show or hide the key list.\nHotkey {K("Help")}` } :: Entry

-- The key map, in the order the controls card lists it (every key read from Config/Keys).
Descriptions.Keys = {
	{ "LMB", "Select" },
	{ "Drag", "Box-select" },
	{ "Ctrl+LMB", "Add / remove" },
	{ K("SelectAll"), "Whole army" },
	{ "RMB", "Order (drag: rotate camera)" },
	{ "Ctrl+RMB", `Path: release Ctrl sends, {K("Cancel")} cancels` },
	{ K("AttackMove"), "Attack-move (then click)" },
	{ K("Stop"), "Stop" },
	{ K("Hold"), "Hold ground" },
	{ K("Formation"), `Form ranks (hold: {K("FormationPrev")} / {K("FormationNext")} shape)` },
	{ "1-5", "Control groups (Ctrl+N saves)" },
	{ `{K("PanelUnit")} {K("PanelBuilding")} {K("PanelSpell")}`, "Unit / Building / Spell panel" },
	{ "1-8", "Slot of the open panel" },
	{ K("CancelLast"), "Cancel last queued" },
	{ `{K("Retreat")}-{K("Advance")}`, "Retreat / Defend / Center / Advance" },
	{ `{K("StanceWheel")} / MMB`, "Stance wheel (hold, release on a command)" },
	{ K("Possess"), "Possess a unit (E R T abilities, F block)" },
	{ K("Cancel"), "Close / cancel; possessing: release" },
	{ K("Help"), "Hide this card" },
}

Descriptions.KeysNote = "Walls: pick Wall in the Building panel, click two posts"

-- Overseer powers (Config.Powers): the faction's name, then what it does, every number from the def.
-- The power bar shows the mana cost itself, large, beside the title.
local POWER_TEXT: { [string]: (def: any) -> string } = {
	Strike = function(def)
		return `Calls a storm that follows enemy units for {def.duration} s and strikes one at a time, a bolt every {def.interval} s for {def.damage} damage (about {math.round(def.duration / def.interval * def.damage)} in all).\nStructures take {math.round(def.structureMult * 100)}% of a bolt.`
	end,
	Rally = function(def)
		return `Your units inside deal +{math.round((def.damageMult - 1) * 100)}% damage and move +{math.round((def.speedMult - 1) * 100)}% faster for {def.duration} s.`
	end,
	Mend = function(def)
		return `Your units inside regain {def.heal} HP over {def.duration} s.`
	end,
}

-- `slot`: the digit that arms it in the open Spell panel.
function Descriptions.power(powerId: string, faction: string, slot: number?): Entry
	local def = require(ReplicatedStorage.Shared.Config.Powers).Defs[powerId]
	local lines = {
		POWER_TEXT[powerId](def),
		`{if powerId == "Strike" then "Reach" else "Radius"} {def.radius}   Cooldown {def.cooldown} s`,
		`Costs {def.mana} mana, mined from mana crystals.`,
		`Press {K("PanelSpell")}, then {slot or 1}; then click the ground (right-click or {K("Cancel")} cancels)`,
	}
	return { title = def.names[faction] or powerId, text = table.concat(lines, "\n") }
end

return Descriptions
