-- In-match HUD: resources, train bar, build strip, army stance, selection panel, minimap, end banner.
-- The instances are authored in StarterGui.Hud (tools/studio/bake_hud.luau). This controller only
-- finds them by name, sets properties, connects events and clones Hud.Templates. One tree serves
-- desktop and phone: applyLayout() moves, resizes and rescales the same frames.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Game = require(ReplicatedStorage.Shared.Config.Game)
local Units = require(ReplicatedStorage.Shared.Config.Units)
local Net = require(ReplicatedStorage.Shared.Net)
local Selection = require(script.Parent.Parent.Selection)
local BuildMode = require(script.Parent.Parent.BuildMode)
local Theme = require(script.Parent.Parent.UI.Theme)

local C = Theme.Color
local MAP_X, MAP_Z = Game.Map.halfLength, Game.Map.halfWidth
local STANCES = { "Defend", "Advance", "Retreat" }
local COMMANDS = { "Stop", "Hold", "Garrison", "Ungarrison" }
local STATS = { "Gold", "Mana", "Pop" }
local BUILD_KEYS = { "Z", "X", "C" } -- by Game.BuildOrder; clear of the WASD camera keys
local CONTROLS_HINT = "RMB move \u{B7} A+click attack-move \u{B7} S stop \u{B7} H hold \u{B7} drag to select"

-- Baked desktop metrics (keep in step with bake_hud.luau).
local MARGIN, GAP, BTN = 6, 6, 78
local PANEL_H = 20 + 4 + BTN + 2 * GAP -- train / build bar height
local STANCE_H, HINT_H = 44 + 2 * GAP, 22
local TRAY_W, SEL_W = 324, 264
local PHONE_SLOT_SCALE = 0.62 -- 78 px slots -> 48 px

local Hud = {}

