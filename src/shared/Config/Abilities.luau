--!strict
-- Possession kits (P): what a directly controlled unit can do besides walking. Pure data: the server
-- (src/server/Possession.luau) runs them, the client (Controllers/Possession) shows names and cooldowns.
-- A kit = the left-click / Space attack, an optional F block, and up to three slots (named Q / E / R; keys are Keys.PossessAbility1..3).
-- Damage and heal numbers are multipliers of the unit's own def; times are seconds, distances studs.
-- Add an ability: add a Slot with a `kind` the server knows (see Possession.kinds) and put it in a kit.

local Units = require(script.Parent.Units)

export type Slot = {
	name: string, text: string, kind: string, cooldown: number,
	damage: number?, -- x def.damage (heal: x def.heal)
	radius: number?, reach: number?, range: number?, -- range: x def.range (pierce) or studs (meteor)
	stun: number?, -- s the struck cannot act
	duration: number?, -- s a buff / ward lasts
	speed: number?, -- x walk speed (warcry, brace) or studs/s (dash)
	taken: number?, -- x damage taken while the ward / brace lasts
	arrows: number?, spread: number?, -- volley: arrow count, total fan in degrees
	dist: number?, dir: string?, -- dash: studs, "back" | "forward" | "aim"
	delay: number?, -- meteor: s between the warning and the blast
	curse: number?, -- wither: x damage the cursed take
	siphon: number?, -- share of drained damage the caster heals
}

export type Kit = {
	attack: string, -- "melee" | "arrow" | "bolt" | "heal" | "drain" | "none"
	block: number?, -- x damage taken (front only) while F is held; nil = no shield
	Q: Slot?, E: Slot?, R: Slot?,
}

local Abilities = {}

Abilities.Slots = { "Q", "E", "R" }
Abilities.BlockSpeed = 0.5 -- x walk speed while the shield is up
Abilities.Stale = 0.8 -- s without a PossessMove before the unit stops (a lost heartbeat must not run it off the map)

