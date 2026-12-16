-- What every unit looks like. Pure data: a new unit is one entry in Looks.Units.
--
-- Bodies are flat charcoal; colour lives ONLY on a few big gear pieces (headgear, back/shield, weapon).
-- Oathbound = blue / gold / steel. Gravemark = crimson / black / sickly green (green = their weapons).
--
-- Rig space (the mini is ~3 studs tall, faces -Z, its right side is +X). A piece hangs off one body
-- part (`on`) and `at` is its CFrame relative to that part's CENTRE:
--   Head     0.8 cube            top = +0.4
--   Torso    1.05 x 1.1 x 0.55   back = +0.275 Z
--   RightArm / LeftArm  0.4 x 1.05 x 0.4   hand = -0.5 Y (the arm hangs down -Y, swings forward to -Z)
--   RightLeg / LeftLeg  0.48 x 1 x 0.48
--
-- Piece fields: on, at, size, color, shape ("Block" default, "Ball", "Cylinder", "Wedge"), neon.
-- Asset piece:  on, at, asset (key of Looks.Assets), fit (longest side in studs), tint?, fallback = { pieces }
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

-- Tool space for hand-held gear: origin in the hand, +Y runs along the tool, leaning `tilt` degrees
-- forward from "straight up the arm". Multiply by CFrame.new(0, <distance along the tool>, 0).
local function grip(tilt: number): CFrame
	return CFrame.new(0, -0.45, -0.12) * CFrame.Angles(-rad(tilt), 0, 0)
end
local function at(x: number, y: number, z: number, rx: number?, ry: number?, rz: number?): CFrame
	return CFrame.new(x, y, z) * CFrame.Angles(rad(rx or 0), rad(ry or 0), rad(rz or 0))
end

-- A bow is two limbs meeting at the left hand. It lies along the arm's Z so it stands upright when
-- the arm is raised to shoot, and is carried level at the hip otherwise.
local function bow(color: Color3, length: number): { Piece }
	local half = length / 2
	return {
		{ on = "LeftArm", size = v3(0.22, 0.22, half + 0.05), color = color, at = at(-0.05, -0.36, -half / 2, 14) },
		{ on = "LeftArm", size = v3(0.22, 0.22, half + 0.05), color = color, at = at(-0.05, -0.36, half / 2, -14) },
	}
end

local function spear(shaft: Color3, head: Color3, tint: Color3?): Piece
	return {
		on = "RightArm", asset = "Spear", fit = 4.2, at = grip(70), tint = tint,
		fallback = {
			{ on = "RightArm", size = v3(0.16, 4.2, 0.16), color = shaft, at = grip(70) * CFrame.new(0, 0.63, 0) },
			{ on = "RightArm", size = v3(0.16, 0.75, 0.42), color = head, at = grip(70) * CFrame.new(0, 2.95, 0) },
		},
	}
end

local function shield(color: Color3, tint: Color3?): Piece
	return {
		on = "LeftArm", asset = "Shield", fit = 1.7, at = at(-0.1, -0.15, -0.6), tint = tint,
		fallback = {
			{ on = "LeftArm", size = v3(1, 1.65, 0.18), color = color, at = at(-0.1, -0.15, -0.42) },
		},
	}
end

local Looks = {}

Looks.Body = rgb(30, 30, 34)
Looks.TorsoShadow = true -- one shadow caster per unit; turn off if phones struggle

-- Selection ring + anything else that is coloured by team rather than by gear.
Looks.TeamColor = { [1] = rgb(80, 150, 255), [2] = rgb(230, 60, 60) }

Looks.Ring = { radius = 1.4, inner = 1.1 }
Looks.Bars = {
	unit = { width = 2, height = 0.4, y = 2.4 }, -- y = above the root part's centre
	structure = { width = 12, height = 1.2, y = 5 }, -- y = above the structure part's top
}

-- Carried crystal chunk (Return state), by the `Carry` attribute.
Looks.Carry = { size = v3(0.45, 0.65, 0.45), Gold = rgb(255, 205, 60), Mana = rgb(80, 170, 255) }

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

local pack = at(0, 0.05, 0.48)
local onPack = at(0, 0.65, 0.5, 20, 0, 15)

