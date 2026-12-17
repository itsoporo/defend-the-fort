-- Authoring tool, not shipped (Edit mode, then save the place): converts every baked "ShineClip/Shine" sweep in
-- StarterGui from a clipped sliding band to a white frame with the clip's corner radius and a UIGradient whose Offset
-- UI/Fx.shine animates (a ClipsDescendants frame cuts rounded corners square). Idempotent. Matches bake_hud.luau shine().

local StarterGui = game:GetService("StarterGui")
local ChangeHistoryService = game:GetService("ChangeHistoryService")

local TRANSPARENCY = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.36, 1), NumberSequenceKeypoint.new(0.5, 0.55),
	NumberSequenceKeypoint.new(0.64, 1), NumberSequenceKeypoint.new(1, 1),
})

local done = 0
for _, clip in StarterGui:GetDescendants() do
	if clip.Name ~= "ShineClip" or not clip:IsA("Frame") then
		continue
	end
	local band = clip:FindFirstChild("Shine")
	if not band or not band:IsA("Frame") then
		continue
	end
	clip.ClipsDescendants = false
	local clipCorner = clip:FindFirstChildOfClass("UICorner")
	local radius = if clipCorner then clipCorner.CornerRadius else UDim.new(0, 6)
	for _, c in band:GetChildren() do
		c:Destroy()
	end
	band.AnchorPoint, band.Position, band.Size, band.Rotation = Vector2.zero, UDim2.fromScale(0, 0), UDim2.fromScale(1, 1), 0
	band.BackgroundColor3, band.BackgroundTransparency = Color3.new(1, 1, 1), 0
	local corner = Instance.new("UICorner")
	corner.CornerRadius = radius
	corner.Parent = band
	local grad = Instance.new("UIGradient")
	grad.Rotation, grad.Offset, grad.Transparency = 18, Vector2.new(-1.2, 0), TRANSPARENCY
	grad.Parent = band
	done += 1
end
ChangeHistoryService:SetWaypoint("Shine as UIGradient")
print(`[migrate_shine_gradient] {done} shines converted`)
