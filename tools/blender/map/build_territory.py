"""Stylized "jungle canyon" territory kit for Defend the Fort (Blender 4.4, headless). See README.md.

    blender --background --python tools/blender/map/build_territory.py [-- norender]

Modular, painterly, chunky pieces (dark slate walls with moss tops, glowing brush, braziers / rune stones /
obelisks, stylized trees) that tools/studio/bake_territory.luau places around the flat lane. Original art:
generated from primitives, vertex colours only, no textures.

Authored in ROBLOX space (studs; +Y up; walls face the lane on +Z), every piece's origin at the centre of
its footprint on the ground (base at Y = 0), the same convention as tools/blender/statue. Glow pieces are
separate meshes (they become Neon MeshParts) so only they glow. Geometry primitives and the FBX exporter
are shared with tools/blender/units/build_units.py; the in-Studio EditableMesh route reads mesh_data.json.
Outputs in assets/territory/: territory.fbx, mesh_data.json, manifest.json, territory.blend, previews/.
"""
import bpy, bmesh, json, math, os, random, sys
from math import cos, sin, pi
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
OUT = os.path.join(ROOT, "assets", "territory")
ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
sys.path.insert(0, os.path.join(ROOT, "tools", "blender", "units"))
sys.path.insert(0, os.path.join(ROOT, "tools", "blender"))
import build_units as BU  # noqa: E402
import mesh_json  # noqa: E402
from build_units import Geo  # noqa: E402

V3 = Vector
MAX_TRIS = 2500


# ------------------------------------------------------------------ colour helpers (names ARE the hex)

def hexc(h):
    BU.PAL[h] = h
    return h


def mix(a, b, t, steps=6):
    t = round(max(0.0, min(1.0, t)) * steps) / steps
    ca, cb = BU.rgb(a), BU.rgb(b)
    return hexc("#%02X%02X%02X" % tuple(round((x + (y - x) * t) * 255) for x, y in zip(ca, cb)))


SLATE = ["#1F2429", "#2C333A", "#414A53", "#5B656F"]        # dark base -> lit top
MOSS = ["#2E5E2A", "#47802F", "#62A236", "#86C24A"]         # shadowed lip -> sunlit top
BARK = ["#3E2B24", "#5C4034", "#7A5642"]
WARM_STONE = "#4A4254"


def ramp(cols, t):
    t = max(0.0, min(1.0, t)) * (len(cols) - 1)
    i = min(int(t), len(cols) - 2)
    return mix(cols[i], cols[i + 1], t - i)


def solid(g, verts, faces, cols):
    """Closed solid with one colour per face (shared vertices, so normals recalc correctly)."""
    vs = [g.bm.verts.new(v) for v in verts]
    for f, c in zip(faces, cols):
        hexc(c)
        if c not in g.cols:
            g.cols.append(c)
        g.bm.faces.new([vs[i] for i in f]).material_index = g.cols.index(c)


def revolve(g, profile, cols, n=8, at=(0, 0, 0), jitter=0.0, rng=None, phase=0.0, scale=(1, 1)):
    """Lathe around +Y. profile [(r, y)] bottom->top (r = 0 closes with a pole); cols = one colour per band."""
    verts, rows = [], []
    for r, y in profile:
        row = []
        for i in range(1 if r < 1e-6 else n):
            a = phase + 2 * pi * i / n
            j = 1 + (rng.uniform(-jitter, jitter) if rng and r > 1e-6 else 0)
            row.append(len(verts))
            verts.append((at[0] + r * j * cos(a) * scale[0], at[1] + y, at[2] + r * j * sin(a) * scale[1]))
        rows.append(row)
    faces, fc = [], []
    for k, (a, b) in enumerate(zip(rows, rows[1:])):
        for i in range(n):
            j = (i + 1) % n
            if len(a) == 1:
                faces.append((a[0], b[j], b[i]))
            elif len(b) == 1:
                faces.append((a[i], a[j], b[0]))
            else:
                faces.append((a[i], a[j], b[j], b[i]))
            fc.append(cols[k] if not callable(cols[k]) else cols[k](i, n))
    for row, c in ((rows[0], cols[0]), (rows[-1], cols[-1])):
        if len(row) > 1:
            faces.append(tuple(row))
            fc.append(c if not callable(c) else c(0, n))
    solid(g, verts, faces, fc)


