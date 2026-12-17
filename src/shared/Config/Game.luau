--!strict
-- Match + map constants. Lane runs along X; ground is Y = 0; team 1 is on -X, team 2 on +X.

export type KeepTier = { name: string, gold: number, mana: number, buildTime: number, popCap: number, hp: number, arrows: number, towers: number, scale: number }
export type StructureDef = {
	name: string, gold: number, radius: number, size: Vector3, buildTime: number, hp: number?,
	blocks: boolean?, thorns: number?, post: boolean?, upgradeTo: string?, from: string?, dropoff: boolean?,
	range: number?, damage: number?, cooldown: number?, capacity: number?, garrisonMult: number?,
	link: boolean?, goldPerStud: number?, hpPerStud: number?, maxLength: number?,
	barracks: boolean?, unique: boolean?, -- Barracks: a second production queue; unique = one per team
	spawnAhead: number?, rallyAhead: number?, -- Barracks: where its units appear / gather, studs toward the enemy
}
export type TeamDef = {
	faction: string, keep: Vector3, spawn: Vector3, gate: Vector3, rally: Vector3, statue: Vector3,
	yard: { [string]: Vector3 }, -- ground position of each castle yard building (Game.Yard)
}
export type ResourceDef = { type: string, pos: Vector3, amount: number, rich: boolean? }
export type CampDef = { name: string, pos: Vector3, members: { { typeId: string, at: Vector3 } } }

local Game = {}

Game.Start = { gold = 400, mana = 0, popCap = 20, miners = 2, passiveGold = 0.5, passiveRamp = 300, passiveMax = 4 }
-- passiveGold per second, x(1 + match seconds / passiveRamp) up to x passiveMax: income grows as the game goes on (V3 pacing: slower start)

-- Miners fight back only in these cases (Sim minerFight): their node ran dry and an enemy stands within `aggro`; a melee
-- unit hit them in the last `memory` s; or an enemy swordsman is within `sense`. A foe that gets `chase` studs away is dropped.
Game.MinerFight = { sense = 3, aggro = 8, chase = 7, memory = 3 }
-- Banner / trim colour per team for structures that carry parts named "Banner" (Sim tints them when a site is placed).
Game.TeamColors = { [1] = Color3.fromRGB(43, 94, 168), [2] = Color3.fromRGB(158, 31, 36) } :: { [number]: Color3 }
Game.MaxQueue = 5
Game.UnitSize = Vector3.new(0.8, 1.85, 0.8) -- root part; matches the R6 rig in Assets.Models.Units.Rig
Game.FormationSpacing = 1.6
Game.FormationRow = 8
Game.DisperseStep = 2 -- studs every unit moves out beyond doubling its distance from the group centre (B)
Game.ProjectileSpeed = 60

-- A possessed unit may not walk into another team's base (its garrisoned archers and keep would be farmed): the
-- ground within this many studs of that team's keep is closed to it. The units are moved by script, not physics, so
-- this is a server-side clamp in Possession.step rather than a CollisionGroup.
Game.Base = { noGo = 46 }

Game.Keep = {
	hp = 3000,
	radius = 14, -- footprint used for range checks (the courtyard keep is 30 x 26)
	range = 45,
	cooldown = 1.2,
	baseArrows = 2, -- built-in garrison archers
	garrisonDamageMult = 2, -- anti-rush: x archer damage (was 3: castle archers were too strong)
	capacity = 10,
}

-- The Statue: each team's win condition (the match ends when one falls; the keep is only the production
-- base). It stands `dist` studs in front of the keep toward the lane, inside the keep's arrow range.
Game.Statue = { hp = 2500, radius = 3, dist = 21 } -- just beyond the courtyard keep's front wall (13, 15 at Citadel scale)

-- Garrisoned units regain this share of max HP per second, by the structure they stand in (Healing
-- attribute on the unit while it mends). Structures not listed use `default`.
Game.GarrisonHeal = { Keep = 0.04, Outpost = 0.02, default = 0.02 } :: { [string]: number }

-- The Heart (map centre): a team with more fighters than the enemy within `radius` for `holdTime`
-- s holds it (MatchState.HeartOwner). The holder's passive gold is x`goldMult`, it gets `manaPerSec`
-- mana, and its units within `radius` deal x`damageMult`. Wildkin and miners do not count.
Game.Heart = { radius = 24, holdTime = 4, goldMult = 1.2, manaPerSec = 0.5, damageMult = 1.1 }

