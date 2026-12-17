-- Authoring tool, not shipped: adds the plain "Release" button to the possession bar (Edit mode, then save the place).
--   StarterGui.Possession.Main.Bar.Release   TextButton; Controllers/Possession fires Unpossess when it is pressed.
-- Idempotent: replaces an existing Release.

local StarterGui = game:GetService("StarterGui")
local ChangeHistoryService = game:GetService("ChangeHistoryService")

local gui = StarterGui:FindFirstChild("Possession")
local bar = gui and gui:FindFirstChild("Main") and gui.Main:FindFirstChild("Bar")
assert(bar, "bake_possession.luau first: StarterGui.Possession.Main.Bar is missing")

local old = bar:FindFirstChild("Release")
if old then
	old:Destroy()
end

local font = bar.Head.UnitName.FontFace
local b = Instance.new("TextButton")
b.Name = "Release"
b.AnchorPoint = Vector2.new(1, 0)
b.Position = UDim2.new(1, -10, 0, 8)
b.Size = UDim2.fromOffset(176, 40)
b.BackgroundColor3 = Color3.fromRGB(122, 36, 34)
b.BorderSizePixel = 0
b.AutoButtonColor = true
b.FontFace = font
b.Text = "RELEASE  [P]"
b.TextSize = 20
b.TextColor3 = Color3.fromRGB(255, 232, 214)
b.ZIndex = 5
local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 8)
corner.Parent = b
local stroke = Instance.new("UIStroke")
stroke.Color = Color3.fromRGB(255, 120, 100)
stroke.Thickness = 2
stroke.Parent = b
local grad = Instance.new("UIGradient")
grad.Color = ColorSequence.new(Color3.fromRGB(255, 255, 255), Color3.fromRGB(190, 170, 170))
grad.Rotation = 90
grad.Parent = b
b.Parent = bar
ChangeHistoryService:SetWaypoint("Possession Release button")
print("[bake_possess_release] done")
