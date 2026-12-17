--!strict
-- Turns a click target into commands for the selected own units, and marks where the order landed
-- (Input/MoveFx: an arrow drops into a ring, green for moves, red for attacks).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local Game = require(ReplicatedStorage.Shared.Config.Game)
local UnitDefs = require(ReplicatedStorage.Shared.Config.Units).Defs
local Selection = require(script.Parent.Parent.Selection)
local OrderLog = require(script.Parent.Parent.OrderLog)
local MoveFx = require(script.Parent.MoveFx)

local unitsFolder = workspace:WaitForChild("Units")
local structuresFolder = workspace:WaitForChild("Structures")

local COLORS = {
	Move = Color3.fromRGB(150, 220, 130),
	AttackMove = Color3.fromRGB(230, 80, 70),
	Attack = Color3.fromRGB(230, 80, 70),
	Gather = Color3.fromRGB(240, 205, 90),
	Garrison = Color3.fromRGB(120, 180, 240),
	Build = Color3.fromRGB(232, 220, 190),
	Formation = Color3.fromRGB(150, 220, 130),
}

local Orders = {
	rallyArmed = false, -- "Set rally" pressed on the Barracks billboard (UI/BarracksBoard): the next ground click places it
}

local function send(cmd: { [string]: any }, at: Vector3?)
	Net.Command:FireServer(cmd)
	OrderLog.push(cmd) -- path lines
	if at then
		MoveFx.play(at, COLORS[cmd.type])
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

