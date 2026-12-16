--!strict
-- Authoring tool, not shipped: builds StarterGui.Powers (the overseer power bar, its tooltip and the
-- targeting hint) as real instances. Paste into the Studio command bar in Edit mode, like
-- bake_hud.luau (see README.md). Replaces an existing StarterGui.Powers.
-- src/client/Controllers/Powers.luau finds everything by name and never creates UI.
-- Art: assets/ui/manifest.json, copied into IMG below (re-copy when the manifest changes).
-- bg_powers / bg_tooltip / icon_power_<id> are used when present; otherwise the frame art, and the
-- power icons fall back to one frame of that power's flipbook sheet (src/client/Vfx/Assets.luau).
-- Sizes are the desktop layout at 1080p; the runtime UIScale shrinks it for small screens and phones.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")
local ChangeHistoryService = game:GetService("ChangeHistoryService")

local Powers = require(ReplicatedStorage.Shared.Config.Powers)

local rgb = Color3.fromRGB
local T = { -- mirrors src/client/UI/Theme.luau
	Title = rgb(255, 226, 160), Body = rgb(232, 228, 218), Secondary = rgb(160, 166, 180),
	Mana = rgb(120, 180, 255), Shade = rgb(10, 12, 18),
}
-- assets/ui/manifest.json. scale = SliceScale.
local IMG: { [string]: { id: string, slice: Rect?, scale: number? } } = {
	panel = { id = "rbxassetid://108089947272825", slice = Rect.new(56, 56, 136, 136), scale = 0.5 },
	card = { id = "rbxassetid://101057787791612", slice = Rect.new(20, 20, 76, 76), scale = 0.6 },
	plate = { id = "rbxassetid://119045976782730", slice = Rect.new(22, 22, 170, 42), scale = 0.5 },
	slot = { id = "rbxassetid://108359318202432", slice = Rect.new(20, 20, 76, 76), scale = 0.7 },
	bar = { id = "rbxassetid://92667662975528", slice = Rect.new(12, 12, 84, 20), scale = 0.4 },
	icon_mana = { id = "rbxassetid://115691024659083" },
	-- bg_powers = { id = ..., slice = ..., scale = ... },  bg_tooltip = ...,  icon_power_Strike = { id = ... },  icon_power_Strike_Oathbound = { id = ... }
	icon_power_Strike = { id = "rbxassetid://130417748366756" },
	icon_power_Rally = { id = "rbxassetid://74608715078373" },
	icon_power_Mend = { id = "rbxassetid://117974635298630" },
	icon_power_Strike_Oathbound = { id = "rbxassetid://130417748366756" },
	icon_power_Rally_Oathbound = { id = "rbxassetid://74608715078373" },
	icon_power_Mend_Oathbound = { id = "rbxassetid://117974635298630" },
	icon_power_Strike_Gravemark = { id = "rbxassetid://105466360546460" },
	icon_power_Rally_Gravemark = { id = "rbxassetid://96150613500940" },
	icon_power_Mend_Gravemark = { id = "rbxassetid://115251558779699" },
}
-- One 128 px cell of an 8x8 flipbook sheet, used while icon_power_<id> is missing.
local FALLBACK_ICON = {
	Strike = { id = "rbxassetid://71559567877578", cell = 2 }, -- lightning_strike
	Rally = { id = "rbxassetid://83232921208654", cell = 22 }, -- arcane_ring (tinted per faction at runtime)
	Mend = { id = "rbxassetid://120382187759120", cell = 30 }, -- heal_motes
}
local SERIF, MONO = Enum.Font.Antique, Enum.Font.RobotoMono
local SLOT, GAP, PAD = 100, 10, 14
local BAR_W = #Powers.Order * (SLOT + GAP) - GAP + 2 * PAD
local BAR_H = 22 + SLOT + PAD -- plate band on top, slots, bottom rim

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

-- ImageLabel / ImageButton showing manifest image `key` (or `fallback` when the key is absent), 9-sliced when it has a rect.
local function image(class: string, name: string, key: string, fallback: string?, props: { [string]: any }?, parent: Instance?)
	local def = IMG[key] or IMG[fallback or ""]
	local i = new(class, { Name = name, BackgroundTransparency = 1, Image = def.id })
	if def.slice then
		i.ScaleType, i.SliceCenter, i.SliceScale = Enum.ScaleType.Slice, def.slice, def.scale or 0.5
	end
	for k, v in props or {} do
		i[k] = v
	end
	i.Parent = parent
	return i
end

