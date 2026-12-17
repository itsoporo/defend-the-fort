--!strict
-- The campaign map (baked: StarterGui.CampaignMap, tools/studio/bake_campaign_map.luau): a painted realm with one node per stage
-- on a dotted road. Opened from the main menu's Campaign entry (CampaignMap.open); BEGIN starts the stage through Net.Match.
-- Node states: done (gold + stars), current (pulsing, START HERE on the tutorial), open (replayable), locked (dim).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Net = require(ReplicatedStorage:WaitForChild("Shared").Net)
local Campaign = require(ReplicatedStorage.Shared.Config.Campaign)
local Save = require(ReplicatedStorage.Shared.Config.Save)
local Units = require(ReplicatedStorage.Shared.Config.Units)
local UnitIcons = require(ReplicatedStorage.Shared.Config.UnitIcons)
local Fx = require(script.Parent.Parent.UI.Fx)
local Preview = require(script.Parent.Preview)

local CampaignMap = {}

local GOLD, STAR_OFF = Color3.fromRGB(255, 196, 64), Color3.fromRGB(70, 76, 96)
local SLATE = Color3.fromRGB(26, 32, 50)
local LOCKED, TRAIL_OFF = Color3.fromRGB(34, 38, 52), Color3.fromRGB(40, 36, 30)
local ON_SLOT = Color3.fromRGB(120, 92, 24)

local open: (onClose: (() -> ())?) -> () = function(onClose) -- not baked: hand the screen straight back
	if onClose then
		onClose()
	end
end

-- Opens the map; onClose runs when the player goes Back.
function CampaignMap.open(onClose: (() -> ())?)
	open(onClose)
end

