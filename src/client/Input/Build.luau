--!strict
-- Structure placement while BuildMode.current is set: translucent prefab ghosts under the pointer
-- (green = the server would accept it, red = not) and the Build commands.
-- Three gestures, by structure def: click to place; drag to lay a row (Stakes); link two posts (Wall).
-- The Input controller feeds `pointer` / `anchor` and calls place() on release.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Game = require(ReplicatedStorage.Shared.Config.Game)
local Net = require(ReplicatedStorage.Shared.Net)
local UnitDefs = require(ReplicatedStorage.Shared.Config.Units).Defs
local BuildMode = require(script.Parent.Parent.BuildMode)
local Camera = require(script.Parent.Camera)
local Orders = require(script.Parent.Orders)
local OrderLog = require(script.Parent.Parent.OrderLog)

local GRID = 2
-- The ghost hangs from a fingertip at its top: it swings against the pointer's velocity and settles when it stops.
local SWAY_GAIN = 0.0055 -- rad of lean per stud/s of pointer speed
local SWAY_MAX = 0.3 -- rad
local SWAY_FREQ = 9 -- rad/s spring: the swing speed
local SWAY_DAMP = 0.32 -- damping ratio: < 1 wobbles a little before it stops
local ROWS = { Stakes = true } -- dragging lays a row of these
local ROW_MAX = 12
local LEGAL, ILLEGAL = Color3.fromRGB(110, 220, 120), Color3.fromRGB(230, 80, 70)
local PARCHMENT = Color3.fromRGB(232, 220, 190)

type Ghost = {
	root: BasePart, offsets: { [BasePart]: CFrame }, sizes: { [BasePart]: Vector3 }, tinted: { BasePart }, ok: boolean?,
	segment: number?, fv: Vector3, -- a wall ghost: the length it is stretched to along X, and that as a scale (x, 1, 1)
	last: Vector3?, tiltX: number, tiltZ: number, spinX: number, spinZ: number, -- pendulum state (see sway)
}
type Spot = { cf: CFrame, ok: boolean, cmd: { [string]: any }?, segment: number? } -- cf = ground position and heading; segment = a wall piece's stretched length

local Build = {
	pointer = nil :: Vector3?, -- screen position the ghost follows
	anchor = nil :: Vector3?, -- ground point where the current press started (row drags)
}

local team = 0
local teamState: Instance
local matchState: Instance
local unitsFolder: Instance
local structuresFolder: Instance
local blockers: { Instance } = {}
local structureParams = RaycastParams.new()

local ghostFolder: Folder
local ghosts: { Ghost } = {}
local label: BillboardGui
local labelText: TextLabel
local firstMark: Highlight -- the post a wall starts from
local hoverMark: Highlight
local first: BasePart?

local function flat(p: Vector3): Vector3
	return Vector3.new(p.X, 0, p.Z)
end

local function flatDist(a: Vector3, b: Vector3): number
	return Vector2.new(a.X - b.X, a.Z - b.Z).Magnitude
end

-- Snapped ground point under a screen position.
function Build.point(screen: Vector3): Vector3?
	local p = Camera.groundAt(screen.X, screen.Y)
	return p and Vector3.new(math.round(p.X / GRID) * GRID, 0, math.round(p.Z / GRID) * GRID)
end

-- True while the current structure keeps build mode on after a placement (wall links chain).
function Build.chains(): boolean
	local def = Game.Structures[BuildMode.current :: string]
	return def ~= nil and def.link == true
end

-- Own Post / Tower under a screen position.
local function postAt(screen: Vector3?): BasePart?
	if not screen then
		return nil
	end
	local ray = workspace.CurrentCamera:ScreenPointToRay(screen.X, screen.Y)
	local hit = workspace:Raycast(ray.Origin, ray.Direction * 1000, structureParams)
	local part: Instance? = hit and hit.Instance
	while part and part.Parent ~= structuresFolder do
		part = part.Parent
	end
	local def = part and Game.Structures[part:GetAttribute("TypeId") :: string]
	return if part and def and def.post and part:GetAttribute("Team") == team then part :: BasePart else nil
end

-- Same footprint rule as Sim's Build handler: nothing within def.radius of another footprint's edge.
local function blocked(def: Game.StructureDef, pos: Vector3): boolean
	for _, folder in blockers do
		for _, part in folder:GetChildren() do
			if part:IsA("BasePart") then
				local typeId = part:GetAttribute("TypeId") :: string
				local other = Game.Structures[typeId]
				local radius = if other then other.radius elseif typeId == "Keep" then Game.Keep.radius else Game.ResourceRadius
				local centre = part.Position
				if other and other.link then -- a wall: nearest point on its span
					local right = part.CFrame.RightVector
					centre += right * math.clamp((pos - centre):Dot(right), -part.Size.X / 2, part.Size.X / 2)
				end
				if flatDist(pos, centre) - radius < def.radius then
					return true
				end
			end
		end
	end
	return false