def frustum(g, cx, cz, y0, y1, w0, d0, w1, d1, cols, off=(0, 0)):
    """Four-sided tapered block; cols = (sides, top). Bottom is closed in the side colour."""
    x0, z0, x1, z1 = w0 / 2, d0 / 2, w1 / 2, d1 / 2
    v = [(cx - x0, y0, cz - z0), (cx + x0, y0, cz - z0), (cx + x0, y0, cz + z0), (cx - x0, y0, cz + z0),
         (cx + off[0] - x1, y1, cz + off[1] - z1), (cx + off[0] + x1, y1, cz + off[1] - z1),
         (cx + off[0] + x1, y1, cz + off[1] + z1), (cx + off[0] - x1, y1, cz + off[1] + z1)]
    f = [(0, 1, 2, 3), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]
    c = [cols[0], cols[1], cols[0], cols[0], cols[0], cols[0]]
    solid(g, v, f, c)


def blob(g, centre, size, rng, rampcols, sub=1, flat=0.0, jit=0.2, top_ramp=None):
    """Jittered icosphere. Colour by face normal height: `rampcols` ramp from underside to top."""
    tmp = bmesh.new()
    bmesh.ops.create_icosphere(tmp, subdivisions=sub, radius=1.0)
    for v in tmp.verts:
        v.co *= 1 + rng.uniform(-jit, jit)
    tmp.verts.index_update()
    verts = [(centre[0] + v.co.x * size[0], centre[1] + max(v.co.z, -1 + flat) * size[2], centre[2] + v.co.y * size[1]) for v in tmp.verts]
    faces, cols = [], []
    for fc in tmp.faces:
        faces.append([v.index for v in fc.verts])
        n = fc.normal
        up = (n.z + 1) / 2  # icosphere z is up in this temp space
        cols.append(ramp(rampcols, up * 0.9 + rng.uniform(-0.08, 0.08)))
    tmp.free()
    solid(g, verts, faces, cols)


# ------------------------------------------------------------------ walls

def pillar(g, cx, cz, rx, rz, h, rng, n=7, lean=(0.0, 0.0), moss_depth=1.0):
    """Chunky jittered rock column with a mossy overhanging cap (closed solid)."""
    rot = rng.uniform(0, 2 * pi)
    # (height as a fraction of h or absolute, radius factor, band colour t)
    levels = [(0.0, 1.14, 0.0), (0.36 * h, 1.0, 0.25), (0.72 * h, 0.94, 0.5), (h - moss_depth - 0.4, 0.9, 0.7),
              (h - moss_depth, 1.12, None), (h - 0.2, 1.16, None), (h, 0.98, None)]
    rings = []
    for li, (y, rf, _) in enumerate(levels):
        f = y / h
        ring = []
        for i in range(n):
            a = rot + 2 * pi * i / n
            jr = 1 + rng.uniform(-0.16, 0.16)
            ring.append((cx + lean[0] * f * h + rx * rf * jr * cos(a), y + (rng.uniform(-0.3, 0.3) if 0 < li < 4 else 0),
                         cz + lean[1] * f * h + rz * rf * jr * sin(a)))
        rings.append(ring)
    verts = [p for r in rings for p in r]
    top_c = len(verts)
    verts.append((cx + lean[0] * h, h + 0.35, cz + lean[1] * h))
    faces, cols = [], []
    for li in range(len(rings) - 1):
        for i in range(n):
            j = (i + 1) % n
            faces.append((li * n + i, li * n + j, (li + 1) * n + j, (li + 1) * n + i))
            t = levels[li][2]
            if t is None:
                cols.append(ramp(MOSS, 0.15 + 0.3 * (li - 3) + rng.uniform(-0.1, 0.1)))
            else:
                cols.append(ramp(SLATE, t * 0.85 + rng.uniform(-0.1, 0.1) + (0.1 if sin(rot + 2 * pi * i / n) > 0.3 else 0)))
    last = (len(rings) - 1) * n
    for i in range(n):
        faces.append((last + i, last + (i + 1) % n, top_c))
        cols.append(ramp(MOSS, 0.72 + rng.uniform(-0.15, 0.2)))
    faces.append(tuple(range(n)))
    cols.append(SLATE[0])
    solid(g, verts, faces, [hexc(c) for c in cols])


