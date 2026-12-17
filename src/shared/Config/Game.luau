--!strict
-- Match + map constants. Lane runs along X; ground is Y = 0; team 1 is on -X, team 2 on +X.

export type KeepTier = { name: string, gold: number, mana: number, buildTime: number, popCap: number, hp: number, arrows: number, towers: number, scale: number }
export type StructureDef = {
	name: string, gold: number, radius: number, size: Vector3, buildTime: number, hp: number?,
	blocks: boolean?, thorns: number?, post: boolean?, upgradeTo: string?, from: string?, dropoff: boolean?,
	range: number?, damage: number?, cooldown: number?, capacity: number?, garrisonMult: number?,
	link: boolean?, goldPerStud: number?, hpPerStud: number?, maxLength: number?,
}
export type TeamDef = {
	faction: string, keep: Vector3, spawn: Vector3, gate: Vector3, rally: Vector3, statue: Vector3,
	yard: { [string]: Vector3 }, -- ground position of each castle yard building (Game.Yard)
}
export type ResourceDef = { type: string, pos: Vector3, amount: number, rich: boolean? }
export type CampDef = { name: string, pos: Vector3, members: { { typeId: string, at: Vector3 } } }

local Game = {}

Game.Start = { gold = 400, mana = 0, popCap = 20, miners = 2, passiveGold = 1 } -- passiveGold per second
Game.MaxQueue = 5
Game.UnitSize = Vector3.new(0.8, 1.85, 0.8) -- root part; matches the R6 rig in Assets.Models.Units.Rig
Game.FormationSpacing = 1.6
Game.FormationRow = 8
Game.DisperseStep = 2 -- studs every unit moves out beyond doubling its distance from the group centre (B)
Game.ProjectileSpeed = 60

Game.Keep = {
	hp = 3000,
	radius = 9, -- footprint used for range checks
	range = 45,
	cooldown = 1.2,
	baseArrows = 2, -- built-in garrison archers
	garrisonDamageMult = 3, -- anti-rush: x archer damage
	capacity = 10,
}

-- The Statue: each team's win condition (the match ends when one falls; the keep is only the production
-- base). It stands `dist` studs in front of the keep toward the lane, inside the keep's arrow range.
Game.Statue = { hp = 2500, radius = 3, dist = 17 }

-- Garrisoned units regain this share of max HP per second, by the structure they stand in (Healing
-- attribute on the unit while it mends). Structures not listed use `default`.
Game.GarrisonHeal = { Keep = 0.04, Outpost = 0.02, default = 0.02 } :: { [string]: number }

-- The Heart (map centre): a team with more fighters than the enemy within `radius` for `holdTime`
-- s holds it (MatchState.HeartOwner). The holder's passive gold is x`goldMult`, it gets `manaPerSec`
-- mana, and its units within `radius` deal x`damageMult`. Wildkin and miners do not count.
Game.Heart = { radius = 24, holdTime = 4, goldMult = 1.5, manaPerSec = 0.5, damageMult = 1.1 }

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
	halfLength = 140,
	halfWidth = 44,
}

-- Everything on the lane is placed from these: keeps sit KEEP_X from the centre; a team's points
-- step from its keep toward the enemy (fwd). The keep prefab's gate (-Z) faces the enemy, so spawn
-- (inside the courtyard) and gate (the archway, where miners unload) line up with it.
local KEEP_X = Game.Map.halfLength - 25

-- The castle yard: four upgrade buildings (Config.Upgrades.Buildings) beside each keep, outside the corner
-- towers of even a Citadel and clear of the gate, spawn and rally lines. Offsets are in the keep's frame
-- (+X right of the gate, +Z toward the back, -Z = the gate side facing the enemy); the buildings face the
-- gate like the keep does. radius = footprint for selection / overlap; the prefabs are 5 x 5 studs.
Game.Yard = {
	radius = 2.6,
	offsets = {
		Forge = Vector3.new(-17.5, 0, -3), Fletcher = Vector3.new(-17.5, 0, 5),
		Armory = Vector3.new(17.5, 0, -3), MasonYard = Vector3.new(17.5, 0, 5),
	} :: { [string]: Vector3 },
}

