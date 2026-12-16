"""Builds all unit gear for Defend the Fort. See README.md.

All geometry is authored in ROBLOX space, in studs, on an R6 character standing at the origin:
+X = character's right, +Y = up, -Z = character's front. It is converted to Blender
(-x, z, y) at the very end, and the FBX export converts it back, so the numbers in this file
are the numbers Roblox sees.
"""
import bpy, bmesh, json, math, os, sys
from mathutils import Vector, Euler

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
OUT = os.path.join(ROOT, "assets", "units")
ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
TMP = next((a for a in ARGS if a != "norender"), os.path.join(OUT, "_tmp"))
MAX_TRIS = 400

PAL = {
    "void": "#1E1F23",  # mannequin body + helmet face openings
    "blue": "#2B5EA8", "gold": "#D9AD42", "steel": "#A6B0BA", "ivory": "#E5E0D5", "wood": "#7A5230",
    "crimson": "#9E1F24", "bone": "#CFC6B4", "green": "#78C83C", "iron": "#6E6A75", "rust": "#6B4A3E",
}
PARTS = {"Head": (0, 4.5, 0), "Torso": (0, 3, 0), "Right Arm": (1.5, 3, 0), "Left Arm": (-1.5, 3, 0),
         "Right Leg": (0.5, 1, 0), "Left Leg": (-0.5, 1, 0)}
# slot -> (R6 part, standard R6 attachment name, attachment position relative to the part centre)
SLOTS = {"Head": ("Head", "HatAttachment", (0, 0.6, 0)),
         "Back": ("Torso", "BodyBackAttachment", (0, 0, 0.5)),
         "RightHand": ("Right Arm", "RightGripAttachment", (0, -1, 0)),
         "LeftHand": ("Left Arm", "LeftGripAttachment", (0, -1, 0))}
HEAD = Vector(PARTS["Head"])


def rgb(hexcol):
    return tuple(int(hexcol[i:i + 2], 16) / 255 for i in (1, 3, 5))


class Geo:
    """Tiny mesh builder: boxes, lathes and extruded polygons, one flat colour each."""

    def __init__(self):
        self.bm = bmesh.new()
        self.cols = []

    def _add(self, verts, faces, col):
        if col not in self.cols:
            self.cols.append(col)
        vs = [self.bm.verts.new(v) for v in verts]
        for f in faces:
            self.bm.faces.new([vs[i] for i in f]).material_index = self.cols.index(col)

    def box(self, size, col, at, rot=(0, 0, 0)):
        r = Euler([math.radians(a) for a in rot]).to_matrix()
        h = Vector(size) / 2
        vs = [Vector(at) + r @ Vector((sx * h.x, sy * h.y, sz * h.z))
              for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)]
        self._add(vs, [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)], col)

    def lathe(self, profile, n, col, at, up=(0, 1, 0), scale=(1, 1, 1), ring=False):
        """profile: [(radius, height)] bottom to top around `up`; radius 0 = pole. A flat faces the front."""
        rot = Vector((0, 1, 0)).rotation_difference(Vector(up).normalized()).to_matrix()
        phase = math.radians(270 - 180 / n)
        verts, rows = [], []
        for r, y in profile:
            row = []
            for i in range(1 if r < 1e-6 else n):
                a = phase + 2 * math.pi * i / n
                p = Vector((r * math.cos(a) * scale[0], y * scale[1], r * math.sin(a) * scale[2]))
                row.append(len(verts))
                verts.append(Vector(at) + rot @ p)
            rows.append(row)
        faces = []
        pairs = list(zip(rows, rows[1:])) + ([(rows[-1], rows[0])] if ring else [])
        for a, b in pairs:
            for i in range(n):
                j = (i + 1) % n
                if len(a) == 1:
                    faces.append((a[0], b[j], b[i]))
                elif len(b) == 1:
                    faces.append((a[i], a[j], b[0]))
                else:
                    faces.append((a[i], a[j], b[j], b[i]))
        if not ring:
            faces += [tuple(r) for r in (rows[0], rows[-1]) if len(r) > 1]
        self._add(verts, faces, col)

    def prism(self, pts, depth, col, at, U, V):
        """2D polygon `pts` (u, v) in the plane spanned by U and V, extruded `depth` (centred)."""
        U, V = Vector(U).normalized(), Vector(V).normalized()
        N = U.cross(V).normalized() * depth / 2
        k = len(pts)
        verts = [Vector(at) + U * u + V * v + s * N for s in (-1, 1) for u, v in pts]
        faces = [tuple(range(k)), tuple(range(k, 2 * k))]
        faces += [(i, (i + 1) % k, k + (i + 1) % k, k + i) for i in range(k)]
        self._add(verts, faces, col)

    def horn(self, col, base, d1, l1, d2, l2, r, n=4):
        """Two-segment bent spike: the jagged building block of the Gravemark."""
        d1, d2, base = Vector(d1).normalized(), Vector(d2).normalized(), Vector(base)
        self.lathe([(r, 0), (r * 0.75, l1)], n, col, base, up=d1)
        self.lathe([(r * 0.8, -0.15), (0, l2)], n, col, base + d1 * l1, up=d2)


