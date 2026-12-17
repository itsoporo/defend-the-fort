--!strict
-- Floating hit numbers: "-N" on every hit and "+N" on every heal, for units and structures.
-- Input: the replicated `HP` attribute (docs/CONTRACTS.md); the shown number is the change.
--
-- The look and motion are the owner's Modules.Utils.Damage indicator, ported 1:1 but driven by one
-- PreRender loop instead of four Tweens per hit: spawn 2 studs toward the camera and off to one side,
-- a 0.2 s punch (Quad In) toward the camera while the number grows 0.4 -> 0.8, a random 35-50 deg tilt
-- over 0.65 s from 0.15 s, then from 0.35 s a 2 stud drop in camera space (Sine In) while it fades
-- (0.5 s). Clones of Assets.Templates.DamageText are pooled (at most MAX_LIVE at once), never destroyed.
-- On top of the owner's motion: a scale bounce (pop-in with overshoot), a flash behind the
-- number (a squashing disc; a spinning diamond for a huge blow, which also shakes the number), numbers on the same
-- target stack upwards instead of overlapping. Every HP drop also plays an impact (Vfx/Hits).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Game = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("Game"))
local Looks = require(script.Parent.Parent.Render.UnitLooks)
local Hits = require(script.Parent.Parent.Vfx.Hits)

local MAX_LIVE = 40
local MAX_DIST = 260 -- studs from the camera; further hits are not shown
local MERGE = 0.2 -- s: further hits on the same entity add into the number already up
local HEAL_MERGE = 0.5 -- heals tick (regen, garrison): merge longer so they read as one number
local BIG = 0.25 -- a hit of at least this share of MaxHP is drawn bigger
local HUGE = 0.4 -- ... and this share gets the star flash and shakes
local LIFE = 0.85 -- 0.35 s of punch + tilt, then the 0.5 s drop and fade
local PARKED = CFrame.new(0, -500, 0)
-- Gui size: studs + pixels, aspect 4:1 like the template, so a number stays legible far away
-- (~13 px text at 100 studs) without filling the screen up close.
local SIZE = UDim2.new(2.4, 76, 0.6, 20)
local SIZE_BIG = UDim2.new(3.4, 108, 0.85, 28)

local rgb = Color3.fromRGB
local COLOR = {
	dealt = rgb(255, 170, 20), -- damage your side deals: the owner's gold-orange (his health chip gradient)
	taken = rgb(255, 45, 45), -- damage your side takes
	neutral = rgb(228, 222, 206), -- Wildkin
	heal = Looks.Side.own, -- the owner's ally green
}
local CRIT = rgb(255, 246, 200) -- a hit of HUGE share of MaxHP, whoever deals it

type Label = {
	part: Part,
	gui: BillboardGui,
	amount: TextLabel,
	stroke: number,
	t0: number,
	start: Vector3,
	punch: Vector3,
	drop: Vector3,
	tilt: number,
	value: number,
	heal: boolean,
	key: BasePart?,
	pop: Frame, -- the flash: a plain frame (a disc, a square for a huge blow); never an image, whose black matte showed as a box
	corner: UICorner,
	huge: boolean,
	lift: number, -- studs the number has been pushed up by newer ones on the same target (eased toward liftTo)
	liftTo: number,
}

local template: Part
local folder: Folder
local free: { Label } = {}
local live: { Label } = {}
local recent: { [BasePart]: Label } = {} -- the damage number up for an entity
local recentHeal: { [BasePart]: Label } = {}
local lastHp: { [BasePart]: number } = {}
local lastMax: { [BasePart]: number } = {}
local conns: { [BasePart]: RBXScriptConnection } = {}
local moveParts: { BasePart } = {}
local moveCFs: { CFrame } = {}
local rng = Random.new()

local function num(inst: Instance, name: string): number?
	local v = inst:GetAttribute(name)
	return if type(v) == "number" then v else nil
end

local function newLabel(): Label
	local part = template:Clone()
	local gui = part:FindFirstChild("Gui") :: BillboardGui
	local amount = gui:FindFirstChild("Amount") :: TextLabel
	gui.AlwaysOnTop = true -- a number behind a body says nothing
	gui.LightInfluence = 0
	gui.Enabled = false
	gui.ClipsDescendants = false -- the pop-in and the flash grow past the gui
	local pop = Instance.new("Frame") -- the flash behind the number (pooled with the label)
	pop.Name = "Pop"
	pop.BorderSizePixel = 0
	pop.BackgroundTransparency = 1 -- from the first frame
	pop.Size = UDim2.new()
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = pop
	pop.AnchorPoint = Vector2.new(0.5, 0.5)
	pop.Position = UDim2.fromScale(0.5, 0.5)
	pop.SizeConstraint = Enum.SizeConstraint.RelativeYY
	pop.ZIndex = 1
	pop.Parent = gui
	amount.ZIndex = 2
	part.CFrame = PARKED
	part.Parent = folder
	return {
		part = part, gui = gui, amount = amount, stroke = amount.TextStrokeTransparency,
		t0 = 0, start = Vector3.zero, punch = Vector3.zero, drop = Vector3.zero, tilt = 0,
		value = 0, heal = false, key = nil, pop = pop, corner = corner, huge = false, lift = 0, liftTo = 0,
	}
