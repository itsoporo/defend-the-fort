--!strict
-- Floating menus over world things other than a unit (the unit's own is UI/Billboard):
--   * a crystal you selected: a "Send miner" button (the nearest idle miner, else the nearest miner, mines it);
--   * one of your unfinished structures you selected: an "Assign builder" button (the nearest free miner builds it now);
--   * EVERY castle yard building (Forge, Fletcher, Armory, Mason's Yard, both teams) while in sight: a floating emblem of its
--     own with the name, the tier pips (0..3), a triangle pointing at the building and, on yours, a thin research bar. It
--     is identity only (never clickable); the upgrades are in UI/YardPanel. It scales with the camera distance.
-- Baked as Hud.Templates.CrystalBillboard / SiteBillboard / YardBillboard (tools/studio/bake_hud.luau).

local Selection = require(script.Parent.Parent.Selection)
local Orders = require(script.Parent.Parent.Input.Orders)
local Upgrades = require(game:GetService("ReplicatedStorage").Shared.Config.Upgrades)
local BillboardKit = require(script.Parent.BillboardKit)
local Fx = require(script.Parent.Fx)
local Research = require(script.Parent.Research)
local Theme = require(script.Parent.Theme)
local Ctx = require(script.Parent.Ctx)

type ButtonMenu = BillboardGui & { Root: CanvasGroup & { Pop: UIScale, Menu: Frame & { Button: ImageButton } } }
type Plate = BillboardGui & {
	Root: CanvasGroup & {
		Stage: Frame & {
			Zoom: UIScale,
			Card: Frame & {
				Head: Frame & { Badge: Frame, Title: Frame & { Shadow: TextLabel, Text: TextLabel }, Pips: Frame, Work: Frame & { Bar: ImageLabel & { Fill: ImageLabel } } },
				Tail: Frame & { Tip: Frame },
			},
		},
	},
}
type View = { part: BasePart, menu: BillboardKit.Menu, plate: Plate, ids: { string }, own: boolean }

local PIP_ON, PIP_OFF = Color3.fromRGB(255, 214, 110), Color3.fromRGB(58, 60, 70)
local REF_DIST, MIN_ZOOM, MAX_ZOOM = 62, 0.55, 1.1 -- full size at the camera's opening distance, shrinks when pulled back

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
		local ids = Upgrades.of(typeId)
		local tiers = 0
		for _, id in ids do
			tiers = math.max(tiers, #Upgrades.Defs[id].tiers)
		end
		for i, pip in card.Head.Pips:GetChildren() do
			if pip:IsA("GuiObject") then
				pip.Visible = (tonumber(pip.Name:match("%d+")) or i) <= tiers
			end
		end
		plate.StudsOffsetWorldSpace = Vector3.new(0, part.Size.Y / 2 + 1.5, 0)
		BillboardKit.open(menu, part)
		return { part = part, menu = menu, plate = plate, ids = ids, own = part:GetAttribute("Team") == ctx.teamId }
	end

	-- Per frame: hidden in the fog, tier pips, the research bar and the distance scale.
	local function updateView(view: View, cam: Camera?)
		local part, plate = view.part, view.plate
		local seen = part:GetAttribute("Fog") == nil and part:GetAttribute("Built") ~= false
		if plate.Enabled ~= seen then
			plate.Enabled = seen
		end
		if not seen then
			return
		end
		local head = plate.Root.Stage.Card.Head
		local level = (part:GetAttribute("Level") :: number?) or 0
		for _, pip in head.Pips:GetChildren() do
			if pip:IsA("Frame") then
				pip.BackgroundColor3 = if (tonumber(pip.Name:match("%d+")) or 0) <= level then PIP_ON else PIP_OFF
			end
		end
		local progress: number? = nil
		if view.own then
			for _, id in view.ids do
				if Research.busy(ctx, id) then
					progress = math.clamp(ctx.attr("UpgradeProgress_" .. id), 0, 1)
				end
			end
		end
		head.Work.Visible = progress ~= nil
		if progress then
			head.Work.Bar.Fill.Size = UDim2.fromScale(progress, 1)
		end
		if cam then
			local anchor = part.Position + Vector3.new(0, part.Size.Y / 2 + 1.5, 0)
			local zoom = math.clamp(REF_DIST / math.max((cam.CFrame.Position - anchor).Magnitude, 1), MIN_ZOOM, MAX_ZOOM)
			local stage = plate.Root.Stage
			if math.abs(stage.Zoom.Scale - zoom) > 0.004 then
				stage.Zoom.Scale = zoom
			end
		end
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
			updateView(view, cam)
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
