--!strict
-- The Barracks' training queue on screen. Data: MatchState.TeamN attributes BarracksId, BarracksQueueCount,
-- BarracksQueueType, BarracksQueueProgress 0..1 and BarracksQueue (comma list of TypeIds), see docs/CONTRACTS.md.
--   * BarracksBillboard (baked, Hud.Templates; tools/studio/bake_hud.luau): one clone floating over each finished
--     Barracks, driven through UI/BillboardKit like the crystal / unit menus.
--       own Barracks:   compact (slots only, wipe + seconds on the first) while its queue is not empty; the full card
--                       (header, count, x per slot, "Set rally" + rally hint) when it is selected, hovered or the
--                       pointer is on the card
--       enemy Barracks: only when selected / hovered, header + queue count, no buttons
--   * HUD strip BarracksQueueBar: the same queue as a second row above the keep's QueueBar.
-- "Set rally" arms Orders.rallyArmed; the input controller sends SetRally for the next ground click. Q (Popups) and
-- selecting something else disarm it.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Selection = require(script.Parent.Parent.Selection)
local Orders = require(script.Parent.Parent.Input.Orders)
local Highlights = require(script.Parent.Parent.Render.Highlights)
local BillboardKit = require(script.Parent.BillboardKit)
local Popups = require(script.Parent.Popups)
local Defs = require(script.Parent.Defs)
local Descriptions = require(script.Parent.Descriptions)
local Radial = require(script.Parent.Radial)
local Theme = require(script.Parent.Theme)
local Fx = require(script.Parent.Fx)
local Ctx = require(script.Parent.Ctx)
local Game = require(ReplicatedStorage.Shared.Config.Game)

type Slot = ImageButton & { Icon: ImageLabel, NameLabel: TextLabel, Grey: Frame, Cooldown: Radial.Wipe, Seconds: TextLabel, Cancel: GuiObject }
type Board = BillboardGui & {
	Root: CanvasGroup & {
		Card: Frame & {
			Head: Frame & { Icon: ImageLabel, Title: TextLabel, Count: TextLabel },
			Slots: Frame,
			Foot: Frame & { RallyButton: ImageButton, Hint: TextLabel },
		},
	},
}
type View = {
	part: BasePart,
	menu: BillboardKit.Menu,
	board: Board,
	slots: { Slot },
	own: boolean,
	sig: string, -- what the structure of the card was last built for (queue, mode)
	hoverAt: number, -- last os.clock() the pointer was on the building
	armed: boolean,
}

-- Mirrors bake_hud.luau barracksBillboard: slot / gap / card padding, and the full card's width.
local SLOT, GAP, PAD, FULL_W = 46, 5, 8, 284
local HOVER_GRACE = 0.4 -- s the card stays after the pointer leaves the building (time to reach the card)

local BarracksBoard = {}

local function readQueue(folder: Instance): { string }
	local text = folder:GetAttribute("BarracksQueue")
	return if type(text) == "string" and text ~= "" then string.split(text, ",") else {}
end

local function progressOf(folder: Instance): number
	local p = folder:GetAttribute("BarracksQueueProgress")
	return if type(p) == "number" then math.clamp(p, 0, 1) else 0
end

-- Wipe + seconds on the first queue slot (the unit in training); every other slot waits greyed.
local function runFirst(slot: Slot, typeId: string, progress: number)
	local remaining = 1 - progress
	slot.Cooldown.Visible, slot.Seconds.Visible = true, true
	Radial.set(slot.Cooldown, remaining)
	local text = tostring(math.ceil(remaining * (Defs.Units[typeId].trainTime or 0)))
	if slot.Seconds.Text ~= text then
		slot.Seconds.Text = text
	end
end

