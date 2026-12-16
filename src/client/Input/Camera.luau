--!strict
-- Camera helpers. The camera itself is Roblox's default one following the player's ghost character.
-- This sets the opening view on spawn (high and oblique, looking down the lane), fades the local
-- player's own ghost when the camera is close to it, converts screen points to ground points and
-- links the character to the minimap.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Game = require(ReplicatedStorage.Shared.Config.Game)

local START_ZOOM = 62 -- studs from the ghost on spawn
local START_PITCH = math.rad(50) -- below the horizon
local MIN_ZOOM = 20 -- same as Overseer.luau: never down at ground level
local FADE_NEAR, FADE_FAR = 24, 40 -- own ghost: invisible with the camera this close, normal beyond

local Camera = {}

-- Ground point (Y = 0) under a screen position, clamped to the map. Nil when the ray misses the ground.
function Camera.groundAt(x: number, y: number): Vector3?
	local ray = workspace.CurrentCamera:ScreenPointToRay(x, y)
	if ray.Direction.Y > -1e-3 or ray.Origin.Y <= 0 then
		return nil
	end
	local p = ray.Origin + ray.Direction * (-ray.Origin.Y / ray.Direction.Y)
	local m = Game.Map
	return Vector3.new(math.clamp(p.X, -m.halfLength, m.halfLength), 0, math.clamp(p.Z, -m.halfWidth, m.halfWidth))
end

-- Opening view. The default camera keeps whatever direction the camera faces and has no "set zoom",
-- so: pin both zoom limits to the distance and keep facing the camera down the lane until the
-- default camera has held that view by itself for a few frames (it re-aims itself once when a
-- character spawns, and at join it may start late).
local function openingView(player: Player, team: number)
	local toEnemy = if team == 2 then -1 else 1
	local look = Vector3.new(toEnemy * math.cos(START_PITCH), -math.sin(START_PITCH), 0)
	local maxZoom = math.max(player.CameraMaxZoomDistance, START_ZOOM)
	player.CameraMaxZoomDistance = START_ZOOM
	player.CameraMinZoomDistance = START_ZOOM
	local held, deadline = 0, os.clock() + 5
	while held < 10 and os.clock() < deadline do
		local cam = workspace.CurrentCamera
		local character = player.Character
		-- following the ghost (not parked where the place left it) and still facing our way
		local following = character ~= nil and (cam.CFrame.Position - character:GetPivot().Position).Magnitude < START_ZOOM + 4
		held = if following and cam.CFrame.LookVector:Dot(look) > 0.999 then held + 1 else 0
		cam.CFrame = CFrame.lookAt(cam.CFrame.Position, cam.CFrame.Position + look)
		RunService.RenderStepped:Wait()
	end
	player.CameraMinZoomDistance = MIN_ZOOM
	player.CameraMaxZoomDistance = maxZoom
end

function Camera.start(team: number)
	local player = Players.LocalPlayer

	-- The parts of the local ghost, for the fade below. Other players' ghosts are untouched.
	local ghostParts: { BasePart | Decal } = {}
	local function onCharacter(character: Model)
		table.clear(ghostParts)
		local function add(d: Instance)
			if d:IsA("BasePart") or d:IsA("Decal") then
				table.insert(ghostParts, d)
			end
		end
		for _, d in character:GetDescendants() do
			add(d)
		end
		character.DescendantAdded:Connect(add)
		if character:WaitForChild("HumanoidRootPart", 10) then
			openingView(player, team)
		end
	end
	player.CharacterAdded:Connect(onCharacter)
	if player.Character then
		task.spawn(onCharacter, player.Character)
	end

	-- After the default camera has moved: the closer it is to the own ghost, the fainter the ghost.
	local lastFade = 0
	RunService:BindToRenderStep("OwnGhostFade", Enum.RenderPriority.Camera.Value + 1, function()
		local character = player.Character
		if not character then
			return
		end
		local distance = (workspace.CurrentCamera.CFrame.Position - character:GetPivot().Position).Magnitude
		local fade = math.clamp((FADE_FAR - distance) / (FADE_FAR - FADE_NEAR), 0, 1)
		if fade > 0 or fade ~= lastFade then -- every frame while faded: the default scripts also write this
			lastFade = fade
			for _, part in ghostParts do
				part.LocalTransparencyModifier = fade
			end
		end
	end)

	-- Minimap click = fast travel: the ghost character jumps there.
	-- shortcut: bound to the camera that exists now; rebind if workspace.CurrentCamera is ever replaced
	local cam = workspace.CurrentCamera
	cam:GetAttributeChangedSignal("FocusRequest"):Connect(function()
		local p, character = cam:GetAttribute("FocusRequest"), player.Character
		if typeof(p) == "Vector3" and character then
			character:PivotTo(character:GetPivot().Rotation + p + Vector3.new(0, 4, 0))
		end
		if p ~= nil then
			cam:SetAttribute("FocusRequest", nil) -- so the same spot can be requested twice in a row
		end
	end)

	-- Where the player is, for the minimap.
	task.spawn(function()
		while true do
			local character = player.Character
			if character then
				local p = character:GetPivot().Position
				workspace.CurrentCamera:SetAttribute("Focus", Vector3.new(p.X, 0, p.Z))
			end
			task.wait(0.2)
		end
	end)
end

return Camera
