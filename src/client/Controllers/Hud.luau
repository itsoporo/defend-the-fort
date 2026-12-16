-- In-match HUD: resources, train bar, build strip, army stance, selection panel, minimap, tooltips,
-- controls card, floating numbers, end banner.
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
local Descriptions = require(script.Parent.Parent.UI.Descriptions)

local C = Theme.Color
local MAP_X, MAP_Z = Game.Map.halfLength, Game.Map.halfWidth
local STANCES = { "Defend", "Advance", "Retreat" }
local COMMANDS = { "Stop", "Hold", "Formation", "Garrison", "Ungarrison" }
-- Command captions: with the key on desktop, bare on touch.
local COMMAND_TEXT = { Stop = { "STOP [R]", "STOP" }, Hold = { "HOLD [H]", "HOLD" }, Formation = { "RANKS [F]", "RANKS" }, Garrison = { "GARRISON", "GARRISON" } }
local STATS = { "Gold", "Mana", "Pop" }
local BUILD_KEYS = { "Z", "X", "C", "V" } -- by Game.BuildOrder; clear of WASD
local MAX_FLOATERS = 20
local NUMBER_SIZE = 19 -- baked TextSize of the top-bar numbers

-- Baked desktop metrics (keep in step with bake_hud.luau).
local MARGIN, GAP, BTN = 6, 6, 78
local PANEL_H = 20 + 4 + BTN + 2 * GAP -- train / build bar height
local STANCE_H, TOP_H, HELP_W = 44 + 2 * GAP, 42, 28
local TRAY_W, ARMY_W, SEL_W = 244, 80, 264 -- desktop: stance tray and select-army tray sit side by side
local PHONE_SLOT_SCALE = 0.62 -- 78 px slots -> 48 px

local Hud = {}

