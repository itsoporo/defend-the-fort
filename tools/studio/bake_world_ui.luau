-- Authoring tool, not shipped: builds the world-space UI prototypes the client clones, in
-- ReplicatedStorage.Assets.Templates (place content, not in git; the owner's HealthBar / HealthTick are left alone):
--   OrderMarker   Part > SurfaceGui "Ring" > Frame "Disc" > UIStroke "Rim"; BillboardGui "Arrow" > Frames Stem, HeadL, HeadR
--                 (src/client/Input/MoveFx: the arrow-into-circle effect on a move / attack order)
--   WaypointNode  Part > BillboardGui "Node" > Frame "Disc" > TextLabel "Number"   (src/client/Input/Waypoints)
--   HpBar         BillboardGui: Top (name / level, copied from the owner's HealthBar when it exists) and Bar, a dark bevelled
--                 frame with Segments > Proto (Chip, Fill), Flash, Pip     (src/client/Render/Overlays: segmented health bars)
-- Paste into the Studio command bar in Edit mode, then save the place. Re-running replaces only these three.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ChangeHistoryService = game:GetService("ChangeHistoryService")

local rgb = Color3.fromRGB
local SHADE, GOLD, RED, CHIP = rgb(10, 12, 18), rgb(255, 226, 160), rgb(214, 72, 62), rgb(236, 226, 204)

local function new(class: string, props: { [string]: any }, parent: Instance?): any
	local inst: any = Instance.new(class)
	if inst:IsA("GuiObject") then
		inst.BorderSizePixel = 0
	end
	for key, value in props do
		inst[key] = value
	end
	inst.Parent = parent
	return inst
end

local function groundPart(name: string, size: Vector3): Part
	return new("Part", { Name = name, Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false, Transparency = 1, Size = size }, nil)
end

local function orderMarker(): Part
	local part = groundPart("OrderMarker", Vector3.new(7, 0.1, 7))
	local ring = new("SurfaceGui", { Name = "Ring", Face = Enum.NormalId.Top, SizingMode = Enum.SurfaceGuiSizingMode.FixedSize, CanvasSize = Vector2.new(256, 256), LightInfluence = 0, AlwaysOnTop = false }, part)
	local disc = new("Frame", { Name = "Disc", Size = UDim2.fromScale(1, 1), BackgroundColor3 = rgb(255, 255, 255), BackgroundTransparency = 0.78 }, ring)
	new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, disc)
	new("UIStroke", { Name = "Rim", Color = rgb(255, 255, 255), Thickness = 10, Transparency = 0.25 }, disc)
	-- Arrow pointing down on a 36 x 48 canvas, tip at (18, 46): a stem and two arms of the head.
	local arrow = new("BillboardGui", { Name = "Arrow", Size = UDim2.fromOffset(36, 48), AlwaysOnTop = true, LightInfluence = 0, Enabled = false, ResetOnSpawn = false, MaxDistance = 600 }, part)
	new("Frame", { Name = "Stem", Position = UDim2.fromOffset(14, 0), Size = UDim2.fromOffset(8, 32), BackgroundColor3 = rgb(255, 255, 255) }, arrow)
	new("Frame", { Name = "HeadL", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(11.6, 38.3), Size = UDim2.fromOffset(8, 22), Rotation = -40, BackgroundColor3 = rgb(255, 255, 255) }, arrow)
	new("Frame", { Name = "HeadR", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(24.4, 38.3), Size = UDim2.fromOffset(8, 22), Rotation = 40, BackgroundColor3 = rgb(255, 255, 255) }, arrow)
	return part
end

local function waypointNode(): Part
	local part = groundPart("WaypointNode", Vector3.new(1, 1, 1))
	local gui = new("BillboardGui", { Name = "Node", Size = UDim2.fromOffset(34, 34), AlwaysOnTop = true, LightInfluence = 0, MaxDistance = 600, ResetOnSpawn = false }, part)
	local disc = new("Frame", { Name = "Disc", Size = UDim2.fromScale(1, 1), BackgroundColor3 = SHADE, BackgroundTransparency = 0.1 }, gui)
	new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, disc)
	new("UIStroke", { Color = GOLD, Thickness = 2.5 }, disc)
	new("TextLabel", { Name = "Number", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Font = Enum.Font.GothamBold, TextSize = 18, TextColor3 = GOLD, Text = "1" }, disc)
	return part
