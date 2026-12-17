--!strict
-- Ctrl + right click draws a waypoint path for the selected units: a chevron polyline from the group's
-- centre through numbered nodes. Releasing Ctrl or pressing Enter sends it as ONE Move with `path` (the
-- server queues the legs), Q cancels. Input drives it (add / commit / cancel); InputContext "waypoint" says
-- the keys are live. Nodes are clones of Assets.Templates.WaypointNode, lines are pooled Beams (Render/Overlays).
--
-- Template: Part "WaypointNode" > BillboardGui "Node" > Frame "Disc" (UIStroke) > TextLabel "Number".

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local InputContext = require(script.Parent.Parent.InputContext)
local Looks = require(script.Parent.Parent.Render.UnitLooks)
local Overlays = require(script.Parent.Parent.Render.Overlays)
local Orders = require(script.Parent.Orders)

local MAX_POINTS = 16 -- the server takes at most this many
local LIFT = 0.25

type Node = { part: Part, number: TextLabel }

local points: { Vector3 } = {}
local nodes: { Node } = {}
local free: { Node } = {}
local lines: { Overlays.Line } = {}
local connection: RBXScriptConnection? = nil
local owner = 0 -- team whose units draw from

local Waypoints = {}

function Waypoints.active(): boolean
	return #points > 0
end

local function newNode(): Node?
	local template = Overlays.template("WaypointNode")
	if not (template and template:IsA("Part")) then
		warn("[Waypoints] ReplicatedStorage.Assets.Templates.WaypointNode is missing: run tools/studio/bake_world_ui.luau")
		return nil
	end
	local part = template:Clone()
	local gui = part:FindFirstChild("Node") :: BillboardGui
	local number = (gui:FindFirstChild("Disc") :: Frame):FindFirstChild("Number") :: TextLabel
	return { part = part, number = number }
end

-- Where the group stands: the centre of the selected own units.
local function origin(): Vector3?
	local sum, n = Vector3.zero, 0
	local units = Workspace:FindFirstChild("Units")
	for _, id in Orders.ownUnits(owner) do
		local part = if units then units:FindFirstChild(tostring(id)) else nil
		if part and part:IsA("BasePart") then
			sum += Vector3.new(part.Position.X, 0, part.Position.Z)
			n += 1
		end
	end
	return if n > 0 then sum / n else nil
end

local function step()
	local cam = Workspace.CurrentCamera
	local from = origin()
	if not cam or not from then
		return
	end
	local color = Looks.Paths.Move
	for i, point in points do
		if not lines[i] then
			lines[i] = Overlays.line(color, 0.05)
		end
		local scale = Overlays.scaleAt((cam.CFrame.Position - point).Magnitude)
		Overlays.placeLine(lines[i], from, point, scale)
		from = point
	end
end

local function clear()
	for _, line in lines do
		Overlays.freeLine(line)
	end
	table.clear(lines)
	for _, node in nodes do
		node.part.Parent = nil
		table.insert(free, node)
	end
	table.clear(nodes)
	table.clear(points)
	if connection then
		connection:Disconnect()
		connection = nil
	end
	InputContext.set("waypoint", false)
end

-- One more node at `ground` (nil = the click missed the ground). The first one starts the path.
function Waypoints.add(team: number, ground: Vector3?)
	if not ground or #points >= MAX_POINTS then
		return
	end
	local node = table.remove(free) or newNode()
	if not node then
		return
	end
	owner = team
	table.insert(points, Vector3.new(ground.X, 0, ground.Z))
	table.insert(nodes, node)
	node.number.Text = tostring(#points)
	node.part.Position = Vector3.new(ground.X, LIFT, ground.Z)
	node.part.Parent = Workspace
	if not connection then
		connection = RunService.PreRender:Connect(step)
		InputContext.set("waypoint", true)
	end
end

-- Sends the path (a lone node is a plain move) and ends the mode. Safe to call when nothing is being drawn.
function Waypoints.commit(team: number)
	if #points == 0 then
		return
	end
	local sent = table.clone(points)
	clear()
	Orders.path(team, sent)
end

function Waypoints.cancel()
	if #points > 0 then
		clear()
	end
end

return Waypoints
