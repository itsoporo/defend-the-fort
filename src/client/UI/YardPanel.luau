--!strict
-- The castle yard panel (lower right): select one of your Forge / Fletcher / Armory / Mason's Yard and it lists
-- what that building improves: each upgrade with its level, what the next tier does, the price, the keep tier
-- it needs, and a round research wipe plus a bar while it is under way. Click a row to research it (again to
-- cancel for a full refund). Baked as Hud.MainFrame.YardPanel (tools/studio/bake_hud.luau). The floating research
-- bar over the building itself is UI/EntityMenus.

local Upgrades = require(game:GetService("ReplicatedStorage").Shared.Config.Upgrades)
local Radial = require(script.Parent.Radial)
local Research = require(script.Parent.Research)
local Theme = require(script.Parent.Theme)
local Ctx = require(script.Parent.Ctx)

type Row = ImageButton & {
	Badge: CanvasGroup & { Cooldown: Radial.Wipe, Level: TextLabel, Seconds: TextLabel },
	NameLabel: TextLabel,
	Effect: TextLabel,
	Cost: any,
	Progress: ImageLabel & { Fill: ImageLabel },
	Lock: Frame & { Reason: TextLabel },
}
type Panel = ImageLabel & {
	AccentBar: Frame,
	Top: Frame & { Icon: ImageLabel, Header: TextLabel, Sub: TextLabel },
	Note: TextLabel,
	Working: Frame & { Label: TextLabel, Bar: ImageLabel & { Fill: ImageLabel } },
	List: Frame,
}

local ROMAN = { "I", "II", "III", "IV", "V" }
local ACCENT = { Own = Color3.fromRGB(90, 150, 255), Enemy = Color3.fromRGB(235, 80, 80) }

local YardPanel = {}

export type Api = { show: (BasePart) -> (), hide: () -> (), tick: () -> (), refresh: () -> (), panel: GuiObject }

function YardPanel.start(ctx: Ctx.Ctx): Api
	local panel: Panel = ctx.main.YardPanel
	local rows: { Row } = {}
	local ids: { string } = {} -- upgrade shown on each row
	local own = false
	local api = {} :: Api
	api.panel = panel

	for i = 1, 6 do
		local row: Row = panel.List:FindFirstChild("Row" .. i) :: any
		rows[i] = row
		ctx.click(row, function()
			if own and ids[i] then
				Research.activate(ctx, ids[i], row)
			end
		end)
		ctx.tip(row, function()
			return if ids[i] then Research.tip(ctx, ids[i]) else { title = "", text = "" }
		end)
	end

	function api.hide()
		panel.Visible = false
	end

	-- Level, next effect, price, padlock and state of every row (also called as the team numbers change).
	local function refreshRows()
		for i, row in rows do
			local id = ids[i]
			row.Visible = id ~= nil
			if id then
				local def = Upgrades.Defs[id]
				local nextTier, lock, why = Research.state(ctx, id)
				local t = if nextTier then def.tiers[nextTier] else nil
				local busy = Research.busy(ctx, id)
				row.NameLabel.Text = string.upper(def.name)
				row.Badge.Level.Text = `{ctx.attr("Upgrade_" .. id)}/{#def.tiers}`
				row.Effect.Text = if nextTier then `{ROMAN[nextTier] or nextTier}: {Upgrades.tierText(def, nextTier)}` else "Fully upgraded"
				row.Cost.Visible = t ~= nil and not busy
				if t then
					ctx.showCost(row.Cost, t.gold, t.mana)
				end
				row.Lock.Visible = lock ~= nil
				if lock then
					row.Lock.Reason.Text = lock
				end
				row.Badge.Cooldown.Visible, row.Badge.Seconds.Visible, row.Progress.Visible = busy, busy, busy
				Theme.setState(row, if busy then "Active" elseif not own or why then "Disabled" else "Normal")
			end
		end
	end

	function api.show(part: BasePart)
		local typeId = tostring(part:GetAttribute("TypeId"))
		local building = Upgrades.Buildings[typeId]
		own = part:GetAttribute("Team") == ctx.teamId
		ids = Upgrades.of(typeId)
		panel.AccentBar.BackgroundColor3 = if own then ACCENT.Own else ACCENT.Enemy
		ctx.setIcon(panel.Top.Icon, "icon_structure_" .. typeId)
		panel.Top.Header.Position = UDim2.fromOffset(if panel.Top.Icon.Visible then 68 else 0, 0)
		panel.Top.Sub.Position = UDim2.fromOffset(panel.Top.Header.Position.X.Offset, 32)
		panel.Top.Header.Text = Theme.spaced(building.name)
		panel.Top.Sub.Text = `{if own then "Your" else "Enemy"} castle building, level {(part:GetAttribute("Level") :: number?) or 0}`
		panel.Note.Text = building.text
		refreshRows()
		panel.Visible = true
	end

	-- Per frame: the wipes, seconds and bars of what is under way.
	function api.tick()
		if not panel.Visible then
			return
		end
		local workingOn: string? = nil
		for i, row in rows do
			local id = ids[i]
			if id and Research.busy(ctx, id) then
				local def = Upgrades.Defs[id]
				local progress = math.clamp(ctx.attr("UpgradeProgress_" .. id), 0, 1)
				local t = def.tiers[ctx.attr("Upgrade_" .. id) + 1]
				local seconds = math.ceil((1 - progress) * (if t then t.time else 0))
				Radial.set(row.Badge.Cooldown, 1 - progress)
				row.Badge.Seconds.Text = tostring(seconds)
				row.Progress.Fill.Size = UDim2.fromScale(progress, 1)
				workingOn = `{def.name}  \u{B7}  {seconds} s`
				panel.Working.Bar.Fill.Size = UDim2.fromScale(progress, 1)
			end
		end
		panel.Working.Visible = workingOn ~= nil
		if workingOn then
			panel.Working.Label.Text = workingOn
		end
	end

	-- The team numbers moved: prices, padlocks and states follow.
	function api.refresh()
		if panel.Visible then
			refreshRows()
		end
	end

	return api
end

return YardPanel