end

-- True when the team already owns (or is raising) one of a `unique` structure (Barracks).
local function haveOwn(typeId: string): boolean
	for _, part in structuresFolder:GetChildren() do
		if part:GetAttribute("TypeId") == typeId and part:GetAttribute("Team") == team then
			return true
		end
	end
	return false
end

local function allowed(def: Game.StructureDef, pos: Vector3): boolean
	return math.abs(pos.X) <= Game.Map.halfLength
		and math.abs(pos.Z) <= Game.Map.halfWidth
		and flatDist(pos, Game.Teams[3 - team].keep) >= Game.BuildExclusion
		and not blocked(def, pos)
end

-- A wall from the first post to the hovered post (or to the pointer while aiming): one ghost per tile.
local function planLink(typeId: string, def: Game.StructureDef): ({ Spot }, string?)
	local hover = postAt(Build.pointer)
	if first and first.Parent ~= structuresFolder then
		first = nil -- destroyed, or upgraded into a new part
	end
	firstMark.Adornee, hoverMark.Adornee = first, if hover ~= first then hover else nil
	local from = first
	local pointer = Build.pointer
	local aim = pointer and Camera.groundAt(pointer.X, pointer.Y)
	local target = if hover and hover ~= from then hover else nil
	if not from or not (target or aim) then
		return {}, nil
	end
	local a = flat(from.Position)
	local b = if target then flat(target.Position) else aim :: Vector3
	local length = flatDist(a, b)
	if length < 0.5 then
		return {}, nil
	end
	local cost = math.ceil(length * (def.goldPerStud or 0))
	local ok = length <= (def.maxLength or 0) and (teamState:GetAttribute("Gold") :: number? or 0) >= cost
	if ok and target then -- already walled?
		for _, part in structuresFolder:GetChildren() do
			if part:IsA("BasePart") and part:GetAttribute("TypeId") == typeId and flatDist(part.Position, (a + b) / 2) < 0.5 then
				ok = false
			end
		end
	end
	-- as in Sim: lookAt points -Z down the wall; a quarter turn lays the prefab's X along it
	local base = CFrame.lookAt((a + b) / 2, b) * CFrame.Angles(0, math.pi / 2, 0)
	-- as in Sim: ceil(length / segment) pieces, each stretched to length / n so they fill the span exactly
	local n = math.max(1, math.ceil(length / def.size.X - 1e-4))
	local spots: { Spot } = {}
	for i = 1, n do
		spots[i] = { cf = base * CFrame.new((i - (n + 1) / 2) * (length / n), 0, 0), ok = ok, segment = length / n }
	end
	if target then
		spots[1].cmd = { type = "Build", structureType = typeId, fromId = from:GetAttribute("EntityId"), toId = target:GetAttribute("EntityId") }
	end
	return spots, `{math.round(length)} studs - {cost} gold`
end

-- Where the current gesture would build. Also returns the text for the cost label, if any.
local function plan(): ({ Spot }, string?)
	local typeId = BuildMode.current :: string
	local def = Game.Structures[typeId]
	if not def then
		return {}, nil
	end
	if def.link then
		return planLink(typeId, def)
	end
	local p = Build.pointer and Build.point(Build.pointer)
	if not p then
		return {}, nil
	end
	local enemySide = if team == 1 then 1 else -1
	local a = if ROWS[typeId] then Build.anchor else nil
	local points = { a or p }
	local yaw: number? = nil -- nil = the server's default: front (-Z) toward the enemy
	if a then
		local spacing = def.radius * 2
		local n = math.min(ROW_MAX, math.floor(flatDist(a, p) / spacing + 0.5) + 1)
		if n > 1 then
			local dir = (p - a).Unit
			for i = 1, n - 1 do
				points[i + 1] = a + dir * (spacing * i)
			end
			-- Angles(0, yaw, 0): right = (cos, 0, -sin), front = (-sin, 0, -cos). X along the drag,
			-- flipped if needed so the front points at the enemy side.
			if dir.Z * enemySide < 0 then
				dir = -dir
			end
			yaw = math.atan2(-dir.Z, dir.X)
		end
	end
	local heading = CFrame.Angles(0, yaw or -enemySide * math.pi / 2, 0)
	local gold = teamState:GetAttribute("Gold") :: number? or 0
	local spots: { Spot } = {}
	for i, pos in points do
		local ok = gold >= def.gold and allowed(def, pos) and not (def.unique and haveOwn(typeId))
		if ok then
			gold -= def.gold
		end
		spots[i] = { cf = CFrame.new(pos) * heading, ok = ok, cmd = { type = "Build", structureType = typeId, position = pos, yaw = yaw } }
	end
	return spots, if #points > 1 then `{#points} x {def.gold} = {#points * def.gold} gold` else nil