def wall_module(seed, heights, depth=3.1, boulders=2, length=12.0, lean=0.0):
    rng = random.Random(seed)
    g = Geo()
    k = len(heights)
    pillar(g, rng.uniform(-0.5, 0.5), 0.3, length * 0.54, depth * 0.95, min(heights) * 0.62, rng, n=10)  # continuous rock apron
    for i, h in enumerate(heights):
        cx = -length / 2 + length * (i + 0.5) / k
        pillar(g, cx + rng.uniform(-0.4, 0.4), rng.uniform(-0.4, 0.4), length / k * 0.7, depth * rng.uniform(0.92, 1.08), h, rng,
               lean=(rng.uniform(-0.03, 0.03), lean + rng.uniform(-0.02, 0.02)))
    for _ in range(boulders):  # rubble at the foot, mostly on the lane side
        bx = rng.uniform(-length / 2 + 1, length / 2 - 1)
        s = rng.uniform(1.2, 2.0)
        blob(g, (bx, 0, depth * 0.62 + rng.uniform(0, 1.0)), (s, s * 0.9, s * 0.75), rng, SLATE[:3] + MOSS[1:3], flat=0.55)
    return g


def wall_corner(seed):
    rng = random.Random(seed)
    g = Geo()
    for i in range(5):  # a ring of tall columns round a heavier core
        a = 2 * pi * i / 5 + 0.4
        pillar(g, 3.4 * cos(a), 3.4 * sin(a), 2.6, 2.6, rng.uniform(11, 15.5), rng, n=7)
    pillar(g, 0, 0, 3.2, 3.2, 17.5, rng, n=8)
    for _ in range(3):
        a = rng.uniform(0, 2 * pi)
        blob(g, (6 * cos(a), 0, 6 * sin(a)), (2, 1.8, 1.5), rng, SLATE[:3] + MOSS[1:3], flat=0.55)
    return g


# ------------------------------------------------------------------ brush: bright tall grass, glowing tips

TIPS = ["#1B5A2C", "#35903A", "#6FC23C", "#C8EE62"]  # root -> glowing tip


def blade(g, base, length, width, lean, bend, rng):
    """Four-sided tapering blade bent along `bend`; colours ramp root -> glowing tip."""
    fr = [0.0, 0.4, 0.75, 1.0]
    rad = [width, width * 0.85, width * 0.5, 0.0]
    verts, rows = [], []
    ang = rng.uniform(0, pi / 2)
    for f, r in zip(fr, rad):
        c = V3(base) + V3((lean[0] * f * length + bend[0] * f * f * length, f * length * (1 - 0.18 * f),
                           lean[1] * f * length + bend[1] * f * f * length))
        row = []
        for i in range(1 if r < 1e-6 else 4):
            a = ang + pi / 2 * i
            row.append(len(verts))
            verts.append((c.x + r * cos(a), c.y, c.z + r * sin(a)))
        rows.append(row)
    faces, cols = [], []
    for k in range(3):
        a, b = rows[k], rows[k + 1]
        for i in range(4):
            j = (i + 1) % 4
            faces.append((a[i], a[j], b[0]) if len(b) == 1 else (a[i], a[j], b[j], b[i]))
            cols.append(ramp(TIPS, (fr[k] + fr[k + 1]) / 2 + rng.uniform(-0.06, 0.06)))
    faces.append(tuple(rows[0]))
    cols.append(TIPS[0])
    solid(g, verts, faces, [hexc(c) for c in cols])


def brush(seed, radius, count, lo, hi, width):
    rng = random.Random(seed)
    g = Geo()
    for i in range(count):
        a = rng.uniform(0, 2 * pi)
        r = radius * math.sqrt(rng.uniform(0, 1))
        out = r / radius
        ln = rng.uniform(lo, hi) * (1 - 0.35 * out)
        d = rng.uniform(0.03, 0.14) + 0.2 * out
        blade(g, (r * cos(a), 0, r * sin(a)), ln, width * rng.uniform(0.8, 1.15), (d * cos(a), d * sin(a)),
              (rng.uniform(-0.25, 0.25), rng.uniform(-0.25, 0.25)), rng)
    return g


