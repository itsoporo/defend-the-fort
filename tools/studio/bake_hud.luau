-- Authoring tool, not shipped: builds StarterGui.Hud (the whole in-match HUD) as real instances.
-- Paste into the Studio command bar in Edit mode (see README.md). Replaces an existing StarterGui.Hud.
-- This is the only place the HUD calls Instance.new; src/client/Controllers/Hud.luau only finds
-- children by name, sets properties and clones Hud.Templates. Renaming something here means
-- renaming it there. Art: assets/ui/manifest.json (9-slice frames). Text palette mirrors
-- src/client/UI/Theme.luau. Sizes are the desktop layout on an 8 px grid; the runtime moves and
-- rescales the same tree for phones.

local PREVIEW = false -- true: fill the bars and show the hidden panels, to judge the look in Edit mode. Never ship a preview bake.

local StarterGui = game:GetService("StarterGui")
local ChangeHistoryService = game:GetService("ChangeHistoryService")

local rgb = Color3.fromRGB
local T = { -- text and tint palette
	Title = rgb(255, 226, 160), Body = rgb(232, 228, 218), Secondary = rgb(160, 166, 180),
	Gold = rgb(255, 214, 110), Mana = rgb(120, 180, 255), Hp = rgb(214, 72, 62), Shade = rgb(10, 12, 18),
}
-- assets/ui/manifest.json. scale = SliceScale: rims come out about 4 px.
local IMG = {
	panel = { id = "rbxassetid://108089947272825", slice = Rect.new(56, 56, 136, 136), scale = 0.5 },
	card = { id = "rbxassetid://101057787791612", slice = Rect.new(20, 20, 76, 76), scale = 0.6 },
	plate = { id = "rbxassetid://119045976782730", slice = Rect.new(22, 22, 170, 42), scale = 0.5 },
	button = { id = "rbxassetid://100502062988778", slice = Rect.new(22, 22, 106, 42), scale = 0.5 },
	button_hover = { id = "rbxassetid://101268412506177", slice = Rect.new(22, 22, 106, 42), scale = 0.5 },
	button_active = { id = "rbxassetid://116395112559285", slice = Rect.new(22, 22, 106, 42), scale = 0.5 },
	slot = { id = "rbxassetid://108359318202432", slice = Rect.new(20, 20, 76, 76), scale = 0.6 },
	bar = { id = "rbxassetid://92667662975528", slice = Rect.new(12, 12, 84, 20), scale = 0.34 },
	bar_fill = { id = "rbxassetid://134099376408692", slice = Rect.new(8, 8, 56, 16), scale = 0.34 },
	icon_gold = { id = "rbxassetid://92142557081607" },
	icon_mana = { id = "rbxassetid://115691024659083" },
	icon_pop = { id = "rbxassetid://128338777959261" },
}
local SERIF, MONO = Enum.Font.Antique, Enum.Font.RobotoMono
local LEFT = Enum.TextXAlignment.Left
local AUTO_X, AUTO_Y = Enum.AutomaticSize.X, Enum.AutomaticSize.Y
local MARGIN, GAP, SLOT = 8, 8, 72
local PANEL_H = 116 -- train / build bar: 18 top + slot + 6 + 8 bar + 12
local STANCE_H = 60

---- Recipes: every frame, button, slot and bar goes through these, so the art swaps in one place ----

local function new(class: string, props: { [string]: any }?, parent: Instance?): any
	local inst: any = Instance.new(class)
	if inst:IsA("GuiObject") then
		inst.BorderSizePixel = 0
	end
	for key, value in props or {} do
		inst[key] = value
	end
	inst.Parent = parent
	return inst
end

local function apply(inst: any, props: { [string]: any }?, parent: Instance?)
	for key, value in props or {} do
		inst[key] = value
	end
	inst.Parent = parent
	return inst
end

local function spaced(text: string): string
	return (string.gsub(string.upper(text), "(.)", "%1 "):gsub(" $", ""))
end

-- ImageLabel / ImageButton showing one manifest image, 9-sliced when the manifest gives a rect.
local function image(class: string, name: string, key: string, props: { [string]: any }?, parent: Instance?)
	local def = IMG[key]
	local i = new(class, { Name = name, BackgroundTransparency = 1, Image = def.id })
	if def.slice then
		i.ScaleType, i.SliceCenter, i.SliceScale = Enum.ScaleType.Slice, def.slice, def.scale
	end
	return apply(i, props, parent)
