--!strict
-- Formation slot layouts: ONE pure module used by the client preview (Input, hold F) and by the
-- server's Formation command, so what the player sees is where the units go.
--
-- A slot is a Vector2: X = lateral offset (world Z), Y = studs BEHIND the formation centre along the
-- facing direction (negative = in front of it). Slots come back sorted front to back (then centre
-- out), so the caller hands slot 1 to its front-most unit (shields / blades) and the last slots to
-- archers and casters.

local Formations = {}

Formations.Types = { "Line", "Column", "Wedge", "Box", "Circle", "Staggered" }

-- Only these kinds read `perRow` (units per rank); every kind reads `gap`.
local USES_PER_ROW: { [string]: boolean } = { Line = true, Staggered = true }

local TAU = math.pi * 2

function Formations.valid(kind: any): string
	return if type(kind) == "string" and table.find(Formations.Types, kind) then kind else "Line"
end

function Formations.usesPerRow(kind: string): boolean
	return USES_PER_ROW[kind] == true
end

-- `width` units per rank, ranks `gap` apart; the last rank is centred. `weave` shifts every other rank
-- half a step and doubles the lateral step (a checkerboard).
local function ranks(n: number, width: number, gap: number, weave: boolean, out: { Vector2 })
	local step = if weave then gap * 2 else gap
	for i = 1, n do
		local row, col = (i - 1) // width, (i - 1) % width
		local inRow = math.min(width, n - row * width)
		local x = (col - (inRow - 1) / 2) * step
		if weave then
			x += (row % 2 - 0.5) * gap
		end
		table.insert(out, Vector2.new(x, row * gap))
	end
end

local function wedge(n: number, gap: number, out: { Vector2 })
	local placed, r = 0, 0
	while placed < n do
		local count = math.min(r + 1, n - placed)
		for c = 0, count - 1 do
			table.insert(out, Vector2.new((c - (count - 1) / 2) * gap, r * gap * 0.87))
		end
		placed += count
		r += 1
	end
end

-- Concentric rings, one gap apart; ring k holds up to floor(2 pi k) units.
local function circle(n: number, gap: number, out: { Vector2 })
	if n == 1 then
		table.insert(out, Vector2.zero)
		return
	end
	local left, k = n, 1
	while left > 0 do
		local take = math.min(left, math.floor(TAU * k))
		for j = 0, take - 1 do
			local a = j / take * TAU + math.pi / take
			table.insert(out, Vector2.new(math.sin(a) * k * gap, -math.cos(a) * k * gap))
		end
		left -= take
		k += 1
	end
end

local function round(v: number): number
	return math.floor(v * 100 + 0.5)
end

local function frontFirst(a: Vector2, b: Vector2): boolean
	local ya, yb = round(a.Y), round(b.Y)
	if ya ~= yb then
		return ya < yb
	end
	local xa, xb = round(math.abs(a.X)), round(math.abs(b.X))
	if xa ~= xb then
		return xa < xb
	end
	return a.X < b.X
end

-- n slots for `kind` (unknown kinds act as Line), front first. perRow / gap are clamped to sane values.
function Formations.slots(kind: string, n: number, perRow: number, gap: number): { Vector2 }
	n = math.max(math.floor(n), 0)
	perRow = math.max(math.floor(perRow), 1)
	gap = math.max(gap, 0.5)
	local out: { Vector2 } = {}
	if n == 0 then
		return out
	elseif kind == "Column" then
		ranks(n, 2, gap, false, out)
	elseif kind == "Wedge" then
		wedge(n, gap, out)
	elseif kind == "Box" then
		ranks(n, math.ceil(math.sqrt(n)), gap, false, out)
	elseif kind == "Circle" then
		circle(n, gap, out)
	elseif kind == "Staggered" then
		ranks(n, math.max(math.ceil(perRow / 2), 1), gap, true, out)
	else
		ranks(n, perRow, gap, false, out)
	end
	table.sort(out, frontFirst)
	return out
end

-- The same slots as world points on the ground plane around `centre`, facing `forward` (unit, flat).
function Formations.world(kind: string, n: number, perRow: number, gap: number, centre: Vector3, forward: Vector3): { Vector3 }
	local out: { Vector3 } = {}
	for i, s in Formations.slots(kind, n, perRow, gap) do
		out[i] = centre - forward * s.Y + Vector3.zAxis * s.X
	end
	return out
end

-- Bounding box of a slot list: (min, max) as (lateral, back).
function Formations.bounds(slots: { Vector2 }): (Vector2, Vector2)
	local lo, hi = Vector2.new(math.huge, math.huge), Vector2.new(-math.huge, -math.huge)
	for _, s in slots do
		lo, hi = lo:Min(s), hi:Max(s)
	end
	return lo, hi
end

-- Self-check: every kind gives n distinct, non-overlapping slots with the front-most first.
for _, kind in Formations.Types do
	for _, n in { 1, 2, 3, 7, 8, 13, 30 } do
		local slots = Formations.slots(kind, n, 8, 2)
		assert(#slots == n, `{kind} {n}: got {#slots} slots`)
		for i = 1, n do
			assert(i == 1 or slots[i].Y >= slots[1].Y - 1e-6, `{kind} {n}: slot {i} is in front of slot 1`)
			for j = i + 1, n do
				assert((slots[i] - slots[j]).Magnitude >= 1.7, `{kind} {n}: slots {i} and {j} overlap`)
			end
		end
	end
end
assert(Formations.valid("Wedge") == "Wedge" and Formations.valid("nope") == "Line" and Formations.valid(5) == "Line")

return Formations
