--!strict
-- Fog of war (client only: the server and the AI see everything; Config/Game `Fog` / `Vision`, docs/CONTRACTS.md "Fog of war").
-- A coarse grid over the map. The local team's units and structures reveal discs of it every 1 / rate s. A square is
--   0 visible (clear), 1 explored (seen before, light gray), 2 unexplored (dense gray).
-- Drawn as a few merged rectangles twice: flat translucent Parts in the world (no collision, no queries, so clicks and
-- raycasts go through) and pooled copies of the baked `Hud.Templates.MinimapFog` on the minimap's baked `Map.Fog` frame.
-- Other code reads the CLIENT-SIDE attribute `Fog` that this sets on enemy / Wildkin parts: nil = seen right now, 1 = in an
-- explored square out of sight, 2 = in an unexplored square. Units with a `Fog` are hidden and not pickable (UnitRenderer,
-- Input, Hud); structures are hidden only at 2 (last seen once explored) and show no live state at 1.
-- Spectators, the post-match view and `Game.Fog.enabled = false` see everything.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config")
local Game = require(Config:WaitForChild("Game"))
local UnitDefs = require(Config:WaitForChild("Units")).Defs

type Rect = { i: number, j: number, w: number, h: number, s: number } -- 1-based cell column / row, size in cells, state

local Fog = {}

