--!strict
-- Under-attack alerts (the server's Alert event, docs/CONTRACTS.md): an amber toast and a ring that grows and fades on
-- the minimap where it happened (a clone of Hud.Templates.MinimapPing, baked by tools/studio/bake_hud.luau; skipped when
-- an older bake lacks it).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Game = require(ReplicatedStorage.Shared.Config.Game)

local TEXT: { [string]: string } = {
	Miners = "Your miners are under attack",
	Army = "Your army is under attack",
	Structure = "A structure is under attack",
	Statue = "Your Statue is under attack",
}
local PING_TIME, PING_SIZE = 1.6, 64
local PING = TweenInfo.new(PING_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local MAP_X, MAP_Z = Game.Map.halfLength, Game.Map.halfWidth

local Alerts = {}

-- Returns the handler for one Alert event's data (already filtered to the local team).
function Alerts.start(map: GuiObject, templates: Instance, toast: (string, boolean?, string?) -> ()): (any) -> ()
	local ping = templates:FindFirstChild("MinimapPing")
	return function(data: any)
		local text = TEXT[data.kind]
		if not text then
			return
		end
		toast(text, false, "alert")
		local pos = data.position
		if ping and ping:IsA("GuiObject") and typeof(pos) == "Vector3" then
			local ring = ping:Clone()
			ring.Position = UDim2.fromScale((pos.X + MAP_X) / (2 * MAP_X), (pos.Z + MAP_Z) / (2 * MAP_Z))
			ring.Parent = map
			TweenService:Create(ring, PING, { Size = UDim2.fromOffset(PING_SIZE, PING_SIZE) }):Play()
			local stroke = ring:FindFirstChildWhichIsA("UIStroke")
			if stroke then
				TweenService:Create(stroke, PING, { Transparency = 1 }):Play()
			end
			task.delay(PING_TIME, ring.Destroy, ring)
		end
	end
end

return Alerts
