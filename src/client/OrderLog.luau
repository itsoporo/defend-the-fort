--!strict
-- Orders this client sent, per unit, for the path lines (Controllers/PathLines). The server does not
-- replicate orders, so whoever fires Net.Command also calls OrderLog.push(cmd) with the same table.
-- One leg table is shared by every unit of a command, so the drawing can group them by identity.

export type Leg = { type: string, pos: Vector3?, target: number?, t: number }

local OrderLog = {}

OrderLog.legs = {} :: { [number]: { Leg } } -- unit id -> its legs, first = current

-- which command field names the target entity, per order type
local TARGET: { [string]: string } = { Attack = "targetId", Gather = "resourceId", Build = "structureId", Garrison = "structureId" }

function OrderLog.push(cmd: { [string]: any })
	local ids = cmd.unitIds
	local kind = cmd.type
	if type(ids) ~= "table" or type(kind) ~= "string" then
		return
	end
	if kind == "Stop" or kind == "Hold" or kind == "Disperse" or (kind == "Formation" and cmd.position == nil) then
		for _, id in ids do
			OrderLog.legs[id] = nil
		end
		return
	end
	local key = TARGET[kind]
	local target = if key and type(cmd[key]) == "number" then cmd[key] :: number else nil
	local pos = if typeof(cmd.position) == "Vector3" then cmd.position :: Vector3 else nil
	local legs: { Leg } = {}
	if kind == "Move" and type(cmd.path) == "table" then -- a waypoint path: one leg per node, walked in order
		for _, point in cmd.path :: { Vector3 } do
			table.insert(legs, { type = kind, pos = point, target = nil, t = os.clock() })
		end
	elseif target or pos then
		table.insert(legs, { type = kind, pos = pos, target = target, t = os.clock() })
	end
	if #legs == 0 then
		return -- nothing to point at (wall links, upgrades, ...)
	end
	for _, id in ids do
		local list = OrderLog.legs[id]
		if cmd.queue ~= true or not list then
			list = {}
			OrderLog.legs[id] = list
		end
		for _, leg in legs do
			table.insert(list, leg)
		end
	end
end

return OrderLog
