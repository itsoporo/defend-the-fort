-- Parchment theme constants for runtime UI code (docs/UI_STYLE.md). Creates no instances: the UI
-- itself is authored in StarterGui by tools/studio/bake_hud.luau, which mirrors this palette.

local Theme = {}

local hex = Color3.fromHex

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

-- "Victory" -> "V I C T O R Y": TextLabels have no letter spacing.
function Theme.spaced(text: string): string
	return (string.gsub(string.upper(text), "(.)", "%1 "):gsub(" $", ""))
end

-- Recolours a baked parchment button (UIGradient + UIStroke + child labels "Caption"/"NameLabel").
-- States: "Normal", "Active" (crimson), "Disabled" (still clickable, so callers can explain why).
function Theme.setState(button: GuiButton, state: string)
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
		if (child.Name == "Caption" or child.Name == "NameLabel") and child:IsA("TextLabel") then
			child.TextColor3 = look.text
			child.TextStrokeColor3 = look.text -- same-colour stroke = fake bold (Antique has one weight)
			child.TextStrokeTransparency = if state == "Active" then 0.35 else 0.7
		end
	end
end

return Theme
