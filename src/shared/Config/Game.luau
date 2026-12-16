--!strict
-- Match + map constants. Lane runs along X; ground is Y = 0; team 1 is on -X, team 2 on +X.

export type KeepTier = { name: string, gold: number, mana: number, buildTime: number, popCap: number, hp: number, arrows: number, towers: number, scale: number }
export type StructureDef = {
	name: string, gold: number, radius: number, size: Vector3, buildTime: number, hp: number?,
	blocks: boolean?, thorns: number?, post: boolean?, upgradeTo: string?, from: string?, dropoff: boolean?,
	range: number?, damage: number?, cooldown: number?, capacity: number?, garrisonMult: number?,
	link: boolean?, goldPerStud: number?, hpPerStud: number?, maxLength: number?,
}
export type TeamDef = { faction: string, keep: Vector3, spawn: Vector3, rally: Vector3 }
export type ResourceDef = { type: string, pos: Vector3, amount: number, rich: boolean? }
export type CampDef = { name: string, pos: Vector3, members: { { typeId: string, at: Vector3 } } }

local Game = {}

Game.Start = { gold = 400, mana = 0, popCap = 20, miners = 2, passiveGold = 1 } -- passiveGold per second
Game.MaxQueue = 5
Game.UnitSize = Vector3.new(0.8, 1.85, 0.8) -- root part; matches the R6 rig in Assets.Models.Units.Rig
Game.FormationSpacing = 1.6
Game.FormationRow = 8
Game.ProjectileSpeed = 60

Game.Keep = {
	hp = 3000,
	radius = 9, -- footprint used for range checks
	range = 45,
	cooldown = 1.2,
	baseArrows = 2, -- built-in garrison archers
	garrisonDamageMult = 3, -- anti-rush: x archer damage
	capacity = 10,
	healPerSec = 5,
}

-- Keep tiers (MatchState.TeamN.KeepTier). Upgrading costs gold + mana and takes buildTime seconds
-- while the keep keeps fighting and training; on completion popCap, max HP and the built-in arrows
-- (garrison archers) rise. towers = corner watchtowers shown on the keep, scale = keep model scale.
-- A unit def's tier must be <= KeepTier to train it.
Game.KeepTiers = {
	{ name = "Keep", gold = 0, mana = 0, buildTime = 0, popCap = Game.Start.popCap, hp = Game.Keep.hp, arrows = Game.Keep.baseArrows, towers = 0, scale = 1 },
	{ name = "Bastion", gold = 500, mana = 100, buildTime = 40, popCap = 30, hp = 4200, arrows = 4, towers = 2, scale = 1.08 },
	{ name = "Citadel", gold = 1000, mana = 300, buildTime = 60, popCap = 40, hp = 5500, arrows = 6, towers = 4, scale = 1.16 },
} :: { KeepTier }

Game.Map = {
	halfLength = 230,
	halfWidth = 60,
}

Game.Teams = {
	[1] = { faction = "Oathbound", keep = Vector3.new(-200, 0, 0), spawn = Vector3.new(-186, 0, 0), rally = Vector3.new(-168, 0, 0) },
	[2] = { faction = "Gravemark", keep = Vector3.new(200, 0, 0), spawn = Vector3.new(186, 0, 0), rally = Vector3.new(168, 0, 0) },
} :: { [number]: TeamDef }

