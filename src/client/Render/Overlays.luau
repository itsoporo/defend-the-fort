--!strict
-- Pooled overlays: rings on the ground (selection, side disc) and HP bars.
--
-- Rings are CylinderHandleAdornments on Terrain (which sits at the origin, so their CFrame is a
-- world CFrame), cloned from ReplicatedStorage.Assets.Templates.Ring when it exists. They grow with
-- camera distance (Overlays.scaleAt) so they stay readable from far away.
--
-- HP bars are clones of the owner's Assets.Templates.HealthBar (BillboardGui, from his HealthTagger):
-- Fill coloured by side, InbetweenFill = a trailing chip that eases down 0.5 s after a 0.1 s delay,
-- a tick every 100 HP (Templates.HealthTick), Top.UnitName / Top.Level. A bar follows its adornee
-- by itself, so nothing moves it per frame; only bars whose chip is moving are touched.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Looks = require(script.Parent.UnitLooks)

local Overlays = {}

export type Ring = { a: CylinderHandleAdornment, radius: number, thickness: number, scale: number }
export type BarSpec = { studs: number, px: number, bar: number, name: number }
export type Bar = {
	gui: BillboardGui,
	fill: Frame,
	chip: Frame,
	ticks: Frame,
	tickList: { GuiObject },
	name: TextLabel,
	level: TextLabel,
	frac: number, -- -1 = fresh from the pool
	color: Color3?,
	chipFrom: number,
	chipTo: number,
	chipAt: number,
	tickMax: number,
}

local parent: Instance = Workspace
local rings: { CylinderHandleAdornment } = {}
local bars: { Bar } = {}
local chipping: { [Bar]: true } = {}
local RING_ROT = CFrame.Angles(math.pi / 2, 0, 0) -- cylinder axis (Z) up
local CHIP_DELAY, CHIP_TIME = 0.1, 0.5 -- the owner's INBETWEEN_TWEEN: Quad Out, 0.5 s, 0.1 s delay

local function template(name: string): Instance?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local folder = assets and assets:FindFirstChild("Templates")
	return folder and folder:FindFirstChild(name)
end

local function chipStep()
	local now = os.clock()
	for bar in chipping do
		local t = math.clamp((now - bar.chipAt - CHIP_DELAY) / CHIP_TIME, 0, 1)
		local k = 1 - (1 - t) * (1 - t)
		bar.chip.Size = UDim2.fromScale(bar.chipFrom + (bar.chipTo - bar.chipFrom) * k, 1)
		if t >= 1 then
			chipping[bar] = nil
		end
	end
end

function Overlays.init(folder: Instance)
	parent = folder
	RunService.PreRender:Connect(chipStep)
end

-- Overlay scale for something `depth` studs from the camera, in quarter steps so sizes rarely change.
function Overlays.scaleAt(depth: number): number
	return math.clamp(math.floor(depth / Looks.Overlay.near * 4 + 0.5) / 4, 1, Looks.Overlay.maxScale)
end

---- Rings ----

-- Sizes in world studs. thickness >= radius makes a filled disc.
function Overlays.ring(color: Color3, radius: number, thickness: number, transparency: number?): Ring
	local a = table.remove(rings)
	if not a then
		local t = template("Ring")
		local made = if t and t:IsA("CylinderHandleAdornment") then t:Clone() else Instance.new("CylinderHandleAdornment")
		made.Adornee = Workspace.Terrain
		made.Parent = parent
		a = made
	end
	assert(a)
	a.Height = 0.06
	a.Radius = radius
	a.InnerRadius = math.max(radius - thickness, 0)
	a.Transparency = transparency or 0
	a.Color3 = color
	a.Visible = true
	return { a = a, radius = radius, thickness = thickness, scale = 1 }
end

-- scale (Overlays.scaleAt) widens the ring (about radius * depth * 0.013) and thickens the band, so
-- a far-away ring is still more than a hairline around a unit a few pixels tall.
function Overlays.moveRing(ring: Ring, ground: Vector3, scale: number)
	if scale ~= ring.scale then
		ring.scale = scale
		local r = math.max(ring.radius, ring.radius * scale * 0.53)
		ring.a.Radius = r
		ring.a.InnerRadius = math.max(r - ring.thickness * scale, 0)
	end
	ring.a.CFrame = CFrame.new(ground.X, ground.Y + 0.1, ground.Z) * RING_ROT
end

function Overlays.freeRing(ring: Ring)
	ring.a.Visible = false
	table.insert(rings, ring.a)
end

---- HP bars ----

