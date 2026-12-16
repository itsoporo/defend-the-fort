-- Authoring tool, not shipped: builds StarterGui.Hud (the whole in-match HUD) as real instances.
-- Paste into the Studio command bar in Edit mode (see README.md). Replaces an existing StarterGui.Hud.
-- This is the only place the HUD calls Instance.new; src/client/Controllers/Hud.luau only finds
-- children by name, sets properties and clones Hud.Templates. Renaming something here means
-- renaming it there. Palette mirrors src/client/UI/Theme.luau (docs/UI_STYLE.md, parchment theme).
-- Sizes are the desktop layout; the runtime resizes/rescales the same tree for phones.

local StarterGui = game:GetService("StarterGui")
local ChangeHistoryService = game:GetService("ChangeHistoryService")

local hex = Color3.fromHex
local WHITE = Color3.new(1, 1, 1)
local C = {
	ParchmentLight = hex("E2DACB"), ParchmentMid = hex("CFC4B0"), ParchmentShadow = hex("A89C86"),
	Ink = hex("1E1B18"), InkMuted = hex("5A5247"), Header = hex("1C1A19"), Cream = hex("FAF6EE"),
	Gold = hex("D9B65B"), GoldDark = hex("BA943B"), Mana = hex("4C96EB"), Hp = hex("9E2B2B"), Track = hex("7A7368"),
	ButtonTop = hex("EAE3D5"), ButtonBottom = hex("C7BCA8"),
}
local SERIF, BODY, MONO = Enum.Font.Antique, Enum.Font.SourceSansSemibold, Enum.Font.RobotoMono
local MARGIN, GAP, HEAD, BTN = 6, 6, 20, 78
local PANEL_H = HEAD + 4 + BTN + 2 * GAP
local LEFT = Enum.TextXAlignment.Left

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

local function spaced(text: string): string
	return (string.gsub(string.upper(text), "(.)", "%1 "):gsub(" $", ""))
end

local function stroke(parent: Instance, color: Color3, thickness: number)
	return new("UIStroke", { Color = color, Thickness = thickness, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, parent)
end

local function corner(parent: Instance, px: number)
	new("UICorner", { CornerRadius = UDim.new(0, px) }, parent)
end

local function label(parent: Instance?, name: string, props: { [string]: any }?)
	local l = new("TextLabel", { Name = name, BackgroundTransparency = 1, Font = SERIF, TextColor3 = C.Ink, TextSize = 14, Text = "" })
	for key, value in props or {} do
		l[key] = value
	end
	l.Parent = parent
	return l
end

-- Aged-paper card with an ink outline. Active, so clicks never reach the world.
local function panel(name: string, props: { [string]: any }?)
	local p = new("Frame", { Name = name, BackgroundColor3 = WHITE, BackgroundTransparency = 0.03, Active = true })
	new("UIGradient", {
		Rotation = 90,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, C.ParchmentShadow),
			ColorSequenceKeypoint.new(0.14, C.ParchmentMid),
			ColorSequenceKeypoint.new(0.5, C.ParchmentLight),
			ColorSequenceKeypoint.new(0.86, C.ParchmentMid),
			ColorSequenceKeypoint.new(1, C.ParchmentShadow),
		}),
	}, p)
	corner(p, 3)
	stroke(p, C.Header, 2)
	for key, value in props or {} do
		p[key] = value
	end
	return p
end

-- Dark strip (stance tray, top bar, hint, toast).
local function strip(name: string, props: { [string]: any }?)
	local f = new("Frame", { Name = name, BackgroundColor3 = C.Header, BackgroundTransparency = 0.05 })
	corner(f, 3)
	for key, value in props or {} do
		f[key] = value
	end
	return f
end

local function header(parent: Instance, text: string, height: number)
	return label(parent, "Header", {
		BackgroundColor3 = C.Header,
		BackgroundTransparency = 0,
		Size = UDim2.new(1, 0, 0, height),
		Text = spaced(text),
		TextColor3 = C.Cream,
		TextSize = math.floor(height * 0.62),
	})
end

local function diamond(parent: Instance?, name: string, size: number, color: Color3)
	return new("Frame", {
		Name = name,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(size, size),
		Rotation = 45,
		BackgroundColor3 = color,
	}, parent)
end

local function crystal(parent: Instance, name: string, size: number, color: Color3)
	local icon = diamond(parent, name, size, color)
	new("UIGradient", { Rotation = 90, Color = ColorSequence.new(WHITE, Color3.new(0.55, 0.55, 0.55)) }, icon)
	stroke(icon, C.Cream, 1).Transparency = 0.45
	return icon
