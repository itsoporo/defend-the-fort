--!strict
-- Army input: selection (shared Selection module) and orders (Input/Orders). The player walks a ghost
-- character with Roblox's default camera and movement, so W/A/S/D and camera drags are never used here.
-- Mouse: left click/drag selects (Ctrl or Shift toggles/adds, double click = same type within SIMILAR_RADIUS studs,
-- Ctrl+double click = all of that type on screen), short still right click orders, G arms attack-move for the
-- next left click (G, right click or Q disarms). Keys: R stop, H hold, B disperse, Ctrl+A all fighters,
-- V = fighters-only filter, Q closes the newest popup else clears the selection (Escape is never bound: Roblox owns
-- it), 1-5 control groups (Ctrl+digit saves, digit recalls, double tap centres the camera).
-- Ctrl + right click draws a waypoint path (Input/Waypoints): releasing Ctrl or Enter sends it as one Move with `path`, Q cancels.
-- Hold F: formation preview at the mouse (discs under the slots); wheel or Q / E cycle Line / Column / Wedge /
-- Box / Circle / Staggered, Shift+wheel = units per rank, Ctrl+wheel = spacing; a left click sends the order, releasing F
-- or a right click just cancels. Keys come from Config/Keys; InputContext says which of them are live. Panels, powers,
-- stances and U = upgrade live in the Hud / Powers controllers.
-- Touch: tap selects or orders, long-press drag box-selects, long-press alone deselects.
-- While BuildMode.current is set (Input/Build): left click / tap places, drag lays a row of stakes,
-- walls link two posts,
-- right click, Q or a second finger cancels.
-- While PowerMode.current is set (Controllers/Powers): left click / tap casts, right click or Q cancels.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local RunService = game:GetService("RunService")

local Selection = require(script.Parent.Parent.Selection)
local BillboardKit = require(script.Parent.Parent.UI.BillboardKit)
local Camera = require(script.Parent.Parent.Input.Camera)
local Orders = require(script.Parent.Parent.Input.Orders)
local Build = require(script.Parent.Parent.Input.Build)
local BuildMode = require(script.Parent.Parent.BuildMode)
local PowerMode = require(script.Parent.Parent.PowerMode)
local Net = require(ReplicatedStorage.Shared.Net)
local Game = require(ReplicatedStorage.Shared.Config.Game)
local Keys = require(ReplicatedStorage.Shared.Config.Keys)
local Formations = require(ReplicatedStorage.Shared.Formations)
local InputContext = require(script.Parent.Parent.InputContext)
local FormationPreview = require(script.Parent.Parent.Input.FormationPreview)
local Waypoints = require(script.Parent.Parent.Input.Waypoints)
local Popups = require(script.Parent.Parent.UI.Popups)

local DRAG = 8 -- px a press must travel to become a drag
local DOUBLE_CLICK = 0.35
local LONG_PRESS = 0.4
local MOUSE_SLOP, TOUCH_SLOP = 18, 36 -- px around the pointer that still picks a unit
local SIMILAR_RADIUS = 40 -- studs: double click selects the same type this close to the clicked unit
local GROUP_TAP = 0.4 -- s between two taps of a group digit that centre the camera
local GROUP_KEYS = { [Enum.KeyCode.One] = 1, [Enum.KeyCode.Two] = 2, [Enum.KeyCode.Three] = 3, [Enum.KeyCode.Four] = 4, [Enum.KeyCode.Five] = 5 } -- Keys.SelectGroup
local GAP_STEP, GAP_MIN, GAP_MAX = 0.2, 1, 8 -- spacing wheel step; the server clamps to the same range

-- Mouse cursor per armed mode. Built-in images for now: swap in the art set's icon_action_AttackMove /
-- icon_action_Build once assets/ui/manifest.json has them (as cursor-sized images, 64 px at most).
local CURSORS = {
	AttackMove = "rbxasset://textures/Cursors/CrossMouseIcon.png",
	Build = "rbxasset://textures/Cursors/DragDetector/HoverCursor.png",
	Power = "rbxasset://SystemCursors/Crosshair", -- aiming an overseer power (PowerMode)
}

local RMB_MOVE, RMB_TIME = 6, 0.35 -- px / s: beyond either, a right press was a camera drag

