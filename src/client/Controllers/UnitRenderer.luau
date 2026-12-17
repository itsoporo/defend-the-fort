--!strict
--!native
-- Draws every unit: the server replicates one invisible root Part per unit (moved at 15 Hz); this
-- builds an R6 rig for it, glides it toward the root every frame and animates it from the
-- `State` / `AttackTick` / `Carry` attributes. Also selection rings, a soft side-coloured disc under
-- every unit, HP bars (units + structures; shown when damaged, selected or hovered) and the ring
-- under the local player's ghost.
-- One PreRender loop for everything; attributes are polled in slices, not connected per unit.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Config = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config")
local Units = require(Config:WaitForChild("Units"))
local Game = require(Config:WaitForChild("Game"))
local Upgrades = require(Config:WaitForChild("Upgrades"))
local Selection = require(script.Parent.Parent.Selection)
local Render = script.Parent.Parent.Render
local Looks = require(Render.UnitLooks)
local Animations = require(Render.Animations)
local Rig = require(Render.Rig)
local Overlays = require(Render.Overlays)
local Highlights = require(Render.Highlights)
local Underplates = require(Render.Underplates)
local StructureArchers = require(Render.StructureArchers)
local Fx = require(script.Parent.Parent.Vfx.Fx)

local SMOOTH = 14 -- 1/s: how hard a rig chases its root (the root steps at 15 Hz)
local OWN_HP = Color3.fromRGB(88, 184, 96)
local SNAP = 12 -- studs: further than this is a teleport (ungarrison), not a walk
local STRIDE = 1.6 -- walk-cycle radians per stud travelled
local WALK_CLIP_SPEED = 1.7 -- the owner's Walk clip plays this much faster than authored, so feet keep up with the ground
local HOVER_BOB, HOVER_RATE = 0.35, 2.4 -- flyers: bob height in studs, bob speed in rad/s
local POLL_EVERY = 4 -- frames between attribute reads of one unit
local FAR_EVERY = 8 -- frames between updates of an off-screen unit (never animated); also structure polls

-- Rig's functions are untyped (inferred), so the renderer sees them through this typed view.
type RigInst = { model: Model, parts: { BasePart }, tpl: { joint: { number } }, fade: number }
local R = {
	acquire = Rig.acquire :: (string) -> RigInst,
	release = Rig.release :: (RigInst) -> (),
	setFade = Rig.setFade :: (RigInst, number) -> (),
	setCarry = Rig.setCarry :: (RigInst, string?, number?) -> (),
	place = Rig.place :: (RigInst, CFrame, Animations.Pose, { BasePart }, { CFrame }, number, boolean?) -> number,
	play = Rig.play :: (RigInst, string?, number) -> boolean,
}
type Unit = {
	root: BasePart, index: number, cf: CFrame, half: number, pose: Animations.Pose,
	rig: RigInst?, torso: BasePart?, id: number, team: number, typeId: string, style: string,
	stance: { ra: number?, la: number? }?, state: string, hidden: boolean, tick: unknown, carry: string?, carryLevel: number,
	hp: number, maxHp: number, attackAt: number, deadAt: number?, moveAmt: number, walk: number, seed: number,
	pred: Vector3?, lift: number, clips: string?, blocking: boolean, inGroup: boolean, healUntil: number, hpSeen: boolean, aura: Fx.Aura?, auraName: string?,
	ring: Overlays.DashRing?, disc: Overlays.Ring?, bar: Overlays.Bar?, barHp: number?,
}
type Structure = { part: BasePart, bar: Overlays.Bar?, shown: number? }

local container: Folder
local list: { Unit } = {} -- array of unit records, for the frame loop
local byRoot: { [BasePart]: Unit } = {}
local structures: { [BasePart]: Structure } = {}
local myRing: Overlays.Ring? = nil -- ring under the local player's character
local selected: { [number]: boolean } = {}
local selectedCount = 0
local hoverUnit: Unit? = nil -- under the mouse (never on touch)
local hoverPart: BasePart? = nil -- structure under the mouse
local moveParts: { BasePart }, moveCFs: { CFrame } = {}, {}
local scratch = Animations.new()
local frame = 0
local NAMES_UP_TO = 4 -- selected bars show the unit's name only for a small selection (no wall of names)
local AURA_DIST = 70 -- studs: status auras only on units this close to the camera
local HEAL_SHOW = 1.4 -- s the healing aura stays after the last HP gain
local selGroup: Model? = nil -- selected unit rigs live in here: ONE Highlight outlines them all (Render/Highlights)

