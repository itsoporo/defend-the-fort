-- Structure placement: footprint ghosts under the pointer while BuildMode.current is set, and the
-- Build commands. The Input controller feeds `pointer` / `anchor` and calls place() on release.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Game = require(ReplicatedStorage.Shared.Config.Game)
local Net = require(ReplicatedStorage.Shared.Net)
local UnitDefs = require(ReplicatedStorage.Shared.Config.Units).Defs
local BuildMode = require(script.Parent.Parent.BuildMode)
local Camera = require(script.Parent.Camera)
local Orders = require(script.Parent.Orders)

local GRID = 2
local LINE_SPACING, LINE_MAX = 4, 12 -- wall drag
local LEGAL, ILLEGAL = Color3.fromRGB(110, 220, 120), Color3.fromRGB(230, 80, 70)

local Build = {
	pointer = nil :: Vector3?, -- screen position the ghost follows
	anchor = nil :: Vector3?, -- ground point where a wall drag started
}

local team = 0
local teamState: Instance
local unitsFolder: Instance
local blockers: { Instance } = {}
local ghosts: { Part } = {}

local function flatDist(a: Vector3, b: Vector3): number
	return Vector2.new(a.X - b.X, a.Z - b.Z).Magnitude
end

-- Snapped ground point under a screen position.
function Build.point(screen: Vector3): Vector3?
	local p = Camera.groundAt(screen.X, screen.Y)
	return p and Vector3.new(math.round(p.X / GRID) * GRID, 0, math.round(p.Z / GRID) * GRID)
end

-- Same rules as Sim's Build handler (gold is passed in so a line can spend it segment by segment).
local function legal(def, pos: Vector3, gold: number): boolean
	if gold < def.gold or math.abs(pos.X) > Game.Map.halfLength or math.abs(pos.Z) > Game.Map.halfWidth then
		return false
	end
	if flatDist(pos, Game.Teams[3 - team].keep) < Game.BuildExclusion then
		return false
	end
	for _, folder in blockers do
		for _, part in folder:GetChildren() do
			if part:IsA("BasePart") and flatDist(pos, part.Position) < math.max(part.Size.X, part.Size.Z) / 2 + def.radius then
				return false
			end
		end
	end
	return true
end

-- Where the current gesture would build, each with its legality.
local function plan(): ({ Vector3 }, { boolean }, any)
	local def = Game.Structures[BuildMode.current :: string]
	local p = Build.pointer and Build.point(Build.pointer)
	local points, ok = {}, {}
	if not def or not p then
		return points, ok, def
	end
	local a = Build.anchor
	local count = if a then math.min(LINE_MAX, math.round(flatDist(a, p) / LINE_SPACING) + 1) else 1
	if a and count > 1 then
		local step = (p - a).Unit * LINE_SPACING
		for i = 0, count - 1 do
			table.insert(points, a + step * i)
		end
	else
		points[1] = a or p
	end
	local gold = teamState:GetAttribute("Gold") or 0
	for i, pos in points do
		ok[i] = legal(def, pos, gold)
		if ok[i] then
			gold -= def.gold
		end
	end
	return points, ok, def
end

local function hide(from: number)
	for i = from, #ghosts do
		ghosts[i].Parent = nil
	end
end

local function step()
	if not BuildMode.current then
		return
	end
	if teamState.Parent:GetAttribute("Winner") ~= nil then
		BuildMode.set(nil) -- Changed hides the ghosts
		return
	end
	local points, ok, def = plan()
	for i, pos in points do
		local ghost = ghosts[i]
		if not ghost then
			ghost = Instance.new("Part")
			ghost.Name = "BuildGhost"
			ghost.Anchored, ghost.CanCollide, ghost.CanQuery, ghost.CanTouch = true, false, false, false
			ghost.CastShadow = false
			ghost.Material = Enum.Material.SmoothPlastic
			ghost.Transparency = 0.55
			ghosts[i] = ghost
		end
		ghost.Size = def.size
		ghost.Position = pos + Vector3.new(0, def.size.Y / 2, 0)
		ghost.Color = if ok[i] then LEGAL else ILLEGAL
		ghost.Parent = workspace
	end
	hide(#points + 1)
end

-- Selected own miners, else the one own miner nearest to `pos`.
local function builders(pos: Vector3): { number }
	local miners = Orders.split(Orders.ownUnits(team))
	if #miners > 0 then
		return miners
	end
	local best, bestDist = nil, math.huge
	for _, unit in unitsFolder:GetChildren() do
		local def = UnitDefs[unit:GetAttribute("TypeId")]
		local state = unit:GetAttribute("State")
		if unit:IsA("BasePart") and unit:GetAttribute("Team") == team and def and def.role == "Miner" and state ~= "Dead" and state ~= "Garrisoned" then
			local d = flatDist(pos, unit.Position)
			if d < bestDist then
				best, bestDist = unit:GetAttribute("EntityId"), d
			end
		end
	end
	return { best }
end

-- Sends one Build per legal planned point. Returns how many were sent.
function Build.place(): number
	local points, ok = plan()
	local sent = 0
	for i, pos in points do
		if ok[i] then
			Net.Command:FireServer({ type = "Build", structureType = BuildMode.current, position = pos, unitIds = builders(pos) })
			sent += 1
		end
	end
	Build.anchor = nil
	return sent
end

function Build.start(localTeam: number)
	team = localTeam
	teamState = ReplicatedStorage:WaitForChild("MatchState"):WaitForChild("Team" .. team)
	unitsFolder = workspace:WaitForChild("Units")
	blockers = { workspace:WaitForChild("Structures"), workspace:WaitForChild("Resources") }
	BuildMode.Changed:Connect(function(current)
		Build.anchor = nil
		if UserInputService.PreferredInput == Enum.PreferredInput.Touch then
			Build.pointer = nil -- no hover on touch: the ghost shows where the next finger lands
		end
		if not current then
			hide(1)
		end
	end)
	RunService.RenderStepped:Connect(step)
end

return Build
