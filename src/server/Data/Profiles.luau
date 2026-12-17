--!strict
-- Player saves with ProfileStore (session locked, autosaved). In Studio without API access ProfileStore falls back to
-- a mock store by itself. One profile per player ("Player_<UserId>"), up to Save.MaxSlots campaign slots inside it.
-- Other server modules use Profiles.data(player) / Profiles.slot(player); the client uses the "Data" RemoteFunction.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ProfileStore = require(script.Parent.Parent.Vendor.ProfileStore)
local Save = require(ReplicatedStorage.Shared.Config.Save)
local Net = require(ReplicatedStorage.Shared.Net)

type Data = Save.Data

local Profiles = {}

local store = ProfileStore.New("BloxWarsPlayer1", Save.Template :: any)
local profiles: { [Player]: any } = {}
local lastCall: { [Player]: number } = {}

function Profiles.data(player: Player): Data?
	local p = profiles[player]
	return if p then p.Data else nil
end

-- Waits (up to `timeout` s) for the player's profile to load.
function Profiles.wait(player: Player, timeout: number?): Data?
	local deadline = os.clock() + (timeout or 10)
	while not profiles[player] and player.Parent and os.clock() < deadline do
		task.wait(0.1)
	end
	return Profiles.data(player)
end

-- The slot the player is playing now, or nil (no slot picked / not loaded).
function Profiles.slot(player: Player): Save.Slot?
	local d = Profiles.data(player)
	return if d and d.activeSlot > 0 then d.slots[tostring(d.activeSlot)] else nil
end

local function summary(d: Data)
	local out = {}
	for i = 1, Save.MaxSlots do
		local s = d.slots[tostring(i)]
		out[i] = if s then { difficulty = s.difficulty, stage = s.stage, units = #s.units, skillPoints = s.skillPoints, playTime = s.playTime, done = s.done, unitList = s.units } else false
	end
	return { slots = out, activeSlot = d.activeSlot, settings = d.settings, ranked = d.ranked }
end

local function validSlot(n: any): number?
	return if type(n) == "number" and n == math.floor(n) and n >= 1 and n <= Save.MaxSlots then n else nil
end

-- Client requests: { action = "GetSlots" | "NewSlot" | "DeleteSlot" | "SelectSlot" | "Settings", ... } -> { ok, error?, data? }
local function handle(player: Player, req: any): any
	local now = os.clock()
	if now - (lastCall[player] or 0) < 0.15 then
		return { ok = false, error = "slow down" }
	end
	lastCall[player] = now
	local d = Profiles.data(player)
	if not d or type(req) ~= "table" then
		return { ok = false, error = "not loaded" }
	end
	local action = req.action
	if action == "GetSlots" then
		return { ok = true, data = summary(d) }
	elseif action == "NewSlot" then
		local n = validSlot(req.slot)
		if not n or d.slots[tostring(n)] or not table.find(Save.Difficulties, req.difficulty) then
			return { ok = false, error = "bad slot" }
		end
		d.slots[tostring(n)] = Save.newSlot(req.difficulty)
		d.activeSlot = n
		return { ok = true, data = summary(d) }
	elseif action == "DeleteSlot" then
		local n = validSlot(req.slot)
		if not n or not d.slots[tostring(n)] then
			return { ok = false, error = "bad slot" }
		end
		d.slots[tostring(n)] = nil
		if d.activeSlot == n then
			d.activeSlot = 0
		end
		return { ok = true, data = summary(d) }
	elseif action == "SelectSlot" then
		local n = validSlot(req.slot)
		if not n or not d.slots[tostring(n)] then
			return { ok = false, error = "bad slot" }
		end
		d.activeSlot = n
		return { ok = true, data = summary(d) }
	elseif action == "Settings" then
		for _, key in { "music", "sfx" } do
			local v = req[key]
			if type(v) == "number" and v >= 0 and v <= 1 then
				(d.settings :: any)[key] = v
			end
		end
		return { ok = true, data = summary(d) }
	end
	return { ok = false, error = "unknown action" }
end

local function onJoin(player: Player)
	local profile = store:StartSessionAsync("Player_" .. player.UserId, {
		Cancel = function()
			return player.Parent ~= Players
		end,
	})
	if not profile then
		player:Kick("Your save could not be loaded. Please rejoin.")
		return
	end
	profile:AddUserId(player.UserId)
	profile:Reconcile()
	Save.migrate(profile.Data :: any)
	profile.OnSessionEnd:Connect(function()
		profiles[player] = nil
		player:Kick("Your save was opened on another server. Please rejoin.")
	end)
	if player.Parent == Players then
		profiles[player] = profile
	else
		profile:EndSession()
	end
end

function Profiles.start()
	Net.Data.OnServerInvoke = handle
	Players.PlayerAdded:Connect(function(player)
		task.spawn(onJoin, player)
	end)
	for _, p in Players:GetPlayers() do
		task.spawn(onJoin, p)
	end
	Players.PlayerRemoving:Connect(function(player)
		local profile = profiles[player]
		profiles[player] = nil
		lastCall[player] = nil
		if profile then
			profile:EndSession()
		end
	end)
end

return Profiles
