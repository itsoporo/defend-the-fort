--!strict
-- Radial (pie) wipe on a baked `radial` frame (tools/studio/bake_hud.luau): two half frames, each a
-- double-width Fill with a UIGradient whose single hard edge runs through the centre. Turning the two
-- gradients sweeps a sector of any angle, so one update is two property writes and no allocation.

local Radial = {}

export type Half = Frame & { Fill: Frame & { Grad: UIGradient } }
export type Wipe = Frame & { Right: Half, Left: Half }

local last: { [Wipe]: number } = setmetatable({}, { __mode = "k" }) :: any

-- `remaining` 0..1: the painted share of the circle, measured from 12 o'clock to the right. A cooldown
-- wipe (default art) paints what is left; an `inverse` ring paints what is done.
function Radial.set(wipe: Wipe, remaining: number)
	local r = math.clamp(remaining, 0, 1)
	if last[wipe] == r then
		return
	end
	last[wipe] = r
	local lit = (1 - r) * 360
	wipe.Right.Fill.Grad.Rotation = math.min(lit, 180) + 180
	wipe.Left.Fill.Grad.Rotation = (math.max(lit, 180) + 180) % 360
end

-- Tints the painted part.
function Radial.tint(wipe: Wipe, color: Color3, transparency: number?)
	for _, half in { wipe.Right, wipe.Left } do
		half.Fill.BackgroundColor3 = color
		if transparency then
			half.Fill.BackgroundTransparency = transparency
		end
	end
end

return Radial
