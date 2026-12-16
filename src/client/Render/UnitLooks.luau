-- What every unit looks like. Pure data: a new unit is one entry in Looks.Units.
--
-- The body is the owner's R6 rig (Looks.RigPath), recoloured flat charcoal. Colour lives ONLY on gear:
-- big shapes first (headgear, back/shield, weapon), then a moderate detail layer (visor, shoulders,
-- belt, tabard, boots/gauntlets, guard/pommel, boss). Keep a unit to 16-20 parts including the 6 limbs.
-- Oathbound = blue / gold / steel. Gravemark = crimson / black / sickly green (green = their weapons).
--
-- UNITS: every gear size and offset here is in RIG STUDS = studs on a full-size R6 character.
-- Rig.luau multiplies them by the scale it measures from the rig asset (0.365 for the supplied one),
-- so rescaling the rig rescales the gear. Keep every side >= 0.22 rig studs (~0.08 world studs);
-- Rig.luau clamps anything thinner.
--
-- Rig space: the unit faces -Z, its right side is +X. A piece hangs off one limb (`on`) and `at` is
-- its CFrame relative to that limb's CENTRE:
--   Head     1.25 cube (the R6 head mesh)   top = +0.625, face = -0.625 Z
--   Torso    2 x 2 x 1                      back = +0.5 Z
--   RightArm / LeftArm   1 x 2 x 1          hand = -1 Y (the arm hangs down -Y, swings forward to -Z)
--   RightLeg / LeftLeg   1 x 2 x 1          sole = -1 Y
--
-- Piece fields: on, at, size, color, shape ("Block" default, "Ball", "Cylinder", "Wedge"), neon.
-- Asset piece:  on, at, asset (key of Looks.Assets), fit (longest side, rig studs), tint?, fallback = { pieces }
--   used when the owner's model exists in ReplicatedStorage; otherwise the fallback pieces are built.
-- Look fields:  gear = { pieces }, stance = { ra, la } resting arm pitch (rad, + = forward),
--               carryAt = where the carried crystal chunk sits on the Torso (miners).

export type Piece = {
	on: string,
	at: CFrame,
	size: Vector3?,
	color: Color3?,
	shape: string?,
	neon: boolean?,
	asset: string?,
	fit: number?,
	tint: Color3?,
	fallback: { Piece }?,
}
export type Look = { gear: { Piece }, stance: { ra: number?, la: number? }?, carryAt: CFrame? }

local rgb = Color3.fromRGB
local v3 = Vector3.new
local rad = math.rad

local BLUE, GOLD, STEEL = rgb(43, 94, 168), rgb(217, 173, 66), rgb(166, 176, 186)
local CRIMSON, BLACK, GREEN = rgb(158, 31, 36), rgb(20, 19, 23), rgb(120, 200, 60)
local LAMP, EYE, SKY = rgb(255, 225, 120), rgb(150, 255, 70), rgb(120, 190, 255)

-- Tool space for hand-held gear: origin in the hand, +Y runs along the tool, leaning `tilt` degrees
-- forward from "straight up the arm". Multiply by CFrame.new(0, <distance along the tool>, 0).
local function grip(tilt: number): CFrame
	return CFrame.new(0, -0.9, -0.3) * CFrame.Angles(-rad(tilt), 0, 0)
end
local function at(x: number, y: number, z: number, rx: number?, ry: number?, rz: number?): CFrame
	return CFrame.new(x, y, z) * CFrame.Angles(rad(rx or 0), rad(ry or 0), rad(rz or 0))
end

-- A bow is two limbs meeting at the left hand. It lies along the arm's Z so it stands upright when
-- the arm is raised to shoot, and is carried level at the hip otherwise.
local function bow(color: Color3, length: number): { Piece }
	local half = length / 2
	return {
		{ on = "LeftArm", size = v3(0.4, 0.4, half + 0.1), color = color, at = at(-0.1, -0.72, -half / 2, 14) },
		{ on = "LeftArm", size = v3(0.4, 0.4, half + 0.1), color = color, at = at(-0.1, -0.72, half / 2, -14) },
	}
end