end

local function helmet(parent: Instance, name: string, size: number, color: Color3)
	local icon = diamond(parent, name, size, color)
	icon.Rotation = 0
	new("UICorner", { CornerRadius = UDim.new(0.4, 0) }, icon)
	new("Frame", { Name = "Visor", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.new(0.7, 0, 0, 2), BackgroundColor3 = C.Header }, icon)
	new("Frame", { Name = "Nose", AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.new(0, 2, 0.5, 0), BackgroundColor3 = C.Header }, icon)
	return icon
end

-- Parchment button in its "Normal" look; Theme.setState recolours it at runtime. The text is a child
-- "Caption" because the button's own UIGradient would tint its text.
local function button(parent: Instance?, name: string, text: string, maxText: number, props: { [string]: any }?)
	local b = new("TextButton", { Name = name, BackgroundColor3 = WHITE, Text = "" })
	new("UIGradient", { Rotation = 90, Color = ColorSequence.new(C.ButtonTop, C.ButtonBottom) }, b)
	corner(b, 3)
	stroke(b, C.InkMuted, 1.5)
	if text ~= "" then
		local caption = label(b, "Caption", {
			Position = UDim2.fromOffset(4, 0),
			Size = UDim2.new(1, -8, 1, 0),
			Text = text,
			TextScaled = true,
			TextStrokeColor3 = C.Ink,
			TextStrokeTransparency = 0.7,
		})
		new("UITextSizeConstraint", { MaxTextSize = maxText, MinTextSize = 7 }, caption)
	end
	for key, value in props or {} do
		b[key] = value
	end
	b:SetAttribute("State", "Normal")
	b.Parent = parent
	return b
end

-- Progress bar: a track named `name` with a child "Fill".
local function bar(parent: Instance, name: string, color: Color3, props: { [string]: any }?)
	local track = new("Frame", { Name = name, BackgroundColor3 = C.Track, BackgroundTransparency = 0.25 })
	for key, value in props or {} do
		track[key] = value
	end
	local fill = new("Frame", { Name = "Fill", Size = UDim2.fromScale(0, 1), BackgroundColor3 = color }, track)
	new("UIGradient", { Color = ColorSequence.new(WHITE, Color3.new(0.8, 0.8, 0.8)) }, fill)
	track.Parent = parent
	return track
end

local function list(parent: Instance, horizontal: boolean, padding: number)
	new("UIListLayout", {
		FillDirection = if horizontal then Enum.FillDirection.Horizontal else Enum.FillDirection.Vertical,
		Padding = UDim.new(0, padding),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, parent)
end

local function pad(parent: Instance, px: number)
	new("UIPadding", { PaddingTop = UDim.new(0, px), PaddingBottom = UDim.new(0, px), PaddingLeft = UDim.new(0, px), PaddingRight = UDim.new(0, px) }, parent)
end

---- Panels. Each returns a detached subtree; the driver at the bottom parents one per frame. ----

local builders = {}

-- Drag-selection rectangle, driven by the input controller. First, so it draws under the panels.
function builders.SelectionBox()
	local box = new("Frame", { Name = "SelectionBox", BackgroundColor3 = C.ParchmentLight, BackgroundTransparency = 0.9, Visible = false })
	stroke(box, C.ParchmentLight, 1.5)
	return box
end

function builders.TopBar()
	local cellW, h = 126, 42
	local top = strip("TopBar", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, MARGIN), Size = UDim2.fromOffset(cellW * 3 + 8, h), Active = true })
	stroke(top, C.InkMuted, 1)
	new("UIScale", { Name = "Scale" }, top)
	for i, key in { "Gold", "Mana", "Pop" } do
		local x = 4 + (i - 1) * cellW
		local icon = if key == "Pop" then helmet(top, "PopIcon", 17, C.Cream) else crystal(top, key .. "Icon", 14, C[key])
		icon.Position = UDim2.new(0, x + 16, 0.5, 0)
		label(top, key .. "Label", { Position = UDim2.fromOffset(x + 34, 2), Size = UDim2.fromOffset(cellW - 36, 25), Font = MONO, TextSize = 19, TextColor3 = C.Cream, TextXAlignment = LEFT, Text = "0" })
		label(top, key .. "Caption", { Position = UDim2.fromOffset(x + 34, 27), Size = UDim2.fromOffset(cellW - 36, 12), Text = spaced(key), TextSize = 11, TextColor3 = C.ParchmentShadow, TextXAlignment = LEFT })
		new("NumberValue", { Name = key .. "Value" }, top) -- tween target for the number
	end
	return top