type Press = { touch: InputObject?, start: Vector3, time: number, mode: string? }
type RightPress = { start: Vector3, time: number, moved: number, panel: boolean, path: boolean }
type Shape = { kind: string, perRow: number, gap: number }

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

	local function ctrlDown(): boolean
		return UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) or UserInputService:IsKeyDown(Enum.KeyCode.RightControl)
	end

	local function shiftDown(): boolean
		return UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) or UserInputService:IsKeyDown(Enum.KeyCode.RightShift)
	end

	local function addDown(): boolean -- Ctrl, with Shift as an alias
		return ctrlDown() or shiftDown()
	end

	local function idOf(part: Instance): number
		return part:GetAttribute("EntityId") :: number
	end

	local function active(): boolean
		return matchState:GetAttribute("Winner") == nil
	end

	local function visible(part: Instance): boolean
		local state = part:GetAttribute("State")
		return state ~= "Dead" and state ~= "Garrisoned" and part:GetAttribute("Fog") == nil -- Fog: a foe out of sight (Controllers/Fog)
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
		if part and part.Parent == structures and part:GetAttribute("Fog") == 2 then
			part = nil -- a structure in a square never explored is not there yet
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

	-- Fighters-only HUD toggle: group selects (box, double click, Ctrl+double click) leave miners and builders out.
	local function fighters(ids: { number }): { number }
		if not Selection.fightersOnly then
			return ids
		end
		local _, others = Orders.split(ids)
		return others
	end

	local function ownOnScreen(filter: (BasePart, Vector3) -> boolean): { number }
		local out = {}
		for _, unit in units:GetChildren() do
			local s = isOwn(unit) and screenOf(unit :: BasePart)
			if s and filter(unit :: BasePart, s) then
				table.insert(out, idOf(unit))
			end
		end
		return fighters(out)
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
			if ctrlDown() then -- Ctrl + double click: every one of that type on screen
				select(ownOnScreen(function(unit)
					return unit:GetAttribute("TypeId") == typeId
				end), add)
			else -- double click: same type close to the clicked unit
				local origin = part.Position
				local out = {}
				for _, unit in units:GetChildren() do
					local p = (unit :: BasePart).Position
					if isOwn(unit) and unit:GetAttribute("TypeId") == typeId and Vector2.new(p.X - origin.X, p.Z - origin.Z).Magnitude <= SIMILAR_RADIUS then
						table.insert(out, idOf(unit))
					end
				end
				out = fighters(out)
				select(if #out > 0 then out else { id }, add) -- a lone miner still selects itself
			end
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
	local rmb: RightPress? -- right button is shared with camera rotation; panel = a HUD panel was open at the press (that click only closes it); path = Ctrl was held (a waypoint)
	local mousePos: Vector3?
	local shape: Shape = { kind = "Line", perRow = Game.FormationRow, gap = Game.FormationSpacing } -- the F formation (kept between uses)
	local formation = { active = false, count = 0, anchor = nil :: Vector3? } -- F held: preview shown; press = plant it, drag away = spread it, release = send
	local attackArmed = false -- G pressed: the next left click attack-moves

	local function refreshCursor()
		UserInputService.MouseIcon = if attackArmed then CURSORS.AttackMove
			elseif PowerMode.current then CURSORS.Power
			elseif BuildMode.current then CURSORS.Build
			else ""
	end

	local function armAttack(on: boolean)
		attackArmed = on
		InputContext.set("attack", on)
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
		if BillboardKit.over() then
			return true -- the pointer is on the floating unit panel (UI/Billboard): a BillboardGui is not in GetGuiObjectsAtPosition
		end
		local touchGui = playerGui:FindFirstChild("TouchGui")
		for _, obj in playerGui:GetGuiObjectsAtPosition(pos.X, pos.Y) do
			if obj.Active or obj:IsA("GuiButton") or (touchGui and obj:IsDescendantOf(touchGui)) then
				return true
			end
		end
		return false
	end

	---- Formation (hold F) ----

	local function pointerPos(): Vector3 -- the mouse in the same space as input.Position
		local m = mousePos
		if m then
			return m
		end
		local loc = UserInputService:GetMouseLocation()
		return Vector3.new(loc.X, loc.Y - GuiService:GetGuiInset().Y, 0)
	end

	local function perRow(): number -- never more per rank than there are units
		return math.min(shape.perRow, math.max(formation.count, 1))
	end

	local function showShape() -- the HUD reads these two for its hint row
		player:SetAttribute("FormationName", shape.kind)
		player:SetAttribute("FormationPerRow", perRow())
	end

	local function cycleShape(dir: number)
		local i = table.find(Formations.Types, shape.kind) or 1
		shape.kind = Formations.Types[(i - 1 + dir) % #Formations.Types + 1]
		showShape()
	end

	local WHEEL = "FormationWheel"
	local function onWheel(_: string, state: Enum.UserInputState, input: InputObject): Enum.ContextActionResult
		if state == Enum.UserInputState.Change and formation.active then
			local dir = if input.Position.Z > 0 then 1 else -1
			if shiftDown() then
				shape.perRow = math.clamp(perRow() + dir, 1, math.max(formation.count, 1))
				showShape()
			elseif ctrlDown() then
				shape.gap = math.clamp(math.round((shape.gap + dir * GAP_STEP) * 10) / 10, GAP_MIN, GAP_MAX)
			else
				cycleShape(dir)
			end
		end
		return Enum.ContextActionResult.Sink -- no camera zoom while shaping
	end

	-- Pressing plants the formation where the click landed; the farther the pointer is dragged from there the wider the
	-- units spread (the preview keeps showing their spots); a plain click keeps the usual spacing.
	local function dragGap(): number
		local anchor = formation.anchor
		if not anchor then
			return shape.gap
		end
		local m = pointerPos()
		local to = Camera.groundAt(m.X, m.Y)
		local dist = if to then (to - anchor).Magnitude else 0
		if dist < 2 then
			return shape.gap
		end
		return math.clamp(dist / math.max(2, math.ceil(math.sqrt(formation.count))), GAP_MIN, GAP_MAX)
	end

	local function endFormation(commit: boolean)
		if not formation.active then
			return
		end
		local anchor, gap = formation.anchor, dragGap()
		formation.active = false
		formation.anchor = nil
		ContextActionService:UnbindAction(WHEEL)
		InputContext.set("formation", false)
		FormationPreview.hide()
		player:SetAttribute("FormationName", nil)
		player:SetAttribute("FormationPerRow", nil)
		if commit then
			local m = pointerPos()
			local at = anchor or (if overGui(m) then nil else Camera.groundAt(m.X, m.Y)) -- over the HUD: form up where they stand
			Orders.formation(team, at, perRow(), gap, shape.kind)
		end
	end

	local function beginFormation()
		formation.count = #Orders.ownUnits(team)
		if formation.count == 0 then
			return
		end
		armAttack(false)
		formation.active = true
		InputContext.set("formation", true)
		ContextActionService:BindActionAtPriority(WHEEL, onWheel, false, Enum.ContextActionPriority.High.Value, Enum.UserInputType.MouseWheel)
		showShape()
	end

	RunService.RenderStepped:Connect(function(dt)
		if formation.active then
			local m = pointerPos()
			FormationPreview.update(team, shape.kind, formation.count, perRow(), dragGap(), formation.anchor or (if overGui(m) then nil else Camera.groundAt(m.X, m.Y)), dt)
		end
	end)
	Selection.Changed:Connect(function()
		if formation.active then
			formation.count = #Orders.ownUnits(team)
			showShape()
		end
	end)
	UserInputService.WindowFocusReleased:Connect(function()
		endFormation(false) -- F's release would never arrive
	end)

	---- Control groups (1-5) ----

	local groupTap = { n = 0, time = 0 }
	local function recallGroup(n: number)
		local live = {}
		for _, id in Selection.groups[n] or {} do
			local part = units:FindFirstChild(tostring(id))
			if part and part:GetAttribute("State") ~= "Dead" then
				table.insert(live, id)
			end
		end
		if #live == 0 then
			return
		end
		Selection.set(live)
		local now = os.clock()
		if groupTap.n == n and now - groupTap.time < GROUP_TAP then -- double tap: look at them
			local sum = Vector3.zero
			for _, id in live do
				sum += (units:FindFirstChild(tostring(id)) :: BasePart).Position
			end
			local c = sum / #live
			workspace.CurrentCamera:SetAttribute("FocusRequest", Vector3.new(c.X, 0, c.Z)) -- the Camera helper moves the ghost there
		end
		groupTap.n, groupTap.time = n, now
	end

	UserInputService.InputBegan:Connect(function(input)
		local t = input.UserInputType
		local key = input.KeyCode
		local left = t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch
		local pointer = left or t == Enum.UserInputType.MouseButton2
		if not active() or (pointer and overGui(input.Position)) or (not pointer and UserInputService:GetFocusedTextBox()) then
			return
		end
		local ctx = InputContext.get()
		if ctx == "possess" then
			return -- possessing a unit: it owns the keyboard and the mouse
		end
		-- Is `name` (a Keys binding) this key, and live in the current context?
		local function hit(name: string): boolean
			local b = Keys.Bindings[name]
			return key.Name == b.key and table.find(b.contexts, ctx) ~= nil and (not b.ctrl or ctrlDown())
		end
		local group = GROUP_KEYS[key]
		if t == Enum.UserInputType.MouseButton2 then
			if ctx == "formation" then
				endFormation(false) -- right click cancels the preview; its release must not order
			else
				rmb = { start = input.Position, time = os.clock(), moved = 0, panel = ctx == "panel", path = ctrlDown() } -- decided on release
			end
		elseif hit("Cancel") then -- Q backs out of one thing at a time
			press = nil
			box.Visible = false
			if ctx == "waypoint" then
				Waypoints.cancel()
			elseif ctx == "attack" then
				armAttack(false)
			elseif ctx == "power" then
				PowerMode.set(nil)
			elseif ctx == "build" then
				BuildMode.set(nil)
			elseif ctx ~= "panel" and not Popups.closeTop() then -- an open panel closes itself (HUD)
				Selection.clear()
			end
		elseif hit("WaypointCommit") then
			Waypoints.commit(team)
		elseif hit("FightersOnly") then
			Selection.setFightersOnly(not Selection.fightersOnly)
		elseif left and ctx == "formation" then
			local m = pointerPos()
			formation.anchor = Camera.groundAt(m.X, m.Y) -- F only shows the helper: press plants it, release sends it
			return
		elseif left and ctx == "waypoint" then
			return -- drawing a path: clicks do nothing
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
		elseif left and Orders.rallyArmed then -- "Set rally" (Barracks billboard): this click places the rally point, nothing else
			Orders.placeRally(Camera.groundAt(input.Position.X, input.Position.Y))
		elseif left then
			local attackMove = t == Enum.UserInputType.MouseButton1 and (attackArmed or UserInputService:IsKeyDown(Enum.KeyCode.G))
			armAttack(false)
			if press then -- second finger: the camera owns this gesture
				press = nil
				box.Visible = false
			elseif not (attackMove and order(input.Position, 0, true)) then
				press = { touch = if t == Enum.UserInputType.Touch then input else nil, start = input.Position, time = os.clock() }
			end
		elseif group and table.find(Keys.Bindings.SelectGroup.contexts, ctx) then
			if ctrlDown() then
				Selection.saveGroup(group, Orders.ownUnits(team))
			else
				recallGroup(group)
			end
		elseif hit("AttackMove") then
			-- G again disarms. Only with an army to send, and never on top of another armed mode.
			armAttack(not attackArmed and not BuildMode.current and not PowerMode.current and #Orders.ownUnits(team) > 0)
		elseif hit("Stop") then
			armAttack(false)
			Orders.plain(team, "Stop")
		elseif hit("Hold") then
			armAttack(false)
			Orders.plain(team, "Hold")
		elseif hit("Formation") then
			beginFormation()
		elseif hit("FormationNext") then
			cycleShape(1)
		elseif hit("FormationPrev") then
			cycleShape(-1)
		elseif hit("Disperse") then
			armAttack(false)
			Orders.plain(team, "Disperse")
		elseif hit("SelectAll") then
			armAttack(false)
			local all = {}
			for _, unit in units:GetChildren() do
				if isOwn(unit) then
					table.insert(all, idOf(unit))
				end
			end
			local _, army = Orders.split(all)
			Selection.set(army)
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
			-- the box lives in MainFrame, which is scaled (UIScale) and may be offset: convert screen pixels to its space
			local main = box.Parent :: GuiObject
			local uiScale = (main:FindFirstChildOfClass("UIScale") :: UIScale?)
			local k = if uiScale then uiScale.Scale else 1
			local a = (Vector2.new(math.min(p.start.X, pos.X), math.min(p.start.Y, pos.Y)) - main.AbsolutePosition) / k
			box.Position = UDim2.fromOffset(a.X, a.Y)
			box.Size = UDim2.fromOffset(math.abs(pos.X - p.start.X) / k, math.abs(pos.Y - p.start.Y) / k)
			box.Visible = true
		end
	end)

	UserInputService.InputEnded:Connect(function(input)
		if input.KeyCode.Name == Keys.Bindings.Formation.key then
			if not formation.anchor then -- still holding the mouse: its release sends
				endFormation(false) -- letting go of F without a click just drops the helper
			end
		end
		if input.UserInputType == Enum.UserInputType.MouseButton1 and formation.anchor then
			endFormation(true)
		end
		if input.KeyCode == Enum.KeyCode.LeftControl or input.KeyCode == Enum.KeyCode.RightControl then
			Waypoints.commit(team) -- releasing Ctrl sends the path (nothing happens when none is being drawn)
		end
		if input.UserInputType == Enum.UserInputType.MouseButton2 then
			local r = rmb
			rmb = nil
			-- a short, still right click; anything else was a camera drag
			if r and active() and os.clock() - r.time < RMB_TIME and r.moved < RMB_MOVE and (input.Position - r.start).Magnitude < RMB_MOVE then
				if r.panel then
					return -- the HUD closes its open panel on this click; it is not an order
				elseif r.path and #Orders.ownUnits(team) > 0 and not (BuildMode.current or PowerMode.current or attackArmed) then
					Waypoints.add(team, Camera.groundAt(input.Position.X, input.Position.Y)) -- Ctrl + right click: one more node
				elseif attackArmed then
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
		endFormation(false)
		Waypoints.cancel()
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
