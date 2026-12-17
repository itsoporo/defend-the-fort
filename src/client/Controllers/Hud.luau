--!strict
-- In-match HUD: resources, both Statues' health, the Heart, clock; the bottom dock (Z / X / C open the
-- Unit / Building / Spell panel, stances); control groups; selection and structure info panels; minimap;
-- tooltips; controls card; floating numbers; end banner.
-- The instances are authored in StarterGui.Hud (tools/studio/bake_hud.luau); the types below list
-- the part of that tree this controller touches. It only finds them by name, sets properties,
-- connects events and clones Hud.Templates. Everything is laid out in 1080p design pixels and
-- MainFrame.Scale (Theme.scale) sizes the whole HUD for the screen; applyLayout() moves the same
-- frames between the desktop arrangement and the compact one for phones. Keys come from Config/Keys.
-- Depth and motion (hover, press, open, shine, count-up) live in UI/Fx; wipes in UI/Radial; the
-- helper panels in UI/Groups, UI/Billboard, UI/EntityMenus, UI/BarracksBoard, UI/Info, UI/Resource and UI/YardPanel; open popups
-- (the Z / X / C panel, the controls card) are tracked in UI/Popups: Q or a click outside closes them.
-- The tooltip follows the mouse.

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Game = require(ReplicatedStorage.Shared.Config.Game)
local Keys = require(ReplicatedStorage.Shared.Config.Keys)
local Upgrades = require(ReplicatedStorage.Shared.Config.Upgrades)
local PowerDefs = require(ReplicatedStorage.Shared.Config.Powers)
local Net = require(ReplicatedStorage.Shared.Net)
local Selection = require(script.Parent.Parent.Selection)
local OrderLog = require(script.Parent.Parent.OrderLog)
local BuildMode = require(script.Parent.Parent.BuildMode)
local PowerMode = require(script.Parent.Parent.PowerMode)
local InputContext = require(script.Parent.Parent.InputContext)
local Theme = require(script.Parent.Parent.UI.Theme)
local Defs = require(script.Parent.Parent.UI.Defs)
local Descriptions = require(script.Parent.Parent.UI.Descriptions)
local Fx = require(script.Parent.Parent.UI.Fx)
local Radial = require(script.Parent.Parent.UI.Radial)
local Ctx = require(script.Parent.Parent.UI.Ctx)
local Groups = require(script.Parent.Parent.UI.Groups)
local Billboard = require(script.Parent.Parent.UI.Billboard)
local Info = require(script.Parent.Parent.UI.Info)
local Popups = require(script.Parent.Parent.UI.Popups)
local Research = require(script.Parent.Parent.UI.Research)
local Resource = require(script.Parent.Parent.UI.Resource)
local YardPanel = require(script.Parent.Parent.UI.YardPanel)
local EntityMenus = require(script.Parent.Parent.UI.EntityMenus)
local BarracksBoard = require(script.Parent.Parent.UI.BarracksBoard)
local ToastStack = require(script.Parent.Parent.UI.ToastStack)
local Alerts = require(script.Parent.Parent.UI.Alerts)
local StanceWheel = require(script.Parent.Parent.UI.StanceWheel)

type Entry = Descriptions.Entry
type Bar = ImageLabel & { Fill: ImageLabel }
type CostRow = Frame & { Icon: ImageLabel, Label: TextLabel }
type Cost = ImageLabel & { Gold: CostRow, Mana: CostRow }
type Button = ImageButton & { Caption: TextLabel }
type KeyButton = Button & { Key: TextLabel }
type Slot = ImageButton & {
	Hover: ImageLabel, Icon: ImageLabel, NameLabel: TextLabel, Hotkey: TextLabel, Count: TextLabel, Cost: Cost,
	Cooldown: Radial.Wipe, Seconds: TextLabel, Lock: Frame & { Reason: TextLabel }, Grey: Frame,
}
type UpSlot = ImageButton & {
	Cancel: TextButton, NameLabel: TextLabel, Tier: TextLabel, Hotkey: TextLabel, Cost: Cost, Cooldown: Radial.Wipe, Seconds: TextLabel, Lock: Frame & { Reason: TextLabel },
}
type QueueSlot = ImageButton & { Cancel: TextButton, Icon: ImageLabel, NameLabel: TextLabel, Cooldown: Radial.Wipe, Seconds: TextLabel, Grey: Frame }
type Stat = Frame & { Label: TextLabel, Value: NumberValue, Delta: TextLabel }
type Note = ImageLabel & { Label: TextLabel }
type StatueBar = Bar & { HpText: TextLabel }
type Main = Frame & {
	Scale: UIScale,
	TopBar: ImageLabel & {
		Scale: UIScale, Gold: Stat, Mana: Stat, Pop: Stat,
		Statues: Frame & { Own: StatueBar, Enemy: StatueBar },
		Clock: TextLabel,
		IdleButton: Button & { Badge: TextLabel & { Beat: UIScale } },
	},
	Dock: ImageLabel & {
		Scale: UIScale, TabUnit: KeyButton, TabBuilding: KeyButton, TabSpell: KeyButton,
		DefendButton: KeyButton, CenterButton: KeyButton, AdvanceButton: KeyButton, RetreatButton: KeyButton, FallBackButton: KeyButton, MinersHomeButton: KeyButton, SelectArmyButton: KeyButton,
	},
	ActionPanel: CanvasGroup & { Open: UIScale, Card: ImageLabel & { Header: TextLabel, Slots: Frame, Upgrades: Frame } },
	Groups: ImageLabel & { Scale: UIScale },
	QueueBar: ImageLabel,
	Minimap: ImageLabel & { Map: TextButton & { ViewRect: Frame } },
	SelectionPanel: ImageLabel & {
		Divider: Frame,
		Top: Frame & { Icon: ImageLabel, Header: TextLabel },
		Body: Frame & {
			SubLabel: TextLabel, Groups: Frame, HpBar: Bar & { HpText: TextLabel },
			Commands: Frame & { Grid: UIGridLayout, StopButton: KeyButton, HoldButton: KeyButton, FormationButton: KeyButton, DisperseButton: KeyButton, GarrisonButton: Button },
			AttackTip: TextLabel, BuildTip: TextLabel,
		},
	},
	InfoPanel: ImageLabel,
	ResourcePanel: ImageLabel,
	YardPanel: ImageLabel,
	ControlsButton: KeyButton,
	ControlsCard: ImageLabel & { Rows: Frame, Note: TextLabel },
	HintRow: Note,
	Toast: Note,
	EndBanner: ImageLabel & { Header: TextLabel, Title: TextLabel },
	Tooltip: CanvasGroup & { Card: ImageLabel & { Top: Frame & { Icon: ImageLabel, Header: TextLabel, Role: TextLabel }, Cost: Cost, Body: TextLabel } },
}
type GroupRow = Frame & { Icon: ImageLabel, CountLabel: TextLabel, NameLabel: TextLabel }
type ControlRow = Frame & { KeyLabel: TextLabel, ActionLabel: TextLabel }
type FloatingText = BillboardGui & { Label: TextLabel, Anchor: Part }
type Templates = Frame & { GroupRow: GroupRow, ControlRow: ControlRow, FloatingText: FloatingText, WorldFolder: Folder, Icons: Folder }
type Floater = { gui: FloatingText, anchor: Part, free: boolean }
type PanelDef = { bind: string, tab: string, title: string }

local C = Theme.Color
local MAP_X, MAP_Z = Game.Map.halfLength, Game.Map.halfWidth
local MAX_FLOATERS = 20
local NUMBER_SIZE = 30 -- baked TextSize of the top-bar numbers
local PANELS: { [string]: PanelDef } = {
	Unit = { bind = "PanelUnit", tab = "TabUnit", title = "Muster" },
	Building = { bind = "PanelBuilding", tab = "TabBuilding", title = "Build" },
	Spell = { bind = "PanelSpell", tab = "TabSpell", title = "Overseer" },
}
local PANEL_ORDER = { "Unit", "Building", "Spell" }
local DIGITS = { [Enum.KeyCode.One] = 1, [Enum.KeyCode.Two] = 2, [Enum.KeyCode.Three] = 3, [Enum.KeyCode.Four] = 4, [Enum.KeyCode.Five] = 5, [Enum.KeyCode.Six] = 6, [Enum.KeyCode.Seven] = 7, [Enum.KeyCode.Eight] = 8 }
local RMB_TIME, RMB_MOVE = 0.35, 6 -- a right click shorter and stiller than this closes the panel (longer = camera drag)
local TIP_DX, TIP_DY = 18, 26 -- design px from the pointer to the tooltip's corner
local PENDING_TIME = 1 -- s an optimistic queue change waits for the server before it is forgotten
local SHINE_EVERY = 3 -- s between shine sweeps across affordable slots