end

-- Serif, off-white, with a thin dark stroke so it reads over the 3D scene.
local function label(parent: Instance?, name: string, props: { [string]: any }?)
	local l = new("TextLabel", { Name = name, BackgroundTransparency = 1, Font = SERIF, TextColor3 = T.Body, TextSize = 14, Text = "", TextStrokeColor3 = T.Shade, TextStrokeTransparency = 0.5 })
	return apply(l, props, parent)
end

local function title(parent: Instance?, name: string, text: string, size: number, props: { [string]: any }?)
	return apply(label(nil, name, { Text = text, TextColor3 = T.Title, TextSize = size, Size = UDim2.new(1, 0, 0, size + 4) }), props, parent)
end

-- Big slate-glass frame with the gold rim and corner leaves. Active, so clicks never reach the world.
local function panel(name: string, props: { [string]: any }?)
	return image("ImageLabel", name, "panel", apply({ Active = true }, props) :: any)
end

-- Small dark frame: tooltip, toast, trays, controls card.
local function card(name: string, props: { [string]: any }?)
	return image("ImageLabel", name, "card", props)
end

-- Crimson title plate centred on a panel's top edge, with its text as the sibling label "Header".
local function plate(parent: Instance, text: string, width: number, height: number)
	local at = { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0, 2), Size = UDim2.fromOffset(width, height) }
	image("ImageLabel", "Plate", "plate", at, parent)
	return label(parent, "Header", apply({ Text = spaced(text), TextColor3 = T.Title, TextSize = math.floor(height * 0.56), ZIndex = 2 }, at) :: any)
end

local function divider(parent: Instance, order: number)
	return new("Frame", { Name = "Divider", LayoutOrder = order, Size = UDim2.new(1, 0, 0, 1), BackgroundColor3 = T.Title, BackgroundTransparency = 0.6 }, parent)
end

-- Button in its "Normal" look. Hover and press swap the image by themselves (HoverImage / PressedImage);
-- Theme.setState swaps it for Active / Disabled. The text is the child label "Caption".
local function button(parent: Instance?, name: string, text: string, maxText: number, props: { [string]: any }?)
	local b = image("ImageButton", name, "button", { HoverImage = IMG.button_hover.id, PressedImage = IMG.button_active.id, AutoButtonColor = false })
	local caption = label(b, "Caption", { Position = UDim2.fromOffset(6, 2), Size = UDim2.new(1, -12, 1, -4), Text = text, TextScaled = true })
	new("UITextSizeConstraint", { MaxTextSize = maxText, MinTextSize = 7 }, caption)
	b:SetAttribute("State", "Normal")
	return apply(b, props, parent)
end