def arc(cx, cy, rx, ry, a0, a1, n):
    return [(cx + rx * math.cos(math.radians(a0 + (a1 - a0) * i / n)),
             cy + ry * math.sin(math.radians(a0 + (a1 - a0) * i / n))) for i in range(n + 1)]


def scaled(pts, s):
    return [(u * s, v * s) for u, v in pts]


# ---------------------------------------------------------------- shared bits

X, Y, Z = (1, 0, 0), (0, 1, 0), (0, 0, 1)
TILT = math.radians(60)                      # hand weapons point up and forward
D = (0, math.sin(TILT), -math.cos(TILT))     # along the weapon
P = (0, math.cos(TILT), math.sin(TILT))      # across it (up and back)
GRIP = lambda x=1.5: (x, 2.15, -0.25)
SA = math.radians(35)                        # shields face front-left so they read from front and side
SN = Vector((-math.sin(SA), 0, -math.cos(SA)))
SU = (math.cos(SA), 0, -math.sin(SA))
SHIELD = lambda y, out=0.0: Vector((-1.86, y, -0.87)) + SN * out
CAPE_V = (0, math.cos(math.radians(12)), -math.sin(math.radians(12)))


def face(g, w, h, z, y=-0.1):
    g.box((w, h, 0.25), "void", (0, 4.5 + y, z))


def mantle(g, col):
    g.box((2.04, 0.8, 1.24), col, (0, 3.72, 0))


def cape(g, col, pts):
    g.prism(pts, 0.3, col, (0, 4.05, 0.72), X, CAPE_V)


def round_cape(length, w=1.0):
    return [(-w, 0), (w, 0)] + arc(0, -(length - 0.9), w + 0.15, 0.9, 0, -180, 6)


def jag_cape(depths, x0=-1.0, x1=1.0):
    k = len(depths) - 1
    return [(x0, 0), (x1, 0)] + [(x1 + (x0 - x1) * i / k, -d) for i, d in enumerate(depths)]


def pot_helm(g, r, h, col="steel", n=8):
    g.lathe([(r, -0.58), (r, h - 0.6), (r * 0.86, h - 0.25), (r * 0.5, h - 0.05), (0, h)], n, col, HEAD)


# ---------------------------------------------------------------- Oathbound: rounded, crested, symmetric

def delver_head(g):
    g.lathe([(1.2, 0.1), (1.2, 0.4)], 10, "steel", HEAD)
    g.lathe([(0.85, 0.4), (0.78, 0.75), (0.5, 1.0), (0, 1.08)], 10, "blue", HEAD)
    g.box((0.5, 0.5, 0.35), "gold", (0, 5.25, -0.82))


def delver_back(g):
    g.box((1.5, 1.5, 0.8), "wood", (0, 3.05, 1.0))
    g.lathe([(0.42, -0.9), (0.42, 0.9)], 8, "blue", (0, 4.1, 1.0), up=X)


def delver_right(g):
    g.lathe([(0.17, -0.5), (0.17, 2.3)], 6, "wood", GRIP(), up=D)
    outer = arc(1.3, 0, 1.25, 1.25, -55, 55, 8)
    inner = [(1.3 + (1.13 - 0.38 * math.cos(math.radians(a * 90 / 55))) * math.cos(math.radians(a)),
              (1.13 - 0.38 * math.cos(math.radians(a * 90 / 55))) * math.sin(math.radians(a)))
             for a in range(55, -56, -22)]
    g.prism(outer + inner, 0.35, "steel", GRIP(), D, P)


def bladesworn_head(g):
    pot_helm(g, 0.84, 1.0)
    face(g, 0.5, 0.6, -0.74)
    fin = [(-1.5 * math.cos(math.radians(a)), 0.05 + 1.5 * math.sin(math.radians(a))) for a in range(30, 196, 27)]
    fin += [(-0.9 * math.cos(math.radians(a)), 0.05 + 0.9 * math.sin(math.radians(a))) for a in range(192, 29, -54)]
    g.prism(fin, 0.36, "blue", HEAD, Z, Y)


def bladesworn_back(g):
    mantle(g, "blue")
    cape(g, "blue", round_cape(1.9))


def bladesworn_right(g):
    g.lathe([(0, -0.8), (0.3, -0.55), (0.17, -0.3), (0.17, 0.4)], 6, "gold", GRIP(), up=D)
    g.prism([(0.3, -0.7), (0.62, -0.7), (0.62, 0.7), (0.3, 0.7)], 0.42, "gold", GRIP(), D, P)
    g.prism([(0.6, -0.36), (2.4, -0.46), (3.0, -0.36), (3.4, 0), (3.0, 0.36), (2.4, 0.46), (0.6, 0.36)],
            0.3, "steel", GRIP(), D, P)