-- Baked metrics in design pixels (keep in step with bake_hud.luau).
local MARGIN, GAP = 12, 12
local SLOT_W, SLOT_H = 124, 176
local BOT_H = 104
local UP_H = 112 -- baked height of a castle-upgrade slot (bake_hud.luau)
local DISC_ON = Theme.DiscOn
local GROUPS_W, DOCK_W = 536, 400 -- the groups strip includes the Fighters-only toggle
local PILL_W, PILL_H, QUEUE_H = 200, 44, 64
local TOP_W, TOP_H = 1002, 66
local HEART_H = 60 -- the Heart's row under the top bar
local SEL_W, MAP_W = 408, 440 -- selection / info panel width; minimap width (bake_hud.luau MAP_W)
local RIGHT_W = math.max(SEL_W, MAP_W) -- the right-hand column: the minimap with the selection / info card standing on it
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

-- "Ctrl+A", "Z", "/": how a Config/Keys binding reads on a key tab.
local function keyText(bind: string): string
	return Keys.text(bind) or ""
end

local readyAttr: { [string]: string } = {}
for _, id in PowerDefs.Order do
	readyAttr[id] = "PowerReady_" .. id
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
	local topBar, dock, panelGroup, queueBar, groupsBar = main.TopBar, main.Dock, main.ActionPanel, main.QueueBar, main.Groups
	local minimap, selection, infoPanel, hintRow, toastFrame, banner = main.Minimap, main.SelectionPanel, main.InfoPanel, main.HintRow, main.Toast, main.EndBanner
	local controlsButton, controlsCard, tooltip = main.ControlsButton, main.ControlsCard, main.Tooltip
	local map, viewRect, body, commands = minimap.Map, minimap.Map.ViewRect, selection.Body, selection.Body.Commands
	local panelCard = panelGroup.Card
	local stats: { [string]: Stat } = { Gold = topBar.Gold, Mana = topBar.Mana, Pop = topBar.Pop }
	local heartBar = main:FindFirstChild("HeartBar") :: GuiObject? -- baked by bake_hud (older places keep the Heart inside the top bar)
	local heart: any = if heartBar then heartBar:FindFirstChild("Heart") else (topBar :: any).Heart
	-- Defend / Advance / Retreat / Select all are baked straight under the top bar (older places keep them in the dock)
	local function control(name: string): any
		return main:FindFirstChild(name) or (dock :: any)[name]
	end
	local defendButton, centerButton, advanceButton, retreatButton, selectArmyButton = control("DefendButton"), control("CenterButton"), control("AdvanceButton"), control("RetreatButton"), control("SelectArmyButton")
	local stanceButtons: { [string]: KeyButton } = { Defend = defendButton, Center = centerButton, Advance = advanceButton, Retreat = retreatButton }
	local fallBackButton, minersHomeButton = control("FallBackButton"), control("MinersHomeButton")
	local stanceRow: { GuiObject } = { defendButton, centerButton, advanceButton, retreatButton, fallBackButton, minersHomeButton, selectArmyButton } -- control buttons: stances under the top bar, Select all beside the bottom dock
	local tabs: { [string]: KeyButton } = { Unit = dock.TabUnit, Building = dock.TabBuilding, Spell = dock.TabSpell }
	local commandButtons: { [string]: Button } = {
		Stop = commands.StopButton, Hold = commands.HoldButton, Formation = commands.FormationButton, Disperse = commands.DisperseButton,
		Garrison = commands.GarrisonButton,
	}
	-- Buttons with a baked hotkey tab ("Key"): hidden on touch.
	local keyed: { KeyButton } = {
		commands.StopButton, commands.HoldButton, commands.FormationButton, commands.DisperseButton, controlsButton,
		dock.TabUnit, dock.TabBuilding, dock.TabSpell, defendButton, advanceButton, retreatButton, selectArmyButton,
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
	if faction == "" then
		faction = Game.Teams[shownTeam].faction
	end
	local roster = Defs.Roster[faction]
	local folders = {
		Unit = Workspace:WaitForChild("Units"),
		Structure = Workspace:WaitForChild("Structures"),
		Resource = Workspace:WaitForChild("Resources"),
	}

	local touch = false
	local started = os.clock() -- clock fallback when the server has not published StartTime
	local drag: InputObject? = nil -- the press currently dragging the minimap
	local panelKind: string? = nil -- "Unit" / "Building" / "Spell" while a bottom panel is open
	local panelSlots: { Slot } = {}
	local upSlots: { UpSlot } = {}
	local upIds: { string } = {} -- castle upgrades listed under the open panel
	local slotIds: { string } = {} -- what each shown slot of the open panel stands for
	local affordable: { [number]: boolean } = {} -- last state per slot, to pulse the moment one becomes affordable
	local sinceShine = 0
	local queueSlots: { QueueSlot } = {}
	local groupRows: { GroupRow } = {}
	local markers: { [string]: { Frame } } = { MinimapUnitDot = {}, MinimapKeep = {}, MinimapCrystal = {}, MinimapStructure = {}, MinimapWall = {} }
	local controlsOpen = false -- opened from the CONTROLS button or the help key, never by itself
	local possessing = false -- driving a unit: the RTS chrome (stance row, groups, side panels) is put away
	local chromeAway = false -- `possessing` as of the last layout, so only a change slides the panels
	local compact = false -- narrow screen or phone (applyLayout)
	local selectionRoom = math.huge -- design px the selection panel may be tall before it is shrunk to fit
	local autoCollapse = true -- close the card once the player has found their feet, unless they toggled it
	local orders = 0
	local tipOwner: GuiObject? = nil -- control the tooltip is showing for
	local tipToken = 0
	local tipInput: InputObject? = nil -- touch being watched for a long press
	local suppressUntil = 0 -- a long press must not also click the button
	local floaters: { Floater } = {}
	local worldFolder: Folder? = nil
	local panelHome = UDim2.new() -- where the bottom panel rests (applyLayout)
	local panelRest = 1 -- its scale when open (compact screens shrink it)
	local queueHome = { x = 0, bottom = 0, cx = 0, panelBottom = 0 } -- design px, set by applyLayout (placeQueue)
	local rmb: { time: number, moved: number, open: boolean }? = nil
	local queued: { string } = {} -- the shown team's training queue, refreshed with the team folder
	local lastSeconds: { [TextLabel]: number } = {}
	local heartTween: Tween? = nil
	local beatTween: Tween? = nil
	local info: Info.Api
	local resource: Resource.Api
	local yard: YardPanel.Api
	local ctx: Ctx.Ctx
	local refreshTeam: () -> ()
	local placeQueue: () -> () -- QueueBar (and the Barracks row stacked on it): home in the left column, or on top of the open panel
	-- Queue changes the player just made, shown before the server's Queue attribute catches up:
	-- { add = unit type } waits for the queue to grow past `len`, { del = index } for it to shrink below.
	local ops: { { add: string?, del: number?, len: number, t: number } } = {}
	local panelPopup: Popups.Popup -- the Z / X / C panel and the controls card, for Q and click-outside (UI/Popups)
	local controlsPopup: Popups.Popup

	-- Numeric team attribute (Gold, Mana, Pop, PopCap, QueueProgress, KeepTier, ...).
	local function attr(name: string): number
		return num(team, name)
	end

	local function queue(): { string }
		return queued
	end

	-- The server's queue plus the changes the player made that it has not confirmed yet (see `ops`).
	local function readQueue()
		local text = str(team, "Queue")
		local list = if text ~= "" then string.split(text, ",") else {}
		local serverLen, now = #list, os.clock()
		local keep = {}
		for _, op in ops do
			local confirmed = if op.add then serverLen > op.len else serverLen < op.len
			if not confirmed and now - op.t < PENDING_TIME then
				table.insert(keep, op)
				if op.add then
					table.insert(list, op.add)
				elseif op.del and list[op.del] then
					table.remove(list, op.del)
				end
			end
		end
		ops = keep
		queued = list
	end
	readQueue()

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

	-- Fills a baked price chip: coin + gold (hidden for a spell, which costs mana only), crystal + mana
	-- when there is any; red when short.
	local function showCost(chip: Cost, gold: number, mana: number, suffix: string?)
		chip.Gold.Visible = gold > 0 or mana == 0
		chip.Gold.Label.Text = `{gold}{suffix or ""}`
		chip.Gold.Label.TextColor3 = if attr("Gold") < gold then C.Bad else C.Gold
		chip.Mana.Visible = mana > 0
		chip.Mana.Label.Text = tostring(mana)
		chip.Mana.Label.TextColor3 = if attr("Mana") < mana then C.Bad else C.Mana
	end

	---- Tooltip: hover with a mouse, long-press on touch ----

	-- Follows the mouse (below and right of the pointer, flipped to stay on screen), moved every frame by the
	-- loop at the bottom. Touch has no pointer: there it is pinned to the pressed control (centred above it,
	-- below when there is no room, beside it as a last resort). Offsets are design pixels.
	local function placeTip()
		local owner = tipOwner
		if not owner then
			return
		end
		local g = main.Scale.Scale
		local size, screen = tooltip.AbsoluteSize / g, main.AbsoluteSize / g
		local x, y
		if touch then
			local at, own = (owner.AbsolutePosition - main.AbsolutePosition) / g, owner.AbsoluteSize / g
			x, y = at.X + (own.X - size.X) / 2, at.Y - size.Y - 10
			if y < 6 then
				y = at.Y + own.Y + 10
				if y + size.Y > screen.Y - 6 then
					x, y = if at.X - size.X - 10 >= 6 then at.X - size.X - 10 else at.X + own.X + 10, at.Y
				end
			end
		else
			local loc = UserInputService:GetMouseLocation()
			local p = (Vector2.new(loc.X, loc.Y - GuiService:GetGuiInset().Y) - main.AbsolutePosition) / g
			x, y = p.X + TIP_DX, p.Y + TIP_DY
			if x + size.X > screen.X - 6 then
				x = p.X - TIP_DX - size.X
			end
			if y + size.Y > screen.Y - 6 then
				y = p.Y - TIP_DY - size.Y
			end
		end
		tooltip.Position = UDim2.fromOffset(
			math.clamp(x, 6, math.max(6, screen.X - size.X - 6)),
			math.clamp(y, 6, math.max(6, screen.Y - size.Y - 6))
		)
	end

	local function hideTip()
		tipOwner = nil
		tipToken += 1
		local token = tipToken
		Fx.fade(tooltip, 1)
		task.delay(0.2, function()
			if token == tipToken then
				tooltip.Visible = false
			end
		end)
	end

	local function showTip(owner: GuiObject, entry: Entry)
		tipOwner = owner
		tipToken += 1
		local card = tooltip.Card
		local top = card.Top
		local inset = if setIcon(top.Icon, entry.icon) then 66 else 0
		top.Header.Text, top.Header.Position = string.upper(entry.title), UDim2.fromOffset(inset, 0)
		top.Role.Text, top.Role.Position = entry.role or "", UDim2.fromOffset(inset, 32)
		top.Size = UDim2.new(1, 0, 0, if inset > 0 or entry.role then 56 else 30)
		card.Cost.Visible = entry.gold ~= nil or entry.mana ~= nil
		if entry.gold or entry.mana then
			showCost(card.Cost, entry.gold or 0, entry.mana or 0, entry.per)
		end
		card.Body.Text = entry.text
		-- a bare tip (just a title, like "Q - cancel") is only as wide as its text, with no divider or empty body
		local bare = entry.text == "" and inset == 0 and not entry.role and entry.gold == nil and entry.mana == nil
		local divider = card:FindFirstChild("Divider")
		if divider then
			(divider :: GuiObject).Visible = not bare
		end
		card.Body.Visible = not bare
		tooltip.Size = UDim2.fromOffset(if bare then math.ceil(top.Header.TextBounds.X) + 40 else 520, 0)
		placeTip()
		if not tooltip.Visible then
			tooltip.GroupTransparency = 1
			tooltip.Visible = true
		end
		Fx.fade(tooltip, 0)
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

	local because = Descriptions.because -- a disabled control's tooltip opens with the reason, in red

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

	-- kind: "bad" / "alert" / "info" (UI/ToastStack); `bad` alone still means "bad".
	local pushToast = ToastStack.start(toastFrame)
	local function toast(text: string, bad: boolean?, kind: string?)
		pushToast(text, kind or (if bad then "bad" else "info"))
	end
	local alert = Alerts.start(map, templates, toast)

	---- Training, building and powers: what each costs, what stops it ----

	-- Mirrors the server's Train checks; nil = allowed.
	local function trainBlock(def: Defs.Unit): string?
		if (def.tier or 1) > attr("KeepTier") then
			return `Needs keep tier {def.tier}: upgrade your keep`
		elseif def.requires and attr("Upgrade_" .. def.requires) < 1 then
			return `Needs {Upgrades.Defs[def.requires].name} (Armory upgrade)`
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

	local function train(unitType: string): boolean
		local why = trainBlock(Defs.Units[unitType])
		if why then
			toast(why, true)
			if why == "Population full" then -- red flash on the counter that is in the way
				stats.Pop.Label.TextColor3 = C.Bad
				TweenService:Create(stats.Pop.Label, TweenInfo.new(0.6), { TextColor3 = C.Body }):Play()
			end
			return false
		end
		table.insert(ops, { add = unitType, len = #queued, t = os.clock() }) -- the queue bar shows it now, not a round trip later
		send({ type = "Train", unitType = unitType })
		refreshTeam()
		return true
	end

	-- Cancels the queued unit at `index` (1 = in training); the server refunds it in full.
	local function cancelTrain(index: number)
		local id = queued[index]
		if id then
			table.insert(ops, { del = index, len = #queued, t = os.clock() })
			send({ type = "CancelTrain", index = index })
			local def = Defs.Units[id]
			toast(`{def.name} cancelled \u{B7} refunded {def.gold} gold{if def.mana > 0 then ` {def.mana} mana` else ""}`)
			refreshTeam()
		end
	end

	-- What a structure costs to start: walls are priced per stud, so one stud is the floor.
	local function buildCost(def: Defs.Structure): number
		return def.goldPerStud or def.gold
	end

	local function buildBlock(structureType: string): string?
		return if attr("Gold") < buildCost(Defs.Structures[structureType]) then "Not enough gold" else nil
	end

	-- Seconds until the power is ready (0 = ready) and why it cannot be cast now, if it cannot.
	local function powerStatus(id: string): (number, string?)
		local left = math.max(0, num(team, readyAttr[id]) - Workspace:GetServerTimeNow())
		if left > 0 then
			return left, "Recharging"
		elseif attr("Mana") < PowerDefs.Defs[id].mana then
			return 0, "Not enough mana"
		end
		return 0, nil
	end

	local function nameOfPower(id: string): string
		return PowerDefs.Defs[id].names[faction] or id
	end

	---- Status line: what the player is doing right now and how to get out of it ----

	local function refreshHint()
		local placing = BuildMode.current
		local def = if placing then Defs.Structures[placing] else nil
		local aiming = PowerMode.current
		local text: string? = nil
		local perRank = player:GetAttribute("FormationPerRow") -- set by Input while F is held
		local cancel = keyText("Cancel")
		if def then
			local how = if touch then (if def.link then "tap one post, then another" else "tap the ground") .. " \u{B7} tap its slot again to cancel"
				else (if def.link then "click one post, then another" elseif def.thorns then "click to place, drag to lay a row" else "click to place") .. ` \u{B7} Right-click / {cancel} to cancel`
			text = `Placing {def.name} \u{2014} {how}`
		elseif aiming then
			text = if touch then `{nameOfPower(aiming)}: tap the ground to cast \u{2014} tap the slot again to cancel`
				else `{nameOfPower(aiming)}: click the ground to cast \u{2014} Right-click / {cancel} to cancel`
		elseif InputContext.get() == "waypoint" then
			text = `Path \u{2014} Ctrl + right-click adds a point \u{B7} release Ctrl to send it \u{B7} {cancel} cancels`
		elseif InputContext.get() == "attack" then
			text = `Attack-move \u{2014} click the ground \u{B7} {keyText("AttackMove")} or Right-click / {cancel} to cancel`
		elseif typeof(perRank) == "number" then
			text = `Formation: {player:GetAttribute("FormationName") or "Line"} \u{B7} {perRank} per rank \u{B7} {keyText("FormationPrev")} / {keyText("FormationNext")} or wheel: shape \u{B7} Shift+wheel: per rank \u{B7} press, drag to spread, release to send \u{B7} release {keyText("Formation")} to drop it`
		end
		hintRow.Visible = text ~= nil and not spectator
		hintRow.Label.Text = text or ""
	end

	-- While a mode is armed (placing, casting, attack-move, a path, possessing) a small tag on the pointer says how to get out.
	local function refreshModeTip()
		if touch or spectator then
			return
		end
		local ctx = InputContext.get()
		local text: string? = nil
		if BuildMode.current or PowerMode.current or ctx == "waypoint" or ctx == "attack" then
			text = `{keyText("Cancel")} - cancel`
		elseif ctx == "possess" then
			text = `{keyText("PossessRelease")} - release`
		end
		if text and (tipOwner == nil or (tipOwner == main and tooltip.Card.Top.Header.Text ~= string.upper(text))) then
			showTip(main, { title = text, text = "" })
		elseif not text and tipOwner == main then
			hideTip()
		end
	end

	---- The bottom panel (Z Unit / X Building / C Spell) ----

	local function entriesOf(kind: string): { string }
		return if kind == "Unit" then roster elseif kind == "Building" then Defs.BuildOrder else PowerDefs.Order
	end

	-- Why this slot cannot be used right now: (lock text for the padlock, plain reason). Both nil = fine.
	local function blockOf(kind: string, id: string): (string?, string?)
		if kind == "Unit" then
			local def = Defs.Units[id]
			local locked = if (def.tier or 1) > attr("KeepTier") then `KEEP TIER {def.tier}` else nil
			return locked, trainBlock(def)
		elseif kind == "Building" then
			return nil, buildBlock(id)
		end
		local _, why = powerStatus(id)
		return nil, why
	end

	local function slotTip(i: number): Entry
		local kind, id = panelKind, slotIds[i]
		if not kind or not id then
			return { title = "", text = "" }
		end
		local _, why = blockOf(kind, id)
		if kind == "Unit" then
			return because(Descriptions.unit(id, i), why)
		elseif kind == "Building" then
			return because(Descriptions.structure(id, i), why)
		end
		local entry = Descriptions.power(id, faction, i)
		entry.icon, entry.mana = `icon_power_{id}_{faction}`, PowerDefs.Defs[id].mana
		return because(entry, if why then `{why}{if why == "Recharging" then `: ready in {math.ceil((powerStatus(id)))} s` else ""}` else nil)
	end

	local function setSeconds(label: TextLabel, seconds: number)
		if lastSeconds[label] ~= seconds then
			lastSeconds[label] = seconds
			label.Text = tostring(seconds)
		end
	end

	---- Castle upgrades: the second row of the Unit / Building panel (Forge, Fletcher, Armory / Mason's Yard) ----

	local function upgradeIdsOf(kind: string): { string }
		local out = {}
		if kind ~= "Spell" then
			for _, id in Upgrades.Order do
				if (Upgrades.Defs[id].building == "MasonYard") == (kind == "Building") then
					table.insert(out, id)
				end
			end
		end
		return out
	end

	local function fillUpgrades(kind: string)
		upIds = upgradeIdsOf(kind)
		panelCard.Upgrades.Visible = #upIds > 0
		for i, slot in upSlots do
			local id = upIds[i]
			slot.Visible = id ~= nil
			if id then
				slot.NameLabel.Text = string.upper(Upgrades.Defs[id].name)
				slot.Hotkey.Text = "\u{21E7}" .. i
				slot.Hotkey.Visible = not touch
				slot.Cooldown.Visible, slot.Seconds.Visible, slot.Lock.Visible = false, false, false
			end
		end
	end

	local function refreshUpgrades()
		for i, id in upIds do
			local slot = upSlots[i]
			local def = Upgrades.Defs[id]
			local nextTier, lock, why = Research.state(ctx, id)
			local t = if nextTier then def.tiers[nextTier] else nil
			local busy = Research.busy(ctx, id)
			local queued = Research.queued(ctx, id) -- paid for, waiting behind another upgrade: greyed, click cancels
			slot.Tier.Text = if t then `LV {(nextTier :: number) - 1}/{#def.tiers}` else "MAX"
			slot.Cost.Visible = t ~= nil and not busy and not queued
			if t then
				showCost(slot.Cost, t.gold, t.mana)
			end
			slot.Lock.Visible = lock ~= nil
			if lock then
				slot.Lock.Reason.Text = lock
			end
			slot.Cancel.Visible = busy or queued
			Theme.setState(slot, if busy then "Active" elseif queued or why then "Disabled" else "Normal")
		end
	end

	local function tickUpgrades()
		for i, id in upIds do
			local slot = upSlots[i]
			local progress = attr("UpgradeProgress_" .. id)
			local on = progress > 0
			slot.Cooldown.Visible, slot.Seconds.Visible = on, on
			if on then
				local def = Upgrades.Defs[id]
				local remaining = 1 - math.clamp(progress, 0, 1)
				Radial.set(slot.Cooldown, remaining)
				setSeconds(slot.Seconds, math.ceil(remaining * def.tiers[attr("Upgrade_" .. id) + 1].time))
			end
		end
	end

	-- Puts the kind's entries into the eight baked slots; slots beyond the list hide.
	local function fillPanel(kind: string)
		local ids = entriesOf(kind)
		slotIds = ids
		panelCard.Header.Text = Theme.spaced(PANELS[kind].title)
		fillUpgrades(kind)
		panelCard.Size = UDim2.fromOffset(math.max(#ids, #upIds) * (SLOT_W + GAP) - GAP + 40, SLOT_H + 52 + if #upIds > 0 then UP_H + 14 else 0)
		table.clear(affordable)
		for i, slot in panelSlots do
			local id = ids[i]
			slot.Visible = id ~= nil
			if id then
				local label, iconKey = "", ""
				if kind == "Unit" then
					label, iconKey = Defs.Units[id].name, "icon_unit_" .. id
				elseif kind == "Building" then
					label, iconKey = Defs.Structures[id].name, "icon_structure_" .. id
				else
					label, iconKey = nameOfPower(id), `icon_power_{id}_{faction}`
				end
				slot.NameLabel.Text = string.upper(label)
				local drawn = setIcon(slot.Icon, iconKey)
				slot.NameLabel.Position = UDim2.new(0.5, 0, 0, if drawn then 86 else 40)
				slot.Hotkey.Text = tostring(i)
				slot.Hotkey.Visible = not touch
				slot.Cooldown.Visible, slot.Seconds.Visible, slot.Lock.Visible, slot.Count.Visible = false, false, false, false
				slot:SetAttribute("State", "")
			end
		end
	end

	-- Costs, dimming, padlocks, queued counts and the "just became affordable" pulse for the open panel.
	local function refreshSlots()
		local kind = panelKind
		if not kind then
			return
		end
		refreshUpgrades()
		local counts: { [string]: number } = {}
		for _, id in queued do
			counts[id] = (counts[id] or 0) + 1
		end
		for i, id in slotIds do
			local slot = panelSlots[i]
			local lock, why = blockOf(kind, id)
			local active = (kind == "Building" and BuildMode.current == id) or (kind == "Spell" and PowerMode.current == id)
			if kind == "Unit" then
				local def = Defs.Units[id]
				showCost(slot.Cost, def.gold, def.mana)
			elseif kind == "Building" then
				local def = Defs.Structures[id]
				showCost(slot.Cost, buildCost(def), 0, if def.goldPerStud then "/stud" else nil)
			else
				showCost(slot.Cost, 0, PowerDefs.Defs[id].mana)
			end
			slot.Lock.Visible = lock ~= nil
			if lock then
				slot.Lock.Reason.Text = lock
			end
			slot.Count.Visible = kind == "Unit" and (counts[id] or 0) > 0
			slot.Grey.Visible = kind == "Unit" and ((counts[id] or 0) > 0 or attr("QueueCount") >= Game.MaxQueue)
			slot.Count.Text = `x{counts[id] or 0}`
			Theme.setState(slot, if active then "Active" elseif why then "Disabled" else "Normal")
			local ok = why == nil
			if affordable[i] == false and ok and slot.Visible then
				Fx.pulse(slot)
				Fx.flash(slot)
			end
			affordable[i] = ok
		end
	end

	-- Per frame: radial wipes (the unit in training, a power recharging) and their seconds. A power that
	-- finishes recharging flashes.
	local function tickRadials()
		local kind = panelKind
		if kind == "Unit" or kind == "Spell" then
			local first = queued[1]
			for i, id in slotIds do
				local slot = panelSlots[i]
				local remaining, seconds = 0, 0
				if kind == "Unit" then
					if first == id then
						remaining = 1 - math.clamp(attr("QueueProgress"), 0, 1)
						seconds = math.ceil(remaining * (Defs.Units[id].trainTime or 0))
					end
				else
					local left = powerStatus(id)
					remaining = math.clamp(left / PowerDefs.Defs[id].cooldown, 0, 1)
					seconds = math.ceil(left)
				end
				local on = remaining > 0
				if slot.Cooldown.Visible and not on and kind == "Spell" then
					Fx.flash(slot) -- recharged
					Fx.pulse(slot)
				end
				slot.Cooldown.Visible, slot.Seconds.Visible = on, on
				if on then
					Radial.set(slot.Cooldown, remaining)
					setSeconds(slot.Seconds, seconds)
				end
			end
		end
		local slot = queueSlots[1]
		if slot and queueBar.Visible then
			local on = queued[1] ~= nil
			slot.Cooldown.Visible, slot.Seconds.Visible = on, on
			if on then
				local remaining = 1 - math.clamp(attr("QueueProgress"), 0, 1)
				Radial.set(slot.Cooldown, remaining)
				setSeconds(slot.Seconds, math.ceil(remaining * (Defs.Units[queued[1]].trainTime or 0)))
			end
		end
		tickUpgrades()
		info.tick()
		yard.tick()
	end

	local function setPanel(kind: string?)
		if kind == panelKind then
			return
		end
		local previous = panelKind
		panelKind = kind
		InputContext.set("panel", kind ~= nil)
		for name, tab in tabs do
			Theme.setState(tab, if name == kind then "Active" else "Normal")
		end
		hideTip()
		if kind then
			Popups.opened(panelPopup)
			fillPanel(kind)
			refreshSlots()
			local tab = tabs[kind]
			local from = Vector2.new(
				((tab.AbsolutePosition.X + tab.AbsoluteSize.X / 2) - (main.AbsolutePosition.X + main.AbsoluteSize.X / 2)) / main.Scale.Scale * 0.35,
				90
			)
			Fx.open(panelGroup, if previous then Vector2.new(0, 14) else from, panelHome, panelRest)
			placeQueue()
		else
			placeQueue()
			Fx.close(panelGroup, Vector2.new(0, 60), panelHome, function()
				if panelKind == nil then
					panelGroup.Visible = false
				end
			end)
		end
	end

	panelPopup = {
		isOpen = function()
			return panelKind ~= nil
		end,
		close = function()
			setPanel(nil)
		end,
		inside = function()
			return { panelGroup :: GuiObject, dock :: GuiObject }
		end,
	}
	Popups.register(panelPopup)

	local function togglePanel(kind: string)
		setPanel(if panelKind == kind then nil else kind)
	end

	local function togglePower(id: string): boolean
		if PowerMode.current == id then
			PowerMode.set(nil) -- the same slot again cancels
			return false
		end
		local left, why = powerStatus(id)
		if why then
			toast(if why == "Recharging" then `{nameOfPower(id)} recharging: {math.ceil(left)} s` else why, true)
			return false
		end
		BuildMode.set(nil)
		if touch then
			PowerMode.pointer = nil -- no hover on touch: the ring appears where the finger lands
		end
		PowerMode.set(id)
		return true
	end

	-- A slot of the open panel was clicked or its digit pressed.
	local function activate(i: number)
		local kind, id = panelKind, slotIds[i]
		if not kind or not id then
			return
		end
		local slot = panelSlots[i]
		local _, why = blockOf(kind, id)
		local ok = false
		if kind == "Unit" then
			ok = train(id)
		elseif kind == "Building" then
			if BuildMode.current == id then
				BuildMode.set(nil)
			elseif why then
				toast(why, true)
			else
				BuildMode.set(id)
				ok = true
			end
		else
			ok = togglePower(id)
		end
		if ok then
			Fx.pulse(slot, 0.08)
			if kind ~= "Unit" then
				setPanel(nil) -- armed: BuildMode / PowerMode own Q and right-click now
			end
		else
			Fx.shake(slot) -- the reason was toasted by train / build / power
		end
	end

	---- Selection panel (units, crystals, a mixed group); one structure shows the info panel ----

	-- Cancel the last queued unit; else the selected unfinished structure; else the newest unfinished one.
	local function cancelLast()
		if info.cancelBuild() then
			return
		end
		if #queued > 0 then
			cancelTrain(#queued)
			return
		end
		local newest: BasePart?, newestId = nil, -1
		for _, part in folders.Structure:GetChildren() do
			local id = num(part, "EntityId")
			if part:IsA("BasePart") and part:GetAttribute("Team") == teamId and part:GetAttribute("Built") == false and id > newestId then
				newest, newestId = part, id
			end
		end
		if newest then
			send({ type = "CancelBuild", structureId = newestId })
			toast("Build cancelled")
		else
			toast("Nothing to cancel", true)
		end
	end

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
		local first = parts[1]
		local single = if first and #parts == 1 then str(first, "Kind") else ""
		local isYard = single == "Structure" and Upgrades.Buildings[str(first :: BasePart, "TypeId")] ~= nil -- both teams: the enemy's is read-only
		-- hide the side panels that do not apply (never the one about to show again: hide fades and would win over show)
		if not (single == "Structure" and not isYard) then
			info.hide()
		end
		if not isYard then
			yard.hide()
		end
		if single ~= "Resource" then
			resource.hide()
		end
		if single == "Structure" then
			selection.Visible = false
			if isYard then
				yard.show(first :: BasePart)
			else
				info.show(first :: BasePart)
			end
			return
		elseif single == "Resource" then
			selection.Visible = false
			resource.show(first :: BasePart)
			return
		end
		selection.Visible = #parts > 0
		if not first then
			return
		end

		local kind, typeId = str(first, "Kind"), str(first, "TypeId")
		local def = Defs.Units[typeId]
		local own = first:GetAttribute("Team") == teamId
		local many = #parts > 1
		local title, sub = `{#parts} units`, ""
		local iconKey: string? = nil
		if many then
			-- one GroupRow per unit type, below
		else
			title, iconKey = if def then def.name else typeId, "icon_unit_" .. typeId
			sub = `{if own then "" else "Enemy "}{if def then def.role else "Unit"}, {str(first, "State")}`
		end
		-- Compact: a short card under the minimap, its title in the health bar and the commands in one row.
		local top = selection.Top
		top.Visible, selection.Divider.Visible = not compact, not compact
		commands.Grid.CellSize = if compact then UDim2.new(0.25, -9, 0, 66) else UDim2.new(0.5, -GAP / 2, 0, 66)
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
		body.BuildTip.Visible = miners and not compact
		body.AttackTip.Visible = own and kind == "Unit" and not touch

		local unitCmds = own and kind == "Unit"
		for _, button in commandButtons do
			button.Visible = unitCmds
		end
		commands.Visible = unitCmds
	end

	---- Top bar: Statues, the Heart, clock, idle miners ----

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

	local function statueBar(folder: Instance, statueBar: StatueBar)
		local hp, maxHp = num(folder, "StatueHP"), num(folder, "StatueMaxHP")
		statueBar.Fill.Size = UDim2.fromScale(if maxHp > 0 then math.clamp(hp / maxHp, 0, 1) else 0, 1)
		statueBar.HpText.Text = if maxHp > 0 then `{math.ceil(hp)} / {maxHp}` else ""
	end

	-- Ring, tint and text for the Heart: who leads and how far, or who holds it and what it pays.
	local function refreshHeart()
		local owner, claimant, progress = num(matchState, "HeartOwner"), num(matchState, "HeartClaimant"), num(matchState, "HeartProgress")
		local who = if owner == teamId then "you" else "the enemy"
		local text, color = "Unclaimed", C.Secondary
		if owner ~= 0 then
			text, color = `Held by {if spectator then `team {owner}` else who}  {Descriptions.HeartBonus}`, C.Team[owner] or C.Title
			progress = 1
		elseif claimant ~= 0 then
			text, color = `{if spectator then `Team {claimant}` elseif claimant == teamId then "You" else "Enemy"} claiming {math.floor(progress * 100)}%`, C.Team[claimant] or C.Title
		else
			progress = 0
		end
		Radial.tint(heart.Ring.Progress, color, 0)
		Radial.set(heart.Ring.Progress, 1 - progress)
		heart.State.Text = text
		heart.State.TextColor3 = if owner ~= 0 then C.Title else C.Body
		-- held: the rim shimmers (a looping gradient turn); otherwise it rests
		if owner ~= 0 and not heartTween then
			local t = TweenService:Create(heart.Ring.Edge.Shimmer, TweenInfo.new(2.4, Enum.EasingStyle.Linear, Enum.EasingDirection.In, -1), { Rotation = 360 })
			heartTween = t
			t:Play()
		elseif owner == 0 and heartTween then
			heartTween:Cancel()
			heartTween = nil
			heart.Ring.Edge.Shimmer.Rotation = 0
		end
	end

	local function refreshTop()
		statueBar(team, topBar.Statues.Own)
		statueBar(enemy, topBar.Statues.Enemy)
		refreshHeart()
		if matchState:GetAttribute("Winner") == nil then
			local start = matchState:GetAttribute("StartTime")
			local elapsed = math.floor(math.max(0, if typeof(start) == "number" then Workspace:GetServerTimeNow() - start else os.clock() - started))
			topBar.Clock.Text = string.format("%d:%02d", elapsed // 60, elapsed % 60)
		end
		local idle = #idleMiners()
		topBar.IdleButton.Visible = idle > 0 and not spectator -- only there when it has work to point at
		local badge = topBar.IdleButton.Badge
		badge.Text = tostring(idle)
		badge.Visible = idle > 0
		if idle > 0 and not beatTween then
			beatTween = Fx.beat(badge.Beat, 0.18)
		elseif idle == 0 and beatTween then
			beatTween:Cancel()
			beatTween = nil
			badge.Beat.Scale = 1
		end
		Theme.setState(topBar.IdleButton, if idle > 0 then "Normal" else "Disabled")
	end

	function refreshTeam()
		readQueue()
		for key, stat in stats do
			local value, target = stat.Value, attr(key)
			local before = value:GetAttribute("Target")
			if before ~= target then
				value:SetAttribute("Target", target)
				if typeof(before) == "number" and key ~= "Pop" then
					local delta = target - before
					if math.abs(delta) >= 5 then -- a delivery or a purchase, not the 1/s trickle: pulse and float the change
						stat.Label.TextSize = NUMBER_SIZE
						TweenService:Create(stat.Label, TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, 0, true), { TextSize = NUMBER_SIZE + 8 }):Play()
						Fx.delta(stat.Delta, `{if delta > 0 then "+" else "-"}{math.abs(delta)}`, if delta < 0 then C.Bad elseif key == "Mana" then C.Mana else C.Gold)
					end
				end
				TweenService:Create(value, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Value = target }):Play()
			end
		end
		showNumbers()
		refreshHint()
		if spectator then
			return
		end
		refreshSlots()
		yard.refresh()
		queueBar.Visible = #queued > 0
		for i, slot in queueSlots do
			local id = queued[i]
			slot.Visible = id ~= nil
			if id then
				slot.NameLabel.Visible = not setIcon(slot.Icon, "icon_unit_" .. id)
				slot.NameLabel.Text = string.upper(string.sub(Defs.Units[id].name, 1, 2))
			end
			slot.Grey.Visible = i > 1 -- waiting its turn
			if i > 1 then
				slot.Cooldown.Visible, slot.Seconds.Visible = false, false
			end
		end
		for stance, button in stanceButtons do
			local on = team:GetAttribute("Stance") == stance
			if on and button:GetAttribute("State") ~= "Active" then
				Fx.stamp(button) -- the army just took this stance
			end
			Theme.setState(button, if on then "Active" else "Normal")
			local disc = button:FindFirstChild("Disc") -- the round Defend button draws its own face
			local grad = disc and disc:FindFirstChildOfClass("UIGradient")
			if grad then
				grad.Color = DISC_ON -- the disc only shows the current stance now (the wheel gives the orders)
			end
		end
		local current = team:GetAttribute("Stance")
		if type(current) == "string" and Descriptions.Stances[current] then
			local cap, ico, keyTab = defendButton:FindFirstChild("Caption"), defendButton:FindFirstChild("Icon"), defendButton:FindFirstChild("Key")
			if cap and cap:IsA("TextLabel") then
				cap.Text = string.upper(current)
			end
			if ico and ico:IsA("ImageLabel") then
				setIcon(ico, "icon_action_" .. (if current == "Center" then "AttackMove" else current))
			end
			if keyTab and keyTab:IsA("TextLabel") then
				keyTab.Text = Keys.text("StanceWheel")
			end
		end
		if Selection.ids[1] and #Selection.ids == 1 then
			refreshSelection() -- the info panel shows queue, upgrade price, garrison
		end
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
			if part:GetAttribute("Fog") == 2 then -- fog of war: never explored, not on the map yet
				continue
			elseif typeId == "Wall" and part:IsA("BasePart") then -- a thin line along the part's X axis, Size.X long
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
			if state ~= "Garrisoned" and state ~= "Dead" and part:GetAttribute("Fog") == nil then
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
		local statue = Descriptions.Statue.title
		banner.Header.Text = Theme.spaced(if spectator then `Team {winner} wins` elseif won then `The enemy {statue} has fallen` else `Your {statue} has fallen`)
		banner.Title.Text = Theme.spaced(if spectator then "Match over" elseif won then "Victory" else "Defeat")
		banner.Title.TextColor3 = if won or spectator then C.Title else C.Bad
		banner.Visible = true
		setPanel(nil)
	end

	---- Layout: one tree, scaled as a whole, arranged for desktop or compact screens ----

	-- Bottom-left: control groups, the "?" pill and the queue above them. Bottom-centre: the dock (panel
	-- tabs + stances) with the Z / X / C panel standing on it. Bottom-right: the minimap with the
	-- selection / info panel standing on it. Compact (phones): the minimap goes top-right with the
	-- selection panel under it, the top bar slides left, and the dock shrinks to fit beside the groups.
	local sidePanels: { GuiObject } = { selection, infoPanel, main.ResourcePanel, main.YardPanel } -- they share the slot above the minimap
	-- The open Z / X / C panel is as wide as the middle of the screen and covers the queue's home at the left: while it is
	-- open the queue rows stand centred right on top of it (the Barracks row follows, UI/BarracksBoard), never under it.
	function placeQueue()
		if panelKind then
			local natural = panelGroup.AbsoluteSize.Y / (main.Scale.Scale * math.max(panelGroup.Open.Scale, 0.01)) * panelRest
			queueBar.AnchorPoint = Vector2.new(0.5, 1)
			queueBar.Position = UDim2.new(0, queueHome.cx, 1, -(queueHome.panelBottom + natural + MARGIN))
		else
			queueBar.AnchorPoint = Vector2.new(0, 1)
			queueBar.Position = UDim2.new(0, queueHome.x, 1, -queueHome.bottom)
		end
	end
	panelGroup:GetPropertyChangedSignal("AbsoluteSize"):Connect(placeQueue)
	local function applyLayout()
		-- The safe area we draw in; the camera's viewport until the gui has been measured.
		local cam = Workspace.CurrentCamera
		local screen = if gui.AbsoluteSize.X > 1 then gui.AbsoluteSize elseif cam then cam.ViewportSize else Vector2.new(1920, 1080)
		touch = UserInputService.PreferredInput == Enum.PreferredInput.Touch
		local g = Theme.scale(screen, touch)
		main.Scale.Scale = g
		main.Size = UDim2.fromScale(1 / g, 1 / g)
		local width, height = screen.X / g, screen.Y / g

		compact = width < GROUPS_W + DOCK_W + RIGHT_W + 6 * MARGIN
		local kg = if compact then 0.8 else 1 -- groups strip scale
		local groupsEnd = if spectator then 0 else MARGIN + GROUPS_W * kg
		-- The dock shrinks until it clears the groups strip (and, on desktop, the right-hand column).
		local rightRoom = if compact then 0 else RIGHT_W + 2 * MARGIN
		local k = if compact then math.clamp((width - groupsEnd - rightRoom - 2 * MARGIN) / DOCK_W, 0.55, 1) else 1
		local dockW = DOCK_W * k
		local cx = math.clamp(width / 2, groupsEnd + MARGIN + dockW / 2, math.max(groupsEnd + MARGIN + dockW / 2, width - rightRoom - dockW / 2))
		panelRest = k
		dock.Scale.Scale = k
		dock.Position = UDim2.new(0, cx, 1, -MARGIN)
		panelHome = UDim2.new(0, cx, 1, -(MARGIN + BOT_H * k) + 16)
		if panelKind then
			panelGroup.Position = panelHome
			panelGroup.Open.Scale = k
		end
		groupsBar.Scale.Scale = kg
		local columnH = 2 * MARGIN + BOT_H * kg -- groups strip and the gap above it
		local mapW = if compact then math.clamp(width * 0.34, 300, MAP_W) else MAP_W
		local mapH = mapHeight(mapW)
		minimap.Size = UDim2.fromOffset(mapW, mapH)
		minimap.AnchorPoint = if compact then Vector2.new(1, 0) else Vector2.new(1, 1)
		minimap.Position = if compact then UDim2.new(1, -MARGIN, 0, MARGIN) else UDim2.new(1, -MARGIN, 1, -MARGIN)
		local slide = chromeAway ~= possessing -- possession just began or ended: animate instead of snapping
		chromeAway = possessing
		local away = if possessing then RIGHT_W + 2 * MARGIN else 0 -- off the right edge, clear of the possession panel
		for _, panel in sidePanels do
			panel.AnchorPoint = if compact then Vector2.new(1, 0) else Vector2.new(1, 1)
			local home = if compact then UDim2.new(1, away - MARGIN, 0, 2 * MARGIN + mapH) else UDim2.new(1, away - MARGIN, 1, -(mapH + 2 * MARGIN))
			if slide then
				Fx.slide(panel, home)
			else
				panel.Position = home
			end
		end
		groupsBar.Visible = not spectator and not possessing
		selectionRoom = if compact then height - (3 * MARGIN + mapH) - (BOT_H * k + 2 * MARGIN) else math.huge
		local topScale = if compact then math.min(1, (width - mapW - 3 * MARGIN) / TOP_W) else 1
		topBar.Scale.Scale = topScale
		topBar.AnchorPoint = if compact then Vector2.zero else Vector2.new(0.5, 0)
		topBar.Position = if compact then UDim2.fromOffset(MARGIN, MARGIN) else UDim2.new(0.5, 0, 0, MARGIN)
		local under = 2 * MARGIN + TOP_H * topScale
		if heartBar then -- the Heart has its own row under the top bar
			heartBar.AnchorPoint = if compact then Vector2.zero else Vector2.new(0.5, 0)
			heartBar.Position = if compact then UDim2.fromOffset(MARGIN, under) else UDim2.new(0.5, 0, 0, under)
			under += HEART_H + 10
		end
		-- Defend is a round button in the middle with Retreat and Advance tucked behind it and extruding out; Select all
		-- stands just right of the bottom dock. (Sizes mirror tools/studio/bake_hud.)
		local midX = if compact then MARGIN + TOP_W * topScale / 2 else width / 2
		local DISC, WING_W, WING_H, TUCK = 92, 112, 80, 14
		local wingY = under + (DISC - WING_H) / 2
		local divider = dock:FindFirstChild("Divider")
		if divider then
			(divider :: GuiObject).Visible = false
		end
		for _, b in stanceRow do
			b.Parent = main
			b.Visible = not spectator and not possessing and (b == defendButton or b == selectArmyButton) -- the stance row is one disc now; the wheel (V / middle mouse) has the rest
		end
		for _, b in { defendButton, centerButton, advanceButton, retreatButton, fallBackButton, minersHomeButton } do
			b.AnchorPoint = Vector2.zero
		end
		for _, b in { centerButton, advanceButton, retreatButton, fallBackButton, minersHomeButton } do
			b.Size = UDim2.fromOffset(WING_W, WING_H) -- places baked with 100 px wings get the wider ones too
		end
		local minersCaption = minersHomeButton:FindFirstChild("Caption")
		if minersCaption and minersCaption:IsA("TextLabel") then
			minersCaption.Text = "MINERS" -- the two-word caption touched its neighbour (bake_hud says the same)
		end
		defendButton.Position = UDim2.fromOffset(midX - DISC / 2, under)
		retreatButton.Position = UDim2.fromOffset(midX - DISC / 2 - WING_W + TUCK, wingY)
		fallBackButton.Position = UDim2.fromOffset(midX - DISC / 2 - 2 * WING_W + 2 * TUCK, wingY)
		minersHomeButton.Position = UDim2.fromOffset(midX - DISC / 2 - 3 * WING_W + 3 * TUCK, wingY)
		centerButton.Position = UDim2.fromOffset(midX + DISC / 2 - TUCK, wingY)
		advanceButton.Position = UDim2.fromOffset(midX + DISC / 2 - TUCK + WING_W - TUCK, wingY)
		selectArmyButton.AnchorPoint = Vector2.new(0, 1)
		selectArmyButton.Position = UDim2.new(0, cx + 181 * k + MARGIN, 1, -(MARGIN + (BOT_H - 88) / 2 * k))
		under += DISC + 4
		hintRow.Position = UDim2.new(0.5, 0, 0, under)
		toastFrame.Position = UDim2.new(0.5, 0, 0, under + 44 + MARGIN)
		-- Above the left column: the "?" pill with the queue beside it, then the controls card.
		-- Keyboard help is pointless on touch.
		controlsButton.Visible = not touch and not spectator
		controlsCard.Visible = controlsOpen and not touch and not spectator
		controlsButton.Position = UDim2.new(0, MARGIN, 1, -(columnH + (QUEUE_H - PILL_H) / 2))
		queueHome = { x = if touch then MARGIN else 2 * MARGIN + PILL_W, bottom = columnH, cx = cx, panelBottom = MARGIN + BOT_H * k - 16 }
		placeQueue()
		controlsCard.Position = UDim2.new(0, MARGIN, 1, -(columnH + MARGIN + QUEUE_H))
		body.BuildTip.Text = if touch then "BUILD: open the Building tab" else `BUILD: {keyText("PanelBuilding")}`
		body.AttackTip.Text = `ATTACK-MOVE: {keyText("AttackMove")}, then click`
		for _, button in keyed do
			local tab = button:FindFirstChild("Key") :: GuiObject? -- buttons whose key was dropped carry no tab
			if tab then
				tab.Visible = not touch -- no keyboard on touch
			end
		end
		for _, slot in panelSlots do
			slot.Hotkey.Visible = not touch
		end
		refreshTeam()
	end

	-- Compact: a tall selection / info card shrinks when its content is taller than the gap between minimap and dock.
	for _, panel in sidePanels do
		panel:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
			local scale = panel:FindFirstChild("Scale")
			if not scale or not scale:IsA("UIScale") then
				return
			end
			local natural = panel.AbsoluteSize.Y / (main.Scale.Scale * scale.Scale)
			local fit = math.clamp(selectionRoom / math.max(natural, 1), 0.6, 1)
			if math.abs(fit - scale.Scale) > 0.01 then
				scale.Scale = fit
			end
		end)
	end

	---- Wiring ----

	local function toggleControls()
		autoCollapse = false -- the player has taken charge of it
		controlsOpen = not controlsOpen
		controlsCard.Visible = controlsOpen and not touch
		if controlsCard.Visible then
			Popups.opened(controlsPopup)
		end
	end

	controlsPopup = {
		isOpen = function()
			return controlsCard.Visible and not autoCollapse
		end,
		close = function()
			controlsOpen = false
			autoCollapse = false
			controlsCard.Visible = false
		end,
		inside = function()
			return { controlsCard :: GuiObject, controlsButton :: GuiObject }
		end,
	}
	Popups.register(controlsPopup)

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

	ctx = {
		gui = gui, main = main, templates = templates, player = player, teamId = teamId, team = team, enemy = enemy,
		units = folders.Unit, structures = folders.Structure,
		send = send, toast = toast, tip = tip, click = click, setIcon = setIcon, showCost = showCost, findEntity = findEntity,
		attr = attr, queue = queue, cancelTrain = cancelTrain, touch = function()
			return touch
		end,
	}
	info = Info.start(ctx)
	resource = Resource.start(ctx)
	yard = YardPanel.start(ctx)

	for key, stat in stats do
		tip(stat, function()
			if key ~= "Pop" then
				return Descriptions.Resources[key]
			end
			local fighters, miners = 0, 0 -- counted when the tip opens, not per frame
			for _, part in folders.Unit:GetChildren() do
				local def = Defs.Units[str(part, "TypeId")]
				if def and num(part, "Team") == teamId and part:GetAttribute("State") ~= "Dead" then
					if def.role == "Miner" then
						miners += 1
					else
						fighters += 1
					end
				end
			end
			local entry = table.clone(Descriptions.Resources.Pop)
			entry.text ..= `\nFighters {fighters} \u{B7} Miners {miners}`
			return entry
		end)
	end
	tip(topBar.Statues, function()
		return Descriptions.Keeps
	end)
	tip(heart, function()
		return Descriptions.Heart
	end)
	tip(map, function()
		return Descriptions.Minimap
	end)

	-- Key tabs show the keymap, so a rebinding in Config/Keys is one edit.
	for _, d in gui:GetDescendants() do
		local bind = d:GetAttribute("Bind")
		local tab = if typeof(bind) == "string" then d:FindFirstChild("Key") else nil
		if tab and tab:IsA("TextLabel") and typeof(bind) == "string" then
			if Keys.text(bind) then
				tab.Text = keyText(bind)
			else
				tab:Destroy() -- an older bake: this button lost its hotkey (Fall back, Miners home, Fighters, Disperse, Upgrade)
			end
		end
	end

	local refreshGroups: () -> () = function() end
	local refreshBillboard: () -> () = function() end
	local refreshEntityMenus: () -> () = function() end
	if spectator then
		local hidden: { GuiObject } = { dock, panelGroup, groupsBar, queueBar, selection, infoPanel, hintRow, toastFrame, topBar.IdleButton }
		for _, frame in hidden do
			frame.Visible = false
		end
	else
		for i = 1, 8 do
			local slot: Slot = as(panelCard.Slots:FindFirstChild("Slot" .. i) :: Instance)
			panelSlots[i] = slot
			click(slot, function()
				activate(i)
			end)
			tip(slot, function()
				return slotTip(i)
			end)
		end
		for i = 1, 6 do
			local slot: UpSlot = as(panelCard.Upgrades:FindFirstChild("Up" .. i) :: Instance)
			upSlots[i] = slot
			click(slot, function()
				Research.activate(ctx, upIds[i], upSlots[i])
			end)
			tip(slot, function()
				return Research.tip(ctx, upIds[i])
			end)
			click(slot.Cancel, function()
				Research.cancel(ctx, upIds[i])
			end)
			tip(slot.Cancel, function()
				return Descriptions.CancelRefund
			end)
		end
		for kind, tab in tabs do
			click(tab, function()
				togglePanel(kind)
			end)
			tip(tab, function()
				return { title = `{PANELS[kind].title} panel`, text = `Press {keyText(PANELS[kind].bind)} to open or close. Then press 1-8 or click a slot.\n{keyText("Cancel")}, right-click or a click outside closes it.` }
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
				click(slot.Cancel, function()
					cancelTrain(i)
				end)
				tip(slot, function()
					return Descriptions.Queue
				end)
				tip(slot.Cancel, function()
					return Descriptions.CancelRefund
				end)
			end
		end
		-- the Defend disc only shows the current stance (tooltip below); the wheel and F1-F4 give the orders
		for stance, button in stanceButtons do
			if button ~= defendButton then
				click(button, function()
					setStance(stance)
				end)
				tip(button, function()
					return Descriptions.Stances[stance]
				end)
			end
		end
		tip(defendButton, function()
			local cur = tostring(team:GetAttribute("Stance"))
			return { title = `Stance: {cur}`, text = `Hold {Keys.text("StanceWheel")} or the middle mouse button for the army wheel.\nF1-F4 set a stance directly.` }
		end)
		local groupButtons: { { key: string, button: KeyButton, who: string } } = {
			{ key = "FallBack", button = fallBackButton, who = "Army" }, { key = "MinersHome", button = minersHomeButton, who = "Miners" },
		}
		for _, g in groupButtons do
			click(g.button, function()
				send({ type = "FallBack", who = g.who })
			end)
			tip(g.button, function()
				return Descriptions.Groups[g.key]
			end)
		end
		for name, button in commandButtons do
			click(button, function()
				send({ type = name, unitIds = Selection.ids, structureId = if name == "Garrison" then team:GetAttribute("KeepId") else nil })
			end)
			tip(button, function()
				return Descriptions.Commands[name]
			end)
		end
		click(topBar.IdleButton, function()
			Selection.set(idleMiners())
		end)
		tip(topBar.IdleButton, function()
			return Descriptions.IdleMiners
		end)
		controlsCard.Note.Text = Descriptions.KeysNote
		task.delay(20, collapseControls)
		click(selectArmyButton, selectArmy)
		tip(selectArmyButton, function()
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
		refreshGroups = Groups.start(ctx)
		refreshBillboard = Billboard.start(ctx)
		refreshEntityMenus = EntityMenus.start(ctx)
		BarracksBoard.start(ctx) -- the Barracks queue: strip above QueueBar + the billboard over each Barracks
		StanceWheel.start(ctx, function() -- hold V / the middle button: the six army commands around the pointer
			return banner.Visible
		end)
	end
	Fx.wireAll(gui)

	applyLayout()
	refreshSelection()
	refreshMap()
	refreshView()
	refreshTop()

	team.AttributeChanged:Connect(refreshTeam)
	Selection.Changed:Connect(refreshSelection)
	BuildMode.Changed:Connect(refreshTeam)
	PowerMode.Changed:Connect(refreshTeam)
	InputContext.changed:Connect(refreshHint)
	-- The server's PossessedId on the team folder (as Controllers/Possession reads it) says when a unit is being driven.
	team:GetAttributeChangedSignal("PossessedId"):Connect(function()
		local on = not spectator and num(team, "PossessedId") > 0
		if on ~= possessing then
			possessing = on
			applyLayout()
		end
	end)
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
		if rmb and input.UserInputType == Enum.UserInputType.MouseMovement then
			rmb.moved += input.Delta.Magnitude -- the pointer is locked while the camera rotates: count deltas
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton2 then
			local r = rmb
			rmb = nil
			if r and r.open and os.clock() - r.time < RMB_TIME and r.moved < RMB_MOVE then
				setPanel(nil) -- a short still right click closes the open panel, on release (the input controller skips it as an order)
			elseif #Selection.ids > 0 then
				countOrder() -- a right click with a selection is, near enough, an order
			end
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

	-- Hotkeys, all from Config/Keys and only in the contexts it lists: Z / X / C open a panel, the digits
	-- are its slots, F1-F4 set the stance (never while possessing), Backspace cancels the last queued unit or
	-- build, / toggles the controls card, Q closes the panel. Never while typing. R / H / F / G /
	-- Ctrl+A / the groups belong to the input controller. The `processed` flag is ignored on
	-- purpose: other scripts in this place mark keys processed.
	UserInputService.InputBegan:Connect(function(input)
		if spectator or UserInputService:GetFocusedTextBox() or StanceWheel.busy() then -- the wheel owns Q / clicks while open
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseButton2 then
			rmb = { time = os.clock(), moved = 0, open = panelKind ~= nil }
			return
		elseif input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			if not possessing then -- a click is an attack while you drive a unit: the open buy panel stays
				Popups.clickAt(Vector2.new(input.Position.X, input.Position.Y)) -- a click outside closes what is open
			end
			return
		elseif input.UserInputType ~= Enum.UserInputType.Keyboard then
			return
		end
		local name = input.KeyCode.Name
		local real = InputContext.get()
		local context = if real == "possess" then (if panelKind then "panel" else "world") else real -- possessing: the buy panels still answer
		local function hit(bind: string): boolean
			local b = Keys.Bindings[bind]
			return name == b.key and table.find(b.contexts, context) ~= nil
		end
		if (context == "build" and hit("PanelBuilding")) or (context == "power" and hit("PanelSpell")) then
			BuildMode.set(nil) -- the key that opened it again backs out
			PowerMode.set(nil)
			return
		end
		for _, kind in PANEL_ORDER do
			if hit(PANELS[kind].bind) then
				togglePanel(kind)
				return
			end
		end
		if hit("Cancel") then
			if context == "panel" and real ~= "possess" then -- Q releases the unit while possessing
				setPanel(nil)
			end
		elseif hit("Help") then
			toggleControls()
		elseif hit("CancelLast") then
			cancelLast()
		elseif real ~= "possess" and (hit("Retreat") or hit("Defend") or hit("Center") or hit("Advance")) then -- RTS stances only
			for _, stance in { "Retreat", "Defend", "Center", "Advance" } do
				if hit(stance) then
					setStance(stance)
				end
			end
		elseif context == "panel" and DIGITS[input.KeyCode] then
			if UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) or UserInputService:IsKeyDown(Enum.KeyCode.RightShift) then
				local i = DIGITS[input.KeyCode]
				Research.activate(ctx, upIds[i], upSlots[i])
			else
				activate(DIGITS[input.KeyCode])
			end
		end
	end)

	onWinner(matchState:GetAttribute("Winner"))
	player:GetAttributeChangedSignal("FormationPerRow"):Connect(refreshHint)
	player:GetAttributeChangedSignal("FormationName"):Connect(refreshHint)
	matchState:GetAttributeChangedSignal("Winner"):Connect(function()
		onWinner(matchState:GetAttribute("Winner"))
	end)
	Net.Event.OnClientEvent:Connect(function(name: string, data: any)
		if typeof(data) ~= "table" then
			return
		elseif name == "MatchEnd" then
			onWinner(data.winner)
		elseif name == "Heart" then -- someone took, or lost, the centre
			if not spectator then
				local owner, previous = data.owner, data.previous
				if owner == teamId then
					toast(`You hold the Heart: {Descriptions.HeartBonus}`)
				elseif owner ~= 0 then
					toast("The enemy has taken the Heart", true)
				elseif previous == teamId then
					toast("You lost the Heart", true)
				elseif previous ~= 0 then
					toast("The enemy lost the Heart")
				end
			end
		elseif spectator or data.team ~= teamId then
			return
		elseif name == "Built" and Defs.Structures[data.typeId] then
			toast(`{Defs.Structures[data.typeId].name} complete`)
			if typeof(data.position) == "Vector3" then
				floatText(`{Defs.Structures[data.typeId].name} built`, C.Body, data.position)
			end
		elseif name == "Upgraded" and Defs.Structures[data.typeId] and typeof(data.position) == "Vector3" then
			floatText(`{Defs.Structures[data.typeId].name} rising`, C.Gold, data.position)
		elseif name == "Alert" then
			alert(data)
		elseif name == "KeepUpgrade" and data.done and Defs.KeepTiers[data.tier] then
			toast(`Your keep is now a {Defs.KeepTiers[data.tier].name}`)
		elseif (name == "Deposit" or name == "Bounty") and typeof(data.position) == "Vector3" then
			floatText(`+{math.round(data.amount)}`,if data.resType == "Mana" then C.Mana else C.Gold, data.position)
		end
	end)

	RunService.PreRender:Connect(function() -- four ray-plane hits: the camera box tracks the camera every frame
		refreshView()
		tickRadials()
		if tipOwner and not touch then
			placeTip() -- follows the pointer
		end
	end)

	local recharging: { [string]: boolean } = {} -- per power: on cooldown at the last check (the Spell tab pulses when one is ready)
	local beat = 0
	while true do -- minimap dots at 15 Hz (pooled markers); the live numbers and panels at 5 Hz
		task.wait(1 / 15)
		refreshMap()
		beat += 1
		if beat % 3 ~= 0 then
			continue
		end
		refreshSelection()
		refreshTop()
		refreshSlots()
		refreshGroups()
		refreshBillboard()
		refreshEntityMenus()
		refreshModeTip()
		for _, id in PowerDefs.Order do
			local cooling = powerStatus(id) > 0
			if recharging[id] and not cooling then
				Fx.pulse(tabs.Spell, 0.15)
			end
			recharging[id] = cooling
		end
		if #ops > 0 then
			refreshTeam() -- drop the optimistic queue changes the server has confirmed or ignored
		end
		sinceShine += 0.2
		if sinceShine >= SHINE_EVERY then
			sinceShine = 0
			if panelKind then
				for i, ok in affordable do
					if ok then
						task.delay((i - 1) * 0.12, Fx.shine, panelSlots[i])
					end
				end
			end
		end
		if tipOwner and not shown(tipOwner) then -- its control was hidden under the pointer
			hideTip()
		end
	end
end

return Hud
