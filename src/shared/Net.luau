--!strict
-- Remotes. Command: client -> server orders. Event: server -> all clients (VFX/notifications).
-- See docs/CONTRACTS.md for payloads.

local RunService = game:GetService("RunService")

local function get(name: string): RemoteEvent
	if RunService:IsServer() then
		local r = script:FindFirstChild(name) or Instance.new("RemoteEvent")
		r.Name = name
		r.Parent = script
		return r :: RemoteEvent
	end
	return script:WaitForChild(name) :: RemoteEvent
end

local function getFunction(name: string): RemoteFunction
	if RunService:IsServer() then
		local r = script:FindFirstChild(name) or Instance.new("RemoteFunction")
		r.Name = name
		r.Parent = script
		return r :: RemoteFunction
	end
	return script:WaitForChild(name) :: RemoteFunction
end

return {
	Command = get("Command"),
	Event = get("Event"),
	Data = getFunction("Data"), -- saves: client asks, server answers (src/server/Data/Profiles)
	Match = getFunction("Match"), -- menu -> server: Match(config) starts the one match of this server (init.server)
}
