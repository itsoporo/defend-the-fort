--!strict
-- Shared power-targeting state, like BuildMode: the Powers controller sets which power is being
-- aimed and draws the ring; the Input controller feeds `pointer`, casts on a left click / tap and
-- cancels on right click / Escape (so that click never selects or orders units).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)

local changed = Instance.new("BindableEvent")

local PowerMode = {
	current = nil :: string?, -- key of Config.Powers.Defs, or nil when not aiming
	pointer = nil :: Vector3?, -- screen position the ring follows (nil on touch until a finger lands)
	Changed = changed.Event,
}

function PowerMode.set(power: string?)
	if PowerMode.current ~= power then
		PowerMode.current = power
		changed:Fire(power)
	end
end

-- Cast the aimed power at a ground point (the server validates everything) and stop aiming.
function PowerMode.cast(ground: Vector3?)
	if PowerMode.current and ground then
		Net.Command:FireServer({ type = "Cast", power = PowerMode.current, position = ground })
	end
	PowerMode.set(nil)
end

return PowerMode
