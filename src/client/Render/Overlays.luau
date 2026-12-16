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
	frame: Frame,
	top: Frame,
	stroke: UIStroke?,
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

---- Dashed rings and path lines (Beams) ----
--
-- A dashed ring is four quarter-circle Beams (Bezier arcs) between four Attachments on one invisible
-- anchored Part: moving the ring moves one Part. The dash texture repeats a whole number of times
-- per quarter (TextureMode Stretch), so dashes are evenly spaced with no seam, and TextureSpeed turns
-- them slowly without any per-frame work. Width grows with camera distance (scale) so the line stays
-- a few pixels thick from the RTS camera; ZOffset keeps it off the terrain.
-- A path line is one camera-facing Beam between two Attachments on Terrain, chevron texture flowing
-- from the start to the end.

local TEX = Looks.Dash.texture
local KAPPA = 0.5523 -- Bezier control length per radius for a quarter circle
local PARKED = CFrame.new(0, -500, 0)

export type DashOpts = {
	width: number?, -- studs at scale 1 (Looks.Dash.width)
	transparency: number?,
	speed: number?, -- dash turn speed (texture repeats / s); negative turns the other way
	grow: boolean?, -- radius grows with camera distance like the selection ring (default false)
}
export type DashRing = {
	root: Part,
	att: { Attachment },
	beams: { Beam },
	radius: number,
	shown: number, -- radius currently drawn
	width: number,
	scale: number,
	grow: boolean,
}
export type Line = { a0: Attachment, a1: Attachment, beam: Beam }

local dashPool: { DashRing } = {}
local linePool: { Line } = {}

local function beam(a0: Attachment, a1: Attachment, texture: string, faceCamera: boolean): Beam
	local b = Instance.new("Beam")
	b.Attachment0, b.Attachment1 = a0, a1
	b.Texture = texture
	b.FaceCamera = faceCamera
	b.LightInfluence = 0
	b.LightEmission = 0.15
	b.ZOffset = Looks.Dash.zOffset
	b.Enabled = false
	return b
end

local function newDash(): DashRing
	local root = Instance.new("Part")
	root.Name = "DashRing"
	root.Anchored, root.CanCollide, root.CanQuery, root.CanTouch = true, false, false, false
	root.CastShadow = false
	root.Transparency = 1
	root.Size = Vector3.one * 0.2
	root.CFrame = PARKED
	local att: { Attachment } = {}
	for i = 1, 4 do
		local a = Instance.new("Attachment")
		a.Parent = root
		att[i] = a
	end
	local beams: { Beam } = {}
	for i = 1, 4 do
		local b = beam(att[i], att[i % 4 + 1], TEX, false)
		b.TextureMode = Enum.TextureMode.Stretch
		b.Parent = root
		beams[i] = b
	end
	root.Parent = parent
	return { root = root, att = att, beams = beams, radius = 1, shown = 0, width = 0.2, scale = 0, grow = false }
end

-- Radius and width of a ring as drawn; attachments sit on the circle with their Axis (X) along the
-- tangent, so each Beam's Bezier handles (CurveSize) bend it into a quarter arc.
local function shapeDash(ring: DashRing, radius: number, width: number)
	ring.shown = radius
	for i, a in ring.att do
		local t = (i - 1) * math.pi / 2
		local radial = Vector3.new(math.cos(t), 0, math.sin(t))
		local tangent = Vector3.new(-math.sin(t), 0, math.cos(t))
		-- width spreads along the Attachment's Y (SecondaryAxis): radial keeps the ribbon flat
		a.CFrame = CFrame.fromMatrix(radial * radius, tangent, radial)
	end
	local quarter = radius * math.pi / 2
	local repeats = math.max(math.floor(quarter / (width * Looks.Dash.period) + 0.5), 1)
	for _, b in ring.beams do
		b.CurveSize0, b.CurveSize1 = radius * KAPPA, radius * KAPPA
		b.Width0, b.Width1 = width, width
		b.TextureLength = repeats
		b.Segments = math.clamp(math.floor(radius * 3), 6, 40)
	end
