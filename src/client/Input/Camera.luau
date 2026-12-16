-- Overseer camera: fixed pitch over the lane, pans on the ground plane, zooms along its view ray.
-- Owns keys, screen edge, middle-drag, wheel and pinch. One-finger touch pan comes in through pan().

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Game = require(ReplicatedStorage.Shared.Config.Game)

local PITCH = math.rad(55)
local ZOOM_MIN, ZOOM_MAX, ZOOM_START = 16, 130, 42 -- start close enough to read half-player-size units
local EDGE = 10 -- px from the screen edge that pushes the view
local SMOOTH = 12 -- higher = snappier

local Camera = {
	wasd = true, -- Input turns this off while own units are selected (A and S are order keys then)
}

local dir = 1 -- +1 looks toward +X (team 1), -1 toward -X
local goal, focus = Vector3.zero, Vector3.zero
local zoomGoal, zoom = ZOOM_START, ZOOM_START
local windowFocused = true

local function clampToMap(p: Vector3): Vector3
	local m = Game.Map
	return Vector3.new(math.clamp(p.X, -m.halfLength, m.halfLength), 0, math.clamp(p.Z, -m.halfWidth, m.halfWidth))
end

-- Drag by screen pixels: the ground follows the pointer.
function Camera.pan(dx: number, dy: number)
	local cam = workspace.CurrentCamera
	local studsPerPixel = 2 * zoom * math.tan(math.rad(cam.FieldOfView) / 2) / cam.ViewportSize.Y
	goal = clampToMap(goal + Vector3.new(dy / math.sin(PITCH), 0, -dx) * (studsPerPixel * dir))
end

-- Ground point (Y = 0) under a screen position, clamped to the map.
function Camera.groundAt(x: number, y: number): Vector3?
	local ray = workspace.CurrentCamera:ScreenPointToRay(x, y)
	if ray.Direction.Y > -1e-3 then
		return nil
	end
	return clampToMap(ray.Origin + ray.Direction * (-ray.Origin.Y / ray.Direction.Y))
end

local function setZoom(z: number)
	zoomGoal = math.clamp(z, ZOOM_MIN, ZOOM_MAX)
end

local function step(dt: number)
	local cam = workspace.CurrentCamera
	cam.CameraType = Enum.CameraType.Scriptable

	local right, forward = 0, 0
	if not UserInputService:GetFocusedTextBox() then
		local function down(arrow: Enum.KeyCode, letter: Enum.KeyCode): boolean
			return UserInputService:IsKeyDown(arrow) or (Camera.wasd and UserInputService:IsKeyDown(letter))
		end
		forward += (down(Enum.KeyCode.Up, Enum.KeyCode.W) and 1 or 0) - (down(Enum.KeyCode.Down, Enum.KeyCode.S) and 1 or 0)
		right += (down(Enum.KeyCode.Right, Enum.KeyCode.D) and 1 or 0) - (down(Enum.KeyCode.Left, Enum.KeyCode.A) and 1 or 0)
	end
	if windowFocused and UserInputService.PreferredInput == Enum.PreferredInput.KeyboardAndMouse then
		local m, size = UserInputService:GetMouseLocation(), cam.ViewportSize
		-- only while the pointer is inside the viewport (in Studio it can sit over a side panel)
		if m.X >= 0 and m.Y >= 0 and m.X <= size.X and m.Y <= size.Y then
			right += (m.X >= size.X - EDGE and 1 or 0) - (m.X <= EDGE and 1 or 0)
			forward += (m.Y <= EDGE and 1 or 0) - (m.Y >= size.Y - EDGE and 1 or 0)
		end
	end
	if right ~= 0 or forward ~= 0 then
		goal = clampToMap(goal + Vector3.new(forward, 0, right).Unit * (dir * zoom * 1.1 * dt))
	end

	local alpha = 1 - math.exp(-SMOOTH * dt)
	zoom += (zoomGoal - zoom) * alpha
	local nextFocus = if (goal - focus).Magnitude < 0.01 then goal else focus:Lerp(goal, alpha)
	if nextFocus ~= focus then
		focus = nextFocus
		cam:SetAttribute("Focus", focus)
	end
	cam.CFrame = CFrame.lookAt(focus + Vector3.new(-dir * math.cos(PITCH), math.sin(PITCH), 0) * zoom, focus)
	cam.Focus = CFrame.new(focus)
end

function Camera.start(team: number)
	local def = Game.Teams[team]
	dir = team == 2 and -1 or 1
	goal = if def then clampToMap(def.keep + Vector3.new(dir * 15, 0, 0)) else Vector3.zero -- spectators: mid-map
	focus = goal

	-- shortcut: bound to the camera that exists now; rebind on workspace.CurrentCamera change if it is ever replaced
	local cam = workspace.CurrentCamera
	cam:SetAttribute("Focus", focus)
	cam:GetAttributeChangedSignal("FocusRequest"):Connect(function()
		local p = cam:GetAttribute("FocusRequest")
		if typeof(p) == "Vector3" then
			goal = clampToMap(p)
		end
	end)

	UserInputService.WindowFocused:Connect(function()
		windowFocused = true
	end)
	UserInputService.WindowFocusReleased:Connect(function()
		windowFocused = false
	end)

	local lastMouse: Vector3?
	UserInputService.InputChanged:Connect(function(input, gameProcessed)
		if input.UserInputType == Enum.UserInputType.MouseWheel then
			if not gameProcessed then
				setZoom(zoomGoal * (1 - input.Position.Z * 0.12))
			end
		elseif input.UserInputType == Enum.UserInputType.MouseMovement then
			if lastMouse and UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton3) then
				Camera.pan(input.Position.X - lastMouse.X, input.Position.Y - lastMouse.Y)
			end
			lastMouse = input.Position
		end
	end)

	local pinchStart = zoomGoal
	UserInputService.TouchPinch:Connect(function(_, scale, _, state, gameProcessed)
		if gameProcessed then
			return
		end
		if state == Enum.UserInputState.Begin then
			pinchStart = zoomGoal
		elseif scale > 0 then
			setZoom(pinchStart / scale)
		end
	end)

	RunService:BindToRenderStep("OverseerCamera", Enum.RenderPriority.Camera.Value, step)
end

return Camera