function Hud.start()
	local player = Players.LocalPlayer
	local playerGui = player:WaitForChild("PlayerGui")
	-- The server sets CharacterAutoLoads = false, and StarterGui is only copied into PlayerGui when a
	-- character loads, so take our own copy when it is not there.
	local gui: any = playerGui:FindFirstChild("Hud")
	if not gui then
		gui = StarterGui:WaitForChild("Hud"):Clone()
		gui.Parent = playerGui
	end
	local main: any = gui:WaitForChild("MainFrame")
	local templates: any = gui:WaitForChild("Templates")
	local topBar, trainBar, buildBar, stanceBar = main.TopBar, main.TrainBar, main.BuildBar, main.StanceBar
	local minimap, selection, hintRow, toastFrame, banner = main.Minimap, main.SelectionPanel, main.HintRow, main.Toast, main.EndBanner
	local map, viewRect, body = minimap.Map, minimap.Map.ViewRect, selection.Body

	while player:GetAttribute("Team") == nil do
		player:GetAttributeChangedSignal("Team"):Wait()
	end
	local teamId: number = player:GetAttribute("Team")
	local spectator = teamId ~= 1 and teamId ~= 2
	local shownTeam = spectator and 1 or teamId

	local matchState = ReplicatedStorage:WaitForChild("MatchState")
	local team = matchState:WaitForChild("Team" .. shownTeam)
	local roster = Units.Roster[team:GetAttribute("Faction") or Game.Teams[shownTeam].faction]
	local folders = {
		Unit = Workspace:WaitForChild("Units"),
		Structure = Workspace:WaitForChild("Structures"),
		Resource = Workspace:WaitForChild("Resources"),
	}

	local phone = false
	local drag: InputObject? = nil -- the press currently dragging the minimap
	local toastToken = 0
	local trainSlots: { [string]: any }, buildSlots: { [string]: any } = {}, {}
	local groupRows: { any } = {}
	local markers: { [string]: { any } } = { MinimapUnitDot = {}, MinimapKeep = {}, MinimapCrystal = {} }

	local function attr(name: string): any
		return team:GetAttribute(name) or 0
	end

	local function send(cmd)
		Net.Command:FireServer(cmd)
	end

	local function isPhone(): boolean
		local cam = Workspace.CurrentCamera
		return UserInputService.PreferredInput == Enum.PreferredInput.Touch or (cam ~= nil and cam.ViewportSize.Y < 500)
	end

	local function viewportX(): number
		local cam = Workspace.CurrentCamera
		return if cam then cam.ViewportSize.X else 1280
	end

	---- Top bar numbers (tweened through the baked NumberValues) ----

	local function showNumbers()
		for _, key in STATS do
			local n = math.round(topBar[key .. "Value"].Value)
			topBar[key .. "Label"].Text = if key == "Pop" then `{n}/{attr("PopCap")}` else tostring(n)
		end
	end

	for _, key in STATS do
		local value = topBar[key .. "Value"]
		value.Value = attr(key)
		value.Changed:Connect(showNumbers)
	end

	---- Training and building ----

	local function toast(text: string)
		toastToken += 1
		local token = toastToken
		toastFrame.Label.Text = text
		toastFrame.Visible = true
		task.delay(1.6, function()
			if token == toastToken then
				toastFrame.Visible = false
			end
		end)
	end

	-- Mirrors the server's Train checks; nil = allowed.
	local function trainBlock(def): string?
		if attr("QueueCount") >= Game.MaxQueue then
			return "Training queue is full"
		elseif attr("Pop") + def.pop > attr("PopCap") then
			return "Population full"
		elseif attr("Gold") < def.gold then
			return "Not enough gold"
		elseif attr("Mana") < def.mana then
			return "Not enough mana"
		end
		return nil
	end

	local function train(unitType: string)
		local why = trainBlock(Units.Defs[unitType])
		if why then
			toast(why)
		else
			send({ type = "Train", unitType = unitType })
		end
	end

	local function pickBuild(structureType: string)
		if BuildMode.current == structureType then
			BuildMode.set(nil)
		elseif attr("Gold") < Game.Structures[structureType].gold then
			toast("Not enough gold")
		else
			BuildMode.set(structureType)
		end
	end

	local function costText(def): string
		local text = `<font color="#{(if attr("Gold") >= def.gold then C.GoldLight else C.Bad):ToHex()}">{def.gold}</font>`
		if (def.mana or 0) > 0 then
			text ..= ` <font color="#{(if attr("Mana") >= def.mana then C.ManaLight else C.Bad):ToHex()}">{def.mana}</font>`
		end
		return text
	end

	local function refreshTeam()
		for _, key in STATS do
			local value, target = topBar[key .. "Value"], attr(key)
			if value:GetAttribute("Target") ~= target then
				value:SetAttribute("Target", target)
				TweenService:Create(value, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Value = target }):Play()
			end
		end
		showNumbers()
		if spectator then
			return
		end
		for id, button in trainSlots do
			local def = Units.Defs[id]
			Theme.setState(button, if trainBlock(def) then "Disabled" else "Normal")
			button.CostLabel.Text = costText(def)
		end
		for id, button in buildSlots do
			local def = Game.Structures[id]
			Theme.setState(button, if BuildMode.current == id then "Active" elseif attr("Gold") < def.gold then "Disabled" else "Normal")
			button.CostLabel.Text = costText(def)
		end
		local placing = BuildMode.current ~= nil
		hintRow.Visible = placing or not phone
		hintRow.Label.Text = if not placing then CONTROLS_HINT elseif phone then "Tap to place" else "Click to place \u{B7} right click to cancel"
		local queued = Units.Defs[attr("QueueType")]
		trainBar.Header.Text = if queued then `{string.upper(queued.name)}  x{attr("QueueCount")}` else Theme.spaced("Muster")
		trainBar.QueueBar.Fill.Size = UDim2.fromScale(if queued then math.clamp(attr("QueueProgress"), 0, 1) else 0, 1)
		for _, stance in STANCES do
			Theme.setState(stanceBar[stance .. "Button"], if attr("Stance") == stance then "Active" else "Normal")
		end
	end

	---- Selection panel ----

	local function findEntity(id: number): Instance?
		local unit = folders.Unit:FindFirstChild(tostring(id))
		if unit then
			return unit
		end
		for _, folder in { folders.Structure, folders.Resource } do
			for _, part in folder:GetChildren() do
				if part:GetAttribute("EntityId") == id then
					return part
				end
			end
		end
		return nil
	end

	local function refreshSelection()
		if spectator then
			return
		end
		local parts, hp, maxHp, counts, order, miners = {}, 0, 0, {}, {}, false
		for _, id in Selection.ids do
			local part = findEntity(id)
			if part then
				table.insert(parts, part)
				hp += part:GetAttribute("HP") or 0
				maxHp += part:GetAttribute("MaxHP") or 0
				local typeId = part:GetAttribute("TypeId") or "?"
				if not counts[typeId] then
					counts[typeId] = 0
					table.insert(order, typeId)
				end
				counts[typeId] += 1
				local unitDef = Units.Defs[typeId]
				miners = miners or (unitDef ~= nil and unitDef.role == "Miner" and part:GetAttribute("Team") == teamId)
			end
		end
		selection.Visible = #parts > 0
		local first = parts[1]
		if not first then
			return
		end

		local kind, typeId = first:GetAttribute("Kind"), first:GetAttribute("TypeId")
		local def = Units.Defs[typeId]
		local own = first:GetAttribute("Team") == teamId
		local ownKeep = own and kind == "Structure" and first:GetAttribute("EntityId") == attr("KeepId")
		local built = Game.Structures[typeId] -- nil for the keep
		local constructing = #parts == 1 and own and built ~= nil and first:GetAttribute("Built") == false
		local many = #parts > 1
		local title, sub = `{#parts} units`, ""
		if many then
			-- one GroupRow per unit type, below
		elseif kind == "Resource" then
			title = `{typeId} crystal`
			sub = `Amount {first:GetAttribute("Amount") or 0}{if first:GetAttribute("Rich") then " (rich)" else ""}`
		elseif built then
			title = built.name
			sub = if first:GetAttribute("Built") == false then "Under construction" else `{own and "Your" or "Enemy"} structure`
		elseif kind == "Structure" then
			title = typeId
			sub = `{own and "Your" or "Enemy"} keep, garrison {first:GetAttribute("GarrisonCount") or 0}/{Game.Keep.capacity}`
		else
			title = def and def.name or typeId
			sub = `{own and "" or "Enemy "}{def and def.role or "Unit"}, {first:GetAttribute("State") or "Idle"}`
		end
		selection.Header.Text = Theme.spaced(title)
		body.SubLabel.Text = sub
		body.SubLabel.Visible = not many
		body.Groups.Visible = many
		for i = 1, math.max(#groupRows, if many then #order else 0) do
			local row = groupRows[i]
			if not row then
				row = templates.GroupRow:Clone()
				row.LayoutOrder = i
				row.Parent = body.Groups
				groupRows[i] = row
			end
			local id = if many then order[i] else nil
			row.Visible = id ~= nil
			if id then
				row.CountLabel.Text = tostring(counts[id])
				row.NameLabel.Text = if Units.Defs[id] then Units.Defs[id].name else id
			end
		end
		body.HpBar.Visible = maxHp > 0
		body.HpBar.Fill.Size = UDim2.fromScale(if maxHp > 0 then math.clamp(hp / maxHp, 0, 1) else 0, 1)
		body.HpBar.HpText.Text = `{math.ceil(hp)} / {maxHp}`
		body.ProgressBar.Visible = constructing
		body.ProgressBar.Fill.Size = UDim2.fromScale(math.clamp(first:GetAttribute("Progress") or 0, 0, 1), 1)
		body.BuildTip.Visible = miners

		local unitCmds = own and kind == "Unit"
		for _, name in COMMANDS do
			body.Commands[name .. "Button"].Visible = if name == "Ungarrison" then ownKeep else unitCmds
		end
		body.Commands.UngarrisonButton.Caption.Text = `UNGARRISON ({first:GetAttribute("GarrisonCount") or 0})`
		body.Commands.Visible = unitCmds or ownKeep
	end

	---- Minimap ----

	local function refreshMap()
		local used = { MinimapUnitDot = 0, MinimapKeep = 0, MinimapCrystal = 0 }
		local function put(templateName: string, part: Instance, color: Color3)
			if not part:IsA("BasePart") then
				return
			end
			local pool = markers[templateName]
			used[templateName] += 1
			local marker = pool[used[templateName]]
			if not marker then
				marker = templates[templateName]:Clone()
				marker.Parent = map
				table.insert(pool, marker)
			end
			marker.Position = UDim2.fromScale((part.Position.X + MAP_X) / (2 * MAP_X), (part.Position.Z + MAP_Z) / (2 * MAP_Z))
			marker.BackgroundColor3 = color
			marker.Visible = true
		end
		for _, part in folders.Resource:GetChildren() do
			put("MinimapCrystal", part, if part:GetAttribute("TypeId") == "Mana" then C.Mana else C.GoldDark)
		end
		for _, part in folders.Structure:GetChildren() do
			put("MinimapKeep", part, C.Team[part:GetAttribute("Team")] or C.Team[0])
		end
		for _, part in folders.Unit:GetChildren() do
			local state = part:GetAttribute("State")
			if state ~= "Garrisoned" and state ~= "Dead" then
				put("MinimapUnitDot", part, C.Team[part:GetAttribute("Team")] or C.Team[0])
			end
		end
		for templateName, pool in markers do
			for i = used[templateName] + 1, #pool do
				pool[i].Visible = false
			end
		end

		-- Camera view: where the four screen corners hit the ground; around Focus if any ray misses the ground.
		local cam = Workspace.CurrentCamera
		if not cam then
			return
		end
		local vp = cam.ViewportSize
		local minX, maxX, minZ, maxZ = math.huge, -math.huge, math.huge, -math.huge
		for _, corner in { Vector2.zero, Vector2.new(vp.X, 0), Vector2.new(0, vp.Y), vp } do
			local ray = cam:ViewportPointToRay(corner.X, corner.Y)
			if ray.Direction.Y > -0.02 then
				minX = math.huge
				break
			end
			local hit = ray.Origin + ray.Direction * (-ray.Origin.Y / ray.Direction.Y)
			minX, maxX = math.min(minX, hit.X), math.max(maxX, hit.X)
			minZ, maxZ = math.min(minZ, hit.Z), math.max(maxZ, hit.Z)
		end
		local focus = cam:GetAttribute("Focus")
		if minX == math.huge and typeof(focus) == "Vector3" then
			minX, maxX, minZ, maxZ = focus.X - 45, focus.X + 45, focus.Z - 30, focus.Z + 30
		end
		viewRect.Visible = minX ~= math.huge
		if viewRect.Visible then
			viewRect.Position = UDim2.fromScale((minX + MAP_X) / (2 * MAP_X), (minZ + MAP_Z) / (2 * MAP_Z))
			viewRect.Size = UDim2.fromScale((maxX - minX) / (2 * MAP_X), (maxZ - minZ) / (2 * MAP_Z))
		end
	end

	local function focusAt(screen: Vector3)
		local cam = Workspace.CurrentCamera
		if not cam then
			return
		end
		local rel = (Vector2.new(screen.X, screen.Y) - map.AbsolutePosition) / map.AbsoluteSize
		cam:SetAttribute("FocusRequest", Vector3.new((math.clamp(rel.X, 0, 1) * 2 - 1) * MAP_X, 0, (math.clamp(rel.Y, 0, 1) * 2 - 1) * MAP_Z))
	end

	---- Match end ----

	local function onWinner(winner: any)
		if typeof(winner) ~= "number" then
			return
		end
		local won = winner == teamId
		banner.Header.Text = Theme.spaced(if spectator then `Team {winner} wins` elseif won then "The enemy keep has fallen" else "Your keep has fallen")
		banner.Title.Text = Theme.spaced(if spectator then "Match over" elseif won then "Victory" else "Defeat")
		banner.Title.TextColor3 = won and C.Crimson or C.Ink
		banner.Visible = true
	end

	---- Layout: one tree, moved and rescaled for desktop / narrow desktop / phone ----

	local function applyLayout()
		phone = isPhone()
		local scale = phone and PHONE_SLOT_SCALE or 1
		local trainW, buildW = #roster * (BTN + GAP) + GAP, #Game.BuildOrder * (BTN + GAP) + GAP -- unscaled
		local trayW = phone and 222 or TRAY_W
		-- Build strip beside the train bar when everything fits in one row, else stacked above it.
		local stacked = phone or viewportX() < trainW + buildW + TRAY_W + SEL_W + 6 * MARGIN
		local panelH = PANEL_H * scale
		local columnH = MARGIN + panelH + (if stacked then MARGIN + panelH else 0)
		-- Desktop: slide the stance tray and minimap right when the left cluster reaches under the centre.
		local leftEnd = if spectator then 0 else MARGIN + trainW * scale + (if stacked then 0 else MARGIN + buildW * scale)
		local shift = if phone or spectator then 0 else math.max(0, leftEnd + MARGIN + trayW / 2 - viewportX() / 2)

		topBar.Scale.Scale = phone and 0.72 or 1
		banner.Scale.Scale = phone and 0.7 or 1
		local mapW = phone and 168 or 300
		minimap.Size = UDim2.fromOffset(mapW, math.round(mapW * MAP_Z / MAP_X))
		minimap.AnchorPoint = phone and Vector2.new(1, 0) or Vector2.new(0.5, 1)
		minimap.Position = phone and UDim2.new(1, -MARGIN, 0, MARGIN) or UDim2.new(0.5, shift, 1, -(STANCE_H + 2 * MARGIN))
		stanceBar.Size = UDim2.fromOffset(trayW, STANCE_H)
		stanceBar.Position = UDim2.new(0.5, shift, 1, -MARGIN)
		trainBar.Scale.Scale, buildBar.Scale.Scale = scale, scale
		trainBar.Size, buildBar.Size = UDim2.fromOffset(trainW, PANEL_H), UDim2.fromOffset(buildW, PANEL_H)
		buildBar.Position = if stacked then UDim2.new(0, MARGIN, 1, -(2 * MARGIN + panelH)) else UDim2.new(0, 2 * MARGIN + trainW * scale, 1, -MARGIN)
		selection.Size = UDim2.fromOffset(phone and 196 or SEL_W, 0)
		hintRow.Position = UDim2.new(0, MARGIN, 1, -(columnH + MARGIN))
		toastFrame.Position = UDim2.new(0, MARGIN, 1, -(columnH + 2 * MARGIN + HINT_H))
		body.BuildTip.Text = if phone then "BUILD: use the build strip" else "BUILD: Z / X / C or the build strip"
		for _, slots in { trainSlots, buildSlots } do
			for _, button in slots do
				button.Hotkey.Visible = not phone -- no keyboard on touch
			end
		end
		refreshTeam()
	end

	---- Wiring ----

	local function addSlot(template: any, parent: any, order: number, name: string, hotkey: string, onClick: () -> ())
		local button = template:Clone()
		button.Name = name
		button.LayoutOrder = order
		button.NameLabel.Text = string.upper(name)
		button.Hotkey.Text = hotkey
		button.Parent = parent
		button.Activated:Connect(onClick)
		return button
	end

	if spectator then
		for _, frame in { trainBar, buildBar, stanceBar, selection, hintRow, toastFrame } do
			frame.Visible = false
		end
	else
		for i, id in roster do
			trainSlots[id] = addSlot(templates.UnitButton, trainBar.Slots, i, Units.Defs[id].name, tostring(Units.Defs[id].hotkey), function()
				train(id)
			end)
		end
		for i, id in Game.BuildOrder do
			buildSlots[id] = addSlot(templates.BuildButton, buildBar.Slots, i, Game.Structures[id].name, BUILD_KEYS[i] or "", function()
				pickBuild(id)
			end)
		end
		for _, stance in STANCES do
			stanceBar[stance .. "Button"].Activated:Connect(function()
				send({ type = "Stance", stance = stance })
			end)
		end
		for _, name in COMMANDS do
			body.Commands[name .. "Button"].Activated:Connect(function()
				local keepId = team:GetAttribute("KeepId")
				if name == "Ungarrison" then
					send({ type = name, structureId = keepId })
				else
					send({ type = name, unitIds = Selection.ids, structureId = if name == "Garrison" then keepId else nil })
				end
			end)
		end
	end

	applyLayout()
	refreshSelection()
	refreshMap()

	team.AttributeChanged:Connect(refreshTeam)
	Selection.Changed:Connect(refreshSelection)
	BuildMode.Changed:Connect(refreshTeam)
	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(applyLayout)
	if Workspace.CurrentCamera then
		Workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(applyLayout)
	end

	map.InputBegan:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			drag = input
			focusAt(input.Position)
		end
	end)
	UserInputService.InputChanged:Connect(function(input)
		if drag and (input == drag or (drag.UserInputType == Enum.UserInputType.MouseButton1 and input.UserInputType == Enum.UserInputType.MouseMovement)) then
			focusAt(input.Position)
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if drag and (input == drag or input.UserInputType == drag.UserInputType) then
			drag = nil
		end
	end)

	-- Hotkeys: digits train (def.hotkey), Z/X/C pick a structure, Escape cancels placing. Never while typing.
	-- The `processed` flag is ignored on purpose: other scripts in this place mark keys processed.
	UserInputService.InputBegan:Connect(function(input)
		if spectator or input.UserInputType ~= Enum.UserInputType.Keyboard or UserInputService:GetFocusedTextBox() then
			return
		end
		if input.KeyCode == Enum.KeyCode.Escape then
			BuildMode.set(nil)
			return
		end
		local digit = input.KeyCode.Value - Enum.KeyCode.Zero.Value
		for _, id in roster do
			if Units.Defs[id].hotkey == digit then
				train(id)
			end
		end
		local buildType = Game.BuildOrder[table.find(BUILD_KEYS, input.KeyCode.Name) or 0]
		if buildType then
			pickBuild(buildType)
		end
	end)

	onWinner(matchState:GetAttribute("Winner"))
	matchState:GetAttributeChangedSignal("Winner"):Connect(function()
		onWinner(matchState:GetAttribute("Winner"))
	end)
	Net.Event.OnClientEvent:Connect(function(name, data)
		if typeof(data) ~= "table" then
			return
		elseif name == "MatchEnd" then
			onWinner(data.winner)
		elseif name == "Built" and not spectator and data.team == teamId and Game.Structures[data.typeId] then
			toast(`{Game.Structures[data.typeId].name} complete`)
		end
	end)

	while true do -- ~5 Hz: minimap and the live numbers in the selection panel
		task.wait(0.2)
		refreshMap()
		refreshSelection()
	end
end

return Hud