local function spear(shaft: Color3, head: Color3, tint: Color3?): Piece
	return {
		on = "RightArm", asset = "Spear", fit = 7, at = grip(70), tint = tint,
		fallback = {
			{ on = "RightArm", size = v3(0.3, 7, 0.3), color = shaft, at = grip(70) * CFrame.new(0, 1.05, 0) },
			{ on = "RightArm", size = v3(0.3, 1.2, 0.75), color = head, at = grip(70) * CFrame.new(0, 4.9, 0) },
			{ on = "RightArm", size = v3(0.55, 0.32, 0.55), color = head, at = grip(70) * CFrame.new(0, 4.2, 0) },
		},
	}
end

local function shield(color: Color3, trim: Color3, tint: Color3?): Piece
	return {
		on = "LeftArm", asset = "Shield", fit = 2.9, at = at(-0.2, -0.3, -1), tint = tint,
		fallback = {
			{ on = "LeftArm", size = v3(2.2, 3.2, 0.3), color = color, at = at(-0.2, -0.3, -0.8) },
			{ on = "LeftArm", size = v3(2.45, 0.38, 0.42), color = trim, at = at(-0.2, 1.2, -0.8) },
			{ on = "LeftArm", shape = "Ball", size = v3(0.8, 0.8, 0.8), color = trim, at = at(-0.2, -0.3, -0.95) },
		},
	}
end

-- Detail layer. Each returns one piece or a list; gear(...) flattens them.
local function both(limb: string, size: Vector3, color: Color3, y: number): { Piece }
	return {
		{ on = "Right" .. limb, size = size, color = color, at = at(0, y, 0) },
		{ on = "Left" .. limb, size = size, color = color, at = at(0, y, 0) },
	}
end
local function shoulders(color: Color3): { Piece }
	return both("Arm", v3(1.2, 0.55, 1.2), color, 0.8)
end
local function gauntlets(color: Color3): { Piece }
	return both("Arm", v3(1.12, 0.45, 1.12), color, -0.7)
end
local function boots(color: Color3): { Piece }
	return both("Leg", v3(1.12, 0.55, 1.16), color, -0.73)
end
local function belt(color: Color3): Piece
	return { on = "Torso", size = v3(2.1, 0.36, 1.1), color = color, at = at(0, -0.78, 0) }
end
local function tabard(color: Color3): Piece -- front panel hanging over the legs
	return { on = "Torso", size = v3(1.1, 2.3, 0.22), color = color, at = at(0, -0.55, -0.6) }
