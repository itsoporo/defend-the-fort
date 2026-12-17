-- Authoring tool, not shipped: builds StarterGui.Reward (paste into the Studio command bar in Edit mode, then save the place).
-- The victory / unlock screen shown after a campaign win (src/client/Controllers/Reward.luau finds everything by name):
--   Reward.Dim, Reward.Content (UIScale Scale) .Rays, .Card (Banner, Stage, Halo, IconRing.Icon, NewTag, UnitName, Role, Stars.S1-3, Time, Continue)
-- Design box 900x600; the controller scales it to the viewport.

local StarterGui = game:GetService("StarterGui")
local ChangeHistoryService = game:GetService("ChangeHistoryService")

local rgb = Color3.fromRGB
local T = { Title = rgb(255, 226, 160), Body = rgb(232, 228, 218), Secondary = rgb(160, 166, 180), Gold = rgb(255, 196, 64), Shade = rgb(10, 12, 18), Slate = rgb(28, 34, 52), Dark = rgb(40, 28, 8) }
local SERIF, LABEL = Enum.Font.Antique, Enum.Font.FredokaOne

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
	local p = { Name = name, BackgroundTransparency = 1, Font = LABEL, TextColor3 = T.Body, TextSize = 24, Text = "", TextStrokeTransparency = 1 }
	for k, v in props do
		p[k] = v
	end
	return new("TextLabel", p, parent)
end

local recording = ChangeHistoryService:TryBeginRecording("Bake Reward")
local old = StarterGui:FindFirstChild("Reward")
if old then
	old:Destroy()
end
local gui = new("ScreenGui", { Name = "Reward", ResetOnSpawn = false, DisplayOrder = 60, IgnoreGuiInset = true, Enabled = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling }, StarterGui)
new("Frame", { Name = "Dim", BackgroundColor3 = rgb(6, 8, 14), BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }, gui)

local content = new("Frame", { Name = "Content", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(900, 600) }, gui)
new("UIScale", { Name = "Scale", Scale = 1 }, content)

-- Light rays behind the card: eight thin bars crossing at the icon, the whole frame rotates.
local rays = new("Frame", { Name = "Rays", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(450, 230), Size = UDim2.fromOffset(900, 900), ZIndex = 1 }, content)
for i = 0, 3 do
	local bar = new("Frame", { Name = "Ray" .. i, BackgroundColor3 = T.Gold, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.new(1, 0, 0, 46), Rotation = i * 45, BackgroundTransparency = 0 }, rays)
	new("UIGradient", { Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.5, 0.7), NumberSequenceKeypoint.new(1, 1) }) }, bar)
end

local card = new("Frame", { Name = "Card", BackgroundColor3 = rgb(255, 255, 255), AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(560, 590), ZIndex = 2 }, content)
new("UICorner", { CornerRadius = UDim.new(0, 18) }, card)
new("UIStroke", { Color = T.Gold, Thickness = 3, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, card)
new("UIScale", { Name = "Pop", Scale = 1 }, card)
new("UIGradient", { Rotation = 90, Color = ColorSequence.new(rgb(46, 54, 84), rgb(22, 26, 40)) }, card)

label(card, "Banner", { Position = UDim2.fromOffset(0, 18), Size = UDim2.new(1, 0, 0, 64), Font = SERIF, TextSize = 60, TextColor3 = T.Title, Text = "VICTORY", ZIndex = 3 })
label(card, "Stage", { Position = UDim2.fromOffset(0, 84), Size = UDim2.new(1, 0, 0, 28), TextSize = 22, TextColor3 = T.Secondary, Text = "", ZIndex = 3 })

local ring = new("Frame", { Name = "IconRing", BackgroundColor3 = rgb(16, 20, 32), AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 124), Size = UDim2.fromOffset(170, 170), ZIndex = 3 }, card)
new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, ring)
new("UIStroke", { Color = T.Gold, Thickness = 4 }, ring)
new("UIScale", { Name = "Pop", Scale = 1 }, ring)
new("ImageLabel", { Name = "Icon", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(0.82, 0.82), ZIndex = 4 }, ring)

label(card, "NewTag", { Position = UDim2.fromOffset(0, 304), Size = UDim2.new(1, 0, 0, 26), TextSize = 20, TextColor3 = T.Gold, Text = "NEW UNIT UNLOCKED", ZIndex = 3 })
label(card, "UnitName", { Position = UDim2.fromOffset(0, 328), Size = UDim2.new(1, 0, 0, 52), TextSize = 46, TextColor3 = T.Title, Text = "", ZIndex = 3 })
label(card, "Role", { Position = UDim2.fromOffset(0, 380), Size = UDim2.new(1, 0, 0, 24), TextSize = 20, TextColor3 = T.Secondary, Text = "", ZIndex = 3 })

local stars = new("Frame", { Name = "Stars", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 408), Size = UDim2.fromOffset(180, 40), ZIndex = 3 }, card)
new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Center, Padding = UDim.new(0, 8) }, stars)
for i = 1, 3 do
	local s = label(stars, "S" .. i, { Size = UDim2.fromOffset(50, 40), Font = Enum.Font.GothamBold, TextSize = 40, TextColor3 = rgb(70, 76, 96), Text = "\u{2605}", LayoutOrder = i, ZIndex = 4 })
	new("UIScale", { Name = "Pop", Scale = 1 }, s)
end
label(card, "Time", { Position = UDim2.fromOffset(0, 454), Size = UDim2.new(1, 0, 0, 26), TextSize = 20, TextColor3 = T.Secondary, Text = "", ZIndex = 3 })

local cont = new("TextButton", { Name = "Continue", AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -22), Size = UDim2.fromOffset(300, 64), BackgroundColor3 = T.Gold, AutoButtonColor = true, Font = LABEL, Text = "CONTINUE", TextSize = 30, TextColor3 = T.Dark, ZIndex = 5 }, card)
new("UICorner", { CornerRadius = UDim.new(0, 12) }, cont)
new("UIScale", { Name = "Pop", Scale = 1 }, cont)

if recording then
	ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
end
local count = #gui:GetDescendants() + 1
print(`[bake_reward] StarterGui.Reward rebuilt: {count} instances`)
return count