function CampaignMap.start()
	local gui: any = Players.LocalPlayer:WaitForChild("PlayerGui"):WaitForChild("CampaignMap", 10)
	if not gui then
		warn("[CampaignMap] StarterGui.CampaignMap is not baked (tools/studio/bake_campaign_map.luau)")
		return
	end
	local camera = Workspace.CurrentCamera :: Camera
	local content, card, top = gui.Content, gui.Content.Card, gui.Content.Top
	local slots: any = nil -- the Data remote's GetSlots summary
	local selected: string = Campaign.Stages[1].id
	local newDifficulty = "Medium"
	local starting = false
	local closeCb: (() -> ())? = nil
	local pulses: { [string]: Tween } = {}
	local previewSlot: any = nil -- Preview fixture instead of the real save

	local function fit()
		local view = camera.ViewportSize
		content.Scale.Scale = math.clamp(math.min(view.X / 1280, view.Y / 720), 0.4, 1.6)
	end
	fit()
	camera:GetPropertyChangedSignal("ViewportSize"):Connect(fit)
	Fx.wireAll(gui)

	local function activeSlot(): any
		if previewSlot then
			return previewSlot
		end
		return slots and slots.slots[slots.activeSlot]
	end

	local function paint()
		local slot = activeSlot()
		for i, s in Campaign.Stages do
			local node = content.Nodes[s.id]
			local isDone = slot ~= nil and slot.done ~= nil and slot.done[s.id] ~= nil
			local reachable = slot ~= nil and i <= slot.stage
			local current = slot ~= nil and i == slot.stage and not isDone
			local fresh = slot == nil and i == 1 -- no save yet: point at the tutorial
			node.BackgroundColor3 = if isDone then Color3.fromRGB(112, 84, 20) elseif reachable or fresh then SLATE else LOCKED
			node.Rim.Color = if isDone or reachable or fresh then (if s.boss then Color3.fromRGB(226, 72, 66) else GOLD) else Color3.fromRGB(86, 92, 110)
			node.Rim.Thickness = if s.id == selected then 7 else 4
			node.Num.TextTransparency = if reachable or fresh then 0 else 0.55
			node.Num.Text = if s.tutorial then "T" elseif s.boss then "\u{2620}" else tostring(i - 1)
			node.Pulse.Visible = current or fresh
			node.Tag.Visible = (current or fresh) and s.tutorial == true
			local p = pulses[s.id]
			if (current or fresh) and not p then
				node.Pulse.Size = UDim2.fromScale(1, 1)
				node.Pulse.UIStroke.Transparency = 0.1
				p = TweenService:Create(node.Pulse, TweenInfo.new(1.1, Enum.EasingStyle.Sine, Enum.EasingDirection.Out, -1), { Size = UDim2.fromScale(1.5, 1.5) })
				pulses[s.id] = p
				p:Play()
			elseif not (current or fresh) and p then
				p:Cancel()
				pulses[s.id] = nil
			end
		end
		for i = 1, #Campaign.Stages - 1 do
			local lit = slot ~= nil and slot.stage > i
			for _, d in content.Trail["Seg" .. i]:GetChildren() do
				d.BackgroundColor3 = if lit then GOLD else TRAIL_OFF
				d.BackgroundTransparency = if lit then 0 else 0.15
			end
		end
		-- slot chips
		for i = 1, Save.MaxSlots do
			local sl = slots and slots.slots[i]
			local b = top.Slots["Slot" .. i]
			b.Text = if sl then `SLOT {i}\n{string.upper(sl.difficulty)}  {math.max(sl.stage - 1, 0)}/{#Campaign.Stages - 1}` else `SLOT {i}\nNEW GAME`
			local on = slots ~= nil and slots.activeSlot == i
			b.BackgroundColor3 = if on then ON_SLOT else SLATE
			b.Rim.Transparency = if on then 0 else 0.6
		end
		top.Slots.Difficulty.Text = "NEW GAME: " .. string.upper(newDifficulty)
		-- stage card
		local idx = Campaign.index(selected) or 1
		local stage = Campaign.Stages[idx]
		card.Title.Text = string.upper(if stage.tutorial then "Training Grounds" else `Stage {idx - 1}: {stage.name}`)
		card.Blurb.Text = stage.blurb
		local def: any = if stage.unlock then Units.Defs[stage.unlock] else nil
		card.Reward.Visible = def ~= nil
		if def then
			local owned = slot ~= nil and slot.unitList ~= nil and table.find(slot.unitList, stage.unlock) ~= nil
			card.Reward.Icon.Image = UnitIcons[stage.unlock :: string] or ""
			card.Reward.Label.Text = (if owned then "UNLOCKED  " else "WIN TO UNLOCK  ") .. string.upper(def.name)
		end
		local best = slot ~= nil and slot.done ~= nil and slot.done[selected] or nil
		local starCount = if best then Campaign.stars(best.best) else 0
		for i = 1, 3 do
			card.Stars["S" .. i].TextColor3 = if i <= starCount then GOLD else STAR_OFF
		end
		local playable = slot ~= nil and Campaign.playable(slot, selected)
		card.Begin.Text = if starting then "..." elseif slot == nil then "PICK A SLOT" elseif not playable then "LOCKED" elseif best then "REPLAY" else "BEGIN"
		card.Begin.BackgroundColor3 = if playable then GOLD else Color3.fromRGB(52, 58, 76)
		card.Begin.TextColor3 = if playable then Color3.fromRGB(40, 28, 8) else Color3.fromRGB(160, 166, 180)
		card.Status.Text = if slot ~= nil and not playable then "Win the stage before it to open this road." else ""
		for _, s in Campaign.Stages do
			content.Nodes[s.id].Label.TextColor3 = if s.id == selected then Color3.fromRGB(255, 255, 255) else Color3.fromRGB(255, 226, 160)
		end
	end

	local function refresh()
		if previewSlot then
			paint()
			return
		end
		local ok, r = pcall(function()
			return Net.Data:InvokeServer({ action = "GetSlots" })
		end)
		if ok and r and r.ok then
			slots = r.data
			local sl = slots.slots[slots.activeSlot]
			if sl and not Campaign.playable(sl, selected) then
				selected = Campaign.Stages[math.min(sl.stage, #Campaign.Stages)].id
			end
		else
			card.Status.Text = "Saves are not available right now."
		end
		paint()
	end

	local function call(req: any): any
		local ok, r = pcall(function()
			return Net.Data:InvokeServer(req)
		end)
		task.wait(0.2) -- the server rate-limits the Data remote
		return if ok then r else nil
	end

	for i, s in Campaign.Stages do
		content.Nodes[s.id].Activated:Connect(function()
			selected = s.id
			local slot = activeSlot()
			if slot == nil or i > slot.stage then
				Fx.shake(content.Nodes[s.id])
			end
			paint()
		end)
	end
	for i = 1, Save.MaxSlots do
		top.Slots["Slot" .. i].Activated:Connect(function()
			if previewSlot then
				return
			end
			if not (slots and slots.slots[i]) then
				local made = call({ action = "NewSlot", slot = i, difficulty = newDifficulty })
				if not (made and made.ok) then
					card.Status.Text = "Could not make that slot."
					return
				end
			end
			call({ action = "SelectSlot", slot = i })
			selected = Campaign.Stages[1].id
			refresh()
			local sl = slots and slots.slots[i]
			if sl then
				selected = Campaign.Stages[math.min(sl.stage, #Campaign.Stages)].id
				paint()
			end
		end)
	end
	top.Slots.Difficulty.Activated:Connect(function()
		newDifficulty = Save.Difficulties[(table.find(Save.Difficulties, newDifficulty) or 1) % #Save.Difficulties + 1]
		paint()
	end)
	top.Back.Activated:Connect(function()
		gui.Enabled = false
		if closeCb then
			closeCb()
		end
	end)
	card.Begin.Activated:Connect(function()
		local slot = activeSlot()
		if starting or previewSlot then
			return
		end
		if slot == nil or not Campaign.playable(slot, selected) then
			Fx.shake(card.Begin)
			return
		end
		starting = true
		paint()
		local ok, started = pcall(function()
			return Net.Match:InvokeServer({ mode = "Campaign", stageId = selected, fog = true })
		end)
		if not ok or not started then
			starting = false
			card.Status.Text = "Could not start. Try again."
			paint()
		end
	end)

	open = function(onClose)
		closeCb = onClose
		starting = false
		gui.Enabled = true
		refresh()
	end
	task.spawn(function()
		ReplicatedStorage:WaitForChild("MatchState")
		gui.Enabled = false
	end)
	Preview.register("CampaignMap", function()
		previewSlot = { difficulty = "Medium", stage = 4, done = { T0 = { best = 300 }, S1 = { best = 500 }, S2 = { best = 900 } }, unitList = { "Longbow", "Bulwark" } }
		selected = "S3"
		gui.Enabled = true
		paint()
	end)
end

return CampaignMap
