--!strict
-- Theme constants for runtime UI code: text palette for dark slate art, the screen scale and the
-- button-state swap. Creates no instances: the UI is authored in StarterGui by the bake scripts in
-- tools/studio, which mirror this palette and the image ids (assets/ui/manifest.json).

local Theme = {}

local rgb = Color3.fromRGB

Theme.Color = {
	Title = rgb(255, 226, 160), -- warm gold: titles, active labels
	Body = rgb(232, 228, 218), -- off-white: body text, numbers
	Secondary = rgb(160, 166, 180), -- captions, disabled labels
	Bad = rgb(255, 110, 100), -- errors, unaffordable costs
	Gold = rgb(255, 214, 110), -- gold costs and gains
	Mana = rgb(120, 180, 255), -- mana costs and gains
	Hp = rgb(214, 72, 62), -- health bars
	Team = { [0] = rgb(160, 166, 180), [1] = rgb(90, 150, 255), [2] = rgb(235, 80, 80), [3] = rgb(230, 170, 70) } :: { [number]: Color3 },
}
local C = Theme.Color

-- Round discs (the Defend button, the stance wheel): top-lit slate, gold while active. Mirrors bake_hud.
Theme.DiscOff = ColorSequence.new(rgb(96, 110, 152), rgb(44, 54, 86))
Theme.DiscOn = ColorSequence.new(rgb(176, 132, 52), rgb(92, 64, 24)) -- gold = active; red is kept for enemy / danger

Theme.Font = { Serif = Enum.Font.Antique, Mono = Enum.Font.RobotoMono }

-- 9-slice button art per state (same size and SliceCenter, so only the image changes).
Theme.Image = {
	Button = "rbxassetid://100502062988778",
	ButtonHover = "rbxassetid://101268412506177",
	ButtonActive = "rbxassetid://116395112559285",
	ButtonDisabled = "rbxassetid://106781387630807",
}
local I = Theme.Image

Theme.Size = 1.2 -- the whole HUD runs 20% bigger than its 1080p design pixels: roomier, less cluttered

-- Every HUD is laid out in 1080p design pixels (slots 108 wide, body text 18, costs 22) and shrunk
-- or grown as one piece by a UIScale. This is that scale for a viewport: 1.2 (Theme.Size) at 1920x1080, 0.85 at
-- 1366x768. Touch screens never go below 2/3, which keeps a 66 px design button a 44 px target.
function Theme.scale(viewport: Vector2, touch: boolean): number
	return math.clamp(math.min(viewport.X / 1920, viewport.Y / 1080) * Theme.Size, if touch then 2 / 3 else 0.5, 1.8)
end

local TEXT = { Normal = C.Body, Active = C.Title, Disabled = C.Secondary }
local DIMMED = rgb(120, 120, 128)
local WHITE = rgb(255, 255, 255)

-- "Victory" -> "V I C T O R Y": TextLabels have no letter spacing.
function Theme.spaced(text: string): string
	return (string.gsub(string.upper(text), "(.)", "%1 "):gsub(" $", ""))
end

-- Sets a baked ImageButton's look. States: "Normal", "Active", "Disabled" (still clickable, so
-- callers can explain why). Plain buttons swap their image and let HoverImage / PressedImage give
-- hover and press feedback. Slots (attribute Kind = "Slot") keep one image: they and their child
-- "Icon" dim when disabled and their child "ActiveFrame" shows when active (UI/Fx scales and
-- glows them on hover and press). Child labels "Caption" / "NameLabel" follow the state's text colour.
function Theme.setState(button: ImageButton, state: "Normal" | "Active" | "Disabled")
	if button:GetAttribute("State") == state then
		return
	end
	button:SetAttribute("State", state)
	local tint = if state == "Disabled" then DIMMED else WHITE
	if button:GetAttribute("Kind") == "Slot" then
		button.ImageColor3 = tint -- hover and press are UI/Fx tweens, not AutoButtonColor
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
		elseif child.Name == "Icon" and child:IsA("ImageLabel") then
			child.ImageColor3 = tint
		end
	end
end

return Theme
