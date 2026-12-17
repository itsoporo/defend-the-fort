-- Authoring tool, not shipped: builds StarterGui.Possession as real instances (paste into the Studio command
-- bar in Edit mode, then save the place; see README.md). Replaces an existing StarterGui.Possession.
--   Possession.Star            BillboardGui template (Glyph = the star): src/client/Controllers/Possession clones one over
--                              every possessed unit, gold for your own, red-tinted for the enemy's.
--   Possession.Main.Bar        the transparent right-hand panel shown while you possess a unit: Head.Title / Head.UnitName, Release (round X),
--                              HpBar, Slots.Q / E / R / F (round buttons: Key, NameLabel, Cooldown radial, Seconds, Flash), Hint.
-- Style and recipes follow bake_hud.luau (1080p design pixels, one UIScale on Main); only the pieces used here are copied.
-- The controller finds everything by name: rename here, rename there.

local StarterGui = game:GetService("StarterGui")
local ChangeHistoryService = game:GetService("ChangeHistoryService")
local Workspace = game:GetService("Workspace")

local rgb = Color3.fromRGB
local T = {
	Title = rgb(255, 226, 160), Body = rgb(232, 228, 218), Secondary = rgb(160, 166, 180), Gold = rgb(255, 214, 110), Shade = rgb(10, 12, 18),
}
local IMG: { [string]: { id: string, slice: Rect? } } = { -- mirrors assets/ui/manifest.json
	card = { id = "rbxassetid://101057787791612", slice = Rect.new(20, 20, 76, 76) },
	slot = { id = "rbxassetid://108359318202432", slice = Rect.new(20, 20, 76, 76) },
	bar = { id = "rbxassetid://92667662975528", slice = Rect.new(12, 12, 84, 20) },
	bar_fill = { id = "rbxassetid://134099376408692", slice = Rect.new(8, 8, 56, 16) },
}
local SLICE_SCALE = { card = 0.9, slot = 0.9, bar = 0.5, bar_fill = 0.5 }
local SERIF = Enum.Font.Antique
local NUM = Font.new("rbxasset://fonts/families/RobotoMono.json", Enum.FontWeight.Bold)
local STEP = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.4999, 0), NumberSequenceKeypoint.new(0.5001, 1), NumberSequenceKeypoint.new(1, 1) })
local BAR_W, SLOT = 330, 76 -- the panel hugs the right edge: a transparent column, round ability buttons

local function apply(inst: any, props: { [string]: any }?, parent: Instance?)
	for key, value in props or {} do
		inst[key] = value
	end
	if parent then
		inst.Parent = parent
	end
	return inst
end

local function new(class: string, props: { [string]: any }?, parent: Instance?): any
	local inst: any = Instance.new(class)
	if inst:IsA("GuiObject") then
		inst.BorderSizePixel = 0
	end
	return apply(inst, props, parent)
end

local function image(class: string, name: string, key: string, props: { [string]: any }?, parent: Instance?)
	local def = IMG[key]
	local i = new(class, { Name = name, BackgroundTransparency = 1, Image = def.id, ScaleType = Enum.ScaleType.Slice, SliceCenter = def.slice, SliceScale = SLICE_SCALE[key] or 0.75 })
	return apply(i, props, parent)
end

local function label(parent: Instance?, name: string, props: { [string]: any }?)
	local l = new("TextLabel", { Name = name, BackgroundTransparency = 1, Font = SERIF, TextColor3 = T.Body, TextSize = 18, Text = "", TextStrokeColor3 = T.Shade, TextStrokeTransparency = 0.35 })
	return apply(l, props, parent)
end

-- Radial wipe (see bake_hud.luau radial): UI/Radial.set turns the two gradients.
local function radial(parent: Instance?, name: string, props: { [string]: any }?)
	local r = new("Frame", { Name = name, BackgroundTransparency = 1, ClipsDescendants = true, Size = UDim2.fromScale(1, 1), ZIndex = 2 })
	for _, side in { "Right", "Left" } do
		local half = new("Frame", { Name = side, BackgroundTransparency = 1, ClipsDescendants = true, Position = UDim2.fromScale(if side == "Right" then 0.5 else 0, 0), Size = UDim2.fromScale(0.5, 1), ZIndex = 2 }, r)
		local fill = new("Frame", { Name = "Fill", BackgroundColor3 = T.Shade, BackgroundTransparency = 0.3, Position = UDim2.fromScale(if side == "Right" then -1 else 0, 0), Size = UDim2.fromScale(2, 1), ZIndex = 2 }, half)
		new("UIGradient", { Name = "Grad", Rotation = 180, Transparency = STEP }, fill)
	end
	return apply(r, props, parent)
end