local function num(inst: Instance, name: string, default: number): number
	local v = inst:GetAttribute(name)
	return if type(v) == "number" then v else default
end

-- HP bar / disc colour relative to the local player: own, enemy or Wildkin.
local function sideColor(team: number, role: string?): Color3
	if team == Game.Wildkin.team then
		return Looks.Side.wild
	end
	local mine = Players.LocalPlayer:GetAttribute("Team")
	if mine ~= 1 and mine ~= 2 then
		mine = 1 -- spectator: read the field from team 1's side
	end
	local miner = role == "Miner"
	if team == mine then
		return if role and not miner then Looks.Side.ownFight else Looks.Side.own
	end
	return if miner then Looks.Side.enemyMiner else Looks.Side.enemy
end

-- The rig's torso: the bar rides it, so it glides with the rig instead of stepping with the root.
local function torsoOf(rig: RigInst): BasePart
	for i, part in rig.parts do
		if rig.tpl.joint[i] == 1 then
			return part
		end
	end
	return rig.parts[1]
end

-- Where a rig lives: nowhere while garrisoned, in the selection group (one shared Highlight) while selected.
local function parentRig(u: Unit)
	local rig = u.rig
	if not rig then
		return
	end
	local parent: Instance? = if u.hidden then nil elseif u.inGroup then selGroup else container
	if rig.model.Parent ~= parent then
		rig.model.Parent = parent
	end
end

-- Status auras (Fx.attach): enraged while rallied, healing for a moment after HP is gained. Only near the camera.
local function refreshAura(u: Unit, now: number)
	local cam = Workspace.CurrentCamera
	local want: string? = nil
	if cam and u.rig and not u.hidden and u.state ~= "Dead" and (u.cf.Position - cam.CFrame.Position).Magnitude < AURA_DIST then
		if u.root:GetAttribute("Buff") == "Rally" then
			want = "AuraRage"
		elseif u.healUntil > now then
			want = "AuraHeal"
		end
	end
	if want ~= u.auraName then
		if u.aura then
			Fx.detach(u.aura)
			u.aura = nil
		end
		u.auraName = nil
		if want and u.rig then
			u.torso = u.torso or torsoOf(u.rig)
			u.aura = Fx.attach(want, u.torso :: BasePart)
			u.auraName = if u.aura then want else nil -- nil = over budget: try again next poll
		end
	end
end

local function refreshOverlays(u: Unit)
	local rig = u.rig
	local alive = rig ~= nil and not u.hidden and u.state ~= "Dead"
	local sel = alive and selected[u.id] == true
	if sel ~= u.inGroup then
		u.inGroup = sel
		if sel and not selGroup then
			selGroup = Highlights.group(Looks.TeamColor[u.team] or Color3.new(1, 1, 1))
		end
		parentRig(u)
	end
	if sel and not u.ring then
		u.ring = Overlays.dashRing(Looks.TeamColor[u.team] or Color3.new(1, 1, 1), Looks.Ring.radius, { width = Looks.Ring.thickness, grow = true })
	elseif not sel and u.ring then
		Overlays.freeDash(u.ring)
		u.ring = nil
	end
	local roleDef = Units.Defs[u.typeId]
	local color = sideColor(u.team, if roleDef then roleDef.role else nil) -- the disc under a unit: fighters and miners differ
	if alive and not u.disc then
		u.disc = Overlays.ring(color, Looks.Disc.radius, Looks.Disc.radius, Looks.Disc.transparency)
	elseif not alive and u.disc then
		Overlays.freeRing(u.disc)
		u.disc = nil
	end
	local hovered = hoverUnit == u
	if u.disc then -- the disc under the unit brightens and widens on hover, takes the team colour when selected
		Underplates.disc(u.disc, if sel then "select" elseif hovered then "hover" else "base", color, Looks.TeamColor[u.team] or Color3.new(1, 1, 1))
	end
	local want = alive and (sel or hovered or u.hp < u.maxHp)
	local bar = u.bar
	if want and not bar and rig then
		local spec = table.clone(Looks.Bars.unit)
		spec.px = math.clamp(u.maxHp / Looks.Bars.hpPerSegment * Looks.Bars.segmentPx, spec.px, Looks.Bars.maxPx) -- room for one segment per 35 HP
		u.torso = u.torso or torsoOf(rig)
		-- torso centre -> top of the head is 0.4 of an R6 body's height (= 0.8 of the root's half height)
		bar = Overlays.bar(u.torso :: BasePart, spec, u.half * 0.8 + spec.y)
		u.bar = bar
		u.barHp = nil
	elseif not want and bar then
		Overlays.freeBar(bar)
		u.bar = nil
		bar = nil
	end
	if bar then
		if u.barHp ~= u.hp then
			u.barHp = u.hp
			Overlays.setBar(bar, u.hp / u.maxHp, u.maxHp, Looks.TeamColor[u.team] or Color3.new(1, 1, 1),
				if u.team == Players.LocalPlayer:GetAttribute("Team") then OWN_HP else nil) -- your own units' health is green
		end
		local def = Units.Defs[u.typeId]
		local named = hovered or (sel and selectedCount <= NAMES_UP_TO)
		Overlays.setText(bar, if named and def then def.name else nil, nil)
	end