end

-- A translucent copy of the structure's prefab; a plain box of def.size only when there is none.
local function newGhost(typeId: string): Ghost
	local prefab: Instance? = ReplicatedStorage:FindFirstChild("Assets")
	for _, step in { "Models", "Structures", typeId } do
		prefab = prefab and prefab:FindFirstChild(step)
	end
	local root: BasePart
	if prefab and prefab:IsA("BasePart") then
		root = prefab:Clone()
	else
		root = Instance.new("Part")
		root.Size = Game.Structures[typeId].size
		root.Material = Enum.Material.SmoothPlastic
	end
	root.Name = "BuildGhost"
	local ghost: Ghost = { root = root, offsets = {}, sizes = {}, tinted = {}, last = nil, tiltX = 0, tiltZ = 0, spinX = 0, spinZ = 0, segment = nil, fv = Vector3.one }
	for _, d in { root, table.unpack(root:GetDescendants()) } do
		if d:IsA("BasePart") then
			d.Anchored, d.CanCollide, d.CanQuery, d.CanTouch = true, false, false, false
			d.CastShadow = false
			if d ~= root then
				ghost.offsets[d] = root.CFrame:ToObjectSpace(d.CFrame)
			end
			ghost.sizes[d] = d.Size
			if d.Transparency < 1 then -- the prefab's footprint root stays invisible
				d.Transparency = 0.5
				table.insert(ghost.tinted, d)
			end
		end
	end
	return ghost
end

local function clear()
	for _, ghost in ghosts do
		ghost.root:Destroy()
	end
	table.clear(ghosts)
	first = nil
	firstMark.Adornee, hoverMark.Adornee = nil, nil
	label.Enabled = false
end

-- One spring step of a damped pendulum lean (angle a, angular velocity w) toward `target`.
local function spring(a: number, w: number, target: number, dt: number): (number, number)
	w += (SWAY_FREQ * SWAY_FREQ * (target - a) - 2 * SWAY_DAMP * SWAY_FREQ * w) * dt
	return a + w * dt, w
end

-- Pivot the ghost about its top: tilt against the pointer's ground velocity, then settle.
local function sway(ghost: Ghost, cf: CFrame, dt: number): CFrame
	local pos = cf.Position
	local vx, vz = 0, 0
	if ghost.last and dt > 0 then
		vx, vz = (pos.X - ghost.last.X) / dt, (pos.Z - ghost.last.Z) / dt
	end
	ghost.last = pos
	local targetZ = math.clamp(-vx * SWAY_GAIN, -SWAY_MAX, SWAY_MAX) -- lag behind in x: lean about Z
	local targetX = math.clamp(vz * SWAY_GAIN, -SWAY_MAX, SWAY_MAX)
	local sub = math.min(dt, 1 / 30)
	ghost.tiltZ, ghost.spinZ = spring(ghost.tiltZ, ghost.spinZ, targetZ, sub)
	ghost.tiltX, ghost.spinX = spring(ghost.tiltX, ghost.spinX, targetX, sub)
	local top = pos + Vector3.new(0, ghost.root.Size.Y / 2, 0)
	return CFrame.new(top) * CFrame.Angles(ghost.tiltX, 0, ghost.tiltZ) * CFrame.new(-top) * cf
end

