--!strict
-- The campaign: a tutorial and 8 stages, a new unit unlocked by every win (six Oathbound units after the two starters, then two
-- Wildkin mercenaries), and a villain at the end. Pure data + pure rules, so the server (rewards) and the menu (map) share them.
-- Stage names/story are original to this game.

local Save = require(script.Parent.Save)

local Campaign = {}

export type Stage = {
	id: string,
	name: string,
	blurb: string,
	unlock: string?, -- unit id added to the slot on the first win
	ramp: number, -- AI difficulty offset against the slot's difficulty (-1 gentler .. +1 harder)
	startGold: number?,
	boss: boolean?,
	tutorial: boolean?, -- guided objectives, a passive enemy (server/Tutorial.luau)
	at: { number }, -- node position on assets/ui/art/campaign_map.png (1280x720 design pixels)
	landmark: string, -- what the painting shows there (for the node's art direction)
}

-- Stage 1 is the tutorial; the rest follow the painted road (campaign_map.png): fort -> river bridge -> crossroads -> wolf wood
-- -> sky tower -> ember ford -> siege camp -> the black fortress.
Campaign.Stages = {
	{ id = "T0", name = "Training Grounds", blurb = "Learn the basics: dig gold, raise an army, build, and break the enemy statue.", ramp = -1, startGold = 500, tutorial = true, at = { 165, 560 }, landmark = "your border fort" },
	{ id = "S1", name = "The Quiet Border", blurb = "Raiders test the border. Learn to hold the Heart.", unlock = "Longbow", ramp = -1, at = { 322, 475 }, landmark = "the river road" },
	{ id = "S2", name = "Bramble Pass", blurb = "A narrow bridge and a stubborn wall of spears.", unlock = "Bulwark", ramp = -1, at = { 512, 366 }, landmark = "the stone bridge" },
	{ id = "S3", name = "Ashen Crossroads", blurb = "Mend your wounded; the Gravemark does not stop.", unlock = "Mender", ramp = 0, at = { 545, 292 }, landmark = "the signpost ruins" },
	{ id = "S4", name = "Wildkin Rising", blurb = "The wild folk take a side. Earn their wolves.", unlock = "Gnasher", ramp = 0, at = { 400, 130 }, landmark = "the wolf den" },
	{ id = "S5", name = "Skyward Keep", blurb = "Winged allies answer the call.", unlock = "Angel", ramp = 0, at = { 780, 120 }, landmark = "the sky tower" },
	{ id = "S6", name = "Ember Ford", blurb = "Crystal-fire against bone and shadow.", unlock = "Lumen", ramp = 1, at = { 850, 445 }, landmark = "the burning ford" },
	{ id = "S7", name = "The Long Siege", blurb = "A giant walks the wall. Bring one of your own.", unlock = "Colossus", ramp = 1, at = { 1050, 365 }, landmark = "the siege camp" },
	{ id = "S8", name = "Throne of the Gravemark", blurb = "The Hollow King waits behind his last wall.", unlock = "OldTusk", ramp = 1, startGold = 600, boss = true, at = { 1145, 80 }, landmark = "the black fortress" },
} :: { Stage }

function Campaign.index(stageId: string): number?
	for i, s in Campaign.Stages do
		if s.id == stageId then
			return i
		end
	end
	return nil
end

-- AI difficulty (a Config/Match difficulty name) for a stage of a slot: the slot's own difficulty shifted by the stage's ramp.
function Campaign.difficulty(slotDifficulty: string, stage: Stage): string
	local at = table.find(Save.Difficulties, slotDifficulty) or 2
	return Save.Difficulties[math.clamp(at + stage.ramp, 1, #Save.Difficulties)]
end

-- A stage can be played when it is the slot's current stage or an earlier one (replays are allowed).
function Campaign.playable(slot: Save.Slot, stageId: string): boolean
	local i = Campaign.index(stageId)
	return i ~= nil and i <= slot.stage
end

-- 1-3 stars for a clear time (seconds).
function Campaign.stars(seconds: number): number
	return if seconds <= 420 then 3 elseif seconds <= 720 then 2 else 1
end

-- Records a win in the slot (call once, server-side). Returns the unit unlocked by it, if any.
function Campaign.recordWin(slot: Save.Slot, stageId: string, seconds: number): string?
	local i = Campaign.index(stageId)
	if not i or i > slot.stage then
		return nil
	end
	local stage = Campaign.Stages[i]
	local prev = slot.done[stageId]
	if not prev or seconds < prev.best then
		slot.done[stageId] = { best = math.floor(seconds) }
	end
	slot.playTime += seconds
	slot.stage = math.max(slot.stage, math.min(i + 1, #Campaign.Stages))
	local unlock = stage.unlock
	if unlock and not table.find(slot.units, unlock) then
		table.insert(slot.units, unlock)
		slot.skillPoints += 1
		return unlock
	end
	return nil
end

-- Self-check (run from Studio: require(...).selfTest()).
function Campaign.selfTest()
	local slot = Save.newSlot("Medium")
	assert(Campaign.difficulty("Medium", Campaign.Stages[1]) == "Easy" and Campaign.difficulty("Insane", Campaign.Stages[9]) == "Insane")
	assert(Campaign.playable(slot, "T0") and not Campaign.playable(slot, "S1"))
	assert(Campaign.recordWin(slot, "T0", 200) == nil and slot.stage == 2 and Campaign.playable(slot, "S1"), "tutorial unlocks stage 1, no unit")
	assert(Campaign.recordWin(slot, "S1", 300) == "Longbow" and slot.stage == 3 and Campaign.playable(slot, "S2"))
	assert(Campaign.recordWin(slot, "S1", 250) == nil and slot.done.S1.best == 250 and #slot.units == 3, "replay gives no second unlock")
	assert(Campaign.recordWin(slot, "S5", 100) == nil and slot.stage == 3, "locked stage ignored")
	for _, s in Campaign.Stages do
		assert(s.unlock == nil or require(script.Parent.Units).Defs[s.unlock], "unknown unit " .. tostring(s.unlock))
	end
	return true
end

return Campaign
