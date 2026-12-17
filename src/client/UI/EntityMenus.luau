--!strict
-- Floating menus over world things other than a unit (the unit's own is UI/Billboard):
--   * a crystal you selected: a "Send miner" button (the nearest idle miner, else the nearest miner, mines it);
--   * one of your unfinished structures you selected: an "Assign builder" button (the nearest free miner builds it now);
--   * every castle yard building of yours that is researching: a progress bar and the seconds left, floating above it.
-- Baked as Hud.Templates.CrystalBillboard / SiteBillboard / ResearchBillboard (tools/studio/bake_hud.luau).

local Selection = require(script.Parent.Parent.Selection)
local Orders = require(script.Parent.Parent.Input.Orders)
local Upgrades = require(game:GetService("ReplicatedStorage").Shared.Config.Upgrades)
local BillboardKit = require(script.Parent.BillboardKit)
local Fx = require(script.Parent.Fx)
local Ctx = require(script.Parent.Ctx)

type ButtonMenu = BillboardGui & { Root: CanvasGroup & { Pop: UIScale, Menu: Frame & { Button: ImageButton } } }
type Research = BillboardGui & { Root: CanvasGroup & { Label: TextLabel, Bar: ImageLabel & { Fill: ImageLabel } } }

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

	---- Research bars over working yard buildings ----

	local bars: { [BasePart]: Research } = {}
	local spare: { Research } = {}

	local function barFor(part: BasePart): Research
		local bar = bars[part]
		if not bar then
			local made: Research = table.remove(spare) or ctx.templates.ResearchBillboard:Clone()
			bar = made
			bar.Parent = ctx.player:WaitForChild("PlayerGui")
			bar.StudsOffsetWorldSpace = Vector3.new(0, part.Size.Y / 2 + 1.5, 0)
			bar.Adornee = part
			bars[part] = bar
		end
		return bar
	end

	local function refreshResearch()
		for _, child in ctx.structures:GetChildren() do
			if not child:IsA("BasePart") then
				continue
			end
			local part: BasePart = child
			local id = if part:GetAttribute("Team") == ctx.teamId then part:GetAttribute("Researching") else nil
			local def = if type(id) == "string" and id ~= "" then Upgrades.Defs[id] else nil
			local progress = if def then ctx.attr("UpgradeProgress_" .. def.id) else 0
			if def and progress > 0 then
				local tier = ctx.attr("Upgrade_" .. def.id) + 1
				local t = def.tiers[tier]
				local bar = barFor(part)
				bar.Enabled = true
				Fx.play(bar.Root.Bar.Fill, TweenInfo.new(0.2, Enum.EasingStyle.Linear), { Size = UDim2.fromScale(math.clamp(progress, 0, 1), 1) })
				bar.Root.Label.Text = `{def.name} {ROMAN[tier] or tier}  \u{B7}  {math.ceil((1 - math.clamp(progress, 0, 1)) * (if t then t.time else 0))} s`
			elseif bars[part] then
				local bar = bars[part]
				bars[part] = nil
				bar.Enabled = false
				bar.Adornee = nil :: any
				table.insert(spare, bar)
			end
		end
		for part, bar in bars do -- a destroyed building takes its bar down
			if not part.Parent then
				bars[part] = nil
				bar.Enabled = false
				table.insert(spare, bar)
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
		refreshResearch()
	end

	Selection.Changed:Connect(refresh)
	refresh()
	return refresh
end

return EntityMenus
