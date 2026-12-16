local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Net = require(ReplicatedStorage:WaitForChild("Shared").Net)
local MapBuilder = require(script.MapBuilder)
local Sim = require(script.Sim)

Players.CharacterAutoLoads = true -- players walk the field as ghosts of their own avatar

Sim.start(MapBuilder.build())

local owner = {} -- [teamId] = Player
local budget = {} -- [Player] = commands left this second

local function assign(player: Player)
	for teamId = 1, 2 do
		if not owner[teamId] then
			owner[teamId] = player
			player:SetAttribute("Team", teamId)
			require(script.Overseer).attach(player, teamId)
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

-- Studio-only test hook: playtests driven from Studio tools can't require the live Sim (separate module
-- cache), so they invoke ServerStorage.DevSim. Never exists in a live server.
if RunService:IsStudio() then
	local actions = {
		gold = function(teamId, n)
			Sim.teams[teamId].gold += n
		end,
		mana = function(teamId, n)
			Sim.teams[teamId].mana += n
		end,
		spawn = function(teamId, typeId, n, x, z) -- n units in a block around (x, z)
			for i = 1, n do
				local u = Sim.spawnUnit(teamId, typeId, Vector3.new(x + (i % 4) * 2, 0, z + math.floor(i / 4) * 2))
				Sim.teams[teamId].pop += u.def.pop
			end
		end,
		command = function(teamId, cmd)
			return Sim.execute(teamId, cmd)
		end,
	}
	local dev = Instance.new("BindableFunction")
	dev.Name = "DevSim"
	dev.OnInvoke = function(action: string, ...)
		return actions[action](...)
	end
	dev.Parent = game:GetService("ServerStorage")
end
