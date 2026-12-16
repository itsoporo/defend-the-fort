--!strict
-- The player walks the battlefield as a translucent "ghost" of their own avatar, with the normal
-- Roblox movement and camera, and commands the army from there. The ghost cannot be hurt and
-- does not block units (their parts never collide).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = require(ReplicatedStorage:WaitForChild("Shared").Config.Game)

local TRANSPARENCY = 0.75
local WALK_SPEED = 30 -- an overseer crosses the lane quickly
local MAX_ZOOM = 140
local MIN_ZOOM = 20 -- never down at ground level behind the ghost (the client sets the opening view)

local Overseer = {}

local function ghostify(character: Model)
	local function apply(d: Instance)
		if d:IsA("BasePart") then
			if d.Name ~= "HumanoidRootPart" then
				d.Transparency = TRANSPARENCY
			end
			d.CastShadow = false
			d.CanQuery = false -- clicks pass through the ghost to units and ground
		elseif d:IsA("Decal") then
			d.Transparency = TRANSPARENCY
		end
	end
	for _, d in character:GetDescendants() do
		apply(d)
	end
	character.DescendantAdded:Connect(apply)
end

function Overseer.attach(player: Player, teamId: number)
	local def = Game.Teams[teamId]
	player.CameraMaxZoomDistance = MAX_ZOOM
	player.CameraMinZoomDistance = MIN_ZOOM
	player.DevEnableMouseLock = false -- Shift is free for commands

	local function onCharacter(character: Model)
		local humanoid = character:WaitForChild("Humanoid") :: Humanoid
		-- shortcut: plain Humanoid tuning; move to the Character Controller Library if overseers get abilities.
		humanoid.WalkSpeed = WALK_SPEED
		humanoid.MaxHealth = math.huge
		humanoid.Health = math.huge
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		ghostify(character)
		local dir = teamId == 1 and 1 or -1
		local at = def.rally - Vector3.new(dir * 8, 0, 0) + Vector3.new(0, 4, 0)
		character:PivotTo(CFrame.lookAt(at, at + Vector3.new(dir, 0, 0)))
	end

	player.CharacterAdded:Connect(onCharacter)
	if player.Character then
		task.spawn(onCharacter, player.Character)
	else -- joined before auto-loading was switched on
		task.spawn(function()
			player:LoadCharacterAsync()
		end)
	end
end

return Overseer