local function slot(parent: Instance, key: string, order: number, text: string)
	local round = UDim.new(0.5, 0)
	local s = new("Frame", { Name = key, LayoutOrder = order, BackgroundColor3 = T.Shade, BackgroundTransparency = 0.45, Size = UDim2.fromOffset(SLOT, SLOT) })
	new("UICorner", { CornerRadius = round }, s)
	new("UIStroke", { Color = T.Gold, Thickness = 2, Transparency = 0.15 }, s)
	label(s, "Key", { Size = UDim2.fromScale(1, 1), FontFace = NUM, TextSize = 34, TextColor3 = T.Title, Text = key, TextStrokeTransparency = 0, ZIndex = 3 })
	label(s, "NameLabel", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(0, -12, 0.5, 0), Size = UDim2.fromOffset(200, 30), TextSize = 20, TextXAlignment = Enum.TextXAlignment.Right, TextStrokeTransparency = 0, Text = text, ZIndex = 3 })
	new("UICorner", { CornerRadius = round }, radial(s, "Cooldown", { Visible = false }))
	label(s, "Seconds", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1, 0.5), FontFace = NUM, TextSize = 26, TextStrokeTransparency = 0, Visible = false, ZIndex = 4 })
	new("UICorner", { CornerRadius = round }, new("Frame", { Name = "Flash", BackgroundColor3 = Color3.new(1, 1, 1), BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 5 }, s))
	s.Parent = parent
	return s
end

local recording = ChangeHistoryService:TryBeginRecording("Bake Possession")
local old = StarterGui:FindFirstChild("Possession")
if old then
	old:Destroy()
end
local gui = new("ScreenGui", { Name = "Possession", ResetOnSpawn = false, DisplayOrder = 11, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets }, StarterGui)

-- The star: a glyph over the unit, always on top. The runtime tints it (gold / red) and tweens a bob and a sway.
local star = new("BillboardGui", { Name = "Star", Size = UDim2.fromOffset(64, 64), AlwaysOnTop = true, LightInfluence = 0, MaxDistance = 800, Enabled = false, ResetOnSpawn = false }, gui)
local glyph = label(star, "Glyph", { Size = UDim2.fromScale(1, 1), Font = Enum.Font.GothamBold, Text = "\u{2605}", TextSize = 56, TextColor3 = T.Gold, TextStrokeTransparency = 1 })
new("UIStroke", { Name = "Edge", Color = T.Shade, Thickness = 3 }, glyph)

local scale = math.clamp(math.min(Workspace.CurrentCamera.ViewportSize.X / 1920, Workspace.CurrentCamera.ViewportSize.Y / 1080), 0.5, 1.5)
local main = new("Frame", { Name = "Main", BackgroundTransparency = 1, Size = UDim2.fromScale(1 / scale, 1 / scale), Visible = false }, gui)
new("UIScale", { Name = "Scale", Scale = scale }, main)
local RIGHT = Enum.TextXAlignment.Right
local bar = new("Frame", { Name = "Bar", BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -28, 0, 130), Size = UDim2.fromOffset(BAR_W, 520), Visible = false }, main)
local head = new("Frame", { Name = "Head", BackgroundTransparency = 1, Size = UDim2.new(1, -56, 0, 52) }, bar)
label(head, "Title", { Size = UDim2.new(1, 0, 0, 20), TextSize = 17, TextColor3 = T.Secondary, Text = "P O S S E S S I N G", TextXAlignment = RIGHT, TextStrokeTransparency = 0 })
label(head, "UnitName", { Position = UDim2.fromOffset(0, 18), Size = UDim2.new(1, 0, 0, 32), TextSize = 28, TextColor3 = T.Title, Text = "B L A D E S W O R N", TextXAlignment = RIGHT, TextStrokeTransparency = 0 })
-- The way out: a round slate button with a gold rim (Controllers/Possession fires Unpossess on it).
local exit = new("TextButton", { Name = "Release", AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.fromOffset(46, 46), BackgroundColor3 = T.Shade, BackgroundTransparency = 0.45, AutoButtonColor = true, Font = Enum.Font.GothamBold, Text = "X", TextSize = 22, TextColor3 = T.Title, ZIndex = 5 }, bar)
new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, exit)
new("UIStroke", { Color = T.Gold, Thickness = 2, Transparency = 0.15 }, exit)
local hp = image("ImageLabel", "HpBar", "bar", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromOffset(BAR_W, 58), Size = UDim2.new(1, 0, 0, 20) }, bar)
image("ImageLabel", "Fill", "bar_fill", { Size = UDim2.fromScale(1, 1), ImageColor3 = rgb(214, 72, 62) }, hp)
label(hp, "HpText", { Size = UDim2.fromScale(1, 1), FontFace = NUM, TextSize = 14, TextStrokeTransparency = 0, ZIndex = 2, Text = "100 / 100" })
local row = new("Frame", { Name = "Slots", BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 92), Size = UDim2.fromOffset(BAR_W, 4 * SLOT + 3 * 12) }, bar)
new("UIListLayout", { FillDirection = Enum.FillDirection.Vertical, Padding = UDim.new(0, 12), SortOrder = Enum.SortOrder.LayoutOrder, HorizontalAlignment = Enum.HorizontalAlignment.Right }, row)
for i, key in { "Q", "E", "R", "F" } do
	slot(row, key, i, if key == "F" then "BLOCK" else "ABILITY")
end
label(bar, "Hint", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromOffset(BAR_W, 92 + 4 * SLOT + 3 * 12 + 12), Size = UDim2.fromOffset(BAR_W, 80), TextSize = 15, TextColor3 = T.Secondary, Text = "", TextWrapped = true, TextXAlignment = RIGHT, TextYAlignment = Enum.TextYAlignment.Top, TextStrokeTransparency = 0 })

if recording then
	ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
end
local count = #gui:GetDescendants() + 1
print(`[bake_possession] StarterGui.Possession rebuilt: {count} instances`)
return count
