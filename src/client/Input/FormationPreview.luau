--!strict
-- The hold-F formation preview: one filled disc (soft edge) per unit on the ground at its target slot,
-- around the mouse's ground point, plus a faint outline of the formation's footprint. Discs are pooled
-- CylinderHandleAdornments (Render/Overlays) and glide to their slots; nothing is created per frame
-- except when the unit count grows. Slots come from Shared/Formations, the same module the server uses.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Formations = require(ReplicatedStorage.Shared.Formations)
local Overlays = require(script.Parent.Parent.Render.Overlays)
local Looks = require(script.Parent.Parent.Render.UnitLooks)

local DISC_RADIUS = 0.7 -- studs
local FEATHER = 0.3 -- soft outer band of each disc
local OUTLINE_PAD = 1.4
local GLIDE = 22 -- 1 / s: how fast a disc catches up with its slot

type Disc = { core: Overlays.Ring, feather: Overlays.Ring, at: Vector3? }

local discs: { Disc } = {}
local slots: { Vector2 } = {}
local lo, hi = Vector2.zero, Vector2.zero
local cacheKey = ""
local outline: Part?
local outlineStroke: UIStroke
local outlineFill: Frame
local outlineCorner: UICorner

local Preview = {}

local function makeOutline(): Part
	local part = Instance.new("Part")
	part.Name = "FormationOutline"
	part.Anchored, part.CanCollide, part.CanQuery, part.CanTouch, part.CastShadow = true, false, false, false, false
	part.Transparency = 1
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Top
	gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	gui.CanvasSize = Vector2.new(256, 256)
	gui.LightInfluence = 0
	outlineFill = Instance.new("Frame")
	outlineFill.Size = UDim2.fromScale(1, 1)
	outlineFill.BackgroundTransparency = 0.9
	outlineCorner = Instance.new("UICorner")
	outlineCorner.Parent = outlineFill
	outlineStroke = Instance.new("UIStroke")
	outlineStroke.Thickness = 5
	outlineStroke.Transparency = 0.55
	outlineStroke.Parent = outlineFill
	outlineFill.Parent = gui
	gui.Parent = part
	return part
end

function Preview.hide()
	for _, d in discs do
		Overlays.freeRing(d.core)
		Overlays.freeRing(d.feather)
	end
	table.clear(discs)
	cacheKey = ""
	if outline then
		outline.Parent = nil
	end
end

-- Draws `n` slots of `kind` around the ground point `centre`, facing team `team`'s way (nil centre = hidden).
function Preview.update(team: number, kind: string, n: number, perRow: number, gap: number, centre: Vector3?, dt: number)
	if not centre or n == 0 then
		Preview.hide()
		return
	end
	local color = Looks.TeamColor[team]
	local key = `{kind}|{n}|{perRow}|{gap}`
	if key ~= cacheKey then
		cacheKey = key
		slots = Formations.slots(kind, n, perRow, gap)
		lo, hi = Formations.bounds(slots)
		while #discs > n do
			local d = table.remove(discs) :: Disc
			Overlays.freeRing(d.core)
			Overlays.freeRing(d.feather)
		end
		while #discs < n do
			table.insert(discs, {
				core = Overlays.ring(color, DISC_RADIUS, DISC_RADIUS, 0.25),
				feather = Overlays.ring(color, DISC_RADIUS + FEATHER, FEATHER, 0.65),
				at = nil,
			})
		end
	end
	local part = outline
	if not part then
		part = makeOutline()
		outline = part
	end
	assert(part)
	outlineStroke.Color, outlineFill.BackgroundColor3 = color, color
	outlineCorner.CornerRadius = if kind == "Circle" then UDim.new(0.5, 0) else UDim.new(0, 18)
	local forward = Vector3.new(if team == 1 then 1 else -1, 0, 0) -- as the server: team 1 faces +X
	local k = 1 - math.exp(-GLIDE * dt)
	for i, d in discs do
		local s = slots[i]
		local target = centre - forward * s.Y + Vector3.zAxis * s.X
		local at = if d.at then d.at:Lerp(target, k) else target
		d.at = at
		Overlays.moveRing(d.core, at, 1)
		Overlays.moveRing(d.feather, at, 1)
	end
	local mid = centre - forward * ((lo.Y + hi.Y) / 2) + Vector3.zAxis * ((lo.X + hi.X) / 2)
	local size = Vector3.new(hi.Y - lo.Y + OUTLINE_PAD * 2, 0.05, hi.X - lo.X + OUTLINE_PAD * 2)
	if part.Size ~= size then
		part.Size = size
	end
	part.CFrame = CFrame.new(mid.X, 0.12, mid.Z)
	part.Parent = workspace
end

return Preview