def bladesworn_left(g):
    c = SHIELD(2.9)
    g.lathe([(1.1, -0.15), (1.1, 0.12)], 10, "gold", c, up=SN)
    g.lathe([(0.86, 0.12), (0.86, 0.24)], 10, "blue", c, up=SN)
    g.lathe([(0.34, 0.24), (0.22, 0.42), (0, 0.48)], 8, "gold", c, up=SN)


def longbow_head(g):
    g.lathe([(0.9, -0.62), (0.95, 0.1), (0.82, 0.6), (0.5, 0.92), (0, 1.02)], 8, "blue", HEAD, scale=(1, 1, 1.08))
    g.lathe([(0.6, 0), (0.4, 0.6), (0, 1.15)], 6, "blue", HEAD + Vector((0, 0.45, 0.45)), up=(0, -0.25, 1))
    face(g, 0.8, 0.75, -0.9)
    g.prism([(0, 0), (0.25, 0.35), (0.22, 0.9), (0, 1.35), (-0.22, 0.9), (-0.25, 0.35)], 0.3, "gold",
            (0.98, 4.6, 0.1), Z, (0.2, 1, 0.35))


def longbow_back(g):
    mantle(g, "blue")
    cape(g, "blue", round_cape(3.3))
    up = Vector((0.5, 1, -0.05)).normalized()
    g.lathe([(0.32, 0), (0.36, 2.4)], 6, "wood", (-0.7, 2.3, 1.2), up=up)
    g.lathe([(0.36, 0), (0.45, 0.3), (0.3, 0.65)], 6, "gold", Vector((-0.7, 2.3, 1.2)) + up * 2.4, up=up)


def longbow_right(g):
    w = lambda a: 0.46 - 0.16 * abs(a) / 80
    outer = [(0.5 - 1.2 * math.cos(math.radians(a)), 2.15 * math.sin(math.radians(a))) for a in range(-80, 81, 20)]
    inner = [(0.5 - (1.2 - w(a)) * math.cos(math.radians(a)), (2.15 - 0.6 * w(a)) * math.sin(math.radians(a)))
             for a in range(80, -81, -20)]
    g.prism(outer + inner, 0.34, "gold", (1.5, 2.35, -0.45), Z, Y)
    g.box((0.44, 0.7, 0.75), "blue", (1.5, 2.35, -0.75))


def bulwark_head(g):
    pot_helm(g, 0.9, 1.14)
    g.lathe([(0.98, -0.62), (0.98, -0.25)], 8, "gold", HEAD)
    g.box((0.34, 0.8, 0.25), "void", (0, 4.45, -0.8))
    g.box((0.9, 0.28, 0.25), "void", (0, 4.6, -0.8))
    g.prism([(-0.4, 0.95), (-0.55, 1.7), (-0.2, 2.2), (0.5, 2.3), (1.15, 1.9), (1.55, 1.2), (1.65, 0.3),
             (1.45, -0.4), (1.0, 0.2), (0.85, 0.8), (0.4, 1.0)], 0.5, "blue", HEAD, Z, Y)


def bulwark_back(g):
    mantle(g, "gold")
    cape(g, "blue", round_cape(3.1, 1.05))


def bulwark_right(g):
    at = (1.5, 0, -0.68)
    g.lathe([(0.2, 0.05), (0.2, 5.0)], 6, "ivory", at)
    g.lathe([(0.36, 4.85), (0.36, 5.25)], 6, "gold", at)
    g.lathe([(0.25, 5.25), (0.6, 5.85), (0.42, 6.45), (0, 7.3)], 6, "steel", at)


def pill(w, h):
    return arc(0, h - w, w, w, 0, 180, 6) + arc(0, -(h - w), w, w, 180, 360, 6)


def bulwark_left(g):
    g.prism(pill(1.05, 1.7), 0.3, "gold", SHIELD(2.55), SU, Y)
    g.prism(pill(0.82, 1.47), 0.14, "blue", SHIELD(2.55, 0.2), SU, Y)
    g.lathe([(0.36, 0.27), (0.22, 0.45), (0, 0.5)], 8, "gold", SHIELD(2.55), up=SN)


# ---------------------------------------------------------------- Gravemark: jagged, horned, lopsided

def thrall_head(g):
    g.lathe([(0.92, -0.62), (0.98, 0.25), (0.62, 0.85)], 5, "crimson", HEAD)
    g.horn("crimson", (0, 5.25, 0.05), (0.15, 1, 0.2), 0.6, (0.6, 0.5, 1), 1.3, 0.55)
    g.box((0.85, 0.35, 0.3), "bone", (0, 4.0, -0.72))
    g.box((0.7, 0.45, 0.2), "void", (0, 4.45, -0.74))


