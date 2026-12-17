--!strict
-- Castle yard research as the HUD sees it: what the next tier of an upgrade costs and why it cannot be bought now,
-- the tooltip, and buy / cancel on a click. Shared by the second row of the Z / X panel (Controllers/Hud) and the
-- yard building's card (UI/YardPanel), so the rules live in one place. The server (Sim) is the authority.

local Upgrades = require(game:GetService("ReplicatedStorage").Shared.Config.Upgrades)
local Descriptions = require(script.Parent.Descriptions)
local Fx = require(script.Parent.Fx)
local Ctx = require(script.Parent.Ctx)

local Research = {}

function Research.busy(ctx: Ctx.Ctx, id: string): boolean
	return ctx.attr("UpgradeProgress_" .. id) > 0
end

-- Paid for and waiting its turn behind another upgrade of the same building (Sim: UpgradeQueued_<id>).
function Research.queued(ctx: Ctx.Ctx, id: string): boolean
	return ctx.attr("UpgradeQueued_" .. id) > 0
end

-- The tier this upgrade would buy next (nil = maxed), a padlock text when the keep is too low, and why it cannot be bought now.
function Research.state(ctx: Ctx.Ctx, id: string): (number?, string?, string?)
	local def = Upgrades.Defs[id]
	local nextTier = ctx.attr("Upgrade_" .. id) + 1
	local t = def.tiers[nextTier]
	if not t then
		return nil, nil, "Fully upgraded"
	end
	local lock = if t.keepTier > ctx.attr("KeepTier") then `KEEP TIER {t.keepTier}` else nil
	if lock then
		return nextTier, lock, `Needs keep tier {t.keepTier}`
	end
	local waiting, working = 0, false
	for _, other in Upgrades.Order do
		if Upgrades.Defs[other].building == def.building then
			waiting += ctx.attr("UpgradeQueued_" .. other)
			working = working or Research.busy(ctx, other)
		end
	end
	if working and waiting >= 3 then
		return nextTier, nil, `The {Upgrades.Buildings[def.building].name} queue is full`
	end
	if ctx.attr("Gold") < t.gold then
		return nextTier, nil, "Not enough gold"
	elseif ctx.attr("Mana") < t.mana then
		return nextTier, nil, "Not enough mana"
	end
	return nextTier, nil, nil
end

function Research.tip(ctx: Ctx.Ctx, id: string): Descriptions.Entry
	if Research.queued(ctx, id) then
		local entry = Descriptions.castleUpgrade(id, ctx.attr("Upgrade_" .. id) + 1)
		entry.gold, entry.mana = nil, nil
		return Descriptions.because(entry, "Queued. Click to cancel and get the price back.")
	elseif Research.busy(ctx, id) then
		local entry = Descriptions.castleUpgrade(id, ctx.attr("Upgrade_" .. id) + 1)
		entry.gold, entry.mana = nil, nil
		return Descriptions.because(entry, "Researching. Click to cancel and get the price back.")
	end
	local nextTier, _, why = Research.state(ctx, id)
	return Descriptions.because(Descriptions.castleUpgrade(id, nextTier), why)
end

-- Cancels upgrade `id` when it is researching or queued (the round X, and a click on the slot); the server refunds it in full.
function Research.cancel(ctx: Ctx.Ctx, id: string)
	local busy = Research.busy(ctx, id)
	if busy or Research.queued(ctx, id) then
		local t = Upgrades.Defs[id].tiers[ctx.attr("Upgrade_" .. id) + 1]
		ctx.send({ type = "CancelUpgrade", upgradeId = id })
		-- a queued copy may be a later tier than the next one, so only the running research names its price
		ctx.toast(`{Upgrades.Defs[id].name} cancelled \u{B7} refunded{if busy and t then ` {t.gold} gold{if t.mana > 0 then ` {t.mana} mana` else ""}` else ""}`)
	end
end

-- A click on the control of upgrade `id`: cancel it when under way, else buy the next tier (or say why not).
function Research.activate(ctx: Ctx.Ctx, id: string, control: GuiObject)
	if Research.busy(ctx, id) or Research.queued(ctx, id) then
		Research.cancel(ctx, id)
		return
	end
	local _, _, why = Research.state(ctx, id)
	if why then
		ctx.toast(why, true)
		Fx.shake(control)
		return
	end
	ctx.send({ type = "BuyUpgrade", upgradeId = id })
	Fx.pulse(control, 0.08)
end

return Research
