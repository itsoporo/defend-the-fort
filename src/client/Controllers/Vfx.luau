--!strict
-- Combat feedback: arrow volleys, melee sparks, death puffs, mining glints, power stubs.
-- Inputs are the contract's events and attributes only (docs/CONTRACTS.md). No sound here.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared.Net)
local Units = require(Shared.Config.Units)
local Flipbook = require(script.Parent.Parent.Vfx.Flipbook)

local MAX_ARROWS = 80 -- flying at once; extra volleys are not drawn
local MAX_PER_VOLLEY = 12
local PARKED = CFrame.new(0, -500, 0)
local UP = Vector3.yAxis
local DEFS = Units.Defs :: { [string]: { ranged: boolean? } }

type Arrow = { part: Part, from: Vector3, to: Vector3, t0: number, time: number, arc: number, spark: boolean }

local arrows: { Arrow } = {}
local freeParts: { Part } = {}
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

local function onProjectile(d: any)
	local structures = Workspace:FindFirstChild("Structures")
	local fromKeep = structures ~= nil and structures:FindFirstChild(tostring(d.from)) ~= nil
	local from: Vector3 = d.fromPos + UP * (if fromKeep then 16 else 2)
	local to: Vector3 = d.toPos + UP * 1.5
	if not (Flipbook.visible(from) or Flipbook.visible(to)) then
		return
	end
	local distance = (to - from).Magnitude
	local now = os.clock()
	for n = 1, math.min(d.count or 1, MAX_PER_VOLLEY) do
		if #arrows >= MAX_ARROWS then
			break
		end
		-- the first arrow flies true, the rest fan out a little
		local spread = if n == 1 then Vector3.zero else Vector3.new(rng:NextNumber(-1.5, 1.5), 0, rng:NextNumber(-1.5, 1.5))
		table.insert(arrows, {
			part = table.remove(freeParts) or arrowPart(),
			from = from + spread * 0.3,
			to = to + spread,
			t0 = now,
			time = math.max(d.time or 0.1, 0.05),
			arc = distance * rng:NextNumber(0.1, 0.16),
			spark = n == 1, -- one impact per volley
		})
	end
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
			table.insert(freeParts, a.part)
			if a.spark then
				Flipbook.emit("impact_spark", a.to)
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

local function watchUnit(unit: Instance)
	if not unit:IsA("BasePart") then
		return
	end
	-- the connection dies with the part when the server destroys it
	unit:GetAttributeChangedSignal("AttackTick"):Connect(function()
		local def = DEFS[unit:GetAttribute("TypeId") :: string]
		if def and not def.ranged then
			Flipbook.emit("impact_spark", unit.Position + unit.CFrame.LookVector * 1.8 + UP * 0.4)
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
		elseif name == "Death" then
			Flipbook.emit("dust_puff", data.position + UP, { scale = if data.kind == "Structure" then 5 else 1 })
		end
	end)
	RunService.PreRender:Connect(stepArrows)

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