# ------------------------------------------------------------------ landmarks

FIRE = ["#FF8A1F", "#FFB347", "#FFE08A", "#FFF6C8"]
RUNE = ["#38D9C0", "#8FFFEA", "#F2FFFC"]


def brazier_stone(g):
    rng = random.Random(11)
    S = lambda t: ramp(SLATE, t)
    revolve(g, [(1.7, 0), (1.7, 0.45), (1.25, 0.6), (0.7, 1.0), (0.6, 2.3), (0.95, 2.6), (1.55, 3.15), (1.55, 3.45), (1.25, 3.45),
                (0.95, 3.1), (0.0, 3.1)],
            [S(0.2), S(0.45), S(0.35), S(0.3), S(0.55), S(0.4), S(0.75), S(0.5), "#7A2E14", "#3A1A12"], n=8, jitter=0.04, rng=rng)
    for a in (0.6, 2.7, 4.4):  # moss at the foot
        blob(g, (1.5 * cos(a), 0, 1.5 * sin(a)), (0.7, 0.7, 0.5), rng, MOSS[:3], flat=0.5, jit=0.15)


def brazier_flame(g):
    rng = random.Random(12)
    f = lambda t: ramp(FIRE, t)
    revolve(g, [(0.95, 2.95), (0.8, 3.5), (0.45, 4.3), (0.0, 5.3)], [f(0.1), f(0.45), f(0.8)], n=6, jitter=0.12, rng=rng)
    revolve(g, [(0.5, 3.0), (0.4, 3.5), (0.0, 4.5)], [f(0.3), f(0.7)], n=5, at=(0.55, 0, -0.2), rng=rng)
    revolve(g, [(0.45, 3.0), (0.35, 3.4), (0.0, 4.2)], [f(0.4), f(0.8)], n=5, at=(-0.5, 0, 0.3), rng=rng)


def rune_stone(g):
    rng = random.Random(21)
    S = lambda t: ramp(SLATE, t)
    frustum(g, 0, 0, 0, 0.7, 3.3, 2.0, 2.9, 1.7, (S(0.15), S(0.5)))
    frustum(g, 0, 0, 0.7, 4.6, 2.8, 1.6, 2.2, 1.25, (S(0.35), S(0.5)), off=(0.1, 0))
    frustum(g, 0.1, 0, 4.6, 5.3, 2.2, 1.25, 1.2, 0.8, (S(0.7), ramp(MOSS, 0.7)), off=(0.1, 0))
    for a in (1.0, 3.4):
        blob(g, (1.9 * cos(a), 0, 1.4 * sin(a)), (0.8, 0.7, 0.6), rng, MOSS[:3], flat=0.5)


def rune_glow(g):
    z = 0.8 + 0.07   # just proud of the carved face (+Z)
    c = lambda t: hexc(ramp(RUNE, t))
    cx = 0.2
    g.box((0.2, 2.2, 0.12), c(0.6), (cx, 2.7, z))                      # spine
    g.box((1.2, 0.2, 0.12), c(0.6), (cx, 3.7, z))                      # bar
    g.box((0.2, 1.0, 0.12), c(0.8), (cx - 0.6, 3.2, z), (0, 0, 35))   # left arm
    g.box((0.2, 1.0, 0.12), c(0.8), (cx + 0.6, 3.2, z), (0, 0, -35))  # right arm
    g.box((0.9, 0.18, 0.12), c(0.5), (cx, 1.9, z))                    # foot
    g.box((0.35, 0.35, 0.12), c(1.0), (cx, 1.35, z), (0, 0, 45))      # gem


