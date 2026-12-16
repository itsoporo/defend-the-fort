--!strict
-- Army input: selection (shared Selection module) and orders (Input/Orders). The player walks a ghost
-- character with Roblox's default camera and movement, so W/A/S/D and camera drags are never used here.
-- Mouse: left click/drag selects (Ctrl or Shift toggles/adds, double click = all of that type on screen),
-- short still right click orders, G arms attack-move for the next left click (G, right click or Escape disarms). Keys: R stop, H hold, F formation
-- (hold F + Q/E: units per rank), B disperse,
-- Ctrl+A all fighters, Escape clear. (Build keys Z/X/C/V and U = upgrade live in the Hud controller.)
-- Touch: tap selects or orders, long-press drag box-selects, long-press alone deselects.
-- While BuildMode.current is set (Input/Build): left click / tap places, drag lays a row of stakes,
-- walls link two posts,
-- right click, Escape or a second finger cancels.
-- While PowerMode.current is set (Controllers/Powers): left click / tap casts, right click or Escape cancels.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Selection = require(script.Parent.Parent.Selection)
local Camera = require(script.Parent.Parent.Input.Camera)
local Orders = require(script.Parent.Parent.Input.Orders)
local Build = require(script.Parent.Parent.Input.Build)
local BuildMode = require(script.Parent.Parent.BuildMode)
local PowerMode = require(script.Parent.Parent.PowerMode)
local Net = require(ReplicatedStorage.Shared.Net)
local Game = require(ReplicatedStorage.Shared.Config.Game)

local DRAG = 8 -- px a press must travel to become a drag
local DOUBLE_CLICK = 0.35
local LONG_PRESS = 0.4
local MOUSE_SLOP, TOUCH_SLOP = 18, 36 -- px around the pointer that still picks a unit

-- Mouse cursor per armed mode. Built-in images for now: swap in the art set's icon_action_AttackMove /
-- icon_action_Build once assets/ui/manifest.json has them (as cursor-sized images, 64 px at most).
local CURSORS = {
	AttackMove = "rbxasset://textures/Cursors/CrossMouseIcon.png",
	Build = "rbxasset://textures/Cursors/DragDetector/HoverCursor.png",
	Power = "rbxasset://SystemCursors/Crosshair", -- aiming an overseer power (PowerMode)
}

local RMB_MOVE, RMB_TIME = 6, 0.35 -- px / s: beyond either, a right press was a camera drag

type Press = { touch: InputObject?, start: Vector3, time: number, mode: string? }