end

local function hpBar(templates: Instance): BillboardGui
	local gui = new("BillboardGui", { Name = "HpBar", Size = UDim2.fromOffset(60, 30), AlwaysOnTop = true, LightInfluence = 0, MaxDistance = 300, ResetOnSpawn = false, Enabled = false }, nil)
	local owners = templates:FindFirstChild("HealthBar")
	local ownerTop = owners and owners:FindFirstChild("Top")
	if ownerTop then
		ownerTop:Clone().Parent = gui
	else
		local top = new("Frame", { Name = "Top", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 1), Size = UDim2.new(1, 0, 0, 14) }, gui)
		for _, name in { "UnitName", "Level" } do
			new("TextLabel", { Name = name, BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Font = Enum.Font.SpecialElite, TextSize = 14, TextColor3 = rgb(255, 255, 255), TextStrokeTransparency = 0.4, Text = "" }, top)
		end
	end
	-- The frame: dark, bevelled (lighter top edge, black rim), a diamond in the team colour on its left end.
	local frame = new("Frame", { Name = "Bar", AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -2), Size = UDim2.new(1, 0, 0, 12), BackgroundColor3 = rgb(40, 34, 34) }, gui)
	new("UIStroke", { Color = rgb(6, 4, 6), Thickness = 2, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, frame)
	new("UIGradient", { Rotation = 90, Color = ColorSequence.new(rgb(86, 76, 72), rgb(22, 18, 20)) }, frame)
	new("Frame", { Name = "Shine", Position = UDim2.fromOffset(2, 1), Size = UDim2.new(1, -4, 0, 1), BackgroundColor3 = rgb(255, 255, 255), BackgroundTransparency = 0.8, ZIndex = 3 }, frame)
	local segments = new("Frame", { Name = "Segments", BackgroundTransparency = 1, Position = UDim2.fromOffset(2, 2), Size = UDim2.new(1, -4, 1, -4) }, frame)
	local proto = new("Frame", { Name = "Proto", BackgroundTransparency = 1, Size = UDim2.new(0.1, -1, 1, 0), Visible = false }, segments)
	new("Frame", { Name = "Chip", Size = UDim2.fromScale(1, 1), BackgroundColor3 = CHIP, ZIndex = 1 }, proto)
	local fill = new("Frame", { Name = "Fill", Size = UDim2.fromScale(1, 1), BackgroundColor3 = RED, ZIndex = 2 }, proto)
	new("UIGradient", { Rotation = 90, Color = ColorSequence.new(rgb(255, 255, 255), rgb(150, 150, 150)) }, fill) -- tints the segment colour: light top, darker bottom
	new("Frame", { Name = "Flash", Size = UDim2.fromScale(1, 1), BackgroundColor3 = rgb(255, 255, 255), BackgroundTransparency = 1, ZIndex = 5 }, frame)
	local pip = new("Frame", { Name = "Pip", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0, 0.5), Size = UDim2.fromOffset(11, 11), Rotation = 45, BackgroundColor3 = rgb(255, 255, 255), ZIndex = 6 }, frame)
	new("UIStroke", { Color = rgb(6, 4, 6), Thickness = 1.5 }, pip)
	return gui
end

local recording = ChangeHistoryService:TryBeginRecording("Bake world UI")

local assets = ReplicatedStorage:FindFirstChild("Assets") or new("Folder", { Name = "Assets" }, ReplicatedStorage)
local templates = assets:FindFirstChild("Templates") or new("Folder", { Name = "Templates" }, assets)
for _, name in { "OrderMarker", "WaypointNode", "HpBar" } do
	local old = templates:FindFirstChild(name)
	if old then
		old:Destroy()
	end
end
orderMarker().Parent = templates
waypointNode().Parent = templates
hpBar(templates).Parent = templates

if recording then
	ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
end
print("[bake_world_ui] OrderMarker, WaypointNode, HpBar baked into ReplicatedStorage.Assets.Templates")
return true