function Hud.start()
	local player = Players.LocalPlayer
	local playerGui = player:WaitForChild("PlayerGui")
	-- Roblox copies StarterGui.Hud into PlayerGui when the character spawns. Only if that never
	-- happens do we take our own copy, so there is never a duplicate.
	local gui: any = playerGui:WaitForChild("Hud", 10)
	if not gui then
		gui = StarterGui:WaitForChild("Hud"):Clone()
		gui.Parent = playerGui
	end
	local main: any = gui:WaitForChild("MainFrame")
	local templates: any = gui:WaitForChild("Templates")
	local topBar, trainBar, buildBar, stanceBar = main.TopBar, main.TrainBar, main.BuildBar, main.StanceBar
	local minimap, selection, hintRow, toastFrame, banner = main.Minimap, main.SelectionPanel, main.HintRow, main.Toast, main.EndBanner
	local armyBar, controlsButton, controlsCard, tooltip = main.ArmyBar, main.ControlsButton, main.ControlsCard, main.Tooltip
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
	local markers: { [string]: { any } } = { MinimapUnitDot = {}, MinimapKeep = {}, MinimapCrystal = {}, MinimapStructure = {}, MinimapWall = {} }
	local controlsOpen = true
	local autoCollapse = true -- close the card once the player has found their feet, unless they toggled it
	local orders = 0
	local tipOwner: any = nil -- control the tooltip is showing for
	local tipInput: InputObject? = nil -- touch being watched for a long press
	local suppressUntil = 0 -- a long press must not also click the button
	local floaters: { any } = {}
	local worldFolder: any = nil

	local function attr(name: string): any
		return team:GetAttribute(name) or 0
	end

	local countOrder: () -> ()

	local function send(cmd)
		Net.Command:FireServer(cmd)
		countOrder()
	end

	local function isPhone(): boolean
		local cam = Workspace.CurrentCamera
		return UserInputService.PreferredInput == Enum.PreferredInput.Touch or (cam ~= nil and cam.ViewportSize.Y < 500)
	end

	local function viewportX(): number
		local cam = Workspace.CurrentCamera
		return if cam then cam.ViewportSize.X else 1280
	end

	---- Tooltip: hover with a mouse, long-press on touch ----

	-- Pinned to the hovered control (centred above it, below when there is no room), never the
	-- pointer: mouse positions and the safe-inset frame disagree on some screens.
	local function placeTip()
		if not tipOwner then
			return
		end
		local size, screen = tooltip.AbsoluteSize, main.AbsoluteSize
		local at, own = tipOwner.AbsolutePosition - main.AbsolutePosition, tipOwner.AbsoluteSize
		local y = at.Y - size.Y - 8
		if y < 4 then
			y = at.Y + own.Y + 8
		end
		tooltip.Position = UDim2.fromOffset(
			math.clamp(at.X + (own.X - size.X) / 2, 4, math.max(4, screen.X - size.X - 4)),
			math.clamp(y, 4, math.max(4, screen.Y - size.Y - 4))
		)
	end

	local function hideTip()
		tipOwner = nil
		tooltip.Visible = false
	end

	local function showTip(owner: any, entry: Descriptions.Entry)
		tipOwner = owner
		tooltip.Header.Text = string.upper(entry.title)
		tooltip.Body.Text = entry.text
		placeTip()
		tooltip.Visible = true
		task.defer(placeTip) -- again once the automatic height has settled
	end

	local function tip(control: any, entry: () -> Descriptions.Entry)
		control.MouseEnter:Connect(function()
			if UserInputService.PreferredInput ~= Enum.PreferredInput.Touch then
				showTip(control, entry())
			end
		end)
		control.MouseLeave:Connect(function()
			if tipOwner == control and suppressUntil ~= math.huge then
				hideTip()
			end
		end)
		control.InputBegan:Connect(function(input: InputObject)
			if input.UserInputType ~= Enum.UserInputType.Touch then
				return
			end
			tipInput = input
			task.delay(0.45, function()
				if tipInput == input and input.UserInputState ~= Enum.UserInputState.End then
					suppressUntil = math.huge -- until the finger lifts
					showTip(control, entry())
				end
			end)
		end)
	end

	-- Button click that a tooltip long-press does not trigger.
	local function click(button: any, action: () -> ())
		button.Activated:Connect(function()
			if os.clock() >= suppressUntil then
				action()
			end
		end)
	end

	local function shown(object: any): boolean
		while object and object ~= gui do
			if object:IsA("GuiObject") and not object.Visible then
				return false
			end
			object = object.Parent
		end
		return true
	end

	---- Floating world text: "+50" at a deposit, "<Name> built" ----

	local function floatText(text: string, color: Color3, position: Vector3)
		local floater
		for _, item in floaters do
			if item.free then
				floater = item
				break
			end
		end
		if not floater then
			if #floaters >= MAX_FLOATERS then
				return -- all busy: drop this one
			end
			if not worldFolder then
				worldFolder = templates.WorldFolder:Clone()
				worldFolder.Name = "HudFloatingText"
				worldFolder.Parent = Workspace
			end
			local billboard = templates.FloatingText:Clone()
			local anchor = billboard.Anchor
			anchor.Parent = worldFolder
			billboard.Adornee = anchor
			billboard.Parent = worldFolder
			floater = { gui = billboard, anchor = anchor, free = true }
			table.insert(floaters, floater)
		end
		floater.free = false
		local label = floater.gui.Label
		label.Text, label.TextColor3, label.TextTransparency, label.TextStrokeTransparency = text, color, 0, 0.2
		floater.anchor.Position = position + Vector3.new(0, 3, 0)
		floater.gui.Enabled = true
		TweenService:Create(floater.anchor, TweenInfo.new(1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Position = position + Vector3.new(0, 5.5, 0) }):Play()
		local fade = TweenService:Create(label, TweenInfo.new(1, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { TextTransparency = 1, TextStrokeTransparency = 1 })
		fade.Completed:Once(function()
			floater.gui.Enabled = false
			floater.free = true
		end)
		fade:Play()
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

	local function toast(text: string, bad: boolean?)
		toastToken += 1
		local token = toastToken
		toastFrame.Label.Text = text
		toastFrame.Label.TextColor3 = if bad then C.Bad else C.Cream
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
			toast(why, why == "Not enough gold" or why == "Not enough mana")
			if why == "Population full" then -- red flash on the counter that is in the way
				topBar.PopLabel.TextColor3 = C.Bad
				TweenService:Create(topBar.PopLabel, TweenInfo.new(0.6), { TextColor3 = C.Cream }):Play()
			end
		else
			send({ type = "Train", unitType = unitType })
		end
	end

	-- What a structure costs to start: walls are priced per stud, so one stud is the floor.
	local function buildCost(def): number
		return def.goldPerStud or def.gold
	end

	local function pickBuild(structureType: string)
		if BuildMode.current == structureType then
			BuildMode.set(nil)
		elseif attr("Gold") < buildCost(Game.Structures[structureType]) then
			toast("Not enough gold", true)
		else
			BuildMode.set(structureType)
		end
	end

	local function costText(def): string
		local gold = buildCost(def)
		local text = `<font color="#{(if attr("Gold") >= gold then C.GoldLight else C.Bad):ToHex()}">{gold}{if def.goldPerStud then " / stud" else ""}</font>`
		if (def.mana or 0) > 0 then
			text ..= ` <font color="#{(if attr("Mana") >= def.mana then C.ManaLight else C.Bad):ToHex()}">{def.mana}</font>`
		end
		return text
	end

	local function refreshTeam()
		for _, key in STATS do
			local value, target = topBar[key .. "Value"], attr(key)
			local before = value:GetAttribute("Target")
			if before ~= target then
				value:SetAttribute("Target", target)
				if key ~= "Pop" and before and target - before >= 5 then -- a delivery, not the 1/s trickle: pulse
					local label = topBar[key .. "Label"]
					label.TextSize = NUMBER_SIZE
					TweenService:Create(label, TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, 0, true), { TextSize = NUMBER_SIZE + 6 }):Play()
				end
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
			local training = attr("QueueType") == id -- dark wipe drains as the unit at the head of the queue trains
			button.Cooldown.Visible = training
			button.Cooldown.Size = UDim2.fromScale(1, if training then 1 - math.clamp(attr("QueueProgress"), 0, 1) else 0)
		end
		for id, button in buildSlots do
			local def = Game.Structures[id]
			Theme.setState(button, if BuildMode.current == id then "Active" elseif attr("Gold") < buildCost(def) then "Disabled" else "Normal")
			button.CostLabel.Text = costText(def)
		end
		local placing = BuildMode.current ~= nil
		hintRow.Visible = placing
		hintRow.Label.Text = if phone then "Tap to place" else "Click to place \u{B7} right click to cancel"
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
		local built = Game.Structures[typeId] -- nil for the keep
		local unfinished = first:GetAttribute("Built") == false
		local constructing = #parts == 1 and own and built ~= nil and unfinished
		local many = #parts > 1
		local garrison = first:GetAttribute("GarrisonCount") -- keep and towers
		local capacity = if built then built.capacity else Game.Keep.capacity
		local holds = not many and own and kind == "Structure" and garrison ~= nil and not unfinished
		local upgrade = if not many and own and built and built.upgradeTo and not unfinished then Game.Structures[built.upgradeTo] else nil
		local title, sub = `{#parts} units`, ""
		if many then
			-- one GroupRow per unit type, below
		elseif kind == "Resource" then
			title = `{typeId} crystal`
			sub = `Amount {first:GetAttribute("Amount") or 0}{if first:GetAttribute("Rich") then " (rich)" else ""}`
		elseif built then
			title = built.name
			sub = if not unfinished then `{own and "Your" or "Enemy"} structure` elseif own then "Under construction \u{2014} right-click with miners to help" else "Enemy structure, under construction"
			if holds then
				sub = `Garrison {garrison} / {capacity}`
			end
		elseif kind == "Structure" then
			title = typeId
			sub = `{own and "Your" or "Enemy"} keep. Garrison {garrison or 0} / {capacity}`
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
		body.AttackTip.Visible = own and kind == "Unit" and not phone

		local unitCmds = own and kind == "Unit"
		for _, name in COMMANDS do
			body.Commands[name .. "Button"].Visible = if name == "Ungarrison" then holds else unitCmds
		end
		body.Commands.UngarrisonButton.Caption.Text = `EMPTY ({garrison or 0})`
		body.Commands.Visible = unitCmds or holds
		body.UpgradeButton.Visible = upgrade ~= nil
		if upgrade then
			body.UpgradeButton.Caption.Text = `UPGRADE TO {string.upper(upgrade.name)} [U]  {upgrade.gold}`
			Theme.setState(body.UpgradeButton, if attr("Gold") < upgrade.gold then "Disabled" else "Normal")
		end
	end

	-- The one selected structure of ours, if any (the upgrade and empty buttons act on it).
	local function ownStructure(): any
		local part: any = if #Selection.ids == 1 then findEntity(Selection.ids[1]) else nil
		return if part and part:GetAttribute("Kind") == "Structure" and part:GetAttribute("Team") == teamId then part else nil
	end

	local function tryUpgrade()
		local part = ownStructure()
		local def = part and Game.Structures[part:GetAttribute("TypeId")]
		local to = def and def.upgradeTo and Game.Structures[def.upgradeTo]
		if not to or part:GetAttribute("Built") == false then
			return
		elseif attr("Gold") < to.gold then
			toast("Not enough gold", true)
		else
			send({ type = "Upgrade", structureId = part:GetAttribute("EntityId") })
		end
	end

	---- Minimap ----

	local function refreshMap()
		local used: { [string]: number } = {}
		for templateName in markers do
			used[templateName] = 0
		end
		local function put(templateName: string, part: Instance, color: Color3): any
			if not part:IsA("BasePart") then
				return nil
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
			return marker
		end
		for _, part in folders.Resource:GetChildren() do
			put("MinimapCrystal", part, if part:GetAttribute("TypeId") == "Mana" then C.Mana else C.GoldDark)
		end
		for _, part: any in folders.Structure:GetChildren() do
			local typeId, color = part:GetAttribute("TypeId"), C.Team[part:GetAttribute("Team")] or C.Team[0]
			if typeId == "Wall" then -- a thin line along the part's X axis, Size.X long
				local line = put("MinimapWall", part, color)
				if line then
					local along = part.CFrame.RightVector
					line.Size = UDim2.new(part.Size.X / (2 * MAP_X), 0, 0, 2)
					line.Rotation = math.deg(math.atan2(along.Z, along.X))
				end
			else
				put(if Game.Structures[typeId] then "MinimapStructure" else "MinimapKeep", part, color)
			end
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
		local armyW = phone and 112 or ARMY_W
		local groupW = if phone then trayW else trayW + MARGIN + armyW -- stance + army, centred as one block
		-- Build strip beside the train bar when everything fits in one row, else stacked above it.
		local stacked = phone or viewportX() < trainW + buildW + TRAY_W + ARMY_W + SEL_W + 7 * MARGIN
		local panelH = PANEL_H * scale
		local columnH = MARGIN + panelH + (if stacked then MARGIN + panelH else 0)
		-- Desktop: slide the stance tray and minimap right when the left cluster reaches under the centre.
		local leftEnd = if spectator then 0 else MARGIN + trainW * scale + (if stacked then 0 else MARGIN + buildW * scale)
		local shift = if phone or spectator then 0 else math.max(0, leftEnd + MARGIN + groupW / 2 - viewportX() / 2)

		topBar.Scale.Scale = phone and 0.72 or 1
		banner.Scale.Scale = phone and 0.7 or 1
		local mapW = phone and 168 or 300
		minimap.Size = UDim2.fromOffset(mapW, math.round(mapW * MAP_Z / MAP_X))
		minimap.AnchorPoint = phone and Vector2.new(1, 0) or Vector2.new(0.5, 1)
		minimap.Position = phone and UDim2.new(1, -MARGIN, 0, MARGIN) or UDim2.new(0.5, shift, 1, -(STANCE_H + 2 * MARGIN))
		stanceBar.Size = UDim2.fromOffset(trayW, STANCE_H)
		stanceBar.Position = UDim2.new(0.5, shift - (groupW - trayW) / 2, 1, -MARGIN)
		-- Select-army tray: right of the stance tray on desktop, above it on phones.
		armyBar.AnchorPoint = phone and Vector2.new(0.5, 1) or Vector2.new(0, 1)
		armyBar.Size = UDim2.fromOffset(armyW, STANCE_H)
		armyBar.Position = if phone then UDim2.new(0.5, 0, 1, -(STANCE_H + 2 * MARGIN)) else UDim2.new(0.5, shift + groupW / 2 - armyW, 1, -MARGIN)
		armyBar.SelectArmyButton.Caption.Text = if phone then "ARMY" else "ARMY [Ctrl+A]"
		trainBar.Scale.Scale, buildBar.Scale.Scale = scale, scale
		trainBar.Size, buildBar.Size = UDim2.fromOffset(trainW, PANEL_H), UDim2.fromOffset(buildW, PANEL_H)
		buildBar.Position = if stacked then UDim2.new(0, MARGIN, 1, -(2 * MARGIN + panelH)) else UDim2.new(0, 2 * MARGIN + trainW * scale, 1, -MARGIN)
		selection.Size = UDim2.fromOffset(phone and 196 or SEL_W, 0)
		-- Above the left column: "?" button with the placement hint beside it, then the controls card.
		-- Keyboard help is pointless on touch, so phones only get the placement hint.
		controlsButton.Visible = not phone and not spectator
		controlsCard.Visible = controlsOpen and not phone and not spectator
		controlsButton.Position = UDim2.new(0, MARGIN, 1, -(columnH + MARGIN))
		controlsCard.Position = UDim2.new(0, MARGIN, 1, -(columnH + 2 * MARGIN + HELP_W))
		hintRow.Position = UDim2.new(0, if phone then MARGIN else 2 * MARGIN + HELP_W, 1, -(columnH + MARGIN + 3))
		toastFrame.Position = UDim2.new(0.5, 0, 0, 2 * MARGIN + TOP_H * topBar.Scale.Scale)
		body.Commands.Grid.CellSize = if phone then UDim2.new(0.5, -GAP / 2, 0, 44) else UDim2.new(0.25, -5, 0, 44)
		for name, text in COMMAND_TEXT do
			body.Commands[name .. "Button"].Caption.Text = text[if phone then 2 else 1]
		end
		body.BuildTip.Text = if phone then "BUILD: use the build strip" else "BUILD: Z / X / C / V or the build strip"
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
		click(button, onClick)
		return button
	end

	local function toggleControls()
		autoCollapse = false -- the player has taken charge of it
		controlsOpen = not controlsOpen
		controlsCard.Visible = controlsOpen and not phone
	end

	-- The card covers the lower-left battlefield: fold it away once the player is under way.
	local function collapseControls()
		if autoCollapse then
			autoCollapse, controlsOpen = false, false
			controlsCard.Visible = false
		end
	end

	function countOrder()
		orders += 1
		if orders >= 3 then
			collapseControls()
		end
	end

	-- Every fighting unit we own that is on the field (same set as Ctrl+A in the input controller).
	local function selectArmy()
		local ids = {}
		for _, part in folders.Unit:GetChildren() do
			local def, state = Units.Defs[part:GetAttribute("TypeId")], part:GetAttribute("State")
			if part:GetAttribute("Team") == teamId and def and def.role ~= "Miner" and state ~= "Dead" and state ~= "Garrisoned" then
				table.insert(ids, part:GetAttribute("EntityId"))
			end
		end
		Selection.set(ids)
	end

	for _, key in STATS do
		tip(topBar[key .. "Cell"], function()
			return Descriptions.Resources[key]
		end)
	end
	tip(map, function()
		return Descriptions.Minimap
	end)

	if spectator then
		for _, frame in { trainBar, buildBar, stanceBar, armyBar, selection, hintRow, toastFrame } do
			frame.Visible = false
		end
	else
		for i, id in roster do
			trainSlots[id] = addSlot(templates.UnitButton, trainBar.Slots, i, Units.Defs[id].name, tostring(Units.Defs[id].hotkey), function()
				train(id)
			end)
			tip(trainSlots[id], function()
				return Descriptions.unit(id)
			end)
		end
		for i, id in Game.BuildOrder do
			buildSlots[id] = addSlot(templates.BuildButton, buildBar.Slots, i, Game.Structures[id].name, BUILD_KEYS[i] or "", function()
				pickBuild(id)
			end)
			tip(buildSlots[id], function()
				return Descriptions.structure(id, BUILD_KEYS[i])
			end)
		end
		for _, stance in STANCES do
			click(stanceBar[stance .. "Button"], function()
				send({ type = "Stance", stance = stance })
			end)
			tip(stanceBar[stance .. "Button"], function()
				return Descriptions.Stances[stance]
			end)
		end
		for _, name in COMMANDS do
			click(body.Commands[name .. "Button"], function()
				if name == "Ungarrison" then -- the selected keep or tower
					local part = ownStructure()
					if part then
						send({ type = name, structureId = part:GetAttribute("EntityId") })
					end
				else -- Stop / Hold / Formation / Garrison (into the keep)
					send({ type = name, unitIds = Selection.ids, structureId = if name == "Garrison" then team:GetAttribute("KeepId") else nil })
				end
			end)
			tip(body.Commands[name .. "Button"], function()
				return Descriptions.Commands[name]
			end)
		end
		click(body.UpgradeButton, tryUpgrade)
		tip(body.UpgradeButton, function()
			local part = ownStructure()
			local typeId = part and part:GetAttribute("TypeId")
			return if typeId and Game.Structures[typeId] and Game.Structures[typeId].upgradeTo then Descriptions.upgrade(typeId) else Descriptions.Commands.Ungarrison
		end)
		controlsCard.Note.Text = Descriptions.KeysNote
		task.delay(20, collapseControls)
		click(armyBar.SelectArmyButton, selectArmy)
		tip(armyBar.SelectArmyButton, function()
			return Descriptions.Commands.SelectArmy
		end)
		click(controlsButton, toggleControls)
		tip(controlsButton, function()
			return Descriptions.Controls
		end)
		for i, item in Descriptions.Keys do
			local row = templates.ControlRow:Clone()
			row.LayoutOrder = i
			row.KeyLabel.Text, row.ActionLabel.Text = item[1], item[2]
			row.Parent = controlsCard.Rows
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
		if input.UserInputType == Enum.UserInputType.MouseButton2 and #Selection.ids > 0 then
			countOrder() -- a right click with a selection is, near enough, an order
		end
		if input == tipInput then -- finger lifted: close a long-press tooltip, and swallow the click it would cause
			tipInput = nil
			if suppressUntil == math.huge then
				suppressUntil = os.clock() + 0.15
				hideTip()
			end
		end
		if drag and (input == drag or input.UserInputType == drag.UserInputType) then
			drag = nil
		end
	end)

	-- Hotkeys: digits train (def.hotkey), Z/X/C pick a structure, Escape cancels placing, F1 toggles the
	-- controls card, U upgrades the selected post. Never while typing. R / H / F / G / Ctrl+A belong to
	-- the input controller.
	-- The `processed` flag is ignored on purpose: other scripts in this place mark keys processed.
	UserInputService.InputBegan:Connect(function(input)
		if spectator or input.UserInputType ~= Enum.UserInputType.Keyboard or UserInputService:GetFocusedTextBox() then
			return
		end
		if input.KeyCode == Enum.KeyCode.Escape then
			BuildMode.set(nil)
			return
		elseif input.KeyCode == Enum.KeyCode.F1 then
			toggleControls()
			return
		elseif input.KeyCode == Enum.KeyCode.U then
			tryUpgrade()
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
		elseif spectator or data.team ~= teamId then
			return
		elseif name == "Built" and Game.Structures[data.typeId] then
			toast(`{Game.Structures[data.typeId].name} complete`)
			if typeof(data.position) == "Vector3" then
				floatText(`{Game.Structures[data.typeId].name} built`, C.Cream, data.position)
			end
		elseif name == "Upgraded" and Game.Structures[data.typeId] and typeof(data.position) == "Vector3" then
			floatText(`{Game.Structures[data.typeId].name} rising`, C.GoldLight, data.position)
		elseif name == "Deposit" and typeof(data.position) == "Vector3" then
			floatText(`+{data.amount}`, if data.resType == "Mana" then C.ManaLight else C.GoldLight, data.position)
		end
	end)

	while true do -- ~5 Hz: minimap and the live numbers in the selection panel
		task.wait(0.2)
		refreshMap()
		refreshSelection()
		if tipOwner and not shown(tipOwner) then -- its control was hidden under the pointer
			hideTip()
		end
	end
end

return Hud