def obelisk_stone(g):
    rng = random.Random(31)
    S = lambda t: ramp(SLATE, t)
    frustum(g, 0, 0, 0, 0.9, 4.2, 4.2, 3.6, 3.6, (S(0.15), S(0.4)))
    frustum(g, 0, 0, 0.9, 1.8, 3.2, 3.2, 2.7, 2.7, (S(0.3), S(0.5)))
    frustum(g, 0, 0, 1.8, 9.8, 2.2, 2.2, 1.3, 1.3, (S(0.45), S(0.6)))
    frustum(g, 0, 0, 9.8, 11.2, 1.3, 1.3, 0.05, 0.05, (S(0.8), S(0.9)))
    for a in (0.5, 2.0, 3.6, 5.2):
        blob(g, (2.4 * cos(a), 0, 2.4 * sin(a)), (0.9, 0.8, 0.7), rng, MOSS[:3], flat=0.5)


def obelisk_glow(g):
    c = lambda t: hexc(ramp(RUNE, t))
    for y, w in ((3.6, 2.0), (6.2, 1.7)):  # glowing bands, a hair proud of the tapering shaft
        frustum(g, 0, 0, y, y + 0.28, w, w, w, w, (c(0.5), c(0.9)))
    revolve(g, [(0.0, 12.0), (0.6, 12.9), (0.0, 14.2)], [c(0.4), c(0.8)], n=4, phase=pi / 4)
    revolve(g, [(0.0, 11.7), (0.6, 12.9)], [c(0.3)], n=4, phase=pi / 4)


# ------------------------------------------------------------------ trees (behind the walls)

def tree_round(g):
    rng = random.Random(41)
    revolve(g, [(1.2, 0), (0.95, 1.2), (0.75, 3.5), (0.6, 6.5)], [ramp(BARK, 0.2), ramp(BARK, 0.5), ramp(BARK, 0.8)], n=6, jitter=0.06, rng=rng)
    LEAF = ["#2B7A3C", "#4FB03E", "#8EE04A", "#C4F26A"]
    for c, s in (((0, 8.2, 0), 4.6), ((2.6, 7.2, 0.6), 3.0), ((-2.5, 7.4, -0.8), 3.2), ((0.3, 10.6, -0.4), 3.0), ((-0.5, 7.2, 2.6), 2.8)):
        blob(g, c, (s, s, s * 0.9), rng, LEAF, sub=1, jit=0.16)


def tree_pine(g):
    rng = random.Random(42)
    revolve(g, [(1.0, 0), (0.7, 2.5), (0.5, 5)], [ramp(BARK, 0.3), ramp(BARK, 0.6)], n=6, rng=rng, jitter=0.05)
    NEE = ["#173F3A", "#1F6B4A", "#3A9A58", "#7CD068"]
    y, r = 3.2, 5.6
    for k in range(5):
        top = y + 4.2 - k * 0.5
        revolve(g, [(r, y), (r * 0.82, y + 0.9), (0.0, top)], [ramp(NEE, 0.05 + k * 0.05), ramp(NEE, 0.45 + k * 0.12)], n=8, jitter=0.1, rng=rng,
                phase=rng.uniform(0, 1))
        y += 2.6 - k * 0.15
        r *= 0.8


def tree_twisted(g):
    rng = random.Random(43)
    revolve(g, [(1.3, 0), (0.9, 2.0), (0.8, 4.0)], [ramp(BARK, 0.3), ramp(BARK, 0.55)], n=6, rng=rng, jitter=0.1)
    revolve(g, [(0.85, 0), (0.65, 2.6)], [ramp(BARK, 0.65)], n=6, at=(0.5, 3.9, 0), rng=rng, jitter=0.1)
    revolve(g, [(0.7, 0), (0.5, 2.4)], [ramp(BARK, 0.75)], n=6, at=(1.3, 6.3, 0.3), rng=rng, jitter=0.1)
    LEAF = ["#3F8A3A", "#74C443", "#B6E85A", "#E2F98A"]
    for c, s in (((1.4, 9.2, 0.3), (5.2, 4.4, 2.6)), ((-1.8, 8.2, -0.6), (3.8, 3.4, 2.2)), ((4.4, 8.6, 1.6), (3.0, 2.8, 1.8))):
        blob(g, c, s, rng, LEAF, sub=1, jit=0.14, flat=0.3)


# ------------------------------------------------------------------ the kit