def thrall_back(g):
    g.lathe([(0.5, -0.8), (0.85, 0.7)], 6, "rust", (0, 3.1, 1.15))
    for at, up, ln in (((0.2, 3.7, 1.15), (0.3, 1, 0.2), 0.95), ((-0.3, 3.7, 1.1), (-0.6, 1, 0.3), 0.75),
                       ((0.1, 3.7, 1.5), (0.1, 1, 0.9), 0.65)):
        g.lathe([(0.3, 0), (0, ln)], 4, "green", at, up=up)


def thrall_right(g):
    g.lathe([(0.2, -0.5), (0.2, 2.2)], 4, "bone", GRIP(), up=D)
    g.prism([(2.3, 0.55), (2.3, -0.3), (2.1, -0.9), (1.4, -1.55), (1.75, -0.8), (1.7, -0.3), (1.7, 0.55)],
            0.36, "iron", GRIP(), D, P)


def reaver_head(g):
    g.lathe([(0.9, -0.6), (0.98, 0.3), (0.7, 0.9)], 6, "crimson", HEAD)
    g.box((0.9, 0.3, 0.2), "void", (0, 4.55, -0.8))
    g.horn("bone", (0.75, 4.9, 0), (1, 0.5, 0), 0.7, (0.3, 1, 0.5), 1.5, 0.42)
    g.horn("bone", (-0.75, 4.9, 0), (-1, 0.5, 0), 0.6, (-0.3, 1, 0.5), 0.9, 0.38)


def reaver_back(g):
    mantle(g, "crimson")
    cape(g, "crimson", jag_cape([1.2, 1.9, 1.3, 2.4, 1.7, 2.7], x1=0.6))


def cleaver(g, x, s):
    g.lathe([(0.19, -0.45 * s), (0.19, 0.7 * s)], 4, "bone", GRIP(x), up=D)
    g.prism(scaled([(0.55, -0.3), (0.55, 0.3), (2.2, 0.45), (2.5, 1.0), (2.7, 0.4), (3.1, 0.0), (2.6, -0.8),
                    (1.2, -0.8), (1.0, -0.3)], s), 0.3, "iron", GRIP(x), D, P)


def bonebow_head(g):
    g.lathe([(0.92, -0.62), (0.98, 0.3), (0.7, 0.85)], 6, "crimson", HEAD)
    g.horn("crimson", (0, 5.3, 0.1), (0, 1, 0.4), 0.5, (0, 0.7, 1), 1.4, 0.6)
    g.prism([(-0.6, 0.35), (0.6, 0.35), (0.5, -0.35), (0, -0.95), (-0.5, -0.35)], 0.3, "bone", (0, 4.5, -0.92), X, Y)
    g.box((0.85, 0.3, 0.15), "green", (0, 4.6, -1.08))


def bonebow_back(g):
    mantle(g, "crimson")
    cape(g, "crimson", jag_cape([1.0, 1.7, 1.1, 1.8, 1.0, 1.6, 0.9]))
    up = Vector((-0.45, 1, 0)).normalized()
    base = Vector((0.7, 2.5, 1.15))
    g.lathe([(0.3, 0), (0.42, 1.9)], 4, "bone", base, up=up)
    g.lathe([(0.3, 0), (0, 0.8)], 4, "green", base + up * 1.85, up=up)


def bonebow_right(g):
    c = [(0.4, -2.15), (-0.3, -1.5), (0.3, -0.75), (-0.6, 0), (0.3, 0.75), (-0.3, 1.5), (0.4, 2.15)]
    g.prism([(z - 0.25, y) for z, y in c] + [(z + 0.25, y) for z, y in reversed(c)], 0.32, "bone",
            (1.5, 2.35, -0.65), Z, Y)
    g.lathe([(0.3, 0), (0, 0.7)], 4, "green", (1.5, 4.5, -0.25), up=(0, 1, 0.5))
    g.lathe([(0.3, 0), (0, 0.7)], 4, "green", (1.5, 0.2, -0.25), up=(0, -1, 0.5))


def dreadguard_head(g):
    g.box((1.6, 1.5, 1.6), "crimson", (0, 4.55, 0))
    g.box((0.3, 0.95, 0.15), "green", (0, 4.55, -0.83))
    for s in (1, -1):
        g.horn("bone", (0.8 * s, 4.9, 0), (s, 0.25, 0), 0.8, (0.15 * s, 1, 0), 1.6, 0.44)


def dreadguard_back(g):
    mantle(g, "iron")
    cape(g, "crimson", jag_cape([2.1, 3.1, 1.9, 3.3, 2.2, 2.9, 1.6], -1.05, 1.05))


