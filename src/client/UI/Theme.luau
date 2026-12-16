-- Theme constants for runtime UI code: text palette for dark slate art, and the button-state swap.
-- Creates no instances: the UI is authored in StarterGui by tools/studio/bake_hud.luau, which
-- mirrors this palette and the image ids (assets/ui/manifest.json).

local Theme = {}

local rgb = Color3.fromRGB

Theme.Color = {
	Title = rgb(255, 226, 160), -- warm gold: titles, active labels
	Body = rgb(232, 228, 218), -- off-white: body text, numbers
	Secondary = rgb(160, 166, 180), -- captions, disabled labels
	Bad = rgb(255, 110, 100), -- errors, unaffordable costs
	Gold = rgb(255, 214, 110), -- gold costs and gains
	Mana = rgb(120, 180, 255), -- mana costs and gains
	Team = { [0] = rgb(160, 166, 180), [1] = rgb(90, 150, 255), [2] = rgb(235, 80, 80) },
}
local C = Theme.Color

Theme.Font = { Serif = Enum.Font.Antique, Mono = Enum.Font.RobotoMono }

-- 9-slice button art per state (same size and SliceCenter, so only the image changes).
Theme.Image = {
	Button = "rbxassetid://100502062988778",
	ButtonHover = "rbxassetid://101268412506177",
	ButtonActive = "rbxassetid://116395112559285",
	ButtonDisabled = "rbxassetid://106781387630807",
}
local I = Theme.Image

local TEXT = { Normal = C.Body, Active = C.Title, Disabled = C.Secondary }
local DIMMED = rgb(120, 120, 128)
local WHITE = rgb(255, 255, 255)

-- "Victory" -> "V I C T O R Y": TextLabels have no letter spacing.
function Theme.spaced(text: string): string
	return (string.gsub(string.upper(text), "(.)", "%1 "):gsub(" $", ""))
end

-- Sets a baked ImageButton's look. States: "Normal", "Active", "Disabled" (still clickable, so
-- callers can explain why). Plain buttons swap their image and let HoverImage / PressedImage give
-- hover and press feedback. Slots (attribute Kind = "Slot") keep one image: they dim when disabled,
-- show their child "ActiveFrame" when active, and AutoButtonColor shades hover and press.
-- Child labels "Caption" / "NameLabel" follow the state's text colour.
function Theme.setState(button: ImageButton, state: string)
	if button:GetAttribute("State") == state then
		return
	end
	button:SetAttribute("State", state)
	if button:GetAttribute("Kind") == "Slot" then
		button.ImageColor3 = if state == "Disabled" then DIMMED else WHITE
		button.AutoButtonColor = state ~= "Disabled"
		local frame = button:FindFirstChild("ActiveFrame")
		if frame and frame:IsA("GuiObject") then
			frame.Visible = state == "Active"
		end
	else
		local image = if state == "Active" then I.ButtonActive elseif state == "Disabled" then I.ButtonDisabled else I.Button
		button.Image = image
		button.HoverImage = if state == "Normal" then I.ButtonHover else image
		button.PressedImage = if state == "Disabled" then image else I.ButtonActive
	end
	for _, child in button:GetChildren() do
		if (child.Name == "Caption" or child.Name == "NameLabel") and child:IsA("TextLabel") then
			child.TextColor3 = TEXT[state]
		end
	end
end

return Theme
