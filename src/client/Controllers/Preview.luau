--!strict
-- Preview harness: open one meta screen with fixture data without playing a match (one server = one match, and most
-- screens come after the match). In Studio set ServerStorage attribute Preview = "<Name>" in Edit, then Play; the server
-- copies it to ReplicatedStorage. Screens register themselves: Preview.register("Reward", function() ... end).
-- The menu hides itself while a preview is set. Remove the attribute afterwards (place content).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Preview = {}
local screens: { [string]: () -> () } = {}

function Preview.register(name: string, open: () -> ())
	screens[name] = open
end

function Preview.start()
	local name = ReplicatedStorage:GetAttribute("Preview")
	if type(name) ~= "string" then
		return
	end
	task.wait(1) -- let the other controllers register their screens
	local open = screens[name]
	if open then
		open()
	else
		warn(`[Preview] no screen registered as {name}`)
	end
end

return Preview
