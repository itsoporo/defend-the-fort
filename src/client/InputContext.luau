--!strict
-- What the keyboard / mouse currently mean, so no two actions fight over a key (see Config/Keys).
--   "world" | "panel" | "formation" | "waypoint" | "possess" | "build" | "power" | "attack"
-- build and power come from BuildMode / PowerMode by themselves. The Input controller sets "attack" (G armed)
-- "formation" (F held) and "waypoint" (Ctrl+right-click path being drawn); the HUD sets "panel" while a Z / X / C panel is open; the possession code sets
-- "possess". `set(name, on)` toggles one of those flags; get() returns the highest-priority one that is on.

local BuildMode = require(script.Parent.BuildMode)
local PowerMode = require(script.Parent.PowerMode)

local changed = Instance.new("BindableEvent")

local PRIORITY = { "power", "build", "possess", "formation", "waypoint", "attack", "panel" } -- placing / casting wins over possession: you can still buy while driving a unit
local flags: { [string]: boolean } = {}

local InputContext = {
	changed = changed.Event :: RBXScriptSignal, -- fires the new context name
}

function InputContext.get(): string
	for _, name in PRIORITY do
		local on = if name == "power" then PowerMode.current ~= nil elseif name == "build" then BuildMode.current ~= nil else flags[name]
		if on then
			return name
		end
	end
	return "world"
end

local last = "world"
local function refresh()
	local now = InputContext.get()
	if now ~= last then
		last = now
		changed:Fire(now)
	end
end

-- Turns the flag `name` ("attack" / "formation" / "waypoint" / "panel" / "possess") on or off (on defaults to true).
function InputContext.set(name: string, on: boolean?)
	assert(table.find(PRIORITY, name) and name ~= "power" and name ~= "build", "InputContext.set: bad flag " .. name)
	flags[name] = if on == nil then true else on
	refresh()
end

BuildMode.Changed:Connect(refresh)
PowerMode.Changed:Connect(refresh)

return InputContext