end

-- Reads the replicated attributes of one unit and reacts to what changed.
local function poll(u: Unit, now: number)
	local root: BasePart = u.root
	local rig = u.rig
	if not rig then
		local typeId = root:GetAttribute("TypeId")
		if type(typeId) ~= "string" then
			return -- attributes not here yet; try again next poll
		end
		local def = Units.Defs[typeId]
		rig = R.acquire(typeId)
		u.rig = rig
		parentRig(u)
		u.typeId = typeId
		u.id = num(root, "EntityId", 0)
		u.team = num(root, "Team", 0)
		u.style = def and (Looks.AttackByRole :: { [string]: string })[def.role] or "Swing"
		u.stance = (Looks.Units[typeId] or Looks.Default).stance
		u.clips = (Looks.Units[typeId] or Looks.Default).clips
		u.lift = if def then def.hover or 0 else 0 -- flyers: the root part is already this high; the rig bobs around it
	end
	assert(rig)

	local s = root:GetAttribute("State")
	local state = if type(s) == "string" then s else "Idle"
	if state ~= u.state then
		u.state = state
		if state == "Dead" then
			u.deadAt = now
		end
	end
	-- Garrisoned inside a structure, or a foe out of sight (fog of war: Controllers/Fog sets the client-side `Fog` attribute)
	local hidden = state == "Garrisoned" or root:GetAttribute("Fog") ~= nil
	if hidden ~= u.hidden then
		u.hidden = hidden
		parentRig(u)
		u.cf = root.CFrame
	end

	local tick = root:GetAttribute("AttackTick")
	if tick ~= u.tick then
		if u.tick ~= false then -- false = never read: do not replay an old swing on join
			u.attackAt = now
		end
		u.tick = tick
	end

	u.blocking = root:GetAttribute("Blocking") == true -- a possessed unit holding its shield up

	-- the cart fills while the miner swings (Fill 0..1, FillType), then holds the whole load until it unloads
	local c = root:GetAttribute("Carry")
	local carry = if type(c) == "string" then c else nil
	local fill = root:GetAttribute("Fill")
	local ft = root:GetAttribute("FillType")
	local kind, level = carry, 1
	if not carry and u.state == "Gather" and type(fill) == "number" and type(ft) == "string" then
		kind, level = ft, fill
	end
	if root:GetAttribute("Building") then -- raising a site: the cart is empty (the carried load is kept and banked after the job)
		kind = nil
	end
	level = math.floor(level * 6 + 0.5) / 6
	if kind ~= u.carry or level ~= u.carryLevel then
		u.carry, u.carryLevel = kind, level
		R.setCarry(rig, kind, level)
	end

	u.maxHp = num(root, "MaxHP", 1)
	local prevHp = u.hp
	u.hp = num(root, "HP", u.maxHp)
	if u.hp > prevHp and u.hpSeen and not u.hidden then
		u.healUntil = now + HEAL_SHOW
	end
	u.hpSeen = true
	refreshOverlays(u)
	refreshAura(u, now)
end

