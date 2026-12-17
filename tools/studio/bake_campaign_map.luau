-- Authoring tool, not shipped: builds StarterGui.CampaignMap (paste into the Studio command bar in Edit mode, then save the place).
-- The campaign MAP: the painted realm (assets/ui/art/campaign_map.png), a dotted trail through the stage nodes and a stage card.
-- src/client/Controllers/CampaignMap.luau finds everything by name:
--   CampaignMap.Content.Map | Trail.Seg<i>.D<k> | Nodes.<StageId> (Num, Pulse, Tag, Label) | Top (Back, Title, Slots.Slot1-3, Difficulty)
--   Card (Title, Blurb, Reward.Icon/Label, Stars.S1-3, Begin, Status)
-- Node positions come from Config/Campaign (design pixels of the 1280x720 painting), so the code and the bake agree.

local StarterGui = game:GetService("StarterGui")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ChangeHistoryService = game:GetService("ChangeHistoryService")

local Campaign = require(ReplicatedStorage.Shared.Config.Campaign)

local MAP_IMAGE = "rbxassetid://113308642422367"
local rgb = Color3.fromRGB
local T = { Title = rgb(255, 226, 160), Body = rgb(236, 232, 222), Secondary = rgb(170, 176, 190), Gold = rgb(255, 196, 64), Shade = rgb(10, 12, 18), Slate = rgb(26, 32, 50), Dark = rgb(40, 28, 8) }
local COND, SERIF = Enum.Font.Oswald, Enum.Font.Antique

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
	local p = { Name = name, BackgroundTransparency = 1, Font = COND, TextColor3 = T.Body, TextSize = 22, Text = "", TextStrokeTransparency = 1 }
	for k, v in props do
		p[k] = v
	end
	return new("TextLabel", p, parent)
end

local function button(parent: Instance, name: string, text: string, props: { [string]: any })
	local p = { Name = name, BackgroundColor3 = T.Slate, BackgroundTransparency = 0.05, AutoButtonColor = true, Font = COND, Text = text, TextSize = 24, TextColor3 = T.Title, TextStrokeTransparency = 1 }
	for k, v in props do
		p[k] = v
	end
	local b = new("TextButton", p, parent)
	new("UICorner", { CornerRadius = UDim.new(0, 8) }, b)
	new("UIStroke", { Name = "Rim", Color = T.Gold, Thickness = 2, Transparency = 0.4, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, b)
	new("UIScale", { Name = "Pop", Scale = 1 }, b)
	return b
end

local recording = ChangeHistoryService:TryBeginRecording("Bake CampaignMap")
local old = StarterGui:FindFirstChild("CampaignMap")
if old then
	old:Destroy()
end
local gui = new("ScreenGui", { Name = "CampaignMap", ResetOnSpawn = false, DisplayOrder = 55, IgnoreGuiInset = true, Enabled = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling }, StarterGui)
new("Frame", { Name = "Backdrop", BackgroundColor3 = rgb(8, 10, 16), Size = UDim2.fromScale(1, 1) }, gui)
local content = new("Frame", { Name = "Content", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(1280, 720), ClipsDescendants = true }, gui)
new("UIScale", { Name = "Scale", Scale = 1 }, content)
new("ImageLabel", { Name = "Map", BackgroundTransparency = 1, Image = MAP_IMAGE, Size = UDim2.fromScale(1, 1), ZIndex = 1 }, content)
-- darken the corners so the cards and bar sit on calm ground
local vignette = new("Frame", { Name = "Vignette", BackgroundColor3 = rgb(6, 8, 14), Size = UDim2.fromScale(1, 1), ZIndex = 2, Active = false }, content)
new("UIGradient", { Rotation = 90, Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(0.16, 1), NumberSequenceKeypoint.new(0.66, 1), NumberSequenceKeypoint.new(1, 0.25) }) }, vignette)