local Roles: { [string]: Kit } = {
	Miner = { attack = "none" },
	Sword = {
		attack = "melee",
		Q = { name = "Shield Bash", kind = "bash", cooldown = 6, damage = 0.6, reach = 1.5, stun = 1.2,
			text = "Smash the foe in front: a little damage and 1.2 s stunned." },
		E = { name = "War Cry", kind = "warcry", cooldown = 14, radius = 12, duration = 5, speed = 1.25, damage = 1.2,
			text = "You and allies within 12 studs run 25% faster and hit 20% harder for 5 s." },
		R = { name = "Spin Slash", kind = "spin", cooldown = 10, radius = 4.5, damage = 1.6,
			text = "A whirl that hits everything around you for 160% damage." },
	},
	Spear = {
		attack = "melee", block = 0.3,
		Q = { name = "Shield Charge", kind = "dash", cooldown = 9, dist = 12, speed = 28, dir = "forward", damage = 0.8, stun = 0.6,
			text = "Rush forward, striking and staggering whoever you run through." },
		E = { name = "Brace", kind = "brace", cooldown = 14, duration = 4, taken = 0.5, speed = 0.8,
			text = "Plant yourself: half damage from every side for 4 s, a little slower." },
		R = { name = "Ground Slam", kind = "slam", cooldown = 12, radius = 6, damage = 1.3, stun = 1,
			text = "Pound the earth: damage and 1 s stun to enemies within 6 studs." },
	},
	Archer = {
		attack = "arrow",
		Q = { name = "Volley", kind = "volley", cooldown = 8, arrows = 5, spread = 32, damage = 0.6,
			text = "Loose a fan of five arrows toward the cursor." },
		E = { name = "Leap Back", kind = "dash", cooldown = 6, dist = 10, speed = 40, dir = "back",
			text = "Spring away from the cursor to break contact." },
		R = { name = "Piercing Shot", kind = "pierce", cooldown = 12, range = 1.35, damage = 2.2,
			text = "A long shot that passes through everything on its line for 220% damage." },
	},
	Mage = {
		attack = "bolt",
		Q = { name = "Nova", kind = "nova", cooldown = 9, radius = 8, damage = 1.2,
			text = "A burst around you; enemies are struck with the unit's blind or curse." },
		E = { name = "Blink", kind = "dash", cooldown = 7, dist = 12, speed = 90, dir = "aim",
			text = "Step through space toward the cursor." },
		R = { name = "Meteor", kind = "meteor", cooldown = 16, radius = 7, damage = 3, delay = 1.1, range = 30,
			text = "Call a meteor onto the cursor: a warning ring, then 300% damage in 7 studs." },
	},
	Healer = {
		attack = "heal",
		Q = { name = "Mend Burst", kind = "mend", cooldown = 10, radius = 12, damage = 1.6,
			text = "Heal yourself and every ally within 12 studs for 160% of a cast." },
		E = { name = "Ward", kind = "ward", cooldown = 16, radius = 12, duration = 5, taken = 0.6,
			text = "Allies within 12 studs take 40% less damage for 5 s." },
	},
	Flyer = { -- Demon's kit; the Angel overrides it below
		attack = "bolt",
		Q = { name = "Hellburst", kind = "nova", cooldown = 9, radius = 7, damage = 1.3,
			text = "A burst of fire around you: 130% damage to every enemy within 7 studs." },
		E = { name = "Swoop", kind = "dash", cooldown = 7, dist = 14, speed = 36, dir = "aim", damage = 0.8,
			text = "Dive toward the cursor, scorching whoever you pass over." },
		R = { name = "Hellfire", kind = "meteor", cooldown = 16, radius = 7, damage = 3.2, delay = 1.1, range = 28,
			text = "Call a firestorm onto the cursor: a warning ring, then 320% damage in 7 studs." },
	},
	Giant = {
		attack = "melee",
		Q = { name = "Quake", kind = "slam", cooldown = 9, radius = 8, damage = 1.4, stun = 1.2,
			text = "Slam the ground: damage and 1.2 s stun within 8 studs." },
		E = { name = "Stampede", kind = "dash", cooldown = 10, dist = 14, speed = 26, dir = "forward", damage = 1, stun = 0.6,
			text = "Charge ahead, trampling what is in the way." },
	},
}

-- Exceptions to the role kit, by unit type.
local Types: { [string]: Kit } = {
	Leech = {
		attack = "drain",
		Q = { name = "Soul Drain", kind = "drainAll", cooldown = 10, radius = 10, damage = 1.6, siphon = 0.5,
			text = "Drain every enemy within 10 studs and heal for half of it." },
		E = { name = "Wither", kind = "wither", cooldown = 14, radius = 12, duration = 6, curse = 1.3,
			text = "Enemies within 12 studs take 30% more damage from everyone for 6 s." },
	},
	Angel = {
		attack = "bolt",
		Q = { name = "Holy Nova", kind = "nova", cooldown = 9, radius = 7, damage = 1.2,
			text = "A ring of light around you: 120% damage to every enemy within 7 studs." },
		E = { name = "Benediction", kind = "ward", cooldown = 16, radius = 12, duration = 5, taken = 0.6,
			text = "Allies within 12 studs take 40% less damage for 5 s." },
		R = { name = "Heavenfall", kind = "meteor", cooldown = 16, radius = 6, damage = 2.6, delay = 1.2, range = 26,
			text = "Call light onto the cursor: a warning ring, then 260% damage in 6 studs." },
	},
	Gnasher = { attack = "melee", Q = Roles.Sword.Q, E = Roles.Sword.E, R = Roles.Sword.R }, -- Wildkin carry no shield
}

-- The kit of a unit type (every def has one: roles cover the roster).
function Abilities.of(typeId: string): Kit
	local def = Units.Defs[typeId]
	return Types[typeId] or Roles[if def then def.role else "Miner"] or Roles.Miner
end

return Abilities
