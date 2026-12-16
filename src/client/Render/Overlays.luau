-- Pooled world-space overlays: selection rings and HP bars. They are handle adornments on Terrain
-- (which sits at the origin, so their CFrame is a world CFrame): no parts, no physics, no GUI.

local Workspace = game:GetService("Workspace")

local Looks = require(script.Parent.UnitLooks)

local Overlays = {}

local parent: Instance = Workspace
local rings, boxes = {}, {}
local RING_ROT = CFrame.Angles(math.pi / 2, 0, 0) -- cylinder axis (Z) up

function Overlays.init(folder: Instance)
	parent = folder
end

function Overlays.ring(color: Color3): CylinderHandleAdornment
	local ring: CylinderHandleAdornment = table.remove(rings)
	if not ring then
		ring = Instance.new("CylinderHandleAdornment")
		ring.Adornee = Workspace.Terrain
		ring.Height = 0.12
		ring.Radius = Looks.Ring.radius
		ring.InnerRadius = Looks.Ring.inner
		ring.Transparency = 0
		ring.Parent = parent
	end
	ring.Color3 = color
	ring.Visible = true
	return ring
end

function Overlays.moveRing(ring: CylinderHandleAdornment, ground: Vector3)
	ring.CFrame = CFrame.new(ground.X, ground.Y + 0.12, ground.Z) * RING_ROT
end

function Overlays.freeRing(ring: CylinderHandleAdornment)
	ring.Visible = false
	table.insert(rings, ring)
end

local function box(zIndex: number): BoxHandleAdornment
	local b: BoxHandleAdornment = table.remove(boxes)
	if not b then
		b = Instance.new("BoxHandleAdornment")
		b.Adornee = Workspace.Terrain
		b.AlwaysOnTop = true
		b.Parent = parent
	end
	b.ZIndex = zIndex
	b.Visible = true
	return b
end

-- A bar is { back, fill, width, height, frac }.
function Overlays.bar(width: number, height: number)
	local back, fill = box(1), box(2)
	back.Color3 = Color3.fromRGB(15, 15, 18)
	back.Transparency = 0.05
	back.Size = Vector3.new(width + 0.3, height + 0.3, 0.02) -- dark backing frame
	fill.Transparency = 0
	return { back = back, fill = fill, width = width, height = height, frac = 1 }
end

function Overlays.setBar(bar, frac: number)
	frac = math.clamp(frac, 0, 1)
	bar.frac = frac
	bar.fill.Size = Vector3.new(math.max(bar.width * frac, 0.01), bar.height, 0.02)
	bar.fill.Color3 = Color3.fromHSV(frac * 0.33, 0.85, 0.95) -- red -> green
end

-- rot = the camera's rotation, so the bar faces the screen; the fill drains toward screen-left.
function Overlays.moveBar(bar, pos: Vector3, rot: CFrame)
	local cf = CFrame.new(pos) * rot
	bar.back.CFrame = cf
	bar.fill.CFrame = cf * CFrame.new(-bar.width * (1 - bar.frac) / 2, 0, 0.05)
end

function Overlays.freeBar(bar)
	bar.back.Visible = false
	bar.fill.Visible = false
	table.insert(boxes, bar.back)
	table.insert(boxes, bar.fill)
end

return Overlays
