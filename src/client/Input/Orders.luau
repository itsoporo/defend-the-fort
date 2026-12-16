--!strict
-- Turns a click target into commands for the selected own units, and marks where the order landed.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Net = require(ReplicatedStorage.Shared.Net)
local UnitDefs = require(ReplicatedStorage.Shared.Config.Units).Defs
local Selection = require(script.Parent.Parent.Selection)
local OrderLog = require(script.Parent.Parent.OrderLog)

local unitsFolder = workspace:WaitForChild("Units")

local COLORS = {
	Move = Color3.fromRGB(150, 220, 130),
	AttackMove = Color3.fromRGB(230, 80, 70),
	Attack = Color3.fromRGB(230, 80, 70),
	Gather = Color3.fromRGB(240, 205, 90),
	Garrison = Color3.fromRGB(120, 180, 240),
	Build = Color3.fromRGB(232, 220, 190),
	Formation = Color3.fromRGB(150, 220, 130),
}
local MARKER_SIZE = 7
local MARKER_TIME = 0.45

local Orders = {}

local marker: Part?
local stroke: UIStroke

-- Flat ring on the ground that shrinks away. One part, reused.
local function ping(pos: Vector3, color: Color3)
	local part = marker
	if not part then
		part = Instance.new("Part")
		part.Name = "OrderMarker"
		part.Anchored, part.CanCollide, part.CanQuery, part.CanTouch = true, false, false, false
		part.Transparency = 1
		local gui = Instance.new("SurfaceGui")
		gui.Face = Enum.NormalId.Top
		gui.CanvasSize = Vector2.new(200, 200)
		gui.LightInfluence = 0
		local ring = Instance.new("Frame")
		ring.AnchorPoint = Vector2.new(0.5, 0.5)
		ring.Position = UDim2.fromScale(0.5, 0.5)
		ring.Size = UDim2.fromScale(0.8, 0.8)
		ring.BackgroundTransparency = 1
		Instance.new("UICorner", ring).CornerRadius = UDim.new(0.5, 0)
		stroke = Instance.new("UIStroke")
		stroke.Thickness = 14
		stroke.Parent = ring
		ring.Parent = gui
		gui.Parent = part
		marker = part
	end
	assert(part)
	local shown: Part = part
	stroke.Color = color
	part.Size = Vector3.new(MARKER_SIZE, 0.1, MARKER_SIZE)
	part.Position = Vector3.new(pos.X, 0.15, pos.Z)
	part.Parent = workspace
	local tween = TweenService:Create(part, TweenInfo.new(MARKER_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Size = Vector3.new(0.5, 0.1, 0.5) })
	tween.Completed:Connect(function(state)
		if state == Enum.PlaybackState.Completed then -- a newer ping cancels this tween and keeps the part
			shown.Parent = nil
		end
	end)
	tween:Play()
end

local function send(cmd: { [string]: any }, at: Vector3?)
	Net.Command:FireServer(cmd)
	OrderLog.push(cmd) -- path lines
	if at then
		ping(at, COLORS[cmd.type])
	end
end

-- Selected ids that are living units of `team`.
function Orders.ownUnits(team: number): { number }
	local out = {}
	for _, id in Selection.ids do
		local part = unitsFolder:FindFirstChild(tostring(id))
		if part and part:GetAttribute("Team") == team and part:GetAttribute("State") ~= "Dead" then
			table.insert(out, id)
		end
	end
	return out
end

-- Splits unit ids into miners and everyone else.
function Orders.split(ids: { number }): ({ number }, { number })
	local miners, others = {}, {}
	for _, id in ids do
		local part = unitsFolder:FindFirstChild(tostring(id))
		local def = part and UnitDefs[part:GetAttribute("TypeId") :: string]
		table.insert(if def and def.role == "Miner" then miners else others, id)
	end
	return miners, others
end

-- Stop / Hold / Disperse.
function Orders.plain(team: number, type: string)
	local ids = Orders.ownUnits(team)
	if #ids > 0 then
		send({ type = type, unitIds = ids })
	end
end

-- Line up in ranks, around `pos` when given; perRow / gap shape it (nil = server defaults).
function Orders.formation(team: number, pos: Vector3?, perRow: number?, gap: number?)
	local ids = Orders.ownUnits(team)
	if #ids > 0 then
		send({ type = "Formation", unitIds = ids, position = pos, perRow = perRow, gap = gap }, pos)
	end
end

-- Context order on `target` (an entity part) or the ground point `pos`. False if nothing own is selected.
function Orders.issue(team: number, target: BasePart?, pos: Vector3?, attackMove: boolean?): boolean
	local ids = Orders.ownUnits(team)
	if #ids == 0 then
		return false
	end
	local kind = target and target:GetAttribute("Kind")
	local targetTeam = target and target:GetAttribute("Team")
	local targetId = target and target:GetAttribute("EntityId")
	local at = if target then Vector3.new(target.Position.X, 0, target.Position.Z) else pos

	if attackMove or not target or (kind == "Unit" and targetTeam == team) then
		if at then
			send({ type = attackMove and "AttackMove" or "Move", unitIds = ids, position = at }, at)
		end
	elseif kind == "Resource" then
		local miners, others = Orders.split(ids)
		if #miners > 0 then
			send({ type = "Gather", unitIds = miners, resourceId = targetId }, at)
		end
		if #others > 0 then
			send({ type = "Move", unitIds = others, position = at }, if #miners == 0 then at else nil)
		end
	elseif targetTeam == team and target:GetAttribute("Built") == false then -- own unfinished site
		local miners = Orders.split(ids)
		if #miners > 0 then
			send({ type = "Build", unitIds = miners, structureId = targetId }, at)
		end
	elseif targetTeam == team and target:GetAttribute("GarrisonCount") ~= nil then -- own keep or tower
		local who = ids
		if target:GetAttribute("TypeId") ~= "Keep" then -- towers only take ranged units
			who = {}
			for _, id in ids do
				local part = unitsFolder:FindFirstChild(tostring(id))
				local def = part and UnitDefs[part:GetAttribute("TypeId") :: string]
				if def and def.ranged then
					table.insert(who, id)
				end
			end
		end
		if #who > 0 then
			send({ type = "Garrison", unitIds = who, structureId = targetId }, at)
		end
	elseif targetTeam == team then -- own stakes / post / wall / outpost: walk to it
		send({ type = "Move", unitIds = ids, position = at }, at)
	else
		send({ type = "Attack", unitIds = ids, targetId = targetId }, at)
	end
	return true
end

return Orders
