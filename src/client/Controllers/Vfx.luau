--!strict
-- Combat feedback: arrow volleys, caster bolts and heals, melee sparks, death puffs, mining glints, power stubs.
-- Inputs are the contract's events and attributes only (docs/CONTRACTS.md). No sound here.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared.Net)
local Units = require(Shared.Config.Units)
local Flipbook = require(script.Parent.Parent.Vfx.Flipbook)
local Hits = require(script.Parent.Parent.Vfx.Hits)
local Destruction = require(script.Parent.Parent.Vfx.Destruction)
local Stuck = require(script.Parent.Parent.Vfx.Stuck)
local Shake = require(script.Parent.Parent.Vfx.Shake)
local UnitRenderer = require(script.Parent.UnitRenderer)
local Placement = require(script.Parent.Parent.Vfx.Placement)
local StructureArchers = require(script.Parent.Parent.Render.StructureArchers)

local MAX_ARROWS = 80 -- flying at once; extra volleys are not drawn
local MAX_PER_VOLLEY = 12
local PARKED = CFrame.new(0, -500, 0)
local UP = Vector3.yAxis
local DEFS = Units.Defs :: { [string]: { ranged: boolean?, bolt: string?, heal: number?, splash: number? } }
local rgb = Color3.fromRGB

-- Shrine casters. A bolt is a glowing orb on a low arc that bursts where it lands:
-- { effect, scale, tint, height above the ground }.
-- Kept small so melee stays readable: the ring (14-stud sheet x 0.4) marks roughly the 4-stud splash.
local BOLTS: { [string]: { color: Color3, burst: { { any } } } } = {
	Bolt = { color = rgb(255, 240, 180), burst = { { "arcane_ring", 0.4, rgb(255, 214, 110), 0.1 }, { "crystal_glint", 1.2, rgb(255, 250, 220), 0.9 } } },
	Hex = { color = rgb(150, 235, 80), burst = { { "arcane_ring", 0.4, rgb(120, 220, 60), 0.1 }, { "crystal_glint", 1.2, rgb(150, 255, 90), 0.9 } } },
}
local HEAL_COLOR, DRAIN_COLOR = rgb(150, 255, 180), rgb(255, 50, 70)
local CAST_COLOR = { -- the glow at the staff head on each cast, matching UnitLooks' orbs
	Lumen = rgb(255, 244, 190), Mender = HEAL_COLOR, Hexer = rgb(140, 230, 70), Leech = DRAIN_COLOR,
} :: { [string]: Color3 }

type Arrow = { part: Part, from: Vector3, to: Vector3, t0: number, time: number, arc: number, spark: boolean, bolt: string?, target: number? }

local arrows: { Arrow } = {}
local freeParts: { Part } = {}
local freeOrbs: { Part } = {}
local moveParts: { BasePart } = {}
local moveCFrames: { CFrame } = {}
local rng = Random.new()

local function arrowPart(): Part
	local part = Instance.new("Part")
	part.Name = "Arrow"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Size = Vector3.new(0.15, 0.15, 1.8)
	part.Color = Color3.fromRGB(226, 208, 170)
	part.Material = Enum.Material.SmoothPlastic
	part.CFrame = PARKED
	part.Parent = Workspace
	return part
end

local function orbPart(): Part
	local part = arrowPart()
	part.Name = "Bolt"
	part.Shape = Enum.PartType.Ball
	part.Size = Vector3.one * 0.7
	part.Material = Enum.Material.Neon
	return part
end

