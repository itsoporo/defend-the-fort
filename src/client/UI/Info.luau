--!strict
-- The structure info panel: selecting a keep, outpost, tower, post, wall or a Statue opens it in the
-- selection panel's place. Accent by owner (blue yours, red enemy, amber Wildkin), tier name and
-- picture, health, garrison pips and EMPTY, the keep's production queue with cancel buttons, the
-- upgrade button and (unfinished) cancel-and-refund. Baked as StarterGui.Hud.MainFrame.InfoPanel.

local Game = require(game:GetService("ReplicatedStorage").Shared.Config.Game)
local Selection = require(script.Parent.Parent.Selection)
local RangePreview = require(script.Parent.Parent.RangePreview)
local Defs = require(script.Parent.Defs)
local Descriptions = require(script.Parent.Descriptions)
local Fx = require(script.Parent.Fx)
local Radial = require(script.Parent.Radial)
local Theme = require(script.Parent.Theme)
local Ctx = require(script.Parent.Ctx)

type Slot = ImageButton & { Icon: ImageLabel, NameLabel: TextLabel, Cooldown: Radial.Wipe, Seconds: TextLabel }
type Bar = ImageLabel & { Fill: ImageLabel }
type CostButton = ImageButton & { Caption: TextLabel, Cost: any, Key: TextLabel }
type Panel = ImageLabel & {
	AccentBar: Frame,
	Top: Frame & { Icon: ImageLabel, Header: TextLabel, Sub: TextLabel },
	HpBar: Bar & { HpText: TextLabel },
	ProgressBar: Bar & { Text: TextLabel },
	Note: TextLabel,
	Garrison: Frame & { Label: TextLabel, Pips: Frame, EmptyButton: ImageButton & { Caption: TextLabel } },
	Queue: Frame & { Label: TextLabel, Items: Frame },
	UpgradeButton: CostButton,
	CancelButton: CostButton,
}
type Upgrade = { label: string, gold: number, mana: number }

local C = Theme.Color
local ACCENT = { Own = Color3.fromRGB(90, 150, 255), Enemy = Color3.fromRGB(235, 80, 80), Wild = C.Team[3] }

local function num(instance: Instance, name: string, default: number?): number
	local value = instance:GetAttribute(name)
	return if typeof(value) == "number" then value else default or 0
end

local function str(instance: Instance, name: string): string
	local value = instance:GetAttribute(name)
	return if typeof(value) == "string" then value else ""
end

local Info = {}

export type Api = {
	show: (BasePart) -> (),
	hide: () -> (),
	tick: () -> (),
	tryUpgrade: () -> (),
	cancelBuild: () -> boolean,
	panel: GuiObject,
}

