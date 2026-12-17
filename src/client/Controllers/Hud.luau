--!strict
-- In-match HUD: resources, keep health, clock, train bar and queue, build strip, army stances,
-- selection panel, minimap, tooltips, controls card, floating numbers, end banner.
-- The instances are authored in StarterGui.Hud (tools/studio/bake_hud.luau); the types below list
-- the part of that tree this controller touches. It only finds them by name, sets properties,
-- connects events and clones Hud.Templates. Everything is laid out in 1080p design pixels and
-- MainFrame.Scale (Theme.scale) sizes the whole HUD for the screen; applyLayout() moves the same
-- frames between the desktop arrangement and the compact one for narrow screens and phones.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Game = require(ReplicatedStorage.Shared.Config.Game)
local Net = require(ReplicatedStorage.Shared.Net)
local Selection = require(script.Parent.Parent.Selection)
local OrderLog = require(script.Parent.Parent.OrderLog)
local BuildMode = require(script.Parent.Parent.BuildMode)
local Theme = require(script.Parent.Parent.UI.Theme)
local Defs = require(script.Parent.Parent.UI.Defs)
local Descriptions = require(script.Parent.Parent.UI.Descriptions)

type Entry = Descriptions.Entry
type Bar = ImageLabel & { Fill: ImageLabel }
type CostRow = Frame & { Icon: ImageLabel, Label: TextLabel }
type Cost = ImageLabel & { Gold: CostRow, Mana: CostRow }
type Button = ImageButton & { Caption: TextLabel }
type KeyButton = Button & { Key: TextLabel }
type PriceButton = Button & { Cost: Cost }
type Slot = ImageButton & {
	Hover: ImageLabel, Icon: ImageLabel, NameLabel: TextLabel, Hotkey: TextLabel, Count: TextLabel, Cost: Cost,
	Cooldown: Frame, Seconds: TextLabel,
}
type QueueSlot = ImageButton & { Icon: ImageLabel, NameLabel: TextLabel, Cooldown: Frame, Seconds: TextLabel }
type Stat = Frame & { Label: TextLabel, Value: NumberValue }
type SlotBar = ImageLabel & { Scale: UIScale, Slots: Frame }
type Note = ImageLabel & { Label: TextLabel }
type Main = Frame & {
	Scale: UIScale,
	TopBar: ImageLabel & { Scale: UIScale, Gold: Stat, Mana: Stat, Pop: Stat, Keeps: Frame & { Own: Bar, Enemy: Bar }, Clock: TextLabel, IdleButton: Button },
	TrainBar: SlotBar,
	BuildBar: SlotBar,
	QueueBar: ImageLabel,
	StanceBar: ImageLabel & { DefendButton: KeyButton, AdvanceButton: KeyButton, RetreatButton: KeyButton, SelectArmyButton: KeyButton },
	Minimap: ImageLabel & { Map: TextButton & { ViewRect: Frame } },
	SelectionPanel: ImageLabel & {
		Divider: Frame,
		Top: Frame & { Icon: ImageLabel, Header: TextLabel },
		Body: Frame & {
			SubLabel: TextLabel, Groups: Frame, HpBar: Bar & { HpText: TextLabel }, ProgressBar: Bar & { Text: TextLabel },
			Commands: Frame & { Grid: UIGridLayout, StopButton: KeyButton, HoldButton: KeyButton, FormationButton: KeyButton, DisperseButton: KeyButton, GarrisonButton: Button, UngarrisonButton: Button },
			UpgradeButton: KeyButton & { Cost: Cost }, CancelButton: PriceButton, AttackTip: TextLabel, BuildTip: TextLabel,
		},
	},
	ControlsButton: KeyButton,
	ControlsCard: ImageLabel & { Rows: Frame, Note: TextLabel },
	HintRow: Note,
	Toast: Note,
	EndBanner: ImageLabel & { Header: TextLabel, Title: TextLabel },
	Tooltip: ImageLabel & { Top: Frame & { Icon: ImageLabel, Header: TextLabel, Role: TextLabel }, Cost: Cost, Body: TextLabel },
}
type GroupRow = Frame & { Icon: ImageLabel, CountLabel: TextLabel, NameLabel: TextLabel }
type ControlRow = Frame & { KeyLabel: TextLabel, ActionLabel: TextLabel }
type FloatingText = BillboardGui & { Label: TextLabel, Anchor: Part }
type Templates = Frame & { GroupRow: GroupRow, ControlRow: ControlRow, FloatingText: FloatingText, WorldFolder: Folder, Icons: Folder }
type Floater = { gui: FloatingText, anchor: Part, free: boolean }
type Upgrade = { label: string, gold: number, mana: number }

local C = Theme.Color
local MAP_X, MAP_Z = Game.Map.halfLength, Game.Map.halfWidth
local BUILD_KEYS = { "Z", "X", "C", "V" } -- by Game.BuildOrder; clear of WASD
local STANCE_KEYS: { [string]: string } = { J = "Defend", K = "Advance", L = "Retreat" }
local MAX_FLOATERS = 20
local NUMBER_SIZE = 30 -- baked TextSize of the top-bar numbers

-- Baked metrics in design pixels (keep in step with bake_hud.luau).
local MARGIN, GAP, SLOT_W = 12, 12, 108
local PANEL_H, PLATE = 176, 15 -- train / build bar height; how far its title plate sticks out above
local TRAY_H, TOP_W, TOP_H, PILL_W, PILL_H, QUEUE_H = 90, 1084, 66, 200, 44, 64
local SEL_W = 408
-- Minimap panel height for a width: the map inside its 12 px rim keeps the lane's proportions (Game.Map).
-- shortcut: capped at 220, a lane squarer than about 2:1 is drawn squashed; give it a narrower panel then.
local function mapHeight(width: number): number
	return math.min(math.round((width - 24) * MAP_Z / MAP_X) + 24, 220)
end

-- Cast for clones and children of the baked tree, whose shape the type checker cannot see.
local function as(instance: Instance): any
	return instance
end

-- Attributes come back untyped: these read one as a number or a string, with a default.
local function num(instance: Instance, name: string, default: number?): number
	local value = instance:GetAttribute(name)
	return if typeof(value) == "number" then value else default or 0
end

local function str(instance: Instance, name: string): string
	local value = instance:GetAttribute(name)
	return if typeof(value) == "string" then value else ""
end

local Hud = {}