local function label(parent: Instance?, name: string, props: { [string]: any }?)
	local l = new("TextLabel", { Name = name, BackgroundTransparency = 1, Font = SERIF, TextColor3 = T.Body, TextSize = 14, Text = "", TextStrokeColor3 = T.Shade, TextStrokeTransparency = 0.4 })
	for k, v in props or {} do
		l[k] = v
	end
	l.Parent = parent
	return l
end

local function spaced(text: string): string
	return (string.gsub(string.upper(text), "(.)", "%1 "):gsub(" $", ""))
end

local function icon(parent: Instance, id: string, props: { [string]: any })
	local art = IMG["icon_power_" .. id]
	local i = new("ImageLabel", { Name = "Icon", BackgroundTransparency = 1, ScaleType = Enum.ScaleType.Fit }, parent)
	if art then
		i.Image = art.id
	else
		local f = FALLBACK_ICON[id]
		i.Image = f.id
		i.ImageRectOffset = Vector2.new(f.cell % 8, f.cell // 8) * 128
		i.ImageRectSize = Vector2.new(128, 128)
	end
	-- Per-faction art (icon_power_<id>_<faction>): the client swaps it in for the local player's faction.
	for _, faction in { "Oathbound", "Gravemark" } do
		local fa = IMG[`icon_power_{id}_{faction}`]
		if fa then
			i:SetAttribute("Image_" .. faction, fa.id)
		end
	end
	for k, v in props do
		i[k] = v
	end
	return i
end

-- One power slot: icon, hotkey badge, big mana cost, cooldown wipe with seconds, "no mana" reason.
local function slot(parent: Instance, id: string, order: number)
	local def = Powers.Defs[id]
	local b = image("ImageButton", id, "slot", nil, { LayoutOrder = order, Size = UDim2.fromOffset(SLOT, SLOT), AutoButtonColor = true }, parent)
	icon(b, id, { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 7), Size = UDim2.fromOffset(62, 62) })
	-- Cooldown: dark wipe over the icon, drained from the top as the power recharges, plus seconds left.
	local wipe = new("Frame", { Name = "Cooldown", AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 5, 1, -5), Size = UDim2.new(1, -10, 1, -10), BackgroundColor3 = T.Shade, BackgroundTransparency = 0.3, Visible = false, ZIndex = 2 }, b)
	new("UICorner", { CornerRadius = UDim.new(0, 6) }, wipe)
	label(b, "CooldownLabel", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 18), Size = UDim2.fromOffset(SLOT, 36), Font = MONO, TextSize = 32, TextColor3 = T.Body, TextStrokeTransparency = 0.1, Text = "35", Visible = false, ZIndex = 3 })
	label(b, "Reason", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 52), Size = UDim2.new(1, -8, 0, 16), TextSize = 13, TextColor3 = rgb(255, 110, 100), TextStrokeTransparency = 0.1, Text = "NO MANA", Visible = false, ZIndex = 3 })
	local key = label(b, "Hotkey", { Position = UDim2.fromOffset(6, 6), Size = UDim2.fromOffset(22, 22), BackgroundColor3 = T.Shade, BackgroundTransparency = 0.15, Font = MONO, TextSize = 16, TextColor3 = T.Title, Text = def.hotkey, ZIndex = 4 })
	new("UICorner", { CornerRadius = UDim.new(0, 4) }, key)
	-- Cost chip along the bottom: crystal + a big number.
	local chip = image("ImageLabel", "Cost", "bar", nil, { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -5), Size = UDim2.fromOffset(70, 26), ZIndex = 4 }, b)
	image("ImageLabel", "ManaIcon", "icon_mana", nil, { Position = UDim2.fromOffset(6, 3), Size = UDim2.fromOffset(20, 20), ZIndex = 4 }, chip)
	label(chip, "ManaLabel", { Position = UDim2.fromOffset(28, 0), Size = UDim2.new(1, -32, 1, 0), Font = MONO, TextSize = 21, TextColor3 = T.Mana, TextStrokeTransparency = 0.2, TextXAlignment = Enum.TextXAlignment.Left, Text = tostring(def.mana), ZIndex = 4 })
	-- Gold outline while targeting this power (an outline, so the icon stays visible).
	local activeFrame = new("Frame", { Name = "ActiveFrame", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Visible = false, ZIndex = 5 }, b)
	new("UICorner", { CornerRadius = UDim.new(0, 8) }, activeFrame)
	new("UIStroke", { Color = T.Title, Thickness = 3 }, activeFrame)
	return b
end