end

function Overlays.dashRing(color: Color3, radius: number, opts: DashOpts?): DashRing
	local o: DashOpts = opts or {}
	local ring = table.remove(dashPool) or newDash()
	local seq = ColorSequence.new(color)
	local alpha = NumberSequence.new(o.transparency or 0)
	for _, b in ring.beams do
		b.Color = seq
		b.Transparency = alpha
		b.TextureSpeed = o.speed or Looks.Dash.speed
		b.Enabled = true
	end
	ring.radius = radius
	ring.width = o.width or Looks.Dash.width
	ring.grow = o.grow == true
	ring.scale = 0 -- reshaped on the first place
	return ring
end

-- ground = the point on the ground at the ring's centre. scale = Overlays.scaleAt(depth).
function Overlays.placeDash(ring: DashRing, ground: Vector3, scale: number)
	if scale ~= ring.scale then
		ring.scale = scale
		local r = if ring.grow then math.max(ring.radius, ring.radius * scale * 0.53) else ring.radius
		shapeDash(ring, r, ring.width * scale)
	end
	ring.root.CFrame = CFrame.new(ground.X, ground.Y + Looks.Dash.lift, ground.Z)
end

-- New radius for a ring that is already placed (a growing warning, a power aim).
function Overlays.resizeDash(ring: DashRing, radius: number)
	if radius ~= ring.radius then
		ring.radius = radius
		ring.scale = 0
	end
end

function Overlays.colorDash(ring: DashRing, color: Color3)
	local seq = ColorSequence.new(color)
	for _, b in ring.beams do
		b.Color = seq
	end
end

function Overlays.showDash(ring: DashRing, visible: boolean)
	for _, b in ring.beams do
		b.Enabled = visible
	end
end

function Overlays.freeDash(ring: DashRing)
	for _, b in ring.beams do
		b.Enabled = false
	end
	ring.root.CFrame = PARKED
	table.insert(dashPool, ring)
end

-- A path line: chevrons flowing from `from` to `to`. transparency 0 = the active leg.
function Overlays.line(color: Color3, transparency: number): Line
	local line = table.remove(linePool)
	if not line then
		local a0, a1 = Instance.new("Attachment"), Instance.new("Attachment")
		a0.Parent, a1.Parent = Workspace.Terrain, Workspace.Terrain
		local b = beam(a0, a1, Looks.Dash.chevron, true)
		b.TextureMode = Enum.TextureMode.Wrap
		b.Segments = 1
		b.Parent = parent
		line = { a0 = a0, a1 = a1, beam = b }
	end
	assert(line)
	local b = line.beam
	b.Color = ColorSequence.new(color)
	-- a0 sits on the destination (the chevron image points toward a0), a1 on the units; the
	-- negative speed scrolls a1 -> a0, and the fade keeps the units' end clean
	b.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, transparency),
		NumberSequenceKeypoint.new(0.88, transparency),
		NumberSequenceKeypoint.new(1, 1),
	})
	b.TextureSpeed = -Looks.Dash.flow
	b.Enabled = true
	return line
end

function Overlays.placeLine(line: Line, from: Vector3, to: Vector3, scale: number)
	local lift = Vector3.new(0, Looks.Dash.lineLift, 0)
	line.a0.WorldPosition = to + lift
	line.a1.WorldPosition = from + lift
	local w = Looks.Dash.lineWidth * scale
	local b = line.beam
	if b.Width0 ~= w then
		b.Width0, b.Width1 = w, w
		b.TextureLength = w * 1.1 -- one chevron per ~width of line
	end
end

function Overlays.freeLine(line: Line)
	line.beam.Enabled = false
	table.insert(linePool, line)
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
		frame = frame,
		top = top,
		stroke = frame:FindFirstChildOfClass("UIStroke"),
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
	local gui, frame, top, stroke = bar.gui, bar.frame, bar.top, bar.stroke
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