-- Progress bar: a trough named `name` with a tinted child "Fill" (set Fill.Size's X scale).
local function bar(parent: Instance, name: string, color: Color3, props: { [string]: any }?)
	local trough = image("ImageLabel", name, "bar", props, parent)
	image("ImageLabel", "Fill", "bar_fill", { Size = UDim2.fromScale(0, 1), ImageColor3 = color }, trough)
	return trough
end

local function list(parent: Instance, horizontal: boolean, padding: number, props: { [string]: any }?)
	apply(new("UIListLayout", {
		FillDirection = if horizontal then Enum.FillDirection.Horizontal else Enum.FillDirection.Vertical,
		Padding = UDim.new(0, padding),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}), props, parent)
end

local function pad(parent: Instance, x: number, y: number?)
	local v = UDim.new(0, y or x)
	new("UIPadding", { PaddingTop = v, PaddingBottom = v, PaddingLeft = UDim.new(0, x), PaddingRight = UDim.new(0, x) }, parent)
end

-- Transparent container that grows with its children.
local function stack(parent: Instance, name: string, order: number, padding: number)
	local f = new("Frame", { Name = name, LayoutOrder = order, BackgroundTransparency = 1, Size = UDim2.fromScale(1, 0), AutomaticSize = AUTO_Y }, parent)
	list(f, false, padding)
	return f
end

---- Templates: prototypes the runtime clones ----

-- Square slot for a unit or structure: hotkey tab in the corner, name, cost chip with coin / crystal.
local function slotButton(name: string)
	local b = image("ImageButton", name, "slot", { Size = UDim2.fromOffset(SLOT, SLOT), AutoButtonColor = true })
	b:SetAttribute("Kind", "Slot")
	b:SetAttribute("State", "Normal")
	image("ImageLabel", "ActiveFrame", "button_active", { Size = UDim2.fromScale(1, 1), Visible = false }, b) -- shown while this structure is being placed
	local key = label(b, "Hotkey", { Position = UDim2.fromOffset(5, 5), Size = UDim2.fromOffset(15, 14), BackgroundColor3 = T.Shade, BackgroundTransparency = 0.2, Font = MONO, TextSize = 11, TextColor3 = T.Title, Text = "1" })
	new("UICorner", { CornerRadius = UDim.new(0, 3) }, key)
	local nameLabel = label(b, "NameLabel", { Position = UDim2.fromOffset(5, 21), Size = UDim2.new(1, -10, 0, 24), Text = "NAME", TextScaled = true })
	new("UITextSizeConstraint", { MaxTextSize = 14, MinTextSize = 7 }, nameLabel)
	local chip = image("ImageLabel", "Cost", "bar", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 4, 1, -5), Size = UDim2.new(1, -8, 0, 18) }, b)
	list(chip, true, 2, { HorizontalAlignment = Enum.HorizontalAlignment.Center, VerticalAlignment = Enum.VerticalAlignment.Center })
	image("ImageLabel", "GoldIcon", "icon_gold", { LayoutOrder = 1, Size = UDim2.fromOffset(11, 11) }, chip)
	label(chip, "GoldLabel", { LayoutOrder = 2, Size = UDim2.fromOffset(0, 14), AutomaticSize = AUTO_X, TextSize = 12, TextColor3 = T.Gold, Text = "0" })
	image("ImageLabel", "ManaIcon", "icon_mana", { LayoutOrder = 3, Size = UDim2.fromOffset(11, 11) }, chip)
	label(chip, "ManaLabel", { LayoutOrder = 4, Size = UDim2.fromOffset(0, 14), AutomaticSize = AUTO_X, TextSize = 12, TextColor3 = T.Mana, Text = "0" })
	-- Training wipe: the runtime drains it from full height to nothing as the unit trains.
	local wipe = new("Frame", { Name = "Cooldown", AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 3, 1, -3), Size = UDim2.new(1, -6, 1, -6), BackgroundColor3 = T.Shade, BackgroundTransparency = 0.4, Visible = false }, b)
	new("UICorner", { CornerRadius = UDim.new(0, 4) }, wipe)
	return b
end

local function marker(name: string, size: number, props: { [string]: any }?)
	return apply(new("Frame", { Name = name, AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(size, size), ZIndex = 2 }), props)
end

local builders = {}

function builders.Templates()
	local templates = new("Frame", { Name = "Templates", Visible = false, BackgroundTransparency = 1, Size = UDim2.fromOffset(400, 100) })
	slotButton("UnitButton").Parent = templates
	slotButton("BuildButton").Parent = templates

	local row = new("Frame", { Name = "GroupRow", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 18) }, templates)
	new("Frame", { Name = "Bullet", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0, 5, 0.5, 0), Size = UDim2.fromOffset(5, 5), Rotation = 45, BackgroundColor3 = T.Title }, row)
	label(row, "CountLabel", { Position = UDim2.fromOffset(16, 0), Size = UDim2.new(0, 26, 1, 0), TextSize = 14, TextColor3 = T.Title, TextXAlignment = LEFT, Text = "0" })
	label(row, "NameLabel", { Position = UDim2.fromOffset(44, 0), Size = UDim2.new(1, -44, 1, 0), TextSize = 14, TextXAlignment = LEFT, TextTruncate = Enum.TextTruncate.AtEnd, Text = "Unit" })

	local dot = marker("MinimapUnitDot", 4)
	new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, dot)
	dot.Parent = templates
	marker("MinimapKeep", 8).Parent = templates
	marker("MinimapCrystal", 6, { Rotation = 45 }).Parent = templates
	marker("MinimapStructure", 4).Parent = templates -- stakes, posts, towers, outposts
	marker("MinimapWall", 2).Parent = templates -- the runtime sets its length and rotation

	local control = new("Frame", { Name = "ControlRow", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 18) }, templates)
	label(control, "KeyLabel", { Size = UDim2.new(0, 84, 1, 0), Font = MONO, TextSize = 12, TextColor3 = T.Title, TextXAlignment = LEFT, Text = "Key" })
	label(control, "ActionLabel", { Position = UDim2.fromOffset(88, 0), Size = UDim2.new(1, -88, 1, 0), TextSize = 14, TextXAlignment = LEFT, Text = "Action" })

	-- World-space pop-up ("+50", "Watchtower built"). The runtime clones it, moves Anchor into
	-- WorldFolder's clone under Workspace and adorns the gui to it.
	local float = new("BillboardGui", { Name = "FloatingText", Size = UDim2.fromOffset(240, 40), AlwaysOnTop = true, LightInfluence = 0, MaxDistance = 500, Enabled = false, ResetOnSpawn = false }, templates)
	label(float, "Label", { Size = UDim2.fromScale(1, 1), TextSize = 26, TextStrokeTransparency = 0.2, Text = "+0" })
	new("Part", { Name = "Anchor", Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false, Transparency = 1, Size = Vector3.new(0.2, 0.2, 0.2) }, float)
	new("Folder", { Name = "WorldFolder" }, templates)
	return templates