local function step(dt: number)
	if not BuildMode.current then
		return
	end
	if matchState:GetAttribute("Winner") ~= nil then
		BuildMode.set(nil) -- Changed clears the ghosts
		return
	end
	local spots, text = plan()
	for i, spot in spots do
		local ghost = ghosts[i]
		if not ghost then
			ghost = newGhost(BuildMode.current :: string)
			ghosts[i] = ghost
		end
		if spot.segment ~= ghost.segment then -- stretch the piece along its X to its share of the span
			ghost.segment = spot.segment
			local f = if spot.segment then spot.segment / ghost.sizes[ghost.root].X else 1
			ghost.fv = Vector3.new(f, 1, 1)
			for part, size in ghost.sizes do
				part.Size = size * ghost.fv
			end
		end
		local cf = sway(ghost, spot.cf * CFrame.new(0, ghost.root.Size.Y / 2, 0), dt)
		ghost.root.CFrame = cf
		for part, offset in ghost.offsets do
			part.CFrame = cf * (CFrame.new(offset.Position * ghost.fv) * offset.Rotation)
		end
		if ghost.ok ~= spot.ok then
			ghost.ok = spot.ok
			for _, part in ghost.tinted do
				part.Color = if spot.ok then LEGAL else ILLEGAL
			end
		end
		ghost.root.Parent = ghostFolder
	end
	for i = #spots + 1, #ghosts do
		ghosts[i].root.Parent = nil
	end
	local last = spots[#spots]
	label.Enabled = text ~= nil
	if text and last then
		label.Adornee = ghosts[#spots].root
		labelText.Text = text
		labelText.TextColor3 = if last.ok then PARCHMENT else ILLEGAL
	end
end

-- Selected own miners (their choice: a new job replaces what they do, Shift queues it). With none selected, ONE miner
-- does all the building: the one already building, else the last builder, else any free miner. The returned flag says to
-- queue the job behind that miner's current one; the rest keep mining.
local lastBuilder = 0
local function builders(): ({ number }, boolean)
	local miners = Orders.split(Orders.ownUnits(team))
	if #miners > 0 then
		return miners, false
	end
	local free: number? = nil
	for _, unit in unitsFolder:GetChildren() do
		local def = UnitDefs[unit:GetAttribute("TypeId") :: string]
		local state = unit:GetAttribute("State")
		if unit:GetAttribute("Team") == team and def and def.role == "Miner" and state ~= "Dead" and state ~= "Garrisoned" then
			local id = unit:GetAttribute("EntityId") :: number
			if unit:GetAttribute("Building") then
				lastBuilder = id
				return { id }, true -- already on a site: this job joins its queue
			elseif id == lastBuilder then
				return { id }, false -- the same hands as last time
			end
			free = free or id
		end
	end
	if free then
		lastBuilder = free
		return { free }, false
	end
	return {}, false
end

-- Acts on a click / tap release. Returns how many Build commands were sent.
function Build.place(): number
	local spots = plan()
	Build.anchor = nil
	local cmds = {}
	for _, spot in spots do
		if spot.ok and spot.cmd then
			table.insert(cmds, spot.cmd)
		end
	end
	if Build.chains() then
		local hover = postAt(Build.pointer)
		if #cmds > 0 or not first then
			first = hover or first -- start a line, or chain on from the post just walled to
		elseif hover == first then
			first = nil -- click the first post again to let go of it
		end
	end
	local miners, busy = builders()
	local shift = UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) or UserInputService:IsKeyDown(Enum.KeyCode.RightShift)
	for i, cmd in cmds do
		-- the crew raises a row piece by piece: the first job replaces what they were doing (Shift
		-- queues it behind their current jobs instead), every later piece queues behind it
		cmd.unitIds = miners
		cmd.queue = shift or i > 1 or busy
		Net.Command:FireServer(cmd)
		OrderLog.push(cmd) -- path lines
	end
	return #cmds
end

function Build.start(localTeam: number)
	team = localTeam
	matchState = ReplicatedStorage:WaitForChild("MatchState")
	teamState = matchState:WaitForChild("Team" .. team)
	unitsFolder = workspace:WaitForChild("Units")
	structuresFolder = workspace:WaitForChild("Structures")
	blockers = { structuresFolder, workspace:WaitForChild("Resources") }
	structureParams.FilterType = Enum.RaycastFilterType.Include
	structureParams.FilterDescendantsInstances = { structuresFolder }

	ghostFolder = Instance.new("Folder")
	ghostFolder.Name = "BuildGhosts"
	ghostFolder.Parent = workspace
	firstMark, hoverMark = Instance.new("Highlight"), Instance.new("Highlight")
	for _, mark in { firstMark, hoverMark } do
		mark.FillColor, mark.OutlineColor = PARCHMENT, PARCHMENT
		mark.FillTransparency = if mark == firstMark then 0.5 else 0.8
		mark.Parent = ghostFolder
	end

	label = Instance.new("BillboardGui")
	label.Name = "BuildCost"
	label.Size = UDim2.fromOffset(220, 28)
	label.StudsOffsetWorldSpace = Vector3.new(0, 5, 0)
	label.AlwaysOnTop = true
	label.Enabled = false
	label.ResetOnSpawn = false
	labelText = Instance.new("TextLabel")
	labelText.Size = UDim2.fromScale(1, 1)
	labelText.BackgroundTransparency = 1
	labelText.Font = Enum.Font.GothamBold
	labelText.TextSize = 18
	labelText.TextStrokeTransparency = 0.3
	labelText.Parent = label
	label.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

	BuildMode.Changed:Connect(function()
		Build.anchor = nil
		if UserInputService.PreferredInput == Enum.PreferredInput.Touch then
			Build.pointer = nil -- no hover on touch: the ghost shows where the next finger lands
		end
		clear() -- ghosts are per structure type
	end)
	RunService.RenderStepped:Connect(step)
end

return Build