end
-- Glowing eye slit. z = how far in front of the head centre (the helm's face; bare head = 0.64).
local function visor(color: Color3, z: number, w: number?, h: number?, y: number?): Piece
	return { on = "Head", neon = true, size = v3(w or 0.9, h or 0.22, 0.22), color = color, at = at(0, y or 0.08, -z) }
end

local function gear(...: Piece | { Piece }): { Piece }
	local out: { Piece } = {}
	for _, item in { ... } do
		if (item :: any).on then
			table.insert(out, item :: Piece)
		else
			table.move(item :: { Piece }, 1, #(item :: { Piece }), #out + 1, out)
		end
	end
	return out
end

local Looks = {}

-- The owner's R6 rig, under ReplicatedStorage: parts "Head", "Torso", "Left Arm", "Right Arm",
-- "Left Leg", "Right Leg" (+ optional "HumanoidRootPart"). Swap or rescale it freely.
Looks.RigPath = { "Assets", "Models", "Units", "Rig" }

Looks.Body = rgb(30, 30, 34)
-- Faint faction tint on the torso only (by Config.Units faction). Remove an entry for plain charcoal.
Looks.TorsoTint = { Oathbound = rgb(30, 38, 58), Gravemark = rgb(56, 28, 31) }
Looks.TorsoShadow = true -- one shadow caster per unit; turn off if phones struggle

-- Selection ring + anything else that is coloured by team rather than by gear.
Looks.TeamColor = { [1] = rgb(80, 150, 255), [2] = rgb(230, 60, 60) }

-- Overlays, in WORLD studs. They grow with camera distance past `near` (up to `maxScale`) so they
-- stay readable from 40-120 studs away.
Looks.Overlay = { near = 40, maxScale = 3 }
Looks.Ring = { radius = 0.9, thickness = 0.16 }
Looks.PlayerRing = { radius = 3, thickness = 0.14, transparency = 0.55 } -- under the local player's ghost
Looks.Bars = {
	unit = { width = 1.6, height = 0.22, y = 0.75 }, -- y = above the top of the root part
	-- structure bar: width = footprint * widthPerStud, clamped; y = above the top of the part
	structure = { widthPerStud = 0.5, minWidth = 2, maxWidth = 8, heightPerWidth = 0.1, y = 1.5 },
	build = rgb(120, 190, 255), -- fill colour while under construction (shows Progress, not HP)
}

-- Carried crystal chunk (Return state), by the `Carry` attribute.
Looks.Carry = { size = v3(0.8, 1.1, 0.8), Gold = rgb(255, 205, 60), Mana = rgb(80, 170, 255) }

-- One attack animation per `AttackTick`, chosen by Config.Units role. See Animations.luau.
Looks.AttackByRole = { Miner = "Swing", Sword = "Swing", Spear = "Thrust", Archer = "Bow" }

-- The owner's Studio models (not in the Rojo tree, may be absent). path is under ReplicatedStorage.
--   axis = "long": the longest side becomes the tool's +Y, tip = the end further from the Handle part;
--                  grip = where the hand holds it, 0 = butt .. 1 = tip.
--   axis = "thin": the thinnest side faces forward (the face away from the Handle part is the front).
Looks.Assets = {
	Spear = { path = { "Assets", "Models", "Tools", "Spears", "Default" }, axis = "long", grip = 0.35 },
	Shield = { path = { "Assets", "Models", "Tools", "Shields", "Default" }, axis = "thin" },
}

Looks.Default = { gear = {} } :: Look -- unknown TypeId: bare body

local pack = at(0, 0.1, 0.9)
local onPack = at(0, 1.2, 0.9, 20, 0, 15)

-- Budget: 6 limbs + at most ~14 gear parts (16-20 per unit).
local units: { [string]: Look } = {
	-- The Oathbound ---------------------------------------------------------------------------
	Delver = { -- round gold hard-cap with a lamp, blue ore pack and apron, steel pickaxe
		carryAt = onPack,
		gear = gear(
			{ on = "Head", shape = "Cylinder", size = v3(0.3, 1.9, 1.9), color = GOLD, at = at(0, 0.62, 0, 0, 0, 90) },
			{ on = "Head", shape = "Ball", size = v3(1.2, 1.2, 1.2), color = GOLD, at = at(0, 0.68, 0) },
			{ on = "Head", neon = true, size = v3(0.4, 0.32, 0.22), color = LAMP, at = at(0, 0.95, -0.6) },
			{ on = "Torso", size = v3(1.5, 1.6, 0.75), color = BLUE, at = pack },
			{ on = "Torso", size = v3(1.5, 1.3, 0.22), color = BLUE, at = at(0, -1, -0.6) }, -- apron
			belt(GOLD),
			gauntlets(STEEL),
			boots(STEEL),
			{ on = "RightArm", size = v3(0.3, 2.4, 0.3), color = STEEL, at = grip(40) * CFrame.new(0, 0.9, 0) },
			{ on = "RightArm", size = v3(0.36, 0.45, 2), color = STEEL, at = grip(40) * CFrame.new(0, 2.1, 0) }
		),
	},
	Bladesworn = { -- steel pot helm with gold fin, blue tabard, broad sword, blue round buckler
		gear = gear(
			{ on = "Head", size = v3(1.42, 0.85, 1.42), color = STEEL, at = at(0, 0.3, 0) },
			{ on = "Head", size = v3(0.3, 0.65, 1.3), color = GOLD, at = at(0, 0.95, 0) },
			visor(SKY, 0.72, 0.9, 0.22, 0.12),
			shoulders(STEEL),
			tabard(BLUE),
			belt(GOLD),
			boots(STEEL),
			{ on = "RightArm", size = v3(0.3, 3.1, 0.65), color = STEEL, at = grip(55) * CFrame.new(0, 1.9, 0) },
			{ on = "RightArm", size = v3(0.36, 0.3, 1.5), color = GOLD, at = grip(55) * CFrame.new(0, 0.3, 0) },
			{ on = "RightArm", shape = "Ball", size = v3(0.5, 0.5, 0.5), color = GOLD, at = grip(55) * CFrame.new(0, -0.35, 0) },
			{ on = "LeftArm", shape = "Cylinder", size = v3(0.3, 1.9, 1.9), color = BLUE, at = at(-0.2, -0.4, -0.7, 0, 90, 0) },
			{ on = "LeftArm", shape = "Ball", size = v3(0.65, 0.65, 0.65), color = GOLD, at = at(-0.2, -0.4, -0.85) }
		),
	},
	Longbow = { -- deep pointed blue hood and mantle, long cloak, gold bow, quiver
		gear = gear(
			{ on = "Head", size = v3(1.45, 1.4, 1.4), color = BLUE, at = at(0, 0.1, 0.12) },
			{ on = "Head", shape = "Wedge", size = v3(1.45, 0.8, 1.4), color = BLUE, at = at(0, 1.2, 0.12) },
			{ on = "Torso", size = v3(3, 0.45, 1.4), color = BLUE, at = at(0, 0.9, 0) }, -- mantle over the shoulders
			{ on = "Torso", size = v3(1.9, 2.9, 0.25), color = BLUE, at = at(0, -0.6, 0.78, -10) },
			{ on = "Torso", size = v3(0.55, 1.8, 0.55), color = GOLD, at = at(0.45, 0.45, 1.1, 0, 0, -25) }, -- quiver
			belt(GOLD),
			gauntlets(GOLD),
			boots(BLUE),
			bow(GOLD, 4.6)
		),
	},
	Bulwark = { -- tall steel tower helm with gold crest and lit visor, blue cape, spear + shield
		gear = gear(
			{ on = "Head", size = v3(1.45, 1.55, 1.45), color = STEEL, at = at(0, 0.18, 0) },
			{ on = "Head", size = v3(0.3, 0.8, 1.4), color = GOLD, at = at(0, 1.3, 0) },
			visor(SKY, 0.74, 1, 0.24, 0.22),
			{ on = "Torso", size = v3(1.9, 2.7, 0.25), color = BLUE, at = at(0, -0.5, 0.78, -10) },
			belt(GOLD),
			spear(STEEL, GOLD),
			shield(BLUE, GOLD)
		),
	},

	-- The Gravemark (crooked and lopsided on purpose) ------------------------------------------
	Thrall = { -- crooked crimson head-wrap with a tail, green ore basket, rags, crimson mattock
		carryAt = onPack,
		gear = gear(
			{ on = "Head", size = v3(1.48, 0.65, 1.48), color = CRIMSON, at = at(0, 0.42, 0, 0, 0, 10) },
			{ on = "Head", size = v3(0.35, 1.1, 0.25), color = CRIMSON, at = at(0.45, -0.15, 0.75, -15, 0, 12) }, -- wrap tail
			visor(EYE, 0.64, 0.8, 0.22, 0),
			{ on = "Torso", size = v3(1.4, 1.3, 0.8), color = GREEN, at = pack },
			{ on = "Torso", size = v3(2.5, 0.36, 1.12), color = CRIMSON, at = at(0, 0.2, 0, 0, 0, 38) }, -- basket strap
			{ on = "Torso", size = v3(1.3, 1.3, 0.22), color = CRIMSON, at = at(0.15, -1.25, -0.6, 0, 0, 6) }, -- loincloth
			{ on = "LeftArm", size = v3(1.12, 0.42, 1.12), color = GREEN, at = at(0, -0.7, 0) }, -- one shackle
			{ on = "RightArm", size = v3(0.3, 2.4, 0.3), color = BLACK, at = grip(40) * CFrame.new(0, 0.9, 0) },
			{ on = "RightArm", size = v3(0.36, 0.55, 1.7), color = CRIMSON, at = grip(40) * CFrame.new(0, 2.1, -0.25) }
		),
	},
	Reaver = { -- crimson cap with two uneven bent horns, one spiked pauldron, sash, hooked green cleaver
		gear = gear(
			{ on = "Head", size = v3(1.42, 0.65, 1.42), color = CRIMSON, at = at(0, 0.42, 0) },
			{ on = "Head", size = v3(0.45, 1, 0.45), color = CRIMSON, at = at(0.7, 0.95, 0.08, 10, 0, -35) },
			{ on = "Head", size = v3(0.34, 1, 0.34), color = CRIMSON, at = at(1, 1.7, 0.32, 35, 0, -5) },
			{ on = "Head", size = v3(0.45, 0.75, 0.45), color = CRIMSON, at = at(-0.7, 0.88, 0.08, 10, 0, 35) },
			{ on = "Head", size = v3(0.34, 0.65, 0.34), color = CRIMSON, at = at(-0.92, 1.38, 0.25, 35, 0, 5) },
			visor(EYE, 0.64, 0.9, 0.22, 0),
			{ on = "RightArm", size = v3(1.25, 0.6, 1.25), color = CRIMSON, at = at(0.05, 0.8, 0) },
			{ on = "RightArm", size = v3(0.36, 0.9, 0.36), color = GREEN, at = at(0.4, 1.4, 0, 0, 0, -25) }, -- pauldron spike
			{ on = "Torso", size = v3(2.12, 0.48, 1.12), color = CRIMSON, at = at(0, -0.72, 0, 0, 0, 8) }, -- sash
			boots(CRIMSON),
			{ on = "RightArm", size = v3(0.32, 1.1, 0.36), color = BLACK, at = grip(50) * CFrame.new(0, 0.2, 0) },
			{ on = "RightArm", size = v3(0.32, 2.1, 1.1), color = GREEN, at = grip(50) * CFrame.new(0, 1.75, -0.2) },
			{ on = "RightArm", size = v3(0.32, 0.55, 0.65), color = GREEN, at = grip(50) * CFrame.new(0, 2.75, -0.9) } -- hook
		),
	},
	Bonebow = { -- crimson cowl with a ridge fin and green eyes, lopsided shroud, green bow, quiver
		gear = gear(
			{ on = "Head", size = v3(1.45, 1.1, 1.45), color = CRIMSON, at = at(0, 0.28, 0.1) },
			{ on = "Head", shape = "Wedge", size = v3(0.5, 0.95, 1.45), color = CRIMSON, at = at(0, 1.25, 0.1) },
			visor(EYE, 0.66, 0.85, 0.22, -0.08),
			{ on = "Torso", size = v3(1.7, 1.8, 0.25), color = CRIMSON, at = at(0.2, 0.1, 0.75, -8, 0, 12) },
			{ on = "Torso", size = v3(0.55, 1.6, 0.55), color = GREEN, at = at(-0.55, 0.55, 1.05, 0, 0, 25) }, -- quiver
			{ on = "LeftArm", size = v3(1.25, 0.55, 1.25), color = CRIMSON, at = at(-0.05, 0.8, 0) }, -- one pauldron
			belt(CRIMSON),
			{ on = "RightArm", size = v3(1.12, 0.45, 1.12), color = GREEN, at = at(0, -0.7, 0) }, -- one bracer
			boots(CRIMSON),
			bow(GREEN, 4)
		),
	},
	Dreadguard = { -- wide crimson box helm with a lit grate, green shoulder spike, torn half-cape, spear + shield
		gear = gear(
			{ on = "Head", size = v3(1.65, 1.5, 1.65), color = CRIMSON, at = at(0, 0.15, 0) },
			visor(EYE, 0.84, 0.26, 0.95, 0.15), -- upright slit
			{ on = "Torso", size = v3(0.5, 1.5, 0.5), color = GREEN, at = at(1, 1.45, 0, 0, 0, -20) },
			{ on = "Torso", size = v3(1.3, 2.5, 0.25), color = CRIMSON, at = at(-0.35, -0.4, 0.78, -10, 0, -6) },
			belt(CRIMSON),
			spear(BLACK, GREEN),
			shield(CRIMSON, GREEN, rgb(225, 120, 120))
		),
	},
}
Looks.Units = units

return Looks