local function start()
	local player = Players.LocalPlayer
	while player:GetAttribute("Team") == nil do
		player:GetAttributeChangedSignal("Team"):Wait()
	end
	local team = player:GetAttribute("Team") :: number
	Camera.start(team)
	if team == 0 then
		return -- spectators only walk around
	end

	local matchState = ReplicatedStorage:WaitForChild("MatchState")
	local units = workspace:WaitForChild("Units")
	local structures = workspace:WaitForChild("Structures")
	local resources = workspace:WaitForChild("Resources")

	local allParams, solidParams = RaycastParams.new(), RaycastParams.new()
	allParams.FilterType, solidParams.FilterType = Enum.RaycastFilterType.Include, Enum.RaycastFilterType.Include
	allParams.FilterDescendantsInstances = { units, structures, resources }
	solidParams.FilterDescendantsInstances = { structures, resources }

	-- The drag rectangle is authored in StarterGui.Hud; the Hud controller puts Hud into PlayerGui.
	local box = player:WaitForChild("PlayerGui"):WaitForChild("Hud"):WaitForChild("MainFrame"):WaitForChild("SelectionBox") :: Frame

	local function idOf(part: Instance): number
		return part:GetAttribute("EntityId") :: number
	end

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
		if part and part:IsDescendantOf(structures) then
			while part and part.Parent ~= structures do -- a structure is the direct child; its looks are inside
				part = part.Parent
			end
		end
		while part and part:GetAttribute("EntityId") == nil do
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
				table.insert(out, idOf(unit))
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

	local lastId: number?, lastTime = nil, 0
	local function click(part: BasePart?, add: boolean)
		if not part then
			if not add then
				Selection.clear()
			end
			return
		end
		local id = idOf(part)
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
	local rmb: { start: Vector3, time: number, moved: number }? -- right button is shared with camera rotation
	local mousePos: Vector3?
	local shape: { at: Vector3?, perRow: number } = { at = nil, perRow = Game.FormationRow } -- the F formation (kept between uses)
	local attackArmed = false -- G pressed: the next left click attack-moves

	local function refreshCursor()
		UserInputService.MouseIcon = if attackArmed then CURSORS.AttackMove
			elseif PowerMode.current then CURSORS.Power
			elseif BuildMode.current then CURSORS.Build
			else ""
	end

	local function armAttack(on: boolean)
		attackArmed = on
		refreshCursor()
	end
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
	-- Anything in Roblox's TouchGui (thumbstick area, jump button) counts as GUI too.
	local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui
	local function overGui(pos: Vector3): boolean
		local touchGui = playerGui:FindFirstChild("TouchGui")
		for _, obj in playerGui:GetGuiObjectsAtPosition(pos.X, pos.Y) do
			if obj.Active or obj:IsA("GuiButton") or (touchGui and obj:IsDescendantOf(touchGui)) then
				return true
			end
		end
		return false
	end

	local function ctrlDown(): boolean
		return UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) or UserInputService:IsKeyDown(Enum.KeyCode.RightControl)
	end

	local function addDown(): boolean -- Ctrl, with Shift as an alias
		return ctrlDown() or UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) or UserInputService:IsKeyDown(Enum.KeyCode.RightShift)
	end

	UserInputService.InputBegan:Connect(function(input)
		local t = input.UserInputType
		local key = input.KeyCode
		local left = t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch
		local pointer = left or t == Enum.UserInputType.MouseButton2
		if not active() or (pointer and overGui(input.Position)) or (not pointer and UserInputService:GetFocusedTextBox()) then
			return
		end
		if t == Enum.UserInputType.MouseButton2 then
			rmb = { start = input.Position, time = os.clock(), moved = 0 } -- decided on release
		elseif key == Enum.KeyCode.Escape then
			press = nil
			box.Visible = false
			if attackArmed then -- Escape backs out of one thing at a time
				armAttack(false)
			elseif PowerMode.current then
				PowerMode.set(nil)
			elseif BuildMode.current then
				BuildMode.set(nil)
			else
				Selection.clear()
			end
		elseif left and PowerMode.current then -- aiming a power: cast on release, no selection, no orders
			if press then
				press = nil -- a second finger cancels
				PowerMode.set(nil)
			else
				press = { touch = if t == Enum.UserInputType.Touch then input else nil, start = input.Position, time = os.clock(), mode = "power" }
				PowerMode.pointer = input.Position
			end
		elseif left and BuildMode.current then -- placing a structure: no selection, no orders
			if press then
				press = nil -- a second finger cancels
				BuildMode.set(nil)
			else
				press = { touch = if t == Enum.UserInputType.Touch then input else nil, start = input.Position, time = os.clock(), mode = "build" }
				Build.pointer = input.Position
				Build.anchor = Build.point(input.Position) -- start of a row drag
			end
		elseif left then
			local attackMove = t == Enum.UserInputType.MouseButton1 and (attackArmed or UserInputService:IsKeyDown(Enum.KeyCode.G))
			armAttack(false)
			if press then -- second finger: the camera owns this gesture
				press = nil
				box.Visible = false
			elseif not (attackMove and order(input.Position, 0, true)) then
				press = { touch = if t == Enum.UserInputType.Touch then input else nil, start = input.Position, time = os.clock() }
			end
		elseif key == Enum.KeyCode.G then
			-- G again disarms. Only with an army to send, and never on top of another armed mode.
			armAttack(not attackArmed and not BuildMode.current and not PowerMode.current and #Orders.ownUnits(team) > 0)
		elseif key == Enum.KeyCode.R then
			Orders.plain(team, "Stop")
		elseif key == Enum.KeyCode.H then
			Orders.plain(team, "Hold")
		elseif key == Enum.KeyCode.F then
			-- Forms at the pointer; while F is held, Q / E take one unit off / add one to each rank and
			-- re-form at the same spot (the Powers controller ignores Q / E while F is down).
			local m = mousePos
			shape.at = if m and not overGui(m) then Camera.groundAt(m.X, m.Y) else nil
			shape.perRow = math.min(shape.perRow, math.max(#Orders.ownUnits(team), 1))
			Orders.formation(team, shape.at, shape.perRow, Game.FormationSpacing)
			player:SetAttribute("FormationPerRow", shape.perRow) -- the HUD shows the hint while this is set
		elseif (key == Enum.KeyCode.Q or key == Enum.KeyCode.E) and UserInputService:IsKeyDown(Enum.KeyCode.F) then
			local n = #Orders.ownUnits(team)
			shape.perRow = math.clamp(shape.perRow + (if key == Enum.KeyCode.E then 1 else -1), 1, math.max(n, 1))
			Orders.formation(team, shape.at, shape.perRow, Game.FormationSpacing)
			player:SetAttribute("FormationPerRow", shape.perRow)
		elseif key == Enum.KeyCode.B then
			Orders.plain(team, "Disperse")
		elseif key == Enum.KeyCode.A and ctrlDown() then
			local all = {}
			for _, unit in units:GetChildren() do
				if isOwn(unit) then
					table.insert(all, idOf(unit))
				end
			end
			local _, fighters = Orders.split(all)
			Selection.set(fighters)
		end
	end)

	UserInputService.InputChanged:Connect(function(input)
		local p = press
		if input.UserInputType == Enum.UserInputType.MouseMovement then
			mousePos = input.Position
			Build.pointer = input.Position -- the ghost follows the mouse even with no button down
			PowerMode.pointer = input.Position
			if rmb then
				rmb.moved += input.Delta.Magnitude -- the pointer is locked while the camera rotates: count deltas
			end
		end
		if not p or not ownsPress(input, Enum.UserInputType.MouseMovement) then
			return
		end
		local pos = input.Position
		if p.mode == "build" then
			Build.pointer = pos
			return
		elseif p.mode == "power" then
			PowerMode.pointer = pos
			if p.touch and (pos - p.start).Magnitude > DRAG then
				p.mode = "camera" -- a touch drag pans the camera; lift and tap again to cast
			end
			return
		end
		if not p.mode and (pos - p.start).Magnitude > DRAG then
			-- a quick touch drag is Roblox's camera drag; only a long-press drag draws the box
			p.mode = if p.touch and os.clock() - p.time < LONG_PRESS then "camera" else "box"
		end
		if p.mode == "box" then
			box.Position = UDim2.fromOffset(math.min(p.start.X, pos.X), math.min(p.start.Y, pos.Y))
			box.Size = UDim2.fromOffset(math.abs(pos.X - p.start.X), math.abs(pos.Y - p.start.Y))
			box.Visible = true
		end
	end)

	UserInputService.InputEnded:Connect(function(input)
		if input.KeyCode == Enum.KeyCode.F then
			player:SetAttribute("FormationPerRow", nil)
		end
		if input.UserInputType == Enum.UserInputType.MouseButton2 then
			local r = rmb
			rmb = nil
			-- a short, still right click; anything else was a camera drag
			if r and active() and os.clock() - r.time < RMB_TIME and r.moved < RMB_MOVE and (input.Position - r.start).Magnitude < RMB_MOVE then
				if attackArmed then
					armAttack(false)
				elseif PowerMode.current then
					PowerMode.set(nil)
				elseif BuildMode.current then
					BuildMode.set(nil)
				else
					order(input.Position, MOUSE_SLOP, false)
				end
			end
			return
		end
		local p = press
		if not p or not ownsPress(input, Enum.UserInputType.MouseButton1) then
			return
		end
		press = nil
		box.Visible = false
		if not active() or p.mode == "camera" then
			return
		end
		local pos = input.Position
		local add = addDown()
		if p.mode == "power" then
			PowerMode.cast(Camera.groundAt(pos.X, pos.Y))
		elseif p.mode == "build" then
			-- wall links chain; anything else leaves build mode after one placement unless Shift/Ctrl is held
			if BuildMode.current and Build.place() > 0 and not Build.chains() and not add then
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

	-- One armed mode at a time, and the cursor follows it. The match ending disarms everything.
	BuildMode.Changed:Connect(function()
		armAttack(false)
	end)
	PowerMode.Changed:Connect(function()
		armAttack(false)
	end)
	matchState:GetAttributeChangedSignal("Winner"):Connect(function()
		armAttack(false)
	end)

	-- An upgraded structure is a new entity: keep it selected.
	Net.Event.OnClientEvent:Connect(function(name, data)
		local i = name == "Upgraded" and table.find(Selection.ids, data.from)
		if i then
			local ids = table.clone(Selection.ids)
			ids[i] = data.to
			Selection.set(ids)
		end
	end)

	-- Drop units from the selection when the server removes them.
	units.ChildRemoved:Connect(function(part)
		local id = idOf(part)
		if Selection.has(id) then
			Selection.set(without(id))
		end
	end)
end

return { start = start }
