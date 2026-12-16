-- Parchment theme: colours, fonts and small factories shared by every screen (docs/UI_STYLE.md).
-- Everything is code-drawn; no image assets.

local Theme = {}

local hex = Color3.fromHex
local WHITE = Color3.new(1, 1, 1)

Theme.Color = {
	ParchmentLight = hex("E2DACB"),
	ParchmentMid = hex("CFC4B0"),
	ParchmentShadow = hex("A89C86"),
	Ink = hex("1E1B18"),
	InkMuted = hex("5A5247"),
	Header = hex("1C1A19"),
	Cream = hex("FAF6EE"),
	Crimson = hex("8B2323"),
	Brass = hex("C29B52"),
	Gold = hex("D9B65B"),
	GoldLight = hex("E6C875"),
	GoldDark = hex("BA943B"),
	Mana = hex("4C96EB"),
	ManaLight = hex("7FB6F2"), -- mana numbers on the dark strips
	Hp = hex("9E2B2B"),
	Bad = hex("E0625A"),
	Track = hex("7A7368"),
	Team = { [0] = hex("5A5247"), [1] = hex("3273D6"), [2] = hex("B02828") },
}
local C = Theme.Color

Theme.Font = { Serif = Enum.Font.Antique, Body = Enum.Font.SourceSansSemibold, Mono = Enum.Font.RobotoMono }

-- Button looks. Gradients multiply a white background, so AutoButtonColor still gives hover/press shading.
local STATES = {
	Normal = { top = hex("EAE3D5"), bottom = hex("C7BCA8"), stroke = C.InkMuted, text = C.Ink },
	Active = { top = hex("9E2B2B"), bottom = hex("661717"), stroke = C.Brass, text = C.Cream },
	Disabled = { top = hex("8E887E"), bottom = hex("8E887E"), stroke = hex("6E685F"), text = hex("6E685F") },
}

function Theme.new(class: string, props: { [string]: any }?, parent: Instance?): any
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
local new = Theme.new

function Theme.stroke(parent: Instance, color: Color3, thickness: number): UIStroke
	return new("UIStroke", { Color = color, Thickness = thickness, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, parent)
end

-- "Victory" -> "V I C T O R Y": TextLabels have no letter spacing.
function Theme.spaced(text: string): string
	return (string.gsub(string.upper(text), "(.)", "%1 "):gsub(" $", ""))
end

function Theme.label(parent: Instance?, props: { [string]: any }?): TextLabel
	local label = new("TextLabel", { BackgroundTransparency = 1, Font = Theme.Font.Serif, TextColor3 = C.Ink, TextSize = 14 })
	for key, value in props or {} do
		label[key] = value
	end
	label.Parent = parent
	return label
end

-- Aged-paper card with an ink outline. Active, so clicks never reach the world.
function Theme.panel(parent: Instance?, props: { [string]: any }?): Frame
	local panel = new("Frame", { BackgroundColor3 = WHITE, BackgroundTransparency = 0.03, Active = true })
	new("UIGradient", {
		Rotation = 90,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, C.ParchmentShadow),
			ColorSequenceKeypoint.new(0.14, C.ParchmentMid),
			ColorSequenceKeypoint.new(0.5, C.ParchmentLight),
			ColorSequenceKeypoint.new(0.86, C.ParchmentMid),
			ColorSequenceKeypoint.new(1, C.ParchmentShadow),
		}),
	}, panel)
	new("UICorner", { CornerRadius = UDim.new(0, 3) }, panel)
	Theme.stroke(panel, C.Header, 2)
	for key, value in props or {} do
		panel[key] = value
	end
	panel.Parent = parent
	return panel
end

-- Near-black title strip across the top of a panel.
function Theme.header(parent: Instance?, text: string, height: number): TextLabel
	return Theme.label(parent, {
		BackgroundColor3 = C.Header,
		BackgroundTransparency = 0,
		Size = UDim2.new(1, 0, 0, height),
		Text = Theme.spaced(text),
		TextColor3 = C.Cream,
		TextSize = math.floor(height * 0.62),
	})
end

function Theme.diamond(parent: Instance?, size: number, color: Color3): Frame
	return new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(size, size),
		Rotation = 45,
		BackgroundColor3 = color,
	}, parent)