function BarracksBoard.start(ctx: Ctx.Ctx): () -> ()
	local player = ctx.player
	local views: { [BasePart]: View } = {}
	local rallyPopup: Popups.Popup = { -- not registered: Q closes it (Popups.closeTop), a click elsewhere places the rally instead
		isOpen = function()
			return Orders.rallyArmed
		end,
		close = function()
			Orders.armRally(false)
		end,
		inside = function()
			return {}
		end,
	}

	local function cancel(index: number)
		local id = readQueue(ctx.team)[index]
		if id then
			ctx.send({ type = "CancelTrain", index = index, barracks = true })
			ctx.toast(`{Defs.Units[id].name} cancelled \u{B7} refunded`)
		end
	end

	---- The billboard over a Barracks ----

	local function newView(part: BasePart): View
		local menu = BillboardKit.new(player, ctx.templates.BarracksBillboard, "BarracksBillboard")
		local board: Board = menu.gui :: any
		local card = board.Root.Card
		BillboardKit.watch(menu, card)
		board.StudsOffsetWorldSpace = Vector3.new(0, part.Size.Y / 2 + 1.5, 0)
		local own = part:GetAttribute("Team") == ctx.teamId
		local view: View = { part = part, menu = menu, board = board, slots = {}, own = own, sig = "", hoverAt = -1, armed = false }
		ctx.setIcon(card.Head.Icon, "icon_structure_Barracks")
		card.Head.Icon.Visible = card.Head.Icon.Image ~= ""
		local x = if card.Head.Icon.Visible then 34 else 0
		card.Head.Title.Position, card.Head.Title.Size = UDim2.fromOffset(x, 0), UDim2.new(1, -x - 60, 1, 0)
		for i = 1, Game.MaxQueue do
			local slot = card.Slots:FindFirstChild("Slot" .. i) :: Slot?
			if slot then
				view.slots[i] = slot
				for _, button in { slot :: GuiButton, slot.Cancel :: any } do
					button.Activated:Connect(function()
						cancel(i)
					end)
				end
				Fx.wire(slot)
				slot.Seconds.Text = ""
			end
		end
		card.Foot.RallyButton.Activated:Connect(function()
			local on = not Orders.rallyArmed
			Orders.armRally(on)
			if on then
				Popups.opened(rallyPopup)
				ctx.toast("Click the ground to set the rally point (right click or Q cancels)")
			end
		end)
		Fx.wire(card.Foot.RallyButton)
		return view
	end

	local function updateView(view: View, now: number)
		local part, card = view.part, view.board.Root.Card
		local folder = if view.own then ctx.team else ctx.enemy
		local queue = readQueue(folder)
		local count = if view.own then #queue else (folder:GetAttribute("BarracksQueueCount") :: number?) or #queue
		local selected = #Selection.ids == 1 and Selection.ids[1] == part:GetAttribute("EntityId")
		if Highlights.hovering() == part then
			view.hoverAt = now
		end
		local full = selected or view.menu.hovering > 0 or now - view.hoverAt < HOVER_GRACE
		if not (full or (view.own and count > 0)) then
			BillboardKit.close(view.menu)
			view.sig = ""
			return
		end
		BillboardKit.open(view.menu, part)
		local armed = view.own and Orders.rallyArmed
		local sig = `{view.own}{full}{table.concat(queue, ",")}`
		if sig ~= view.sig then
			view.sig = sig
			card.Head.Visible = full
			card.Foot.Visible = full and view.own
			card.Slots.Visible = view.own and #queue > 0
			card.Head.Count.Text = if view.own then `{#queue}/{#view.slots}` else `x{count}`
			for i, slot in view.slots do
				local id = queue[i]
				slot.Visible = view.own and id ~= nil
				slot.Interactable = full
				slot.Cancel.Visible = full
				if id then
					slot.NameLabel.Visible = not ctx.setIcon(slot.Icon, "icon_unit_" .. id)
					slot.NameLabel.Text = string.upper(string.sub(Defs.Units[id].name, 1, 2))
				end
				slot.Grey.Visible = i > 1
				if i > 1 then
					slot.Cooldown.Visible, slot.Seconds.Visible = false, false
				end
			end
			local slotsW = math.max(#queue, 1) * SLOT + (math.max(#queue, 1) - 1) * GAP
			card.Size = UDim2.fromOffset(if full then FULL_W else slotsW + 2 * PAD, 0)
		end
		if view.own then
			local first = queue[1]
			if first then
				runFirst(view.slots[1], first, progressOf(folder))
			end
			if full then
				local rally = part:GetAttribute("Rally")
				local text = "Rally point not set"
				if armed then
					text = "Click the ground \u{B7} Q cancels"
				elseif typeof(rally) == "Vector3" then
					local ahead = (rally.X - part.Position.X) * (if ctx.teamId == 1 then 1 else -1)
					text = `Rally {math.round(math.abs(ahead))} studs {if ahead >= 0 then "ahead" else "behind"}`
				end
				if card.Foot.Hint.Text ~= text then
					card.Foot.Hint.Text = text
				end
				Theme.setState(card.Foot.RallyButton, if armed then "Active" else "Normal")
			end
		end
	end

	---- The HUD strip ----

	local strip: ImageLabel = ctx.main.BarracksQueueBar
	local keepStrip: ImageLabel = ctx.main.QueueBar
	local stripSlots: { Slot } = {}
	local stripSig = ""
	for i = 1, Game.MaxQueue do
		local slot = strip:FindFirstChild("Slot" .. i) :: Slot?
		if slot then
			stripSlots[i] = slot
			ctx.click(slot, function()
				cancel(i)
			end)
			ctx.tip(slot, function()
				return Descriptions.BarracksQueue
			end)
		end
	end
	-- Sits where the keep strip does (same anchor: at home or on top of the open panel), or one row above it while that one shows.
	local function placeStrip()
		strip.AnchorPoint = keepStrip.AnchorPoint
		strip.Position = keepStrip.Position - (if keepStrip.Visible then UDim2.fromOffset(0, keepStrip.Size.Y.Offset + 8) else UDim2.new())
	end
	keepStrip:GetPropertyChangedSignal("Position"):Connect(placeStrip)
	keepStrip:GetPropertyChangedSignal("Visible"):Connect(placeStrip)
	keepStrip:GetPropertyChangedSignal("AnchorPoint"):Connect(placeStrip)

	local function updateStrip()
		local queue = if (ctx.team:GetAttribute("BarracksId") :: number?) ~= 0 then readQueue(ctx.team) else {}
		strip.Visible = #queue > 0
		local sig = table.concat(queue, ",")
		if sig ~= stripSig then
			stripSig = sig
			placeStrip()
			for i, slot in stripSlots do
				local id = queue[i]
				slot.Visible = id ~= nil
				if id then
					slot.NameLabel.Visible = not ctx.setIcon(slot.Icon, "icon_unit_" .. id)
					slot.NameLabel.Text = string.upper(string.sub(Defs.Units[id].name, 1, 2))
				end
				slot.Grey.Visible = i > 1
				if i > 1 then
					slot.Cooldown.Visible, slot.Seconds.Visible = false, false
				end
			end
		end
		if queue[1] then
			runFirst(stripSlots[1], queue[1], progressOf(ctx.team))
		end
	end

	---- Driver ----

	Selection.Changed:Connect(function()
		local only = if #Selection.ids == 1 then ctx.findEntity(Selection.ids[1]) else nil
		if Orders.rallyArmed and not (only and only:GetAttribute("TypeId") == "Barracks") then
			Orders.armRally(false)
		end
	end)

	local lastScan = 0
	local function step()
		local now = os.clock()
		if now - lastScan > 0.25 then -- new Barracks parts, gone ones
			lastScan = now
			for _, child in ctx.structures:GetChildren() do
				if child:IsA("BasePart") and child:GetAttribute("TypeId") == "Barracks" and child:GetAttribute("Built") ~= false and not views[child] then
					views[child] = newView(child)
				end
			end
			for part, view in views do
				if not part.Parent then
					views[part] = nil
					BillboardKit.close(view.menu)
					view.board:Destroy()
				end
			end
		end
		for _, view in views do
			updateView(view, now)
		end
		updateStrip()
	end
	RunService.Heartbeat:Connect(step)
	return step
end

return BarracksBoard
