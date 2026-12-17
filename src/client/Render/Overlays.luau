--!strict
-- Pooled overlays: rings on the ground (selection, side disc) and HP bars.
--
-- Rings are CylinderHandleAdornments on Terrain (which sits at the origin, so their CFrame is a
-- world CFrame), cloned from ReplicatedStorage.Assets.Templates.Ring when it exists. They grow with
-- camera distance (Overlays.scaleAt) so they stay readable from far away.
--
-- HP bars are clones of Assets.Templates.HpBar (BillboardGui, tools/studio/bake_world_ui.luau): a dark bevelled
-- frame of red segments (one per ~100 HP, fewer when the bar is narrow), a pale chip behind each segment that
-- eases down 0.5 s after a 0.1 s delay (the owner's HealthTagger timing), a white flash over the frame on a hit,
-- a diamond in the team colour, and Top.UnitName / Top.Level above. A bar follows its adornee by itself, so
-- nothing moves it per frame; only bars whose chip or flash is moving are touched.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Looks = require(script.Parent.UnitLooks)

local Overlays = {}

export type Ring = { a: CylinderHandleAdornment, radius: number, thickness: number, scale: number }
export type BarSpec = { studs: number, px: number, bar: number, name: number }
type Segment = { fill: Frame, chip: Frame }
export type Bar = {
	gui: BillboardGui,
	frame: Frame,
	top: Frame,
	segments: Frame,
	proto: Frame,
	flash: Frame,
	pip: Frame,
	list: { Segment }, -- pooled; the first `count` are shown
	count: number,
	px: number, -- width the bar was asked for: caps how many segments fit
	name: TextLabel,
	level: TextLabel,
	frac: number, -- -1 = fresh from the pool
	fillColor: Color3?,
	chipShare: number, -- what the chips show now
	chipFrom: number,
	chipTo: number,
	chipAt: number,
	flashAt: number,
}

local parent: Instance = Workspace
local rings: { CylinderHandleAdornment } = {}
local bars: { Bar } = {}
local chipping: { [Bar]: true } = {}
local flashing: { [Bar]: true } = {}
local RING_ROT = CFrame.Angles(math.pi / 2, 0, 0) -- cylinder axis (Z) up
local CHIP_DELAY, CHIP_TIME = 0.1, 0.5 -- the owner's INBETWEEN_TWEEN: Quad Out, 0.5 s, 0.1 s delay
local FLASH_TIME, FLASH_ALPHA = 0.25, 0.4 -- white flash over a bar that just lost health
local HP_PER_SEGMENT, SEGMENT_PX, MIN_SEGMENTS = Looks.Bars.hpPerSegment, Looks.Bars.segmentPx, 3
local HP_RED = Color3.fromRGB(214, 72, 62)

-- A baked prototype from ReplicatedStorage.Assets.Templates (nil while the bake has not been run).
local function template(name: string): Instance?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local folder = assets and assets:FindFirstChild("Templates")
	return folder and folder:FindFirstChild(name)
end
Overlays.template = template

-- Segment i of n shows the share of [0, 1] that falls inside its slice, as 0..1 of its own width.
local function segmentFill(share: number, i: number, n: number): number
	return math.clamp(share * n - (i - 1), 0, 1)
end

local function setChip(bar: Bar, share: number)
	bar.chipShare = share
	for i = 1, bar.count do
		bar.list[i].chip.Size = UDim2.fromScale(segmentFill(share, i, bar.count), 1)
	end
end

local function chipStep()
	local now = os.clock()
	for bar in chipping do
		local t = math.clamp((now - bar.chipAt - CHIP_DELAY) / CHIP_TIME, 0, 1)
		local k = 1 - (1 - t) * (1 - t)
		setChip(bar, bar.chipFrom + (bar.chipTo - bar.chipFrom) * k)
		if t >= 1 then
			chipping[bar] = nil
		end
	end
	for bar in flashing do
		local t = math.clamp((now - bar.flashAt) / FLASH_TIME, 0, 1)
		bar.flash.BackgroundTransparency = FLASH_ALPHA + (1 - FLASH_ALPHA) * t
		if t >= 1 then
			flashing[bar] = nil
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

-- A ring that is already placed gets another colour, size and transparency (hover / selection plates).
function Overlays.restyleRing(ring: Ring, color: Color3, radius: number, transparency: number)
	ring.a.Color3, ring.a.Transparency = color, transparency
	if radius ~= ring.radius then
		ring.radius, ring.thickness, ring.scale = radius, radius, 0 -- drawn at its new size by the next moveRing
		ring.a.Radius, ring.a.InnerRadius = radius, 0
	end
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
		shapeDash(ring, r, ring.width * scale * math.min(1 + math.max(r - 8, 0) / 16, 3.5)) -- bigger circles get a thicker band: easier to read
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
	local t = template("HpBar")
	assert(t and t:IsA("BillboardGui"), "ReplicatedStorage.Assets.Templates.HpBar (BillboardGui) is missing: run tools/studio/bake_world_ui.luau")
	local gui = t:Clone()
	local frame = gui:FindFirstChild("Bar") :: Frame
	local top = gui:FindFirstChild("Top") :: Frame
	local segments = frame:FindFirstChild("Segments") :: Frame
	local proto = segments:FindFirstChild("Proto") :: Frame
	gui.AlwaysOnTop = true -- a bar hidden behind another unit's body says nothing
	gui.LightInfluence = 0
	gui.MaxDistance = 300
	gui.ClipsDescendants = false
	gui.StudsOffset = Vector3.zero
	gui.SizeOffset = Vector2.new(0, 0.5) -- bottom edge at the anchor: the bar sits just above the head
	-- bar at the bottom, name line above it, both in pixels
	frame.AnchorPoint = Vector2.new(0.5, 1)
	top.AnchorPoint = Vector2.new(0.5, 1)
	proto.Visible = false
	return {
		gui = gui,
		frame = frame,
		top = top,
		segments = segments,
		proto = proto,
		flash = frame:FindFirstChild("Flash") :: Frame,
		pip = frame:FindFirstChild("Pip") :: Frame,
		list = {},
		count = 0,
		px = 0,
		name = top:FindFirstChild("UnitName") :: TextLabel,
		level = top:FindFirstChild("Level") :: TextLabel,
		frac = -1,
		fillColor = nil,
		chipShare = 1,
		chipFrom = 1,
		chipTo = 1,
		chipAt = 0,
		flashAt = 0,
	}
end

-- A bar over `adornee`, `lift` studs above its centre (world up). Call setBar before it shows.
function Overlays.bar(adornee: BasePart, spec: BarSpec, lift: number): Bar
	local bar = table.remove(bars) or newBar()
	local gui, frame, top = bar.gui, bar.frame, bar.top
	local height = spec.bar + 4 -- the bevel
	gui.Size = UDim2.new(spec.studs, spec.px, 0, height + spec.name + 6)
	frame.Size = UDim2.new(1, 0, 0, height)
	frame.Position = UDim2.new(0.5, 0, 1, -2)
	local pip = math.max(11, spec.bar) -- the team diamond grows with a tall bar
	bar.pip.Size = UDim2.fromOffset(pip, pip)
	top.Size = UDim2.new(1, 0, 0, spec.name)
	top.Position = UDim2.new(0.5, 0, 1, -(height + 4))
	gui.StudsOffsetWorldSpace = Vector3.new(0, lift, 0)
	gui.Adornee = adornee
	bar.name.Visible = false
	bar.level.Visible = false
	bar.px = spec.px
	bar.frac = -1
	bar.count = 0
	bar.flash.BackgroundTransparency = 1
	gui.Enabled = true
	gui.Parent = parent
	return bar
end

-- (Re)builds the row of segments: one per HP_PER_SEGMENT, at least MIN_SEGMENTS, at most what fits in the pixels.
local function layoutSegments(bar: Bar, maxHp: number)
	local n = math.clamp(math.round(maxHp / HP_PER_SEGMENT), MIN_SEGMENTS, math.max(MIN_SEGMENTS, math.floor(bar.px / SEGMENT_PX)))
	if n == bar.count then
		return
	end
	bar.count = n
	for i = 1, n do
		local seg = bar.list[i]
		if not seg then
			local root = bar.proto:Clone()
			root.Name = "Segment"
			root.Visible = true
			root.Parent = bar.segments
			seg = { fill = root:FindFirstChild("Fill") :: Frame, chip = root:FindFirstChild("Chip") :: Frame }
			bar.list[i] = seg
		end
		local root = seg.fill.Parent :: Frame
		root.Visible = true
		root.Position = UDim2.fromScale((i - 1) / n, 0)
		root.Size = UDim2.new(1 / n, -2, 1, 0) -- 2 px between the thick segments
	end
	for i = n + 1, #bar.list do
		(bar.list[i].fill.Parent :: Frame).Visible = false
	end
	bar.frac = -1 -- refill every segment below
end

-- frac 0..1 of the bar; maxHp sets how many segments it has. `color` is the unit's team colour (the pip);
-- `fillColor` replaces the red of the segments (blue while a structure is being built).
function Overlays.setBar(bar: Bar, frac: number, maxHp: number, color: Color3, fillColor: Color3?)
	frac = math.clamp(frac, 0, 1)
	layoutSegments(bar, maxHp)
	bar.pip.BackgroundColor3 = color
	local paint = fillColor or HP_RED
	if paint ~= bar.fillColor then
		bar.fillColor = paint
		for i = 1, bar.count do
			bar.list[i].fill.BackgroundColor3 = paint
		end
	end
	if frac == bar.frac then
		return
	end
	local fresh = bar.frac < 0
	for i = 1, bar.count do
		bar.list[i].fill.Size = UDim2.fromScale(segmentFill(frac, i, bar.count), 1)
	end
	if fresh then
		setChip(bar, frac)
		bar.chipFrom, bar.chipTo = frac, frac
		chipping[bar] = nil
	else
		bar.chipFrom = bar.chipShare
		bar.chipTo = frac
		bar.chipAt = os.clock()
		chipping[bar] = true
		if frac < bar.frac then
			bar.flashAt = os.clock()
			flashing[bar] = true
		end
	end
	bar.frac = frac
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
	flashing[bar] = nil
	bar.gui.Enabled = false
	bar.gui.Adornee = Workspace.Terrain -- drop the old adornee (Adornee is typed non-optional)
	table.insert(bars, bar)
end

return Overlays