end

---- Panels. Each returns a detached subtree; the driver at the bottom parents one per frame ----

-- Drag-selection rectangle, driven by the input controller. First, so it draws under the panels.
function builders.SelectionBox()
	local box = new("Frame", { Name = "SelectionBox", BackgroundColor3 = T.Title, BackgroundTransparency = 0.9, Visible = false })
	new("UIStroke", { Color = T.Title, Thickness = 1.5 }, box)
	return box
end

function builders.TopBar()
	local cellW = 120
	local top = card("TopBar", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, MARGIN), Size = UDim2.fromOffset(cellW * 3 + 16, 44), Active = true })
	new("UIScale", { Name = "Scale" }, top)
	for i, key in { "Gold", "Mana", "Pop" } do
		local x = 8 + (i - 1) * cellW
		image("ImageLabel", key .. "Icon", "icon_" .. string.lower(key), { Position = UDim2.fromOffset(x + 4, 11), Size = UDim2.fromOffset(22, 22) }, top)
		label(top, key .. "Label", { Position = UDim2.fromOffset(x + 32, 5), Size = UDim2.fromOffset(cellW - 36, 22), TextSize = 20, TextXAlignment = LEFT, Text = "0" })
		label(top, key .. "Caption", { Position = UDim2.fromOffset(x + 32, 27), Size = UDim2.fromOffset(cellW - 36, 11), Text = spaced(key), TextSize = 10, TextColor3 = T.Secondary, TextXAlignment = LEFT })
		new("NumberValue", { Name = key .. "Value" }, top) -- tween target for the number
		new("Frame", { Name = key .. "Cell", BackgroundTransparency = 1, Position = UDim2.fromOffset(x, 0), Size = UDim2.new(0, cellW, 1, 0) }, top) -- tooltip hover area
	end
	return top
end

-- Train and build bars share a shape: title plate on the top edge, a row of slots, an 8 px bar row.
local function slotBar(name: string, text: string, slots: number, x: number)
	local p = panel(name, { AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, x, 1, -MARGIN), Size = UDim2.fromOffset(slots * (SLOT + GAP) + 16, PANEL_H) })
	new("UIScale", { Name = "Scale" }, p)
	plate(p, text, 168, 22)
	local row = new("Frame", { Name = "Slots", BackgroundTransparency = 1, Position = UDim2.fromOffset(12, 18), Size = UDim2.new(1, -24, 0, SLOT) }, p)
	list(row, true, GAP)
	if PREVIEW then
		for i = 1, slots do
			slotButton("Preview" .. i).Parent = row
		end
	end
	return p
end

function builders.TrainBar()
	local p = slotBar("TrainBar", "Muster", 4, MARGIN)
	bar(p, "QueueBar", T.Gold, { Position = UDim2.fromOffset(12, 96), Size = UDim2.new(1, -24, 0, 8) })
	return p
end

function builders.BuildBar()
	return slotBar("BuildBar", "Build", 4, 2 * MARGIN + 4 * (SLOT + GAP) + 16)
end

function builders.StanceBar()
	local tray = card("StanceBar", { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, -48, 1, -MARGIN), Size = UDim2.fromOffset(244, STANCE_H), Active = true })
	pad(tray, 8)
	list(tray, true, GAP)
	for i, stance in { "Defend", "Advance", "Retreat" } do
		button(tray, stance .. "Button", string.upper(stance), 14, { LayoutOrder = i, Size = UDim2.new(1 / 3, -6, 1, 0) })
	end
	return tray
end

