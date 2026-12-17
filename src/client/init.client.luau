--!strict
-- Starts every controller in Controllers/. Each is a ModuleScript returning { start = function() }.
-- One failing controller must not take the others down.

for _, module in script:WaitForChild("Controllers"):GetChildren() do
	if module:IsA("ModuleScript") then
		task.spawn(function()
			local ok, err = pcall(function()
				(require(module :: any) :: any).start()
			end)
			if not ok then
				warn(`[client] {module.Name} failed: {err}`)
			end
		end)
	end
end