-- Trail: a Catmull-Rom curve through the node centres, one small dot every 17 px, grouped per segment so the controller can colour
-- the part of the road that is behind you.
local pts: { Vector2 } = {}
for _, s in Campaign.Stages do
	table.insert(pts, Vector2.new(s.at[1], s.at[2]))
end
local function cr(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, t: number): Vector2
	local t2, t3 = t * t, t * t * t
	return 0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 + (-p0 + 3 * p1 - 3 * p2 + p3) * t3)
end
local trail = new("Frame", { Name = "Trail", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 3 }, content)
for i = 1, #pts - 1 do
	local seg = new("Folder", { Name = "Seg" .. i }, trail)
	local p0, p1, p2, p3 = pts[math.max(i - 1, 1)], pts[i], pts[i + 1], pts[math.min(i + 2, #pts)]
	local last, acc, k = p1, 0, 0
	for step = 1, 200 do
		local p = cr(p0, p1, p2, p3, step / 200)
		acc += (p - last).Magnitude
		last = p
		if acc >= 17 and (p - p2).Magnitude > 40 and (p - p1).Magnitude > 40 then
			acc = 0
			k += 1
			local d = new("Frame", { Name = "D" .. k, BackgroundColor3 = T.Gold, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(p.X, p.Y), Size = UDim2.fromOffset(9, 9) }, seg)
			new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, d)
			new("UIStroke", { Color = T.Shade, Thickness = 1.5, Transparency = 0.2 }, d)
		end
	end
end

-- Nodes
local nodes = new("Frame", { Name = "Nodes", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 4 }, content)
for i, s in Campaign.Stages do
	local size = if s.boss then 92 else 72
	local n = new("TextButton", { Name = s.id, BackgroundColor3 = T.Slate, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(s.at[1], s.at[2]), Size = UDim2.fromOffset(size, size), Text = "", AutoButtonColor = false, ZIndex = 5 }, nodes)
	new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, n)
	new("UIStroke", { Name = "Rim", Color = if s.boss then rgb(226, 72, 66) else T.Gold, Thickness = 4, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, n)
	new("UIScale", { Name = "Pop", Scale = 1 }, n)
	-- pulse ring for the stage you are on now
	local pulse = new("Frame", { Name = "Pulse", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1, 1), Visible = false, ZIndex = 4 }, n)
	new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, pulse)
	new("UIStroke", { Color = T.Gold, Thickness = 5, Transparency = 0.1 }, pulse)
	label(n, "Num", { Size = UDim2.fromScale(1, 1), Font = Enum.Font.GothamBold, TextSize = if s.boss then 40 else 32, TextColor3 = T.Title, Text = if s.tutorial then "T" elseif s.boss then "\u{2620}" else tostring(i - 1), ZIndex = 6 })
	label(n, "Tag", { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 0, -8), Size = UDim2.fromOffset(130, 24), TextSize = 20, TextColor3 = T.Dark, BackgroundTransparency = 0, BackgroundColor3 = T.Gold, Text = "START HERE", Visible = false, ZIndex = 7 })
	new("UICorner", { CornerRadius = UDim.new(0, 6) }, n.Tag)
	local name = label(n, "Label", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 1, 8), Size = UDim2.fromOffset(190, 28), TextSize = 21, TextColor3 = T.Title, BackgroundTransparency = 0.25, BackgroundColor3 = T.Shade, Text = string.upper(s.name), ZIndex = 7 })
	new("UICorner", { CornerRadius = UDim.new(0, 6) }, name)
end