-- Select-army button on a matching tray (beside the stance tray on desktop, above it on phones).
function builders.ArmyBar()
	local tray = card("ArmyBar", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0.5, 82, 1, -MARGIN), Size = UDim2.fromOffset(88, STANCE_H), Active = true })
	pad(tray, 8)
	button(tray, "SelectArmyButton", "ARMY [Ctrl+A]", 14, { Size = UDim2.fromScale(1, 1) })
	return tray
end

-- Bottom-right on desktop. The map area is inset inside the frame.
function builders.Minimap()
	local p = panel("Minimap", { AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -MARGIN, 1, -MARGIN), Size = UDim2.fromOffset(272, 86) })
	local map = new("TextButton", { Name = "Map", Text = "", AutoButtonColor = false, BackgroundColor3 = T.Shade, BackgroundTransparency = 0.35, Position = UDim2.fromOffset(10, 10), Size = UDim2.new(1, -20, 1, -20), ClipsDescendants = true }, p)
	local view = new("Frame", { Name = "ViewRect", BackgroundTransparency = 1, ZIndex = 3 }, map)
	new("UIStroke", { Color = T.Body, Thickness = 1, Transparency = 0.3 }, view)
	return p
end

-- Sits above the minimap; grows upward with its content.
function builders.SelectionPanel()
	local p = panel("SelectionPanel", { AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -MARGIN, 1, -(86 + 2 * MARGIN)), Size = UDim2.fromOffset(272, 0), AutomaticSize = AUTO_Y, Visible = PREVIEW })
	pad(p, 16, 12)
	list(p, false, 6)
	title(p, "Header", "", 16, { LayoutOrder = 1 })
	divider(p, 2)
	local body = stack(p, "Body", 3, 6)
	label(body, "SubLabel", { LayoutOrder = 1, Size = UDim2.fromScale(1, 0), AutomaticSize = AUTO_Y, TextColor3 = T.Secondary, TextXAlignment = LEFT, TextWrapped = true })
	stack(body, "Groups", 2, 0)
	local hp = bar(body, "HpBar", T.Hp, { LayoutOrder = 3, Size = UDim2.new(1, 0, 0, 14) })
	label(hp, "HpText", { Size = UDim2.fromScale(1, 1), TextSize = 11, ZIndex = 2 })
	bar(body, "ProgressBar", T.Gold, { LayoutOrder = 4, Size = UDim2.new(1, 0, 0, 8) })
	local commands = new("Frame", { Name = "Commands", LayoutOrder = 5, BackgroundTransparency = 1, Size = UDim2.fromScale(1, 0), AutomaticSize = AUTO_Y }, body)
	new("UIGridLayout", { Name = "Grid", CellPadding = UDim2.fromOffset(GAP, GAP), CellSize = UDim2.new(0.5, -GAP / 2, 0, 44), SortOrder = Enum.SortOrder.LayoutOrder }, commands)
	for i, item in { { "Stop", "STOP [R]" }, { "Hold", "HOLD [H]" }, { "Formation", "RANKS [F]" }, { "Garrison", "GARRISON" }, { "Ungarrison", "EMPTY" } } do
		button(commands, item[1] .. "Button", item[2], 14, { LayoutOrder = i, Visible = not (PREVIEW and item[1] == "Ungarrison") })
	end
	button(body, "UpgradeButton", "UPGRADE [U]", 14, { LayoutOrder = 6, Size = UDim2.new(1, 0, 0, 44), Visible = false })
	label(body, "AttackTip", { LayoutOrder = 7, Size = UDim2.new(1, 0, 0, 15), Text = "ATTACK-MOVE: hold G and click", TextSize = 12, TextColor3 = T.Secondary, TextXAlignment = LEFT })
	label(body, "BuildTip", { LayoutOrder = 8, Size = UDim2.new(1, 0, 0, 15), Text = "BUILD: Z / X / C / V or the build strip", TextSize = 12, TextColor3 = T.Secondary, TextXAlignment = LEFT })
	if PREVIEW then
		p.Header.Text, body.SubLabel.Text, hp.Fill.Size, hp.HpText.Text = "B L A D E S W O R N", "Sword, Idle", UDim2.fromScale(0.7, 1), "84 / 120"
	end
	return p
end

function builders.ControlsButton()
	return button(nil, "ControlsButton", "?", 18, { AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, MARGIN, 1, -(PANEL_H + 12 + 2 * MARGIN)), Size = UDim2.fromOffset(32, 32) })
end