local units: { [string]: Look } = {
	-- The Oathbound ---------------------------------------------------------------------------
	Delver = { -- round gold hard-cap, blue ore pack, steel pickaxe
		carryAt = onPack,
		gear = {
			{ on = "Head", shape = "Cylinder", size = v3(0.18, 1.25, 1.25), color = GOLD, at = at(0, 0.42, 0, 0, 0, 90) },
			{ on = "Head", shape = "Ball", size = v3(0.78, 0.78, 0.78), color = GOLD, at = at(0, 0.44, 0) },
			{ on = "Torso", size = v3(0.8, 0.85, 0.42), color = BLUE, at = pack },
			{ on = "RightArm", size = v3(0.16, 1.3, 0.16), color = STEEL, at = grip(40) * CFrame.new(0, 0.5, 0) },
			{ on = "RightArm", size = v3(0.2, 0.26, 1.15), color = STEEL, at = grip(40) * CFrame.new(0, 1.15, 0) },
		},
	},
	Bladesworn = { -- steel pot helm with gold fin, broad sword, blue round buckler
		gear = {
			{ on = "Head", size = v3(0.92, 0.55, 0.92), color = STEEL, at = at(0, 0.2, 0) },
			{ on = "Head", size = v3(0.18, 0.42, 0.85), color = GOLD, at = at(0, 0.62, 0) },
			{ on = "RightArm", size = v3(0.18, 1.7, 0.36), color = STEEL, at = grip(55) * CFrame.new(0, 1, 0) },
			{ on = "RightArm", size = v3(0.2, 0.16, 0.85), color = GOLD, at = grip(55) * CFrame.new(0, 0.15, 0) },
			{ on = "LeftArm", shape = "Cylinder", size = v3(0.16, 1, 1), color = BLUE, at = at(-0.1, -0.2, -0.32, 0, 90, 0) },
		},
	},
	Longbow = { -- deep pointed blue hood, long blue cloak, tall gold bow
		gear = {
			{ on = "Head", size = v3(0.94, 0.9, 0.9), color = BLUE, at = at(0, 0.06, 0.08) },
			{ on = "Head", shape = "Wedge", size = v3(0.94, 0.5, 0.9), color = BLUE, at = at(0, 0.76, 0.08) },
			{ on = "Torso", size = v3(1, 1.55, 0.14), color = BLUE, at = at(0, -0.3, 0.42, -10) },
			table.unpack(bow(GOLD, 2.7)),
		},
	},
	Bulwark = { -- tall steel tower helm with gold crest, blue cape, spear + shield
		gear = {
			{ on = "Head", size = v3(0.94, 1, 0.94), color = STEEL, at = at(0, 0.12, 0) },
			{ on = "Head", size = v3(0.18, 0.5, 0.9), color = GOLD, at = at(0, 0.82, 0) },
			{ on = "Torso", size = v3(1, 1.45, 0.14), color = BLUE, at = at(0, -0.25, 0.42, -10) },
			spear(STEEL, GOLD),
			shield(BLUE),
		},
	},

	-- The Gravemark (crooked and lopsided on purpose) ------------------------------------------
	Thrall = { -- crooked crimson head-wrap, green ore basket, crimson-headed mattock
		carryAt = onPack,
		gear = {
			{ on = "Head", size = v3(0.96, 0.42, 0.96), color = CRIMSON, at = at(0, 0.28, 0, 0, 0, 10) },
			{ on = "Torso", size = v3(0.75, 0.7, 0.45), color = GREEN, at = pack },
			{ on = "RightArm", size = v3(0.16, 1.3, 0.16), color = BLACK, at = grip(40) * CFrame.new(0, 0.5, 0) },
			{ on = "RightArm", size = v3(0.2, 0.3, 0.95), color = CRIMSON, at = grip(40) * CFrame.new(0, 1.15, -0.15) },
		},
	},
	Reaver = { -- crimson cap with two uneven swept-back horns, wide green cleaver
		gear = {
			{ on = "Head", size = v3(0.92, 0.42, 0.92), color = CRIMSON, at = at(0, 0.28, 0) },
			{ on = "Head", size = v3(0.22, 0.95, 0.22), color = CRIMSON, at = at(0.42, 0.7, 0.15, 25, 0, -25) },
			{ on = "Head", size = v3(0.22, 0.55, 0.22), color = CRIMSON, at = at(-0.42, 0.55, 0.15, 25, 0, 25) },
			{ on = "RightArm", size = v3(0.18, 1.45, 0.6), color = GREEN, at = grip(50) * CFrame.new(0, 0.8, -0.1) },
		},
	},
	Bonebow = { -- crimson cowl with a narrow ridge fin, short lopsided shroud, green bow
		gear = {
			{ on = "Head", size = v3(0.94, 0.7, 0.94), color = CRIMSON, at = at(0, 0.18, 0.06) },
			{ on = "Head", shape = "Wedge", size = v3(0.3, 0.6, 0.94), color = CRIMSON, at = at(0, 0.8, 0.06) },
			{ on = "Torso", size = v3(0.9, 0.95, 0.14), color = CRIMSON, at = at(0.12, 0.05, 0.4, -8, 0, 12) },
			table.unpack(bow(GREEN, 2.4)),
		},
	},
	Dreadguard = { -- wide crimson box helm, one green shoulder spike, torn half-cape, spear + shield
		gear = {
			{ on = "Head", size = v3(1.06, 0.95, 1.06), color = CRIMSON, at = at(0, 0.1, 0) },
			{ on = "Torso", size = v3(0.28, 0.85, 0.28), color = GREEN, at = at(0.55, 0.8, 0, 0, 0, -20) },
			{ on = "Torso", size = v3(0.7, 1.35, 0.14), color = CRIMSON, at = at(-0.18, -0.2, 0.42, -10, 0, -6) },
			spear(BLACK, GREEN),
			shield(CRIMSON, rgb(225, 120, 120)),
		},
	},
}
Looks.Units = units

return Looks
