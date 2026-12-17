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
local RangePreview = require(script.Parent.Parent.RangePreview)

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

-- One range display: a dashed ring and (optionally) a faint disc under it. Three live at once: the selection's, the hovered
-- thing's (fainter fill) and the upgrade preview's.
type Slot = { ring: Overlays.DashRing?, disc: CylinderHandleAdornment?, key: any }
local SELECTED: Slot, HOVERED: Slot, PREVIEW: Slot = { key = nil }, { key = nil }, { key = nil }
local FILL = { [SELECTED] = 0.86, [HOVERED] = 0.93, [PREVIEW] = 0.78 }

local function hideSlot(slot: Slot)
	if slot.ring then
		Overlays.freeDash(slot.ring)
		slot.ring = nil
	end
	if slot.disc then
		slot.disc:Destroy()
		slot.disc = nil
	end
	slot.key = nil
end

local function showSlot(slot: Slot, key: any, ground: Vector3, radius: number, team: number, cam: Camera)
	if slot.key ~= key then
		hideSlot(slot)
	end
	slot.key = key
	local color = Looks.TeamColor[team] or Color3.new(1, 1, 1)
	local ring = slot.ring or Overlays.dashRing(color, radius, { width = Looks.Range.width, transparency = Looks.Range.transparency })
	slot.ring = ring
	Overlays.resizeDash(ring, radius)
	Overlays.placeDash(ring, ground, Overlays.scaleAt((cam.CFrame.Position - ground).Magnitude))
	local fill: CylinderHandleAdornment = slot.disc or (ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Templates"):WaitForChild("Ring") :: CylinderHandleAdornment):Clone()
	if not slot.disc then
		fill.Adornee = Workspace.Terrain -- at the origin, so CFrame is a world CFrame
		fill.AlwaysOnTop = false
		fill.ZIndex = 0
		fill.Height = 0.06
		fill.InnerRadius = 0
		fill.Transparency = FILL[slot]
		fill.Color3 = color
		fill.Parent = Workspace.Terrain
		slot.disc = fill
	end
	fill.Radius = radius
	fill.CFrame = CFrame.new(ground.X, 0.11, ground.Z) * RING_ROT
end

-- The ghost of what an upgrade will become (RangePreview): the target prefab, translucent, standing on the spot.
local ghost: Model? = nil
local ghostFor: string? = nil
local function hideGhost()
	if ghost then
		ghost:Destroy()
		ghost, ghostFor = nil, nil
	end
end
local function showGhost(toType: string, part: BasePart)
	if ghostFor ~= toType then
		hideGhost()
		local prefab: Instance? = ReplicatedStorage:FindFirstChild("Assets")
		for _, step in { "Models", "Structures", toType } do
			prefab = prefab and prefab:FindFirstChild(step)
		end
		if not (prefab and prefab:IsA("BasePart")) then
			return
		end
		local model = Instance.new("Model")
		local root = prefab:Clone()
		root.Parent = model
		model.PrimaryPart = root
		for _, d in model:GetDescendants() do
			if d:IsA("BasePart") then
				d.Anchored, d.CanCollide, d.CanQuery, d.CanTouch, d.CastShadow = true, false, false, false, false
				if d.Transparency < 1 then
					d.Transparency = 0.55
				end
			end
		end
		model.Name = "UpgradeGhost"
		model.Parent = Workspace
		ghost, ghostFor = model, toType
	end
	if ghost and ghost.PrimaryPart then
		local root = ghost.PrimaryPart
		local base = part.Position.Y - part.Size.Y / 2 + root.Size.Y / 2
		local yaw = math.atan2(-part.CFrame.LookVector.X, -part.CFrame.LookVector.Z)
		ghost:PivotTo(CFrame.new(part.Position.X, base, part.Position.Z) * CFrame.Angles(0, yaw, 0))
	end
end

-- A selected crystal gets a plain white outline on the ground (it has no range to show).
local nodeRing: Overlays.Ring? = nil
local nodeFor: BasePart? = nil
local function drawNode(node: BasePart?, cam: Camera)
	if node ~= nodeFor then
		if nodeRing then
			Overlays.freeRing(nodeRing)
			nodeRing = nil
		end
		nodeFor = node
		if node then
			local r = math.max(node.Size.X, node.Size.Z) / 2 + 1.5
			nodeRing = Overlays.ring(Color3.new(1, 1, 1), r, 0.22, 0.1)
		end
	end
	if node and nodeRing then
		local ground = flat(node.Position)
		Overlays.moveRing(nodeRing, ground, Overlays.scaleAt((cam.CFrame.Position - ground).Magnitude))
	end
end

local function drawRange(cam: Camera)
	local ids = Selection.ids
	local selected = if #ids == 1 then byId[ids[1]] else nil
	drawNode(if selected and selected:GetAttribute("Kind") == "Resource" and selected.Parent then selected else nil, cam)
	-- selection: dashed ring + fill
	local radius, team = nil :: number?, 0
	if selected then
		radius, team = rangeOf(selected)
	end
	if selected and radius then
		showSlot(SELECTED, selected, flat(selected.Position), radius, team, cam)
	else
		hideSlot(SELECTED)
	end
	-- hover: the same with a fainter fill (not for the thing that is selected already)
	local hovered = UnitRenderer.hovered()
	local hradius, hteam = nil :: number?, 0
	if hovered and hovered ~= selected then
		hradius, hteam = rangeOf(hovered)
	end
	if hovered and hradius then
		showSlot(HOVERED, hovered, flat(hovered.Position), hradius, hteam, cam)
	else
		hideSlot(HOVERED)
	end
	-- upgrade preview: pointer on the Upgrade button of the selected structure
	local target, toType = RangePreview.part, RangePreview.toType
	local to = if toType then Game.Structures[toType] else nil
	if target and toType and to and target == selected and target.Parent then
		if to.range then
			showSlot(PREVIEW, toType, flat(target.Position), to.range + to.radius, num(target, "Team") or 0, cam)
		else
			hideSlot(PREVIEW)
		end
		showGhost(toType, target)
	else
		hideSlot(PREVIEW)
		hideGhost()
	end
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
