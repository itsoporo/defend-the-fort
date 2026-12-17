--!strict
-- Hover and selection plates on the ground. A unit already has a soft disc (Overlays.ring), so for a unit this
-- only restyles that disc: round, larger and brighter when hovered or selected. A structure, wall or other obstacle
-- gets a square plate the size of its footprint (one pooled BoxHandleAdornment on Terrain per plated part).

local Overlays = require(script.Parent.Overlays)
local Looks = require(script.Parent.UnitLooks)

export type State = "base" | "hover" | "select"

local Underplates = {}

local SOFT_WHITE = Color3.fromRGB(236, 236, 230) -- hovering your own: soft white; an enemy keeps its red
local HOVER_RADIUS, SELECT_RADIUS = 0.95, 1.05
local HOVER_ALPHA, SELECT_ALPHA = 0.35, 0.45
local PLATE_HOVER_T, PLATE_SELECT_T = 0.78, 0.65 -- a structure plate covers a lot of ground (the keep is 30 x 26): much fainter than a unit disc
local PAD, THICK, LIFT = 0.8, 0.12, 0.1 -- studs the plate overhangs the footprint; its height; above the ground

local parent: Instance = workspace
local pool: { BoxHandleAdornment } = {}
local active: { [BasePart]: BoxHandleAdornment } = {}

function Underplates.init(folder: Instance)
	parent = folder
end

-- The disc under a unit. `side` is its own / enemy / wild colour, `team` colour marks a selected unit.
function Underplates.disc(ring: Overlays.Ring, state: State, side: Color3, team: Color3)
	if state == "select" then
		Overlays.restyleRing(ring, team, SELECT_RADIUS, SELECT_ALPHA)
	elseif state == "hover" then
		Overlays.restyleRing(ring, if side == Looks.Side.own then SOFT_WHITE else side, HOVER_RADIUS, HOVER_ALPHA)
	else
		Overlays.restyleRing(ring, side, Looks.Disc.radius, Looks.Disc.transparency)
	end
end

local function place(plate: BoxHandleAdornment, part: BasePart)
	local _, yaw = part.CFrame:ToOrientation()
	plate.Size = Vector3.new(part.Size.X + PAD, THICK, part.Size.Z + PAD)
	plate.CFrame = CFrame.new(part.Position.X, LIFT, part.Position.Z) * CFrame.Angles(0, yaw, 0)
end

-- Plate under a structure / obstacle; "base" removes it.
function Underplates.plate(part: BasePart, state: State, side: Color3, team: Color3)
	local plate = active[part]
	if state == "base" then
		if plate then
			plate.Visible = false
			table.insert(pool, plate)
			active[part] = nil
		end
		return
	end
	if not plate then
		plate = table.remove(pool)
		if not plate then
			local made = Instance.new("BoxHandleAdornment")
			made.Adornee = workspace.Terrain
			made.ZIndex = 1
			made.Parent = parent
			plate = made
		end
		active[part] = plate
	end
	assert(plate)
	plate.Color3 = if state == "select" then team elseif side == Looks.Side.own then SOFT_WHITE else side
	plate.Transparency = if state == "select" then PLATE_SELECT_T else PLATE_HOVER_T
	plate.Visible = true
	place(plate, part) -- a structure can rise or be rotated while built: placed on every call
end

return Underplates
