--!strict
-- The crystal info panel (lower right, where the selection panel stands): which crystal, a big count of what is
-- left in it and a bar of it against what it started with. Baked as Hud.MainFrame.ResourcePanel.

local Game = require(game:GetService("ReplicatedStorage").Shared.Config.Game)
local Theme = require(script.Parent.Theme)
local Ctx = require(script.Parent.Ctx)

type Panel = ImageLabel & {
	AccentBar: Frame,
	Top: Frame & { Icon: ImageLabel, Header: TextLabel, Sub: TextLabel },
	Amount: TextLabel,
	AmountBar: ImageLabel & { Fill: ImageLabel, Text: TextLabel },
	Note: TextLabel,
}

local C = Theme.Color

local Resource = {}

export type Api = { show: (BasePart) -> (), hide: () -> (), panel: GuiObject }

function Resource.start(ctx: Ctx.Ctx): Api
	local panel: Panel = ctx.main.ResourcePanel
	local full: { [number]: number } = {} -- what each crystal started with (its bar's full mark)
	local api = {} :: Api
	api.panel = panel

	function api.hide()
		panel.Visible = false
	end

	function api.show(part: BasePart)
		local id = part:GetAttribute("EntityId") :: number
		local typeId = tostring(part:GetAttribute("TypeId"))
		local amount = (part:GetAttribute("Amount") :: number?) or 0
		if not full[id] then -- the config entry at the crystal's spot; the most seen so far when none matches
			local start = amount
			for _, def in Game.Resources do
				if (def.pos - part.Position * Vector3.new(1, 0, 1)).Magnitude < 1 then
					start = def.amount
				end
			end
			full[id] = start
		end
		full[id] = math.max(full[id], amount)
		local color = if typeId == "Mana" then C.Mana else C.Gold
		panel.AccentBar.BackgroundColor3 = color
		ctx.setIcon(panel.Top.Icon, "icon_" .. string.lower(typeId))
		panel.Top.Header.Position = UDim2.fromOffset(if panel.Top.Icon.Visible then 68 else 0, 0)
		panel.Top.Sub.Position = UDim2.fromOffset(panel.Top.Header.Position.X.Offset, 32)
		panel.Top.Header.Text = Theme.spaced(`{typeId} crystal`)
		panel.Top.Sub.Text = if part:GetAttribute("Rich") then "Rich vein" else "Crystal node"
		panel.Amount.Text = tostring(math.floor(amount))
		panel.Amount.TextColor3 = color
		panel.AmountBar.Fill.ImageColor3 = color
		panel.AmountBar.Fill.Size = UDim2.fromScale(if full[id] > 0 then math.clamp(amount / full[id], 0, 1) else 0, 1)
		panel.AmountBar.Text.Text = `{math.floor(amount)} / {math.floor(full[id])}`
		panel.Note.Text = if amount <= 0 then "Spent: miners have moved on." else "Right-click it with miners to mine, or press Send miner above it."
		panel.Visible = true
	end

	return api
end

return Resource