local function newBar(): Bar
	local t = template("HealthBar")
	assert(t and t:IsA("BillboardGui"), "ReplicatedStorage.Assets.Templates.HealthBar (BillboardGui) is missing")
	local gui = t:Clone()
	local frame = gui:FindFirstChild("HealthBar") :: Frame
	local top = gui:FindFirstChild("Top") :: Frame
	gui.AlwaysOnTop = true -- a bar hidden behind another unit's body says nothing
	gui.LightInfluence = 0
	gui.MaxDistance = 300
	gui.ClipsDescendants = false
	gui.StudsOffset = Vector3.zero
	gui.SizeOffset = Vector2.new(0, 0.5) -- bottom edge at the anchor: the bar sits just above the head
	-- bar at the bottom, name line above it, both in pixels (the template splits the gui's height)
	frame.AnchorPoint = Vector2.new(0.5, 1)
	top.AnchorPoint = Vector2.new(0.5, 1)
	return {
		gui = gui,
		fill = frame:FindFirstChild("Fill") :: Frame,
		chip = frame:FindFirstChild("InbetweenFill") :: Frame,
		ticks = frame:FindFirstChild("Ticks") :: Frame,
		tickList = {},
		name = top:FindFirstChild("UnitName") :: TextLabel,
		level = top:FindFirstChild("Level") :: TextLabel,
		frac = -1,
		color = nil,
		chipFrom = 1,
		chipTo = 1,
		chipAt = 0,
		tickMax = -1,
	}
end

-- A bar over `adornee`, `lift` studs above its centre (world up). Call setBar before it shows.
function Overlays.bar(adornee: BasePart, spec: BarSpec, lift: number): Bar
	local bar = table.remove(bars) or newBar()
	local gui = bar.gui
	local frame = gui:FindFirstChild("HealthBar") :: Frame
	local top = gui:FindFirstChild("Top") :: Frame
	local stroke = frame:FindFirstChildOfClass("UIStroke")
	gui.Size = UDim2.new(spec.studs, spec.px, 0, spec.bar + spec.name + 6)
	frame.Size = UDim2.new(1, 0, 0, spec.bar)
	frame.Position = UDim2.new(0.5, 0, 1, -2)
	top.Size = UDim2.new(1, 0, 0, spec.name)
	top.Position = UDim2.new(0.5, 0, 1, -(spec.bar + 4))
	if stroke then
		stroke.Thickness = math.min(3.4, spec.bar * 0.3) -- the owner's 3.4 px edge, thinner on a small bar
	end
	gui.StudsOffsetWorldSpace = Vector3.new(0, lift, 0)
	gui.Adornee = adornee
	bar.name.Visible = false
	bar.level.Visible = false
	bar.frac = -1
	gui.Enabled = true
	gui.Parent = parent
	return bar
end

-- frac 0..1 of the bar; maxHp places the ticks. The chip trails the fill like HealthTagger's tween.
function Overlays.setBar(bar: Bar, frac: number, maxHp: number, color: Color3)
	frac = math.clamp(frac, 0, 1)
	if color ~= bar.color then
		bar.color = color
		bar.fill.BackgroundColor3 = color
	end
	if frac ~= bar.frac then
		bar.fill.Size = UDim2.fromScale(frac, 1)
		if bar.frac < 0 then
			bar.chip.Size = UDim2.fromScale(frac, 1)
			bar.chipFrom, bar.chipTo = frac, frac
			chipping[bar] = nil
		else
			bar.chipFrom = bar.chip.Size.X.Scale
			bar.chipTo = frac
			bar.chipAt = os.clock()
			chipping[bar] = true
		end
		bar.frac = frac
	end
	if maxHp ~= bar.tickMax then
		bar.tickMax = maxHp
		local B = Looks.Bars
		local every = if maxHp / B.tickEvery > B.maxTicks then B.tickEvery * 10 else B.tickEvery
		local n = 0
		for at = every, maxHp, every do
			n += 1
			local tick = bar.tickList[n]
			if not tick then
				local t = template("HealthTick")
				if not (t and t:IsA("GuiObject")) then
					break
				end
				tick = t:Clone()
				tick.Parent = bar.ticks
				bar.tickList[n] = tick
			end
			tick.Position = UDim2.fromScale(at / maxHp, 0)
			tick.Visible = true
		end
		for i = n + 1, #bar.tickList do
			bar.tickList[i].Visible = false
		end
	end
end

-- nil hides a label.
function Overlays.setText(bar: Bar, name: string?, level: string?)
	bar.name.Visible = name ~= nil
	if name and bar.name.Text ~= name then
		bar.name.Text = name
	end
	bar.level.Visible = level ~= nil
	if level and bar.level.Text ~= level then
		bar.level.Text = level
	end
end

function Overlays.freeBar(bar: Bar)
	chipping[bar] = nil
	bar.gui.Enabled = false
	bar.gui.Adornee = Workspace.Terrain -- drop the old adornee (Adornee is typed non-optional)
	table.insert(bars, bar)
end

return Overlays
