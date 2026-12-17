--!strict
-- Floating menus over world things other than a unit (the unit's own is UI/Billboard):
--   * a crystal you selected: a "Send miner" button (the nearest idle miner, else the nearest miner, mines it);
--   * one of your unfinished structures you selected: an "Assign builder" button (the nearest free miner builds it now);
--   * EVERY castle yard building (Forge, Fletcher, Armory, Mason's Yard, both teams): an always-visible name plate with
--     its picture, level pips (0..3) and, while your own is researching, a progress bar and the seconds left.
-- Baked as Hud.Templates.CrystalBillboard / SiteBillboard / YardBillboard (tools/studio/bake_hud.luau).

local Selection = require(script.Parent.Parent.Selection)
local Orders = require(script.Parent.Parent.Input.Orders)
local Upgrades = require(game:GetService("ReplicatedStorage").Shared.Config.Upgrades)
local BillboardKit = require(script.Parent.BillboardKit)
local Fx = require(script.Parent.Fx)
local Theme = require(script.Parent.Theme)
local Ctx = require(script.Parent.Ctx)

type ButtonMenu = BillboardGui & { Root: CanvasGroup & { Pop: UIScale, Menu: Frame & { Button: ImageButton } } }
type Plate = BillboardGui & {
	Root: CanvasGroup & {
		Card: Frame & {
			Head: Frame & { Icon: ImageLabel, Title: TextLabel },
			Pips: Frame,
			Work: Frame & { Label: TextLabel, Bar: ImageLabel & { Fill: ImageLabel } },
		},
	},
}

local PIP_ON, PIP_OFF = Color3.fromRGB(255, 214, 110), Color3.fromRGB(58, 60, 70)
local ROMAN = { "I", "II", "III", "IV", "V" }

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

	---- Name plates over the yard buildings ----

	local plates: { [BasePart]: Plate } = {}

	local function plateFor(part: BasePart): Plate
		local plate = plates[part]
		if not plate then
			local made: Plate = ctx.templates.YardBillboard:Clone()
			plate = made
			plate.Parent = ctx.player:WaitForChild("PlayerGui")
			plate.StudsOffsetWorldSpace = Vector3.new(0, part.Size.Y / 2 + 1.5, 0)
			plate.Adornee = part
			plate.Enabled = true
			local typeId = tostring(part:GetAttribute("TypeId"))
			local head = plate.Root.Card.Head
			ctx.setIcon(head.Icon, "icon_structure_" .. typeId)
			head.Title.Position = UDim2.fromOffset(if head.Icon.Visible then 34 else 0, 0)
			head.Title.Size = UDim2.new(1, -head.Title.Position.X.Offset, 1, 0)
			head.Title.Text = string.upper(Upgrades.Buildings[typeId].name)
			head.Title.TextColor3 = Theme.Color.Team[(part:GetAttribute("Team") :: number?) or 0] or Theme.Color.Body
			local tiers = 0
			for _, id in Upgrades.of(typeId) do
				tiers = math.max(tiers, #Upgrades.Defs[id].tiers)
			end
			for i, pip in plate.Root.Card.Pips:GetChildren() do
				if pip:IsA("GuiObject") then
					pip.Visible = (tonumber(pip.Name:match("%d+")) or i) <= tiers
				end
			end
			plates[part] = plate
		end
		return plate
	end

	local function refreshYards()
		for _, child in ctx.structures:GetChildren() do
			if not (child:IsA("BasePart") and Upgrades.Buildings[tostring(child:GetAttribute("TypeId"))]) then
				continue
			end
			local part: BasePart = child
			local card = plateFor(part).Root.Card
			local level = (part:GetAttribute("Level") :: number?) or 0
			for _, pip in card.Pips:GetChildren() do
				if pip:IsA("Frame") then
					pip.BackgroundColor3 = if (tonumber(pip.Name:match("%d+")) or 0) <= level then PIP_ON else PIP_OFF
				end
			end
			local id = part:GetAttribute("Researching")
			local def = if type(id) == "string" and id ~= "" then Upgrades.Defs[id] else nil
			local own = part:GetAttribute("Team") == ctx.teamId
			local progress = if def and own then ctx.attr("UpgradeProgress_" .. def.id) else 0
			card.Work.Visible = def ~= nil
			card.Work.Bar.Visible = own
			if def and own and progress > 0 then
				local tier = ctx.attr("Upgrade_" .. def.id) + 1
				local t = def.tiers[tier]
				Fx.play(card.Work.Bar.Fill, TweenInfo.new(0.2, Enum.EasingStyle.Linear), { Size = UDim2.fromScale(math.clamp(progress, 0, 1), 1) })
				card.Work.Label.Text = `{def.name} {ROMAN[tier] or tier}  \u{B7}  {math.ceil((1 - math.clamp(progress, 0, 1)) * (if t then t.time else 0))} s`
			elseif def then
				card.Work.Label.Text = if own then `{def.name}...` else "Researching..."
			end
		end
		for part, plate in plates do -- a destroyed building takes its plate down
			if not part.Parent then
				plates[part] = nil
				plate:Destroy()
			end
		end
	end

	local function refresh()
		local resource = selected("Resource", function()
			return true
		end)
		if resource then
			BillboardKit.open(crystal, resource)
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