end

-- Train and build bars share a shape: header strip, 4 px bar row, a row of square slots.
local function slotBar(name: string, title: string, slots: number, x: number)
	local p = panel(name, { AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, x, 1, -MARGIN), Size = UDim2.fromOffset(slots * (BTN + GAP) + GAP, PANEL_H) })
	new("UIScale", { Name = "Scale" }, p)
	header(p, title, HEAD)
	local row = new("Frame", { Name = "Slots", BackgroundTransparency = 1, Position = UDim2.fromOffset(0, HEAD + 4), Size = UDim2.new(1, 0, 0, BTN + 2 * GAP) }, p)
	pad(row, GAP)
	list(row, true, GAP)
	return p
end

function builders.TrainBar()
	local p = slotBar("TrainBar", "Muster", 4, MARGIN)
	bar(p, "QueueBar", C.Gold, { Position = UDim2.fromOffset(0, HEAD), Size = UDim2.new(1, 0, 0, 4) })
	return p
end

function builders.BuildBar()
	return slotBar("BuildBar", "Build", 3, 2 * MARGIN + 4 * (BTN + GAP) + GAP)
end

function builders.StanceBar()
	local tray = strip("StanceBar", { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -MARGIN), Size = UDim2.fromOffset(324, 44 + 2 * GAP), Active = true })
	pad(tray, GAP)
	list(tray, true, GAP)
	for i, stance in { "Defend", "Advance", "Retreat" } do
		button(tray, stance .. "Button", string.upper(stance), 15, { LayoutOrder = i, Size = UDim2.new(1 / 3, -4, 1, 0) })
	end
	return tray
end

function builders.Minimap()
	local p = panel("Minimap", { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -(44 + 2 * GAP + 2 * MARGIN)), Size = UDim2.fromOffset(300, 78) })
	local map = new("TextButton", { Name = "Map", Text = "", AutoButtonColor = false, BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ClipsDescendants = true }, p)
	local view = new("Frame", { Name = "ViewRect", BackgroundTransparency = 1, ZIndex = 3 }, map)
	stroke(view, C.Ink, 1.5)
	return p
end

function builders.SelectionPanel()
	local p = panel("SelectionPanel", { AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -MARGIN, 1, -MARGIN), Size = UDim2.fromOffset(264, 0), AutomaticSize = Enum.AutomaticSize.Y, Visible = false })
	list(p, false, 0)
	header(p, "", HEAD).LayoutOrder = 1
	local body = new("Frame", { Name = "Body", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 2 }, p)
	pad(body, GAP)
	list(body, false, GAP)
	label(body, "SubLabel", { LayoutOrder = 1, Size = UDim2.new(1, 0, 0, 16), Font = BODY, TextSize = 14, TextColor3 = C.InkMuted, TextXAlignment = LEFT, TextTruncate = Enum.TextTruncate.AtEnd })
	local groups = new("Frame", { Name = "Groups", LayoutOrder = 2, BackgroundTransparency = 1, Size = UDim2.fromScale(1, 0), AutomaticSize = Enum.AutomaticSize.Y }, body)
	list(groups, false, 0)
	local hp = bar(body, "HpBar", C.Hp, { LayoutOrder = 3, Size = UDim2.new(1, 0, 0, 12) })
	label(hp, "HpText", { Size = UDim2.fromScale(1, 1), Font = MONO, TextSize = 10, TextColor3 = C.Cream, ZIndex = 2 })
	bar(body, "ProgressBar", C.Gold, { LayoutOrder = 4, Size = UDim2.new(1, 0, 0, 8) })
	local commands = new("Frame", { Name = "Commands", LayoutOrder = 5, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 44) }, body)
	list(commands, true, GAP)
	for i, name in { "Stop", "Hold", "Garrison", "Ungarrison" } do
		button(commands, name .. "Button", string.upper(name), 13, {
			LayoutOrder = i,
			Size = if name == "Ungarrison" then UDim2.fromScale(1, 1) else UDim2.new(1 / 3, -GAP, 1, 0),
		})
	end
	label(body, "BuildTip", { LayoutOrder = 6, Size = UDim2.new(1, 0, 0, 15), Text = "BUILD: Z / X / C or the build strip", TextSize = 13, TextColor3 = C.InkMuted, TextXAlignment = LEFT })
	return p
end

