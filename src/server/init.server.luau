local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage:WaitForChild("Shared").Net)
local MapBuilder = require(script.MapBuilder)
local Sim = require(script.Sim)

Players.CharacterAutoLoads = false -- players are overseers; possession comes in M2

Sim.start(MapBuilder.build())

local owner = {} -- [teamId] = Player
local budget = {} -- [Player] = commands left this second

local function assign(player: Player)
	for teamId = 1, 2 do
		if not owner[teamId] then
			owner[teamId] = player
			player:SetAttribute("Team", teamId)
			task.spawn(require(script.Overseer).spawn, player, teamId)
			return
		end
	end
	player:SetAttribute("Team", 0) -- spectator
end

Players.PlayerAdded:Connect(assign)
for _, p in Players:GetPlayers() do
	assign(p)
end
Players.PlayerRemoving:Connect(function(player)
	budget[player] = nil
end)

Net.Command.OnServerEvent:Connect(function(player, cmd)
	local left = budget[player] or 30
	if left <= 0 then
		return
	end
	budget[player] = left - 1
	local teamId = player:GetAttribute("Team")
	if owner[teamId] == player then
		Sim.execute(teamId, cmd)
	end
end)

task.spawn(function()
	while true do
		task.wait(1)
		table.clear(budget)
	end
end)

-- Any team without a player after a short grace period is run by the AI.
task.delay(4, function()
	local aiFolder = script:FindFirstChild("AI")
	local module = aiFolder and aiFolder:FindFirstChild("OpponentAI")
	if not module then
		return
	end
	local OpponentAI = require(module)
	for teamId = 1, 2 do
		if not owner[teamId] then
			owner[teamId] = true
			OpponentAI.start(Sim, teamId, "Normal")
		end
	end
end)
