-- Camera helpers. The camera itself is Roblox's default one following the player's ghost character:
-- this only converts screen points to ground points and links the character to the minimap.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = require(ReplicatedStorage.Shared.Config.Game)

local Camera = {}

-- Ground point (Y = 0) under a screen position, clamped to the map. Nil when the ray misses the ground.
function Camera.groundAt(x: number, y: number): Vector3?
	local ray = workspace.CurrentCamera:ScreenPointToRay(x, y)
	if ray.Direction.Y > -1e-3 or ray.Origin.Y <= 0 then
		return nil
	end
	local p = ray.Origin + ray.Direction * (-ray.Origin.Y / ray.Direction.Y)
	local m = Game.Map
	return Vector3.new(math.clamp(p.X, -m.halfLength, m.halfLength), 0, math.clamp(p.Z, -m.halfWidth, m.halfWidth))
end

function Camera.start()
	local player = Players.LocalPlayer

	-- Minimap click = fast travel: the ghost character jumps there.
	-- shortcut: bound to the camera that exists now; rebind if workspace.CurrentCamera is ever replaced
	local cam = workspace.CurrentCamera
	cam:GetAttributeChangedSignal("FocusRequest"):Connect(function()
		local p, character = cam:GetAttribute("FocusRequest"), player.Character
		if typeof(p) == "Vector3" and character then
			character:PivotTo(character:GetPivot().Rotation + p + Vector3.new(0, 4, 0))
		end
		if p ~= nil then
			cam:SetAttribute("FocusRequest", nil) -- so the same spot can be requested twice in a row
		end
	end)

	-- Where the player is, for the minimap.
	task.spawn(function()
		while true do
			local character = player.Character
			if character then
				local p = character:GetPivot().Position
				workspace.CurrentCamera:SetAttribute("Focus", Vector3.new(p.X, 0, p.Z))
			end
			task.wait(0.2)
		end
	end)
end

return Camera
