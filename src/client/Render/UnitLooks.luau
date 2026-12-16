-- What every unit looks like. Pure data: a new unit is one entry in Looks.Units.
--
-- A unit is a plain classic R6 character: the owner's rig (Looks.RigPath) IS the look. Identity comes
-- from limb colours, the way BodyColors work on a classic avatar, plus:
--   * what it holds (pickaxe, sword, bow, spear + shield), attached at the hand end of an arm;
--   * at most ONE small hat that sits on top of the head like a hat accessory (no wider than the
--     head, never over the face).
-- Nothing may cover, wrap or thicken a limb or the torso: no armour, pads, boots, belts, capes.
--
-- Colour direction: charcoal arms, grey-tan head (so the face decal reads), torso in the faction
-- colour (Oathbound blue / Gravemark crimson) with a shade per role, legs darker, also per role.
--
-- UNITS: every size and offset here is in RIG STUDS = studs on a full-size R6 character.
-- Rig.luau multiplies them by the scale it measures from the rig asset (0.365 for the supplied one),
-- so rescaling the rig rescales the gear. Keep every side >= 0.22 rig studs (~0.08 world studs);
-- Rig.luau clamps anything thinner.
--
-- Rig space: the unit faces -Z, its right side is +X. A piece hangs off one limb (`on`) and `at` is
-- its CFrame relative to that limb's CENTRE:
--   Head     the round R6 head mesh, about 1.1 across   top = about +0.55, face = -Z
--   RightArm / LeftArm   1 x 2 x 1          hand = -1 Y (the arm hangs down -Y, swings forward to -Z)
--
-- Piece fields: on, at, size, color, shape ("Block" default, "Ball", "Cylinder", "Wedge").
-- Asset piece:  on, at, asset (key of Looks.Assets), fit (longest side, rig studs), tint?, fallback = { pieces }
--   used when the owner's model exists in ReplicatedStorage; otherwise the fallback pieces are built.
-- Look fields:  colors = { head, torso, arms, legs }, hat = one piece on the Head, held = { pieces },
--               stance = { ra, la } resting arm pitch (rad, + = forward),
--               carryAt = where a miner holds its crystal chunk, relative to the LeftArm.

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
export type Colors = { head: Color3, torso: Color3, arms: Color3, legs: Color3 }
export type Look = {
	colors: Colors,
	hat: Piece?,
	held: { Piece },
	stance: { ra: number?, la: number? }?,
	carryAt: CFrame?,
}

local rgb = Color3.fromRGB
local v3 = Vector3.new
local rad = math.rad

local GOLD, STEEL, WOOD = rgb(217, 173, 66), rgb(166, 176, 186), rgb(120, 84, 52)
local CRIMSON, BLACK, GREEN = rgb(158, 31, 36), rgb(20, 19, 23), rgb(120, 200, 60)
local HEAD, ARMS = rgb(150, 138, 122), rgb(42, 42, 47) -- grey-tan so the face reads; charcoal arms

local function grip(tilt: number): CFrame
	return CFrame.new(0, -0.9, -0.3) * CFrame.Angles(-rad(tilt), 0, 0)
end
local function at(x: number, y: number, z: number, rx: number?, ry: number?, rz: number?): CFrame
	return CFrame.new(x, y, z) * CFrame.Angles(rad(rx or 0), rad(ry or 0), rad(rz or 0))
end

-- A bow is two limbs meeting at the left fist. It lies along the arm's Z, so it stands upright when
-- the arm is held out in front (BOW_HOLD), like a classic avatar holding a tool.
local function bow(color: Color3, length: number): { Piece }
	local half = length / 2
	return {
		{ on = "LeftArm", size = v3(0.3, 0.3, half + 0.1), color = color, at = at(0, -0.75, -half / 2, 20) },
		{ on = "LeftArm", size = v3(0.3, 0.3, half + 0.1), color = color, at = at(0, -0.75, half / 2, -20) },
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
		on = "LeftArm", asset = "Shield", fit = 2.6, at = at(-0.2, -0.6, -1), tint = tint,
		fallback = {
			{ on = "LeftArm", size = v3(2.2, 3.2, 0.3), color = color, at = at(-0.2, -0.6, -0.8) },
			{ on = "LeftArm", size = v3(2.45, 0.38, 0.42), color = trim, at = at(-0.2, 0.9, -0.8) },
			{ on = "LeftArm", shape = "Ball", size = v3(0.8, 0.8, 0.8), color = trim, at = at(-0.2, -0.6, -0.95) },
		},
	}
end

-- A hat: one piece centred on top of the head. y = height of its centre above the head centre.
-- Keep it within the head's width (~1.1).
local function hat(size: Vector3, color: Color3, y: number, shape: string?): Piece
	return { on = "Head", size = size, color = color, shape = shape, at = at(0, y, 0) }
end
-- A round cap or band (a disc lying flat on the head), optionally tipped sideways by `tilt` degrees.
local function cap(height: number, color: Color3, y: number, tilt: number?): Piece
	return { on = "Head", shape = "Cylinder", size = v3(height, 1.1, 1.1), color = color, at = at(0, y, 0, 0, 0, 90 + (tilt or 0)) }
