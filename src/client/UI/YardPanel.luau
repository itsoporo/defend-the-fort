--!strict
-- The castle yard card (lower right, where the info panel stands): select a Forge / Fletcher / Armory / Mason's Yard and
-- it shows the building's name over one row of upgrade buttons: picture (a monogram until upgrade_<id> art exists), short
-- name, tier pips and the next tier's price, a research wipe + bar while it is under way. The description is the hover
-- tooltip only (UI/Research.tip). Click = buy / queue / cancel (UI/Research). An enemy building shows the same row
-- read-only. Baked as Hud.MainFrame.YardPanel (tools/studio/bake_hud.luau).

local Upgrades = require(game:GetService("ReplicatedStorage").Shared.Config.Upgrades)
local Descriptions = require(script.Parent.Descriptions)
local Radial = require(script.Parent.Radial)
local Research = require(script.Parent.Research)
local Theme = require(script.Parent.Theme)
local Ctx = require(script.Parent.Ctx)

type Btn = ImageButton & {
	Badge: CanvasGroup & { Icon: ImageLabel, Glyph: TextLabel, Cooldown: Radial.Wipe, Seconds: TextLabel },
	NameLabel: TextLabel,
	Pips: Frame,
	Cost: any,
	Progress: ImageLabel & { Fill: ImageLabel },
	Lock: Frame & { Reason: TextLabel },
	QueueTag: TextLabel,
	Cancel: TextButton,
}
type Panel = ImageLabel & { AccentBar: Frame, Header: TextLabel, Buttons: Frame }

local ACCENT = { Own = Color3.fromRGB(90, 150, 255), Enemy = Color3.fromRGB(235, 80, 80) }
local PIP_ON, PIP_OFF = Color3.fromRGB(255, 214, 110), Color3.fromRGB(58, 60, 70)

local YardPanel = {}

export type Api = { show: (BasePart) -> (), hide: () -> (), tick: () -> (), refresh: () -> (), panel: GuiObject }

function YardPanel.start(ctx: Ctx.Ctx): Api
	local panel: Panel = ctx.main.YardPanel
	local buttons: { Btn } = {}
	local ids: { string } = {} -- upgrade shown on each button
	local shown: BasePart? = nil
	local own = false
	local api = {} :: Api
	api.panel = panel

	for i = 1, 4 do
		local b: Btn = panel.Buttons:FindFirstChild("Up" .. i) :: any
		buttons[i] = b
		ctx.click(b, function()
			if own and ids[i] then
				Research.activate(ctx, ids[i], b)
			end
		end)
		ctx.click(b.Cancel, function()
			if own and ids[i] then
				Research.cancel(ctx, ids[i])
			end
		end)
		ctx.tip(b.Cancel, function()
			return Descriptions.CancelRefund
		end)
		ctx.tip(b, function()
			local id = ids[i]
			if not id then
				return { title = "", text = "" }
			elseif own then
				return Research.tip(ctx, id)
			end
			local entry = Descriptions.castleUpgrade(id, 1) -- an enemy building: what it does, not our prices
			entry.title, entry.gold, entry.mana = Upgrades.Defs[id].name, nil, nil
			return entry
		end)
	end

	function api.hide()
		panel.Visible = false
		shown = nil
	end

	-- Level, price, padlock and state of every button (also called as the team numbers change).
	local function refreshButtons()
		local researching = if shown then tostring(shown:GetAttribute("Researching") or "") else ""
		for i, b in buttons do
			local id = ids[i]
			b.Visible = id ~= nil
			if id then
				local def = Upgrades.Defs[id]
				if not own then -- read-only: no levels or prices of ours on their building
					b.Cost.Visible, b.Lock.Visible, b.Pips.Visible, b.QueueTag.Visible, b.Progress.Visible, b.Cancel.Visible = false, false, false, false, false, false
					b.Badge.Cooldown.Visible, b.Badge.Seconds.Visible = false, false
					Theme.setState(b, if researching == id then "Active" else "Disabled")
					continue
				end
				local nextTier, lock, why = Research.state(ctx, id)
				local t = if nextTier then def.tiers[nextTier] else nil
				local busy, queued = Research.busy(ctx, id), Research.queued(ctx, id)
				local level = ctx.attr("Upgrade_" .. id)
				for n, pip in b.Pips:GetChildren() do
					if pip:IsA("Frame") then
						local at = tonumber(pip.Name:match("%d+")) or n
						pip.Visible = at <= #def.tiers
						pip.BackgroundColor3 = if at <= level then PIP_ON else PIP_OFF
					end
				end
				b.Pips.Visible = true
				b.Cost.Visible = t ~= nil and not busy and not queued
				if t then
					ctx.showCost(b.Cost, t.gold, t.mana)
				end
				b.Lock.Visible = lock ~= nil
				if lock then
					b.Lock.Reason.Text = lock
				end
				local waiting = ctx.attr("UpgradeQueued_" .. id)
				b.Cancel.Visible = busy or queued
				b.QueueTag.Visible = queued and not busy
				b.QueueTag.Text = if waiting > 1 then `QUEUED x{waiting}` else "QUEUED"
				b.Badge.Cooldown.Visible, b.Badge.Seconds.Visible, b.Progress.Visible = busy, busy, busy
				Theme.setState(b, if busy then "Active" elseif queued or why then "Disabled" else "Normal")
			end
		end
	end

	function api.show(part: BasePart)
		local typeId = tostring(part:GetAttribute("TypeId"))
		shown = part
		own = part:GetAttribute("Team") == ctx.teamId
		ids = Upgrades.of(typeId)
		panel.AccentBar.BackgroundColor3 = if own then ACCENT.Own else ACCENT.Enemy
		panel.Header.Text = Theme.spaced(`{if own then "" else "Enemy "}{Upgrades.Buildings[typeId].name}`)
		for i, b in buttons do
			local id = ids[i]
			if id then
				local def = Upgrades.Defs[id]
				local initials = ""
				for word in string.gmatch(def.name, "%S+") do
					initials ..= string.upper(string.sub(word, 1, 1))
				end
				b.Badge.Glyph.Text = string.sub(initials, 1, 2)
				b.Badge.Glyph.Visible = not ctx.setIcon(b.Badge.Icon, def.icon)
				b.NameLabel.Text = string.upper(def.name)
			end
		end
		refreshButtons()
		panel.Visible = true
	end

	-- Per frame: the wipes, seconds and bars of what is under way (an enemy building: which upgrade it is working on).
	function api.tick()
		if not panel.Visible then
			return
		end
		if not own then
			refreshButtons()
			return
		end
		for i, b in buttons do
			local id = ids[i]
			if id and Research.busy(ctx, id) then
				local def = Upgrades.Defs[id]
				local progress = math.clamp(ctx.attr("UpgradeProgress_" .. id), 0, 1)
				local t = def.tiers[ctx.attr("Upgrade_" .. id) + 1]
				Radial.set(b.Badge.Cooldown, 1 - progress)
				b.Badge.Seconds.Text = tostring(math.ceil((1 - progress) * (if t then t.time else 0)))
				b.Progress.Fill.Size = UDim2.fromScale(progress, 1)
			end
		end
	end

	-- The team numbers moved: prices, padlocks and states follow.
	function api.refresh()
		if panel.Visible then
			refreshButtons()
		end
	end

	return api
end

return YardPanel
