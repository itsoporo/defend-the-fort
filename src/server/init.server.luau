--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Net = require(ReplicatedStorage:WaitForChild("Shared").Net)
local Match = require(script.Match)
local Sim = require(script.Sim)

Players.CharacterAutoLoads = true -- each player gets an invisible parked avatar (Overseer.luau); the camera is client-side

require(script.Data.Profiles).start()
Match.start() -- default config until the menu exists (P1.1)

local owner: { [number]: Player | boolean } = {} -- [teamId] = Player, or true for the AI
local budget: { [Player]: number } = {} -- [Player] = commands left this second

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
	if typeof(teamId) == "number" and owner[teamId] == player then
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
	local OpponentAI = require(script.AI.OpponentAI)
	for teamId = 1, 2 do
		if not owner[teamId] then
			owner[teamId] = true
			OpponentAI.start(Sim, teamId, Match.aiDifficulty())
		end
	end
end)

-- Studio-only test hook: playtests driven from Studio tools can't require the live Sim (separate module
-- cache), so they invoke ServerStorage.DevSim. Never exists in a live server.
if RunService:IsStudio() then
	local actions: { [string]: (...any) -> ...any } = {
		gold = function(teamId: number, n: number)
			Sim.teams[teamId].gold += n
		end,
		mana = function(teamId: number, n: number)
			Sim.teams[teamId].mana += n
		end,
		tier = function(teamId: number, n: number) -- jump to keep tier n (pop cap only: no model change), for testing tier-gated units
			local team = Sim.teams[teamId]
			team.tier, team.popCap = n, require(ReplicatedStorage.Shared.Config.Game).KeepTiers[n].popCap
		end,
		spawn = function(teamId: number, typeId: string, n: number, x: number, z: number) -- n units in a block around (x, z)
			for i = 1, n do
				local u = Sim.spawnUnit(teamId, typeId, Vector3.new(x + (i % 4) * 2, 0, z + math.floor(i / 4) * 2))
				local team = Sim.teams[teamId] -- nil for team 3: loose Wildkin with no den
				if team then
					team.pop += u.def.pop
				end
			end
		end,
		command = function(teamId: number, cmd: any)
			return Sim.execute(teamId, cmd)
		end,
		hurt = function(id: number, amount: number) -- damage one entity (a Statue, a unit...) as if from an unknown source
			local e = Sim.entities[id]
			if e then
				Sim.damage(e, amount)
			end
		end,
		-- one line per entity of a team: kind/typeId, hp, position, state, order, garrison (pass typeId to filter)
		dump = function(teamId: number, typeId: string?)
			local lines: { string } = {}
			for id, e in Sim.entities do
				if e.team == teamId and (not typeId or e.typeId == typeId) then
					local o = e.order
					table.insert(lines, `{e.typeId}#{id} hp {math.ceil(e.hp)}/{e.maxHp} ({math.round(e.pos.X)},{math.round(e.pos.Z)}) {e.state or ""} {o and o.type or "-"} {e.garrisonedIn or ""}`)
				end
			end
			table.sort(lines)
			return table.concat(lines, "\n")
		end,
		-- Wildkin camps: one line per camp (members' type, hp, position, state); "respawn" makes cleared
		-- camps due now (they still wait until nobody stands at the den).
		camps = function(respawn: string?)
			local lines: { string } = {}
			for _, camp in Sim.camps do
				if respawn == "respawn" and camp.respawnAt then
					camp.respawnAt = Sim.time
				end
				local parts = { `{camp.def.name} respawnAt={camp.respawnAt and math.round(camp.respawnAt - Sim.time) or "-"}` }
				for _, m in camp.members do
					if Sim.entities[m.id] == m then
						table.insert(parts, `{m.typeId}#{m.id} {math.ceil(m.hp)}/{m.maxHp} ({math.round(m.pos.X)},{math.round(m.pos.Z)}) {m.state}`)
					end
				end
				table.insert(lines, table.concat(parts, " | "))
			end
			return table.concat(lines, "\n")
		end,
	}
	local dev = Instance.new("BindableFunction")
	dev.Name = "DevSim"
	dev.OnInvoke = function(action: string, ...)
		return actions[action](...)
	end
	dev.Parent = game:GetService("ServerStorage")
end
