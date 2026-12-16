-- The player's own avatar as a giant translucent "ghost" standing behind their keep, watching the lane.
-- Purely visual: anchored, no collisions, not selectable.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Game = require(ReplicatedStorage:WaitForChild("Shared").Config.Game)

local SCALE = 7
local TRANSPARENCY = 0.65
local BEHIND = 34 -- studs behind the keep

local Overseer = {}

function Overseer.spawn(player: Player, teamId: number)
	local def = Game.Teams[teamId]
	if not def then
		return
	end
	local ok, model = pcall(function()
		local description = Players:GetHumanoidDescriptionFromUserIdAsync(math.max(player.UserId, 1))
		return Players:CreateHumanoidModelFromDescriptionAsync(description, Enum.HumanoidRigType.R6)
	end)
	if not ok or not model then
		warn(`[Overseer] could not load avatar for {player.Name}: {model}`)
		return
	end

	model.Name = `Overseer_{player.UserId}`
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.CastShadow = false
			d.Transparency = if d.Name == "HumanoidRootPart" then 1 else TRANSPARENCY
		elseif d:IsA("Decal") then
			d.Transparency = TRANSPARENCY
		elseif d:IsA("LuaSourceContainer") then
			d:Destroy()
		end
	end
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	end
	-- Oversized accessories (auras, wings) would dwarf the lane once scaled up.
	for _, accessory in model:GetChildren() do
		local handle = accessory:IsA("Accessory") and accessory:FindFirstChild("Handle")
		if handle and handle:IsA("BasePart") and handle.Size.Magnitude > 6 then
			accessory:Destroy()
		end
	end
	model:ScaleTo(SCALE)

	-- Place by the root part, not the bounding box: an R6 root sits 3 studs above the feet.
	local dir = teamId == 1 and 1 or -1
	local root = model:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		model.PrimaryPart = root
	end
	local at = def.keep - Vector3.new(dir * BEHIND, 0, 0) + Vector3.new(0, 3 * SCALE, 0)
	model:PivotTo(CFrame.lookAt(at, at + Vector3.new(dir, 0, 0)))
	model:SetAttribute("Team", teamId)
	model.Parent = Workspace

	player.AncestryChanged:Connect(function()
		if not player.Parent then
			model:Destroy()
		end
	end)
end

return Overseer
