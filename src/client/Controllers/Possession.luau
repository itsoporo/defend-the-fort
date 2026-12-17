--!strict
-- Possession (P), client side. The server decides (Sim: Possess / Unpossess / PossessMove / PossessAbility,
-- docs/CONTRACTS.md "Possession"); this controller
--   * sends P (enter), Q (release), the WASD / mouse input and the ability keys, and shows the ability bar (baked StarterGui.Possession);
--   * hands the camera over: the RTS camera tweens down behind the unit (TweenService, ~0.8 s), WASD moves the
--     unit relative to the camera, the mouse aims on the ground plane, right-drag turns the camera; on release
--     it tweens back and gives the default camera its view again;
--   * floats a star over EVERY possessed unit, for both teams (gold on your own units, red on the enemy's);
--   * plays the "Ability" events (rings, bursts) for everyone.
-- While possessing, InputContext is "possess" so Controllers/Input and the HUD ignore keys and mouse.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared.Net)
local Keys = require(Shared.Config.Keys)
local Abilities = require(Shared.Config.Abilities)
local Units = require(Shared.Config.Units)
local Selection = require(script.Parent.Parent.Selection)
local InputContext = require(script.Parent.Parent.InputContext)
local Radial = require(script.Parent.Parent.UI.Radial)
local Theme = require(script.Parent.Parent.UI.Theme)
local Flipbook = require(script.Parent.Parent.Vfx.Flipbook)
local Looks = require(script.Parent.Parent.Render.UnitLooks)
local UnitRenderer = require(script.Parent.UnitRenderer)
local BillboardKit = require(script.Parent.Parent.UI.BillboardKit)
local StanceWheel = require(script.Parent.Parent.UI.StanceWheel)

local CAM_DIST, CAM_PITCH, CAM_FOV, CAM_HEIGHT = 17, math.rad(30), 68, 2.6 -- studs behind, degrees down, field of view, studs above the feet
local TWEEN = 0.8 -- s: camera hand-over, in and out
local FOLLOW = 12 -- 1/s: how hard the camera chases the unit
local SEND_GAP, SEND_BEAT, AIM_EPS = 0.08, 0.25, 1.5 -- s between input messages, s between heartbeats, studs of aim drift worth a message
local RMB_MOVE, RMB_TIME = 6, 0.35 -- px / s: beyond either, a right press was a camera turn
local GOLD, RED = Color3.fromRGB(255, 214, 110), Color3.fromRGB(255, 84, 72)
local UP = Vector3.yAxis

type Slot = Frame & { Key: TextLabel, NameLabel: TextLabel, Cooldown: Radial.Wipe, Seconds: TextLabel, Flash: Frame }
type Gui = ScreenGui & {
	Star: BillboardGui & { Glyph: TextLabel & { Edge: UIStroke } },
	Main: Frame & {
		Scale: UIScale,
		Bar: Frame & {
			Head: Frame & { Title: TextLabel, UnitName: TextLabel },
			HpBar: ImageLabel & { Fill: ImageLabel, HpText: TextLabel },
			Slots: Frame & { Q: Slot, E: Slot, R: Slot, F: Slot },
			Hint: TextLabel,
		},
	},
}

local function keyCode(bind: string): Enum.KeyCode
	return (Enum.KeyCode :: any)[Keys.Bindings[bind].key]
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local Possession = {}

