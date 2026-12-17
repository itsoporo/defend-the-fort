--!strict
-- Floating menus over world things other than a unit (the unit's own is UI/Billboard):
--   * a crystal you selected: a "Send miner" button (the nearest idle miner, else the nearest miner, mines it);
--   * one of your unfinished structures you selected: an "Assign builder" button (the nearest free miner builds it now);
--   * EVERY castle yard building (Forge, Fletcher, Armory, Mason's Yard, both teams): a floating emblem of its own (shape,
--     accent colour, logo: anvil + flame / bow + arrow / helm on a shield / trowel on a wall) with the name, the tier pips
--     (0..3), a triangle pointing at the building and, while researching, a progress bar. Your own, while SELECTED, grows
--     the upgrade list above the emblem (what the old bottom-right YardPanel showed: UI/Research is the shared logic).
--     The billboard scales with the camera distance and is nudged to stay inside the screen.
-- Baked as Hud.Templates.CrystalBillboard / SiteBillboard / YardBillboard (tools/studio/bake_hud.luau).

local Selection = require(script.Parent.Parent.Selection)
local Orders = require(script.Parent.Parent.Input.Orders)
local Upgrades = require(game:GetService("ReplicatedStorage").Shared.Config.Upgrades)
local BillboardKit = require(script.Parent.BillboardKit)
local Fx = require(script.Parent.Fx)
local Radial = require(script.Parent.Radial)
local Research = require(script.Parent.Research)
local Theme = require(script.Parent.Theme)
local Ctx = require(script.Parent.Ctx)

type ButtonMenu = BillboardGui & { Root: CanvasGroup & { Pop: UIScale, Menu: Frame & { Button: ImageButton } } }
type Row = ImageButton & {
	Badge: CanvasGroup & { Cooldown: Radial.Wipe, Level: TextLabel, Seconds: TextLabel },
	NameLabel: TextLabel,
	Effect: TextLabel,
	Cost: any,
	Progress: ImageLabel & { Fill: ImageLabel },
	Lock: Frame & { Reason: TextLabel },
	QueueTag: TextLabel,
}
type Plate = BillboardGui & {
	Root: CanvasGroup & {
		Stage: Frame & {
			Zoom: UIScale,
			Card: Frame & {
				Panel: Frame & { Rim: UIStroke, Hint: TextLabel },
				Head: Frame & {
					Badge: Frame & { Hit: TextButton },
					Title: Frame & { Shadow: TextLabel, Text: TextLabel },
					Pips: Frame,
					Work: Frame & { Label: TextLabel, Bar: ImageLabel & { Fill: ImageLabel } },
				},
				Tail: Frame & { Tip: Frame },
			},
		},
	},
}
type View = { part: BasePart, menu: BillboardKit.Menu, plate: Plate, rows: { Row }, ids: { string }, own: boolean, sig: string, rowsAt: number }

local PIP_ON, PIP_OFF = Color3.fromRGB(255, 214, 110), Color3.fromRGB(58, 60, 70)
local ROMAN = { "I", "II", "III", "IV", "V" }
-- Sizes mirrored from bake_hud.luau yardBillboard (emblem 84 + name 24 + pips 14 + list gaps = head; panel / row widths).
local HEAD_W, HEAD_H, TAIL_H, WORK_H = 210, 124, 14, 39
local PANEL_W, ROW_H, HINT_H = 348, 64, 22
local REF_DIST, MIN_ZOOM, MAX_ZOOM = 62, 0.55, 1.1 -- full size at the camera's opening distance, shrinks when pulled back
local EDGE, TOP_INSET, BOTTOM_INSET = 8, 84, 110 -- px kept free: sides, under the top bar, above the dock

local EntityMenus = {}

function EntityMenus.start(ctx: Ctx.Ctx): () -> ()
	local crystal = BillboardKit.new(ctx.player, ctx.templates.CrystalBillboard, "CrystalBillboard")
	local site = BillboardKit.new(ctx.player, ctx.templates.SiteBillboard, "SiteBillboard")
	local crystalButton = (crystal.gui :: ButtonMenu).Root.Menu.Button
	local siteButton = (site.gui :: ButtonMenu).Root.Menu.Button
	BillboardKit.watch(crystal, (crystal.gui :: ButtonMenu).Root.Menu)
	BillboardKit.watch(site, (site.gui :: ButtonMenu).Root.Menu)

	-- The one selected entity of `kind` for which `ok` holds.
	local function selected(kind: string, ok: (BasePart) -> boolean): BasePart?
		local part = if #Selection.ids == 1 then ctx.findEntity(Selection.ids[1]) else nil
		return if part and part:GetAttribute("Kind") == kind and ok(part) then part else nil
	end

	local function act(button: ImageButton, menu: BillboardKit.Menu, action: (BasePart) -> boolean)
		button.Activated:Connect(function()
			local part = menu.shown
			if part and part:IsA("BasePart") then
				if action(part) then
					Fx.flash(button)
				else
					ctx.toast("You have no miner to send", true)
					Fx.shake(button)
				end
			end
		end)
		Fx.wire(button)
	end
	act(crystalButton, crystal, Orders.sendMiner)
	act(siteButton, site, Orders.assignBuilder)

		---- Emblems over the yard buildings ----

	local views: { [BasePart]: View } = {}

	local function newView(part: BasePart): View
		local typeId = tostring(part:GetAttribute("TypeId"))
		local menu = BillboardKit.new(ctx.player, ctx.templates.YardBillboard, "YardBillboard")
		local plate: Plate = menu.gui :: any
		local card = plate.Root.Stage.Card
		local own = part:GetAttribute("Team") == ctx.teamId
		local ids = Upgrades.of(typeId)
		local accent = Theme.Color.Title
		for _, emblem in card.Head.Badge:GetChildren() do -- keep this building's emblem, drop the other three
			if emblem.Name == "Emblem_" .. typeId then
				local a = emblem:GetAttribute("Accent")
				accent = if typeof(a) == "Color3" then a else accent
			elseif string.sub(emblem.Name, 1, 7) == "Emblem_" then
				emblem:Destroy()
			end
		end
		local title = card.Head.Title
		title.Text.Text = string.upper(Upgrades.Buildings[typeId].name)
		title.Shadow.Text = title.Text.Text
		title.Text.TextColor3 = accent
		card.Tail.Tip.BackgroundColor3 = Theme.Color.Team[(part:GetAttribute("Team") :: number?) or 0] or Theme.Color.Body
		card.Panel.Rim.Color = accent
		local tiers = 0
		for _, id in ids do
			tiers = math.max(tiers, #Upgrades.Defs[id].tiers)
		end
		for i, pip in card.Head.Pips:GetChildren() do
			if pip:IsA("GuiObject") then
				pip.Visible = (tonumber(pip.Name:match("%d+")) or i) <= tiers
			end
		end
		local rows: { Row } = {}
		for i = 1, 6 do
			local row = card.Panel:FindFirstChild("Row" .. i) :: Row?
			if row and ids[i] then
				rows[i] = row
				row.Activated:Connect(function()
					if own then
						Research.activate(ctx, ids[i], row)
					end
				end)
				Fx.wire(row)
			elseif row then
				row:Destroy()
			end
		end
		card.Head.Badge.Hit.Activated:Connect(function()
			local id = part:GetAttribute("EntityId")
			if type(id) == "number" then
				Selection.set({ id })
			end
		end)
		BillboardKit.watch(menu, card.Panel)
		BillboardKit.watch(menu, card.Head.Badge.Hit)
		plate.StudsOffsetWorldSpace = Vector3.new(0, part.Size.Y / 2 + 1.5, 0)
		BillboardKit.open(menu, part)
		return { part = part, menu = menu, plate = plate, rows = rows, ids = ids, own = own, sig = "", rowsAt = 0 }
	end

	-- Level, next effect, price, padlock and state of every row.
	local function refreshRows(view: View)
		for i, row in view.rows do
			local id = view.ids[i]
			local def = Upgrades.Defs[id]
			local nextTier, lock, why = Research.state(ctx, id)
			local t = if nextTier then def.tiers[nextTier] else nil
			local busy, waiting = Research.busy(ctx, id), ctx.attr("UpgradeQueued_" .. id)
			row.NameLabel.Text = def.name
			row.Badge.Level.Text = `{ctx.attr("Upgrade_" .. id)}/{#def.tiers}`
			row.Effect.Text = if waiting > 0 and not busy then "Waiting for the building  \u{B7}  click to cancel"
				elseif nextTier then `{ROMAN[nextTier] or nextTier}: {Upgrades.tierText(def, nextTier)}`
				else "Fully upgraded"
			row.QueueTag.Visible = waiting > 0
			row.QueueTag.Text = if waiting > 1 then `QUEUED x{waiting}` else "QUEUED"
			row.Cost.Visible = t ~= nil and not busy and waiting == 0
			if t then
				ctx.showCost(row.Cost, t.gold, t.mana)
			end
			row.Lock.Visible = lock ~= nil
			if lock then
				row.Lock.Reason.Text = lock
			end
			row.Badge.Cooldown.Visible, row.Badge.Seconds.Visible, row.Progress.Visible = busy, busy, busy
			Theme.setState(row, if busy then "Active" elseif waiting > 0 or why then "Disabled" else "Normal")
		end
	end

	-- Everything per frame: tier pips, the research readout, the collapsed / expanded layout, distance scale and screen clamp.
	local function updateView(view: View, now: number, cam: Camera?)
		local part, plate = view.part, view.plate
		local card = plate.Root.Stage.Card
		local expanded = view.own and #Selection.ids == 1 and Selection.ids[1] == part:GetAttribute("EntityId")
		local level = (part:GetAttribute("Level") :: number?) or 0
		for _, pip in card.Head.Pips:GetChildren() do
			if pip:IsA("Frame") then
				pip.BackgroundColor3 = if (tonumber(pip.Name:match("%d+")) or 0) <= level then PIP_ON else PIP_OFF
			end
		end

		local busyId: string? = nil
		local queuedN = 0
		for _, id in view.ids do
			queuedN += ctx.attr("UpgradeQueued_" .. id)
		end
		for i, row in view.rows do
			local id = view.ids[i]
			if Research.busy(ctx, id) and view.own then
				busyId = id
				local def = Upgrades.Defs[id]
				local progress = math.clamp(ctx.attr("UpgradeProgress_" .. id), 0, 1)
				local t = def.tiers[ctx.attr("Upgrade_" .. id) + 1]
				local seconds = math.ceil((1 - progress) * (if t then t.time else 0))
				if expanded then
					Radial.set(row.Badge.Cooldown, 1 - progress)
					row.Badge.Seconds.Text = tostring(seconds)
					row.Progress.Fill.Size = UDim2.fromScale(progress, 1)
				else
					card.Head.Work.Bar.Fill.Size = UDim2.fromScale(progress, 1)
					card.Head.Work.Label.Text = `{def.name} {ROMAN[ctx.attr("Upgrade_" .. id) + 1] or ""}  \u{B7}  {seconds} s{if queuedN > 0 then `  \u{B7}  +{queuedN}` else ""}`
				end
			end
		end
		local enemyBusy = not view.own and (part:GetAttribute("Researching") or "") ~= ""
		local working = not expanded and (busyId ~= nil or enemyBusy)
		if expanded and now - view.rowsAt > 0.1 then
			view.rowsAt = now
			refreshRows(view)
		end
		if enemyBusy and working then
			card.Head.Work.Label.Text = "Researching..."
		end
		card.Head.Work.Bar.Visible = view.own

		-- Layout: the same constants as bake_hud.luau yardBillboard (mirrored in the sizes below).
		local sig = `{expanded}{working}`
		local w = if expanded then PANEL_W else HEAD_W
		local h = HEAD_H + 2 + TAIL_H + (if working then WORK_H else 0)
		if expanded then
			h += 2 + 16 + #view.rows * (ROW_H + 6) + HINT_H
		end
		if sig ~= view.sig then
			view.sig = sig
			if expanded then
				view.rowsAt = 0
			end
			card.Panel.Visible = expanded
			card.Head.Work.Visible = working
			plate.Size = UDim2.fromOffset(math.ceil(w * MAX_ZOOM) + 24, math.ceil(h * MAX_ZOOM) + 16)
		end

		if not cam then
			return
		end
		local anchor = part.Position + Vector3.new(0, part.Size.Y / 2 + 1.5, 0)
		local p = cam:WorldToViewportPoint(anchor)
		local zoom = math.clamp(REF_DIST / math.max((cam.CFrame.Position - anchor).Magnitude, 1), if expanded then 0.85 else MIN_ZOOM, MAX_ZOOM)
		local stage = plate.Root.Stage
		if math.abs(stage.Zoom.Scale - zoom) > 0.004 then
			stage.Zoom.Scale = zoom
		end
		-- keep the whole thing inside the screen: nudge the billboard in camera space (StudsOffset) by the pixels it overhangs
		local view2 = cam.ViewportSize
		local left, right = p.X - w / 2 * zoom, p.X + w / 2 * zoom
		local top = p.Y - (h + 4) * zoom
		local dx, dy = 0, 0
		if left < EDGE then
			dx = EDGE - left
		elseif right > view2.X - EDGE then
			dx = view2.X - EDGE - right
		end
		if top < TOP_INSET then
			dy = TOP_INSET - top
		elseif p.Y > view2.Y - BOTTOM_INSET then
			dy = view2.Y - BOTTOM_INSET - p.Y
		end
		local studsPerPixel = 2 * math.max(p.Z, 0.1) * math.tan(math.rad(cam.FieldOfView) / 2) / view2.Y
		plate.StudsOffset = Vector3.new(dx * studsPerPixel, -dy * studsPerPixel, 0)
	end

	local lastScan = 0
	local function refreshYards()
		local now = os.clock()
		if now - lastScan > 0.25 then -- new yard buildings, gone ones
			lastScan = now
			for _, child in ctx.structures:GetChildren() do
				if child:IsA("BasePart") and Upgrades.Buildings[tostring(child:GetAttribute("TypeId"))] and not views[child] then
					views[child] = newView(child)
				end
			end
			for part, view in views do
				if not part.Parent then
					views[part] = nil
					BillboardKit.close(view.menu)
					view.plate:Destroy()
				end
			end
		end
		local cam = workspace.CurrentCamera
		for _, view in views do
			updateView(view, now, cam)
		end
	end

	local function refresh()
		local resource = selected("Resource", function()
			return true
		end)
		if resource then
			BillboardKit.open(crystal, resource)
			local amount = (crystal.gui :: any).Root.Menu:FindFirstChild("Amount")
			if amount then -- what is left in it, over the button
				local mana = resource:GetAttribute("TypeId") == "Mana"
				amount.Text = `{math.floor((resource:GetAttribute("Amount") :: number?) or 0)} {if mana then "mana" else "gold"} left`
				amount.TextColor3 = if mana then Theme.Color.Mana else Theme.Color.Gold
			end
		else
			BillboardKit.close(crystal)
		end
		local plot = selected("Structure", function(part)
			return part:GetAttribute("Team") == ctx.teamId and part:GetAttribute("Built") == false
		end)
		if plot then
			BillboardKit.open(site, plot)
		else
			BillboardKit.close(site)
		end
		refreshYards()
	end

	Selection.Changed:Connect(refresh)
	refresh()
	return refresh
end

return EntityMenus
