-- Overseer input: camera (Input/Camera), selection (shared Selection module) and orders (Input/Orders).
-- Mouse: left click/drag selects, right click orders, A + left click attack-moves, S stop, H hold.
-- Touch: tap selects or orders, drag pans, long-press drag box-selects, long-press alone deselects.
-- While BuildMode.current is set (Input/Build): left click / tap places, drag lays a wall line,
-- right click, Escape or a second finger cancels.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Selection = require(script.Parent.Parent.Selection)
local Camera = require(script.Parent.Parent.Input.Camera)
local Orders = require(script.Parent.Parent.Input.Orders)
local Build = require(script.Parent.Parent.Input.Build)
local BuildMode = require(script.Parent.Parent.BuildMode)

local DRAG = 8 -- px a press must travel to become a drag
local DOUBLE_CLICK = 0.35
local LONG_PRESS = 0.4
local MOUSE_SLOP, TOUCH_SLOP = 18, 36 -- px around the pointer that still picks a unit
local PARCHMENT = Color3.fromRGB(232, 220, 190)

type Press = { touch: InputObject?, start: Vector3, last: Vector3, time: number, mode: string? }

local function start()
	local player = Players.LocalPlayer
	while player:GetAttribute("Team") == nil do
		player:GetAttributeChangedSignal("Team"):Wait()
	end
	local team: number = player:GetAttribute("Team")
	Camera.start(team)
	if team == 0 then
		return -- spectators only get the camera
	end

	local matchState = ReplicatedStorage:WaitForChild("MatchState")
	local units = workspace:WaitForChild("Units")
	local structures = workspace:WaitForChild("Structures")
	local resources = workspace:WaitForChild("Resources")

	local allParams, solidParams = RaycastParams.new(), RaycastParams.new()
	allParams.FilterType, solidParams.FilterType = Enum.RaycastFilterType.Include, Enum.RaycastFilterType.Include
	allParams.FilterDescendantsInstances = { units, structures, resources }
	solidParams.FilterDescendantsInstances = { structures, resources }

	local gui = Instance.new("ScreenGui")
	gui.Name = "SelectionBox"
	gui.ResetOnSpawn = false
	local box = Instance.new("Frame")
	box.BackgroundColor3 = PARCHMENT
	box.BackgroundTransparency = 0.9
	box.BorderSizePixel = 0
	box.Visible = false
	local stroke = Instance.new("UIStroke")
	stroke.Color = PARCHMENT
	stroke.Thickness = 1.5
	stroke.Parent = box
	box.Parent = gui
	gui.Parent = player:WaitForChild("PlayerGui")

	local function active(): boolean
		return matchState:GetAttribute("Winner") == nil
	end

	local function visible(part: Instance): boolean
		local state = part:GetAttribute("State")
		return state ~= "Dead" and state ~= "Garrisoned"
	end

	local function isOwn(part: Instance): boolean
		return part.Parent == units and part:GetAttribute("Team") == team and visible(part)
	end

	local function screenOf(part: BasePart): Vector3?
		local p, onScreen = workspace.CurrentCamera:WorldToScreenPoint(part.Position)
		return if onScreen then p else nil
	end

	local function entityOn(ray: Ray, params: RaycastParams): BasePart?
		local hit = workspace:Raycast(ray.Origin, ray.Direction * 1000, params)
		local part: Instance? = hit and hit.Instance
		while part and part:GetAttribute("EntityId") == nil do -- structures have greybox children
			part = part.Parent
		end
		return part :: BasePart?
	end

	-- Entity part under a screen point; unit parts are thin, so fall back to the nearest unit within `slop` px.
	local function pick(pos: Vector3, slop: number): BasePart?
		local ray = workspace.CurrentCamera:ScreenPointToRay(pos.X, pos.Y)
		local part = entityOn(ray, allParams)
		if part and part.Parent == units and not visible(part) then
			part = entityOn(ray, solidParams) -- garrisoned units sit inside the keep: click through them
		end
		if not part then
			local best = slop
			for _, unit in units:GetChildren() do
				local s = visible(unit) and screenOf(unit :: BasePart)
				if s and (Vector2.new(s.X - pos.X, s.Y - pos.Y)).Magnitude < best then
					best, part = Vector2.new(s.X - pos.X, s.Y - pos.Y).Magnitude, unit :: BasePart
				end
			end
		end
		return part
	end

	local function ownOnScreen(filter: (BasePart, Vector3) -> boolean): { number }
		local out = {}
		for _, unit in units:GetChildren() do
			local s = isOwn(unit) and screenOf(unit :: BasePart)
			if s and filter(unit :: BasePart, s) then
				table.insert(out, unit:GetAttribute("EntityId"))
			end
		end
		return out
	end

	local function select(ids: { number }, add: boolean)
		if add then
			local merged = Orders.ownUnits(team)
			for _, id in ids do
				if not table.find(merged, id) then
					table.insert(merged, id)
				end
			end
			ids = merged
		end
		Selection.set(ids)
	end

	local function without(id: number): { number }
		local ids = table.clone(Selection.ids)
		table.remove(ids, table.find(ids, id))
		return ids
	end

	local lastId, lastTime = nil, 0
	local function click(part: BasePart?, add: boolean)
		if not part then
			if not add then
				Selection.clear()
			end
			return
		end
		local id = part:GetAttribute("EntityId")
		if not isOwn(part) then
			Selection.set({ id }) -- enemy / structure / resource: inspect only
			return
		end
		local now = os.clock()
		if id == lastId and now - lastTime < DOUBLE_CLICK then
			local typeId = part:GetAttribute("TypeId")
			select(ownOnScreen(function(unit)
				return unit:GetAttribute("TypeId") == typeId
			end), add)
		elseif add and Selection.has(id) then
			Selection.set(without(id))
		else
			select({ id }, add)
		end
		lastId, lastTime = id, now
	end

	local function boxSelect(a: Vector3, b: Vector3, add: boolean)
		local minX, maxX = math.min(a.X, b.X), math.max(a.X, b.X)
		local minY, maxY = math.min(a.Y, b.Y), math.max(a.Y, b.Y)
		select(ownOnScreen(function(_, s)
			return s.X >= minX and s.X <= maxX and s.Y >= minY and s.Y <= maxY
		end), add)
	end

	local function order(pos: Vector3, slop: number, attackMove: boolean): boolean
		local target = if attackMove then nil else pick(pos, slop)
		return Orders.issue(team, target, Camera.groundAt(pos.X, pos.Y), attackMove)
	end

	local press: Press?
	Build.start(team)

	-- Mouse buttons do not keep one InputObject for their lifetime; touches do.
	local function ownsPress(input: InputObject, mouseType: Enum.UserInputType): boolean
		if not press then
			return false
		end
		return if press.touch then input == press.touch else input.UserInputType == mouseType
	end

	-- gameProcessed can't be trusted: any other script binding the mouse through
	-- ContextActionService marks every click as processed. Ask the GUI directly instead.
	local playerGui = player:WaitForChild("PlayerGui")
	local function overGui(pos: Vector3): boolean
		for _, obj in playerGui:GetGuiObjectsAtPosition(pos.X, pos.Y) do
			if obj.Active or obj:IsA("GuiButton") then
				return true
			end
		end
		return false
	end

	UserInputService.InputBegan:Connect(function(input)
		local t = input.UserInputType
		local pointer = t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.MouseButton2 or t == Enum.UserInputType.Touch
		if not active() or (pointer and overGui(input.Position)) or (not pointer and UserInputService:GetFocusedTextBox()) then
			return
		end
		if BuildMode.current then -- placing a structure: no selection, no orders
			if t == Enum.UserInputType.MouseButton2 or input.KeyCode == Enum.KeyCode.Escape or (pointer and press) then
				press = nil -- right click, Escape or a second finger cancels
				BuildMode.set(nil)
			elseif pointer then
				press = { touch = if t == Enum.UserInputType.Touch then input else nil, start = input.Position, last = input.Position, time = os.clock(), mode = "build" }
				Build.pointer = input.Position
				Build.anchor = if BuildMode.current == "Wall" then Build.point(input.Position) else nil
			end
			return
		end
		if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then
			if press then -- second finger: the pinch owns this gesture
				press = nil
				box.Visible = false
			elseif t == Enum.UserInputType.MouseButton1 and UserInputService:IsKeyDown(Enum.KeyCode.A) and order(input.Position, 0, true) then
				return
			else
				press = {
					touch = if t == Enum.UserInputType.Touch then input else nil,
					start = input.Position,
					last = input.Position,
					time = os.clock(),
				}
			end
		elseif t == Enum.UserInputType.MouseButton2 then
			order(input.Position, MOUSE_SLOP, false)
		elseif input.KeyCode == Enum.KeyCode.S then
			Orders.plain(team, "Stop")
		elseif input.KeyCode == Enum.KeyCode.H then
			Orders.plain(team, "Hold")
		end
	end)

	UserInputService.InputChanged:Connect(function(input)
		local p = press
		if input.UserInputType == Enum.UserInputType.MouseMovement then
			Build.pointer = input.Position -- the ghost follows the mouse even with no button down
		end
		if not p or not ownsPress(input, Enum.UserInputType.MouseMovement) then
			return
		end
		local pos = input.Position
		if p.mode == "build" then
			Build.pointer = pos
			return
		end
		if not p.mode and (pos - p.start).Magnitude > DRAG then
			p.mode = if p.touch and os.clock() - p.time < LONG_PRESS then "pan" else "box"
		end
		if p.mode == "pan" then
			Camera.pan(pos.X - p.last.X, pos.Y - p.last.Y)
		elseif p.mode == "box" then
			box.Position = UDim2.fromOffset(math.min(p.start.X, pos.X), math.min(p.start.Y, pos.Y))
			box.Size = UDim2.fromOffset(math.abs(pos.X - p.start.X), math.abs(pos.Y - p.start.Y))
			box.Visible = true
		end
		p.last = pos
	end)

	UserInputService.InputEnded:Connect(function(input)
		local p = press
		if not p or not ownsPress(input, Enum.UserInputType.MouseButton1) then
			return
		end
		press = nil
		box.Visible = false
		if not active() or p.mode == "pan" then
			return
		end
		local pos = input.Position
		local add = UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) or UserInputService:IsKeyDown(Enum.KeyCode.RightShift)
		if p.mode == "build" then
			-- walls chain; anything else leaves build mode after one placement unless Shift is held
			if BuildMode.current and Build.place() > 0 and BuildMode.current ~= "Wall" and not add then
				BuildMode.set(nil)
			end
		elseif p.mode == "box" then
			boxSelect(p.start, pos, add)
		elseif not p.touch then
			click(pick(pos, MOUSE_SLOP), add)
		elseif os.clock() - p.time >= LONG_PRESS then
			Selection.clear() -- a tap on the ground is an order, so this is how touch deselects
		else
			local part = pick(pos, TOUCH_SLOP)
			-- own unit: select it. Anything else: order the selection, or select/clear when nothing is selected.
			if (part and isOwn(part)) or not Orders.issue(team, part, Camera.groundAt(pos.X, pos.Y)) then
				click(part, false)
			end
		end
	end)

	-- A and S are order keys while own units are selected; the arrow keys always pan.
	Selection.Changed:Connect(function()
		Camera.wasd = #Orders.ownUnits(team) == 0
	end)

	-- Drop units from the selection when the server removes them.
	units.ChildRemoved:Connect(function(part)
		local id = part:GetAttribute("EntityId")
		if Selection.has(id) then
			Selection.set(without(id))
		end
	end)
end

return { start = start }