function Hud.start()
	local player = Players.LocalPlayer
	local playerGui = player:WaitForChild("PlayerGui")
	-- Roblox copies StarterGui.Hud into PlayerGui when the character spawns. Only if that never
	-- happens do we take our own copy, so there is never a duplicate.
	local found = playerGui:WaitForChild("Hud", 10)
	if not found then
		found = StarterGui:WaitForChild("Hud"):Clone()
		found.Parent = playerGui
	end
	local gui = found :: ScreenGui
	local main: Main = as(gui:WaitForChild("MainFrame"))
	local templates: Templates = as(gui:WaitForChild("Templates"))
	local topBar, trainBar, buildBar, queueBar, stanceBar = main.TopBar, main.TrainBar, main.BuildBar, main.QueueBar, main.StanceBar
	local minimap, selection, hintRow, toastFrame, banner = main.Minimap, main.SelectionPanel, main.HintRow, main.Toast, main.EndBanner
	local controlsButton, controlsCard, tooltip = main.ControlsButton, main.ControlsCard, main.Tooltip
	local map, viewRect, body, commands = minimap.Map, minimap.Map.ViewRect, selection.Body, selection.Body.Commands
	local stats: { [string]: Stat } = { Gold = topBar.Gold, Mana = topBar.Mana, Pop = topBar.Pop }
	local stanceButtons: { [string]: KeyButton } = { Defend = stanceBar.DefendButton, Advance = stanceBar.AdvanceButton, Retreat = stanceBar.RetreatButton }
	local commandButtons: { [string]: Button } = {
		Stop = commands.StopButton, Hold = commands.HoldButton, Formation = commands.FormationButton, Disperse = commands.DisperseButton,
		Garrison = commands.GarrisonButton, Ungarrison = commands.UngarrisonButton,
	}
	-- Buttons with a baked hotkey tab ("Key"): hidden on touch.
	local keyed: { KeyButton } = {
		commands.StopButton, commands.HoldButton, commands.FormationButton, commands.DisperseButton, body.UpgradeButton, controlsButton,
		stanceBar.DefendButton, stanceBar.AdvanceButton, stanceBar.RetreatButton, stanceBar.SelectArmyButton,
	}

	while player:GetAttribute("Team") == nil do
		player:GetAttributeChangedSignal("Team"):Wait()
	end
	local teamId = num(player, "Team")
	local spectator = teamId ~= 1 and teamId ~= 2
	local shownTeam = if spectator then 1 else teamId

	local matchState = ReplicatedStorage:WaitForChild("MatchState")
	local team = matchState:WaitForChild("Team" .. shownTeam)
	local enemy = matchState:WaitForChild("Team" .. (3 - shownTeam))
	local faction = str(team, "Faction")
	local roster = Defs.Roster[if faction ~= "" then faction else Game.Teams[shownTeam].faction]
	local folders = {
		Unit = Workspace:WaitForChild("Units"),
		Structure = Workspace:WaitForChild("Structures"),
		Resource = Workspace:WaitForChild("Resources"),
	}

	local touch = false
	local attackHeld = false -- G is down: the next click is an attack-move
	local started = os.clock() -- clock fallback when the server has not published StartTime
	local drag: InputObject? = nil -- the press currently dragging the minimap
	local toastToken = 0
	local trainSlots: { [string]: Slot }, buildSlots: { [string]: Slot } = {}, {}
	local queueSlots: { QueueSlot } = {}
	local groupRows: { GroupRow } = {}
	local markers: { [string]: { Frame } } = { MinimapUnitDot = {}, MinimapKeep = {}, MinimapCrystal = {}, MinimapStructure = {}, MinimapWall = {} }
	local controlsOpen = true
	local compact = false -- narrow screen or phone (applyLayout)
	local selectionRoom = math.huge -- design px the selection panel may be tall before it is shrunk to fit
	local autoCollapse = true -- close the card once the player has found their feet, unless they toggled it
	local orders = 0
	local tipOwner: GuiObject? = nil -- control the tooltip is showing for
	local tipInput: InputObject? = nil -- touch being watched for a long press
	local suppressUntil = 0 -- a long press must not also click the button
	local floaters: { Floater } = {}
	local worldFolder: Folder? = nil

	-- Numeric team attribute (Gold, Mana, Pop, PopCap, QueueProgress, KeepTier, ...).
	local function attr(name: string): number
		return num(team, name)
	end

	local function queue(): { string }
		local text = str(team, "Queue")
		return if text ~= "" then string.split(text, ",") else {}
	end

	local countOrder: () -> ()

	local function send(cmd: { [string]: any })
		Net.Command:FireServer(cmd)
		OrderLog.push(cmd) -- path lines
		countOrder()
	end

	-- Copies the picture for manifest key `key` into `icon`; false while that art has not landed.
	local function setIcon(icon: ImageLabel, key: string?): boolean
		local art = if key then templates.Icons:FindFirstChild(key) else nil
		icon.Image = if art and art:IsA("ImageLabel") then art.Image else ""
		icon.Visible = icon.Image ~= ""
		return icon.Visible
	end

	-- Fills a baked price chip: coin + gold, crystal + mana when there is any; red when short.
	-- `lock` replaces the price with a reason ("TIER 2").
	local function showCost(chip: Cost, gold: number, mana: number, suffix: string?, lock: string?)
		chip.Gold.Icon.Visible = lock == nil
		chip.Gold.Label.Text = lock or `{gold}{suffix or ""}`
		chip.Gold.Label.TextColor3 = if lock or attr("Gold") < gold then C.Bad else C.Gold
		chip.Mana.Visible = mana > 0 and lock == nil
		chip.Mana.Label.Text = tostring(mana)
		chip.Mana.Label.TextColor3 = if attr("Mana") < mana then C.Bad else C.Mana
	end

	---- Tooltip: hover with a mouse, long-press on touch ----

	-- Pinned to the hovered control (centred above it, below when there is no room, beside it as a
	-- last resort), never the pointer and never over the control. Offsets are design pixels.
	local function placeTip()
		local owner = tipOwner
		if not owner then
			return
		end
		local g = main.Scale.Scale
		local size, screen = tooltip.AbsoluteSize / g, main.AbsoluteSize / g
		local at, own = (owner.AbsolutePosition - main.AbsolutePosition) / g, owner.AbsoluteSize / g
		local x, y = at.X + (own.X - size.X) / 2, at.Y - size.Y - 10
		if y < 6 then
			y = at.Y + own.Y + 10
			if y + size.Y > screen.Y - 6 then
				x, y = if at.X - size.X - 10 >= 6 then at.X - size.X - 10 else at.X + own.X + 10, at.Y
			end
		end
		tooltip.Position = UDim2.fromOffset(
			math.clamp(x, 6, math.max(6, screen.X - size.X - 6)),
			math.clamp(y, 6, math.max(6, screen.Y - size.Y - 6))
		)
	end

	local function hideTip()
		tipOwner = nil
		tooltip.Visible = false
	end

	local function showTip(owner: GuiObject, entry: Entry)
		tipOwner = owner
		local top = tooltip.Top
		local inset = if setIcon(top.Icon, entry.icon) then 66 else 0
		top.Header.Text, top.Header.Position = string.upper(entry.title), UDim2.fromOffset(inset, 0)
		top.Role.Text, top.Role.Position = entry.role or "", UDim2.fromOffset(inset, 32)
		top.Size = UDim2.new(1, 0, 0, if inset > 0 or entry.role then 56 else 30)
		tooltip.Cost.Visible = entry.gold ~= nil
		if entry.gold then
			showCost(tooltip.Cost, entry.gold, entry.mana or 0, entry.per)
		end
		tooltip.Body.Text = entry.text
		placeTip()
		tooltip.Visible = true
		task.defer(placeTip) -- again once the automatic height has settled
	end

	local function tip(control: GuiObject, entry: () -> Entry)
		control.MouseEnter:Connect(function()
			if not touch then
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

	-- A disabled control's tooltip opens with the reason, in red.
	local function because(entry: Entry, why: string?): Entry
		local copy = table.clone(entry)
		if why then
			copy.text = `<font color="#{C.Bad:ToHex()}">{why}</font>\n{entry.text}`
		end
		return copy
	end

	-- Button click that a tooltip long-press does not trigger.
	local function click(button: GuiButton, action: () -> ())
		button.Activated:Connect(function()
			if os.clock() >= suppressUntil then
				action()
			end
		end)
	end

	local function shown(object: Instance?): boolean
		while object and object ~= gui do
			if object:IsA("GuiObject") and not object.Visible then
				return false
			end
			object = object.Parent
		end
		return true
	end

	---- Floating world text: "+50" at a deposit, "<Name> built" ----

	local function floater(): Floater?
		for _, item in floaters do
			if item.free then
				return item
			end
		end
		if #floaters >= MAX_FLOATERS then
			return nil -- all busy: drop this one
		end
		local folder = worldFolder
		if not folder then
			folder = templates.WorldFolder:Clone()
			folder.Name = "HudFloatingText"
			folder.Parent = Workspace
			worldFolder = folder
		end
		local billboard: FloatingText = as(templates.FloatingText:Clone())
		local anchor = billboard.Anchor
		anchor.Parent = folder
		billboard.Adornee = anchor
		billboard.Parent = folder
		local item: Floater = { gui = billboard, anchor = anchor, free = true }
		table.insert(floaters, item)
		return item
	end

	local function floatText(text: string, color: Color3, position: Vector3)
		local item = floater()
		if not item then
			return
		end
		item.free = false
		local label = item.gui.Label
		label.Text, label.TextColor3, label.TextTransparency = text, color, 0
		item.anchor.Position = position + Vector3.new(0, 3, 0)
		item.gui.Enabled = true
		TweenService:Create(item.anchor, TweenInfo.new(1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Position = position + Vector3.new(0, 5.5, 0) }):Play()
		local fade = TweenService:Create(label, TweenInfo.new(1, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { TextTransparency = 1 })
		fade.Completed:Once(function()
			item.gui.Enabled = false
			item.free = true
		end)
		fade:Play()
	end

	---- Top bar numbers (tweened through the baked NumberValues) ----

	local function showNumbers()
		for key, stat in stats do
			local n = math.round(stat.Value.Value)
			stat.Label.Text = if key == "Pop" then `{n}/{attr("PopCap")}` else tostring(n)
		end
	end

	for key, stat in stats do
		stat.Value.Value = attr(key)
		stat.Value.Changed:Connect(showNumbers)
	end

	---- Training and building ----

	local function toast(text: string, bad: boolean?)
		toastToken += 1
		local token = toastToken
		toastFrame.Label.Text = text
		toastFrame.Label.TextColor3 = if bad then C.Bad else C.Body
		toastFrame.Visible = true
		task.delay(1.8, function()
			if token == toastToken then
				toastFrame.Visible = false
			end
		end)
	end

	-- Mirrors the server's Train checks; nil = allowed.
	local function trainBlock(def: Defs.Unit): string?
		if (def.tier or 1) > attr("KeepTier") then
			return `Needs keep tier {def.tier}: upgrade your keep`
		elseif attr("QueueCount") >= Game.MaxQueue then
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
		local why = trainBlock(Defs.Units[unitType])
		if why then
			toast(why, true)
			if why == "Population full" then -- red flash on the counter that is in the way
				stats.Pop.Label.TextColor3 = C.Bad
				TweenService:Create(stats.Pop.Label, TweenInfo.new(0.6), { TextColor3 = C.Body }):Play()
			end
		else
			send({ type = "Train", unitType = unitType })
		end
	end

	-- Cancels the queued unit at `index` (1 = in training); the server refunds it in full.
	local function cancelTrain(index: number)
		local id = queue()[index]
		if id then
			send({ type = "CancelTrain", index = index })
			toast(`{Defs.Units[id].name} cancelled \u{B7} refunded`)
		end
	end

	-- What a structure costs to start: walls are priced per stud, so one stud is the floor.
	local function buildCost(def: Defs.Structure): number
		return def.goldPerStud or def.gold
	end

	local function buildBlock(structureType: string): string?
		return if attr("Gold") < buildCost(Defs.Structures[structureType]) then "Not enough gold" else nil
	end

	local function pickBuild(structureType: string)
		if BuildMode.current == structureType then
			BuildMode.set(nil)
		elseif buildBlock(structureType) then
			toast("Not enough gold", true)
		else
			BuildMode.set(structureType)
		end
	end

	-- Status line: what the player is doing right now and how to get out of it.
	local function refreshHint()
		local placing = BuildMode.current
		local def = if placing then Defs.Structures[placing] else nil
		local text: string? = nil
		local perRank = player:GetAttribute("FormationPerRow") -- set by Input while F is held
		if def then
			local how = if touch then (if def.link then "tap one post, then another" else "tap the ground") .. " \u{B7} tap its slot again to cancel"
				else (if def.link then "click one post, then another" elseif def.thorns then "click to place, drag to lay a row" else "click to place") .. " \u{B7} Right-click / Esc to cancel"
			text = `Placing {def.name} \u{2014} {how}`
		elseif attackHeld then
			text = "Attack-move \u{2014} click the ground \u{B7} release G to cancel"
		elseif typeof(perRank) == "number" then
			text = `Formation: {perRank} per rank \u{B7} Q fewer \u{B7} E more \u{B7} release F`
		end
		hintRow.Visible = text ~= nil and not spectator
		hintRow.Label.Text = text or ""
	end

	-- The dark wipe on a slot drains as its unit trains; the number is the seconds left.
	local function showTraining(wipe: Frame, seconds: TextLabel, inset: number, id: string?)
		local left = 1 - math.clamp(attr("QueueProgress"), 0, 1)
		wipe.Visible, seconds.Visible = id ~= nil, id ~= nil
		if id then
			wipe.Size = UDim2.new(1, -2 * inset, left, -2 * inset * left)
			seconds.Text = tostring(math.ceil(left * (Defs.Units[id].trainTime or 0)))
		end
	end

	local function refreshTeam()
		for key, stat in stats do
			local value, target = stat.Value, attr(key)
			local before = value:GetAttribute("Target")
			if before ~= target then
				value:SetAttribute("Target", target)
				if key ~= "Pop" and typeof(before) == "number" and target - before >= 5 then -- a delivery, not the 1/s trickle: pulse
					stat.Label.TextSize = NUMBER_SIZE
					TweenService:Create(stat.Label, TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, 0, true), { TextSize = NUMBER_SIZE + 8 }):Play()
				end
				TweenService:Create(value, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Value = target }):Play()
			end
		end
		showNumbers()
		refreshHint()
		if spectator then
			return
		end
		local queued = queue()
		for id, slot in trainSlots do
			local def = Defs.Units[id]
			Theme.setState(slot, if trainBlock(def) then "Disabled" else "Normal")
			showCost(slot.Cost, def.gold, def.mana, nil, if (def.tier or 1) > attr("KeepTier") then `TIER {def.tier}` else nil)
			local count = 0
			for _, other in queued do
				count += if other == id then 1 else 0
			end
			slot.Count.Visible = count > 0
			slot.Count.Text = `x{count}`
			showTraining(slot.Cooldown, slot.Seconds, 5, if queued[1] == id then id else nil)
		end
		for id, slot in buildSlots do
			local def = Defs.Structures[id]
			Theme.setState(slot, if BuildMode.current == id then "Active" elseif buildBlock(id) then "Disabled" else "Normal")
			showCost(slot.Cost, buildCost(def), 0, if def.goldPerStud then "/stud" else nil)
		end
		queueBar.Visible = #queued > 0
		for i, slot in queueSlots do
			local id = queued[i]
			slot.Visible = id ~= nil
			if id then
				slot.NameLabel.Visible = not setIcon(slot.Icon, "icon_unit_" .. id)
				slot.NameLabel.Text = string.upper(string.sub(Defs.Units[id].name, 1, 2))
			end
			showTraining(slot.Cooldown, slot.Seconds, 3, if i == 1 then id else nil)
		end
		for stance, button in stanceButtons do
			Theme.setState(button, if team:GetAttribute("Stance") == stance then "Active" else "Normal")
		end
	end

	---- Selection panel ----

	local function findEntity(id: number?): BasePart?
		local unit = if id then folders.Unit:FindFirstChild(tostring(id)) else nil
		if unit and unit:IsA("BasePart") then
			return unit
		end
		for _, folder in { folders.Structure, folders.Resource } do
			for _, part in folder:GetChildren() do
				if part:GetAttribute("EntityId") == id and part:IsA("BasePart") then
					return part
				end
			end
		end
		return nil
	end

	-- The one selected structure of ours, if any (upgrade, cancel and empty act on it).
	local function ownStructure(): BasePart?
		local part = if #Selection.ids == 1 then findEntity(Selection.ids[1]) else nil
		return if part and part:GetAttribute("Kind") == "Structure" and part:GetAttribute("Team") == teamId then part else nil
	end

	-- What that structure can become: a post's tower or the keep's next tier. Nil = nothing, or busy.
	local function upgradeFor(part: BasePart?): Upgrade?
		if not part or part:GetAttribute("Built") == false then
			return nil
		end
		local def = Defs.Structures[str(part, "TypeId")]
		if def then
			local to = if def.upgradeTo then Defs.Structures[def.upgradeTo] else nil
			return if to then { label = `UPGRADE TO {string.upper(to.name)}`, gold = to.gold, mana = 0 } else nil
		end
		local nextTier = if part:GetAttribute("EntityId") == team:GetAttribute("KeepId") and attr("KeepUpgradeProgress") == 0
			then Defs.KeepTiers[attr("KeepTier") + 1]
			else nil
		return if nextTier then { label = `UPGRADE KEEP TO {string.upper(nextTier.name)}`, gold = nextTier.gold or 0, mana = nextTier.mana or 0 } else nil
	end

	local function upgradeBlock(upgrade: Upgrade): string?
		return if attr("Gold") < upgrade.gold then "Not enough gold" elseif attr("Mana") < upgrade.mana then "Not enough mana" else nil
	end

	local function tryUpgrade()
		local part = ownStructure()
		local upgrade = upgradeFor(part)
		local why = if upgrade then upgradeBlock(upgrade) else nil
		if why then
			toast(why, true)
		elseif upgrade and part then
			send({ type = "Upgrade", structureId = part:GetAttribute("EntityId") })
		end
	end

	-- Gold back for abandoning that structure now, or nil when it cannot be cancelled (finished,
	-- or a tower rising from a post). Mirrors the server's CancelBuild.
	local function refundFor(part: BasePart?): number?
		local def = if part then Defs.Structures[str(part, "TypeId")] else nil
		if not part or not def or def.from or part:GetAttribute("Built") ~= false then
			return nil
		end
		local price = if def.goldPerStud then math.ceil(part.Size.X * def.goldPerStud) else def.gold
		return math.floor(price * (1 - math.clamp(num(part, "Progress"), 0, 1)))
	end

	local function cancelBuild()
		local part = ownStructure()
		local refund = refundFor(part)
		if part and refund then
			send({ type = "CancelBuild", structureId = part:GetAttribute("EntityId") })
			toast(`Build cancelled \u{B7} {refund} gold back`)
		end
	end

	local function refreshSelection()
		if spectator then
			return
		end
		local parts: { BasePart }, hp, maxHp, miners = {}, 0, 0, false
		local counts: { [string]: number }, order: { string } = {}, {}
		for _, id in Selection.ids do
			local part = findEntity(id)
			if part then
				table.insert(parts, part)
				hp += num(part, "HP")
				maxHp += num(part, "MaxHP")
				local typeId = str(part, "TypeId")
				if not counts[typeId] then
					counts[typeId] = 0
					table.insert(order, typeId)
				end
				counts[typeId] += 1
				local unitDef = Defs.Units[typeId]
				miners = miners or (unitDef ~= nil and unitDef.role == "Miner" and part:GetAttribute("Team") == teamId)
			end
		end
		selection.Visible = #parts > 0
		local first = parts[1]
		if not first then
			return
		end

		local kind, typeId = str(first, "Kind"), str(first, "TypeId")
		local def = Defs.Units[typeId]
		local own = first:GetAttribute("Team") == teamId
		local built = Defs.Structures[typeId] -- nil for the keep
		local unfinished = first:GetAttribute("Built") == false
		local many = #parts > 1
		local isKeep = kind == "Structure" and built == nil
		local garrison: number? = if first:GetAttribute("GarrisonCount") ~= nil then num(first, "GarrisonCount") else nil -- keep and towers
		local capacity = if built then built.capacity else Game.Keep.capacity
		local holds = not many and own and kind == "Structure" and garrison ~= nil and not unfinished
		local upgrade = upgradeFor(ownStructure())
		local refund = refundFor(ownStructure())
		-- 0..1 while it is being built, or while our keep is rising a tier
		local progress: number? = nil
		if not many and own and unfinished then
			progress = num(first, "Progress")
		elseif not many and own and isKeep and attr("KeepUpgradeProgress") > 0 then
			progress = attr("KeepUpgradeProgress")
		end
		local title, sub = `{#parts} units`, ""
		local iconKey: string? = nil
		if many then
			-- one GroupRow per unit type, below
		elseif kind == "Resource" then
			title, iconKey = `{typeId} crystal`, "icon_" .. string.lower(typeId)
			sub = `Amount {num(first, "Amount")}{if first:GetAttribute("Rich") then " (rich)" else ""}`
		elseif built then
			title, iconKey = built.name, "icon_structure_" .. typeId
			sub = if not unfinished then `{if own then "Your" else "Enemy"} structure`
				elseif own then "Under construction \u{2014} right-click it with miners to help, or cancel for a refund"
				else "Enemy structure, under construction"
			if holds then
				sub = `Garrison {garrison} / {capacity}`
			end
		elseif isKeep then
			local tier = Defs.KeepTiers[if own then attr("KeepTier") else num(enemy, "KeepTier", 1)]
			title, iconKey = if tier then tier.name else typeId, "icon_structure_" .. (if tier then tier.name else "Keep")
			sub = `{if own then "Your" else "Enemy"} keep. Garrison {garrison or 0} / {capacity}`
			local rising = Defs.KeepTiers[attr("KeepTier") + 1]
			if progress and rising then
				sub = `Rising to {rising.name}. It keeps fighting and training meanwhile.`
			end
		else
			title, iconKey = if def then def.name else typeId, "icon_unit_" .. typeId
			sub = `{if own then "" else "Enemy "}{if def then def.role else "Unit"}, {str(first, "State")}`
		end
		-- Compact: a short card under the minimap, its title in the health bar and the commands in one row.
		local top = selection.Top
		top.Visible, selection.Divider.Visible = not compact, not compact
		commands.Grid.CellSize = if compact then UDim2.new(0.2, -10, 0, 66) else UDim2.new(0.5, -GAP / 2, 0, 66)
		top.Header.Position = UDim2.fromOffset(if setIcon(top.Icon, iconKey) then 54 else 0, 0)
		top.Header.Text = Theme.spaced(title)
		body.SubLabel.Text = sub
		body.SubLabel.Visible = not many and (not compact or maxHp <= 0)
		body.Groups.Visible = many and not compact
		for i = 1, math.max(#groupRows, if many then #order else 0) do
			local row = groupRows[i]
			if not row then
				row = as(templates.GroupRow:Clone())
				row.LayoutOrder = i
				row.Parent = body.Groups
				groupRows[i] = row
			end
			local id = if many then order[i] else nil
			row.Visible = id ~= nil
			if id then
				local inset = if setIcon(row.Icon, "icon_unit_" .. id) then 34 else 0
				row.CountLabel.Position, row.NameLabel.Position = UDim2.fromOffset(inset, 0), UDim2.fromOffset(inset + 38, 0)
				row.CountLabel.Text = tostring(counts[id])
				row.NameLabel.Text = if Defs.Units[id] then Defs.Units[id].name else id
			end
		end
		body.HpBar.Visible = maxHp > 0
		body.HpBar.Fill.Size = UDim2.fromScale(if maxHp > 0 then math.clamp(hp / maxHp, 0, 1) else 0, 1)
		body.HpBar.HpText.Text = `{if compact then title .. "   " else ""}{math.ceil(hp)} / {maxHp}`
		body.ProgressBar.Visible = progress ~= nil
		if progress then
			local clamped = math.clamp(progress, 0, 1)
			body.ProgressBar.Fill.Size = UDim2.fromScale(clamped, 1)
			body.ProgressBar.Text.Text = `{if unfinished then "Building" else "Upgrading"} {math.floor(clamped * 100)}%`
		end
		body.BuildTip.Visible = miners and not compact
		body.AttackTip.Visible = own and kind == "Unit" and not touch

		local unitCmds = own and kind == "Unit"
		for name, button in commandButtons do
			button.Visible = if name == "Ungarrison" then holds else unitCmds
		end
		commands.UngarrisonButton.Caption.Text = `EMPTY ({garrison or 0})`
		commands.Visible = unitCmds or holds
		body.UpgradeButton.Visible = upgrade ~= nil
		if upgrade then
			body.UpgradeButton.Caption.Text = upgrade.label
			showCost(body.UpgradeButton.Cost, upgrade.gold, upgrade.mana)
			Theme.setState(body.UpgradeButton, if upgradeBlock(upgrade) then "Disabled" else "Normal")
		end
		body.CancelButton.Visible = refund ~= nil
		if refund then
			showCost(body.CancelButton.Cost, refund, 0)
			body.CancelButton.Cost.Gold.Label.TextColor3 = C.Gold -- money back, never "too dear"
		end
	end

	---- Top bar: keeps, clock, idle miners ----

	local function idleMiners(): { number }
		local ids = {}
		for _, part in folders.Unit:GetChildren() do
			local def = Defs.Units[str(part, "TypeId")]
			if part:GetAttribute("Team") == teamId and def and def.role == "Miner" and part:GetAttribute("State") == "Idle" then
				table.insert(ids, num(part, "EntityId"))
			end
		end
		return ids
	end

	local function keepHealth(folder: Instance, bar: Bar)
		local keep = findEntity(num(folder, "KeepId"))
		local maxHp = if keep then num(keep, "MaxHP") else 0
		bar.Fill.Size = UDim2.fromScale(if keep and maxHp > 0 then math.clamp(num(keep, "HP") / maxHp, 0, 1) else 0, 1)
	end

	local function refreshTop()
		keepHealth(team, topBar.Keeps.Own)
		keepHealth(enemy, topBar.Keeps.Enemy)
		if matchState:GetAttribute("Winner") == nil then
			local start = matchState:GetAttribute("StartTime")
			local elapsed = math.floor(math.max(0, if typeof(start) == "number" then Workspace:GetServerTimeNow() - start else os.clock() - started))
			topBar.Clock.Text = string.format("%d:%02d", elapsed // 60, elapsed % 60)
		end
		local idle = #idleMiners()
		topBar.IdleButton.Caption.Text = `IDLE MINERS  {idle}`
		Theme.setState(topBar.IdleButton, if idle > 0 then "Normal" else "Disabled")
	end

	---- Minimap ----

	local function refreshMap()
		local used: { [string]: number } = {}
		for templateName in markers do
			used[templateName] = 0
		end
		local function put(templateName: string, part: Instance, color: Color3): Frame?
			if not part:IsA("BasePart") then
				return nil
			end
			local pool = markers[templateName]
			used[templateName] += 1
			local marker = pool[used[templateName]]
			if not marker then
				marker = as(templates:WaitForChild(templateName):Clone())
				marker.Parent = map
				table.insert(pool, marker)
			end
			marker.Position = UDim2.fromScale((part.Position.X + MAP_X) / (2 * MAP_X), (part.Position.Z + MAP_Z) / (2 * MAP_Z))
			marker.BackgroundColor3 = color
			marker.Visible = true
			return marker
		end
		for _, part in folders.Resource:GetChildren() do
			put("MinimapCrystal", part, if part:GetAttribute("TypeId") == "Mana" then C.Mana else C.Gold)
		end
		for _, part in folders.Structure:GetChildren() do
			local typeId, color = str(part, "TypeId"), C.Team[num(part, "Team")] or C.Team[0]
			if typeId == "Wall" and part:IsA("BasePart") then -- a thin line along the part's X axis, Size.X long
				local line = put("MinimapWall", part, color)
				if line then
					local along = part.CFrame.RightVector
					line.Size = UDim2.new(part.Size.X / (2 * MAP_X), 0, 0, 3)
					line.Rotation = math.deg(math.atan2(along.Z, along.X))
				end
			else
				put(if Defs.Structures[typeId] then "MinimapStructure" else "MinimapKeep", part, color)
			end
		end
		for _, part in folders.Unit:GetChildren() do
			local state = part:GetAttribute("State")
			if state ~= "Garrisoned" and state ~= "Dead" then
				put("MinimapUnitDot", part, C.Team[num(part, "Team")] or C.Team[0])
			end
		end
		for templateName, pool in markers do
			for i = used[templateName] + 1, #pool do
				pool[i].Visible = false
			end
		end
	end

	-- Camera view: where the four screen corners hit the ground; around Focus if any ray misses the ground.
	local function refreshView()
		local cam = Workspace.CurrentCamera
		if not cam then
			return
		end
		local vp = cam.ViewportSize
		local minX: number, maxX: number, minZ: number, maxZ: number = math.huge, -math.huge, math.huge, -math.huge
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
			local x0, x1, z0, z1 = minX :: number, maxX :: number, minZ :: number, maxZ :: number -- the checker loses these through the loop
			viewRect.Position = UDim2.fromScale((x0 + MAP_X) / (2 * MAP_X), (z0 + MAP_Z) / (2 * MAP_Z))
			viewRect.Size = UDim2.fromScale((x1 - x0) / (2 * MAP_X), (z1 - z0) / (2 * MAP_Z))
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
		banner.Title.TextColor3 = if won or spectator then C.Title else C.Bad
		banner.Visible = true
	end

	---- Layout: one tree, scaled as a whole, arranged for desktop or compact screens ----

	-- Bottom-left: train bar with the build strip above it, then the "?" pill and the queue. Bottom
	-- centre: the stance tray (the Powers gui sits above it). Bottom-right: the minimap with the
	-- selection panel standing on it. Compact (narrow or phone): the stance tray takes the bottom-right
	-- corner, the minimap goes top-right, the top bar slides left and the slot bars shrink to fit.
	local function applyLayout()
		-- The safe area we draw in; the camera's viewport until the gui has been measured.
		local cam = Workspace.CurrentCamera
		local screen = if gui.AbsoluteSize.X > 1 then gui.AbsoluteSize elseif cam then cam.ViewportSize else Vector2.new(1920, 1080)
		touch = UserInputService.PreferredInput == Enum.PreferredInput.Touch
		local g = Theme.scale(screen, touch)
		main.Scale.Scale = g
		main.Size = UDim2.fromScale(1 / g, 1 / g)
		local width, height = screen.X / g, screen.Y / g

		local trainW, buildW = #roster * (SLOT_W + GAP) + 24, #Defs.BuildOrder * (SLOT_W + GAP) + 24 -- unscaled
		compact = width < trainW + 532 + SEL_W + 4 * MARGIN
		local stanceW, armyW = if compact then 100 else 112, if compact then 100 else 136
		local trayW = 3 * (stanceW + GAP) + armyW + 2 * GAP
		-- Compact slot bars shrink until they clear the tray and leave half the height to the battlefield.
		local k = if compact then math.clamp(math.min((width - trayW - 3 * MARGIN) / trainW, (height / 4 - MARGIN) / (PANEL_H + PLATE)), 0.6, 1) else 1
		local barH = (PANEL_H + PLATE) * k
		local columnH = 2 * (MARGIN + barH)
		local leftEnd = if spectator then 0 else MARGIN + trainW * k

		trainBar.Scale.Scale, buildBar.Scale.Scale = k, k
		trainBar.Size, buildBar.Size = UDim2.fromOffset(trainW, PANEL_H), UDim2.fromOffset(buildW, PANEL_H)
		trainBar.Position = UDim2.new(0, MARGIN, 1, -MARGIN)
		buildBar.Position = UDim2.new(0, MARGIN, 1, -(2 * MARGIN + barH))
		for _, button in stanceButtons do
			button.Size = UDim2.new(0, stanceW, 1, 0)
		end
		stanceBar.SelectArmyButton.Size = UDim2.new(0, armyW, 1, 0)
		stanceBar.Position = if compact then UDim2.new(1, -(MARGIN + trayW), 1, -MARGIN) else UDim2.new(0, math.max(width / 2 - trayW / 2, leftEnd + MARGIN), 1, -MARGIN)
		local mapW = if compact then 300 else SEL_W
		local mapH = mapHeight(mapW)
		minimap.Size = UDim2.fromOffset(mapW, mapH)
		minimap.AnchorPoint = if compact then Vector2.new(1, 0) else Vector2.new(1, 1)
		minimap.Position = if compact then UDim2.new(1, -MARGIN, 0, MARGIN) else UDim2.new(1, -MARGIN, 1, -MARGIN)
		selection.AnchorPoint = if compact then Vector2.new(1, 0) else Vector2.new(1, 1)
		selection.Position = if compact then UDim2.new(1, -MARGIN, 0, 2 * MARGIN + mapH) else UDim2.new(1, -MARGIN, 1, -(mapH + 2 * MARGIN))
		selectionRoom = if compact then height - (3 * MARGIN + mapH) - (TRAY_H + 2 * MARGIN) else math.huge
		local topScale = if compact then math.min(1, (width - mapW - 3 * MARGIN) / TOP_W) else 1
		topBar.Scale.Scale = topScale
		topBar.AnchorPoint = if compact then Vector2.zero else Vector2.new(0.5, 0)
		topBar.Position = if compact then UDim2.fromOffset(MARGIN, MARGIN) else UDim2.new(0.5, 0, 0, MARGIN)
		local under = 2 * MARGIN + TOP_H * topScale
		hintRow.Position = UDim2.new(0.5, 0, 0, under)
		toastFrame.Position = UDim2.new(0.5, 0, 0, under + 44 + MARGIN)
		-- Above the left column: the "?" pill with the queue beside it, then the controls card.
		-- Keyboard help is pointless on touch.
		controlsButton.Visible = not touch and not spectator
		controlsCard.Visible = controlsOpen and not touch and not spectator
		controlsButton.Position = UDim2.new(0, MARGIN, 1, -(columnH + MARGIN + (QUEUE_H - PILL_H) / 2))
		queueBar.Position = UDim2.new(0, if touch then MARGIN else 2 * MARGIN + PILL_W, 1, -(columnH + MARGIN))
		controlsCard.Position = UDim2.new(0, MARGIN, 1, -(columnH + 2 * MARGIN + QUEUE_H))
		body.BuildTip.Text = if touch then "BUILD: use the build strip" else "BUILD: Z / X / C / V or the build strip"
		for _, button in keyed do
			button.Key.Visible = not touch -- no keyboard on touch
		end
		for _, slots in { trainSlots, buildSlots } do
			for _, slot in slots do
				slot.Hotkey.Visible = not touch
			end
		end
		refreshTeam()
	end

	-- Compact: the selection card shrinks when its content is taller than the gap between minimap and stance tray.
	selection:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		local scale = selection:FindFirstChild("Scale") -- baked after the first art pass: a place not re-baked yet has none
		if not scale or not scale:IsA("UIScale") then
			return
		end
		local natural = selection.AbsoluteSize.Y / (main.Scale.Scale * scale.Scale)
		local fit = math.clamp(selectionRoom / math.max(natural, 1), 0.6, 1)
		if math.abs(fit - scale.Scale) > 0.01 then
			scale.Scale = fit
		end
	end)

	---- Wiring ----

	-- The baked slots of a bar, in order.
	local function slotsOf(bar: SlotBar): { Slot }
		local slots: { Slot } = {}
		for _, child in bar.Slots:GetChildren() do
			if child:IsA("ImageButton") then
				table.insert(slots, as(child))
			end
		end
		table.sort(slots, function(a: Slot, b: Slot)
			return a.LayoutOrder < b.LayoutOrder
		end)
		return slots
	end

	-- Fills a baked slot: picture when the art exists, else the name.
	local function setSlot(slot: Slot, iconKey: string, name: string, hotkey: string, onClick: () -> ())
		slot.NameLabel.Text = string.upper(name)
		slot.NameLabel.Visible = not setIcon(slot.Icon, iconKey)
		slot.Hotkey.Text = hotkey
		slot.Visible = true
		click(slot, onClick)
		slot.MouseEnter:Connect(function() -- hover glow; press shading is AutoButtonColor
			slot.Hover.Visible = slot:GetAttribute("State") ~= "Disabled"
		end)
		slot.MouseLeave:Connect(function()
			slot.Hover.Visible = false
		end)
	end

	local function toggleControls()
		autoCollapse = false -- the player has taken charge of it
		controlsOpen = not controlsOpen
		controlsCard.Visible = controlsOpen and not touch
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
			local def, state = Defs.Units[str(part, "TypeId")], part:GetAttribute("State")
			if part:GetAttribute("Team") == teamId and def and def.role ~= "Miner" and state ~= "Dead" and state ~= "Garrisoned" then
				table.insert(ids, num(part, "EntityId"))
			end
		end
		Selection.set(ids)
	end

	local function setStance(stance: string)
		send({ type = "Stance", stance = stance })
	end

	for key, stat in stats do
		tip(stat, function()
			return Descriptions.Resources[key]
		end)
	end
	tip(topBar.Keeps, function()
		return Descriptions.Keeps
	end)
	tip(map, function()
		return Descriptions.Minimap
	end)
	for _, slot in slotsOf(trainBar) do
		slot.Visible = false -- until the roster claims it below
	end

	if spectator then
		local hidden: { GuiObject } = { trainBar, buildBar, queueBar, stanceBar, selection, hintRow, toastFrame, topBar.IdleButton }
		for _, frame in hidden do
			frame.Visible = false
		end
	else
		local baked = slotsOf(trainBar)
		for i, id in roster do
			local slot, def = baked[i], Defs.Units[id]
			if not slot then
				warn(`[Hud] no baked train slot for {id}: re-run tools/studio/bake_hud.luau`)
				continue
			end
			trainSlots[id] = slot
			setSlot(slot, "icon_unit_" .. id, def.name, tostring(def.hotkey or i), function()
				train(id)
			end)
			slot.MouseButton2Click:Connect(function() -- right-click: take the last one of these out of the queue
				local queued = queue()
				for index = #queued, 1, -1 do
					if queued[index] == id then
						cancelTrain(index)
						break
					end
				end
			end)
			tip(slot, function()
				return because(Descriptions.unit(id), trainBlock(def))
			end)
		end
		baked = slotsOf(buildBar)
		for i, id in Defs.BuildOrder do
			local slot = baked[i]
			if not slot then
				warn(`[Hud] no baked build slot for {id}: re-run tools/studio/bake_hud.luau`)
				continue
			end
			buildSlots[id] = slot
			setSlot(slot, "icon_structure_" .. id, Defs.Structures[id].name, BUILD_KEYS[i] or "", function()
				pickBuild(id)
			end)
			tip(slot, function()
				return because(Descriptions.structure(id, BUILD_KEYS[i]), buildBlock(id))
			end)
		end
		for i = 1, Game.MaxQueue do
			local child = queueBar:FindFirstChild("Slot" .. i)
			if child then
				local slot: QueueSlot = as(child)
				queueSlots[i] = slot
				click(slot, function()
					cancelTrain(i)
				end)
				slot.MouseButton2Click:Connect(function()
					cancelTrain(i)
				end)
				tip(slot, function()
					return Descriptions.Queue
				end)
			end
		end
		for stance, button in stanceButtons do
			click(button, function()
				setStance(stance)
			end)
			tip(button, function()
				return Descriptions.Stances[stance]
			end)
		end
		for name, button in commandButtons do
			click(button, function()
				if name == "Ungarrison" then -- the selected keep or tower
					local part = ownStructure()
					if part then
						send({ type = name, structureId = part:GetAttribute("EntityId") })
					end
				else -- Stop / Hold / Formation / Disperse / Garrison (into the keep)
					send({ type = name, unitIds = Selection.ids, structureId = if name == "Garrison" then team:GetAttribute("KeepId") else nil })
				end
			end)
			tip(button, function()
				return Descriptions.Commands[name]
			end)
		end
		click(body.UpgradeButton, tryUpgrade)
		tip(body.UpgradeButton, function()
			local part = ownStructure()
			local upgrade = upgradeFor(part)
			local typeId = if part then str(part, "TypeId") else ""
			local def = Defs.Structures[typeId]
			return because(if def and def.upgradeTo then Descriptions.upgrade(typeId) else Descriptions.KeepUpgrade, if upgrade then upgradeBlock(upgrade) else nil)
		end)
		click(body.CancelButton, cancelBuild)
		tip(body.CancelButton, function()
			return Descriptions.CancelBuild
		end)
		click(topBar.IdleButton, function()
			Selection.set(idleMiners())
		end)
		tip(topBar.IdleButton, function()
			return Descriptions.IdleMiners
		end)
		controlsCard.Note.Text = Descriptions.KeysNote
		task.delay(20, collapseControls)
		click(stanceBar.SelectArmyButton, selectArmy)
		tip(stanceBar.SelectArmyButton, function()
			return Descriptions.Commands.SelectArmy
		end)
		click(controlsButton, toggleControls)
		tip(controlsButton, function()
			return Descriptions.Controls
		end)
		for i, item in Descriptions.Keys do
			local row: ControlRow = as(templates.ControlRow:Clone())
			row.LayoutOrder = i
			row.KeyLabel.Text, row.ActionLabel.Text = item[1], item[2]
			row.Parent = controlsCard.Rows
		end
	end

	applyLayout()
	refreshSelection()
	refreshMap()
	refreshView()
	refreshTop()

	team.AttributeChanged:Connect(refreshTeam)
	Selection.Changed:Connect(refreshSelection)
	BuildMode.Changed:Connect(refreshTeam)
	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(applyLayout)
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(applyLayout)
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
		if input.KeyCode == Enum.KeyCode.G and attackHeld then
			attackHeld = false
			refreshHint()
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

	-- Hotkeys: digits train (def.hotkey), Z/X/C/V pick a structure, J/K/L set the stance, Escape
	-- cancels placing, F1 toggles the controls card, U upgrades the selected post or keep. Never while
	-- typing. R / H / F / G / Ctrl+A belong to the input controller (G only shows the hint here) and
	-- Q / E / T to the powers.
	-- The `processed` flag is ignored on purpose: other scripts in this place mark keys processed.
	UserInputService.InputBegan:Connect(function(input)
		if spectator or input.UserInputType ~= Enum.UserInputType.Keyboard or UserInputService:GetFocusedTextBox() then
			return
		end
		local key = input.KeyCode
		local stance = STANCE_KEYS[key.Name]
		if key == Enum.KeyCode.Escape then
			BuildMode.set(nil)
		elseif key == Enum.KeyCode.F1 then
			toggleControls()
		elseif key == Enum.KeyCode.U then
			tryUpgrade()
		elseif key == Enum.KeyCode.G then
			attackHeld = #Selection.ids > 0
			refreshHint()
		elseif stance then
			setStance(stance)
		else
			local digit = key.Value - Enum.KeyCode.Zero.Value
			for i, id in roster do
				if (Defs.Units[id].hotkey or i) == digit then
					train(id)
				end
			end
			local buildType = Defs.BuildOrder[table.find(BUILD_KEYS, key.Name) or 0]
			if buildType then
				pickBuild(buildType)
			end
		end
	end)

	onWinner(matchState:GetAttribute("Winner"))
	player:GetAttributeChangedSignal("FormationPerRow"):Connect(refreshHint)
	matchState:GetAttributeChangedSignal("Winner"):Connect(function()
		onWinner(matchState:GetAttribute("Winner"))
	end)
	Net.Event.OnClientEvent:Connect(function(name: string, data: any)
		if typeof(data) ~= "table" then
			return
		elseif name == "MatchEnd" then
			onWinner(data.winner)
		elseif spectator or data.team ~= teamId then
			return
		elseif name == "Built" and Defs.Structures[data.typeId] then
			toast(`{Defs.Structures[data.typeId].name} complete`)
			if typeof(data.position) == "Vector3" then
				floatText(`{Defs.Structures[data.typeId].name} built`, C.Body, data.position)
			end
		elseif name == "Upgraded" and Defs.Structures[data.typeId] and typeof(data.position) == "Vector3" then
			floatText(`{Defs.Structures[data.typeId].name} rising`, C.Gold, data.position)
		elseif name == "KeepUpgrade" and data.done and Defs.KeepTiers[data.tier] then
			toast(`Your keep is now a {Defs.KeepTiers[data.tier].name}`)
		elseif (name == "Deposit" or name == "Bounty") and typeof(data.position) == "Vector3" then
			floatText(`+{data.amount}`, if data.resType == "Mana" then C.Mana else C.Gold, data.position)
		end
	end)

	RunService.PreRender:Connect(refreshView) -- four ray-plane hits: the camera box tracks the camera every frame

	local beat = 0
	while true do -- minimap dots at 15 Hz (pooled markers); the live numbers in the top bar and selection panel at 5 Hz
		task.wait(1 / 15)
		refreshMap()
		beat += 1
		if beat % 3 ~= 0 then
			continue
		end
		refreshSelection()
		refreshTop()
		if tipOwner and not shown(tipOwner) then -- its control was hidden under the pointer
			hideTip()
		end
	end
end

return Hud