def dreadguard_right(g):
    at = (1.5, 0, -0.7)
    g.lathe([(0.24, 0.05), (0.24, 4.9)], 4, "iron", at)
    g.lathe([(0.4, 4.5), (0.4, 4.9)], 4, "green", at)
    barb = [(0, 1.9), (0.3, 1.0), (0.7, 0.55), (0.32, 0.6), (0.22, 0), (-0.22, 0), (-0.32, 0.6), (-0.7, 0.55), (-0.3, 1.0)]
    for u in (X, Z):
        g.prism(scaled(barb, 1.3), 0.34, "bone", (1.5, 4.85, -0.7), u, Y)


def dreadguard_left(g):
    kite = [(-0.85, 0.9), (-0.85, 1.55), (-0.45, 1.05), (0, 1.65), (0.45, 1.05), (0.85, 1.55), (0.85, 0.9),
            (0.6, -0.4), (0, -1.65), (-0.6, -0.4)]
    g.prism(scaled(kite, 1.15), 0.3, "bone", SHIELD(2.6), SU, Y)
    g.prism(scaled(kite, 0.9), 0.14, "crimson", SHIELD(2.6, 0.2), SU, Y)
    g.prism([(0, 0.7), (0.4, 0.05), (0, -0.8), (-0.4, 0.05)], 0.12, "green", SHIELD(2.6, 0.31), SU, Y)


# ---------------------------------------------------------------- stretch: head pieces only

def lumen_head(g):
    g.lathe([(0.86, -0.55), (0.86, 0.3), (0.74, 0.9), (0.5, 1.4), (0, 1.75)], 8, "blue", HEAD)
    face(g, 0.6, 0.6, -0.75)
    g.lathe([(0.75, 0), (1.45, 0), (1.45, 0.3), (0.75, 0.3)], 10, "gold", (0, 5.15, 0), up=(0, 1, -0.3), ring=True)


def mender_head(g):
    g.lathe([(1.0, -0.75), (0.95, 0.2), (0.78, 0.68), (0.42, 0.95), (0, 1.02)], 8, "ivory", HEAD)
    face(g, 0.75, 0.7, -0.85)
    g.lathe([(1.0, 0.15), (1.0, 0.5)], 8, "blue", HEAD)
    g.lathe([(0, 0.9), (0.36, 1.2), (0, 1.5)], 6, "gold", HEAD)


def seraph_head(g):
    pot_helm(g, 0.84, 1.0)
    g.lathe([(0.9, 0.0), (0.9, 0.3)], 8, "gold", HEAD)
    face(g, 0.5, 0.5, -0.74, -0.3)
    wing = [(-0.25, 0.0), (-0.15, 0.8), (0.45, 1.6), (1.35, 2.0), (1.05, 1.3), (1.45, 1.05), (1.0, 0.55),
            (1.15, 0.2), (0.5, -0.2)]
    for s in (1, -1):
        g.prism(wing, 0.3, "blue", (0.95 * s, 4.5, 0), Z, (0.35 * s, 1, 0))


def hexer_head(g):
    g.lathe([(0.92, -0.62), (0.98, 0.25), (0.62, 0.85)], 5, "crimson", HEAD)
    g.horn("crimson", (0, 5.25, 0), (0, 1, 0.25), 0.9, (0, 0.25, 1), 1.1, 0.55)
    star = [((1.55 if i % 2 == 0 else 0.95) * math.cos(math.radians(i * 30 + 90)),
             (1.55 if i % 2 == 0 else 0.95) * math.sin(math.radians(i * 30 + 90))) for i in range(12)]
    g.prism(star, 0.3, "crimson", (0, 4.95, 0), X, Z)
    g.box((0.7, 0.45, 0.2), "void", (0, 4.35, -0.74))
    g.lathe([(0, -0.38), (0.38, 0), (0, 0.38)], 4, "green", (0, 5.45, -0.6))


def leech_head(g):
    g.lathe([(0.88, -0.35), (0.92, 0.3), (0.62, 0.85), (0, 1.0)], 6, "bone", HEAD)
    g.prism([(-0.8, 0.6), (-0.6, 1.5), (-0.3, 0.95), (0.0, 1.7), (0.3, 0.95), (0.6, 1.5), (0.9, 0.5), (0.9, 0.2),
             (-0.8, 0.2)], 0.35, "crimson", HEAD, Z, Y)
    for s in (1, -1):
        g.lathe([(0.24, 0), (0, 0.95)], 4, "bone", (0.45 * s, 4.3, -0.75), up=(0.1 * s, -1, -0.25))
    g.box((0.8, 0.3, 0.15), "green", (0, 4.6, -0.82))


