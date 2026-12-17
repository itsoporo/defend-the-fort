-- Authoring tool, not shipped: builds StarterGui.Menu (paste into the Studio command bar in Edit mode, then save the place).
-- The main menu shown until a match starts (src/client/Controllers/Menu.luau finds everything by name).
--   Menu.Main.Modes.<Mode>   one big button per Config/Match mode (Locked ones show a SOON tag)
--   Menu.Main.Setup          Heading, Diff.<Easy|Medium|Hard|Insane>, Fog (toggle), Start
-- Laid out in 1280x720 design pixels; the controller sets Main.Scale / Main.Size from the viewport (phone first).

local StarterGui = game:GetService("StarterGui")
local ChangeHistoryService = game:GetService("ChangeHistoryService")

local rgb = Color3.fromRGB
local T = { Title = rgb(255, 226, 160), Body = rgb(232, 228, 218), Secondary = rgb(160, 166, 180), Gold = rgb(255, 214, 110), Shade = rgb(10, 12, 18), Slate = rgb(28, 32, 44) }
local CARD = { id = "rbxassetid://101057787791612", slice = Rect.new(20, 20, 76, 76) }
local SERIF = Enum.Font.Antique

local function new(class: string, props: { [string]: any }?, parent: Instance?): any
	local inst: any = Instance.new(class)
	if inst:IsA("GuiObject") then
		inst.BorderSizePixel = 0
	end
	for k, v in props or {} do
		inst[k] = v
	end
	inst.Parent = parent
	return inst
end

local function label(parent: Instance, name: string, props: { [string]: any })
	local p = { Name = name, BackgroundTransparency = 1, Font = SERIF, TextColor3 = T.Body, TextSize = 24, Text = "", TextStrokeColor3 = T.Shade, TextStrokeTransparency = 0.35 }
	for k, v in props do
		p[k] = v
	end
	return new("TextLabel", p, parent)
end

local function button(parent: Instance, name: string, text: string, props: { [string]: any })
	local p = { Name = name, BackgroundColor3 = T.Slate, BackgroundTransparency = 0.1, AutoButtonColor = true, Font = SERIF, Text = text, TextSize = 30, TextColor3 = T.Title, TextStrokeColor3 = T.Shade, TextStrokeTransparency = 0.3 }
	for k, v in props do
		p[k] = v
	end
	local b = new("TextButton", p, parent)
	new("UICorner", { CornerRadius = UDim.new(0, 10) }, b)
	new("UIStroke", { Name = "Rim", Color = T.Gold, Thickness = 2, Transparency = 0.35 }, b)
	return b
end

local recording = ChangeHistoryService:TryBeginRecording("Bake Menu")
local old = StarterGui:FindFirstChild("Menu")
if old then
	old:Destroy()
end
local gui = new("ScreenGui", { Name = "Menu", ResetOnSpawn = false, DisplayOrder = 50, IgnoreGuiInset = true, ZIndexBehavior = Enum.ZIndexBehavior.Sibling }, StarterGui)

local back = new("Frame", { Name = "Backdrop", BackgroundColor3 = rgb(14, 16, 26), Size = UDim2.fromScale(1, 1) }, gui)
new("UIGradient", { Rotation = 90, Color = ColorSequence.new(rgb(38, 46, 74), rgb(10, 12, 18)) }, back)

local main = new("Frame", { Name = "Main", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }, gui)
new("UIScale", { Name = "Scale", Scale = 1 }, main)

label(main, "Title", { Position = UDim2.fromOffset(80, 50), Size = UDim2.fromOffset(700, 80), Font = Enum.Font.Antique, TextSize = 76, TextColor3 = T.Title, TextXAlignment = Enum.TextXAlignment.Left, TextStrokeTransparency = 0, Text = "BLOX WARS" })
label(main, "Tagline", { Position = UDim2.fromOffset(84, 128), Size = UDim2.fromOffset(700, 30), TextSize = 24, TextColor3 = T.Secondary, TextXAlignment = Enum.TextXAlignment.Left, Text = "Oathbound against Gravemark. Hold the Heart." })

local modes = new("Frame", { Name = "Modes", BackgroundTransparency = 1, Position = UDim2.fromOffset(80, 190), Size = UDim2.fromOffset(400, 430) }, main)
new("UIListLayout", { Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder }, modes)
for i, m in { { "Skirmish", "SKIRMISH" }, { "TwoVsTwo", "2 VS 2" }, { "Campaign", "CAMPAIGN" }, { "Custom", "CUSTOM ARENA" }, { "Ranked", "RANKED" } } do
	local b = button(modes, m[1], m[2], { LayoutOrder = i, Size = UDim2.new(1, 0, 0, 72), TextXAlignment = Enum.TextXAlignment.Left })
	new("UIPadding", { PaddingLeft = UDim.new(0, 24) }, b)
	label(b, "Tag", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -16, 0.5, 0), Size = UDim2.fromOffset(90, 26), TextSize = 20, TextColor3 = T.Secondary, TextXAlignment = Enum.TextXAlignment.Right, Text = "" })
end

local setup = new("ImageLabel", { Name = "Setup", BackgroundTransparency = 1, Image = CARD.id, ScaleType = Enum.ScaleType.Slice, SliceCenter = CARD.slice, SliceScale = 0.9, Position = UDim2.fromOffset(540, 190), Size = UDim2.fromOffset(660, 430) }, main)
label(setup, "Heading", { Position = UDim2.fromOffset(36, 28), Size = UDim2.fromOffset(580, 40), TextSize = 36, TextColor3 = T.Title, TextXAlignment = Enum.TextXAlignment.Left, Text = "SKIRMISH" })
label(setup, "Blurb", { Position = UDim2.fromOffset(36, 72), Size = UDim2.fromOffset(588, 54), TextSize = 22, TextColor3 = T.Secondary, TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, Text = "" })
label(setup, "DiffLabel", { Position = UDim2.fromOffset(36, 140), Size = UDim2.fromOffset(300, 28), TextSize = 22, TextColor3 = T.Secondary, TextXAlignment = Enum.TextXAlignment.Left, Text = "OPPONENT" })
local diff = new("Frame", { Name = "Diff", BackgroundTransparency = 1, Position = UDim2.fromOffset(36, 172), Size = UDim2.fromOffset(588, 64) }, setup)
new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder }, diff)
for i, d in { "Easy", "Medium", "Hard", "Insane" } do
	button(diff, d, string.upper(d), { LayoutOrder = i, Size = UDim2.new(0.25, -8, 1, 0), TextSize = 24 })
end
local fog = button(setup, "Fog", "FOG OF WAR: ON", { Position = UDim2.fromOffset(36, 256), Size = UDim2.fromOffset(300, 56), TextSize = 22 })
fog.Rim.Transparency = 0.6
button(setup, "Start", "START BATTLE", { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -32), Size = UDim2.fromOffset(588, 84), TextSize = 40, BackgroundColor3 = rgb(86, 62, 20) }).Rim.Transparency = 0
label(setup, "Status", { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -122), Size = UDim2.fromOffset(588, 26), TextSize = 20, TextColor3 = rgb(230, 120, 110), Text = "" })

if recording then
	ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
end
local count = #gui:GetDescendants() + 1
print(`[bake_menu] StarterGui.Menu rebuilt: {count} instances`)
return count