-- The key list "?" opens. The runtime fills Rows with Templates.ControlRow clones.
function builders.ControlsCard()
	local p = card("ControlsCard", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, MARGIN, 1, -(PANEL_H + 12 + 3 * MARGIN + 32)), Size = UDim2.fromOffset(256, 0), AutomaticSize = AUTO_Y, Active = true, Visible = not PREVIEW })
	pad(p, 12, 10)
	list(p, false, 4)
	title(p, "Header", spaced("Controls"), 13, { LayoutOrder = 1 })
	divider(p, 2)
	stack(p, "Rows", 3, 0)
	label(p, "Note", { LayoutOrder = 4, Size = UDim2.fromScale(1, 0), AutomaticSize = AUTO_Y, TextSize = 13, TextColor3 = T.Secondary, TextWrapped = true, TextXAlignment = LEFT })
	return p
end

-- Placement help while a structure is being placed; sits beside the "?" button.
function builders.HintRow()
	local row = card("HintRow", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 2 * MARGIN + 32, 1, -(PANEL_H + 12 + 2 * MARGIN + 2)), Size = UDim2.fromOffset(0, 28), AutomaticSize = AUTO_X, Visible = false })
	pad(row, 12, 0)
	label(row, "Label", { Size = UDim2.new(0, 0, 1, 0), AutomaticSize = AUTO_X })
	return row
end

function builders.Toast()
	local toast = card("Toast", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 44 + 2 * MARGIN), Size = UDim2.fromOffset(320, 30), Visible = false })
	label(toast, "Label", { Size = UDim2.fromScale(1, 1), TextSize = 15 })
	return toast
end

function builders.EndBanner()
	local p = panel("EndBanner", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.42), Size = UDim2.fromOffset(448, 160), ZIndex = 5, Visible = false })
	new("UIScale", { Name = "Scale" }, p)
	plate(p, "", 288, 28)
	label(p, "Title", { Position = UDim2.fromOffset(0, 20), Size = UDim2.new(1, 0, 1, -48), TextSize = 48, TextColor3 = T.Title })
	local line = divider(p, 0)
	line.AnchorPoint, line.Position, line.Size = Vector2.new(0.5, 1), UDim2.new(0.5, 0, 1, -24), UDim2.new(0.6, 0, 0, 1)
	return p
end

-- One shared tooltip; the runtime fills it and moves it to the pointer. Not Active: it never eats clicks.
function builders.Tooltip()
	local p = card("Tooltip", { Size = UDim2.fromOffset(272, 0), AutomaticSize = AUTO_Y, ZIndex = 20, Visible = PREVIEW, Position = UDim2.fromOffset(360, 380) })
	pad(p, 12, 10)
	list(p, false, 6)
	title(p, "Header", if PREVIEW then "WATCHTOWER" else "", 15, { LayoutOrder = 1, TextXAlignment = LEFT })
	divider(p, 2)
	label(p, "Body", { LayoutOrder = 3, Size = UDim2.fromScale(1, 0), AutomaticSize = AUTO_Y, TextSize = 14, LineHeight = 1.1, TextWrapped = true, RichText = true, TextXAlignment = LEFT, TextYAlignment = Enum.TextYAlignment.Top, Text = if PREVIEW then "Archers garrison inside, up to 4.\nHP 900   Damage 10   Range 38\nCost 220 gold." else "" })
	return p
end

---- Driver ----

local recording = ChangeHistoryService:TryBeginRecording("Bake HUD")

local old = StarterGui:FindFirstChild("Hud")
if old then
	old:Destroy()
end
local hud = new("ScreenGui", {
	Name = "Hud",
	ResetOnSpawn = false,
	DisplayOrder = 10,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets, -- stays inside notches and the Roblox top bar
}, StarterGui)
local main = new("Frame", { Name = "MainFrame", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }, hud)

for _, name in { "SelectionBox", "TopBar", "TrainBar", "BuildBar", "StanceBar", "ArmyBar", "Minimap", "SelectionPanel", "ControlsButton", "ControlsCard", "HintRow", "Toast", "EndBanner", "Tooltip" } do
	builders[name]().Parent = main
	task.wait()
end
builders.Templates().Parent = hud

if recording then
	ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
end
local count = #hud:GetDescendants() + 1
print(`[bake_hud] StarterGui.Hud rebuilt: {count} instances{if PREVIEW then " (PREVIEW: re-bake before shipping)" else ""}`)
return count