local function addUnit(root: Instance)
	if not root:IsA("BasePart") or byRoot[root] then
		return
	end
	local u: Unit = {
		root = root, index = #list + 1, cf = root.CFrame, half = root.Size.Y / 2, pose = Animations.new(),
		rig = nil, torso = nil, id = 0, team = 0, typeId = "", style = "Swing", stance = nil,
		state = "", hidden = false, tick = false, carry = nil, carryLevel = 0, hp = 1, maxHp = 1,
		attackAt = -math.huge, deadAt = nil, moveAmt = 0, walk = 0, seed = math.random() * 10,
		pred = nil, lift = 0, clips = nil, blocking = false, inGroup = false, healUntil = 0, hpSeen = false, aura = nil, auraName = nil,
		ring = nil, disc = nil, bar = nil, barHp = nil,
	}
	list[u.index] = u
	byRoot[root] = u
	poll(u, os.clock())
end

local function removeUnit(root: Instance)
	local u = if root:IsA("BasePart") then byRoot[root] else nil
	if not u then
		return
	end
	byRoot[u.root] = nil
	local last = table.remove(list) :: Unit -- swap-remove
	if last ~= u then
		list[u.index] = last
		last.index = u.index
	end
	if u.aura then
		Fx.detach(u.aura)
	end
	if hoverUnit == u then
		hoverUnit = nil
	end
	if u.rig then
		R.release(u.rig)
	end
	if u.ring then
		Overlays.freeDash(u.ring)
	end
	if u.disc then
		Overlays.freeRing(u.disc)
	end
	if u.bar then
		Overlays.freeBar(u.bar)
	end
end

-- Bar name / level line of a structure: Keep shows its tier name and level.
local function structureText(part: BasePart, named: boolean): (string?, string?)
	local typeId = part:GetAttribute("TypeId")
	if typeId == "Keep" then
		local tier = part:GetAttribute("KeepTier")
		if type(tier) ~= "number" then
			local state = ReplicatedStorage:FindFirstChild("MatchState")
			local team = state and state:FindFirstChild(`Team{num(part, "Team", 0)}`)
			tier = team and team:GetAttribute("KeepTier")
		end
		if type(tier) == "number" then
			local T = Game.KeepTiers[tier]
			return if named and T then T.name else nil, `lvl. {tier}`
		end
	end
	local def = if type(typeId) == "string" then Game.Structures[typeId] else nil
	local yard = if type(typeId) == "string" then Upgrades.Buildings[typeId] else nil -- Forge, Fletcher, Armory, Mason's Yard
	local name = if def then def.name elseif yard then yard.name else nil
	return if named then name else nil, nil
end

-- A structure only gets a bar while it is damaged, selected, hovered or under construction.
local function pollStructure(s: Structure)
	local part = s.part
	local maxHp = num(part, "MaxHP", 1)
	local hp = num(part, "HP", maxHp)
	local building = part:GetAttribute("Built") == false
	local sel = selected[num(part, "EntityId", 0)] == true
	local mine = num(part, "Team", 0) == Players.LocalPlayer:GetAttribute("Team") -- enemy buildings: no outline, no plate glow, only the name + health bar
	Highlights.select(part, Looks.TeamColor[num(part, "Team", 0)] or Color3.new(1, 1, 1), sel and hp > 0 and mine)
	local hovered = hoverPart == part
	local teamColor = Looks.TeamColor[num(part, "Team", 0)] or Color3.new(1, 1, 1)
	Underplates.plate(part, if hp <= 0 or not mine then "base" elseif sel then "select" elseif hovered then "hover" else "base", sideColor(num(part, "Team", 0)), teamColor)
	local upgrading = 0 -- the keep's tier upgrade (a team attribute): shown as a progress bar on the castle itself
	if part:GetAttribute("TypeId") == "Keep" then
		local state = ReplicatedStorage:FindFirstChild("MatchState")
		local team = state and state:FindFirstChild(`Team{num(part, "Team", 0)}`)
		upgrading = if team then num(team, "KeepUpgradeProgress", 0) else 0
	end
	local progress = building or upgrading > 0
	local want = hp > 0 and (part:GetAttribute("Invulnerable") == nil or upgrading > 0) and part:GetAttribute("Fog") == nil and (progress or hp < maxHp or sel or hovered or part:GetAttribute("TypeId") == "Statue") -- the Statue always shows its bar; castle yard buildings have none; no live state under fog
	local bar = s.bar
	if want and not bar then
		local B = Looks.Bars.structure
		local typeId = part:GetAttribute("TypeId")
		local wide = if type(typeId) == "string" then (Looks.Bars.wide :: { [string]: { studs: number, px: number, bar: number, maxPx: number? } })[typeId] else nil
		local studs = math.clamp(math.max(part.Size.X, part.Size.Z) * B.widthPerStud, B.minWidth, B.maxWidth)
		local spec = {
			studs = if wide then wide.studs else studs,
			px = math.clamp(maxHp / Looks.Bars.hpPerSegment * Looks.Bars.segmentPx, if wide then wide.px else math.max(studs * B.pxPerStud, B.minPx), (wide and wide.maxPx) or Looks.Bars.maxPx),
			bar = if wide then wide.bar else B.bar,
			name = B.name,
		}
		bar = Overlays.bar(part, spec, part.Size.Y / 2 + B.y)
		s.bar = bar
		s.shown = nil
	elseif not want and bar then
		Overlays.freeBar(bar)
		s.bar = nil
		bar = nil
	end
	if bar then
		local frac = if building then num(part, "Progress", 0) elseif upgrading > 0 then upgrading else hp / maxHp
		local key = frac + (if progress then 2 else 0)
		if key ~= s.shown then
			s.shown = key
			Overlays.setBar(bar, frac, maxHp, teamColor, if progress then Looks.Bars.build else nil)
		end
		Overlays.setText(bar, structureText(part, hovered or (sel and selectedCount <= NAMES_UP_TO)))
	end