local function onProjectile(d: any)
	local structures = Workspace:FindFirstChild("Structures")
	local fromKeep = structures ~= nil and structures:FindFirstChild(tostring(d.from)) ~= nil
	local hands = if d.kind == "Arrow" then StructureArchers.volley(d.from, d.toPos) else nil -- archers on the structure loose the arrows
	local from: Vector3 = if hands then hands[1] else d.fromPos + UP * (if fromKeep then 16 else 2)
	local to: Vector3 = d.toPos + UP * 1.5
	if not (Flipbook.visible(from) or Flipbook.visible(to)) then
		return
	end
	local distance = (to - from).Magnitude
	local now = os.clock()
	local bolt = BOLTS[d.kind]
	if bolt then
		if #arrows < MAX_ARROWS then
			local orb = table.remove(freeOrbs) or orbPart()
			orb.Color = bolt.color
			table.insert(arrows, {
				part = orb, from = from, to = to, t0 = now, time = math.max(d.time or 0.1, 0.05),
				arc = distance * 0.08, spark = true, bolt = d.kind,
			})
		end
		return
	end
	for n = 1, math.min(d.count or 1, MAX_PER_VOLLEY) do
		if #arrows >= MAX_ARROWS then
			break
		end
		-- the first arrow flies true, the rest fan out a little
		local spread = if n == 1 then Vector3.zero else Vector3.new(rng:NextNumber(-1.5, 1.5), 0, rng:NextNumber(-1.5, 1.5))
		table.insert(arrows, {
			part = table.remove(freeParts) or arrowPart(),
			from = if hands then hands[(n - 1) % #hands + 1] else from + spread * 0.3,
			to = to + spread,
			t0 = now,
			time = math.max(d.time or 0.1, 0.05),
			arc = distance * rng:NextNumber(0.1, 0.16),
			spark = n == 1, -- one impact per volley
			target = d.to,
		})
	end
end

-- An arrow that lands stays embedded in the unit or structure it was shot at (Vfx/Stuck). False = no target to hold it.
local function stickArrow(a: Arrow): boolean
	local id = a.target
	if not id then
		return false
	end
	local owner: Instance? = nil
	local parts: { BasePart }? = nil
	local units = Workspace:FindFirstChild("Units")
	owner = units and units:FindFirstChild(tostring(id))
	if owner then
		parts = UnitRenderer.rigParts(owner)
	else
		local structures = Workspace:FindFirstChild("Structures")
		owner = structures and structures:FindFirstChild(tostring(id))
		parts = if owner and owner:IsA("BasePart") then Stuck.visibleParts(owner) else nil
	end
	if not parts or not owner or not owner:IsA("BasePart") then
		return false
	end
	return Stuck.stick(a.part, owner :: BasePart, parts, (a.to - a.from) - UP * (a.arc * 4)) -- the flight direction at the end
end

local function stepArrows()
	if #arrows == 0 then
		return
	end
	local now = os.clock()
	table.clear(moveParts)
	table.clear(moveCFrames)
	local i = 1
	while i <= #arrows do
		local a = arrows[i]
		local k = (now - a.t0) / a.time
		table.insert(moveParts, a.part)
		if k >= 1 then
			table.insert(moveCFrames, PARKED) -- parked, not reparented: cheaper than Parent churn
			local bolt = a.bolt and BOLTS[a.bolt]
			if bolt then
				table.insert(freeOrbs, a.part)
				local ground = a.to - UP * 1.5
				for _, fx in bolt.burst do
					Flipbook.emit(fx[1], ground + UP * fx[4], { scale = fx[2], color = fx[3], transparency = 0.35 })
				end
			else
				if not stickArrow(a) then
					table.insert(freeParts, a.part)
				end
				if a.spark then
					Flipbook.emit("impact_spark", a.to)
					Hits.arrow(a.to)
				end
			end
			arrows[i] = arrows[#arrows]
			arrows[#arrows] = nil
		else
			local position = a.from:Lerp(a.to, k) + UP * (a.arc * 4 * k * (1 - k))
			local velocity = (a.to - a.from) + UP * (a.arc * 4 * (1 - 2 * k))
			table.insert(moveCFrames, CFrame.lookAlong(position, velocity))
			i += 1
		end
	end
	Workspace:BulkMoveTo(moveParts, moveCFrames, Enum.BulkMoveMode.FireCFrameChanged)
end

-- At most one small hit effect per 6-stud patch of ground every 0.15 s, so a big melee stays legible.
local lastHit: { [number]: number } = {}
local function crowded(pos: Vector3): boolean
	local key = math.floor(pos.X / 6) * 4096 + math.floor(pos.Z / 6)
	local now = os.clock()
	if now - (lastHit[key] or 0) < 0.15 then
		return true
	end
	lastHit[key] = now
	return false
end

local function unitPos(id: number?): Vector3?
	local units = Workspace:FindFirstChild("Units")
	local part = units and id and units:FindFirstChild(tostring(id))
	return if part and part:IsA("BasePart") then part.Position else nil
end

-- A healer's cast: a faint link from the staff (or the last ally in a chain) to the healed ally and
-- motes on it. A Leech's link runs from its victim to itself, in blood red.
local function onHeal(d: any)
	local to, from = unitPos(d.to), unitPos(d.from)
	local color = if d.drain then DRAIN_COLOR else HEAL_COLOR
	if d.drain then
		local victim = unitPos(d.drain)
		if victim and from then
			Flipbook.beam(victim + UP * 0.3, from + UP * 1.6, DRAIN_COLOR, 0.45)
			Flipbook.emit("crystal_glint", victim + UP * 0.3, { scale = 0.5, color = DRAIN_COLOR })
		end
	elseif to and from then
		Flipbook.beam(from + UP * 1.6, to + UP * 0.3, color, 0.4)
	end
	if to and (d.amount or 0) > 0 then
		Flipbook.emit("heal_motes", to, { scale = 0.3, color = color, transparency = 0.2 })
	end
end

local function watchUnit(unit: Instance)
	if not unit:IsA("BasePart") then
		return
	end
	-- the connection dies with the part when the server destroys it
	unit:GetAttributeChangedSignal("AttackTick"):Connect(function()
		local typeId = unit:GetAttribute("TypeId") :: string
		local def = DEFS[typeId]
		if def and (def.bolt or def.heal) then -- a flare at the staff head
			Flipbook.emit("crystal_glint", unit.Position + unit.CFrame.LookVector * 1 + UP * 2, { scale = 0.5, color = CAST_COLOR[typeId] })
		elseif def and not def.ranged then
			local tip = unit.Position + unit.CFrame.LookVector * 1.4 + UP * 0.4
			if not crowded(tip) then -- a small spark at the weapon tip, never a screenful
				Flipbook.emit("impact_spark", tip, { scale = 0.33, life = 0.25 })
			end
		end
	end)
end

local POWERS: { [string]: { effect: string, radius: number, warn: number, color: Color3 } } = {
	Stormcall = { effect = "lightning_strike", radius = 6, warn = 0.8, color = Color3.fromRGB(130, 190, 255) },
	Emberfall = { effect = "fire_burst", radius = 11, warn = 1.2, color = Color3.fromRGB(255, 130, 50) },
}

local Vfx = {}

-- Stub for the Overseer powers: warning ring on the ground, then the strike. Visual only.
function Vfx.playPower(name: string, position: Vector3)
	local power = POWERS[name]
	if not power then
		warn(`[Vfx] unknown power "{name}"`)
		return
	end
	Flipbook.ring(position, power.radius, power.warn, power.color)
	task.delay(power.warn, function()
		Flipbook.emit(power.effect, position, { always = true })
	end)
end

function Vfx.start()
	Net.Event.OnClientEvent:Connect(function(name: string, data: any)
		if name == "Projectile" then
			onProjectile(data)
		elseif name == "Heal" then
			onHeal(data)
		elseif name == "Death" then
			if data.kind == "Structure" then -- shake, then crumble with debris, dust and a puff (Vfx/Destruction)
				local structures = Workspace:FindFirstChild("Structures")
				local hitRoot = structures and structures:FindFirstChild(tostring(data.id))
				if hitRoot and hitRoot:IsA("BasePart") then
					Shake.cancel(hitRoot) -- a hit shake in progress: parts back at rest before the collapse captures them
				end
				Destruction.collapse(data)
			else
				local units = Workspace:FindFirstChild("Units")
				local root = units and units:FindFirstChild(tostring(data.id))
				local at = if root and root:IsA("BasePart") then root.Position else data.position -- a flier dies where it hovers
				Hits.death(at, if root and root:IsA("BasePart") then root else nil, data.typeId)
				if not crowded(data.position) then
					Flipbook.emit("dust_puff", data.position + UP * 0.5, { scale = 0.28, transparency = 0.5 })
				end
			end
		end
	end)
	Stuck.init(freeParts)
	RunService.PreRender:Connect(stepArrows)
	Placement.start()

	local units = Workspace:WaitForChild("Units")
	units.ChildAdded:Connect(watchUnit)
	for _, unit in units:GetChildren() do
		watchUnit(unit)
	end

	-- miners: an occasional glint where the pick lands
	while true do
		task.wait(0.5)
		for _, unit in units:GetChildren() do
			if unit:IsA("BasePart") and unit:GetAttribute("State") == "Gather" and rng:NextNumber() < 0.35 then
				local jitter = Vector3.new(rng:NextNumber(-0.5, 0.5), rng:NextNumber(0, 1), rng:NextNumber(-0.5, 0.5))
				Flipbook.emit("crystal_glint", unit.Position + unit.CFrame.LookVector * 1.6 + jitter)
			end
		end
	end
end

return Vfx