function Fog.start()
	local cfg, vision = Game.Fog, Game.Vision
	if not cfg.enabled then
		return
	end
	local player = Players.LocalPlayer
	while player:GetAttribute("Team") == nil do
		player:GetAttributeChangedSignal("Team"):Wait()
	end
	local team = player:GetAttribute("Team")
	if team ~= 1 and team ~= 2 then
		return -- spectators see everything
	end

	local matchState = ReplicatedStorage:WaitForChild("MatchState")
	if matchState:GetAttribute("Fog") == false then
		return -- the menu switched fog of war off (Config/Match.fog); it is purely a client view
	end
	local unitsFolder, structuresFolder = Workspace:WaitForChild("Units"), Workspace:WaitForChild("Structures")

	local L, Z, cell = Game.Map.halfLength, Game.Map.halfWidth, cfg.cell
	local W, H = math.ceil(2 * L / cell), math.ceil(2 * Z / cell)
	local N = W * H
	local seen: { number } = table.create(N, 0) -- stamp of the last tick that saw the square
	local explored: { boolean } = table.create(N, false)
	local state: { number } = table.create(N, 2) -- what is drawn now
	local done: { boolean } = table.create(N, false) -- scratch for the rectangle merge
	local stamp = 0

	-- World plane: pooled Parts in one folder.
	local folder = Instance.new("Folder")
	folder.Name = "FogOfWar"
	folder.Parent = Workspace
	local parts: { Part } = {}
	local alpha = { [1] = cfg.alphaExplored, [2] = cfg.alphaUnexplored }
	local blockColor = { [1] = cfg.color, [2] = cfg.colorDeep }
	-- What the WORLD draws: `state`, except the first `smokeCells` squares of fog beside clear ground, which are 3 (smoke particles
	-- instead of blocks: no hard line where the fog starts). The minimap keeps drawing `state`.
	local wstate: { number } = table.create(N, 2)
	local smokeParts: { Part } = {}

	-- Minimap: baked container + template (tools/studio/bake_fog.luau); skipped with a warning when they are not baked yet.
	local mapFog: Frame? = nil
	local template: Frame? = nil
	local frames: { Frame } = {}
	task.spawn(function()
		local hud = player:WaitForChild("PlayerGui"):WaitForChild("Hud")
		local container = (hud :: any):WaitForChild("MainFrame"):WaitForChild("Minimap"):WaitForChild("Map"):WaitForChild("Fog", 15)
		local tpl = (hud :: any):WaitForChild("Templates"):WaitForChild("MinimapFog", 15)
		if container and tpl then
			mapFog, template = container :: Frame, tpl :: Frame
			state = table.create(N, -1) -- force a redraw into the minimap
		else
			warn("[Fog] Hud.MainFrame.Minimap.Map.Fog / Templates.MinimapFog missing: run tools/studio/bake_fog.luau (minimap fog off)")
		end
	end)

	local function cellOf(x: number, z: number): number
		local i = math.clamp(math.floor((x + L) / cell) + 1, 1, W)
		local j = math.clamp(math.floor((z + Z) / cell) + 1, 1, H)
		return (j - 1) * W + i
	end

	-- Marks the squares whose centre lies within r studs of (x, z) as seen and explored (one span per row).
	local function reveal(x: number, z: number, r: number)
		local ci, cj, rc = (x + L) / cell, (z + Z) / cell, r / cell
		for j = math.max(1, math.floor(cj - rc) + 1), math.min(H, math.floor(cj + rc) + 1) do
			local rem = rc * rc - (j - 0.5 - cj) ^ 2
			if rem >= 0 then
				local dx = math.sqrt(rem)
				local base = (j - 1) * W
				for i = math.max(1, math.ceil(ci - dx + 0.5)), math.min(W, math.floor(ci + dx + 0.5)) do
					seen[base + i] = stamp
					explored[base + i] = true
				end
			end
		end
	end

	local unitRadius: { [string]: number } = {}
	local function radiusOfUnit(typeId: string): number
		local r = unitRadius[typeId]
		if not r then
			local def = UnitDefs[typeId]
			r = if def and def.flying then vision.flyer elseif def and (def.ranged or def.bolt) then vision.ranged else vision.unit
			unitRadius[typeId] = r
		end
		return r
	end

	-- Greedy merge of the non-clear squares into rectangles of one state.
	local function rectangles(grid: { number }): { Rect }
		local out: { Rect } = {}
		table.clear(done)
		for j = 1, H do
			for i = 1, W do
				local idx = (j - 1) * W + i
				local s = grid[idx]
				if s == 0 or done[idx] then
					continue
				end
				local w = 1
				while i + w <= W and grid[idx + w] == s and not done[idx + w] do
					w += 1
				end
				local h = 1
				while j + h <= H do
					local row, ok = (j + h - 1) * W + i, true
					for k = 0, w - 1 do
						if grid[row + k] ~= s or done[row + k] then
							ok = false
							break
						end
					end
					if not ok then
						break
					end
					h += 1
				end
				for dj = 0, h - 1 do
					for di = 0, w - 1 do
						done[(j + dj - 1) * W + i + di] = true
					end
				end
				table.insert(out, { i = i, j = j, w = w, h = h, s = s })
			end
		end
		return out
	end

	local function newPart(): Part
		local p = Instance.new("Part")
		p.Name = "Fog"
		p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow, p.Locked = true, false, false, false, false, true
		p.Material = Enum.Material.SmoothPlastic
		p.Color = cfg.color
		return p
	end

	-- An invisible box that breathes gray smoke from its volume: the soft front of the fog.
	local function newSmoke(): Part
		local p = newPart()
		p.Name = "FogSmoke"
		p.Transparency = 1
		local e = Instance.new("ParticleEmitter")
		e.Texture = "rbxasset://textures/particles/smoke_main.dds"
		e.Color = ColorSequence.new(cfg.color)
		e.LightEmission, e.LightInfluence, e.Drag = 0, 0.6, 1
		e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 9), NumberSequenceKeypoint.new(1, 15) })
		e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.25, 0.45), NumberSequenceKeypoint.new(0.75, 0.55), NumberSequenceKeypoint.new(1, 1) })
		e.Lifetime = NumberRange.new(3, 5)
		e.Speed = NumberRange.new(0.2, 0.9)
		e.Rotation, e.RotSpeed = NumberRange.new(0, 360), NumberRange.new(-12, 12)
		e.EmissionDirection = Enum.NormalId.Top
		e.Shape, e.ShapeStyle, e.ShapeInOut = Enum.ParticleEmitterShape.Box, Enum.ParticleEmitterShapeStyle.Volume, Enum.ParticleEmitterShapeInOut.InAndOut
		e.Rate = 0
		e.Parent = p
		return p
	end

	local function draw(rects: { Rect }, mapRects: { Rect })
		local nb, ns = 0, 0
		for _, r in rects do
			local x0, z0 = -L + (r.i - 1) * cell, -Z + (r.j - 1) * cell
			local size = Vector3.new(r.w * cell, cfg.thickness, r.h * cell)
			local pos = Vector3.new(x0 + r.w * cell / 2, cfg.height + cfg.thickness / 2, z0 + r.h * cell / 2)
			if r.s == 3 then
				ns += 1
				local p = smokeParts[ns]
				if not p then
					p = newSmoke()
					smokeParts[ns] = p
				end
				p.Size, p.Position = size, pos
				;(p:FindFirstChildOfClass("ParticleEmitter") :: ParticleEmitter).Rate = r.w * r.h * 1.2 -- ~1 puff a second per square
				if p.Parent ~= folder then
					p.Parent = folder
				end
			else
				nb += 1
				local p = parts[nb]
				if not p then
					p = newPart()
					parts[nb] = p
				end
				p.Size, p.Position = size, pos
				p.Color = blockColor[r.s]
				p.Transparency = 1 - alpha[r.s]
				if p.Parent ~= folder then
					p.Parent = folder
				end
			end
		end
		for k = nb + 1, #parts do
			parts[k].Parent = nil
		end
		for k = ns + 1, #smokeParts do
			smokeParts[k].Parent = nil
		end
		local tpl, host = template, mapFog
		if tpl and host then
			for k, r in mapRects do
				local f = frames[k]
				if not f then
					f = tpl:Clone()
					f.Parent = host
					frames[k] = f
				end
				f.Position = UDim2.fromScale((r.i - 1) * cell / (2 * L), (r.j - 1) * cell / (2 * Z))
				f.Size = UDim2.fromScale(math.min(r.w * cell / (2 * L), 1 - (r.i - 1) * cell / (2 * L)), math.min(r.h * cell / (2 * Z), 1 - (r.j - 1) * cell / (2 * Z)))
				f.BackgroundColor3 = cfg.color
				f.BackgroundTransparency = 1 - alpha[r.s]
				f.Visible = true
			end
			for k = #mapRects + 1, #frames do
				frames[k].Visible = false
			end
		end
	end

	-- Entity side: the `Fog` attribute on enemy units and structures, and the look of hidden structures.
	local hiddenStructures: { [BasePart]: boolean } = {}
	local function setStructureHidden(part: BasePart, hidden: boolean)
		local v = if hidden then 1 else 0
		part.LocalTransparencyModifier = v
		for _, d in part:GetDescendants() do
			if d:IsA("BasePart") then
				d.LocalTransparencyModifier = v
			end
		end
	end

	local function tag(part: BasePart, fog: number)
		local v: number? = if fog > 0 then fog else nil
		if part:GetAttribute("Fog") ~= v then
			part:SetAttribute("Fog", v)
		end
	end

	local function clearAll()
		for _, part in unitsFolder:GetChildren() do
			part:SetAttribute("Fog", nil)
		end
		for _, part in structuresFolder:GetChildren() do
			part:SetAttribute("Fog", nil)
			if part:IsA("BasePart") and hiddenStructures[part] then
				setStructureHidden(part, false)
			end
		end
		table.clear(hiddenStructures)
		folder:Destroy()
		if mapFog then
			mapFog:ClearAllChildren()
		end
	end

	local ticks = 0
	local function tick()
		stamp += 1
		ticks += 1
		local foes = {} :: { BasePart }
		for _, part in unitsFolder:GetChildren() do
			if part:IsA("BasePart") then
				local own = part:GetAttribute("Team") == team or part:GetAttribute("PossessedBy") == team
				local st = part:GetAttribute("State")
				if own then
					tag(part, 0)
					if st ~= "Dead" and st ~= "Garrisoned" then
						local typeId = part:GetAttribute("TypeId")
						reveal(part.Position.X, part.Position.Z, radiusOfUnit(if type(typeId) == "string" then typeId else ""))
					end
				else
					table.insert(foes, part)
				end
			end
		end
		local enemyStructures = {} :: { BasePart }
		for _, part in structuresFolder:GetChildren() do
			if part:IsA("BasePart") then
				if part:GetAttribute("Team") == team then
					local typeId = part:GetAttribute("TypeId")
					local r = if part:GetAttribute("Built") == false then vision.site else (if type(typeId) == "string" then vision.byType[typeId] else nil) or vision.structure
					reveal(part.Position.X, part.Position.Z, r)
				else
					table.insert(enemyStructures, part)
				end
			end
		end

		local dirty = false
		for idx = 1, N do
			local s = if seen[idx] == stamp then 0 elseif explored[idx] then 1 else 2
			if s ~= state[idx] then
				state[idx] = s
				dirty = true
			end
		end
		if dirty then
			table.move(state, 1, N, 1, wstate)
			local band = cfg.smokeCells
			for j = 1, H do -- fog squares within `band` squares of clear ground become smoke
				for i = 1, W do
					if state[(j - 1) * W + i] == 0 then
						for dj = math.max(1, j - band), math.min(H, j + band) do
							for di = math.max(1, i - band), math.min(W, i + band) do
								local at = (dj - 1) * W + di
								if state[at] ~= 0 then
									wstate[at] = 3
								end
							end
						end
					end
				end
			end
			for _, part in enemyStructures do -- a building you have seen stays visible: its footprint is cut out of the fog wall (drawing only)
				local px, pz = part.Position.X, part.Position.Z
				if state[cellOf(px, pz)] == 1 then
					local ci, cj = (px + L) / cell, (pz + Z) / cell
					local rc = (math.max(part.Size.X, part.Size.Z) / 2 + 4) / cell
					for j = math.max(1, math.floor(cj - rc) + 1), math.min(H, math.floor(cj + rc) + 1) do
						for i = math.max(1, math.floor(ci - rc) + 1), math.min(W, math.floor(ci + rc) + 1) do
							if (i - 0.5 - ci) ^ 2 + (j - 0.5 - cj) ^ 2 <= rc * rc then
								wstate[(j - 1) * W + i] = 0
							end
						end
					end
				end
			end
			draw(rectangles(wstate), rectangles(state))
		end

		for _, part in foes do -- enemy and Wildkin units
			tag(part, state[cellOf(part.Position.X, part.Position.Z)])
		end
		for _, part in enemyStructures do
			local s = state[cellOf(part.Position.X, part.Position.Z)]
			tag(part, s)
			local hide = s == 2 and part:GetAttribute("TypeId") ~= "Keep" -- their castle is always in view
			if hide ~= (hiddenStructures[part] == true) or (hide and ticks % 16 == 0) then -- re-apply now and then: parts may have been added
				hiddenStructures[part] = if hide then true else nil
				setStructureHidden(part, hide)
			end
		end
	end

	local acc = 1
	local conn: RBXScriptConnection
	conn = RunService.Heartbeat:Connect(function(dt: number)
		if matchState:GetAttribute("Winner") ~= nil then -- the match is over: show everything
			conn:Disconnect()
			clearAll()
			return
		end
		acc += dt
		if acc >= 1 / cfg.rate then
			acc = 0
			tick()
		end
	end)
end

return Fog
