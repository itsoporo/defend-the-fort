--!strict
-- Order feedback on the ground: an arrow drops from above into a ring, the ring thumps and fades. Green for
-- moves, red for attacks (the caller picks the colour). A few pooled clones of the baked
-- Assets.Templates.OrderMarker (tools/studio/bake_world_ui.luau), driven by one PreRender loop that only
-- runs while a marker is live. Nothing is created at runtime; with no template the effect is skipped.
--
-- Template: Part "OrderMarker" > SurfaceGui "Ring" (Top face) > Frame "Disc" > UIStroke "Rim";
-- BillboardGui "Arrow" > Frames "Stem", "HeadL", "HeadR".

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Overlays = require(script.Parent.Parent.Render.Overlays)

local POOL = 8
local SIZE = 7 -- studs across the ring at rest
local FALL = 0.22 -- s the arrow takes to land
local TIME = 0.8 -- s until the ring is gone
local HEIGHT = 15 -- studs the arrow starts above the ground

type Marker = {
	part: Part, disc: Frame, rim: UIStroke, arrow: BillboardGui, base: UDim2, pieces: { Frame },
	t0: number, live: boolean,
}

local markers: { Marker } = {}
local made = false
local connection: RBXScriptConnection? = nil

local function build(): boolean
	if made then
		return #markers > 0
	end
	made = true
	local template = Overlays.template("OrderMarker")
	if not (template and template:IsA("Part")) then
		warn("[MoveFx] ReplicatedStorage.Assets.Templates.OrderMarker is missing: run tools/studio/bake_world_ui.luau")
		return false
	end
	for _ = 1, POOL do
		local part = template:Clone()
		local ring = part:FindFirstChild("Ring") :: SurfaceGui
		local disc = ring:FindFirstChild("Disc") :: Frame
		local arrow = part:FindFirstChild("Arrow") :: BillboardGui
		local pieces: { Frame } = {}
		for _, name in { "Stem", "HeadL", "HeadR" } do
			table.insert(pieces, arrow:FindFirstChild(name) :: Frame)
		end
		arrow.Enabled = false
		table.insert(markers, { part = part, disc = disc, rim = disc:FindFirstChild("Rim") :: UIStroke, arrow = arrow, base = arrow.Size, pieces = pieces, t0 = 0, live = false })
	end
	return true
end

local function step()
	local now = os.clock()
	local any = false
	for _, m in markers do
		if not m.live then
			continue
		end
		local t = now - m.t0
		if t >= TIME then
			m.live = false
			m.arrow.Enabled = false
			m.part.Parent = nil
			continue
		end
		any = true
		-- the arrow falls (Quad In), full size high up and squeezing to a needle as it touches down, then fades
		local k = math.min(t / FALL, 1)
		local w = 1 - 0.94 * k * k
		m.arrow.Size = UDim2.new(m.base.X.Scale * w, m.base.X.Offset * w, m.base.Y.Scale, m.base.Y.Offset)
		m.arrow.StudsOffsetWorldSpace = Vector3.new(0, 0.2 + HEIGHT * (1 - k * k), 0)
		local arrowT = if t < FALL then 0 else math.min((t - FALL) / 0.22, 1)
		for _, piece in m.pieces do
			piece.BackgroundTransparency = arrowT
		end
		-- the ring: wide when the arrow is high, thumps down as it lands, then shrinks away
		local scale = if t < FALL then 1.5 - 0.5 * k else 1 - 0.18 * ((t - FALL) / (TIME - FALL))
		local fade = if t < FALL then 0 else (t - FALL) / (TIME - FALL)
		m.part.Size = Vector3.new(SIZE * scale, 0.1, SIZE * scale)
		m.rim.Transparency = 0.25 + 0.75 * fade
		m.disc.BackgroundTransparency = 0.78 + 0.22 * fade
	end
	if not any and connection then
		connection:Disconnect()
		connection = nil
	end
end

local MoveFx = {}

function MoveFx.play(at: Vector3, color: Color3?)
	if not build() then
		return
	end
	local pick: Marker? = nil
	for _, m in markers do -- a free one, else the oldest
		if not m.live then
			pick = m
			break
		elseif not pick or m.t0 < pick.t0 then
			pick = m
		end
	end
	local m = pick :: Marker
	local tint = color or Color3.new(1, 1, 1)
	m.live, m.t0 = true, os.clock()
	m.rim.Color, m.disc.BackgroundColor3 = tint, tint
	for _, piece in m.pieces do
		piece.BackgroundColor3 = tint
	end
	m.part.Position = Vector3.new(at.X, 0.15, at.Z)
	m.part.Parent = Workspace
	m.arrow.Adornee = m.part
	m.arrow.Enabled = true
	if not connection then
		connection = RunService.PreRender:Connect(step)
	end
	step()
end

return MoveFx