function builders.HintRow()
	local row = strip("HintRow", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, MARGIN, 1, -(PANEL_H + 2 * MARGIN)), Size = UDim2.fromOffset(0, 22), AutomaticSize = Enum.AutomaticSize.X })
	new("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, row)
	label(row, "Label", { Size = UDim2.new(0, 0, 1, 0), AutomaticSize = Enum.AutomaticSize.X, Font = BODY, TextColor3 = C.Cream })
	return row
end

function builders.Toast()
	local toast = strip("Toast", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, MARGIN, 1, -(PANEL_H + 3 * MARGIN + 22)), Size = UDim2.fromOffset(342, 24), Visible = false })
	label(toast, "Label", { Size = UDim2.fromScale(1, 1), Font = BODY, TextSize = 15, TextColor3 = C.Cream })
	return toast
end

function builders.EndBanner()
	local p = panel("EndBanner", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.42), Size = UDim2.fromOffset(440, 156), ZIndex = 5, Visible = false })
	new("UIScale", { Name = "Scale" }, p)
	header(p, "", 28)
	label(p, "Title", { Position = UDim2.fromOffset(0, 28), Size = UDim2.new(1, 0, 1, -50), TextSize = 48 })
	local line = new("Frame", { Name = "Divider", AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -16), Size = UDim2.new(0.7, 0, 0, 1), BackgroundColor3 = C.InkMuted, BackgroundTransparency = 0.4 }, p)
	diamond(line, "Diamond", 5, C.InkMuted)
	return p
end

---- Templates: prototypes the runtime clones. ----

-- Square slot: hotkey badge, name, dark cost chip. Used for both UnitButton and BuildButton.
local function slotButton(name: string)
	local b = button(nil, name, "", 0, { Size = UDim2.fromOffset(BTN, BTN) })
	label(b, "Hotkey", { Position = UDim2.fromOffset(3, 3), Size = UDim2.fromOffset(13, 13), BackgroundColor3 = C.Header, BackgroundTransparency = 0.1, Font = MONO, TextSize = 11, TextColor3 = C.Cream, Text = "1" })
	local nameLabel = label(b, "NameLabel", { Position = UDim2.fromOffset(3, 17), Size = UDim2.new(1, -6, 1, -43), Text = "NAME", TextScaled = true, TextStrokeColor3 = C.Ink, TextStrokeTransparency = 0.7 })
	new("UITextSizeConstraint", { MaxTextSize = 16, MinTextSize = 7 }, nameLabel)
	label(b, "CostLabel", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 2, 1, -2), Size = UDim2.new(1, -4, 0, 22), BackgroundColor3 = C.Header, BackgroundTransparency = 0.05, RichText = true, Font = MONO, TextSize = 15, TextColor3 = C.Cream, Text = "0" })
	return b
end

local function marker(name: string, size: number, props: { [string]: any }?)
	local m = new("Frame", { Name = name, AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(size, size), ZIndex = 2 })
	for key, value in props or {} do
		m[key] = value
	end
	return m
end

function builders.Templates()
	local templates = new("Frame", { Name = "Templates", Visible = false, BackgroundTransparency = 1, Size = UDim2.fromOffset(400, 100) })
	slotButton("UnitButton").Parent = templates
	slotButton("BuildButton").Parent = templates

	local row = new("Frame", { Name = "GroupRow", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 16) }, templates)
	diamond(row, "Bullet", 5, C.InkMuted).Position = UDim2.new(0, 5, 0.5, 0)
	label(row, "CountLabel", { Position = UDim2.fromOffset(14, 0), Size = UDim2.new(0, 26, 1, 0), Font = MONO, TextSize = 13, TextXAlignment = LEFT, Text = "0" })
	label(row, "NameLabel", { Position = UDim2.fromOffset(42, 0), Size = UDim2.new(1, -42, 1, 0), Font = BODY, TextSize = 14, TextColor3 = C.InkMuted, TextXAlignment = LEFT, TextTruncate = Enum.TextTruncate.AtEnd, Text = "Unit" })

	local dot = marker("MinimapUnitDot", 4)
	new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, dot)
	dot.Parent = templates
	marker("MinimapKeep", 8).Parent = templates
	marker("MinimapCrystal", 6, { Rotation = 45 }).Parent = templates
	return templates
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

for _, name in { "SelectionBox", "TopBar", "TrainBar", "BuildBar", "StanceBar", "Minimap", "SelectionPanel", "HintRow", "Toast", "EndBanner" } do
	builders[name]().Parent = main
	task.wait()
end
builders.Templates().Parent = hud

if recording then
	ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
end
local count = #hud:GetDescendants() + 1
print(`[bake_hud] StarterGui.Hud rebuilt: {count} instances`)
return count
