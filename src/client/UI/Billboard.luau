--!strict
-- The floating menu over the one selected own unit. TOP row: Attack / Defend / Garrison / Control buttons;
-- below it the card with name and health; a tail points at the unit. One baked BillboardGui
-- (Templates.UnitBillboard: constant on-screen size, AlwaysOnTop) cloned once into PlayerGui, adorned to the
-- unit's root part and popped in whenever the selection changes. Hover bookkeeping is UI/BillboardKit.

local Selection = require(script.Parent.Parent.Selection)
local Orders = require(script.Parent.Parent.Input.Orders)
local BillboardKit = require(script.Parent.BillboardKit)
local Defs = require(script.Parent.Defs)
local Fx = require(script.Parent.Fx)
local Theme = require(script.Parent.Theme)
local Ctx = require(script.Parent.Ctx)

type Face = BillboardGui & {
	Root: CanvasGroup & {
		Pop: UIScale,
		Buttons: Frame & { SendButton: ImageButton, RecallButton: ImageButton, GarrisonButton: ImageButton, ControlButton: ImageButton, GoldButton: ImageButton, ManaButton: ImageButton },
		Card: ImageLabel & {
			Head: Frame & { Icon: ImageLabel }, -- plus a TextLabel called "Name": read it with FindFirstChild (Instance.Name shadows it)
			HpBar: ImageLabel & { Fill: ImageLabel, HpText: TextLabel },
		},
	},
}

local Billboard = {}

function Billboard.start(ctx: Ctx.Ctx): () -> ()
	local menu = BillboardKit.new(ctx.player, ctx.templates.UnitBillboard, "UnitBillboard")
	local face = menu.gui :: Face
	local card, buttons = face.Root.Card, face.Root.Buttons
	local shownId: number? = nil
	BillboardKit.watch(menu, buttons)
	BillboardKit.watch(menu, card)

	local function currentUnit(): BasePart?
		if #Selection.ids ~= 1 then
			return nil
		end
		local part = ctx.units:FindFirstChild(tostring(Selection.ids[1]))
		if part and part:IsA("BasePart") and part:GetAttribute("Team") == ctx.teamId then
			local state = part:GetAttribute("State")
			if state ~= "Dead" and state ~= "Garrisoned" then
				return part
			end
		end
		return nil
	end

	-- Names, health and which buttons apply; also the pop-in when it is a different unit than before.
	local function refresh()
		local part = currentUnit()
		local def = if part then Defs.Units[tostring(part:GetAttribute("TypeId"))] else nil
		if not part or not def then
			shownId = nil
			BillboardKit.close(menu)
			return
		end
		local hp, maxHp = (part:GetAttribute("HP") :: number?) or 0, (part:GetAttribute("MaxHP") :: number?) or 1
		card.HpBar.Fill.Size = UDim2.fromScale(math.clamp(hp / math.max(maxHp, 1), 0, 1), 1)
		card.HpBar.HpText.Text = `{math.ceil(hp)} / {maxHp}`
		local id = part:GetAttribute("EntityId") :: number
		if shownId == id then
			return
		end
		shownId = id
		local nameLabel = card.Head:FindFirstChild("Name") :: TextLabel
		nameLabel.Text = Theme.spaced(def.name)
		ctx.setIcon(card.Head.Icon, "icon_unit_" .. tostring(part:GetAttribute("TypeId")))
		nameLabel.Position = UDim2.fromOffset(if card.Head.Icon.Visible then 36 else 0, 0)
		local miner = def.role == "Miner"
		buttons.SendButton.Visible, buttons.RecallButton.Visible = not miner, not miner
		buttons.GoldButton.Visible, buttons.ManaButton.Visible = miner, miner
		BillboardKit.open(menu, part)
	end

	local function order(button: ImageButton, action: (number) -> boolean, failure: string)
		button.Activated:Connect(function()
			local id = shownId
			if id and not action(id) then
				ctx.toast(failure, true)
				Fx.shake(button)
			elseif id then
				Fx.flash(button)
			end
		end)
	end
	order(buttons.SendButton, Orders.send, "This unit cannot attack-move")
	order(buttons.RecallButton, Orders.recall, "Cannot defend with this unit")
	order(buttons.GoldButton, function(id) return Orders.mine(id, "Gold") end, "No gold left to mine")
	order(buttons.ManaButton, function(id) return Orders.mine(id, "Mana") end, "No mana left to mine")
	order(buttons.GarrisonButton, Orders.garrison, "No room to garrison nearby")
	order(buttons.ControlButton, Orders.control, "Cannot control this unit")
	for _, button in { buttons.SendButton, buttons.RecallButton, buttons.GarrisonButton, buttons.ControlButton, buttons.GoldButton, buttons.ManaButton } do
		Fx.wire(button) -- no tooltip: billboard space is not screen space, and the captions say it
	end

	Selection.Changed:Connect(refresh)
	refresh()
	return refresh
end

return Billboard
