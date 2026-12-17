--!strict
-- Floating menus over world things other than a unit (the unit's own is UI/Billboard):
--   * a crystal you selected: a "Send miner" button (the nearest idle miner, else the nearest miner, mines it);
--   * one of your unfinished structures you selected: an "Assign builder" button (the nearest free miner builds it now);
-- Baked as Hud.Templates.CrystalBillboard / SiteBillboard (tools/studio/bake_hud.luau).

local Selection = require(script.Parent.Parent.Selection)
local Orders = require(script.Parent.Parent.Input.Orders)
local BillboardKit = require(script.Parent.BillboardKit)
local Fx = require(script.Parent.Fx)
local Theme = require(script.Parent.Theme)
local Ctx = require(script.Parent.Ctx)

type ButtonMenu = BillboardGui & { Root: CanvasGroup & { Pop: UIScale, Menu: Frame & { Button: ImageButton } } }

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
	end

	Selection.Changed:Connect(refresh)
	refresh()
	return refresh
end

return EntityMenus
