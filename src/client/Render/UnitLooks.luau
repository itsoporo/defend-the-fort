--!strict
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
--               carryAt = where a miner holds its crystal chunk, relative to carryOn (default LeftArm;
--               "Ground" = the feet frame), clips = the Assets.Animations set it plays (Render/Clips),
--               cart = pushes the owner's cart model (Looks.Cart).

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
	carryOn: string?,
	clips: string?,
	cart: boolean?,
}

local rgb = Color3.fromRGB
local v3 = Vector3.new
local rad = math.rad

local GOLD, STEEL, WOOD = rgb(217, 173, 66), rgb(166, 176, 186), rgb(120, 84, 52)
local CRIMSON, BLACK = rgb(158, 31, 36), rgb(20, 19, 23)
local IRON, ASH, BONE_G = rgb(64, 64, 70), rgb(150, 136, 112), rgb(214, 204, 172) -- Gravemark gear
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
-- A caster's staff standing up from the fist, `length` long (its butt just below the hand), with a
-- small glowing orb on top.
local function staff(shaft: Color3, orb: Color3, length: number): { Piece }
	return {
		{ on = "RightArm", size = v3(0.26, length, 0.26), color = shaft, at = grip(90) * CFrame.new(0, length / 2 - 0.8, 0) },
		{ on = "RightArm", shape = "Ball", size = v3(0.7, 0.7, 0.7), color = orb, neon = true, at = grip(90) * CFrame.new(0, length - 0.55, 0) },
	}
end
-- Classic tool hold: the right arm straight out in front, the tool standing up from the fist.
local TOOL_HOLD: { ra: number?, la: number? } = { ra = math.pi / 2 }
local BOW_HOLD: { ra: number?, la: number? } = { la = math.pi / 2 }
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

-- A pair of wings on the back of the torso (+Z), splayed up and out: a big plate and a smaller one under it per side.
-- Flyers hover (Config.Units hover) and bob (UnitRenderer), so the wings sit still: they are drawn, not animated.
local function wings(color: Color3, trim: Color3, span: number): { Piece }
	local out: { Piece } = {}
	for _, side in { 1, -1 } do
		table.insert(out, { on = "Torso", size = v3(span, span * 1.15, 0.22), color = color, at = at(side * (0.9 + span * 0.5), 0.9, 0.85, 0, -side * 22, -side * 24) })
		table.insert(out, { on = "Torso", size = v3(span * 0.75, span * 0.7, 0.22), color = trim, at = at(side * (1.1 + span * 0.55), -0.7, 0.95, 0, -side * 26, -side * 40) })
	end
	return out
end

local Looks = {}

-- The owner's R6 rig, under ReplicatedStorage: parts "Head", "Torso", "Left Arm", "Right Arm",
-- "Left Leg", "Right Leg" (+ optional "HumanoidRootPart"). Swap or rescale it freely.
Looks.RigPath = { "Assets", "Models", "Units", "Rig" }

Looks.TorsoShadow = true -- one shadow caster per unit; turn off if phones struggle

-- Selection ring + anything else that is coloured by team rather than by gear.
Looks.TeamColor = { [1] = rgb(80, 150, 255), [2] = rgb(230, 60, 60), [3] = rgb(240, 170, 40) } -- 3 = Wildkin amber