-- Top bar
local top = new("Frame", { Name = "Top", BackgroundColor3 = T.Shade, BackgroundTransparency = 0.25, Size = UDim2.new(1, 0, 0, 66), ZIndex = 10 }, content)
new("UIGradient", { Rotation = 90, Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 0.7) }) }, top)
button(top, "Back", "BACK", { Position = UDim2.fromOffset(18, 11), Size = UDim2.fromOffset(120, 44), ZIndex = 11 })
label(top, "Title", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, -170, 0.5, 0), Size = UDim2.fromOffset(300, 50), Font = SERIF, TextSize = 40, TextColor3 = T.Title, Text = "THE REALM", ZIndex = 11 })
local slots = new("Frame", { Name = "Slots", BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -18, 0, 8), Size = UDim2.fromOffset(640, 50), ZIndex = 11 }, top)
new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Right, Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, slots)
for i = 1, 3 do
	button(slots, "Slot" .. i, "SLOT " .. i, { LayoutOrder = i, Size = UDim2.fromOffset(150, 50), TextSize = 17, TextWrapped = true, ZIndex = 12 })
end
button(slots, "Difficulty", "NEW GAME: MEDIUM", { LayoutOrder = 4, Size = UDim2.fromOffset(170, 50), TextSize = 17, TextWrapped = true, ZIndex = 12 })

-- Stage card
local card = new("Frame", { Name = "Card", BackgroundColor3 = rgb(16, 20, 32), BackgroundTransparency = 0.08, AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -16), Size = UDim2.fromOffset(640, 150), ZIndex = 10 }, content)
new("UICorner", { CornerRadius = UDim.new(0, 12) }, card)
new("UIStroke", { Color = T.Gold, Thickness = 2, Transparency = 0.2, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, card)
label(card, "Title", { Position = UDim2.fromOffset(22, 12), Size = UDim2.fromOffset(400, 38), Font = SERIF, TextSize = 34, TextColor3 = T.Title, TextXAlignment = Enum.TextXAlignment.Left, Text = "", ZIndex = 11 })
label(card, "Blurb", { Position = UDim2.fromOffset(22, 52), Size = UDim2.fromOffset(390, 48), TextSize = 19, TextColor3 = T.Secondary, TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, Text = "", ZIndex = 11 })
local reward = new("Frame", { Name = "Reward", BackgroundTransparency = 1, Position = UDim2.fromOffset(22, 102), Size = UDim2.fromOffset(300, 40), ZIndex = 11 }, card)
new("ImageLabel", { Name = "Icon", BackgroundTransparency = 1, Size = UDim2.fromOffset(38, 38), ZIndex = 12 }, reward)
label(reward, "Label", { Position = UDim2.fromOffset(46, 0), Size = UDim2.fromOffset(250, 38), TextSize = 20, TextColor3 = T.Gold, TextXAlignment = Enum.TextXAlignment.Left, Text = "", ZIndex = 12 })
local stars = new("Frame", { Name = "Stars", BackgroundTransparency = 1, Position = UDim2.fromOffset(430, 14), Size = UDim2.fromOffset(180, 36), ZIndex = 11 }, card)
new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6), HorizontalAlignment = Enum.HorizontalAlignment.Right }, stars)
for i = 1, 3 do
	label(stars, "S" .. i, { Size = UDim2.fromOffset(40, 36), Font = Enum.Font.GothamBold, TextSize = 34, TextColor3 = rgb(70, 76, 96), Text = "\u{2605}", LayoutOrder = i, ZIndex = 12 })
end
button(card, "Begin", "BEGIN", { AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -18, 1, -16), Size = UDim2.fromOffset(200, 64), TextSize = 32, TextColor3 = T.Dark, BackgroundColor3 = T.Gold, BackgroundTransparency = 0, ZIndex = 12 })
label(card, "Status", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -18, 0, 58), Size = UDim2.fromOffset(200, 24), TextSize = 17, TextColor3 = rgb(230, 120, 110), TextXAlignment = Enum.TextXAlignment.Right, Text = "", ZIndex = 12 })

if recording then
	ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
end
local count = #gui:GetDescendants() + 1
print(`[bake_campaign_map] StarterGui.CampaignMap rebuilt: {count} instances`)
return count
