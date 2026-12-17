--!strict
-- Stance wheel: hold the StanceWheel key (V) or the middle mouse button to open six army commands around the
-- pointer; move toward one to highlight it; releasing commits it, releasing in the dead centre (or Q / right click)
-- cancels, a left click commits at once. Baked as Hud.MainFrame.StanceWheel (tools/studio/bake_hud.luau): a
-- CanvasGroup with UIScale "Open", sectors named after their command (each "Disc" frame + "Icon" + "Caption" + UIScale
-- "Pop") and the centre disc "Hub" with its "Title". Missing (an older bake): the wheel never opens.
-- `busy()` tells Controllers/Input and the HUD to ignore input while the wheel is open (and for the press that closed it).

local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Keys = require(ReplicatedStorage.Shared.Config.Keys)
local InputContext = require(script.Parent.Parent.InputContext)
local Descriptions = require(script.Parent.Descriptions)
local Theme = require(script.Parent.Theme)
local Fx = require(script.Parent.Fx)
local Ctx = require(script.Parent.Ctx)

-- Clockwise from the top; each sector is 60 degrees.
local SECTORS: { { name: string, cmd: { [string]: any }, entry: Descriptions.Entry } } = {
	{ name = "Defend", cmd = { type = "Stance", stance = "Defend" }, entry = Descriptions.Stances.Defend },
	{ name = "Center", cmd = { type = "Stance", stance = "Center" }, entry = Descriptions.Stances.Center },
	{ name = "Advance", cmd = { type = "Stance", stance = "Advance" }, entry = Descriptions.Stances.Advance },
	{ name = "Retreat", cmd = { type = "Stance", stance = "Retreat" }, entry = Descriptions.Stances.Retreat },
	{ name = "FallBack", cmd = { type = "FallBack", who = "Army" }, entry = Descriptions.Groups.FallBack },
	{ name = "MinersHome", cmd = { type = "FallBack", who = "Miners" }, entry = Descriptions.Groups.MinersHome },
}
local DEAD_ZONE = 40 -- design px around the centre that cancels
local SHOW = TweenInfo.new(0.15, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
local HIGHLIGHT = TweenInfo.new(0.12, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)

local StanceWheel = {}

local open = false
local swallow = false -- the press that closed the wheel must not reach the other input handlers

function StanceWheel.busy(): boolean
	return open or swallow
end

-- Every lookup is guarded: an older bake has no wheel, or a sector may be missing.
local function child(parent: Instance?, name: string): any
	return if parent then parent:FindFirstChild(name) else nil
end

function StanceWheel.start(ctx: Ctx.Ctx, blocked: () -> boolean)
	local main = ctx.main
	local wheel = main:FindFirstChild("StanceWheel")
	if not wheel or not wheel:IsA("CanvasGroup") then
		return
	end
	local scale = child(wheel, "Open") :: UIScale?
	local hubTitle = child(child(wheel, "Hub"), "Title") :: TextLabel?
	local opener: (Enum.KeyCode | Enum.UserInputType)? = nil
	local current = 0 -- highlighted sector, 0 = the dead centre
	local token = 0

	local function look(i: number, lit: boolean)
		local sector = child(wheel, SECTORS[i].name)
		local pop, disc = child(sector, "Pop"), child(sector, "Disc")
		local stroke = child(disc, "UIStroke")
		if pop then
			Fx.play(pop, HIGHLIGHT, { Scale = if lit then 1.18 else 1 })
		end
		if stroke then
			Fx.play(stroke, HIGHLIGHT, { Thickness = if lit then 5 else 3, Transparency = if lit then 0 else 0.35 })
		end
	end

	local function highlight(i: number)
		if i == current then
			return
		end
		if current > 0 then
			look(current, false)
		end
		current = i
		if i > 0 then
			look(i, true)
		end
		if hubTitle then
			hubTitle.Text = Theme.spaced(if i > 0 then SECTORS[i].entry.title else "Cancel")
			hubTitle.TextColor3 = if i > 0 then Theme.Color.Title else Theme.Color.Secondary
		end
	end

	-- The mouse in screen px (same space as AbsolutePosition).
	local function mouse(): Vector2
		local loc = UserInputService:GetMouseLocation()
		return Vector2.new(loc.X, loc.Y - GuiService:GetGuiInset().Y)
	end

	local function track()
		if not open then
			return
		end
		local g = main.Scale.Scale
		local d = (mouse() - (wheel.AbsolutePosition + wheel.AbsoluteSize / 2)) / g
		if d.Magnitude < DEAD_ZONE then
			highlight(0)
		else
			local deg = math.deg(math.atan2(d.X, -d.Y)) -- 0 at the top, clockwise (screen y points down)
			highlight(math.floor(((deg + 30) % 360) / 60) + 1)
		end
	end

	local function close(commit: boolean)
		if not open then
			return
		end
		open, swallow, opener = false, true, nil
		task.defer(function()
			swallow = false
		end)
		if commit and current > 0 then
			ctx.send(SECTORS[current].cmd)
			Fx.stamp(child(wheel, SECTORS[current].name))
		end
		token += 1
		local mine = token
		if scale then
			Fx.play(scale, SHOW, { Scale = 0.9 })
		end
		Fx.play(wheel, SHOW, { GroupTransparency = 1 }).Completed:Once(function()
			if token == mine then
				wheel.Visible = false
			end
		end)
	end

	local function tryOpen(by: Enum.KeyCode | Enum.UserInputType)
		if open or blocked() or ctx.touch() or UserInputService:GetFocusedTextBox()
			or not table.find(Keys.Bindings.StanceWheel.contexts, InputContext.get()) then -- never while possessing, building, casting...
			return
		end
		open, opener = true, by
		token += 1
		-- Centre on the pointer, clamped so the whole wheel stays on screen (design px inside the scaled MainFrame).
		local g = main.Scale.Scale
		local p = (mouse() - main.AbsolutePosition) / g
		local screen, half = main.AbsoluteSize / g, wheel.Size.X.Offset / 2
		local x = if screen.X > 2 * half then math.clamp(p.X, half, screen.X - half) else screen.X / 2
		local y = if screen.Y > 2 * half then math.clamp(p.Y, half, screen.Y - half) else screen.Y / 2
		wheel.AnchorPoint = Vector2.new(0.5, 0.5)
		wheel.Position = UDim2.fromOffset(x, y)
		local stance = ctx.team:GetAttribute("Stance")
		for _, s in SECTORS do
			local sector = child(wheel, s.name)
			local on = s.cmd.type == "Stance" and s.cmd.stance == stance
			local grad = child(child(sector, "Disc"), "UIGradient")
			if grad then
				grad.Color = if on then Theme.DiscOn else Theme.DiscOff
			end
			local caption = child(sector, "Caption")
			if caption then
				caption.TextColor3 = if on then Theme.Color.Title else Theme.Color.Body
			end
		end
		current = -1 -- forces the first highlight to refresh every sector and the hub
		for i in SECTORS do
			look(i, false)
		end
		wheel.GroupTransparency = 1
		wheel.Visible = true
		if scale then
			scale.Scale = 0.85
			Fx.play(scale, SHOW, { Scale = 1 })
		end
		Fx.play(wheel, SHOW, { GroupTransparency = 0 })
		highlight(0)
		track()
	end

	local wheelKey: Enum.KeyCode = (Enum.KeyCode :: any)[Keys.Bindings.StanceWheel.key]
	local MIDDLE = Enum.UserInputType.MouseButton3
	UserInputService.InputBegan:Connect(function(input)
		local t = input.UserInputType
		if not open then
			if t == MIDDLE then
				tryOpen(MIDDLE)
			elseif t == Enum.UserInputType.Keyboard and input.KeyCode == wheelKey then
				tryOpen(wheelKey)
			end
		elseif t == Enum.UserInputType.MouseButton1 then
			close(true)
		elseif t == Enum.UserInputType.MouseButton2 or input.KeyCode.Name == Keys.Bindings.Cancel.key then
			close(false)
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		local by: any = opener -- a KeyCode or a UserInputType
		if open and (input.KeyCode == by or input.UserInputType == by) then
			close(true) -- in the dead centre `current` is 0: nothing is sent
		end
	end)
	UserInputService.InputChanged:Connect(function(input)
		if open and input.UserInputType == Enum.UserInputType.MouseMovement then
			if blocked() or InputContext.get() == "possess" then
				close(false)
			else
				track()
			end
		end
	end)
	UserInputService.WindowFocusReleased:Connect(function()
		close(false) -- the release would never arrive
	end)
end

return StanceWheel