-- Crystal nodes. rich = 2.5x per trip (the Heart, mid-map).
Game.Resources = {
	{ type = "Gold", pos = Vector3.new(-170, 0, 34), amount = 3000 },
	{ type = "Gold", pos = Vector3.new(-170, 0, -34), amount = 3000 },
	{ type = "Mana", pos = Vector3.new(-150, 0, -48), amount = 1500 },
	{ type = "Gold", pos = Vector3.new(170, 0, 34), amount = 3000 },
	{ type = "Gold", pos = Vector3.new(170, 0, -34), amount = 3000 },
	{ type = "Mana", pos = Vector3.new(150, 0, 48), amount = 1500 },
	{ type = "Gold", pos = Vector3.new(0, 0, 26), amount = 8000, rich = true },
	{ type = "Gold", pos = Vector3.new(0, 0, -26), amount = 8000, rich = true },
	{ type = "Mana", pos = Vector3.new(0, 0, 0), amount = 5000, rich = true },
} :: { ResourceDef }
-- The Wildkin: neutral camps guarding the Heart's rich crystals, hostile to both teams. Members hold
-- their spot, attack the nearest other unit within their aggro (or whoever hits them), walk home and
-- heal past `leash` studs from the camp, and the camp comes back `respawn` s after it is cleared, once
-- nobody else (unit or structure) stands within `leash` of it. Units: Config.Units faction "Wildkin".
Game.Wildkin = {
	team = 3, -- Team attribute of Wildkin units; not a playing team (no MatchState folder, no keep)
	leash = 26,
	respawn = 90,
	regen = 0.08, -- share of max HP per second while not fighting
	-- One den on each rich gold vein (z = +-26), so the Heart's centre (the mana crystal) stays clear.
	camps = {
		{ name = "North Den", pos = Vector3.new(0, 0, 28), members = {
			{ typeId = "OldTusk", at = Vector3.new(0, 0, 5) }, { typeId = "Gnasher", at = Vector3.new(-5, 0, -2) }, { typeId = "Gnasher", at = Vector3.new(5, 0, -2) },
			{ typeId = "Thornslinger", at = Vector3.new(0, 0, 9) },
		} },
		{ name = "South Den", pos = Vector3.new(0, 0, -28), members = {
			{ typeId = "OldTusk", at = Vector3.new(0, 0, -5) }, { typeId = "Gnasher", at = Vector3.new(-5, 0, 2) }, { typeId = "Gnasher", at = Vector3.new(5, 0, 2) },
			{ typeId = "Thornslinger", at = Vector3.new(0, 0, -9) },
		} },
	} :: { CampDef },
}

Game.ResourceRadius = 3
Game.RichMult = 2.5

-- Buildable structures (built by miners). radius = footprint for range/overlap checks.
-- blocks = enemy ground units cannot pass and must break it. dropoff = miners unload here.
-- The defence line: Stakes first (cheap, hurt what touches them), then Posts, a Wall between any two
-- posts (link; priced and armoured per stud), and a Post upgrades into a Tower that archers man.
Game.Structures = {
	Stakes = { name = "Spike Barricade", gold = 40, hp = 260, radius = 3, size = Vector3.new(6, 1.8, 1.3), buildTime = 4,
		blocks = true, thorns = 6 }, -- thorns = damage per second to enemies pressed against it
	Post = { name = "Timber Post", gold = 70, hp = 400, radius = 1.2, size = Vector3.new(2.4, 4, 2.4), buildTime = 5,
		post = true, upgradeTo = "Tower" },
	Tower = { name = "Watchtower", gold = 220, hp = 900, radius = 2.2, size = Vector3.new(4, 11, 4), buildTime = 10,
		post = true, from = "Post", range = 38, damage = 10, cooldown = 1.2, capacity = 4, garrisonMult = 1.5 },
	-- gold = a typical span, for UI that expects a number; the real price is goldPerStud * length
	Wall = { name = "Palisade Wall", gold = 60, goldPerStud = 4, hpPerStud = 60, radius = 0.8, size = Vector3.new(6, 4, 1.6),
		buildTime = 6, blocks = true, link = true, maxLength = 28 },
	Outpost = { name = "Outpost", gold = 250, hp = 700, radius = 3.5, size = Vector3.new(7, 5, 7), buildTime = 15, dropoff = true },
} :: { [string]: StructureDef }
Game.BuildOrder = { "Stakes", "Post", "Wall", "Outpost" }
Game.BuildExclusion = 55 -- no building this close to the enemy keep

return Game
