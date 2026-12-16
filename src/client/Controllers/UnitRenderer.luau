--!native
-- Draws every unit: the server replicates one invisible root Part per unit (moved at 15 Hz); this
-- builds an R6 rig for it, glides it toward the root every frame and animates it from the
-- `State` / `AttackTick` / `Carry` attributes. Also selection rings, HP bars (units + structures)
-- and the ring under the local player's ghost.
-- One PreRender loop for everything; attributes are polled in slices, not connected per unit.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Units = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("Units"))
local Selection = require(script.Parent.Parent.Selection)
local Render = script.Parent.Parent.Render
local Looks = require(Render.UnitLooks)
local Animations = require(Render.Animations)
local Rig = require(Render.Rig)
local Overlays = require(Render.Overlays)

local SMOOTH = 14 -- 1/s: how hard a rig chases its root (the root steps at 15 Hz)
local SNAP = 12 -- studs: further than this is a teleport (ungarrison), not a walk
local STRIDE = 1.6 -- walk-cycle radians per stud travelled
local POLL_EVERY = 4 -- frames between attribute reads of one unit
local FAR_EVERY = 8 -- frames between updates of an off-screen unit (never animated); also structure polls

local container: Folder
local list = {} -- array of unit records, for the frame loop
local byRoot = {} -- root Part -> record
local structures = {} -- structure Part -> { part, bar, shown }
local myRing = nil -- ring under the local player's character
local selected: { [number]: boolean } = {}
local moveParts: { BasePart }, moveCFs: { CFrame } = {}, {}
local scratch = Animations.new()
local frame = 0

local function refreshOverlays(u)
	local alive = u.rig ~= nil and not u.hidden and u.state ~= "Dead"
	local sel = alive and selected[u.id] == true
	if sel and not u.ring then
		u.ring = Overlays.ring(Looks.TeamColor[u.team] or Color3.new(1, 1, 1), Looks.Ring.radius, Looks.Ring.thickness)
	elseif not sel and u.ring then
		Overlays.freeRing(u.ring)
		u.ring = nil
	end
	local want = alive and (sel or u.hp < u.maxHp)
	if want and not u.bar then
		u.bar = Overlays.bar(Looks.Bars.unit.width, Looks.Bars.unit.height)
		u.barHp = nil
	elseif not want and u.bar then
		Overlays.freeBar(u.bar)
		u.bar = nil
	end
	if u.bar and u.barHp ~= u.hp then
		u.barHp = u.hp
		Overlays.setBar(u.bar, u.hp / u.maxHp)
	end
end

-- Reads the replicated attributes of one unit and reacts to what changed.
local function poll(u, now: number)
	local root: BasePart = u.root
	local rig = u.rig
	if not rig then
		local typeId = root:GetAttribute("TypeId")
		if not typeId then
			return -- attributes not here yet; try again next poll
		end
		local def = Units.Defs[typeId]
		rig = Rig.acquire(typeId, def and Looks.TorsoTint[def.faction])
		rig.model.Parent = container
		u.rig = rig
		u.id = root:GetAttribute("EntityId") or 0
		u.team = root:GetAttribute("Team") or 0
		u.style = def and Looks.AttackByRole[def.role] or "Swing"
		u.stance = (Looks.Units[typeId] or Looks.Default).stance
	end

	local state = root:GetAttribute("State") or "Idle"
	if state ~= u.state then
		u.state = state
		if state == "Dead" then
			u.deadAt = now
		end
		local hidden = state == "Garrisoned"
		if hidden ~= u.hidden then
			u.hidden = hidden
			rig.model.Parent = if hidden then nil else container
			u.cf = root.CFrame
		end
	end

	local tick = root:GetAttribute("AttackTick")
	if tick ~= u.tick then
		if u.tick ~= false then -- false = never read: do not replay an old swing on join
			u.attackAt = now
		end
		u.tick = tick
	end

	local carry = root:GetAttribute("Carry")
	if carry ~= u.carry then
		u.carry = carry
		Rig.setCarry(rig, carry)
	end

	u.maxHp = root:GetAttribute("MaxHP") or 1
	u.hp = root:GetAttribute("HP") or u.maxHp
	refreshOverlays(u)
end

local function addUnit(root: Instance)
	if not root:IsA("BasePart") or byRoot[root] then
		return
	end
	local u = {
		root = root, index = #list + 1, cf = root.CFrame, half = root.Size.Y / 2, pose = Animations.new(),
		rig = nil, id = 0, team = 0, style = "Swing", stance = nil,
		state = "", hidden = false, tick = false :: any, carry = nil :: any, hp = 1, maxHp = 1,
		attackAt = -math.huge, deadAt = nil :: number?, moveAmt = 0, walk = 0, seed = math.random() * 10,
		ring = nil :: any, bar = nil :: any, barHp = nil :: number?,
	}
	list[u.index] = u
	byRoot[root] = u
	poll(u, os.clock())
end