end

local function release(i: number)
	local label = live[i]
	live[i] = live[#live]
	live[#live] = nil
	local key = label.key
	if key then
		if recent[key] == label then
			recent[key] = nil
		end
		if recentHeal[key] == label then
			recentHeal[key] = nil
		end
	end
	label.key = nil
	label.gui.Enabled = false
	label.part.CFrame = PARKED
	table.insert(free, label)
end

local function colorFor(part: BasePart, heal: boolean): Color3
	if heal then
		return COLOR.heal
	end
	local team = num(part, "Team")
	if team == Game.Wildkin.team then
		return COLOR.neutral
	end
	local mine = Players.LocalPlayer:GetAttribute("Team")
	return if team == mine then COLOR.taken else COLOR.dealt
end

local function setText(label: Label, maxHp: number)
	label.amount.Text = (if label.heal then "+" else "-") .. tostring(math.floor(label.value + 0.5))
	label.gui.Size = if label.value >= maxHp * BIG then SIZE_BIG else SIZE
	label.huge = not label.heal and label.value >= maxHp * HUGE
	if label.huge then
		label.amount.TextColor3 = CRIT -- a crushing blow reads differently from the side colours
	end
end

local function show(part: BasePart, delta: number, maxHp: number)
	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end
	-- units: the root centre (mid body); structures: a little above the middle of the footprint box
	local pos = if part.Parent and part.Parent.Name == "Structures" then part.Position + Vector3.new(0, part.Size.Y * 0.3, 0) else part.Position
	local camCF = cam.CFrame
	if (pos - camCF.Position).Magnitude > MAX_DIST then
		return
	end
	local sp, onScreen = cam:WorldToViewportPoint(pos)
	if not onScreen or sp.Z <= 0 then
		return
	end

	local heal = delta > 0
	local now = os.clock()
	local map = if heal then recentHeal else recent
	local label = map[part]
	if label and now - label.t0 < (if heal then HEAL_MERGE else MERGE) then
		label.value += math.abs(delta)
		label.t0 = now -- punch again with the bigger number
		label.amount.TextTransparency = 0
		label.amount.TextStrokeTransparency = label.stroke
		label.amount.Rotation = 0
		setText(label, maxHp)
		label.corner.CornerRadius = UDim.new(if label.huge then 0 else 0.5, 0)
		return
	end

	label = table.remove(free)
	if not label then
		if #live < MAX_LIVE then
			label = newLabel()
		else
			local oldest = 1 -- recycle the number closest to gone
			for i, l in live do
				if l.t0 < live[oldest].t0 then
					oldest = i
				end
			end
			release(oldest)
			label = table.remove(free)
		end
	end
	assert(label)
	for _, l in live do -- earlier numbers on this target make room
		if l.key == part and l.heal == heal then
			l.liftTo += 0.75
		end
	end
	table.insert(live, label)
	map[part] = label
	label.key = part
	label.heal = heal
	label.value = math.abs(delta)
	label.t0 = now
	label.lift, label.liftTo = 0, 0

	-- the owner's offsets: 2 studs toward the camera, sideways (he used away from the attacker, which
	-- an HP change does not know: a random side), punch (0.25, 0.25, 2.5) and drop (0, -2, 0) in camera space
	local right = camCF.RightVector
	local side = Vector3.new(right.X, 0, right.Z).Unit * (if rng:NextInteger(0, 1) == 0 then -1 else 1) * rng:NextNumber(0.4, 0.9)
	label.start = pos + camCF:VectorToWorldSpace(Vector3.new(0, 0, 2)) + side
	label.punch = camCF:VectorToWorldSpace(Vector3.new(0.25, 0.25, 2.5))
	label.drop = camCF:VectorToWorldSpace(Vector3.new(0, -2, 0))
	label.tilt = 2 * rng:NextNumber(35, 50) * (rng:NextInteger(0, 1) - 0.5)

	local amount = label.amount
	amount.TextColor3 = colorFor(part, heal)
	amount.TextTransparency = 0
	amount.TextStrokeTransparency = label.stroke
	amount.Rotation = 0
	amount.Size = UDim2.fromScale(0.3, 0.3)
	setText(label, maxHp)
	label.corner.CornerRadius = UDim.new(if label.huge then 0 else 0.5, 0)
	label.pop.Rotation = if label.huge then 45 else 0
	label.pop.BackgroundColor3 = if label.huge then Color3.fromRGB(255, 236, 160) else amount.TextColor3
	label.pop.BackgroundTransparency = 0.55
	label.part.CFrame = CFrame.new(label.start)
	label.gui.Enabled = true
end

-- bounce of the number's scale: tiny, over the top, a little under, settled (seconds -> multiple of the base size)
local function bounce(t: number): number
	if t < 0.12 then
		local k = t / 0.12
		return 0.3 + 1.0 * (1 - (1 - k) * (1 - k))
	elseif t < 0.22 then
		return 1.3 - 0.38 * ((t - 0.12) / 0.1)
	elseif t < 0.32 then
		return 0.92 + 0.08 * ((t - 0.22) / 0.1)
	end
	return 1
end

local lastStep = os.clock()
local function step()
	if #live == 0 then
		lastStep = os.clock()
		return
	end
	local now = os.clock()
	local dt = math.min(now - lastStep, 0.1)
	lastStep = now
	table.clear(moveParts)
	table.clear(moveCFs)
	local i = 1
	while i <= #live do
		local l = live[i]
		local t = now - l.t0
		if t >= LIFE then
			release(i) -- swaps the last label into i: look at i again
			continue
		end
		local a = math.min(t / 0.2, 1)
		a *= a -- Quad In
		l.lift += (l.liftTo - l.lift) * math.min(dt * 10, 1)
		local pos = l.start + l.punch * a + Vector3.new(0, l.lift, 0)
		if t > 0.35 then
			local c = math.min((t - 0.35) / 0.5, 1)
			pos += l.drop * (1 - math.cos(c * math.pi / 2)) -- Sine In
			local fade = 1 - (1 - c) * (1 - c) -- TweenInfo default: Quad Out
			l.amount.TextTransparency = fade
			l.amount.TextStrokeTransparency = l.stroke + (1 - l.stroke) * fade
		end
		if t < 0.34 then
			local k = 0.8 * bounce(t)
			l.amount.Size = UDim2.fromScale(k, k)
		end
		local rot = 0
		if t > 0.15 then
			local b = math.min((t - 0.15) / 0.65, 1)
			rot = l.tilt * b * b -- Quad In
		end
		if l.huge and t < 0.3 then
			rot += math.sin(t * 110) * 8 * (1 - t / 0.3)
		end
		l.amount.Rotation = rot
		-- the flash behind: a burst that spreads wide and squashes flat (a star that spins for a huge blow), then is gone
		local pt = t / 0.3
		if pt < 1 then
			local e = 1 - (1 - pt) * (1 - pt)
			if l.huge then
				l.pop.Size = UDim2.fromScale(1.4 + 2.4 * e, 1.4 + 2.4 * e)
				l.pop.Rotation = 45 + 100 * e
			else
				l.pop.Size = UDim2.fromScale(0.7 + 2.2 * e, 1.5 - 0.7 * e)
				l.pop.Rotation = 0
			end
			l.pop.BackgroundTransparency = 0.55 + 0.45 * e
		elseif l.pop.BackgroundTransparency < 1 then
			l.pop.BackgroundTransparency = 1
		end
		table.insert(moveParts, l.part)
		table.insert(moveCFs, CFrame.new(pos))
		i += 1
	end
	if #moveParts > 0 then
		Workspace:BulkMoveTo(moveParts, moveCFs, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

local function onHp(part: BasePart)
	local hp, maxHp = num(part, "HP"), num(part, "MaxHP")
	if not hp or not maxHp then
		return
	end
	local prev = lastHp[part]
	lastHp[part] = hp
	if maxHp ~= lastMax[part] then
		lastMax[part] = maxHp -- a keep tier-up raises HP with MaxHP: not a heal
		return
	end
	if not prev or hp == prev then
		return
	end
	local state = part:GetAttribute("State")
	if state == "Garrisoned" or part:GetAttribute("Fog") ~= nil or (hp > prev and part:GetAttribute("Built") == false) then
		return -- healing out of sight, or a site going up (its HP grows with the build)
	end
	if hp < prev then
		Hits.hit(part, prev - hp, maxHp)
	end
	show(part, hp - prev, maxHp)
end

local function add(child: Instance)
	if not child:IsA("BasePart") or conns[child] then
		return
	end
	lastHp[child] = num(child, "HP")
	lastMax[child] = num(child, "MaxHP")
	conns[child] = child:GetAttributeChangedSignal("HP"):Connect(function()
		onHp(child)
	end)
end

local function remove(child: Instance)
	if not child:IsA("BasePart") then
		return
	end
	local c = conns[child]
	if c then
		c:Disconnect()
	end
	conns[child], lastHp[child], lastMax[child] = nil, nil, nil
	recent[child], recentHeal[child] = nil, nil
end

local DamageText = {}

function DamageText.start()
	local assets = ReplicatedStorage:WaitForChild("Assets", 30)
	local templates = assets and assets:WaitForChild("Templates", 30)
	local t = templates and templates:WaitForChild("DamageText", 30)
	if not (t and t:IsA("Part")) then
		warn("[DamageText] ReplicatedStorage.Assets.Templates.DamageText (Part) is missing: no hit numbers")
		return
	end
	template = t
	folder = Instance.new("Folder")
	folder.Name = "DamageText"
	folder.Parent = Workspace

	for _, name in { "Units", "Structures" } do
		local f = Workspace:WaitForChild(name)
		f.ChildAdded:Connect(add)
		f.ChildRemoved:Connect(remove)
		for _, child in f:GetChildren() do
			add(child)
		end
	end
	RunService.PreRender:Connect(step)
end

return DamageText
