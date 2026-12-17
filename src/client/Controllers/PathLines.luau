--!strict
-- Order path lines for the current selection: chevrons flowing from each order group (the centre of
-- the selected units sharing one command) to its destination, coloured by order type, with a dashed
-- end marker; Shift-queued legs chain on, faded. A selected own keep shows its rally line.
-- Also the dashed range circle of a single selected unit or tower.
-- Orders come from OrderLog (this client's own commands); everything is pooled (Render/Overlays).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config")
local Game = require(Config:WaitForChild("Game"))
local Units = require(Config:WaitForChild("Units"))
local Selection = require(script.Parent.Parent.Selection)
local OrderLog = require(script.Parent.Parent.OrderLog)
local Looks = require(script.Parent.Parent.Render.UnitLooks)
local Overlays = require(script.Parent.Parent.Render.Overlays)
local UnitRenderer = require(script.Parent.UnitRenderer)

local GRACE = 0.6 -- s after an order before an Idle unit counts as done (the server needs a tick)
local ARRIVED = 1.6 -- studs from a move point that count as there
local MARK = 1.1 -- end marker radius, studs (at overlay scale 1)

type Leg = OrderLog.Leg
type Group = { leg: Leg, chain: { Leg }, sum: Vector3, n: number }

local byId: { [number]: BasePart } = {}
local lines: { Overlays.Line } = {}
local marks: { Overlays.DashRing } = {}
local lineColor: { Color3 } = {}
local lineAlpha: { number } = {}
local markColor: { Color3 } = {}
local markAlpha: { number } = {}
local range: Overlays.DashRing? = nil
local rangeFor: BasePart? = nil
local disc: CylinderHandleAdornment? = nil -- the faint fill under the dashed range ring
local hoverRing: Overlays.DashRing? = nil -- hover only: the dashed circle alone, no fill
local hoverFor: BasePart? = nil
local RING_ROT = CFrame.Angles(math.pi / 2, 0, 0) -- cylinder adornment axis (Z) up
local groups: { [Leg]: Group } = {}
local order: { Group } = {}

local function num(inst: Instance, name: string): number?
	local v = inst:GetAttribute(name)
	return if type(v) == "number" then v else nil
end

local function flat(p: Vector3): Vector3
	return Vector3.new(p.X, 0, p.Z)
end

-- Where a leg points: its entity (followed while it moves) or its ground point.
local function endOf(leg: Leg): Vector3?
	if leg.target then
		local part = byId[leg.target]
		return if part then flat(part.Position) else nil
	end
	return leg.pos
end

local function done(leg: Leg, part: BasePart, now: number): boolean
	if now - leg.t < GRACE then
		return false
	end
	if leg.target then
		local t = byId[leg.target]
		if not t or t:GetAttribute("State") == "Dead" then
			return true
		end
		if leg.type == "Build" and t:GetAttribute("Built") ~= false then
			return true
		end
	end
	local state = part:GetAttribute("State")
	if state == "Idle" or state == "Garrisoned" then
		return true
	end
	return leg.pos ~= nil and leg.target == nil and (flat(part.Position) - leg.pos).Magnitude < ARRIVED
end

-- Pooled drawing: the i-th line / mark of this frame reuses slot i; only changes touch the beams.
local nLines, nMarks = 0, 0
local function drawLine(from: Vector3, to: Vector3, color: Color3, alpha: number, scale: number)
	nLines += 1
	local i = nLines
	local line = lines[i]
	if line and (lineColor[i] ~= color or lineAlpha[i] ~= alpha) then
		Overlays.freeLine(line)
		line = nil
	end
	if not line then
		line = Overlays.line(color, alpha)
		lines[i], lineColor[i], lineAlpha[i] = line, color, alpha
	end
	assert(line)
	Overlays.placeLine(line, from, to, scale)
end

local function drawMark(at: Vector3, color: Color3, alpha: number, scale: number)
	nMarks += 1
	local i = nMarks
	local ring = marks[i]
	if ring and (markColor[i] ~= color or markAlpha[i] ~= alpha) then
		Overlays.freeDash(ring)
		ring = nil
	end
	if not ring then
		ring = Overlays.dashRing(color, MARK, { transparency = alpha, speed = Looks.Dash.speed * 3, grow = true })
		marks[i], markColor[i], markAlpha[i] = ring, color, alpha
	end
	assert(ring)
	Overlays.placeDash(ring, at, scale)
end

local function trim()
	for i = #lines, nLines + 1, -1 do
		Overlays.freeLine(table.remove(lines) :: Overlays.Line)
		table.remove(lineColor)
		table.remove(lineAlpha)
	end
	for i = #marks, nMarks + 1, -1 do
		Overlays.freeDash(table.remove(marks) :: Overlays.DashRing)
		table.remove(markColor)
		table.remove(markAlpha)
	end
end

-- Range circle (edge of the footprint + attack range) of one selected unit or structure.
local function rangeOf(part: BasePart): (number?, number)
	local typeId = part:GetAttribute("TypeId")
	if type(typeId) ~= "string" or part:GetAttribute("State") == "Dead" then
		return nil, 0
	end
	if part:GetAttribute("Kind") == "Unit" then
		local def = Units.Defs[typeId]
		return if def and def.range >= 4 then def.range + 0.4 else nil, num(part, "Team") or 0
	end
	if part:GetAttribute("Built") == false then
		return nil, 0
	end
	if typeId == "Keep" then
		return Game.Keep.range + Game.Keep.radius, num(part, "Team") or 0
	end
	local def = Game.Structures[typeId]
	local shoots = if def and def.range then def elseif def and def.upgradeTo then Game.Structures[def.upgradeTo] else nil -- a Post shows what its Watchtower will cover
	return if def and shoots and shoots.range then shoots.range + def.radius else nil, num(part, "Team") or 0
end

local function hideRange()
	if range then
		Overlays.freeDash(range)
		range, rangeFor = nil, nil
	end
	if disc then
		disc:Destroy()
		disc = nil
	end
end

-- Pointing at a tower, keep, archer... that is not the selection: just its dashed range circle.
local function drawHoverRange(cam: Camera)
	local part = UnitRenderer.hovered()
	local ids = Selection.ids
	if part and #ids == 1 and byId[ids[1]] == part then
		part = nil -- selected already: the full circle shows
	end
	local radius: number?, team = nil, 0
	if part then
		radius, team = rangeOf(part)
	end
	if not part or not radius then
		if hoverRing then
			Overlays.freeDash(hoverRing)
			hoverRing, hoverFor = nil, nil
		end
		return
	end
	local reach = radius :: number
	if hoverFor ~= part and hoverRing then
		Overlays.freeDash(hoverRing)
		hoverRing = nil
	end
	local ring = hoverRing or Overlays.dashRing(Looks.TeamColor[team] or Color3.new(1, 1, 1), reach, { width = Looks.Range.width, transparency = Looks.Range.transparency })
	hoverRing, hoverFor = ring, part
	Overlays.resizeDash(ring, reach)
	local ground = flat(part.Position)
	Overlays.placeDash(ring, ground, Overlays.scaleAt((cam.CFrame.Position - ground).Magnitude))
end

local function drawRange(cam: Camera)
	drawHoverRange(cam)
	local ids = Selection.ids
	local part = if #ids == 1 then byId[ids[1]] else nil
	if not part then
		hideRange()
		return
	end
	local radius, team = rangeOf(part)
	if not radius or rangeFor ~= part then
		hideRange()
	end
	if not radius then
		return
	end
	local ring = range or Overlays.dashRing(Looks.TeamColor[team] or Color3.new(1, 1, 1), radius, { width = Looks.Range.width, transparency = Looks.Range.transparency })
	range, rangeFor = ring, part
	Overlays.resizeDash(ring, radius)
	local ground = flat(part.Position)
	Overlays.placeDash(ring, ground, Overlays.scaleAt((cam.CFrame.Position - ground).Magnitude))
	local fill: CylinderHandleAdornment = disc :: any
	if not fill then
		local template = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Templates"):WaitForChild("Ring") :: CylinderHandleAdornment
		fill = template:Clone() :: CylinderHandleAdornment
		fill.Adornee = Workspace.Terrain -- at the origin, so CFrame is a world CFrame
		fill.AlwaysOnTop = false
		fill.ZIndex = 0
		fill.Height = 0.06
		fill.InnerRadius = 0
		fill.Transparency = 0.86
		fill.Color3 = Looks.TeamColor[team] or Color3.new(1, 1, 1)
		fill.Parent = Workspace.Terrain
		disc = fill
	end
	fill.Radius = radius
	fill.CFrame = CFrame.new(ground.X, 0.11, ground.Z) * RING_ROT
end

local function step()
	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end
	local now = os.clock()
	local camPos = cam.CFrame.Position
	nLines, nMarks = 0, 0
	table.clear(groups)
	table.clear(order)

	for _, id in Selection.ids do
		local legs = OrderLog.legs[id]
		if not legs then
			continue
		end
		local part = byId[id]
		if not part or part:GetAttribute("State") == "Dead" then
			OrderLog.legs[id] = nil
			continue
		end
		while legs[1] and done(legs[1], part, now) do
			table.remove(legs, 1)
		end
		local leg = legs[1]
		if not leg then
			OrderLog.legs[id] = nil
			continue
		end
		local g = groups[leg]
		if not g then
			g = { leg = leg, chain = legs, sum = Vector3.zero, n = 0 }
			groups[leg] = g
			table.insert(order, g)
		end
		g.sum += flat(part.Position)
		g.n += 1
	end

	local P = Looks.Paths :: { [string]: any }
	for _, g in order do
		local from = g.sum / g.n
		for k = table.find(g.chain, g.leg) or 1, #g.chain do
			local leg = g.chain[k]
			local to = endOf(leg)
			if not to then
				break
			end
			local color = (P[leg.type] :: Color3?) or Looks.Paths.Move
			local alpha = if leg == g.leg then 0.05 else Looks.Paths.queued
			local scale = Overlays.scaleAt((camPos - to).Magnitude)
			if (to - from).Magnitude > 1 then
				drawLine(from, to, color, alpha, scale)
			end
			drawMark(to, color, alpha, scale)
			from = to
		end
	end

	-- a selected own keep: its rally line
	local mine = Players.LocalPlayer:GetAttribute("Team")
	for _, id in Selection.ids do
		local part = byId[id]
		if part and part:GetAttribute("TypeId") == "Keep" and part:GetAttribute("Team") == mine and type(mine) == "number" then
			local def = Game.Teams[mine]
			if def then
				local from, to = flat(part.Position), def.rally
				local scale = Overlays.scaleAt((camPos - to).Magnitude)
				drawLine(from, to, Looks.Paths.Rally, 0.25, scale)
				drawMark(to, Looks.Paths.Rally, 0.25, scale)
			end
		end
	end

	trim()
	drawRange(cam)
end

local function watch(folder: Instance)
	local function add(child: Instance)
		local id = tonumber(child.Name)
		if id and child:IsA("BasePart") then
			byId[id] = child
		end
	end
	folder.ChildAdded:Connect(add)
	folder.ChildRemoved:Connect(function(child: Instance)
		local id = tonumber(child.Name)
		if id and byId[id] == child then
			byId[id] = nil
		end
	end)
	for _, child in folder:GetChildren() do
		add(child)
	end
end

local PathLines = {}

function PathLines.start()
	for _, name in { "Units", "Structures", "Resources" } do
		watch(Workspace:WaitForChild(name))
	end
	RunService.PreRender:Connect(step)
end

return PathLines