end
-- Classic tool hold: the right arm straight out in front, the tool standing up from the fist.
local TOOL_HOLD = { ra = math.pi / 2 }
local BOW_HOLD = { la = math.pi / 2 }
local function colors(torso: Color3, legs: Color3): Colors
	return { head = HEAD, torso = torso, arms = ARMS, legs = legs }
end
local function join(...: Piece | { Piece }): { Piece }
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

-- Crystal chunk a miner holds in its left hand while in the Return state, by the `Carry` attribute.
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

Looks.Default = { colors = colors(rgb(90, 90, 96), rgb(50, 50, 56)), held = {} } :: Look -- unknown TypeId

local inHand = at(0, -1.25, -0.2, 0, 20, 15) -- crystal chunk under the left hand

local units: { [string]: Look } = {
	-- The Oathbound: blue torsos ---------------------------------------------------------------
	Delver = { -- muted blue shirt, earthy brown legs, gold hard-hat dome, steel pickaxe
		colors = colors(rgb(58, 98, 150), rgb(96, 70, 46)),
		hat = hat(v3(1.05, 1.05, 1.05), GOLD, 0.42, "Ball"),
		carryAt = inHand,
		stance = TOOL_HOLD,
		held = {
			{ on = "RightArm", size = v3(0.28, 2.2, 0.28), color = WOOD, at = grip(90) * CFrame.new(0, 0.8, 0) },
			{ on = "RightArm", size = v3(0.32, 0.4, 1.7), color = STEEL, at = grip(90) * CFrame.new(0, 1.9, 0) },
		},
	},
	Bladesworn = { -- faction blue, dark navy legs, flat steel cap, broad sword
		colors = colors(rgb(43, 94, 168), rgb(24, 44, 84)),
		hat = cap(0.4, STEEL, 0.6),
		stance = TOOL_HOLD,
		held = {
			{ on = "RightArm", size = v3(0.24, 2.6, 0.45), color = STEEL, at = grip(90) * CFrame.new(0, 1.6, 0) },
			{ on = "RightArm", size = v3(0.3, 0.26, 1), color = GOLD, at = grip(90) * CFrame.new(0, 0.25, 0) },
		},
	},
	Longbow = { -- lighter blue, slate legs, pointed blue cap, tall wooden bow
		colors = colors(rgb(74, 124, 190), rgb(44, 54, 68)),
		hat = hat(v3(0.9, 0.7, 0.9), rgb(43, 94, 168), 0.88, "Wedge"),
		stance = BOW_HOLD,
		held = bow(WOOD, 4.6),
	},
	Bulwark = { -- deep blue, steel-grey legs, gold crest, spear + shield
		colors = colors(rgb(30, 68, 132), rgb(112, 120, 130)),
		hat = hat(v3(0.3, 0.7, 1), GOLD, 0.88),
		held = join(spear(STEEL, GOLD), shield(rgb(43, 94, 168), GOLD)),
	},

	-- The Gravemark: crimson torsos ------------------------------------------------------------
	Thrall = { -- dull crimson rags, brown legs, crooked black head-wrap, crude mattock
		colors = colors(rgb(122, 44, 44), rgb(80, 56, 42)),
		hat = cap(0.32, BLACK, 0.58, 10),
		carryAt = inHand,
		stance = TOOL_HOLD,
		held = {
			{ on = "RightArm", size = v3(0.28, 2.2, 0.28), color = BLACK, at = grip(90) * CFrame.new(0, 0.8, 0) },
			{ on = "RightArm", size = v3(0.32, 0.5, 1.4), color = STEEL, at = grip(90) * CFrame.new(0, 1.9, -0.2) },
		},
	},
	Reaver = { -- faction crimson, near-black maroon legs, green crest fin, wide green cleaver
		colors = colors(rgb(150, 34, 40), rgb(58, 18, 22)),
		hat = hat(v3(0.3, 0.6, 1), GREEN, 0.85),
		stance = TOOL_HOLD,
		held = {
			{ on = "RightArm", size = v3(0.28, 0.9, 0.3), color = BLACK, at = grip(90) * CFrame.new(0, 0.2, 0) },
			{ on = "RightArm", size = v3(0.26, 1.7, 0.8), color = GREEN, at = grip(90) * CFrame.new(0, 1.45, -0.15) },
		},
	},
	Bonebow = { -- lighter crimson, dark olive legs, black pointed cowl tip, green bow
		colors = colors(rgb(178, 58, 58), rgb(50, 56, 46)),
		hat = hat(v3(0.9, 0.7, 0.9), BLACK, 0.88, "Wedge"),
		stance = BOW_HOLD,
		held = bow(GREEN, 4),
	},
	Dreadguard = { -- deep crimson, black-iron legs, flat black helm top, spear + shield
		colors = colors(rgb(118, 22, 30), rgb(34, 32, 38)),
		hat = cap(0.5, BLACK, 0.65),
		held = join(spear(BLACK, GREEN), shield(CRIMSON, GREEN, rgb(225, 120, 120))),
	},
}
Looks.Units = units

return Looks