local function removeUnit(root: Instance)
	local u = byRoot[root]
	if not u then
		return
	end
	byRoot[root] = nil
	local last = table.remove(list) -- swap-remove
	if last ~= u then
		list[u.index] = last
		last.index = u.index
	end
	if u.rig then
		Rig.release(u.rig)
	end
	if u.ring then
		Overlays.freeRing(u.ring)
	end
	if u.bar then
		Overlays.freeBar(u.bar)
	end
end

-- A structure only gets a bar while it is damaged, selected or under construction.
local function pollStructure(s)
	local part: BasePart = s.part
	local maxHp = part:GetAttribute("MaxHP") or 1
	local hp = part:GetAttribute("HP") or maxHp
	local building = part:GetAttribute("Built") == false
	local want = hp > 0 and (building or hp < maxHp or selected[part:GetAttribute("EntityId")] == true)
	if want and not s.bar then
		local b = Looks.Bars.structure
		local width = math.clamp(math.max(part.Size.X, part.Size.Z) * b.widthPerStud, b.minWidth, b.maxWidth)
		s.bar = Overlays.bar(width, width * b.heightPerWidth)
		s.shown = nil
	elseif not want and s.bar then
		Overlays.freeBar(s.bar)
		s.bar = nil
	end
	if s.bar then
		local frac = if building then part:GetAttribute("Progress") or 0 else hp / maxHp
		local key = frac + (if building then 2 else 0)
		if key ~= s.shown then
			s.shown = key
			Overlays.setBar(s.bar, frac, if building then Looks.Bars.build else nil)
		end
	end
end

local function addStructure(part: Instance)
	if part:IsA("BasePart") and not structures[part] then
		local s = { part = part, bar = nil :: any, shown = nil :: number? }
		structures[part] = s
		pollStructure(s)
	end
end

local function removeStructure(part: Instance)
	local s = structures[part]
	if s then
		structures[part] = nil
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
	if not myRing then
		local team = me:GetAttribute("Team")
		if not hrp or team == nil then
			return
		end
		local r = Looks.PlayerRing
		myRing = Overlays.ring(Looks.TeamColor[team] or Color3.new(1, 1, 1), r.radius, r.thickness, r.transparency)
	end
	myRing.a.Visible = hrp ~= nil
	if hrp and hrp:IsA("BasePart") then
		Overlays.moveRing(myRing, Vector3.new(hrp.Position.X, 0, hrp.Position.Z), 1)
	end
end

local function step(dt: number)
	local cam = Workspace.CurrentCamera
	if not cam or dt <= 0 then
		return
	end
	frame += 1
	local now = os.clock()
	local camRot = cam.CFrame.Rotation
	local view = cam.ViewportSize
	local mx, my = view.X * 0.08 + 40, view.Y * 0.08 + 40 -- off-screen margin, px
	local chase = 1 - math.exp(-dt * SMOOTH)
	local ease = math.min(dt * 22, 1)
	local barY = Looks.Bars.unit.y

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
		local to, look = target.Position, target.LookVector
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
		if u.deadAt then -- tip over backwards about the feet, then fade
			local f = pose.fall
			cf = cf * CFrame.new(0, Rig.unit * 0.5 * f, 0) * CFrame.Angles(f * 1.5, 0, 0)
			local fade = math.floor(math.clamp((deadT - 0.7) / 0.6, 0, 1) * 8) / 8
			if fade ~= rig.fade then
				Rig.setFade(rig, fade)
			end
		end
		n = Rig.place(rig, cf, pose, moveParts, moveCFs, n)

		if u.ring or u.bar then
			local scale = Overlays.scaleAt(sp.Z)
			if u.ring then
				Overlays.moveRing(u.ring, pos - Vector3.new(0, half, 0), scale)
			end
			if u.bar then
				Overlays.moveBar(u.bar, pos + Vector3.new(0, half + barY * scale, 0), camRot, scale)
			end
		end
	end
	if n > 0 then
		Workspace:BulkMoveTo(moveParts, moveCFs, Enum.BulkMoveMode.FireCFrameChanged)
	end

	local camPos = cam.CFrame.Position
	for part, s in structures do
		if frame % FAR_EVERY == 0 then
			pollStructure(s)
		end
		if s.bar then
			local top = part.Position + Vector3.new(0, part.Size.Y / 2, 0)
			local scale = Overlays.scaleAt((top - camPos).Magnitude)
			Overlays.moveBar(s.bar, top + Vector3.new(0, Looks.Bars.structure.y * scale, 0), camRot, scale)
		end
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

function UnitRenderer.start()
	if not game:IsLoaded() then
		game.Loaded:Wait() -- the owner's rig and gear models in ReplicatedStorage must be here before rigs are built
	end
	container = Instance.new("Folder")
	container.Name = "UnitRender"
	container.Parent = Workspace
	Overlays.init(container)

	watch(Workspace:WaitForChild("Units"), addUnit, removeUnit)
	watch(Workspace:WaitForChild("Structures"), addStructure, removeStructure)

	Selection.Changed:Connect(function(ids: { number })
		table.clear(selected)
		for _, id in ids do
			selected[id] = true
		end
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