def harrow_head(g):
    g.lathe([(0.9, -0.6), (0.96, 0.3), (0.68, 0.88)], 6, "crimson", HEAD)
    g.lathe([(0.5, 0), (0, 1.6)], 4, "bone", (0, 4.55, -0.6), up=(0, -0.45, -1))
    g.prism([(-0.3, 0.8), (0.1, 1.7), (0.3, 0.95), (0.9, 1.6), (0.8, 0.8), (1.6, 1.0), (0.9, 0.2), (0.5, 0.3)],
            0.35, "crimson", HEAD, Z, Y)
    g.box((1.95, 0.25, 0.3), "green", (0, 4.8, -0.45))


UNITS = [  # (unit, faction, role, {slot: builder})
    ("Delver", "Oathbound", "Miner", {"Head": delver_head, "Back": delver_back, "RightHand": delver_right}),
    ("Bladesworn", "Oathbound", "Sword", {"Head": bladesworn_head, "Back": bladesworn_back,
                                          "RightHand": bladesworn_right, "LeftHand": bladesworn_left}),
    ("Longbow", "Oathbound", "Archer", {"Head": longbow_head, "Back": longbow_back, "RightHand": longbow_right}),
    ("Bulwark", "Oathbound", "Spear", {"Head": bulwark_head, "Back": bulwark_back,
                                       "RightHand": bulwark_right, "LeftHand": bulwark_left}),
    ("Thrall", "Gravemark", "Miner", {"Head": thrall_head, "Back": thrall_back, "RightHand": thrall_right}),
    ("Reaver", "Gravemark", "Sword", {"Head": reaver_head, "Back": reaver_back,
                                      "RightHand": lambda g: cleaver(g, 1.5, 1.0),
                                      "LeftHand": lambda g: cleaver(g, -1.5, 0.65)}),
    ("Bonebow", "Gravemark", "Archer", {"Head": bonebow_head, "Back": bonebow_back, "RightHand": bonebow_right}),
    ("Dreadguard", "Gravemark", "Spear", {"Head": dreadguard_head, "Back": dreadguard_back,
                                          "RightHand": dreadguard_right, "LeftHand": dreadguard_left}),
    ("Lumen", "Oathbound", "Mage", {"Head": lumen_head}),
    ("Mender", "Oathbound", "Healer", {"Head": mender_head}),
    ("Seraph", "Oathbound", "Flyer", {"Head": seraph_head}),
    ("Hexer", "Gravemark", "Mage", {"Head": hexer_head}),
    ("Leech", "Gravemark", "Healer", {"Head": leech_head}),
    ("Harrow", "Gravemark", "Flyer", {"Head": harrow_head}),
]
PROTOTYPE = [u[0] for u in UNITS[:8]]
STRETCH = [u[0] for u in UNITS[8:]]

# ---------------------------------------------------------------- Blender side

to_blender = lambda v: Vector((-v.x, v.z, v.y))
_mats = {}


def material(col):
    if col not in _mats:
        m = bpy.data.materials.new(col)
        m.use_nodes = True
        lin = [c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in rgb(PAL[col])]
        bsdf = m.node_tree.nodes["Principled BSDF"]
        bsdf.inputs["Base Color"].default_value = (*lin, 1)
        bsdf.inputs["Roughness"].default_value = 1.0
        m.diffuse_color = (*lin, 1)
        _mats[col] = m
    return _mats[col]


def make_object(name, g, origin, collection):
    """Finish a Geo into a Blender object whose origin is `origin` (Roblox space). Returns (obj, info)."""
    bm, origin = g.bm, Vector(origin)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    lo = Vector([min(v.co[i] for v in bm.verts) for i in range(3)])
    hi = Vector([max(v.co[i] for v in bm.verts) for i in range(3)])
    for v in bm.verts:
        v.co = to_blender(v.co - origin)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    tris = len(bm.faces)
    bm.free()
    for c in g.cols:
        mesh.materials.append(material(c))
    attr = mesh.color_attributes.new("Col", "BYTE_COLOR", "CORNER")
    for poly in mesh.polygons:
        for li in poly.loop_indices:
            attr.data[li].color_srgb = (*rgb(PAL[g.cols[poly.material_index]]), 1)
    obj = bpy.data.objects.new(name, mesh)
    obj.location = to_blender(origin)
    collection.objects.link(obj)
    return obj, {"triangles": tris, "size": hi - lo, "center": (lo + hi) / 2, "colors": [PAL[c] for c in g.cols]}


def new_collection(name):
    c = bpy.data.collections.new(name)
    bpy.context.scene.collection.children.link(c)
    return c


def export_fbx(path, objs):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    # Vertex data is written as Roblox-space studs: axes baked, object scale 1, no unit trickery.
    bpy.ops.export_scene.fbx(filepath=path, use_selection=True, object_types={"MESH"},
                             axis_forward="Z", axis_up="Y", bake_space_transform=True,
                             global_scale=0.01, apply_scale_options="FBX_SCALE_NONE",
                             mesh_smooth_type="FACE", colors_type="SRGB", use_triangles=True,
                             bake_anim=False, add_leaf_bones=False)


