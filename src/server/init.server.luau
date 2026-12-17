--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Net = require(ReplicatedStorage:WaitForChild("Shared").Net)
local Match = require(script.Match)
local Sim = require(script.Sim)
local Campaign = require(ReplicatedStorage.Shared.Config.Campaign)
local Save = require(ReplicatedStorage.Shared.Config.Save)
local Tutorial = require(script.Tutorial)

local passiveEnemy = false -- the tutorial stage: team 2 gets no AI

Players.CharacterAutoLoads = true -- each player gets an invisible parked avatar (Overseer.luau); the camera is client-side

local Profiles = require(script.Data.Profiles)
Profiles.start()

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

-- The match starts when the menu asks (Net.Match); until then nobody has a team. Studio can skip the menu by setting
-- the ServerStorage attribute SkipMenu = true (for scripted playtests).
local function fillWithAI()
	local OpponentAI = require(script.AI.OpponentAI)
	for teamId = 1, 2 do
		if not owner[teamId] then
			owner[teamId] = true
			if not (passiveEnemy and teamId == 2) then
				OpponentAI.start(Sim, teamId, Match.aiDifficulty())
			end
		end
	end
end

local function begin(starter: Player?, raw: any): boolean
	local campaignSlot: Save.Slot?, stageId: string?
	if type(raw) == "table" and raw.mode == "Campaign" then
		-- the save slot decides what is playable; the stage decides difficulty and gold (never the client)
		local slot = starter and Profiles.slot(starter)
		local index = if type(raw.stageId) == "string" then Campaign.index(raw.stageId) else nil
		if not (slot and index and Campaign.playable(slot, raw.stageId)) then
			return false
		end
		local stage = Campaign.Stages[index]
		raw = { mode = "Campaign", map = raw.map, fog = raw.fog, stageId = stage.id, startGold = stage.startGold, difficulty = Campaign.difficulty(slot.difficulty, stage) }
		campaignSlot, stageId = slot, stage.id
		passiveEnemy = stage.tutorial == true
	end
	Match.start(raw)
	local won, id = campaignSlot, stageId
	if won and id then
		Match.onFinish(function(winner)
			if winner == 1 then
				local unit = Campaign.recordWin(won, id, Sim.time)
				local stage = Campaign.Stages[Campaign.index(id) or 1]
				if starter then
					Net.Event:FireClient(starter, "Reward", { stage = if stage.tutorial then `TRAINING  -  {stage.name}` else `STAGE {(Campaign.index(id) or 1) - 1}  -  {stage.name}`, seconds = math.floor(Sim.time), stars = Campaign.stars(Sim.time), unit = unit })
				end
			end
		end)
	end
	if starter then
		assign(starter)
		if passiveEnemy then
			Tutorial.run(Sim, starter)
		end
	end
	for _, p in Players:GetPlayers() do
		if p ~= starter then
			assign(p)
		end
	end
	task.delay(4, fillWithAI) -- a team nobody joined within a short grace period is run by the AI
	return true
end

Net.Match.OnServerInvoke = function(player: Player, raw: any)
	if Match.started then
		return false
	end
	return begin(player, raw)
end
Players.PlayerAdded:Connect(function(p)
	if Match.started then
		assign(p)
	end
end)
if RunService:IsStudio() then
	local ServerStorage = game:GetService("ServerStorage")
	local preview = ServerStorage:GetAttribute("Preview") -- a meta screen to open with fixture data (client Controllers/Preview)
	if preview then
		ReplicatedStorage:SetAttribute("Preview", preview)
	elseif ServerStorage:GetAttribute("SkipMenu") then
		begin(nil, nil)
	end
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
		win = function(teamId: number) -- end the match now with teamId as the winner
			Sim.finish(teamId)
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
