--!native
--!strict
-- Procedural unit animation: pure math on joint angles, no Animation assets, no allocation.
-- Classic R6 feel: straight limbs swinging from shoulder and hip, body upright over the feet.
-- Angles are radians. Arms/legs: + = swing forward. lean/head: - = tip forward.
-- y (bob) and z (lunge forward) are in rig studs (Rig.luau scales them to the rig).

export type Pose = {
	y: number, z: number, lean: number, twist: number, head: number,
	ra: number, raz: number, la: number, laz: number, rl: number, ll: number, fall: number,
}

local Animations = {}

function Animations.new(): Pose
	return { y = 0, z = 0, lean = 0, twist = 0, head = 0, ra = 0, raz = 0, la = 0, laz = 0, rl = 0, ll = 0, fall = 0 }
end

-- Smoothstep of k across [a, b]: an eased keyframe segment.
local function seg(k: number, a: number, b: number): number
	local x = math.clamp((k - a) / (b - a), 0, 1)
	return x * x * (3 - 2 * x)
end

local function mix(a: number, b: number, t: number): number
	return a + (b - a) * t
end

-- rest -> a (windup) -> b (strike) -> rest
local function key(rest: number, a: number, b: number, up: number, down: number, rec: number): number
	return mix(mix(mix(rest, a, up), b, down), rest, rec)
end

local SWING, THRUST, BOW_HOLD = 0.45, 0.5, 0.5 -- seconds

-- Fills `out` with the target pose.
--   style: "Swing" | "Thrust" | "Bow"   t: seconds (offset per unit so crowds do not sync)
--   moveAmt 0..1, walk: phase driven by distance travelled   attackT: seconds since the last AttackTick
--   deadT: seconds since death   stance: resting arm pitch from the look table
function Animations.pose(out: Pose, state: string, style: string, t: number, moveAmt: number, walk: number,
	attackT: number, deadT: number, stance: { ra: number?, la: number? }?)
	local breath = math.sin(t * 2.2)
	local ra: number = (stance and stance.ra or 0) + breath * 0.03
	local la: number = (stance and stance.la or 0) - breath * 0.03
	local raz, laz = 0.04, 0.04
	local y, z, lean, twist, head = breath * 0.02, 0, 0, 0, 0
	local rl, ll, fall = 0, 0, 0

	if state == "Dead" then
		fall = seg(deadT, 0, 0.45)
		ra, la = mix(ra, 2.6, fall), mix(la, 2.3, fall)
		raz, laz, head = 0.5 * fall, 0.5 * fall, 0.3 * fall
	else
		if moveAmt > 0.02 then
			local s = math.sin(walk) * moveAmt
			rl, ll = s * 0.8, -s * 0.8
			if not (stance and stance.ra) then -- an arm holding a tool out stays put
				ra -= s * 0.8
			end
			if not (stance and stance.la) then
				la += s * 0.8
			end
			y += math.abs(math.cos(walk)) * 0.08 * moveAmt
			lean -= 0.05 * moveAmt
		end
		if state == "Return" then
			lean -= 0.08 -- bent under the load
		end

		if state == "Gather" then
			-- Upright two-handed pick swing (mining and building): slow raise overhead, fast chop to
			-- chest height. Feet planted, legs straight, only a slight nod of the torso.
			local k = (t * 1.1) % 1
			local up, down, rec = seg(k, 0, 0.55), seg(k, 0.55, 0.72), seg(k, 0.85, 1)
			ra = key(0.4, 2.7, 0.9, up, down, rec)
			la, raz, laz = ra * 0.6, 0, 0
			rl, ll = 0, 0
			y = 0
			lean = key(0, 0.06, -0.14, up, down, rec)
		elseif style == "Bow" then
			if state == "Attack" or attackT < BOW_HOLD then
				-- bow arm up; the string hand snaps forward on release (attackT = 0) then draws back
				la, laz = 1.5, 0
				ra, raz = mix(1.35, 0.35, seg(attackT, 0.12, 0.7)), 0.25
				lean += 0.05
			end
		elseif style == "Thrust" then
			if attackT < THRUST then
				local k = attackT / THRUST
				local up, down, rec = seg(k, 0, 0.3), seg(k, 0.3, 0.5), seg(k, 0.65, 1)
				ra = key(ra, -0.45, 0.5, up, down, rec)
				z = key(0, -0.2, 0.8, up, down, rec)
				lean += key(0, 0.08, -0.2, up, down, rec)
			end
		elseif attackT < SWING then
			local k = attackT / SWING
			local up, down, rec = seg(k, 0, 0.3), seg(k, 0.3, 0.5), seg(k, 0.65, 1)
			ra = key(ra, 2.7, 0.5, up, down, rec)
			lean += key(0, 0.1, -0.18, up, down, rec)
			twist = key(0, -0.3, 0.3, up, down, rec)
		end
	end

	out.y, out.z, out.lean, out.twist, out.head = y, z, lean, twist, head
	out.ra, out.raz, out.la, out.laz = ra, raz, la :: number, laz
	out.rl, out.ll, out.fall = rl, ll, fall
end

-- Moves `cur` toward `target`. Upper body is eased (k = 0..1) so state changes never pop;
-- legs and bob are already continuous and are copied.
function Animations.blend(cur: Pose, target: Pose, k: number)
	cur.ra += (target.ra - cur.ra) * k
	cur.raz += (target.raz - cur.raz) * k
	cur.la += (target.la - cur.la) * k
	cur.laz += (target.laz - cur.laz) * k
	cur.lean += (target.lean - cur.lean) * k
	cur.twist += (target.twist - cur.twist) * k
	cur.z += (target.z - cur.z) * k
	cur.head += (target.head - cur.head) * k
	cur.y, cur.rl, cur.ll, cur.fall = target.y, target.rl, target.ll, target.fall
end

return Animations