end

local function addStructure(part: Instance)
	if part:IsA("BasePart") and not structures[part] then
		local s: Structure = { part = part, bar = nil, shown = nil }
		structures[part] = s
		pollStructure(s)
	end
end

local function removeStructure(part: Instance)
	local s = if part:IsA("BasePart") then structures[part] else nil
	if s then
		structures[s.part] = nil
		if hoverPart == s.part then
			hoverPart = nil
			Highlights.hover(nil)
		end
		Highlights.select(s.part, Color3.new(), false)
		Underplates.plate(s.part, "base", Color3.new(), Color3.new())
		if s.bar then
			Overlays.freeBar(s.bar)
		end
	end
end

-- Soft team-coloured ring on the ground (Y = 0) under the local player's ghost.
local function movePlayerRing()
	local me = Players.LocalPlayer
	local char = me.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	local ring = myRing
	if not ring then
		local team = me:GetAttribute("Team")
		if not hrp or type(team) ~= "number" then
			return
		end
		local r = Looks.PlayerRing
		ring = Overlays.ring(Looks.TeamColor[team] or Color3.new(1, 1, 1), r.radius, r.thickness, r.transparency)
		myRing = ring
	end
	assert(ring)
	ring.a.Visible = hrp ~= nil
	if hrp and hrp:IsA("BasePart") then
		Overlays.moveRing(ring, Vector3.new(hrp.Position.X, 0, hrp.Position.Z), 1)
	end
end

-- What the mouse points at: the unit whose screen position is nearest (within its body), else the
-- structure under the cursor. Touch has no hover.
local hoverParams = RaycastParams.new()
hoverParams.FilterType = Enum.RaycastFilterType.Include
local function pickStructure(cam: Camera, mouse: Vector2): BasePart?
	local folder = Workspace:FindFirstChild("Structures")
	if not folder then
		return nil
	end
	hoverParams.FilterDescendantsInstances = { folder }
	local ray = cam:ViewportPointToRay(mouse.X, mouse.Y)
	local hit = Workspace:Raycast(ray.Origin, ray.Direction * 500, hoverParams)
	local inst: Instance? = hit and hit.Instance
	while inst and inst.Parent ~= folder do
		inst = inst.Parent
	end
	return if inst and inst:IsA("BasePart") and inst:GetAttribute("Fog") ~= 2 then inst else nil -- not one never seen
end

local function hoverKind(team: number): Highlights.Kind
	local mine = Players.LocalPlayer:GetAttribute("Team")
	return if team == mine then "own" else "enemy"
end