-- Keep tiers (MatchState.TeamN.KeepTier). Upgrading costs gold + mana and takes buildTime seconds
-- while the keep keeps fighting and training; on completion popCap, max HP and the built-in arrows
-- (garrison archers) rise. towers = corner watchtowers shown on the keep, scale = keep model scale.
-- A unit def's tier must be <= KeepTier to train it.
Game.KeepTiers = {
	{ name = "Keep", gold = 0, mana = 0, buildTime = 0, popCap = Game.Start.popCap, hp = Game.Keep.hp, arrows = Game.Keep.baseArrows, towers = 0, scale = 1 },
	{ name = "Bastion", gold = 500, mana = 100, buildTime = 75, popCap = 30, hp = 4200, arrows = 4, towers = 2, scale = 1.08 },
	{ name = "Citadel", gold = 1000, mana = 300, buildTime = 110, popCap = 40, hp = 5500, arrows = 6, towers = 4, scale = 1.16 },
} :: { KeepTier }

Game.Map = {
	halfLength = 140,
	halfWidth = 44,
}

-- Everything on the lane is placed from these: keeps sit KEEP_X from the centre; a team's points
-- step from its keep toward the enemy (fwd). The keep prefab's gate (-Z) faces the enemy, so spawn
-- (inside the courtyard) and gate (the archway, where miners unload) line up with it.
local KEEP_X = Game.Map.halfLength - 25

-- The castle yard: four upgrade buildings (Config.Upgrades.Buildings) INSIDE the courtyard of each keep (the keep
-- prefab is a 30 x 26 footprint, tools/studio/bake_keep_courtyard.luau: wall faces at x = +-15, z = -13 .. +13, the
-- donjon against the back wall). Two per side of the lane that runs gate -> donjon (x in [-6, 6] stays clear for the
-- spawn, the gate and the rally walk), clear of the walls and corner towers even at Citadel scale. Offsets are in the
-- keep's frame (+X right of the gate, +Z toward the back, -Z = the gate side facing the enemy); the buildings face the
-- gate like the keep does. radius = footprint for selection / overlap; the prefabs are 5 x 5 studs.
Game.Yard = {
	radius = 2.6,
	offsets = {
		Forge = Vector3.new(-9.6, 0, -4.5), Fletcher = Vector3.new(-9.6, 0, 1.5),
		Armory = Vector3.new(9.6, 0, -4.5), MasonYard = Vector3.new(9.6, 0, 1.5),
	} :: { [string]: Vector3 },
}

local function team(faction: string, side: number): TeamDef
	local keep, fwd = Vector3.new(side * KEEP_X, 0, 0), Vector3.new(-side, 0, 0)
	local frame = CFrame.lookAt(keep, keep + fwd) -- the keep prefab's frame, as MapBuilder places it
	local yard = {}
	for building, offset in Game.Yard.offsets do
		yard[building] = (frame * offset)
	end
	-- spawn: inside the courtyard, between the yard buildings; gate: the archway (front wall, 11 studs out; a Citadel's
	-- gate scales out to 13 and the arch is 3 deep, so miners still unload in it); rally: forward line among the crystals
	return { faction = faction, keep = keep, spawn = keep + fwd * 3, gate = keep + fwd * 11, rally = keep + fwd * 44, statue = keep + fwd * Game.Statue.dist, yard = yard }
end
Game.Teams = { [1] = team("Oathbound", -1), [2] = team("Gravemark", 1) } :: { [number]: TeamDef }

-- Crystal nodes. rich = 2.5x per trip (the Heart, mid-map). Home nodes are mirrored per side.
local W = Game.Map.halfWidth
local resources: { ResourceDef } = {}
for _, side in { -1, 1 } do
	local x = side * KEEP_X
	-- In front of each keep: 5 gold and 3 mana nodes, now 12000 gold / 3000 mana (doubled so home runs dry slower), split
	-- across them ({ studs ahead of the keep, lateral z }); the lane centre line stays clear of crystals.
	for _, at in { { 22, -28 }, { 22, 28 }, { 30, -15 }, { 30, 15 }, { 36, 34 } } do
		table.insert(resources, { type = "Gold", pos = Vector3.new(x - side * at[1], 0, at[2]), amount = 2400 })
	end
	for _, at in { { 40, -34 }, { 46, -17 }, { 46, 17 } } do
		table.insert(resources, { type = "Mana", pos = Vector3.new(x - side * at[1], 0, at[2]), amount = 1000 })
	end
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
	camps = camps,
}