r3 = lambda v: [round(c, 3) + 0.0 for c in v]


def build():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    os.makedirs(OUT, exist_ok=True)

    man_col = new_collection("R6_Mannequin")
    man = []
    for part, c in PARTS.items():
        g = Geo()
        if part == "Head":
            g.lathe([(0.5, -0.625), (0.625, -0.5), (0.625, 0.5), (0.5, 0.625)], 12, "void", c)
        else:
            g.box((2, 2, 1) if part == "Torso" else (1, 2, 1), "void", c)
        man.append(make_object("R6_" + part.replace(" ", ""), g, c, man_col)[0])

    pieces, by_unit, colls = [], {}, {"R6_Mannequin": man_col}
    for unit, faction, role, slots in UNITS:
        colls[unit] = new_collection(unit)
        for slot, fn in slots.items():
            part, attachment, off = SLOTS[slot]
            origin = Vector(PARTS[part]) + Vector(off)
            g = Geo()
            fn(g)
            name = f"{unit}_{slot}"
            obj, info = make_object(name, g, origin, colls[unit])
            assert info["triangles"] <= MAX_TRIS, f"{name}: {info['triangles']} tris"
            by_unit.setdefault(unit, []).append(obj)
            pieces.append({
                "name": name, "unit": unit, "faction": faction, "role": role, "slot": slot,
                "prototype": unit in PROTOTYPE, "file": f"{unit}.fbx",
                "attachPart": part, "attachment": attachment,
                "offset": r3(off), "rotation": [0, 0, 0],
                "size": r3(info["size"]),
                "centerOffset": r3(info["center"] - Vector(PARTS[part])),
                "triangles": info["triangles"], "colors": info["colors"],
            })

    export_fbx(os.path.join(OUT, "r6_mannequin.fbx"), man)
    for unit, objs in by_unit.items():
        export_fbx(os.path.join(OUT, unit + ".fbx"), objs)
    export_fbx(os.path.join(OUT, "gear_all.fbx"), [o for objs in by_unit.values() for o in objs])

    manifest = {
        "units": "studs",
        "axes": "Roblox: +X = character's right, +Y = up, -Z = character's front",
        "notes": "offset/rotation place the piece ORIGIN relative to attachPart's centre (it equals the named "
                 "standard R6 attachment). centerOffset is the piece's bounding-box centre relative to "
                 "attachPart's centre: use it as the weld offset for a MeshPart, whose pivot is its "
                 "bounding-box centre. size is the bounding box. Rotation is always 0 (transforms applied).",
        "r6Parts": {k: list(v) for k, v in PARTS.items()},
        "palette": PAL,
        "pieces": pieces,
    }
    with open(os.path.join(OUT, "manifest.json"), "w") as f:
        json.dump(manifest, f, indent=1)
    return colls, pieces


# ---------------------------------------------------------------- previews

def render(path, colls, placements, target, elev, ortho, res, ground, filter_size=1.5):
    scene = bpy.context.scene
    line = bpy.data.collections.get("Lineup") or new_collection("Lineup")
    for o in list(line.objects):
        bpy.data.objects.remove(o)
    for unit, x, *y, rotz in placements:
        for src in (unit, "R6_Mannequin"):
            e = bpy.data.objects.new(f"{unit}_inst_{src}", None)
            e.instance_type, e.instance_collection = "COLLECTION", colls[src]
            e.location, e.rotation_euler = (x, sum(y), 0), (0, 0, math.radians(rotz))
            line.objects.link(e)
    mesh = bpy.data.meshes.new("Ground")
    bm = bmesh.new()
    bmesh.ops.create_grid(bm, x_segments=1, y_segments=1, size=200)
    bm.to_mesh(mesh)
    bm.free()
    PAL["_ground"] = ground
    _mats.pop("_ground", None)
    mesh.materials.append(material("_ground"))
    line.objects.link(bpy.data.objects.new("Ground", mesh))

    sun = bpy.data.lights.new("Sun", "SUN")
    sun.energy, sun.angle = 2.2, math.radians(8)
    so = bpy.data.objects.new("Sun", sun)
    so.rotation_euler = (math.radians(50), 0, math.radians(-30))
    line.objects.link(so)
    cam = bpy.data.cameras.new("Cam")
    cam.type, cam.ortho_scale = "ORTHO", ortho
    co = bpy.data.objects.new("Cam", cam)
    d = Vector((0, -math.cos(math.radians(elev)), math.sin(math.radians(elev))))
    co.location = Vector(target) + d * 80
    co.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
    line.objects.link(co)
    scene.camera = co

    world = scene.world or bpy.data.worlds.new("World")
    scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes["Background"]
    bg.inputs[0].default_value, bg.inputs[1].default_value = (1, 1, 1, 1), 0.7
    for name in list(colls):  # only the instances render, not the originals stacked at the origin
        bpy.context.view_layer.layer_collection.children[name].exclude = True
    scene.render.engine = "BLENDER_EEVEE_NEXT"
    scene.eevee.taa_render_samples = 16
    scene.view_settings.view_transform = "Standard"
    scene.render.resolution_x, scene.render.resolution_y = res
    scene.render.resolution_percentage = 100
    scene.render.filter_size = filter_size
    scene.render.image_settings.file_format = "PNG"
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    for name in list(colls):
        bpy.context.view_layer.layer_collection.children[name].exclude = False