local function setHover(u: Unit?, part: BasePart?)
	if u ~= hoverUnit then
		local old = hoverUnit
		hoverUnit = u
		if old then
			refreshOverlays(old)
		end
		if u then
			refreshOverlays(u)
		end
		Highlights.hover(if u and u.rig then u.rig.model else nil, if u then hoverKind(u.team) else nil)
	end
	if part ~= hoverPart then
		local old = hoverPart
		hoverPart = part
		if part or not hoverUnit then
			Highlights.hover(part, if part and num(part, "Team", 0) == Players.LocalPlayer:GetAttribute("Team") then "own" else nil)
		end
		local a, b = old and structures[old], part and structures[part]
		if a then
			pollStructure(a)
		end
		if b then
			pollStructure(b)
		end
	end
end

local function step(dt: number)
	local cam = Workspace.CurrentCamera
	if not cam or dt <= 0 then
		return
	end
	frame += 1
	local now = os.clock()
	local view = cam.ViewportSize
	local mx, my = view.X * 0.08 + 40, view.Y * 0.08 + 40 -- off-screen margin, px
	local chase = 1 - math.exp(-dt * SMOOTH)
	local ease = math.min(dt * 22, 1)
	local mouse = if UserInputService.PreferredInput ~= Enum.PreferredInput.Touch then UserInputService:GetMouseLocation() else nil
	local pxPerStud = view.Y / (2 * math.tan(math.rad(cam.FieldOfView) / 2)) -- times 1/depth
	local best: Unit?, bestD = nil, 1

	table.clear(moveParts)
	table.clear(moveCFs)
	local n = 0
	for i, u in list do
		if (i + frame) % POLL_EVERY == 0 then
			poll(u, now)
		end
		local rig = u.rig
		if not rig or u.hidden then
			continue
		end

		-- glide toward the root; only its position and heading are used, so the rig always stands upright
		local target: CFrame = u.root.CFrame
		local cf: CFrame = u.cf
		local to, look = u.pred or target.Position, target.LookVector
		if to.X ~= to.X or look.X ~= look.X then
			continue -- NaN from the server: keep the last good pose
		end
		local flat = Vector3.new(look.X, 0, look.Z)
		target = if flat.Magnitude > 0.01 then CFrame.lookAlong(to, flat) else CFrame.new(to) * cf.Rotation
		local from = cf.Position
		cf = if (to - from).Magnitude > SNAP then target else cf:Lerp(target, chase)
		u.cf = cf
		local pos = cf.Position
		local moved = (pos - from).Magnitude
		u.walk += moved * STRIDE
		u.moveAmt += (math.min(moved / dt / 5, 1) - u.moveAmt) * math.min(dt * 10, 1)

		local sp = cam:WorldToViewportPoint(pos)
		local visible = sp.Z > 0 and sp.X > -mx and sp.X < view.X + mx and sp.Y > -my and sp.Y < view.Y + my
		if not visible and (i + frame) % FAR_EVERY ~= 0 then
			continue
		end

		local pose = u.pose
		local deadT = if u.deadAt then now - u.deadAt else 0
		if visible then
			Animations.pose(scratch, u.state, u.style, now + u.seed, u.moveAmt, u.walk, now - u.attackAt, deadT, u.stance)
			Animations.blend(pose, scratch, ease)
		end
		local half: number = u.half
		cf *= CFrame.new(0, -half, 0) -- root centre -> feet
		if u.lift > 0 then -- a flyer hovers: slow bob, drops to the ground when it dies
			local bob = if u.deadAt then -u.lift * math.min(deadT / 0.5, 1) else math.sin((now + u.seed) * HOVER_RATE) * HOVER_BOB
			cf *= CFrame.new(0, bob, 0)
		end
		if u.deadAt then -- tip over backwards about the feet, then fade
			local f = pose.fall
			cf = cf * CFrame.new(0, Rig.unit * 0.5 * f, 0) * CFrame.Angles(f * 1.5, 0, 0)
			local fade = math.floor(math.clamp((deadT - 0.7) / 0.6, 0, 1) * 8) / 8
			if fade ~= rig.fade then
				R.setFade(rig, fade)
			end
		end
		-- The owner's animations (Assets.Animations.<clips>) replace the procedural pose where they
		-- exist: Walk while moving, Dig while gathering.
		local clipped = false
		if u.clips then
			local name = if u.deadAt or not visible then nil
				elseif u.state == "Gather" then "Dig"
				elseif u.state == "Attack" then "Attack" -- a miner fighting back (Miner/Attack, published clip)
				elseif u.moveAmt > 0.05 then (if u.clips == "Miner" then "Walk" else "Run")
				elseif u.clips == "Common" and u.state == "Idle" then "Idle" -- every unit but miners and flyers
				else nil
			clipped = R.play(rig, name, if name == "Walk" or name == "Run" then math.max(u.moveAmt, 0.3) * WALK_CLIP_SPEED else 1)
		end
		n = R.place(rig, cf, pose, moveParts, moveCFs, n, clipped)

		if u.ring or u.disc then
			local scale = Overlays.scaleAt(sp.Z)
			local ground = pos - Vector3.new(0, half + u.lift, 0) -- the shadow stays on the ground under a flyer
			if u.ring then
				Overlays.placeDash(u.ring, ground, scale)
			end
			if u.disc then
				Overlays.moveRing(u.disc, ground, scale)
			end
		end
		if mouse and visible and not u.deadAt then
			-- within the body's screen half-height (at least 12 px) of its centre, nearest wins
			local r = math.max(half * pxPerStud / sp.Z, 12)
			local d = ((sp.X - mouse.X) ^ 2 + (sp.Y - mouse.Y) ^ 2) / (r * r)
			if d < bestD then
				best, bestD = u, d
			end
		end
	end
	n = StructureArchers.place(moveParts, moveCFs, n, dt) -- archers standing on keeps, towers, outposts and posts
	if n > 0 then
		Workspace:BulkMoveTo(moveParts, moveCFs, Enum.BulkMoveMode.FireCFrameChanged)
	end

	if frame % FAR_EVERY == 0 then
		for _, s in structures do
			pollStructure(s)
		end
	end
	if best or not mouse then
		setHover(best, nil)
	elseif frame % 2 == 0 then
		setHover(nil, pickStructure(cam, mouse))
	end

	movePlayerRing()
