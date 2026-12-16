-- Pooled world-space overlays: selection rings and HP bars. They are handle adornments on Terrain
-- (which sits at the origin, so their CFrame is a world CFrame): no parts, no physics, no GUI.
-- They grow with camera distance (Overlays.scaleAt) so they stay readable from far away.
--
-- Adornments are cloned from ReplicatedStorage.Assets.Templates ("Ring": CylinderHandleAdornment,
-- "Bar": BoxHandleAdornment) when that folder exists; until it does they are created in code.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Looks = require(script.Parent.UnitLooks)

local Overlays = {}

local parent: Instance = Workspace
local rings, boxes = {}, {}
local RING_ROT = CFrame.Angles(math.pi / 2, 0, 0) -- cylinder axis (Z) up

function Overlays.init(folder: Instance)
	parent = folder
end

local function make(name: string, class: string): any
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local folder = assets and assets:FindFirstChild("Templates")
	local template = folder and folder:FindFirstChild(name)
	local a = if template and template:IsA(class) then template:Clone() else Instance.new(class)
	a.Adornee = Workspace.Terrain
	a.Parent = parent
	return a
end

-- Overlay scale for something `depth` studs from the camera, in quarter steps so sizes rarely change.
function Overlays.scaleAt(depth: number): number
	return math.clamp(math.floor(depth / Looks.Overlay.near * 4 + 0.5) / 4, 1, Looks.Overlay.maxScale)
end

-- A ring is { a, radius, thickness, scale }. Sizes in world studs.
function Overlays.ring(color: Color3, radius: number, thickness: number, transparency: number?)
	local a: CylinderHandleAdornment = table.remove(rings) or make("Ring", "CylinderHandleAdornment")
	a.Height = 0.06
	a.Radius = radius
	a.InnerRadius = radius - thickness
	a.Transparency = transparency or 0
	a.Color3 = color
	a.Visible = true
	return { a = a, radius = radius, thickness = thickness, scale = 1 }
end

-- scale thickens the band (not the radius) so a far-away ring is still more than a hairline.
function Overlays.moveRing(ring, ground: Vector3, scale: number)
	if scale ~= ring.scale then
		ring.scale = scale
		ring.a.InnerRadius = math.max(ring.radius - ring.thickness * scale, 0)
	end
	ring.a.CFrame = CFrame.new(ground.X, ground.Y + 0.1, ground.Z) * RING_ROT
end

function Overlays.freeRing(ring)
	ring.a.Visible = false
	table.insert(rings, ring.a)
end

local function box(zIndex: number): BoxHandleAdornment
	local b: BoxHandleAdornment = table.remove(boxes) or make("Bar", "BoxHandleAdornment")
	b.AlwaysOnTop = true
	b.ZIndex = zIndex
	b.Visible = true
	return b
end

local function resize(bar)
	local w, h = bar.width * bar.scale, bar.height * bar.scale
	local edge = math.max(h * 0.35, 0.06) -- dark backing frame
	bar.back.Size = Vector3.new(w + edge * 2, h + edge * 2, 0.02)
	bar.fill.Size = Vector3.new(math.max(w * bar.frac, 0.01), h, 0.02)
end

-- A bar is { back, fill, width, height, frac, scale }. Sizes in world studs at scale 1.
function Overlays.bar(width: number, height: number)
	local back, fill = box(1), box(2)
	back.Color3 = Color3.fromRGB(12, 12, 15)
	back.Transparency = 0.05
	fill.Transparency = 0
	local bar = { back = back, fill = fill, width = width, height = height, frac = 1, scale = 1 }
	resize(bar)
	return bar
end

-- color defaults to red -> green by fraction.
function Overlays.setBar(bar, frac: number, color: Color3?)
	bar.frac = math.clamp(frac, 0, 1)
	bar.fill.Color3 = color or Color3.fromHSV(bar.frac * 0.33, 0.85, 0.95)
	resize(bar)
end

-- rot = the camera's rotation, so the bar faces the screen; the fill drains toward screen-left.
function Overlays.moveBar(bar, pos: Vector3, rot: CFrame, scale: number)
	if scale ~= bar.scale then
		bar.scale = scale
		resize(bar)
	end
	local cf = CFrame.new(pos) * rot
	bar.back.CFrame = cf
	bar.fill.CFrame = cf * CFrame.new(-bar.width * scale * (1 - bar.frac) / 2, 0, 0.05)
end

function Overlays.freeBar(bar)
	bar.back.Visible = false
	bar.fill.Visible = false
	table.insert(boxes, bar.back)
	table.insert(boxes, bar.fill)
end

return Overlays
