-- In-match HUD: resources, train bar, army stance, selection panel, minimap, match-end banner.
-- Edge strips only, so the lane stays visible. Rebuilt from scratch when the layout flips desktop <-> phone.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Game = require(ReplicatedStorage.Shared.Config.Game)
local Units = require(ReplicatedStorage.Shared.Config.Units)
local Net = require(ReplicatedStorage.Shared.Net)
local Selection = require(script.Parent.Parent.Selection)
local Theme = require(script.Parent.Parent.UI.Theme)

local C, F, new = Theme.Color, Theme.Font, Theme.new
local MAP_X, MAP_Z = Game.Map.halfLength, Game.Map.halfWidth
local MARGIN = 6
local STANCES = { "Defend", "Advance", "Retreat" }
local COMMANDS = { "Stop", "Hold", "Garrison", "Ungarrison" }
local STATS = { "Gold", "Mana", "Pop" }
local STAT_COLOR = { Gold = C.Gold, Mana = C.Mana, Pop = C.Cream }

local Hud = {}

function Hud.start()
	local player = Players.LocalPlayer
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

	local gui = new("ScreenGui", {
		Name = "Hud",
		ResetOnSpawn = false,
		DisplayOrder = 10,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets, -- stays inside notches and the Roblox top bar
	}, player:WaitForChild("PlayerGui"))

	local ui: any = {}
	local phone = false
	local winner: number? = nil
	local drag: InputObject? = nil -- the press currently dragging the minimap
	local toastToken = 0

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

	---- Top bar numbers (tweened) ----

	local values: { [string]: NumberValue } = {}

	local function showNumbers()
		for _, key in STATS do
			local n = math.round(values[key].Value)
			ui[key].Text = if key == "Pop" then `{n}/{attr("PopCap")}` else tostring(n)
		end
	end

	for _, key in STATS do
		local value = Instance.new("NumberValue")
		value.Value = attr(key)
		value.Changed:Connect(showNumbers)
		values[key] = value
	end

	---- Training ----

	local function toast(text: string)
		toastToken += 1
		local token = toastToken
		ui.toast.Text = text
		ui.toast.Visible = true
		task.delay(1.6, function()
			if token == toastToken then
				ui.toast.Visible = false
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

	local function costText(def): string
		local text = `<font color="#{(if attr("Gold") >= def.gold then C.GoldLight else C.Bad):ToHex()}">{def.gold}</font>`
		if def.mana > 0 then
			text ..= ` <font color="#{(if attr("Mana") >= def.mana then C.ManaLight else C.Bad):ToHex()}">{def.mana}</font>`
		end
		return text
	end

	local function refreshTeam()
		for key, value in values do
			local target = attr(key)
			if value:GetAttribute("Target") ~= target then
				value:SetAttribute("Target", target)
				TweenService:Create(value, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Value = target }):Play()
			end
		end
		showNumbers()
		if spectator then
			return
		end
		for id, slot in ui.train do
			local def = Units.Defs[id]
			Theme.setState(slot.button, if trainBlock(def) then "Disabled" else "Normal")
			slot.cost.Text = costText(def)
		end
		local queued = Units.Defs[attr("QueueType")]
		ui.queueLabel.Text = if queued then `{string.upper(queued.name)}  x{attr("QueueCount")}` else Theme.spaced("Muster")
		ui.queueFill.Size = UDim2.fromScale(if queued then math.clamp(attr("QueueProgress"), 0, 1) else 0, 1)
		for stance, button in ui.stance do
			Theme.setState(button, if attr("Stance") == stance then "Active" else "Normal")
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
		local parts, hp, maxHp, counts, order = {}, 0, 0, {}, {}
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
			end
		end
		ui.selection.Visible = #parts > 0
		local first = parts[1]
		if not first then
			return
		end

		local kind, typeId = first:GetAttribute("Kind"), first:GetAttribute("TypeId")
		local def = Units.Defs[typeId]
		local own = first:GetAttribute("Team") == teamId
		local ownKeep = own and kind == "Structure" and first:GetAttribute("EntityId") == attr("KeepId")
		local title, sub
		if #parts > 1 then
			local groups = {}
			for _, id in order do
				table.insert(groups, `{counts[id]} {Units.Defs[id] and Units.Defs[id].name or id}`)
			end
			title, sub = `{#parts} units`, table.concat(groups, ", ")
		elseif kind == "Resource" then
			title = `{typeId} crystal`
			sub = `Amount {first:GetAttribute("Amount") or 0}{if first:GetAttribute("Rich") then " (rich)" else ""}`
		elseif kind == "Structure" then
			title = typeId
			sub = `{own and "Your" or "Enemy"} keep, garrison {first:GetAttribute("GarrisonCount") or 0}/{Game.Keep.capacity}`
		else
			title = def and def.name or typeId
			sub = `{own and "" or "Enemy "}{def and def.role or "Unit"}, {first:GetAttribute("State") or "Idle"}`
		end
		ui.selTitle.Text = Theme.spaced(title)
		ui.selSub.Text = sub
		ui.selHpFill.Parent.Visible = maxHp > 0
		ui.selHpFill.Size = UDim2.fromScale(if maxHp > 0 then math.clamp(hp / maxHp, 0, 1) else 0, 1)
		ui.selHpText.Text = `{math.ceil(hp)} / {maxHp}`

		local unitCmds = own and kind == "Unit"
		for name, button in ui.cmd do
			button.Visible = if name == "Ungarrison" then ownKeep else unitCmds
		end
		ui.cmd.Ungarrison.Caption.Text =`UNGARRISON ({first:GetAttribute("GarrisonCount") or 0})`
		ui.selCmds.Visible = unitCmds or ownKeep
	end

	---- Minimap ----

	local function refreshMap()
		local used = 0
		local function put(part: Instance, size: number, shape: string, color: Color3)
			if not part:IsA("BasePart") then
				return
			end
			used += 1
			local marker = ui.markers[used]
			if not marker then
				marker = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), ZIndex = 2 }, ui.map)
				new("UICorner", nil, marker)
				ui.markers[used] = marker
			end
			marker.Position = UDim2.fromScale((part.Position.X + MAP_X) / (2 * MAP_X), (part.Position.Z + MAP_Z) / (2 * MAP_Z))
			marker.Size = UDim2.fromOffset(size, size)
			marker.Rotation = if shape == "diamond" then 45 else 0
			marker.UICorner.CornerRadius = UDim.new(if shape == "dot" then 0.5 else 0, 0)
			marker.BackgroundColor3 = color
			marker.Visible = true
		end
		for _, part in folders.Resource:GetChildren() do
			put(part, 6, "diamond", if part:GetAttribute("TypeId") == "Mana" then C.Mana else C.GoldDark)
		end
		for _, part in folders.Structure:GetChildren() do
			put(part, 8, "square", C.Team[part:GetAttribute("Team")] or C.Team[0])
		end
		for _, part in folders.Unit:GetChildren() do
			local state = part:GetAttribute("State")
			if state ~= "Garrisoned" and state ~= "Dead" then
				put(part, phone and 3 or 4, "dot", C.Team[part:GetAttribute("Team")] or C.Team[0])
			end
		end
		for i = used + 1, #ui.markers do
			ui.markers[i].Visible = false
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
		ui.view.Visible = minX ~= math.huge
		if ui.view.Visible then
			ui.view.Position = UDim2.fromScale((minX + MAP_X) / (2 * MAP_X), (minZ + MAP_Z) / (2 * MAP_Z))
			ui.view.Size = UDim2.fromScale((maxX - minX) / (2 * MAP_X), (maxZ - minZ) / (2 * MAP_Z))
		end
	end

	local function focusAt(screen: Vector3)
		local cam = Workspace.CurrentCamera
		if not cam then
			return
		end
		local rel = (Vector2.new(screen.X, screen.Y) - ui.map.AbsolutePosition) / ui.map.AbsoluteSize
		cam:SetAttribute("FocusRequest", Vector3.new((math.clamp(rel.X, 0, 1) * 2 - 1) * MAP_X, 0, (math.clamp(rel.Y, 0, 1) * 2 - 1) * MAP_Z))
	end

	---- Match end ----

	local function showBanner()
		if not winner or ui.banner then
			return
		end
		local won = winner == teamId
		local head = phone and 22 or 28
		ui.banner = Theme.panel(gui, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.42),
			Size = phone and UDim2.fromOffset(300, 112) or UDim2.fromOffset(440, 156),
		})
		Theme.header(ui.banner, if spectator then `Team {winner} wins` elseif won then "The enemy keep has fallen" else "Your keep has fallen", head)
		Theme.label(ui.banner, {
			Position = UDim2.fromOffset(0, head),
			Size = UDim2.new(1, 0, 1, -head - 22),
			Text = Theme.spaced(if spectator then "Match over" elseif won then "Victory" else "Defeat"),
			TextSize = phone and 32 or 48,
			TextColor3 = won and C.Crimson or C.Ink,
		})
		Theme.divider(ui.banner, { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -16), Size = UDim2.new(0.7, 0, 0, 1) })
	end

	local function onWinner(value: any)
		if typeof(value) == "number" then
			winner = value
			showBanner()
		end
	end

	---- Build ----

	local function build()
		phone = isPhone()
		gui:ClearAllChildren()
		ui = { train = {}, stance = {}, cmd = {}, markers = {} }
		local btn, gap, head, font = phone and 48 or 78, phone and 4 or 6, phone and 16 or 20, phone and 11 or 13
		local stanceH = 44 + 2 * gap

		-- Top bar: Gold / Mana / Population on a near-black strip, each an icon, a number and a caption.
		local cellW, topH, numSize, capSize = phone and 88 or 126, phone and 34 or 42, phone and 15 or 19, phone and 9 or 11
		local top = new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0, MARGIN),
			Size = UDim2.fromOffset(cellW * 3 + 8, topH),
			BackgroundColor3 = C.Header,
			BackgroundTransparency = 0.05,
			Active = true,
		}, gui)
		new("UICorner", { CornerRadius = UDim.new(0, 3) }, top)
		Theme.stroke(top, C.InkMuted, 1)
		for i, key in STATS do
			local cell = new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(4 + (i - 1) * cellW, 0), Size = UDim2.new(0, cellW, 1, 0) }, top)
			local iconSize = phone and 11 or 14
			local icon = if key == "Pop" then Theme.helmet(cell, iconSize + 3, STAT_COLOR[key]) else Theme.crystal(cell, iconSize, STAT_COLOR[key])
			icon.Position = UDim2.new(0, 16, 0.5, 0)
			ui[key] = Theme.label(cell, {
				Position = UDim2.fromOffset(34, 2),
				Size = UDim2.new(1, -36, 0, topH - capSize - 6),
				Font = F.Mono,
				TextSize = numSize,
				TextColor3 = C.Cream,
				TextXAlignment = Enum.TextXAlignment.Left,
			})
			Theme.label(cell, {
				AnchorPoint = Vector2.new(0, 1),
				Position = UDim2.new(0, 34, 1, -3),
				Size = UDim2.new(1, -36, 0, capSize + 1),
				Text = Theme.spaced(key),
				TextSize = capSize,
				TextColor3 = C.ParchmentShadow,
				TextXAlignment = Enum.TextXAlignment.Left,
			})
		end

		-- Minimap: above the stance buttons on desktop, top-right on phones.
		local mapW = phone and 168 or 300
		local mapPanel = Theme.panel(gui, {
			AnchorPoint = phone and Vector2.new(1, 0) or Vector2.new(0.5, 1),
			Position = phone and UDim2.new(1, -MARGIN, 0, MARGIN) or UDim2.new(0.5, 0, 1, -(stanceH + 2 * MARGIN)),
			Size = UDim2.fromOffset(mapW, math.round(mapW * MAP_Z / MAP_X)),
		})
		ui.map = new("TextButton", { Text = "", AutoButtonColor = false, BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ClipsDescendants = true }, mapPanel)
		ui.view = new("Frame", { BackgroundTransparency = 1, ZIndex = 3 }, ui.map)
		Theme.stroke(ui.view, C.Ink, 1.5)
		ui.map.InputBegan:Connect(function(input: InputObject)
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				drag = input
				focusAt(input.Position)
			end
		end)

		if not spectator then
			-- Train bar (bottom-left). The header strip doubles as the queue readout.
			local trainW, trainH = #roster * (btn + gap) + gap, head + 4 + btn + 2 * gap
			local trainPanel = Theme.panel(gui, { AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, MARGIN, 1, -MARGIN), Size = UDim2.fromOffset(trainW, trainH) })
			ui.queueLabel = Theme.header(trainPanel, "", head)
			ui.queueFill = Theme.bar(trainPanel, { Position = UDim2.fromOffset(0, head), Size = UDim2.new(1, 0, 0, 4) })
			for i, id in roster do
				local def = Units.Defs[id]
				local chipH, nameTop = phone and 16 or 22, phone and 3 or 17
				local button = Theme.button(trainPanel, {
					Text = "",
					Position = UDim2.fromOffset(gap + (i - 1) * (btn + gap), head + 4 + gap),
					Size = UDim2.fromOffset(btn, btn),
				})
				if not phone then -- hotkey badge; no keyboard on touch
					Theme.label(button, {
						Position = UDim2.fromOffset(3, 3),
						Size = UDim2.fromOffset(13, 13),
						BackgroundColor3 = C.Header,
						BackgroundTransparency = 0.1,
						Text = tostring(def.hotkey),
						Font = F.Mono,
						TextSize = 11,
						TextColor3 = C.Cream,
					})
				end
				local name = Theme.label(button, {
					Name = "Ink",
					Position = UDim2.fromOffset(3, nameTop),
					Size = UDim2.new(1, -6, 1, -(nameTop + chipH + 4)),
					Text = string.upper(def.name),
					TextScaled = true,
				})
				new("UITextSizeConstraint", { MaxTextSize = phone and 12 or 16, MinTextSize = 7 }, name)
				local cost = Theme.label(button, {
					AnchorPoint = Vector2.new(0, 1),
					Position = UDim2.new(0, 2, 1, -2),
					Size = UDim2.new(1, -4, 0, chipH),
					BackgroundColor3 = C.Header,
					BackgroundTransparency = 0.05,
					RichText = true,
					Font = F.Mono,
					TextSize = phone and 11 or 15,
					TextColor3 = C.Cream,
				})
				button.Activated:Connect(function()
					train(id)
				end)
				ui.train[id] = { button = button, cost = cost }
			end
			local hintH = 0
			if not phone then -- controls hint; keyboard and mouse only
				hintH = 22 + MARGIN
				local hint = Theme.label(gui, {
					AnchorPoint = Vector2.new(0, 1),
					Position = UDim2.new(0, MARGIN, 1, -(trainH + 2 * MARGIN)),
					Size = UDim2.fromOffset(0, 22),
					AutomaticSize = Enum.AutomaticSize.X,
					BackgroundColor3 = C.Header,
					BackgroundTransparency = 0.05,
					Font = F.Body,
					TextSize = 14,
					TextColor3 = C.Cream,
					Text = "RMB move \u{B7} A+click attack-move \u{B7} S stop \u{B7} H hold \u{B7} drag to select",
				})
				new("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, hint)
			end
			ui.toast = Theme.label(gui, {
				AnchorPoint = Vector2.new(0, 1),
				Position = UDim2.new(0, MARGIN, 1, -(trainH + 2 * MARGIN + hintH)),
				Size = UDim2.fromOffset(math.max(trainW, 180), 24),
				BackgroundColor3 = C.Header,
				BackgroundTransparency = 0.05,
				Font = F.Body,
				TextSize = font + 2,
				TextColor3 = C.Cream,
				Visible = false,
			})

			-- Army stance (bottom-centre).
			local stanceW = phone and 66 or 100 -- narrower so the wider train bar still clears it at 1024 px
			local tray = new("Frame", {
				AnchorPoint = Vector2.new(0.5, 1),
				Position = UDim2.new(0.5, 0, 1, -MARGIN),
				Size = UDim2.fromOffset(3 * (stanceW + gap) + gap, stanceH),
				BackgroundColor3 = C.Header,
				BackgroundTransparency = 0.05,
				Active = true,
			}, gui)
			new("UICorner", { CornerRadius = UDim.new(0, 3) }, tray)
			for i, stance in STANCES do
				local button = Theme.button(tray, {
					Text = string.upper(stance),
					TextSize = font + 2,
					Position = UDim2.fromOffset(gap + (i - 1) * (stanceW + gap), gap),
					Size = UDim2.fromOffset(stanceW, 44),
				})
				button.Activated:Connect(function()
					send({ type = "Stance", stance = stance })
				end)
				ui.stance[stance] = button
			end

			-- Selection panel (bottom-right); grows upward with its content, hidden when nothing is selected.
			ui.selection = Theme.panel(gui, {
				AnchorPoint = Vector2.new(1, 1),
				Position = UDim2.new(1, -MARGIN, 1, -MARGIN),
				Size = UDim2.fromOffset(phone and 196 or 264, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				Visible = false,
			})
			new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder }, ui.selection)
			ui.selTitle = Theme.header(ui.selection, "", head)
			local body = new("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 2 }, ui.selection)
			new("UIPadding", { PaddingTop = UDim.new(0, gap), PaddingBottom = UDim.new(0, gap), PaddingLeft = UDim.new(0, gap), PaddingRight = UDim.new(0, gap) }, body)
			new("UIListLayout", { Padding = UDim.new(0, gap), SortOrder = Enum.SortOrder.LayoutOrder }, body)
			ui.selSub = Theme.label(body, {
				Size = UDim2.new(1, 0, 0, font + 3),
				Font = F.Body,
				TextSize = font + 1,
				TextColor3 = C.InkMuted,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd,
				LayoutOrder = 1,
			})
			ui.selHpFill = Theme.bar(body, { Size = UDim2.new(1, 0, 0, 12), LayoutOrder = 2 }, C.Hp)
			ui.selHpText = Theme.label(ui.selHpFill.Parent, { Size = UDim2.fromScale(1, 1), Font = F.Mono, TextSize = 10, TextColor3 = C.Cream, ZIndex = 2 })
			ui.selCmds = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 44), LayoutOrder = 3 }, body)
			new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, gap), SortOrder = Enum.SortOrder.LayoutOrder }, ui.selCmds)
			for i, name in COMMANDS do
				local button = Theme.button(ui.selCmds, {
					Text = string.upper(name),
					TextSize = font,
					LayoutOrder = i,
					Size = if name == "Ungarrison" then UDim2.fromScale(1, 1) else UDim2.new(1 / 3, -gap, 1, 0),
				})
				button.Activated:Connect(function()
					local keepId = team:GetAttribute("KeepId")
					if name == "Ungarrison" then
						send({ type = name, structureId = keepId })
					else
						send({ type = name, unitIds = Selection.ids, structureId = if name == "Garrison" then keepId else nil })
					end
				end)
				ui.cmd[name] = button
			end
		end

		refreshTeam()
		refreshSelection()
		refreshMap()
		showBanner()
	end

	build()

	---- Wiring ----

	team.AttributeChanged:Connect(refreshTeam)
	Selection.Changed:Connect(refreshSelection)

	local function relayout()
		if isPhone() ~= phone then
			build()
		end
	end
	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(relayout)
	if Workspace.CurrentCamera then
		Workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(relayout)
	end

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

	-- Number keys train by def.hotkey; never while typing.
	UserInputService.InputBegan:Connect(function(input, processed)
		if spectator or processed or UserInputService:GetFocusedTextBox() or input.UserInputType ~= Enum.UserInputType.Keyboard then
			return
		end
		local digit = input.KeyCode.Value - Enum.KeyCode.Zero.Value
		for _, id in roster do
			if Units.Defs[id].hotkey == digit then
				train(id)
			end
		end
	end)

	onWinner(matchState:GetAttribute("Winner"))
	matchState:GetAttributeChangedSignal("Winner"):Connect(function()
		onWinner(matchState:GetAttribute("Winner"))
	end)
	Net.Event.OnClientEvent:Connect(function(name, data)
		if name == "MatchEnd" and typeof(data) == "table" then
			onWinner(data.winner)
		end
	end)

	while true do -- ~5 Hz: minimap and the live numbers in the selection panel
		task.wait(0.2)
		refreshMap()
		refreshSelection()
	end
end

return Hud