end

local function watch(folder: Instance, added: (Instance) -> (), removed: (Instance) -> ())
	folder.ChildAdded:Connect(added)
	folder.ChildRemoved:Connect(removed)
	for _, child in folder:GetChildren() do
		added(child)
	end
end

local UnitRenderer = {}

-- The drawn rig parts of a unit root (nil while garrisoned or not built yet): Vfx/Stuck embeds arrows in them.
function UnitRenderer.rigParts(root: Instance): { BasePart }?
	local u = if root:IsA("BasePart") then byRoot[root] else nil
	if not u or u.hidden or not u.rig then
		return nil
	end
	return u.rig.parts
end

-- The unit or structure part under the mouse right now (nil when none).
function UnitRenderer.hovered(): BasePart?
	return hoverPart or (if hoverUnit then hoverUnit.root else nil)
end

-- Where a unit root is DRAWN: the rig's smoothed position (the root itself steps at 15 Hz). Nil when it is not a unit.
-- Client prediction: draw this unit at `pos` instead of its 15 Hz root (nil to stop). Used for the possessed unit.
function UnitRenderer.setPredicted(root: Instance, pos: Vector3?)
	local u = if root:IsA("BasePart") then byRoot[root] else nil
	if u then
		u.pred = pos
	end
end

function UnitRenderer.smoothPosition(root: Instance): Vector3?
	local u = if root:IsA("BasePart") then byRoot[root] else nil
	return if u then u.cf.Position else nil
end

function UnitRenderer.start()
	if not game:IsLoaded() then
		game.Loaded:Wait() -- the owner's rig and gear models in ReplicatedStorage must be here before rigs are built
	end
	container = Instance.new("Folder")
	container.Name = "UnitRender"
	container.Parent = Workspace
	Overlays.init(container)
	Underplates.init(container)
	StructureArchers.init(container)

	watch(Workspace:WaitForChild("Units"), addUnit, removeUnit)
	watch(Workspace:WaitForChild("Structures"), addStructure, removeStructure)

	Selection.Changed:Connect(function(ids: { number })
		table.clear(selected)
		for _, id in ids do
			selected[id] = true
		end
		selectedCount = #ids
		for _, u in list do
			refreshOverlays(u)
		end
		for _, s in structures do
			pollStructure(s)
		end
	end)
	for _, id in Selection.ids do
		selected[id] = true
	end

	RunService.PreRender:Connect(step)
end

return UnitRenderer
