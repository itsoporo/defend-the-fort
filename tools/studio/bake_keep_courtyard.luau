--!nocheck
-- Re-lays-out the keep prefabs Assets.Models.Structures.Keep1 / Keep2 around a big courtyard (place-only content; run in Edit
-- mode with execute_luau or the command bar, then save the place). Idempotent: the first run stores each part's original Size in
-- attribute OrigSize and re-running rebuilds from that. Nothing is re-modelled: the same Blender meshes (Gate, Tower x4, Donjon,
-- Wall x3) are spread out and stretched, and two Wall clones (attribute Courtyard) close the front on either side of the gate.
--
-- Keep frame (root part centre, ground at -Y/2; front = -Z, the gate side facing the enemy):
--   footprint 30 x 26 (half 15 x 13), corner towers at the corners, the gate arch centred on the front wall (its outer face is
--   the footprint edge), curtain walls between, the donjon against the back wall. The open yard between gate and donjon is
--   about 24 x 11 studs: the four castle yard buildings (Game.Yard.offsets) stand at x = +-9.6, z = -4.5 / +1.5 and the lane
--   x in [-6, 6] from the gate to the donjon stays clear for spawn, the gate and the rally walk.
-- Sim.dressKeep scales every part about the ground point of the root, so tier scaling works unchanged. StructureArchers reads the
-- parts named "Gate" and the long-in-Z "Wall"s (|X| > |Z|) for its stand positions: the side walls keep that shape.
-- The invisible root box has CanQuery off: at 30 x 22 x 26 it would swallow every click aimed at the yard buildings inside.

local S = game.ReplicatedStorage.Assets.Models.Structures
local HW, HD = 15, 13 -- footprint half extents
local KY = 1.25 -- curtain wall height factor (they carry the archers)
local TS = 1.15 -- corner tower scale
local DS = 1.1 -- donjon scale

local function orig(p: BasePart): Vector3
	local o = p:GetAttribute("OrigSize")
	if not o then
		o = p.Size
		p:SetAttribute("OrigSize", o)
	end
	return o
end

local log = {}
for team = 1, 2 do
	local root = S["Keep" .. team]
	for _, c in root:GetChildren() do
		if c:GetAttribute("Courtyard") then
			c:Destroy()
		end
	end
	local base = root.CFrame
	if not root:GetAttribute("OrigRootSize") then
		root:SetAttribute("OrigRootSize", root.Size)
	end
	local height = (root:GetAttribute("OrigRootSize") :: Vector3).Y -- the root's height and centre never change
	local ground = -height / 2
	root.Size = Vector3.new(2 * HW, height, 2 * HD)
	root.CanQuery = false

	local function put(p: BasePart, size: Vector3, x: number, z: number)
		p.Size = size
		p.CFrame = base * CFrame.new(x, ground + size.Y / 2, z)
	end

	local wallProto: BasePart? = nil
	for _, p in root:GetChildren() do
		if p:IsA("BasePart") and not p:GetAttribute("Courtyard") then
			local o = orig(p)
			local rel = base:PointToObjectSpace(p.Position)
			if p.Name == "Gate" then
				put(p, o, 0, -HD + o.Z / 2)
			elseif p.Name == "Tower" then
				local s = o * TS
				put(p, s, (if rel.X < 0 then -1 else 1) * (HW - s.X / 2), (if rel.Z < 0 then -1 else 1) * (HD - s.Z / 2))
			elseif p.Name == "Donjon" then
				local s = o * DS
				put(p, s, 0, HD - 2 - s.Z / 2)
			elseif p.Name == "Wall" then
				local th = 2.0
				local h = o.Y * KY
				if o.Z > o.X then -- side wall (long in Z), between the towers
					put(p, Vector3.new(th, h, 2 * (HD - 5.8) + 1.2), (if rel.X < 0 then -1 else 1) * (HW - th / 2), 0)
				else -- back wall (long in X)
					wallProto = p
					put(p, Vector3.new(2 * (HW - 5.8) + 1.2, h, th), 0, HD - th / 2)
				end
			end
		end
	end
	assert(wallProto, "Keep" .. team .. ": no back wall to clone")
	for _, sx in { -1, 1 } do -- front curtain, gate arch edge to the front towers
		local gateHalf = (root.Gate :: BasePart).Size.X / 2
		local x0, x1 = gateHalf - 0.2, HW - 5.8 + 0.2 -- tower inner edge at HW - tower width (5.8)
		local w = x1 - x0
		local c = (wallProto :: BasePart):Clone()
		c:SetAttribute("Courtyard", true)
		c:SetAttribute("OrigSize", nil)
		put(c, Vector3.new(w, (wallProto :: BasePart).Size.Y, 2.0), sx * (x0 + w / 2), -HD + 1.0)
		c.Parent = root
	end
	table.insert(log, root.Name .. ": " .. #root:GetChildren() .. " children, root " .. tostring(root.Size))
end
game:GetService("ChangeHistoryService"):SetWaypoint("Keep courtyard")
return table.concat(log, "\n")
