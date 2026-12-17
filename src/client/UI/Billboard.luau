--!strict
-- The floating panel over the one selected own unit: name and health, its passive, and Send / Recall /
-- Garrison. One baked BillboardGui (Templates.UnitBillboard: constant on-screen size, AlwaysOnTop) is
-- cloned once into PlayerGui, adorned to the unit's root part and faded / scaled in whenever the
-- selection changes. While the pointer is over it the player attribute HudHover is true, so the input
-- controller does not treat the click as a click on the world.

local UserInputService = game:GetService("UserInputService")

local Selection = require(script.Parent.Parent.Selection)
local Orders = require(script.Parent.Parent.Input.Orders)
local Defs = require(script.Parent.Defs)
local Fx = require(script.Parent.Fx)
local Theme = require(script.Parent.Theme)
local Ctx = require(script.Parent.Ctx)

type Face = BillboardGui & {
	Root: CanvasGroup & {
		Pop: UIScale,
		Card: ImageLabel & {
			Head: Frame & { Icon: ImageLabel }, -- plus a TextLabel called "Name": read it with FindFirstChild (Instance.Name shadows it)
			HpBar: ImageLabel & { Fill: ImageLabel, HpText: TextLabel },
			Passive: TextLabel,
			Buttons: Frame & { SendButton: ImageButton, RecallButton: ImageButton, GarrisonButton: ImageButton },
		},
	},
}

local Billboard = {}

function Billboard.start(ctx: Ctx.Ctx): () -> ()
	local template: Face = ctx.templates.UnitBillboard
	local gui: Face = template:Clone()
	gui.Name = "UnitBillboard"
	gui.Parent = ctx.player:WaitForChild("PlayerGui")
	local root = gui.Root
	local card = root.Card
	local buttons = card.Buttons
	local shownId: number? = nil
	local hovering = 0

	local function hover(on: boolean)
		hovering = math.max(0, hovering + (if on then 1 else -1))
		ctx.player:SetAttribute("HudHover", hovering > 0)
	end
	card.MouseEnter:Connect(function()
		hover(true)
	end)
	card.MouseLeave:Connect(function()
		hover(false)
	end)
	card.InputBegan:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.Touch then
			ctx.player:SetAttribute("HudHover", true)
			task.delay(0.4, function()
				ctx.player:SetAttribute("HudHover", hovering > 0)
			end)
		end
	end)

	local function hide()
		if shownId == nil then
			return
		end
		shownId = nil
		hover(false)
		hovering = 0
		ctx.player:SetAttribute("HudHover", false)
		Fx.fade(root, 1)
		task.delay(0.2, function()
			if shownId == nil then
				gui.Enabled = false
				gui.Adornee = nil :: any
			end
		end)
	end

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

	-- Names, health and which buttons apply; also the fade-in when it is a different unit than before.
	local function refresh()
		local part = currentUnit()
		if not part then
			hide()
			return
		end
		local id = part:GetAttribute("EntityId") :: number
		local def = Defs.Units[tostring(part:GetAttribute("TypeId"))]
		if not def then
			hide()
			return
		end
		local hp, maxHp = (part:GetAttribute("HP") :: number?) or 0, (part:GetAttribute("MaxHP") :: number?) or 1
		card.HpBar.Fill.Size = UDim2.fromScale(math.clamp(hp / math.max(maxHp, 1), 0, 1), 1)
		card.HpBar.HpText.Text = `{math.ceil(hp)} / {maxHp}`
		if shownId == id then
			return
		end
		shownId = id
		local nameLabel = card.Head:FindFirstChild("Name") :: TextLabel
		nameLabel.Text = Theme.spaced(def.name)
		ctx.setIcon(card.Head.Icon, "icon_unit_" .. tostring(part:GetAttribute("TypeId")))
		nameLabel.Position = UDim2.fromOffset(if card.Head.Icon.Visible then 36 else 0, 0)
		card.Passive.Text = `{def.passive.name}: {def.passive.text}`
		buttons.SendButton.Visible = def.role ~= "Miner"
		gui.Adornee = part
		gui.Enabled = true
		root.GroupTransparency = 1
		root.Pop.Scale = 0.6
		Fx.fade(root, 0)
		Fx.play(root.Pop, TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 })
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
	order(buttons.RecallButton, Orders.recall, "Cannot recall this unit")
	order(buttons.GarrisonButton, Orders.garrison, "No room to garrison nearby")
	for _, button in { buttons.SendButton, buttons.RecallButton, buttons.GarrisonButton } do
		Fx.wire(button) -- no tooltip: billboard space is not screen space, and the captions say it
	end

	Selection.Changed:Connect(refresh)
	UserInputService.WindowFocusReleased:Connect(function()
		hovering = 0
		ctx.player:SetAttribute("HudHover", false)
	end)
	refresh()
	return refresh
end

return Billboard
