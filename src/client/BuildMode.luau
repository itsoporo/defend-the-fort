--!strict
-- Shared client build state: the HUD sets which structure is being placed, the input controller
-- shows the ghost and sends the Build command, either side can cancel.

local changed = Instance.new("BindableEvent")

local BuildMode = {
	current = nil :: string?, -- key of Config.Game.Structures, or nil when not placing
	Changed = changed.Event,
}

function BuildMode.set(structureType: string?)
	if BuildMode.current ~= structureType then
		BuildMode.current = structureType
		changed:Fire(structureType)
	end
end

return BuildMode
