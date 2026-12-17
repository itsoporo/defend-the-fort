--!strict
-- Impact effects on the thing that was hit (Assets.Vfx.HitLight / HitHeavy / HitCrit / HitArrow via Fx).
-- Driven by the HP drop DamageText already watches, so melee, arrows, bolts and powers are all covered with the
-- true size of the blow; arrows also get a small landing effect from the Projectile event (Hits.arrow).
-- A blow that is a big share of the victim's MaxHP is drawn heavier, a huge one gets the flash as well.

local Workspace = game:GetService("Workspace")

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Fx = require(script.Parent.Fx)
local Shake = require(script.Parent.Shake)
local Stuck = require(script.Parent.Stuck)
local Looks = require(script.Parent.Parent.Render.UnitLooks)
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Game = require(Shared.Config.Game)
local Units = require(Shared.Config.Units)

local HEAVY = 0.18 -- share of MaxHP
local CRIT = 0.4
local GAP = 0.12 -- s between two light impacts in the same 5-stud patch (a big melee stays legible)
local WHITE = Color3.new(1, 1, 1)
local BLOOD = Color3.fromRGB(150, 14, 14)
local ICHOR = Color3.fromRGB(64, 8, 24) -- Gravemark bleed dark red-black
local SMOKE = Color3.fromRGB(165, 160, 152)
local STONE = Color3.fromRGB(150, 145, 135)

local Hits = {}

local rng = Random.new()
local lastLight: { [number]: number } = {}
local landed: { { pos: Vector3, at: number } } = {} -- recent arrow landings, so their damage does not play a second impact
local landedAt = 0

local function patch(pos: Vector3): number
	return math.floor(pos.X / 5) * 4096 + math.floor(pos.Z / 5)
end

-- The attacker's colour as a soft tint: the other of the two teams; Wildkin victims are hit by whichever side, so white.
local function tintFor(victimTeam: number): Color3
	local c = if victimTeam == 1 or victimTeam == 2 then Looks.TeamColor[3 - victimTeam] else nil
	return if c then c:Lerp(WHITE, 0.5) else WHITE
end

-- Arrow or bolt arriving at a point: a small spark burst, remembered so the HP drop right after is not drawn twice.
function Hits.arrow(pos: Vector3)
	Fx.play("HitArrow", CFrame.new(pos))
	landedAt = landedAt % 8 + 1
	landed[landedAt] = { pos = pos, at = os.clock() }
end

local function afterArrow(pos: Vector3, now: number): boolean
	for _, l in landed do
		if now - l.at < 0.45 and (l.pos - pos).Magnitude < 4 then
			return true
		end
	end
	return false
end

-- Blood colour of a unit (the undead faction bleeds ichor) and its body scale (root size over the base unit), so a Giant
-- gets bigger splashes and a flier is covered too: everything is drawn at the root's own position.
local function bloodOf(part: BasePart): (Color3, number)
	local def = (Units.Defs :: { [string]: { faction: string } })[tostring(part:GetAttribute("TypeId"))]
	return if def and def.faction == "Gravemark" then ICHOR else BLOOD, math.clamp(part.Size.Y / Game.UnitSize.Y, 0.75, 3)
end

-- A structure's own colour, softened toward stone, for its chips.
local function stoneOf(part: BasePart): Color3
	local parts = Stuck.visibleParts(part)
	local p = parts[1]
	return if p then p.Color:Lerp(STONE, 0.4) else STONE
end

-- Blood (or ichor) on a unit that took a blow: droplets always, a splat and a smoke puff on a heavy one.
local function bleed(pos: CFrame, color: Color3, scale: number, share: number)
	local opts: Fx.Opts = { color = color, scale = scale, count = if share >= HEAVY then 1.7 else 1 }
	Fx.play("BloodDrops", pos, opts)
	if share >= HEAVY then
		Fx.play("BloodSplat", pos, opts)
		Fx.play("Smoke", pos, { color = SMOKE, scale = scale })
	end
end

-- A unit died at `pos`: a big splash and a smoke puff (dust is Controllers/Vfx's dust_puff).
function Hits.death(pos: Vector3, root: BasePart?, typeId: string?)
	local color, scale = BLOOD, 1
	if root then
		color, scale = bloodOf(root)
	else
		local def = (Units.Defs :: { [string]: { faction: string, scale: number? } })[typeId or ""]
		if def then
			color = if def.faction == "Gravemark" then ICHOR else BLOOD
			scale = math.clamp(def.scale or 1, 0.75, 3)
		end
	end
	local cf = CFrame.new(pos + Vector3.new(0, 0.3 * scale, 0))
	Fx.play("BloodDrops", cf, { color = color, scale = scale, count = 2 })
	Fx.play("BloodSplat", cf, { color = color, scale = scale })
	Fx.play("Smoke", cf, { color = SMOKE, scale = scale })
end

-- `part` lost `damage` HP (a unit root or a structure's root part).
function Hits.hit(part: BasePart, damage: number, maxHp: number)
	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end
	local isStructure = part.Parent ~= nil and part.Parent.Name == "Structures"
	local pos: Vector3
	if isStructure then -- a spot on the body, not always the middle
		local s = part.Size
		pos = (part.CFrame * Vector3.new(rng:NextNumber(-0.35, 0.35) * s.X, rng:NextNumber(-0.05, 0.4) * s.Y, rng:NextNumber(-0.3, 0.3) * s.Z))
	else
		pos = part.Position + Vector3.new(0, 0.2, 0)
	end
	if not Fx.canPlay(pos) then
		return
	end
	local now = os.clock()
	local share = damage / math.max(maxHp, 1)
	if isStructure then
		Shake.hit(part, share) -- every blow rocks the building a little
	end
	if share < HEAVY and afterArrow(pos, now) then
		return
	end
	local team = part:GetAttribute("Team")
	local color, scale = BLOOD, 1
	if isStructure then
		color = stoneOf(part)
	else
		color, scale = bloodOf(part)
	end
	local opts: Fx.Opts = { color = tintFor(if type(team) == "number" then team else 0) }
	local face = CFrame.lookAt(pos, cam.CFrame.Position)
	if share >= HEAVY then
		Fx.play("HitHeavy", face, opts)
		if share >= CRIT then
			Fx.play("HitCrit", face, opts)
		end
		if isStructure then
			Fx.play("Chips", face, { color = color, count = 1.7 })
			Fx.play("Dust", CFrame.new(pos), { color = SMOKE })
			Fx.play("Smoke", CFrame.new(pos), { color = SMOKE, scale = 1.3 })
		else
			bleed(face, color, scale, share)
		end
		return
	end
	local key = patch(pos)
	if now - (lastLight[key] or 0) < GAP then
		return
	end
	lastLight[key] = now
	Fx.play("HitLight", face, opts)
	if isStructure then
		Fx.play("Chips", face, { color = color })
	else
		bleed(face, color, scale, share)
	end
end

return Hits