-- Overlays, in WORLD studs. They grow with camera distance past `near` (up to `maxScale`) so they
-- stay readable from 40-120 studs away.
Looks.Overlay = { near = 40, maxScale = 3 }
Looks.Ring = { radius = 0.9, thickness = 0.22 }
Looks.PlayerRing = { radius = 3, thickness = 0.14, transparency = 0.55 } -- under the local player's ghost
-- HP bars: clones of the owner's Assets.Templates.HealthBar (BillboardGui). Width = studs + px, so
-- the bar shrinks up close but never below `px` at RTS distance. bar / name = pixel heights of the
-- bar and of the name line above it. y = studs above the top of the unit / part.
Looks.Bars = {
	unit = { studs = 0.7, px = 52, bar = 12, name = 14, y = 0.25 },
	-- structures: studs = footprint * widthPerStud, clamped; px = studs * pxPerStud. Keep / Tower: wider.
	structure = { widthPerStud = 0.5, minWidth = 2, maxWidth = 8, pxPerStud = 10, minPx = 40, bar = 12, name = 16, y = 1 },
	-- maxPx caps the width whatever the HP: the Statue is a narrow, tall stack of thick ticks (about 9) instead of a 250 px strip.
	wide = { Keep = { studs = 9, px = 120, bar = 16 }, Tower = { studs = 5, px = 70, bar = 13 }, Statue = { studs = 2, px = 100, maxPx = 100, bar = 16 } },
	hpPerSegment = 100, segmentPx = 10, maxPx = 260, -- one thick segment per 100 HP at 10 px each, up to 260 px (the Statue: 2500 HP = 25 segments)
	tickEvery = 100, -- HP per tick mark (as the owner's HealthTagger); 1000 when that would be > maxTicks
	maxTicks = 24,
	build = rgb(120, 190, 255), -- fill colour while under construction (shows Progress, not HP)
}

-- Colours relative to the local player (the owner's HealthTagger ally green / enemy red; Wildkin amber):
-- HP bar fills and the soft disc under every unit.
Looks.Side = { own = rgb(23, 255, 11), enemy = rgb(255, 0, 76), wild = rgb(255, 176, 40),
	ownFight = rgb(70, 190, 255), enemyMiner = rgb(150, 55, 75) } -- fighters wear a different ring colour than miners: your fighters cyan, their miners dull red
Looks.Disc = { radius = 0.78, transparency = 0.62 } -- soft side-coloured disc under every unit

-- Dashed rings (selection, range, power circles) and order path lines: Beams with these textures
-- (assets/overlays, made by tools/overlays/textures.py). Studs at overlay scale 1.
--   width / period: ring line width, and dash period as a multiple of it (the dash texture is 4:1)
--   speed: dash turn (texture repeats / s); flow: chevron travel along path lines
--   lift / lineLift: above the ground; zOffset: drawn this much toward the camera (no z-fighting)
Looks.Dash = {
	texture = "rbxassetid://81905538640545",
	chevron = "rbxassetid://119249848602792",
	width = 0.16, period = 4, speed = 0.12, lift = 0.12, zOffset = 0.4,
	lineWidth = 0.6, lineLift = 0.35, flow = 0.8,
}
Looks.Range = { width = 0.22, transparency = 0.35 } -- attack / tower range circle of a single selection
-- Path line + end marker colour per order type (same family as Input/Orders' click pings).
Looks.Paths = {
	Move = rgb(150, 220, 130), AttackMove = rgb(240, 90, 70), Attack = rgb(240, 90, 70),
	Gather = rgb(240, 205, 90), Build = rgb(232, 220, 190), Garrison = rgb(120, 180, 240),
	Formation = rgb(150, 220, 130), Rally = rgb(200, 225, 255),
	queued = 0.6, -- transparency of the legs after the first
}

-- The owner's mining cart, pushed by miners (pivot = ground under the rig it was staged with).
Looks.Cart = { "Assets", "Models", "Props", "MiningCart" }
-- Floor centre of the cart's tub (Ground frame, rig units), measured from the MiningCart mesh: the tub body is
-- 2.75 wide (x) x 6.0 long (z) x 2.1 tall, centred (0.14, 1.91, -5.32); its dish floor is y 1.18 and flat over
-- x +-0.5, z -1.5..+0.6 (curving up to the walls), the rim is y 2.76, the bowl runs about z -1.9..+1.7.
local inCart = at(0.14, 1.18, -5.42)

-- Crystal chunk a miner holds in its left hand while in the Return state, by the `Carry` attribute.
Looks.Carry = { size = v3(0.85, 0.75, 0.85), Gold = rgb(255, 205, 60), Mana = rgb(80, 170, 255) }
-- Where each chunk of a growing load sits, relative to carryAt (rig units, the tub's floor centre). One chunk per
-- sixth of the Fill: the first four tile the floor (diagonal pairs first, so a part-full cart is spread out), the
-- last two nest on top. Every chunk stays inside the tub (x +-1.07, z -1.9..+1.6 at chunk height, top below the
-- 0.85 rim); the jitter is small and fixed.
Looks.CarryHeap = {
	CFrame.new(0.44, 0.405, -0.87) * CFrame.Angles(0.05, 0.20, 0.04),
	CFrame.new(-0.40, 0.405, 0.83) * CFrame.Angles(-0.04, -0.15, 0.05),
	CFrame.new(-0.43, 0.405, -0.82) * CFrame.Angles(0.03, 0.10, -0.05),
	CFrame.new(0.41, 0.405, 0.88) * CFrame.Angles(-0.05, -0.22, 0.03),
	CFrame.new(0.03, 1.0, -0.46) * CFrame.Angles(0.06, 0.25, -0.04),
	CFrame.new(-0.03, 1.0, 0.44) * CFrame.Angles(-0.05, -0.18, 0.05),
}

-- One attack animation per `AttackTick`, chosen by Config.Units role. See Animations.luau.
Looks.AttackByRole = { Miner = "Swing", Sword = "Swing", Spear = "Thrust", Archer = "Bow", Mage = "Swing", Healer = "Swing", Flyer = "Swing", Giant = "Swing" }

-- The owner's Studio models (not in the Rojo tree, may be absent). path is under ReplicatedStorage.
--   axis = "long": the longest side becomes the tool's +Y, tip = the end further from the Handle part;
--                  grip = where the hand holds it, 0 = butt .. 1 = tip.
--   axis = "thin": the thinnest side faces forward (the face away from the Handle part is the front).
Looks.Assets = {
	Spear = { path = { "Assets", "Models", "Tools", "Spears", "Default" }, axis = "long", grip = 0.35 },
	Shield = { path = { "Assets", "Models", "Tools", "Shields", "Default" }, axis = "thin" },
} :: { [string]: { path: { string }, axis: string, grip: number? } }

Looks.Default = { colors = colors(rgb(90, 90, 96), rgb(50, 50, 56)), held = {} } :: Look -- unknown TypeId


local units: { [string]: Look } = {
	-- The Oathbound: blue torsos ---------------------------------------------------------------
	Delver = { -- muted blue shirt, earthy brown legs, gold hard-hat dome, steel pickaxe
		colors = colors(rgb(58, 98, 150), rgb(96, 70, 46)),
		hat = hat(v3(1.05, 1.05, 1.05), GOLD, 0.42, "Ball"),
		carryAt = inCart, carryOn = "Ground", clips = "Miner", cart = true,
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
	Lumen = { -- sky blue, ivory legs, ivory mitre, gold staff with a warm white orb
		colors = colors(rgb(86, 142, 214), rgb(228, 218, 186)),
		hat = hat(v3(0.8, 0.85, 0.3), rgb(245, 242, 230), 0.95),
		stance = TOOL_HOLD,
		held = staff(GOLD, rgb(255, 244, 190), 4.4),
	},
	Mender = { -- pale blue-white, mid-blue legs, floating gold halo, wooden staff with a mint orb
		colors = colors(rgb(196, 214, 236), rgb(58, 98, 160)),
		hat = cap(0.14, GOLD, 0.82),
		stance = TOOL_HOLD,
		held = staff(WOOD, rgb(150, 255, 180), 3.8),
	},

	-- The Gravemark: saturated crimson torsos, dark charcoal legs, gear in dark iron, ash wood and bone;
	-- sickly green only as a small accent (the Hexer's orb).
	Thrall = { -- dull crimson, charcoal legs, crooked black head-wrap, ash-and-iron mattock
		colors = colors(rgb(139, 35, 35), rgb(46, 42, 44)),
		hat = cap(0.32, BLACK, 0.58, 10),
		carryAt = inCart, carryOn = "Ground", clips = "Miner", cart = true,
		stance = TOOL_HOLD,
		held = {
			{ on = "RightArm", size = v3(0.28, 2.2, 0.28), color = ASH, at = grip(90) * CFrame.new(0, 0.8, 0) },
			{ on = "RightArm", size = v3(0.32, 0.5, 1.4), color = IRON, at = grip(90) * CFrame.new(0, 1.9, -0.2) },
		},
	},
	Reaver = { -- faction crimson, charcoal legs, bone crest fin, wide dark-iron cleaver
		colors = colors(rgb(184, 29, 36), rgb(36, 34, 38)),
		hat = hat(v3(0.3, 0.6, 1), BONE_G, 0.85),
		stance = TOOL_HOLD,
		held = {
			{ on = "RightArm", size = v3(0.28, 0.9, 0.3), color = ASH, at = grip(90) * CFrame.new(0, 0.2, 0) },
			{ on = "RightArm", size = v3(0.26, 1.7, 0.8), color = IRON, at = grip(90) * CFrame.new(0, 1.45, -0.15) },
		},
	},
	Bonebow = { -- lighter crimson, slate-charcoal legs, black pointed cowl tip, bone bow
		colors = colors(rgb(200, 48, 52), rgb(50, 48, 54)),
		hat = hat(v3(0.9, 0.7, 0.9), BLACK, 0.88, "Wedge"),
		stance = BOW_HOLD,
		held = bow(BONE_G, 4),
	},
	Dreadguard = { -- deep crimson, black-iron legs, flat black helm top, ash spear + crimson shield with iron trim
		colors = colors(rgb(130, 24, 30), rgb(30, 30, 34)),
		hat = cap(0.5, BLACK, 0.65),
		held = join(spear(ASH, IRON), shield(CRIMSON, IRON, rgb(225, 120, 120))),
	},
	Hexer = { -- wine crimson, charcoal legs, tall crooked black hat, iron staff with a sickly green orb
		colors = colors(rgb(150, 22, 48), rgb(32, 30, 34)),
		hat = { on = "Head", shape = "Cylinder", size = v3(1, 0.8, 0.8), color = BLACK, at = at(0, 1, 0, 0, 0, 98) },
		stance = TOOL_HOLD,
		held = staff(IRON, rgb(140, 230, 70), 4.4),
	},
	Leech = { -- blood crimson, charcoal legs, bone skull-cap, bone staff with a blood-red orb
		colors = colors(rgb(176, 30, 44), rgb(52, 46, 46)),
		hat = hat(v3(0.95, 0.95, 0.95), BONE_G, 0.4, "Ball"),
		stance = TOOL_HOLD,
		held = staff(BONE_G, rgb(255, 50, 70), 3.6),
	},
	-- Flyers: a plain R6 body that hovers (Config.Units hover) with a pair of wings and one head piece.
	Angel = { -- ivory torso, pale legs, a glowing halo, white wings edged in gold, a gold staff with a white orb
		colors = colors(rgb(238, 230, 200), rgb(205, 196, 168)),
		hat = { on = "Head", shape = "Cylinder", size = v3(0.12, 1.2, 1.2), color = rgb(255, 236, 150), neon = true, at = at(0, 1.0, 0, 0, 0, 90) },
		stance = TOOL_HOLD,
		held = join(wings(rgb(246, 244, 236), GOLD, 3), staff(GOLD, rgb(255, 250, 225), 3.8)),
	},
	Colossus = { -- (drawn 2.2x by Config scale) steel-blue torso, navy legs, a gold helm, a timber-handled steel war-hammer
		colors = colors(rgb(52, 88, 140), rgb(28, 44, 80)),
		hat = cap(0.5, GOLD, 0.65),
		stance = TOOL_HOLD,
		held = {
			{ on = "RightArm", size = v3(0.34, 3.4, 0.34), color = WOOD, at = grip(90) * CFrame.new(0, 1.4, 0) },
			{ on = "RightArm", size = v3(0.9, 1.1, 1.8), color = STEEL, at = grip(90) * CFrame.new(0, 3.3, 0) },
			{ on = "RightArm", size = v3(1, 0.22, 1.9), color = GOLD, at = grip(90) * CFrame.new(0, 2.7, 0) },
		},
	},

	Demon = { -- blood-crimson torso, black legs, a black crest, ragged dark wings with crimson edges, a staff with a fire orb
		colors = { head = rgb(168, 112, 100), torso = rgb(112, 18, 30), arms = rgb(36, 26, 30), legs = rgb(28, 22, 26) },
		hat = hat(v3(0.3, 0.75, 1), BLACK, 0.9),
		stance = TOOL_HOLD,
		held = join(wings(rgb(48, 16, 26), CRIMSON, 3.4), staff(IRON, rgb(255, 110, 30), 3.4)),
	},
	Gravelord = { -- (drawn 2.2x) dark crimson torso, charcoal legs, a bone crest, an ash-hafted iron great-axe topped with a skull
		colors = colors(rgb(96, 18, 26), rgb(30, 28, 32)),
		hat = hat(v3(0.35, 0.85, 1), BONE_G, 0.92),
		stance = TOOL_HOLD,
		held = {
			{ on = "RightArm", size = v3(0.32, 3.6, 0.32), color = ASH, at = grip(90) * CFrame.new(0, 1.5, 0) },
			{ on = "RightArm", shape = "Wedge", size = v3(0.3, 1.7, 1.6), color = IRON, at = grip(90) * CFrame.new(0, 3.0, -0.6) },
			{ on = "RightArm", shape = "Ball", size = v3(0.75, 0.75, 0.75), color = BONE_G, at = grip(90) * CFrame.new(0, 3.75, 0) },
		},
	},
}
-- The Wildkin (neutral camps): moss torsos, bark-brown arms, bone or amber heads, bone gear.
local MOSS, MOSS_DARK, BONE, AMBER, BARK = rgb(96, 128, 56), rgb(56, 76, 38), rgb(226, 214, 178), rgb(224, 150, 40), rgb(92, 64, 40)
units.Gnasher = { -- small fast biter: moss, amber head, bone spine-crest, jagged bone knife
	colors = { head = rgb(150, 92, 44), torso = MOSS, arms = BARK, legs = MOSS_DARK },
	hat = hat(v3(0.3, 0.55, 0.9), BONE, 0.82),
	stance = TOOL_HOLD,
	held = {
		{ on = "RightArm", size = v3(0.28, 0.7, 0.3), color = BARK, at = grip(90) * CFrame.new(0, 0.15, 0) },
		{ on = "RightArm", shape = "Wedge", size = v3(0.24, 1.5, 0.6), color = BONE, at = grip(90) * CFrame.new(0, 1.2, 0) },
	},
}
units.Thornslinger = { -- light moss, bark legs, bone head, amber leaf-hood point, bone bow
	colors = { head = BONE, torso = rgb(132, 162, 74), arms = BARK, legs = BARK },
	hat = hat(v3(0.9, 0.7, 0.9), AMBER, 0.88, "Wedge"),
	stance = BOW_HOLD,
	held = bow(BONE, 3.8),
}
units.OldTusk = { -- the den boss (drawn 1.5x by Config scale): dark moss, bone head, amber horn, bone-knobbed club
	colors = { head = BONE, torso = MOSS_DARK, arms = BARK, legs = rgb(60, 44, 30) },
	hat = { on = "Head", shape = "Wedge", size = v3(0.4, 0.7, 0.7), color = AMBER, at = at(0, 0.85, 0) },
	stance = TOOL_HOLD,
	held = {
		{ on = "RightArm", size = v3(0.4, 2.6, 0.4), color = BARK, at = grip(90) * CFrame.new(0, 1, 0) },
		{ on = "RightArm", shape = "Ball", size = v3(1.1, 1.1, 1.1), color = BONE, at = grip(90) * CFrame.new(0, 2.4, 0) },
	},
}
-- Every ground fighter shares the owner's published Run clip (Rig.PUBLISHED "Common/Run"); miners keep their own Miner set, flyers hover.
for id, look in units do
	if not look.clips and id ~= "Angel" and id ~= "Demon" then
		look.clips = "Common"
	end
end
Looks.Units = units

return Looks