-- Ctrl + right click path: the selected units walk the points in order (one Move with `path`; the server queues the legs).
function Orders.path(team: number, points: { Vector3 }): boolean
	local ids = Orders.ownUnits(team)
	local last = points[#points]
	if #ids == 0 or not last then
		return false
	end
	send({ type = "Move", unitIds = ids, position = last, path = points }, last)
	return true
end

-- Stop / Hold / Disperse.
function Orders.plain(team: number, type: string)
	local ids = Orders.ownUnits(team)
	if #ids > 0 then
		send({ type = type, unitIds = ids })
	end
end

-- Line up around `pos` when given; kind (Shared/Formations.Types, nil = Line), perRow / gap shape it (nil = server defaults).
function Orders.formation(team: number, pos: Vector3?, perRow: number?, gap: number?, kind: string?)
	local ids = Orders.ownUnits(team)
	if #ids > 0 then
		send({ type = "Formation", unitIds = ids, position = pos, perRow = perRow, gap = gap, formation = kind }, pos)
	end
end

---- Per-unit orders (the billboard over a single selected unit) ----

local function unit(id: number): (BasePart?, string?)
	local part = unitsFolder:FindFirstChild(tostring(id))
	if part and part:IsA("BasePart") and part:GetAttribute("State") ~= "Dead" then
		return part, part:GetAttribute("TypeId") :: string
	end
	return nil, nil
end

local function myTeam(): number
	return (Players.LocalPlayer:GetAttribute("Team") :: number?) or 0
end

-- Attack-move this unit alone to the enemy statue (its keep when the statue is not built). False for miners.
function Orders.send(unitId: number): boolean
	local team = myTeam()
	local part, typeId = unit(unitId)
	local def = typeId and UnitDefs[typeId]
	local enemy = Game.Teams[3 - team]
	if not part or part:GetAttribute("Team") ~= team or not def or def.role == "Miner" or not enemy then
		return false
	end
	local at = enemy.statue
	send({ type = "AttackMove", unitIds = { unitId }, position = Vector3.new(at.X, 0, at.Z) }, at)
	return true
end

-- Walk this unit back to its team's rally point in front of the keep gate.
function Orders.recall(unitId: number): boolean
	local team = myTeam()
	local part = unit(unitId)
	local home = Game.Teams[team]
	if not part or part:GetAttribute("Team") ~= team or not home then
		return false
	end
	local at = home.rally
	send({ type = "Move", unitIds = { unitId }, position = Vector3.new(at.X, 0, at.Z) }, at)
	return true
end

-- Garrison this unit in the nearest own finished keep / outpost / tower with a free spot (towers take ranged units only).
function Orders.garrison(unitId: number): boolean
	local team = myTeam()
	local part, typeId = unit(unitId)
	local def = typeId and UnitDefs[typeId]
	if not part or part:GetAttribute("Team") ~= team or not def then
		return false
	end
	local best: BasePart?, bestDist = nil, math.huge
	for _, s in structuresFolder:GetChildren() do
		local count = s:GetAttribute("GarrisonCount") :: number?
		local sid = s:GetAttribute("TypeId") :: string?
		local sdef = sid and Game.Structures[sid]
		local capacity = if sid == "Keep" then Game.Keep.capacity elseif sdef then sdef.capacity else nil
		if s:IsA("BasePart") and count and capacity and count < capacity and s:GetAttribute("Team") == team and s:GetAttribute("Built") ~= false
			and (sid == "Keep" or not (sdef and sdef.post) or def.ranged) then
			local d = (s.Position - part.Position).Magnitude
			if d < bestDist then
				best, bestDist = s, d
			end
		end
	end
	if not best then
		return false
	end
	send({ type = "Garrison", unitIds = { unitId }, structureId = best:GetAttribute("EntityId") }, Vector3.new(best.Position.X, 0, best.Position.Z))
	return true
end

-- The own miner nearest to `at`: an idle one if any, else any living one (not garrisoned).
local function nearestMiner(at: Vector3): number?
	local team = myTeam()
	local best, bestDist, idle = nil, math.huge, false
	for _, part in unitsFolder:GetChildren() do
		local def = UnitDefs[part:GetAttribute("TypeId") :: string]
		local state = part:GetAttribute("State")
		if part:IsA("BasePart") and part:GetAttribute("Team") == team and def and def.role == "Miner" and state ~= "Dead" and state ~= "Garrisoned" then
			local free = state == "Idle" or not part:GetAttribute("Building") -- a miner raising another site is the last pick
			local d = (part.Position - at).Magnitude
			if (free and not idle) or (free == idle and d < bestDist) then
				best, bestDist, idle = part:GetAttribute("EntityId") :: number, d, free
			end
		end
	end
	return best
end

-- Crystal billboard "Send miner": the nearest idle (else any) miner mines it.
function Orders.sendMiner(resource: BasePart): boolean
	local id = nearestMiner(resource.Position)
	if not id then
		return false
	end
	send({ type = "Gather", unitIds = { id }, resourceId = resource:GetAttribute("EntityId") }, Vector3.new(resource.Position.X, 0, resource.Position.Z))
	return true
end

-- Miner billboard Gold / Mana buttons: this miner now works the nearest node of that kind.
function Orders.mine(unitId: number, resType: string): boolean
	if not unit(unitId) then
		return false
	end
	send({ type = "Gather", unitIds = { unitId }, resType = resType })
	return true
end

-- Build-site billboard "Assign builder": the nearest idle (else any) miner builds it right now.
function Orders.assignBuilder(site: BasePart): boolean
	local id = nearestMiner(site.Position)
	if not id then
		return false
	end
	send({ type = "Build", unitIds = { id }, structureId = site:GetAttribute("EntityId") }, Vector3.new(site.Position.X, 0, site.Position.Z))
	return true
end

-- Unit billboard "Control": take direct control of this unit (same command as the P key).
function Orders.control(unitId: number): boolean
	local part = unit(unitId)
	if not part then
		return false
	end
	Net.Command:FireServer({ type = "Possess", unitId = unitId })
	return true
end

function Orders.armRally(on: boolean)
	Orders.rallyArmed = on
end

-- Sends SetRally for the Barracks and leaves the armed state. `pos` nil (click on the sky): stays armed.
function Orders.placeRally(pos: Vector3?)
	if pos then
		Orders.rallyArmed = false
		Net.Command:FireServer({ type = "SetRally", position = pos })
		MoveFx.play(pos, COLORS.Move)
	end
end

-- Context order on `target` (an entity part) or the ground point `pos`. False if nothing own is selected.
function Orders.issue(team: number, target: BasePart?, pos: Vector3?, attackMove: boolean?): boolean
	if Orders.rallyArmed then -- a right click backs out of "Set rally"
		Orders.rallyArmed = false
		return true
	end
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