end

-- Faceted crystal icon: a shaded diamond with a pale rim.
function Theme.crystal(parent: Instance?, size: number, color: Color3): Frame
	local icon = Theme.diamond(parent, size, color)
	new("UIGradient", { Rotation = 90, Color = ColorSequence.new(WHITE, Color3.new(0.55, 0.55, 0.55)) }, icon)
	Theme.stroke(icon, C.Cream, 1).Transparency = 0.45
	return icon
end

-- Helmet icon (population): a dome with a visor slit and a nose gap.
function Theme.helmet(parent: Instance?, size: number, color: Color3): Frame
	local icon = Theme.diamond(parent, size, color)
	icon.Rotation = 0
	new("UICorner", { CornerRadius = UDim.new(0.4, 0) }, icon)
	new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.new(0.7, 0, 0, 2), BackgroundColor3 = C.Header }, icon)
	new("Frame", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.new(0, 2, 0.5, 0), BackgroundColor3 = C.Header }, icon)
	return icon
end

-- Thin ink rule with a diamond bullet in the middle.
function Theme.divider(parent: Instance?, props: { [string]: any }?): Frame
	local line = new("Frame", { Size = UDim2.new(1, 0, 0, 1), BackgroundColor3 = C.InkMuted, BackgroundTransparency = 0.4 })
	Theme.diamond(line, 5, C.InkMuted)
	for key, value in props or {} do
		line[key] = value
	end
	line.Parent = parent
	return line
end

function Theme.setState(button: TextButton, state: string)
	if button:GetAttribute("State") == state then
		return
	end
	button:SetAttribute("State", state)
	local look = STATES[state]
	local gradient = button:FindFirstChildOfClass("UIGradient")
	local stroke = button:FindFirstChildOfClass("UIStroke")
	if gradient then
		gradient.Color = ColorSequence.new(look.top, look.bottom)
	end
	if stroke then
		stroke.Color = look.stroke
	end
	button.AutoButtonColor = state ~= "Disabled"
	for _, child in button:GetChildren() do
		if (child.Name == "Ink" or child.Name == "Caption") and child:IsA("TextLabel") then
			child.TextColor3 = look.text
			child.TextStrokeColor3 = look.text -- same-colour stroke = fake bold (Antique has one weight)
			child.TextStrokeTransparency = if state == "Active" then 0.35 else 0.7
		end
	end
end

-- Parchment button. States: "Normal", "Active" (crimson), "Disabled" (still clickable, so callers can explain why).
-- The text lives in a child label "Caption": the button's UIGradient would tint its own text (cream on
-- crimson came out crimson). Child TextLabels named "Ink" follow the state's text colour too.
function Theme.button(parent: Instance?, props: { [string]: any }?): TextButton
	local button = new("TextButton", { BackgroundColor3 = WHITE, Text = "" })
	new("UIGradient", { Rotation = 90 }, button)
	new("UICorner", { CornerRadius = UDim.new(0, 3) }, button)
	Theme.stroke(button, C.InkMuted, 1.5)
	local caption = Theme.label(button, { Name = "Caption", Position = UDim2.fromOffset(4, 0), Size = UDim2.new(1, -8, 1, 0), Text = "", TextScaled = true })
	local limit = new("UITextSizeConstraint", { MaxTextSize = 14, MinTextSize = 7 }, caption)
	for key, value in props or {} do
		if key == "Text" then
			caption.Text = value
		elseif key == "TextSize" then
			limit.MaxTextSize = value
		else
			button[key] = value
		end
	end
	Theme.setState(button, "Normal")
	button.Parent = parent
	return button
end

-- Progress bar; returns the fill (set fill.Size = UDim2.fromScale(pct, 1)). The track is fill.Parent.
function Theme.bar(parent: Instance?, props: { [string]: any }?, color: Color3?): Frame
	local track = new("Frame", { BackgroundColor3 = C.Track, BackgroundTransparency = 0.25 })
	for key, value in props or {} do
		track[key] = value
	end
	local fill = new("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = color or C.Gold }, track)
	new("UIGradient", { Color = ColorSequence.new(WHITE, Color3.new(0.8, 0.8, 0.8)) }, fill)
	track.Parent = parent
	return fill
end

return Theme
