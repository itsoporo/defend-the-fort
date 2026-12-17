--!strict
-- Plumbing shared by the floating menus over world things (the unit panel in UI/Billboard, the crystal and
-- build-site buttons in UI/EntityMenus). A menu is one baked BillboardGui (Root CanvasGroup with a UIScale "Pop")
-- cloned into PlayerGui. While the pointer is over any menu the player attribute HudHover is true, so the
-- input controller does not treat that click as a click on the world (a BillboardGui is not in
-- GetGuiObjectsAtPosition).

local UserInputService = game:GetService("UserInputService")

local Fx = require(script.Parent.Fx)

export type Menu = {
	gui: BillboardGui,
	root: CanvasGroup,
	pop: UIScale,
	shown: Instance?, -- what it is over right now
	hovering: number,
}

local menus: { Menu } = {}
local player: Player? = nil

local Kit = {}

local function publish()
	local over = false
	for _, m in menus do
		over = over or m.hovering > 0
	end
	if player then
		player:SetAttribute("HudHover", over)
	end
end

-- Is the pointer on a menu that is really up? A menu that was hidden or lost its adornee (its unit died) while the pointer was
-- over it never gets its MouseLeave, so a stale count must not keep swallowing world clicks.
function Kit.over(): boolean
	for _, m in menus do
		if m.hovering > 0 then
			local on = m.gui.Enabled and m.gui.Adornee ~= nil and m.gui.Adornee.Parent ~= nil
			if on then
				return true
			end
			m.hovering = 0
		end
	end
	publish()
	return false
end

-- Clones `template` into PlayerGui, off until `open`.
function Kit.new(localPlayer: Player, template: BillboardGui, name: string): Menu
	player = localPlayer
	local gui = template:Clone()
	gui.Name = name
	gui.Enabled = false
	gui.Parent = localPlayer:WaitForChild("PlayerGui")
	local root = gui:WaitForChild("Root") :: CanvasGroup
	local menu: Menu = { gui = gui, root = root, pop = root:WaitForChild("Pop") :: UIScale, shown = nil, hovering = 0 }
	table.insert(menus, menu)
	return menu
end

-- Counts the pointer over `frame` (and, for touch, a press on it) as "on the HUD" while the menu is up.
function Kit.watch(menu: Menu, frame: GuiObject)
	frame.MouseEnter:Connect(function()
		menu.hovering += 1
		publish()
	end)
	frame.MouseLeave:Connect(function()
		menu.hovering = math.max(0, menu.hovering - 1)
		publish()
	end)
	frame.InputBegan:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.Touch then -- no hover on touch: the press itself is the claim
			menu.hovering += 1
			publish()
			task.delay(0.4, function()
				menu.hovering = math.max(0, menu.hovering - 1)
				publish()
			end)
		end
	end)
end

-- Pops the menu in over `adornee` (a no-op when it already shows there).
function Kit.open(menu: Menu, adornee: BasePart)
	if menu.shown == adornee then
		return
	end
	menu.shown = adornee
	menu.gui.Adornee = adornee
	menu.gui.Enabled = true
	menu.root.GroupTransparency = 1
	menu.pop.Scale = 0.6
	Fx.fade(menu.root, 0)
	Fx.play(menu.pop, TweenInfo.new(0.2, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { Scale = 1 })
end

function Kit.close(menu: Menu)
	if menu.shown == nil then
		return
	end
	menu.shown = nil
	menu.hovering = 0
	publish()
	Fx.fade(menu.root, 1)
	task.delay(0.2, function()
		if menu.shown == nil then
			menu.gui.Enabled = false
			menu.gui.Adornee = nil :: any
		end
	end)
end

UserInputService.WindowFocusReleased:Connect(function()
	for _, m in menus do
		m.hovering = 0
	end
	publish()
end)

return Kit