-- Idle army units (no order, not holding) chase what they aggro only this far from where the fight began (their post), then
-- walk back; and they help defend a structure an enemy unit is hitting. See "Unit leash and structure defence" in CONTRACTS.md.
Game.Leash = {
	chaseMax = 22, -- studs a unit may stray from its post chasing an enemy it aggroed
	rangedMult = 0.6, -- archers and mages chase this share of that (and of defendRadius)
	truce = 4, -- seconds a unit that gave up ignores the enemy that outran it, so it does not ping-pong
	defendRadius = 50, -- idle units this close to a struck structure go after its attacker (their leash is this far too)
	memory = 4, -- seconds after its last hit that a structure still calls for defence
	fleeTime = 1.5, -- the attacker is fleeing once its distance from the structure has grown this long without a hit
	fleeGiveUp = 35, -- ... or at once when it is receding and farther than this from the structure
}

Game.ResourceRadius = 3
Game.RichMult = 2.5

-- Buildable structures (built by miners). radius = footprint for range/overlap checks.
-- blocks = enemy ground units cannot pass and must break it. dropoff = miners unload here.
-- The defence line: Stakes first (cheap, hurt what touches them), then Posts, a Wall between any two
-- posts (link; priced and armoured per stud), and a Post upgrades into a Tower that archers man.
Game.Structures = {
	Stakes = { name = "Spike Barricade", gold = 40, hp = 260, radius = 3, size = Vector3.new(6, 1.8, 1.3), buildTime = 8,
		blocks = true, thorns = 6 }, -- thorns = damage per second to enemies pressed against it
	Post = { name = "Timber Post", gold = 70, hp = 400, radius = 1.2, size = Vector3.new(2.4, 4, 2.4), buildTime = 10,
		post = true, upgradeTo = "Tower" },
	Tower = { name = "Watchtower", gold = 220, hp = 900, radius = 2.2, size = Vector3.new(4, 11, 4), buildTime = 20,
		post = true, from = "Post", range = 38, damage = 10, cooldown = 1.2, capacity = 4, garrisonMult = 1.5 },
	-- gold = a typical span, for UI that expects a number; the real price is goldPerStud * length
	Wall = { name = "Palisade Wall", gold = 60, goldPerStud = 4, hpPerStud = 60, radius = 0.8, size = Vector3.new(6, 4, 1.6),
		buildTime = 12, blocks = true, link = true, maxLength = 28 }, -- size.X = segment length: a wall of N studs is ceil(N / 6) segments, each stretched to N / that many
	Outpost = { name = "Outpost", gold = 250, hp = 700, radius = 3.5, size = Vector3.new(7, 5, 7), buildTime = 30, dropoff = true,
		capacity = 6 }, -- a shelter: any unit may garrison and heals
	-- A second production queue (infantry: units with bay = "Barracks") nearer the front, with its own rally point.
	Barracks = { name = "Barracks", gold = 300, hp = 900, radius = 4.2, size = Vector3.new(8, 5, 6), buildTime = 45, barracks = true, unique = true,
		spawnAhead = 6, rallyAhead = 12 },
} :: { [string]: StructureDef }
Game.BuildOrder = { "Stakes", "Post", "Wall", "Outpost", "Barracks" }
Game.BuildExclusion = 55 -- no building this close to the enemy keep

-- Fog of war (client only: the server and the AI see everything). Controllers/Fog.luau reveals a grid of `cell`-stud squares
-- around the local team's units and structures (radii in Game.Vision); a square is clear while seen, `alphaExplored` gray once
-- seen before, `alphaUnexplored` gray before that. Enemy / Wildkin units are hidden outside vision, enemy structures only while
-- unexplored. Set `enabled = false` to turn it all off (spectators and the post-match view always see everything).
Game.Fog = {
	enabled = true,
	cell = 4, -- studs per grid square
	rate = 8, -- grid updates per second
	alphaUnexplored = 0.55, alphaExplored = 0.3, -- opacity of the gray, 0..1
	color = Color3.fromRGB(86, 90, 100), -- explored-but-out-of-sight blocks (and the smoke)
	colorDeep = Color3.fromRGB(38, 41, 50), -- never-explored blocks: darker, deeper in
	smokeCells = 2, -- the first N squares of fog next to the clear area are smoke (particles) instead of blocks, so the edge has no hard line
	height = 0.6, -- Y of the bottom of the fog (just above the ground)
	thickness = 16, -- studs tall: a wall of gray, so it hides what stands in it (props, structures) and reads from the angled camera
}
-- Sight radius in studs of the local team's things. A unit uses `ranged` (archers), `flyer` (flying) or `unit`; a structure uses
-- `byType[TypeId]` or `structure`; an unfinished site uses `site`.
Game.Vision = {
	unit = 28, ranged = 32, flyer = 38, structure = 30, site = 10,
	byType = { Keep = 50, Statue = 40, Tower = 38, Outpost = 34, Post = 22, Wall = 12, Stakes = 14, Barracks = 26, Forge = 10, Fletcher = 10, Armory = 10, MasonYard = 10 } :: { [string]: number },
}

return Game