function Possession.start()
	local player = Players.LocalPlayer
	while player:GetAttribute("Team") == nil do
		player:GetAttributeChangedSignal("Team"):Wait()
	end
	local team = player:GetAttribute("Team") :: number
	local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui
	local gui = playerGui:WaitForChild("Possession", 30) :: Gui?
	if not gui then
		warn("[Possession] StarterGui.Possession is missing: run tools/studio/bake_possession.luau")
		return
	end
	local units = Workspace:WaitForChild("Units")
	local bar = gui.Main.Bar
	local release = bar:FindFirstChild("Release") -- baked by tools/studio/bake_possession.luau: the round X
	if release and release:IsA("GuiButton") then
		release.Activated:Connect(function()
			Net.Command:FireServer({ type = "Unpossess" })
		end)
	end
	local K = {
		Possess = keyCode("Possess"), Release = keyCode("PossessRelease"), Block = keyCode("PossessBlock"), Attack = keyCode("PossessAttack"),
		W = Enum.KeyCode.W, A = Enum.KeyCode.A, S = Enum.KeyCode.S, D = Enum.KeyCode.D,
	}
	local SLOT_KEYS: { [string]: Enum.KeyCode } = { Q = keyCode("PossessAbility1"), E = keyCode("PossessAbility2"), R = keyCode("PossessAbility3") }

	---- Stars: over every possessed unit, whoever possesses it ----

	local stars: { [BasePart]: { gui: BillboardGui, tweens: { Tween } } } = {}

	local function removeStar(part: BasePart)
		local s = stars[part]
		if s then
			stars[part] = nil
			for _, t in s.tweens do
				t:Cancel()
			end
			s.gui:Destroy()
		end
	end

	local function addStar(part: BasePart)
		if stars[part] then
			return
		end
		local star = gui.Star:Clone()
		star.Name = "PossessStar"
		local color = if part:GetAttribute("Team") == team then GOLD else RED -- by the unit's side: yours gold, an enemy's (or Wildkin) red
		star.Glyph.TextColor3 = color
		local home = Vector3.new(0, part.Size.Y / 2 + 2.2, 0)
		star.StudsOffsetWorldSpace = home
		star.Glyph.Rotation = -12
		star.Adornee = part
		star.Enabled = true
		star.Parent = playerGui
		local bob = TweenService:Create(star, TweenInfo.new(0.9, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { StudsOffsetWorldSpace = home + Vector3.new(0, 0.7, 0) })
		local sway = TweenService:Create(star.Glyph, TweenInfo.new(1.3, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Rotation = 12 })
		bob:Play()
		sway:Play()
		stars[part] = { gui = star, tweens = { bob, sway } }
	end

	local function watchUnit(part: Instance)
		if not part:IsA("BasePart") then
			return
		end
		local function sync()
			if part:GetAttribute("Possessed") == true and part:GetAttribute("State") ~= "Dead" then
				addStar(part)
			else
				removeStar(part)
			end
		end
		part:GetAttributeChangedSignal("Possessed"):Connect(sync)
		part:GetAttributeChangedSignal("State"):Connect(sync)
		sync()
	end
	units.ChildAdded:Connect(watchUnit)
	units.ChildRemoved:Connect(function(part)
		if part:IsA("BasePart") then
			removeStar(part)
		end
	end)
	for _, part in units:GetChildren() do
		watchUnit(part)
	end

	---- Ability effects, for everyone ----

	Net.Event.OnClientEvent:Connect(function(name: string, d: any)
		if name ~= "Ability" then
			return
		end
		local at: Vector3 = d.position
		local color = Looks.TeamColor[d.team] or Color3.new(1, 1, 1)
		local r: number = d.radius or 4
		local kind: string = d.kind
		if kind == "bash" then
			Flipbook.emit("impact_spark", at + UP, { scale = 0.9 })
		elseif kind == "warcry" or kind == "ward" then
			Flipbook.ring(at, r, 0.5, GOLD)
			Flipbook.emit("crystal_glint", at + UP * 2, { scale = 1.2, color = GOLD })
		elseif kind == "spin" then
			Flipbook.ring(at, r, 0.3, Color3.new(1, 1, 1))
			Flipbook.emit("dust_puff", at + UP * 0.5, { scale = 0.35 })
		elseif kind == "slam" then
			Flipbook.ring(at, r, 0.4, Color3.fromRGB(200, 170, 120))
			Flipbook.emit("dust_puff", at + UP * 0.5, { scale = 0.7 })
		elseif kind == "nova" then
			Flipbook.ring(at, r, 0.45, color)
			Flipbook.emit("crystal_glint", at + UP * 1.5, { scale = 1.4, color = color })
		elseif kind == "meteor" then
			if d.phase == "Telegraph" then
				Flipbook.ring(at, r, d.delay or 1, Color3.fromRGB(255, 130, 50))
			else
				Flipbook.emit("fire_burst", at, { scale = r / 11 })
			end
		elseif kind == "mend" then
			Flipbook.ring(at, r, 0.5, Color3.fromRGB(150, 255, 180))
			Flipbook.emit("heal_motes", at, { scale = 0.5 })
		elseif kind == "drainAll" then
			Flipbook.ring(at, r, 0.45, Color3.fromRGB(255, 50, 70))
		elseif kind == "wither" then
			Flipbook.ring(at, r, 0.6, Color3.fromRGB(120, 220, 60))
		elseif kind == "dash" then
			Flipbook.emit("dust_puff", at + UP * 0.5, { scale = 0.35 })
		end
	end)

	local spectator = team ~= 1 and team ~= 2
	if spectator then
		return -- spectators only see the stars and effects
	end

	---- Possessing ----

	local matchState = ReplicatedStorage:WaitForChild("MatchState")
	local teamFolder = matchState:WaitForChild("Team" .. team)
	local cam = Workspace.CurrentCamera
	local camParams = RaycastParams.new() -- the camera collides with the terrain only, never with units, structures, props or the ghost
	camParams.FilterType = Enum.RaycastFilterType.Include
	camParams.FilterDescendantsInstances = { Workspace.Terrain } -- props (rocks, tufts) are decoration: the lens passes through them

	local mine: BasePart? = nil -- the unit this player possesses (set by the server's PossessedId)
	local typeId = ""
	local kit: Abilities.Kit = Abilities.of("Delver")
	local phase = "off" -- "off" | "in" | "on" | "out"
	local yaw = 0
	local focus = Vector3.zero -- smoothed point the camera looks at
	local restore: { look: Vector3, offset: Vector3, type: Enum.CameraType, fov: number, zoom: { number }? } =
		{ look = -Vector3.zAxis, offset = Vector3.zero, type = Enum.CameraType.Custom, fov = 70, zoom = nil }
	local blend = Instance.new("NumberValue") -- 0 = the RTS view, 1 = behind the unit; the tween drives it
	local blendTween: Tween? = nil
	local free = false -- true once the default (Custom) camera drives the view, like a humanoid's
	local outCF: CFrame? = nil -- where the lens was when the default camera handed back
	local subjectWas: (BasePart | Humanoid)? = nil
	local subject: Part? = nil -- the smoothed camera dummy while possessing
	local gone = 0 -- seconds the unit has been missing while we still think we possess it
	local savedSelection: { number } = {}
	local controls: { Enable: (any, boolean) -> () }? = nil
	local rmb: { time: number, moved: number }? = nil
	local attackMouse = false
	local lastSend, lastMsg = 0, { dir = Vector3.zero, aim = Vector3.zero, attack = false, block = false }
	local aimPoint = Vector3.zero
	local lastReady: { [string]: boolean } = {}

	local function send(cmd: { [string]: any })
		Net.Command:FireServer(cmd)
	end

	local function overGui(pos: Vector3): boolean
		for _, obj in playerGui:GetGuiObjectsAtPosition(pos.X, pos.Y) do
			if obj.Active or obj:IsA("GuiButton") then
				return true
			end
		end
		return false
	end

	local function unitOf(id: number): BasePart?
		local part = units:FindFirstChild(tostring(id))
		return if part and part:IsA("BasePart") then part else nil
	end

	local function usable(part: BasePart): boolean
		local state = part:GetAttribute("State")
		return state ~= "Dead" and state ~= "Garrisoned"
	end

	-- P in the RTS: the selected unit (the one nearest the pointer when several), else the unit under the pointer.
	local function pickTarget(): BasePart?
		local mouse = UserInputService:GetMouseLocation()
		local best: BasePart?, bestD = nil, math.huge
		local function consider(part: BasePart, limit: number)
			local p, onScreen = cam:WorldToViewportPoint(part.Position)
			local d = (Vector2.new(p.X, p.Y) - mouse).Magnitude
			if onScreen and d < bestD and d <= limit then
				best, bestD = part, d
			end
		end
		local chosen = 0
		for _, id in Selection.ids do
			local part = unitOf(id)
			if part and usable(part) then
				chosen += 1
				consider(part, math.huge)
				if not best then
					best = part -- off screen: still a candidate
				end
			end
		end
		if chosen == 0 then
			for _, part in units:GetChildren() do
				if part:IsA("BasePart") and usable(part) then
					consider(part, 80)
				end
			end
		end
		return best
	end

	---- Camera ----

	-- The third-person view: behind the unit along `yaw`, looking down at it.
	local function followCFrame(): CFrame
		local look = CFrame.fromEulerAnglesYXZ(-CAM_PITCH, yaw, 0).LookVector
		local target = focus + UP * CAM_HEIGHT
		local want = look * CAM_DIST
		local hit = Workspace:Raycast(target, -want, camParams) -- terrain (the flank mountains) between the unit and the lens
		local dist = if hit then math.max(hit.Distance - 0.8, 3) else CAM_DIST
		return CFrame.lookAt(target - look * dist, target)
	end

	-- Where the RTS camera was, kept relative to the ghost so a ghost moved meanwhile (minimap) does not make it snap.
	local function restoreCFrame(): CFrame
		local character = player.Character
		local base = if character then character:GetPivot().Position else Vector3.zero
		local pos = base + restore.offset
		return CFrame.lookAt(pos, pos + restore.look)
	end

	local function setBlend(to: number, done: (() -> ())?)
		if blendTween then
			blendTween:Cancel()
		end
		local t = TweenService:Create(blend, TweenInfo.new(TWEEN, Enum.EasingStyle.Cubic, Enum.EasingDirection.InOut), { Value = to })
		blendTween = t
		t.Completed:Connect(function(state)
			if state == Enum.PlaybackState.Completed and done then
				done()
			end
		end)
		t:Play()
	end

	local function stepCamera(dt: number)
		local part = mine
		if part and part.Parent then
			local p = part.Position - Vector3.new(0, part.Size.Y / 2, 0) -- the feet
			focus = if (focus - p).Magnitude > 40 then p else focus:Lerp(p, 1 - math.exp(-dt * FOLLOW))
		end
		if free then
			return -- the default camera owns the view while on: right-drag turns it, scroll zooms
		end
		local b = blend.Value
		cam.CFrame = restoreCFrame():Lerp(outCF or followCFrame(), b)
		cam.FieldOfView = restore.fov + (CAM_FOV - restore.fov) * b
	end

	---- The bar ----

	local function showBar(on: boolean)
		local main = gui.Main
		if on then
			bar.Visible = true
			bar.Position = UDim2.new(1, 360, 0, 130)
			TweenService:Create(bar, TweenInfo.new(0.24, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { Position = UDim2.new(1, -28, 0, 130) }):Play()
		else
			bar.Visible = false
		end
		main.Visible = on
	end

	local function setupBar(part: BasePart)
		local def = Units.Defs[typeId]
		local enemy = part:GetAttribute("Team") ~= team
		bar.Head.UnitName.Text = Theme.spaced(if def then def.name else typeId)
		bar.Head.UnitName.TextColor3 = if enemy then RED else Theme.Color.Title
		bar.Head.Title.Text = Theme.spaced(if enemy then "Possessing an enemy" else "Possessing")
		bar.Head.Title.TextColor3 = if enemy then RED else Theme.Color.Secondary
		for _, name in Abilities.Slots do
			local slot = (bar.Slots :: any)[name] :: Slot
			local ability = (kit :: any)[name] :: Abilities.Slot?
			slot.Visible = ability ~= nil
			if ability then
				slot.NameLabel.Text = string.upper(ability.name)
				slot.Key.Text = Keys.Bindings["PossessAbility" .. (table.find(Abilities.Slots, name) :: number)].key
				Radial.set(slot.Cooldown, 0)
				slot.Seconds.Visible = false
				lastReady[name] = true
			end
		end
		bar.Slots.F.Visible = kit.block ~= nil
		bar.Slots.F.Key.Text = Keys.Bindings.PossessBlock.key
		bar.Slots.F.NameLabel.Text = "BLOCK"
		bar.Hint.Text = `WASD move \u{B7} mouse aims \u{B7} click attacks\nright-drag turns the camera\nZ X C still buy \u{B7} {Keys.Bindings.PossessRelease.key} or X lets go`
	end

	local function updateBar()
		local part = mine
		if not part then
			return
		end
		local hp, maxHp = (part:GetAttribute("HP") :: number?) or 0, (part:GetAttribute("MaxHP") :: number?) or 1
		bar.HpBar.Fill.Size = UDim2.fromScale(math.clamp(hp / math.max(maxHp, 1), 0, 1), 1)
		bar.HpBar.HpText.Text = `{math.ceil(hp)} / {maxHp}`
		local now = Workspace:GetServerTimeNow()
		for _, name in Abilities.Slots do
			local def = (kit :: any)[name] :: Abilities.Slot?
			if def then
				local slot = (bar.Slots :: any)[name] :: Slot
				local ready = (part:GetAttribute("Cd_" .. name) :: number?) or 0
				local left = math.max(0, ready - now)
				Radial.set(slot.Cooldown, left / def.cooldown)
				slot.Cooldown.Visible = left > 0
				slot.Seconds.Visible = left > 0
				slot.Key.TextTransparency = if left > 0 then 0.8 else 0
				if left > 0 then
					slot.Seconds.Text = if left >= 10 then tostring(math.ceil(left)) else string.format("%.1f", left)
				end
				local isReady = left <= 0
				if isReady and not lastReady[name] then
					slot.Flash.BackgroundTransparency = 0.3 -- the burst when the ability is back
					TweenService:Create(slot.Flash, TweenInfo.new(0.5), { BackgroundTransparency = 1 }):Play()
				end
				lastReady[name] = isReady
			end
		end
		bar.Slots.F.NameLabel.TextColor3 = if part:GetAttribute("Blocking") == true then Theme.Color.Title else Theme.Color.Body
	end

	---- Enter / leave ----

	local function inputVector(): Vector3
		local look, right = flat(cam.CFrame.LookVector), flat(cam.CFrame.RightVector)
		local f = (if UserInputService:IsKeyDown(K.W) then 1 else 0) - (if UserInputService:IsKeyDown(K.S) then 1 else 0)
		local r = (if UserInputService:IsKeyDown(K.D) then 1 else 0) - (if UserInputService:IsKeyDown(K.A) then 1 else 0)
		local v = look * f + right * r
		return if v.Magnitude > 0.01 then v.Unit else Vector3.zero
	end

	-- The ground point under the pointer (a far point along the ray when it points above the horizon).
	local function aimAt(from: Vector3): Vector3
		local m = UserInputService:GetMouseLocation()
		local ray = cam:ViewportPointToRay(m.X, m.Y)
		if ray.Direction.Y < -1e-3 then
			return ray.Origin + ray.Direction * (-ray.Origin.Y / ray.Direction.Y)
		end
		return from + flat(ray.Direction).Unit * 60
	end

	-- Client prediction: the unit is drawn where this player's own input puts it, nudged back to the server's
	-- word only when the two disagree (walls, dashes, knockback). Rigs ease toward the prediction in UnitRenderer.
	local pred: Vector3? = nil
	local function predict(dt: number)
		local part = mine
		if not part or phase ~= "on" then
			return
		end
		local server = part.Position
		local p = pred or server
		local dir = inputVector()
		local def = Units.Defs[typeId]
		local speed = def.speed * (def.passive.speed or 1) * (if UserInputService:IsKeyDown(K.Block) then Abilities.BlockSpeed else 1)
		p += dir * speed * dt
		local err = Vector3.new(server.X - p.X, 0, server.Z - p.Z)
		local slack = math.max(4, speed * 0.4) -- latency alone keeps the prediction this far ahead
		if err.Magnitude > 20 then
			p = server
		elseif dir.Magnitude < 0.01 then
			p += err * math.min(dt * 10, 1)
		elseif err.Magnitude > slack then
			p += err.Unit * (err.Magnitude - slack) * math.min(dt * 6, 1)
		end
		pred = Vector3.new(p.X, server.Y, p.Z)
		UnitRenderer.setPredicted(part, pred)
	end

	local function sendInput(force: boolean)
		local part = mine
		if not part or phase == "out" then
			return
		end
		local now = os.clock()
		local msg = {
			dir = inputVector(), aim = aimPoint,
			attack = attackMouse or UserInputService:IsKeyDown(K.Attack), block = UserInputService:IsKeyDown(K.Block),
		}
		local changed = msg.dir ~= lastMsg.dir or msg.attack ~= lastMsg.attack or msg.block ~= lastMsg.block
		local drift = flat(msg.aim - lastMsg.aim).Magnitude > AIM_EPS
		if force or ((changed or drift) and now - lastSend >= SEND_GAP) or now - lastSend >= SEND_BEAT then
			lastSend, lastMsg = now, msg
			send({ type = "PossessMove", dir = msg.dir, aim = msg.aim, attack = msg.attack, block = msg.block })
		end
	end

	local function finishLeave()
		if phase == "off" then
			return
		end
		RunService:UnbindFromRenderStep("PossessionCamera")
		RunService:UnbindFromRenderStep("PossessionSubject")
		if mine then
			UnitRenderer.setPredicted(mine, nil)
		end
		pred = nil
		if subject then
			subject:Destroy()
			subject = nil
		end
		phase = "off"
		free, outCF = false, nil
		cam.CameraType = restore.type
		cam.CameraSubject = subjectWas
		cam.FieldOfView = restore.fov
		local zoom = restore.zoom
		if zoom then -- the default camera forgets its zoom: pin it to the RTS distance for a moment, then free the limits
			player.CameraMinZoomDistance, player.CameraMaxZoomDistance = zoom[3], zoom[3]
			task.delay(0.2, function()
				player.CameraMinZoomDistance, player.CameraMaxZoomDistance = zoom[1], zoom[2]
			end)
		end
		UserInputService.MouseIcon = ""
		if controls then
			controls:Enable(true)
		end
		InputContext.set("possess", false)
		BillboardKit.over() -- drops any stale "pointer on a menu" claim left by the unit that just died
		attackMouse, rmb = false, nil
		local back = {}
		for _, id in savedSelection do
			local part = unitOf(id)
			if part and usable(part) then
				table.insert(back, id)
			end
		end
		Selection.set(back)
		mine = nil
	end

	local function leave()
		if phase == "off" or phase == "out" then
			return
		end
		phase = "out"
		attackMouse, rmb = false, nil
		if free then -- take the lens back from the default camera where it stands, then fly home
			free, outCF = false, cam.CFrame
			cam.CameraType = Enum.CameraType.Scriptable
		end
		showBar(false)
		setBlend(0, finishLeave)
		task.delay(TWEEN + 0.5, function() if phase == "out" then finishLeave() end end) -- never stay stuck in possession if the tween did not report
	end

	local function enter(part: BasePart)
		if phase ~= "off" then
			return
		end
		mine = part
		typeId = tostring(part:GetAttribute("TypeId"))
		kit = Abilities.of(typeId)
		phase = "in"
		savedSelection = table.clone(Selection.ids)
		Selection.clear()
		InputContext.set("possess", true)
		restore.type, restore.fov = cam.CameraType, cam.FieldOfView
		subjectWas = cam.CameraSubject
		free, outCF, gone = false, nil, 0
		restore.zoom = {player.CameraMinZoomDistance, player.CameraMaxZoomDistance, (cam.CFrame.Position - cam.Focus.Position).Magnitude}
		local character = player.Character
		restore.offset = cam.CFrame.Position - (if character then character:GetPivot().Position else Vector3.zero)
		restore.look = cam.CFrame.LookVector
		yaw = math.atan2(-part.CFrame.LookVector.X, -part.CFrame.LookVector.Z)
		focus = part.Position - Vector3.new(0, part.Size.Y / 2, 0)
		aimPoint = focus + part.CFrame.LookVector * 10
		lastMsg = { dir = Vector3.zero, aim = Vector3.zero, attack = false, block = false }
		if not controls then
			local ok, module = pcall(function()
				return require(player:WaitForChild("PlayerScripts"):WaitForChild("PlayerModule", 5) :: ModuleScript) :: any
			end)
			if ok and module then
				controls = module:GetControls()
			end
		end
		if controls then
			controls:Enable(false) -- WASD would otherwise walk the ghost
		end
		cam.CameraType = Enum.CameraType.Scriptable
		blend.Value = 0
		UserInputService.MouseIcon = "rbxasset://SystemCursors/Crosshair"
		setupBar(part)
		showBar(true)
		RunService:BindToRenderStep("PossessionCamera", Enum.RenderPriority.Camera.Value + 2, function(dt)
			stepCamera(dt)
			if phase ~= "off" and phase ~= "out" and not (mine and mine.Parent and mine:GetAttribute("State") ~= "Dead") then
				gone += dt
				if gone > 0.5 then -- the unit is gone (died) but the server's word never arrived: let go ourselves
					leave()
				end
			else
				gone = 0
			end
			if mine and phase ~= "out" then
				aimPoint = aimAt(focus)
				sendInput(false)
				updateBar()
			end
		end)
		setBlend(1, function()
			if phase ~= "in" then
				return
			end
			phase = "on"
			local zoom0 = { player.CameraMinZoomDistance, player.CameraMaxZoomDistance }
			player.CameraMinZoomDistance, player.CameraMaxZoomDistance = CAM_DIST, CAM_DIST -- start where the tween ended, then let the player zoom
			-- The camera follows a client-only dummy that rides the DRAWN (smoothed) position, not the unit's root, which steps at 15 Hz.
			local dummy = Instance.new("Part")
			dummy.Name, dummy.Anchored, dummy.CanCollide, dummy.CanQuery, dummy.CanTouch, dummy.Transparency = "PossessionSubject", true, false, false, false, 1
			dummy.Size = Vector3.one
			dummy.CFrame = (mine :: BasePart).CFrame
			dummy.Parent = cam
			subject = dummy
			RunService:BindToRenderStep("PossessionSubject", Enum.RenderPriority.Camera.Value - 1, function(dt)
				predict(dt)
				local at = if mine then UnitRenderer.smoothPosition(mine) else nil
				if at and subject then
					subject.CFrame = CFrame.new(at)
				end
			end)
			cam.CameraSubject = dummy
			cam.CameraType = Enum.CameraType.Custom
			free = true
			task.delay(0.2, function()
				player.CameraMinZoomDistance, player.CameraMaxZoomDistance = zoom0[1], zoom0[2]
			end)
		end)
	end

	-- The server owns the truth: PossessedId on the team folder.
	local function syncPossession()
		local id = teamFolder:GetAttribute("PossessedId")
		if type(id) == "number" and id > 0 then
			local part = unitOf(id) or units:WaitForChild(tostring(id), 2)
			if part and part:IsA("BasePart") then
				if mine ~= part and phase == "off" then
					enter(part)
				end
			end
		else
			leave()
		end
	end
	teamFolder:GetAttributeChangedSignal("PossessedId"):Connect(syncPossession)
	task.spawn(syncPossession)

	---- Input ----

	UserInputService.InputBegan:Connect(function(input: InputObject)
		local t = input.UserInputType
		if matchState:GetAttribute("Winner") ~= nil or UserInputService:GetFocusedTextBox() or StanceWheel.busy() then -- the wheel owns Q and clicks while it is open
			return
		end
		local ctx = InputContext.get()
		if t == Enum.UserInputType.Keyboard then
			local key = input.KeyCode
			if phase ~= "off" then
				if key == K.Release then -- Q releases (P only enters, and Escape is never bound)
					send({ type = "Unpossess" })
				elseif phase ~= "out" then
					for slot, code in SLOT_KEYS do
						if key == code and (kit :: any)[slot] and InputContext.get() == "possess" then
							send({ type = "PossessAbility", slot = slot })
						end
					end
				end
			elseif ctx == "world" and key == K.Possess then
				local part = pickTarget()
				if part then
					send({ type = "Possess", unitId = part:GetAttribute("EntityId") })
				end
			end
		elseif phase == "on" or phase == "in" then
			if t == Enum.UserInputType.MouseButton1 and not overGui(input.Position) and InputContext.get() == "possess" then
				attackMouse = true
			elseif t == Enum.UserInputType.MouseButton2 then
				rmb = { time = os.clock(), moved = 0 }
			end
		end
	end)

	UserInputService.InputChanged:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseMovement and rmb and phase ~= "off" then
			rmb.moved += input.Delta.Magnitude
		end
	end)

	UserInputService.InputEnded:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			attackMouse = false
		elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
			local r = rmb
			rmb = nil
			if r and phase == "on" and os.clock() - r.time < RMB_TIME and r.moved < RMB_MOVE then
				send({ type = "Unpossess" }) -- a short still right click cancels, like every other mode
			end
		end
	end)

	UserInputService.WindowFocusReleased:Connect(function()
		attackMouse, rmb = false, nil
		if phase ~= "off" then
			sendInput(true)
		end
	end)

	-- The possessed unit died or left: the server already cleared PossessedId; this covers the gap before it replicates.
	units.ChildRemoved:Connect(function(part)
		if part == mine then
			leave()
		end
	end)

	-- Keep the bar's scale like the HUD's (design pixels at 1080p).
	local function rescale()
		gui.Main.Scale.Scale = Theme.scale(cam.ViewportSize, UserInputService.PreferredInput == Enum.PreferredInput.Touch)
		gui.Main.Size = UDim2.fromScale(1 / gui.Main.Scale.Scale, 1 / gui.Main.Scale.Scale)
	end
	rescale()
	cam:GetPropertyChangedSignal("ViewportSize"):Connect(rescale)
	showBar(false)
end

return Possession
