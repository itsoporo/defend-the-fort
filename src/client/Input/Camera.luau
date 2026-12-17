--!strict
-- The RTS camera: a scripted orbit camera around a point on the ground. There is no ghost to follow.
--   desktop: W A S D pan (relative to the view), Left / Right arrows or right-drag rotate, wheel zooms
--   touch:   one finger drags the ground, two fingers pinch (zoom) and twist (rotate)
--   minimap click / control-group double tap: `FocusRequest` attribute on the camera (see focusOn)
-- Also converts screen points to ground points and tells the minimap where it looks (`Focus` attribute).
-- Possession and any other full-screen camera take the lens with Camera.hold(true) and give it back with hold(false).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Game = require(ReplicatedStorage.Shared.Config.Game)
local InputContext = require(script.Parent.Parent.InputContext)

local START_ZOOM = 62 -- studs from the focus point on spawn
local PITCH = math.rad(50) -- below the horizon
local MIN_ZOOM, MAX_ZOOM = 20, 140 -- never down at ground level; the whole lane is in view at the far end
local PAN_SPEED = 0.9 -- studs per second per stud of zoom (faster when high up)
local TURN_SPEED = 1.8 -- rad/s on the arrow keys
local DRAG_TURN = 0.006 -- rad per px of right-drag
local WHEEL_STEP = 0.88 -- zoom factor per wheel notch
local LONG_PRESS, DRAG = 0.4, 8 -- same as Controllers/Input: a touch that moves quickly is the camera, a held one draws a box
local SMOOTH = 14 -- 1/s: how fast the drawn view catches up with the wanted one

local Camera = {}

local held = false
local controls: { Enable: (any, boolean) -> () }? = nil

-- Where a screen point meets the ground (Y = 0), unclamped. Nil when the ray points at the sky.
local function rayGround(x: number, y: number): Vector3?
	local ray = workspace.CurrentCamera:ScreenPointToRay(x, y)
	if ray.Direction.Y > -1e-3 or ray.Origin.Y <= 0 then
		return nil
	end
	return ray.Origin + ray.Direction * (-ray.Origin.Y / ray.Direction.Y)
end

-- Ground point (Y = 0) under a screen position, clamped to the map. Nil when the ray misses the ground.
function Camera.groundAt(x: number, y: number): Vector3?
	local p = rayGround(x, y)
	if not p then
		return nil
	end
	local m = Game.Map
	return Vector3.new(math.clamp(p.X, -m.halfLength, m.halfLength), 0, math.clamp(p.Z, -m.halfWidth, m.halfWidth))
end

-- Possession (or anything else that drives the lens itself) holds the camera: no input, no writes.
-- The RTS controls come back, at the view they left, on hold(false).
function Camera.hold(on: boolean)
	held = on
	if controls then
		controls:Enable(false) -- the avatar is only a parked host: it never walks (also keeps the touch thumbstick away)
	end
end

local setFocus: (Vector3) -> () = function() end

-- Look at a ground point (minimap, double-tapped control group).
function Camera.focusOn(p: Vector3)
	setFocus(p)
end