function Info.start(ctx: Ctx.Ctx): Api
	local panel: Panel = ctx.main.InfoPanel
	local slots: { Slot } = {}
	local shownQueue = ""
	local items: any = panel.Queue.Items
	for i = 1, Game.MaxQueue do
		slots[i] = items["Slot" .. i]
	end

	-- The one selected structure of ours, if any.
	local function ownStructure(): BasePart?
		local part = if #Selection.ids == 1 then ctx.findEntity(Selection.ids[1]) else nil
		return if part and part:GetAttribute("Kind") == "Structure" and part:GetAttribute("Team") == ctx.teamId then part else nil
	end

	-- What that structure can become: a post's tower or the keep's next tier. Nil = nothing, or busy.
	local function upgradeFor(part: BasePart?): Upgrade?
		if not part or part:GetAttribute("Built") == false then
			return nil
		end
		local def = Defs.Structures[str(part, "TypeId")]
		if def then
			local to = if def.upgradeTo then Defs.Structures[def.upgradeTo] else nil
			return if to then { label = `UPGRADE TO {string.upper(to.name)}`, gold = to.gold, mana = 0 } else nil
		end
		if str(part, "TypeId") ~= "Keep" then
			return nil
		end
		local nextTier = if part:GetAttribute("EntityId") == ctx.team:GetAttribute("KeepId") and ctx.attr("KeepUpgradeProgress") == 0
			then Defs.KeepTiers[ctx.attr("KeepTier") + 1]
			else nil
		return if nextTier then { label = `UPGRADE KEEP TO {string.upper(nextTier.name)}`, gold = nextTier.gold or 0, mana = nextTier.mana or 0 } else nil
	end

	local function upgradeBlock(upgrade: Upgrade): string?
		return if ctx.attr("Gold") < upgrade.gold then "Not enough gold" elseif ctx.attr("Mana") < upgrade.mana then "Not enough mana" else nil
	end

	-- Gold back for abandoning that structure now, or nil when it cannot be cancelled (finished, or a
	-- tower rising from a post). Mirrors the server's CancelBuild.
	local function refundFor(part: BasePart?): number?
		local def = if part then Defs.Structures[str(part, "TypeId")] else nil
		if not part or not def or def.from or part:GetAttribute("Built") ~= false then
			return nil
		end
		local price = if def.goldPerStud then math.ceil(part.Size.X * def.goldPerStud) else def.gold
		return math.floor(price * (1 - math.clamp(num(part, "Progress"), 0, 1)))
	end

	local api = {} :: Api
	api.panel = panel

	function api.tryUpgrade()
		local part = ownStructure()
		local upgrade = upgradeFor(part)
		local why = if upgrade then upgradeBlock(upgrade) else nil
		if why then
			ctx.toast(why, true)
			Fx.shake(panel.UpgradeButton)
		elseif upgrade and part then
			ctx.send({ type = "Upgrade", structureId = part:GetAttribute("EntityId") })
		end
	end

	function api.cancelBuild(): boolean
		local part = ownStructure()
		local refund = refundFor(part)
		if part and refund then
			ctx.send({ type = "CancelBuild", structureId = part:GetAttribute("EntityId") })
			ctx.toast(`Build cancelled \u{B7} {refund} gold back`)
			return true
		end
		return false
	end

	function api.hide()
		panel.Visible = false
	end

	function api.show(part: BasePart)
		local typeId, teamOf = str(part, "TypeId"), num(part, "Team")
		local own = teamOf == ctx.teamId
		local accent = if teamOf == 3 then ACCENT.Wild elseif own then ACCENT.Own else ACCENT.Enemy
		local built = Defs.Structures[typeId] -- nil for the keep and the Statue
		local unfinished = part:GetAttribute("Built") == false
		local isKeep, isStatue = typeId == "Keep", typeId == "Statue"
		local hp, maxHp = num(part, "HP"), num(part, "MaxHP")
		local garrison: number? = if part:GetAttribute("GarrisonCount") ~= nil then num(part, "GarrisonCount") else nil
		local capacity = if isKeep then Game.Keep.capacity elseif built then built.capacity else nil
		local upgrade = upgradeFor(ownStructure())
		local refund = refundFor(ownStructure())
		local owner = if own then "Your" elseif teamOf == 3 then "Wildkin" else "Enemy"

		local title, iconKey, sub = typeId, "icon_structure_" .. typeId, `{owner} structure`
		local note = ""
		if isKeep then
			local tier = Defs.KeepTiers[if own then ctx.attr("KeepTier") else num(ctx.enemy, "KeepTier", 1)]
			title, iconKey = if tier then tier.name else "Keep", "icon_structure_" .. (if tier then tier.name else "Keep")
			sub = `{owner} keep, tier {if own then ctx.attr("KeepTier") else num(ctx.enemy, "KeepTier", 1)}`
			note = if own then "Your production base. It cannot be destroyed: only your Statue ends the match." else "Their production base. It cannot be destroyed: bring down their Statue to win."
		elseif isStatue then
			title, iconKey = Descriptions.Statue.title, ""
			sub = `{owner} Hero Statue`
			note = if own then "Defend it: the match ends when it falls." else "Destroy it to win."
		elseif built then
			title = built.name
			sub = if unfinished then `{owner} structure, under construction` else `{owner} structure`
			if unfinished and own then
				note = "Right-click it with miners to help build it."
			end
		end

		panel.AccentBar.BackgroundColor3 = accent
		local top = panel.Top
		top.Header.Position = UDim2.fromOffset(if ctx.setIcon(top.Icon, if iconKey ~= "" then iconKey else nil) then 68 else 0, 0)
		top.Sub.Position = UDim2.fromOffset(top.Header.Position.X.Offset, 32)
		top.Header.Text = Theme.spaced(title)
		top.Sub.Text = sub
		panel.HpBar.Visible = maxHp > 0 and not isKeep -- castles cannot be hurt: no health shown
		panel.HpBar.Fill.ImageColor3 = accent
		panel.HpBar.Fill.Size = UDim2.fromScale(if maxHp > 0 then math.clamp(hp / maxHp, 0, 1) else 0, 1)
		panel.HpBar.HpText.Text = `{math.ceil(hp)} / {maxHp}`

		local progress: number? = nil
		if own and unfinished then
			progress = num(part, "Progress")
		elseif own and isKeep and ctx.attr("KeepUpgradeProgress") > 0 then
			progress = ctx.attr("KeepUpgradeProgress")
		end
		panel.ProgressBar.Visible = progress ~= nil
		if progress then
			local clamped = math.clamp(progress, 0, 1)
			panel.ProgressBar.Fill.Size = UDim2.fromScale(clamped, 1)
			panel.ProgressBar.Text.Text = `{if unfinished then "Building" else "Upgrading"} {math.floor(clamped * 100)}%`
		end
		panel.Note.Visible = note ~= ""
		panel.Note.Text = note
		panel.Note.TextColor3 = if isStatue then (if own then C.Body else C.Title) else C.Secondary
		panel.Note.TextSize = if isStatue then 24 else 20

		-- garrison pips: filled for each unit inside
		local holds = garrison ~= nil and capacity ~= nil and not unfinished
		panel.Garrison.Visible = holds
		if holds and garrison and capacity then
			panel.Garrison.Label.Text = `GARRISON  {garrison} / {capacity}`
			for i, pip in panel.Garrison.Pips:GetChildren() do
				local index = tonumber(string.sub(pip.Name, 4)) or i
				if pip:IsA("Frame") then
					pip.Visible = index <= capacity
					pip.BackgroundColor3 = if index <= garrison then accent else C.Secondary
					pip.BackgroundTransparency = if index <= garrison then 0.05 else 0.7
				end
			end
			panel.Garrison.EmptyButton.Visible = own and garrison > 0
			panel.Garrison.EmptyButton.Caption.Text = `EMPTY ({garrison})`
		end

		-- the keep's training queue, each entry a cancel button
		local queued = if own and isKeep then ctx.queue() else {}
		local signature = table.concat(queued, ",")
		panel.Queue.Visible = #queued > 0
		if signature ~= shownQueue then
			shownQueue = signature
			for i, slot in slots do
				local id = queued[i]
				slot.Visible = id ~= nil
				if id then
					slot.NameLabel.Visible = not ctx.setIcon(slot.Icon, "icon_unit_" .. id)
					slot.NameLabel.Text = string.upper(string.sub(Defs.Units[id].name, 1, 2))
				end
			end
		end

		panel.UpgradeButton.Visible = upgrade ~= nil
		if upgrade then
			panel.UpgradeButton.Caption.Text = upgrade.label
			ctx.showCost(panel.UpgradeButton.Cost, upgrade.gold, upgrade.mana)
			Theme.setState(panel.UpgradeButton, if upgradeBlock(upgrade) then "Disabled" else "Normal")
		end
		panel.CancelButton.Visible = refund ~= nil
		if refund then
			ctx.showCost(panel.CancelButton.Cost, refund, 0)
			panel.CancelButton.Cost.Gold.Label.TextColor3 = C.Gold -- money back, never "too dear"
		end
		panel.Visible = true
	end

	-- Per frame: the radial wipe on the unit being trained, and its seconds.
	local lastSeconds = -1
	function api.tick()
		if not panel.Visible or not panel.Queue.Visible then
			return
		end
		local first = slots[1]
		local queued = ctx.queue()
		local id = queued[1]
		first.Cooldown.Visible, first.Seconds.Visible = id ~= nil, id ~= nil
		if id then
			local left = 1 - math.clamp(ctx.attr("QueueProgress"), 0, 1)
			Radial.set(first.Cooldown, left)
			local seconds = math.ceil(left * (Defs.Units[id].trainTime or 0))
			if seconds ~= lastSeconds then
				lastSeconds = seconds
				first.Seconds.Text = tostring(seconds)
			end
		end
	end

	ctx.click(panel.UpgradeButton, api.tryUpgrade)
	-- Pointer on Upgrade: preview what the structure grows into (range circle + ghost, Controllers/PathLines).
	panel.UpgradeButton.MouseEnter:Connect(function()
		local part = ownStructure()
		local def = if part then Defs.Structures[str(part, "TypeId")] else nil
		if part and def and def.upgradeTo then
			RangePreview.set(part, def.upgradeTo)
		end
	end)
	panel.UpgradeButton.MouseLeave:Connect(RangePreview.clear)
	panel:GetPropertyChangedSignal("Visible"):Connect(function()
		if not panel.Visible then
			RangePreview.clear()
		end
	end)
	ctx.tip(panel.UpgradeButton, function()
		local part = ownStructure()
		local def = Defs.Structures[if part then str(part, "TypeId") else ""]
		local upgrade = upgradeFor(part)
		local entry = if def and def.upgradeTo then Descriptions.upgrade(str(part :: BasePart, "TypeId")) else Descriptions.KeepUpgrade
		return if upgrade and upgradeBlock(upgrade) then { title = entry.title, text = `<font color="#{C.Bad:ToHex()}">{upgradeBlock(upgrade)}</font>\n{entry.text}`, icon = entry.icon, role = entry.role, gold = entry.gold, mana = entry.mana } else entry
	end)
	ctx.click(panel.CancelButton, function()
		api.cancelBuild()
	end)
	ctx.tip(panel.CancelButton, function()
		return Descriptions.CancelBuild
	end)
	ctx.click(panel.Garrison.EmptyButton, function()
		local part = ownStructure()
		if part then
			ctx.send({ type = "Ungarrison", structureId = part:GetAttribute("EntityId") })
		end
	end)
	ctx.tip(panel.Garrison.EmptyButton, function()
		return Descriptions.Commands.Ungarrison
	end)
	for i, slot in slots do
		ctx.click(slot, function()
			ctx.cancelTrain(i)
		end)
		ctx.tip(slot, function()
			return Descriptions.Queue
		end)
	end
	return api
end

return Info