local function team(faction: string, side: number): TeamDef
	local keep, fwd = Vector3.new(side * KEEP_X, 0, 0), Vector3.new(-side, 0, 0)
	local frame = CFrame.lookAt(keep, keep + fwd) -- the keep prefab's frame, as MapBuilder places it
	local yard = {}
	for building, offset in Game.Yard.offsets do
		yard[building] = (frame * offset)
	end
	return { faction = faction, keep = keep, spawn = keep + fwd * 3, gate = keep + fwd * 8, rally = keep + fwd * 26, statue = keep + fwd * Game.Statue.dist, yard = yard }
end
Game.Teams = { [1] = team("Oathbound", -1), [2] = team("Gravemark", 1) } :: { [number]: TeamDef }

-- Crystal nodes. rich = 2.5x per trip (the Heart, mid-map). Home nodes are mirrored per side.
local W = Game.Map.halfWidth
local resources: { ResourceDef } = {}
for _, side in { -1, 1 } do
	local x = side * KEEP_X
	table.insert(resources, { type = "Gold", pos = Vector3.new(x - side * 24, 0, W * 0.56), amount = 3000 })
	table.insert(resources, { type = "Gold", pos = Vector3.new(x - side * 24, 0, -W * 0.56), amount = 3000 })
	table.insert(resources, { type = "Mana", pos = Vector3.new(x - side * 38, 0, side * W * 0.77), amount = 1500 })
end
table.insert(resources, { type = "Gold", pos = Vector3.new(0, 0, W * 0.44), amount = 8000, rich = true })
table.insert(resources, { type = "Gold", pos = Vector3.new(0, 0, -W * 0.44), amount = 8000, rich = true })
table.insert(resources, { type = "Mana", pos = Vector3.new(0, 0, 0), amount = 5000, rich = true })
-- Plain nodes around the Heart (not rich, so no Wildkin den): gold flanking it, mana on the lane axis.
local L = Game.Map.halfLength
for _, sx in { -1, 1 } do
	table.insert(resources, { type = "Mana", pos = Vector3.new(sx * L * 0.14, 0, 0), amount = 1800 })
	for _, sz in { -1, 1 } do
		table.insert(resources, { type = "Gold", pos = Vector3.new(sx * L * 0.14, 0, sz * W * 0.25), amount = 2500 })
	end
end
Game.Resources = resources
-- The Wildkin: neutral camps guarding the Heart's rich crystals, hostile to both teams. Members hold
-- their spot, attack the nearest other unit within their aggro (or whoever hits them), walk home and
-- heal past `leash` studs from the camp, and the camp comes back `respawn` s after it is cleared, once
-- nobody else (unit or structure) stands within `leash` of it. Units: Config.Units faction "Wildkin".
--
-- One den on each rich gold vein, built from Game.Resources so the dens follow the map (the centre's
-- mana crystal stays clear). Member offsets are relative to the den, pointing away from the lane centre.
local camps: { CampDef } = {}
for _, r in Game.Resources do
	if r.rich and r.type == "Gold" then
		local out = if r.pos.Z < 0 then -1 else 1
		table.insert(camps, { name = if out > 0 then "North Den" else "South Den", pos = r.pos + Vector3.new(0, 0, 2 * out), members = {
			{ typeId = "OldTusk", at = Vector3.new(0, 0, 5 * out) },
			{ typeId = "Gnasher", at = Vector3.new(-5, 0, -2 * out) },
			{ typeId = "Gnasher", at = Vector3.new(5, 0, -2 * out) },
			{ typeId = "Thornslinger", at = Vector3.new(0, 0, 9 * out) },
		} })
	end
end
Game.Wildkin = {
	team = 3, -- Team attribute of Wildkin units; not a playing team (no MatchState folder, no keep)
	leash = Game.Map.halfWidth * 0.43, -- 26 studs on a 60-wide half lane
	respawn = 90,
	regen = 0.08, -- share of max HP per second while not fighting
	camps = camps,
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
	Outpost = { name = "Outpost", gold = 250, hp = 700, radius = 3.5, size = Vector3.new(7, 5, 7), buildTime = 15, dropoff = true,
		capacity = 6 }, -- a shelter: any unit may garrison and heals
} :: { [string]: StructureDef }
Game.BuildOrder = { "Stakes", "Post", "Wall", "Outpost" }
Game.BuildExclusion = 55 -- no building this close to the enemy keep

return Game