local function build(gui: ScreenGui)
	local root = new("Frame", { Name = "Root", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }, gui)
	-- The runtime parks the bar above the HUD's centre cluster (stance / army / minimap).
	local bar = image("ImageLabel", "Bar", "bg_powers", "panel", { Active = true, AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -140), Size = UDim2.fromOffset(BAR_W, BAR_H) }, root)
	new("UIScale", { Name = "Scale" }, bar)
	local at = { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0, 2), Size = UDim2.fromOffset(176, 24) }
	image("ImageLabel", "Plate", "plate", nil, at, bar)
	label(bar, "Header", { AnchorPoint = at.AnchorPoint, Position = at.Position, Size = at.Size, Text = spaced("Overseer"), TextColor3 = T.Title, TextSize = 13, ZIndex = 2 })
	local slots = new("Frame", { Name = "Slots", BackgroundTransparency = 1, Position = UDim2.fromOffset(PAD, 22), Size = UDim2.new(1, -2 * PAD, 0, SLOT) }, bar)
	new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, GAP), SortOrder = Enum.SortOrder.LayoutOrder }, slots)
	for i, id in Powers.Order do
		slot(slots, id, i)
	end

	-- Targeting hint, just above the bar. Not Active: it never eats clicks.
	local hint = image("ImageLabel", "Hint", "card", nil, { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -(140 + BAR_H + 8)), Size = UDim2.fromOffset(0, 32), AutomaticSize = Enum.AutomaticSize.X, Visible = false }, root)
	new("UIPadding", { PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 14) }, hint)
	label(hint, "Label", { Size = UDim2.new(0, 0, 1, 0), AutomaticSize = Enum.AutomaticSize.X, TextSize = 16, Text = "Click to cast \u{2014} Right-click / Esc to cancel" })
	new("UIScale", { Name = "Scale" }, hint)

	-- Tooltip pinned above the hovered slot: icon, name, big cost, effect lines, cooldown, hotkey.
	local tip = image("ImageLabel", "Tooltip", "bg_tooltip", "card", { Size = UDim2.fromOffset(300, 0), AutomaticSize = Enum.AutomaticSize.Y, ZIndex = 20, Visible = false }, root)
	new("UIPadding", { PaddingTop = UDim.new(0, 12), PaddingBottom = UDim.new(0, 12), PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 14) }, tip)
	new("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, tip)
	local top = new("Frame", { Name = "Top", LayoutOrder = 1, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 44), ZIndex = 20 }, tip)
	icon(top, Powers.Order[1], { Size = UDim2.fromOffset(44, 44), ZIndex = 20 })
	label(top, "Header", { Position = UDim2.fromOffset(52, 0), Size = UDim2.new(1, -130, 0, 24), TextSize = 19, TextColor3 = T.Title, TextXAlignment = Enum.TextXAlignment.Left, Text = "STORMCALL", ZIndex = 20 })
	label(top, "Kind", { Position = UDim2.fromOffset(52, 24), Size = UDim2.new(1, -130, 0, 18), TextSize = 13, TextColor3 = T.Secondary, TextXAlignment = Enum.TextXAlignment.Left, Text = "Overseer power", ZIndex = 20 })
	image("ImageLabel", "ManaIcon", "icon_mana", nil, { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -46, 0.5, 0), Size = UDim2.fromOffset(26, 26), ZIndex = 20 }, top)
	label(top, "ManaLabel", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, 0, 0.5, 0), Size = UDim2.fromOffset(44, 30), Font = MONO, TextSize = 26, TextColor3 = T.Mana, TextXAlignment = Enum.TextXAlignment.Right, Text = "75", ZIndex = 20 })
	new("Frame", { Name = "Divider", LayoutOrder = 2, Size = UDim2.new(1, 0, 0, 1), BackgroundColor3 = T.Title, BackgroundTransparency = 0.6, ZIndex = 20 }, tip)
	label(tip, "Body", { LayoutOrder = 3, Size = UDim2.fromScale(1, 0), AutomaticSize = Enum.AutomaticSize.Y, TextSize = 15, LineHeight = 1.1, TextWrapped = true, RichText = true, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, ZIndex = 20 })
end

local recording = ChangeHistoryService:TryBeginRecording("Bake Powers")
local old = StarterGui:FindFirstChild("Powers")
if old then
	old:Destroy()
end
local gui = new("ScreenGui", {
	Name = "Powers",
	ResetOnSpawn = false,
	DisplayOrder = 11, -- above the HUD, so its tooltip is never hidden behind a HUD panel
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets, -- same space as StarterGui.Hud
})
build(gui)
gui.Parent = StarterGui
if recording then
	ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
end
local count = #gui:GetDescendants() + 1
print(`[bake_powers] StarterGui.Powers rebuilt: {count} instances`)
return count