WALLS = [
    ("Wall_A", lambda: wall_module(101, [10.0, 13.0, 11.0])),
    ("Wall_B", lambda: wall_module(102, [14.0, 18.0, 13.0], lean=-0.02)),
    ("Wall_C", lambda: wall_module(103, [7.0, 9.0, 8.0, 10.0], boulders=3)),
    ("Wall_D", lambda: wall_module(104, [12.0, 8.0, 15.0], lean=0.03)),
    ("Wall_Corner", lambda: wall_corner(105)),
]


def piece_fn(fn):
    def build():
        g = Geo()
        fn(g)
        return g
    return build


KIT = [  # (name, builder, group, Roblox material, glow)
    *[(n, b, "wall", "SmoothPlastic", False) for n, b in WALLS],
    ("Brush_A", lambda: brush(201, 2.4, 26, 5.0, 8.0, 0.34), "brush", "SmoothPlastic", False),
    ("Brush_B", lambda: brush(202, 1.4, 12, 3.6, 5.4, 0.3), "brush", "SmoothPlastic", False),
    ("Brush_Tall", lambda: brush(203, 1.9, 16, 8.0, 12.0, 0.36), "brush", "SmoothPlastic", False),
    ("Brazier_Stone", piece_fn(brazier_stone), "landmark", "SmoothPlastic", False),
    ("Brazier_Flame", piece_fn(brazier_flame), "landmark", "Neon", True),
    ("RuneStone_Stone", piece_fn(rune_stone), "landmark", "SmoothPlastic", False),
    ("RuneStone_Glow", piece_fn(rune_glow), "landmark", "Neon", True),
    ("Obelisk_Stone", piece_fn(obelisk_stone), "landmark", "SmoothPlastic", False),
    ("Obelisk_Glow", piece_fn(obelisk_glow), "landmark", "Neon", True),
    ("Tree_Round", piece_fn(tree_round), "tree", "SmoothPlastic", False),
    ("Tree_Pine", piece_fn(tree_pine), "tree", "SmoothPlastic", False),
    ("Tree_Twisted", piece_fn(tree_twisted), "tree", "SmoothPlastic", False),
]

r3 = lambda v: [round(x, 3) + 0.0 for x in v]


def build():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    os.makedirs(os.path.join(OUT, "previews"), exist_ok=True)
    coll = BU.new_collection("Territory")
    objs, pieces = [], []
    for name, fn, group, material, glow in KIT:
        obj, info = BU.make_object(name, fn(), (0, 0, 0), coll)
        assert info["triangles"] <= MAX_TRIS, f"{name}: {info['triangles']} tris"
        lo = info["center"] - info["size"] / 2
        assert lo.y >= -1.0, f"{name} sinks {lo.y}"
        objs.append(obj)
        pieces.append({"name": name, "group": group, "material": material, "glow": glow, "size": r3(info["size"]),
                       "center": r3(info["center"]), "triangles": info["triangles"], "colors": len(info["colors"])})
    BU.export_fbx(os.path.join(OUT, "territory.fbx"), objs)
    mesh_json.dump(os.path.join(OUT, "mesh_data.json"), objs)
    manifest = {
        "units": "studs",
        "axes": "Roblox: +Y up. Walls face the lane on +Z. Origin = centre of the footprint on the ground (base at Y = 0).",
        "notes": "center = bounding-box centre relative to the origin (= MeshPart position relative to the placement point). "
                 "Vertex colours only: MeshPart.Color stays white (glow pieces may be tinted), no TextureID. "
                 "glow pieces are Neon MeshParts that share the origin of their *_Stone / flame-bowl partner.",
        "pieces": pieces,
    }
    with open(os.path.join(OUT, "manifest.json"), "w") as f:
        json.dump(manifest, f, indent=1)
    return coll, objs, pieces