function Camera.start(team: number)
	local player = Players.LocalPlayer
	local m = Game.Map
	local def = Game.Teams[team]

	local wantFocus = if def then Vector3.new(def.rally.X, 0, def.rally.Z) else Vector3.zero
	local wantYaw = if team == 2 then math.pi / 2 else -math.pi / 2 -- facing down the lane towards the enemy
	local wantZoom = START_ZOOM
	local focus, yaw, zoom = wantFocus, wantYaw, wantZoom -- what is drawn

	local function clampFocus(p: Vector3): Vector3
		return Vector3.new(math.clamp(p.X, -m.halfLength, m.halfLength), 0, math.clamp(p.Z, -m.halfWidth, m.halfWidth))
	end
	setFocus = function(p)
		wantFocus = clampFocus(Vector3.new(p.X, 0, p.Z))
	end

	-- The default control scripts would walk the parked avatar and show the touch thumbstick: switch them off.
	task.spawn(function()
		local ok, module = pcall(function()
			return require(player:WaitForChild("PlayerScripts"):WaitForChild("PlayerModule", 10) :: ModuleScript) :: any
		end)
		if ok and module then
			controls = module:GetControls()
			controls:Enable(false)
		end
	end)

	local cam = workspace.CurrentCamera
	local function apply()
		local rot = CFrame.Angles(0, yaw, 0) * CFrame.Angles(-PITCH, 0, 0)
		cam.CFrame = CFrame.new(focus) * rot * CFrame.new(0, 0, zoom)
	end

	-- Mouse: right-drag rotates (Controllers/Input already treats a moved right press as a camera drag, not an order).
	local rmbDown = false
	UserInputService.InputBegan:Connect(function(input, processed)
		if input.UserInputType == Enum.UserInputType.MouseButton2 and not processed then
			rmbDown = true
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton2 then
			rmbDown = false
		end
	end)
	UserInputService.InputChanged:Connect(function(input, processed)
		if held then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseMovement and rmbDown then
			wantYaw -= input.Delta.X * DRAG_TURN
		elseif input.UserInputType == Enum.UserInputType.MouseWheel and not processed and InputContext.get() ~= "formation" then -- formation: the wheel picks a shape
			wantZoom = math.clamp(wantZoom * WHEEL_STEP ^ input.Position.Z, MIN_ZOOM, MAX_ZOOM)
		end
	end)

	-- Touch: one finger = drag the ground, two = pinch and twist. A finger held still first (long press) is
	-- Controllers/Input's box select, so it never pans.
	type Finger = { pos: Vector2, start: Vector2, time: number, mode: string? } -- mode: nil (undecided) | "pan" | "ignore"
	local fingers: { [InputObject]: Finger } = {}
	local function twoFingers(): (Finger?, Finger?)
		local a: Finger?, b: Finger? = nil, nil
		for _, f in fingers do
			if not a then
				a = f
			else
				b = f
			end
		end
		return a, b
	end
	UserInputService.TouchStarted:Connect(function(input, processed)
		if not processed then
			local p = Vector2.new(input.Position.X, input.Position.Y)
			fingers[input] = { pos = p, start = p, time = os.clock(), mode = nil }
		end
	end)
	UserInputService.TouchMoved:Connect(function(input)
		local f = fingers[input]
		if not f or held then
			return
		end
		local now = Vector2.new(input.Position.X, input.Position.Y)
		local a, b = twoFingers()
		if a and b then -- pinch + twist: compare this finger's move with the other one
			local other = if a == f then b else a
			local before, after = f.pos - other.pos, now - other.pos
			if before.Magnitude > 1 and after.Magnitude > 1 then
				wantZoom = math.clamp(wantZoom * before.Magnitude / after.Magnitude, MIN_ZOOM, MAX_ZOOM)
				wantYaw += math.atan2(before.X * after.Y - before.Y * after.X, before:Dot(after)) -- signed angle, screen y points down
			end
			f.mode = "ignore"
		else
			if f.mode == nil and (now - f.start).Magnitude > DRAG then
				f.mode = if os.clock() - f.time < LONG_PRESS then "pan" else "ignore"
			end
			if f.mode == "pan" then
				local from, to = rayGround(f.pos.X, f.pos.Y), rayGround(now.X, now.Y)
				if from and to then
					setFocus(wantFocus + (from - to)) -- the ground stays under the finger
				end
			end
		end
		f.pos = now
	end)
	UserInputService.TouchEnded:Connect(function(input)
		fingers[input] = nil
	end)

	-- Every frame, after the default camera scripts (they reset CameraType when a character spawns).
	RunService:BindToRenderStep("RtsCamera", Enum.RenderPriority.Camera.Value + 1, function(dt)
		cam = workspace.CurrentCamera
		if held then
			return
		end
		cam.CameraType = Enum.CameraType.Scriptable
		if not UserInputService:GetFocusedTextBox() and not UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) then
			local k = UserInputService
			local x = (if k:IsKeyDown(Enum.KeyCode.D) then 1 else 0) - (if k:IsKeyDown(Enum.KeyCode.A) then 1 else 0)
			local y = (if k:IsKeyDown(Enum.KeyCode.S) then 1 else 0) - (if k:IsKeyDown(Enum.KeyCode.W) then 1 else 0)
			if x ~= 0 or y ~= 0 then
				local step = CFrame.Angles(0, wantYaw, 0):VectorToWorldSpace(Vector3.new(x, 0, y).Unit) * (PAN_SPEED * wantZoom * dt)
				setFocus(wantFocus + step)
			end
			wantYaw += ((if k:IsKeyDown(Enum.KeyCode.Left) then 1 else 0) - (if k:IsKeyDown(Enum.KeyCode.Right) then 1 else 0)) * TURN_SPEED * dt
		end
		local a = 1 - math.exp(-SMOOTH * dt)
		focus = focus:Lerp(wantFocus, a)
		zoom += (wantZoom - zoom) * a
		yaw += (wantYaw - yaw) * a
		apply()
	end)

	-- Minimap click / control-group double tap.
	cam:GetAttributeChangedSignal("FocusRequest"):Connect(function()
		local p = cam:GetAttribute("FocusRequest")
		if typeof(p) == "Vector3" then
			setFocus(p)
			cam:SetAttribute("FocusRequest", nil) -- so the same spot can be requested twice in a row
		end
	end)

	-- Where the camera looks, for the minimap.
	task.spawn(function()
		while true do
			workspace.CurrentCamera:SetAttribute("Focus", focus)
			task.wait(0.2)
		end
	end)
end

return Camera