def upscale(src, dst, k=4):
    import numpy as np
    img = bpy.data.images.load(src)
    w, h = img.size
    px = np.array(img.pixels[:]).reshape(h, w, 4).repeat(k, 0).repeat(k, 1)
    out = bpy.data.images.new("up", w * k, h * k, alpha=True)
    out.pixels = px.ravel()
    out.filepath_raw, out.file_format = dst, "PNG"
    out.save()


def previews(colls):
    os.makedirs(TMP, exist_ok=True)
    row = lambda units, rot, gap=4.6: [(u, (i - (len(units) - 1) / 2) * gap, rot) for i, u in enumerate(units)]
    grey, grass = "#8D97A3", "#7C8F5A"
    out = lambda n: os.path.join(OUT, n)
    render(out("preview_oathbound.png"), colls, row(PROTOTYPE[:4], 28, 5.4), (0, 0, 3.6), 12, 23, (1472, 640), grey)
    render(out("preview_gravemark.png"), colls, row(PROTOTYPE[4:], 28, 5.4), (0, 0, 3.6), 12, 23, (1472, 640), grey)
    render(out("preview_stretch_heads.png"), colls, row(STRETCH, -28, 5), (0, 0, 3.6), 12, 31, (1550, 450), grey)
    # In game the lane is seen from the side and above; team 1 walks right, team 2 walks left.
    # Back row: same units walking the other way, so both the weapon side and the shield side are judged.
    duel = [(u, x, y, r * (90 if i < 4 else -90)) for y, r in ((0, 1), (9, -1))
            for i, (u, x, _) in enumerate(row(PROTOTYPE, 0, 4.4))]
    tiny = os.path.join(TMP, "rts_tiny_raw.png")
    render(tiny, colls, duel, (0, 4.5, 2.6), 50, 37, (192, 96), grass, filter_size=1.0)
    upscale(tiny, out("preview_rts_tiny_4x.png"))
    # Last, so the front line-up is what stays in the saved .blend.
    render(out("preview_lineup.png"), colls, row(PROTOTYPE, -28), (0, 0, 3.6), 12, 39, (1950, 500), grey)


def verify(pieces):
    """Self-check: the FBX round-trips to the sizes and origins the manifest promises."""
    before = set(bpy.data.objects)
    bpy.ops.import_scene.fbx(filepath=os.path.join(OUT, "gear_all.fbx"))
    got = {o.name.split(".")[0]: o for o in set(bpy.data.objects) - before}
    assert len(got) == len(pieces), f"expected {len(pieces)} objects, FBX has {len(got)}"
    for p in pieces:
        o = got[p["name"]]
        bpy.context.view_layer.update()
        # x100: the file is written 1 FBX unit (cm) = 1 stud, which Blender reads back as centimetres.
        # Blender keeps the file's own axes in mesh space, so mesh-local numbers are what Roblox reads.
        for a, b in zip(o.dimensions * 100, p["size"]):
            assert abs(a - b) < 0.02, f"{p['name']} size {tuple(o.dimensions)} != {p['size']}"
        part = Vector(PARTS[p["attachPart"]])
        to_file = o.matrix_world.to_3x3().normalized().inverted()
        origin = to_file @ o.matrix_world.translation * 100
        assert (origin - part - Vector(p["offset"])).length < 0.02, f"{p['name']} origin {tuple(origin)}"
        centre = origin + sum((Vector(c) for c in o.bound_box), Vector()) / 8  # raw vertex data: studs
        assert (centre - part - Vector(p["centerOffset"])).length < 0.02, f"{p['name']} centre {tuple(centre)}"
    for o in got.values():
        bpy.data.objects.remove(o)
    print(f"verify: {len(pieces)} pieces round-trip OK")


if __name__ == "__main__":
    colls, pieces = build()
    if "norender" not in ARGS:
        previews(colls)
        bpy.context.view_layer.layer_collection.children["Lineup"].exclude = True
    bpy.context.preferences.filepaths.save_version = 0  # no .blend1 backups in assets/
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "units_gear.blend"))
    verify(pieces)
    for p in pieces:
        print(f"{p['name']:24s} {p['triangles']:4d} tris  size {p['size']}")
    print("unit totals:", {u: sum(p["triangles"] for p in pieces if p["unit"] == u) for u in PROTOTYPE + STRETCH})
