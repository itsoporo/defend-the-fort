--!strict
-- The player has no body on the field: the camera is scripted on the client (Input/Camera). Roblox still
-- wants a character (GUIs, controls), so each player gets an invisible avatar parked behind their keep:
-- anchored, no collisions, no queries, cannot be hurt. Kept as a "host" rather than turning auto-load off.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = require(ReplicatedStorage:WaitForChild("Shared").Config.Game)

local Overseer = {}

local function hide(character: Model)
	local function apply(d: Instance)
		if d:IsA("BasePart") then
			d.Transparency = 1
			d.CastShadow = false
			d.CanQuery = false -- clicks pass through to units and ground
			d.CanCollide = false
			d.Anchored = true
		elseif d:IsA("Decal") then
			d.Transparency = 1
		end
	end
	for _, d in character:GetDescendants() do
		apply(d)
	end
	character.DescendantAdded:Connect(apply)
end

function Overseer.attach(player: Player, teamId: number)
	local def = Game.Teams[teamId]
	player.DevEnableMouseLock = false -- Shift is free for commands

	local function onCharacter(character: Model)
		local humanoid = character:WaitForChild("Humanoid") :: Humanoid
		humanoid.WalkSpeed = 0
		humanoid.MaxHealth = math.huge
		humanoid.Health = math.huge
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		hide(character)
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