def verify(pieces):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.fbx(filepath=os.path.join(OUT, "territory.fbx"))
    got = {o.name.split(".")[0]: o for o in set(bpy.data.objects) - before}
    assert len(got) == len(pieces), f"expected {len(pieces)} objects, FBX has {len(got)}"
    for p in pieces:
        o = got[p["name"]]
        bpy.context.view_layer.update()
        for a, b in zip(o.dimensions * 100, p["size"]):
            assert abs(a - b) < 0.02, f"{p['name']} size {tuple(o.dimensions)} != {p['size']}"
        to_file = o.matrix_world.to_3x3().normalized().inverted()
        origin = to_file @ o.matrix_world.translation * 100
        assert origin.length < 0.02, f"{p['name']} origin {tuple(origin)}"
        centre = origin + sum((Vector(c) for c in o.bound_box), Vector()) / 8
        assert (centre - Vector(p["center"])).length < 0.02, f"{p['name']} centre {tuple(centre)}"
    for o in got.values():
        bpy.data.objects.remove(o)
    print(f"verify: {len(pieces)} pieces round-trip OK")


def render(objs, pieces):
    scene = bpy.context.scene
    line = BU.new_collection("Lineup")
    xs = {}
    cols = {"wall": 0, "brush": 0, "landmark": 0, "tree": 0}
    rows = {"wall": 0.0, "brush": 22.0, "landmark": 40.0, "tree": 62.0}
    for o, p in zip(objs, pieces):
        stem = p["name"].replace("_Flame", "_Stone").replace("_Glow", "_Stone")
        if stem not in xs:
            xs[stem] = cols[p["group"]] * 17.0 if p["group"] != "brush" else cols[p["group"]] * 9.0
            cols[p["group"]] += 1
        inst = bpy.data.objects.new(o.name + "_i", o.data)
        inst.location = BU.to_blender(V3((xs[stem], 0, rows[p["group"]])))
        line.objects.link(inst)
    for o in objs:
        o.hide_render = True
    mesh = bpy.data.meshes.new("Ground")
    bm = bmesh.new()
    bmesh.ops.create_grid(bm, x_segments=1, y_segments=1, size=300)
    bm.to_mesh(mesh)
    bm.free()
    BU.PAL["_ground"] = "#6FB04A"
    mesh.materials.append(BU.material("_ground"))
    line.objects.link(bpy.data.objects.new("Ground", mesh))
    sun = bpy.data.lights.new("Sun", "SUN")
    sun.energy, sun.angle = 3.0, math.radians(10)
    so = bpy.data.objects.new("Sun", sun)
    so.rotation_euler = (math.radians(50), 0, math.radians(-35))
    line.objects.link(so)
    world = scene.world or bpy.data.worlds.new("World")
    scene.world, world.use_nodes = world, True
    bg = world.node_tree.nodes["Background"]
    bg.inputs[0].default_value, bg.inputs[1].default_value = (0.75, 0.85, 1, 1), 0.9
    scene.render.engine = "BLENDER_EEVEE_NEXT"
    scene.eevee.taa_render_samples = 12
    scene.view_settings.view_transform = "Standard"
    scene.render.image_settings.file_format = "PNG"
    cam = bpy.data.cameras.new("Cam")
    cam.type = "PERSP"
    co = bpy.data.objects.new("Cam", cam)
    line.objects.link(co)
    scene.camera = co

    def shot(name, target, pos, res, lens=40):
        cam.lens = lens
        co.location = BU.to_blender(V3(pos))
        co.rotation_euler = (BU.to_blender(V3(target)) - co.location).to_track_quat("-Z", "Y").to_euler()
        scene.render.resolution_x, scene.render.resolution_y = res
        scene.render.resolution_percentage = 100
        scene.render.filepath = os.path.join(OUT, "previews", name)
        bpy.ops.render.render(write_still=True)

    shot("walls.png", (34, 6, 0), (34, 20, 44), (640, 360), 45)
    shot("brush_landmarks.png", (25, 5, 30), (25, 26, 78), (640, 360), 50)
    shot("trees.png", (17, 7, 62), (17, 16, 92), (640, 360), 45)
    # lane view: a wall run seen from the lane at RTS-ish height
    for o in objs:
        o.hide_render = True
    line.objects.link(bpy.data.objects.new("noop", None))


if __name__ == "__main__":
    coll, objs, pieces = build()
    if "norender" not in ARGS:
        render(objs, pieces)
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "territory.blend"))
    verify(pieces)
    for p in pieces:
        print(f"{p['name']:18s} {p['triangles']:5d} tris  {p['colors']:3d} cols  size {p['size']}")
    print("total tris:", sum(p["triangles"] for p in pieces))
