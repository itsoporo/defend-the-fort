"""Defend the Fort - lane map generator (Blender 4.4, headless).

    blender --background --python tools/blender/map/build_map.py [-- --no-render]

Builds everything from code and writes assets/map/ (blend, FBX, previews, IMPORT.md, manifest.json).

Coordinates: 1 Blender unit = 1 stud. Blender X = Roblox X, Blender Z = Roblox Y (up),
Blender Y = Roblox -Z. The FBX exporter's default -Z forward / Y up does that conversion,
so the FBX files are already in Roblox axes.
Both forts are authored on the team-1 side (X < 0); Gravemark is mirrored in X at the end.
"""
import bpy, bmesh, json, math, os, random, sys
from math import radians, sin, cos, sqrt
from mathutils import Vector, Matrix, Euler, noise

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
OUT = os.path.join(REPO, "assets", "map")
ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
RENDER = "--no-render" not in ARGS

# ---- constants mirrored from src/shared/Config/Game.luau (Roblox coords: x, z) ----
HALF_LEN, HALF_WID = 230, 60
KEEP_X = 200
RESOURCES = [  # type, x, z, rich
    ("Gold", -170, 34, False), ("Gold", -170, -34, False), ("Mana", -150, -48, False),
    ("Gold", 170, 34, False), ("Gold", 170, -34, False), ("Mana", 150, 48, False),
    ("Gold", 0, 26, True), ("Gold", 0, -26, True), ("Mana", 0, 0, True),
]
# ---- layout ----
TER_X, TER_Y, STEP = 260, 90, 5      # terrain half extents
FLAT_X, FLAT_Y = 240, 65             # flat (height 0) inside this rectangle
BACK_X = 230                         # bay door mouths (front face of the back wall)
FRONT_X = 140                        # front wall centre line
WALK_Y = 8.0                         # walkway height on the front wall
BAY_W, BAY_DEP = 17.0, 6.0
BAYS = ["MineOffice", "Barracks", "Range", "Keep", "Shrine", "ColossusPit", "Aerie"]  # Roblox Z -51 .. +51

PAL = {
    "grass_a": "#6FA24B", "grass_b": "#7DB052", "grass_c": "#5F9444",
    "dirt_a": "#B8915F", "dirt_b": "#A98253", "dirt_edge": "#93894E",
    "rock_a": "#7F7D7A", "rock_b": "#6B6967", "rock_c": "#908D88", "cliff_top": "#557A3D",
    "heart_a": "#3A3B2D", "heart_b": "#46412F", "heart_c": "#2F3327",
    "yard_oath_a": "#C2BCAC", "yard_oath_b": "#B3AD9C", "yard_grave_a": "#75635F", "yard_grave_b": "#685755", "heart_path": "#5C4E3B",
    "o_stone": "#A3A9B2", "o_stone_d": "#848A94", "o_trim": "#DADCDF", "o_blue": "#2B5EA8",
    "o_blue_d": "#1F4680", "o_gold": "#D9AD42", "o_steel": "#9AA3AD", "o_ivory": "#E5E0D5",
    "g_stone": "#4B4652", "g_stone_d": "#322E37", "g_black": "#1C1B1F", "g_crimson": "#9E1F24",
    "g_crimson_d": "#6E1519", "g_bone": "#CFC6B4", "g_iron": "#5E4B45",
    "recess": "#0D0C10", "wood": "#7A5230", "wood_d": "#5E4632", "iron": "#26282E",
    "pine": "#2F6B3A", "pine_d": "#27592F", "leaf": "#4E9A3E", "leaf_l": "#63AE48",
    "trunk": "#5E4632", "deadwood": "#4A3F38",
    "stone_n": "#8D8C87", "stone_n_d": "#6F6E6A", "standing": "#5B5F66",
    "glow_gold": "#F2B830", "glow_gold_l": "#FFE46B", "glow_mana": "#3F8CF0", "glow_mana_l": "#9AD0FF",
    "glow_holy": "#5CA8FF", "glow_green": "#78C83C", "glow_amber": "#E89A2B",
}
OATH = dict(id="Oathbound", oath=True, stone="o_stone", stone_d="o_stone_d", trim="o_trim", pri="o_blue",
            pri_d="o_blue_d", acc="o_gold", glow="glow_holy", bone="o_ivory", metal="o_steel", wood="wood")
GRAVE = dict(id="Gravemark", oath=False, stone="g_stone", stone_d="g_stone_d", trim="g_black", pri="g_crimson",
             pri_d="g_crimson_d", acc="g_bone", glow="glow_green", bone="g_bone", metal="g_iron", wood="wood_d")


def hex2rgb(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) / 255 for i in (0, 2, 4))


def s2l(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


_mats = {}


def get_mat(name):
    if name not in _mats:
        m = bpy.data.materials.new("M_" + name)
        m.use_nodes = True
        b = m.node_tree.nodes["Principled BSDF"]
        col = tuple(s2l(c) for c in hex2rgb(PAL[name])) + (1,)
        b.inputs["Base Color"].default_value = col
        b.inputs["Roughness"].default_value = 0.9
        if name.startswith("glow_"):
            b.inputs["Emission Color"].default_value = col
            b.inputs["Emission Strength"].default_value = 1.2
        m.diffuse_color = col
        _mats[name] = m
    return _mats[name]


def TR(c, rot=(0, 0, 0)):
    return Matrix.Translation(c) @ Euler([radians(a) for a in rot]).to_matrix().to_4x4()


class Builder:
    """Accumulates flat-coloured chunky geometry into one mesh object."""

    def __init__(self, name):
        self.name, self.bm, self.mats = name, bmesh.new(), []
        self.M, self.stack = Matrix.Identity(4), []

    def push(self, M):
        self.stack.append(self.M)
        self.M = self.M @ M

    def pop(self):
        self.M = self.stack.pop()

    def mi(self, mat):
        if mat not in self.mats:
            self.mats.append(mat)
        return self.mats.index(mat)

    def add(self, verts, faces, mat, M=None):
        T = self.M @ M if M is not None else self.M
        mi = self.mi(mat)
        bv = [self.bm.verts.new(T @ Vector(v)) for v in verts]
        for f in faces:
            self.bm.faces.new([bv[i] for i in f]).material_index = mi

    def box(self, c, size, mat, rot=(0, 0, 0), taper=(1, 1)):
        x, y, z = (v / 2 for v in size)
        tx, ty = taper
        v = [(-x, -y, -z), (x, -y, -z), (x, y, -z), (-x, y, -z),
             (-x * tx, -y * ty, z), (x * tx, -y * ty, z), (x * tx, y * ty, z), (-x * tx, y * ty, z)]
        f = [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]
        self.add(v, f, mat, TR(c, rot))

    def bbox(self, lo, hi, mat):
        self.box([(a + b) / 2 for a, b in zip(lo, hi)], [abs(b - a) for a, b in zip(lo, hi)], mat)

    def cyl(self, base, r0, r1, h, n, mat, rot=(0, 0, 0), phase=0.0):
        """Frustum (r1 > 0) or cone (r1 == 0) along local +Z, base centre at `base`."""
        ring = lambda r, z: [(r * cos(phase + 2 * math.pi * i / n), r * sin(phase + 2 * math.pi * i / n), z) for i in range(n)]
        v = ring(r0, 0)
        f = [tuple(range(n))]
        if r1 > 0:
            v += ring(r1, h)
            f += [tuple(range(n, 2 * n))] + [(i, (i + 1) % n, n + (i + 1) % n, n + i) for i in range(n)]
        else:
            v.append((0, 0, h))
            f += [(i, (i + 1) % n, n) for i in range(n)]
        self.add(v, f, mat, TR(base, rot))

    def prism(self, pts, d0, d1, mat, axis="x"):
        """Polygon `pts` extruded from d0 to d1 along `axis`; pts are the two other coords in xyz order."""
        P = {"x": lambda a, b, d: (d, a, b), "y": lambda a, b, d: (a, d, b), "z": lambda a, b, d: (a, b, d)}[axis]
        n = len(pts)
        v = [P(a, b, d0) for a, b in pts] + [P(a, b, d1) for a, b in pts]
        f = [tuple(range(n)), tuple(range(n, 2 * n))] + [(i, (i + 1) % n, n + (i + 1) % n, n + i) for i in range(n)]
        self.add(v, f, mat)

    def rock(self, base, size, mat, seed, sub=2, rotz=0.0, sink=0.0):
        """Jittered icosphere with a flat bottom; `base` is the base centre, `size` the full extents."""
        rng = random.Random(seed)
        tmp = bmesh.new()
        bmesh.ops.create_icosphere(tmp, subdivisions=sub, radius=1.0)
        for v in tmp.verts:
            v.co *= rng.uniform(0.78, 1.15)
            v.co.z = max(v.co.z, -0.45)
        tmp.verts.index_update()
        verts = [(v.co.x * size[0] / 2.2, v.co.y * size[1] / 2.2, (v.co.z + 0.45) * size[2] / 1.55 - sink * size[2]) for v in tmp.verts]
        faces = [[v.index for v in f.verts] for f in tmp.faces]
        tmp.free()
        self.add(verts, faces, mat, TR(base, (0, 0, rotz)))

    def finish(self, coll, origin=(0, 0, 0), flip_x=False, recalc=True):
        bm, O = self.bm, Vector(origin)
        if flip_x:
            O.x = -O.x
        for v in bm.verts:
            if flip_x:
                v.co.x = -v.co.x
            v.co -= O
        if recalc:
            bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        bmesh.ops.triangulate(bm, faces=bm.faces[:])
        me = bpy.data.meshes.new(self.name)
        bm.to_mesh(me)
        bm.free()
        for m in self.mats:
            me.materials.append(get_mat(m))
        ca = me.color_attributes.new("Col", "BYTE_COLOR", "CORNER")
        cols = [hex2rgb(PAL[m]) + (1.0,) for m in self.mats]
        for p in me.polygons:
            for li in p.loop_indices:
                ca.data[li].color_srgb = cols[p.material_index]
        obj = bpy.data.objects.new(self.name, me)
        obj.location = O
        coll.objects.link(obj)
        return obj


def new_coll(name):
    c = bpy.data.collections.new(name)
    bpy.context.scene.collection.children.link(c)
    return c


# =============================================================== terrain
def flat_d(x, y):
    return max(abs(x) - FLAT_X, abs(y) - FLAT_Y, 0.0)


def height(x, y):
    d = flat_d(x, y)
    if d <= 0:
        return 0.0
    t = min(d / 15.0, 1.0)
    s = t * t * (3 - 2 * t)
    return s * (9 + 5 * noise.noise(Vector((x * 0.035, y * 0.035, 3.7))) + 1.5 * noise.noise(Vector((x * 0.11, y * 0.11, 9.1))))


def in_heart(x, y, n1=0.0):
    return (x / 42) ** 2 + (y / 80) ** 2 < 1 + 0.3 * n1


def terrain_mat(cx, cy, hc):
    n1 = noise.noise(Vector((cx * 0.02, cy * 0.02, 0.0)))
    n2 = noise.noise(Vector((cx * 0.09, cy * 0.09, 5.0)))
    ax, ay = abs(cx), abs(cy)
    if flat_d(cx, cy) > 0:
        if hc < 1.5:
            return "heart_c" if in_heart(cx, cy, n1) else "grass_c"
        if hc < 8.5:
            return ("rock_a", "rock_b", "rock_c")[int((n2 + 1) * 1.49)]
        return "cliff_top" if n2 > -0.15 else "rock_a"
    if in_heart(cx, cy, n1):
        if ay < 10 and ax > 20:
            return "heart_path"  # worn trail keeps the lane readable through the Heart
        return "heart_b" if n2 > 0.15 else ("heart_c" if n2 < -0.3 else "heart_a")
    if ax > FRONT_X:
        if ay < 10 and ax < 185:
            return "dirt_a" if n2 > 0 else "dirt_b"
        f = "oath" if cx < 0 else "grave"
        return f"yard_{f}_a" if (int(cx // 5) + int(cy // 5)) % 2 == 0 else f"yard_{f}_b"
    if ay < 10:
        return "dirt_a" if n2 > 0 else "dirt_b"
    if ay < 15 and n2 > 0.1:
        return "dirt_edge"
    return "grass_b" if n1 > 0.15 else ("grass_c" if n1 < -0.2 or n2 < -0.45 else "grass_a")


def build_terrain(coll):
    B = Builder("Map_Terrain")
    bm = B.bm
    xs = [-TER_X + STEP * i for i in range(2 * TER_X // STEP + 1)]
    ys = [-TER_Y + STEP * j for j in range(2 * TER_Y // STEP + 1)]
    V = [[bm.verts.new((x, y, height(x, y))) for y in ys] for x in xs]
    L = [[bm.verts.new((x, y, -8.0)) if i in (0, len(xs) - 1) or j in (0, len(ys) - 1) else None
          for j, y in enumerate(ys)] for i, x in enumerate(xs)]
    for i in range(len(xs) - 1):
        for j in range(len(ys) - 1):
            q = (V[i][j], V[i + 1][j], V[i + 1][j + 1], V[i][j + 1])
            f = bm.faces.new(q)
            f.material_index = B.mi(terrain_mat(xs[i] + STEP / 2, ys[j] + STEP / 2, sum(v.co.z for v in q) / 4))
    skirt = []
    for i in range(len(xs) - 1):
        for j in (0, len(ys) - 1):
            skirt.append(bm.faces.new((V[i][j], V[i + 1][j], L[i + 1][j], L[i][j])))
    for j in range(len(ys) - 1):
        for i in (0, len(xs) - 1):
            skirt.append(bm.faces.new((V[i][j], V[i][j + 1], L[i][j + 1], L[i][j])))
    for f in skirt:
        f.material_index = B.mi("rock_b")
        f.normal_update()
        c = f.calc_center_median()
        if f.normal.dot(Vector((c.x / TER_X, c.y / TER_Y, 0))) < 0:
            f.normal_flip()
    obj = B.finish(coll, recalc=False)
    for v in obj.data.vertices:  # self-check: units walk at Y = 0
        if abs(v.co.x) <= HALF_LEN and abs(v.co.y) <= HALF_WID:
            assert v.co.z == 0.0, "playable area is not flat"
    return obj


# =============================================================== props (origin = base centre)
def crystal(B, kind, rich, seed):
    rng = random.Random(seed)
    main, light = f"glow_{kind}", f"glow_{kind}_l"
    R, H, n = (4.2, 8.5, 8) if rich else (2.8, 4.8, 4)
    B.rock((0, 0, 0), (R * 2, R * 2, R * 0.55), "rock_b", seed, sub=1)

    def shard(M, r, h):
        B.push(M)
        B.cyl((0, 0, 0), r, r * 0.85, h * 0.72, 6, main)
        B.cyl((0, 0, h * 0.72), r * 0.85, 0, h * 0.28, 6, light)
        B.pop()

    shard(TR((0, 0, 0.2), (rng.uniform(-6, 6), rng.uniform(-6, 6), 0)), R * 0.27, H)
    for i in range(n):
        a = 360 / n * i + rng.uniform(-15, 15)
        M = TR((R * 0.5 * cos(radians(a)), R * 0.5 * sin(radians(a)), 0.2), (0, 0, a)) @ TR((0, 0, 0), (0, rng.uniform(18, 40), rng.uniform(0, 60)))
        shard(M, R * rng.uniform(0.15, 0.21), H * rng.uniform(0.42, 0.72))


def wall_segment(B, seed=0):  # 8 long (X), snaps end to end
    B.box((0, 0, 3), (8, 3, 6), "stone_n")
    B.box((0, 0, 6.4), (8, 3.6, 0.8), "stone_n_d")
    for x in (-2, 2):
        B.box((x, 0, 7.4), (2, 3.6, 1.2), "stone_n")


def gate(B, seed=0):  # same 8-stud module as the wall segment
    for x in (-3.2, 3.2):
        B.box((x, 0, 4.25), (1.6, 3.6, 8.5), "stone_n")
    B.box((0, 0, 8.2), (4.8, 3.2, 1.6), "stone_n_d")
    B.box((0, 0, 3.7), (4.8, 0.8, 7.4), "wood")
    for z in (1.8, 5.4):
        B.box((0, 0, z), (4.8, 1.1, 0.5), "iron")
    B.box((0, 0, 3.7), (0.35, 1.0, 7.4), "iron")
    for x in (-3.2, 3.2):
        B.box((x, 0, 9.0), (1.6, 3.6, 1.0), "stone_n_d")


def tower_base(B, seed=0):  # hollow until powered: dark socket on top
    B.box((0, 0, 0.6), (7, 7, 1.2), "stone_n_d")
    B.box((0, 0, 5.7), (6, 6, 9), "stone_n", taper=(0.85, 0.85))
    B.box((0, 0, 10.7), (6.6, 6.6, 1.0), "stone_n_d")
    for sx in (-1, 1):
        for sy in (-1, 1):
            B.box((sx * 2.5, sy * 2.5, 11.9), (1.6, 1.6, 1.4), "stone_n")
    B.box((0, 0, 11.2), (3.2, 3.2, 0.5), "recess")
    B.box((0, -2.95, 3.4), (2.2, 0.6, 4.4), "recess")


def tree_pine(B, seed=0):
    B.cyl((0, 0, 0), 0.7, 0.5, 3, 6, "trunk")
    for i, (r, h, z) in enumerate(((3.2, 4.5, 2.2), (2.5, 4.0, 4.8), (1.7, 3.6, 7.2))):
        B.cyl((0, 0, z), r, 0, h, 7, "pine" if i % 2 == 0 else "pine_d", phase=i * 0.4)


def tree_round(B, seed=0):
    B.cyl((0, 0, 0), 0.8, 0.55, 4.5, 6, "trunk")
    B.rock((0, 0, 3.4), (7, 7, 5.5), "leaf", seed + 1, sub=2)
    B.rock((1.4, 0.8, 6.3), (4.5, 4.5, 3.6), "leaf_l", seed + 2, sub=1)


def tree_dead(B, seed=0):
    B.cyl((0, 0, 0), 0.9, 0.3, 8, 5, "deadwood", rot=(3, -4, 0))
    for z, a, t in ((4.0, 20, 55), (5.4, 150, 48), (6.4, 260, 40)):
        B.push(TR((0, 0, z), (0, 0, a)))
        B.cyl((0, 0, 0), 0.32, 0.1, 3.6, 4, "deadwood", rot=(0, t, 0))
        B.pop()


def rock_a(B, seed=0):
    B.rock((0, 0, 0), (6, 5, 4), "rock_a", seed + 11, sub=2)
    B.rock((2.6, 1.4, 0), (2.6, 2.4, 1.8), "rock_b", seed + 12, sub=1)


def rock_b(B, seed=0):
    B.rock((0, 0, 0), (4, 4.5, 6.5), "rock_b", seed + 21, sub=2)
    B.rock((-2.0, 1.2, 0), (2.4, 2.6, 2.2), "rock_c", seed + 22, sub=1)


def standing_stone(B, seed=0):
    B.box((0, 0, 4), (2.6, 1.6, 8), "standing", taper=(0.7, 0.7))
    B.box((0, 0, 5), (0.55, 1.9, 2.6), "glow_amber")
    B.rock((1.2, 0.3, 0), (2.0, 2.2, 1.2), "rock_b", seed + 31, sub=1)


PROPS = [
    ("Prop_Crystal_Gold", lambda B, s=0: crystal(B, "gold", False, 3)),
    ("Prop_Crystal_Gold_Rich", lambda B, s=0: crystal(B, "gold", True, 4)),
    ("Prop_Crystal_Mana", lambda B, s=0: crystal(B, "mana", False, 5)),
    ("Prop_Crystal_Mana_Rich", lambda B, s=0: crystal(B, "mana", True, 6)),
    ("Prop_Wall_Segment", wall_segment), ("Prop_Gate", gate), ("Prop_Tower_Base", tower_base),
    ("Prop_Tree_Pine", tree_pine), ("Prop_Tree_Round", tree_round), ("Prop_Tree_Dead", tree_dead),
    ("Prop_Rock_A", rock_a), ("Prop_Rock_B", rock_b), ("Prop_StandingStone", standing_stone),
]


# =============================================================== dressing, cliffs, heart
GIANT_TREES = [(2.0, 77.0), (-3.0, -77.0)]


def build_cliffs(coll):
    B, rng = Builder("Map_Cliffs"), random.Random(7)
    spots = []
    x = -256.0
    while x < 256:
        for s in (-1, 1):
            spots.append((x + rng.uniform(-3, 3), s * rng.uniform(72, 84)))
        x += rng.uniform(9, 13)
    y = -84.0
    while y < 84:
        for s in (-1, 1):
            spots.append((s * rng.uniform(247, 255), y + rng.uniform(-3, 3)))
        y += rng.uniform(10, 14)
    for i, (x, y) in enumerate(spots):
        if any((x - gx) ** 2 + (y - gy) ** 2 < 14 ** 2 for gx, gy in GIANT_TREES):
            continue
        size = (rng.uniform(9, 16), rng.uniform(8, 14), rng.uniform(6, 13))
        B.rock((x, y, height(x, y)), size, rng.choice(("rock_a", "rock_b", "rock_c")), 100 + i, sub=2, rotz=rng.uniform(0, 360), sink=0.3)
    return B.finish(coll)


def build_dressing(coll):
    B, rng, placed = Builder("Map_Dressing"), random.Random(11), []
    tries = 0
    while len(placed) < 95 and tries < 5000:
        tries += 1
        x, y = rng.uniform(-TER_X + 3, TER_X - 3), rng.uniform(-TER_Y + 3, TER_Y - 3)
        d = flat_d(x, y)
        if d < 2.5 or any((x - px) ** 2 + (y - py) ** 2 < 6.5 ** 2 for px, py in placed):
            continue
        if any((x - gx) ** 2 + (y - gy) ** 2 < 12 ** 2 for gx, gy in GIANT_TREES):
            continue
        placed.append((x, y))
        k = rng.random()
        near_heart = abs(x) < 45
        if k < 0.2:
            fn, sink = rng.choice((rock_a, rock_b)), 0.6
        elif near_heart:
            fn, sink = (tree_dead if k < 0.65 else tree_pine), 0.8
        else:
            fn, sink = (tree_pine if k < 0.7 else (tree_round if k < 0.95 else tree_dead)), 0.8
        s = rng.uniform(0.85, 1.35)
        B.push(Matrix.Translation((x, y, height(x, y) - sink)) @ Matrix.Rotation(rng.uniform(0, 6.28), 4, "Z") @ Matrix.Scale(s, 4))
        fn(B, len(placed))
        B.pop()
    return B.finish(coll)


def build_heart(coll):
    B, rng = Builder("Heart_Stones"), random.Random(21)
    for ang in (40, 75, 105, 140, -40, -75, -105, -140):
        pair = abs(ang) in (75, 105)
        x, y = 15 * cos(radians(ang)), 15 * sin(radians(ang))
        rot = (0, 0, 0) if pair else (rng.uniform(-6, 6), rng.uniform(-6, 6), ang + 90 + rng.uniform(-15, 15))
        B.push(TR((x, y, -0.4), rot) @ Matrix.Scale(1.2 if pair else rng.uniform(0.95, 1.35), 4))
        standing_stone(B, ang)
        B.pop()
    for s in (-1, 1):  # trilithon lintels over the two stone pairs
        B.box((0, s * 14.5, 9.6), (11.5, 2.4, 1.6), "standing", rot=(0, s * 2, 0))
    for ang in (50, 130, -50, -130):
        x, y = 34 * cos(radians(ang)), 34 * sin(radians(ang))
        B.push(TR((x, y, -0.5), (rng.uniform(-9, 9), rng.uniform(-9, 9), rng.uniform(0, 360))) @ Matrix.Scale(0.8, 4))
        standing_stone(B, ang + 500)
        B.pop()
    for sx in (-1, 1):  # Wildkin totems by the rich veins
        for sy in (-1, 1):
            B.push(TR((sx * 9, sy * 37, 0), (0, 0, rng.uniform(0, 360))))
            B.cyl((0, 0, -0.3), 0.4, 0.3, 6.3, 5, "wood_d")
            B.box((0, 0, 6.3), (1.5, 1.3, 1.3), "g_bone")
            for h in (-1, 1):
                B.cyl((h * 0.6, 0, 6.6), 0.35, 0, 1.8, 4, "g_bone", rot=(0, h * 50, 0))
            B.box((0, 0, 4.4), (2.6, 0.4, 0.4), "wood_d")
            B.box((0, 0, 7.3), (0.7, 0.7, 0.7), "glow_amber", rot=(0, 0, 45))
            B.pop()
    stones = B.finish(coll)

    B = Builder("Heart_Roots")
    for ti, (tx, ty) in enumerate(GIANT_TREES):
        inward = -90 if ty > 0 else 90
        B.cyl((tx, ty, height(tx, ty) - 2), 5.5, 3.2, 17, 7, "deadwood", rot=(rng.uniform(-5, 5), rng.uniform(-5, 5), 0))
        for z, a, t in ((10, 30, 50), (12, 140, 42), (13, 250, 55), (14.5, 330, 30)):
            B.push(TR((tx, ty, height(tx, ty) + z), (0, 0, a + ti * 40)))
            B.cyl((0, 0, 0), 1.5, 0.4, 9.5, 5, "deadwood", rot=(0, t, 0))
            B.pop()
        for off in (-58, -22, 14, 52):
            hd, p, n = inward + off, Vector((tx, ty)), 7
            for i in range(n):
                hd += rng.uniform(-24, 24) - off * 0.12
                q = p + 7.0 * Vector((cos(radians(hd)), sin(radians(hd))))
                w, hh = 2.6 * (1 - 0.75 * i / n), 2.0 * (1 - 0.7 * i / n)
                a = Vector((p.x, p.y, height(p.x, p.y) + hh * 0.1))
                b = Vector((q.x, q.y, height(q.x, q.y) + hh * 0.1))
                B.push(Matrix.Translation((a + b) / 2) @ (b - a).to_track_quat("X", "Z").to_matrix().to_4x4())
                B.box((0, 0, 0), ((b - a).length + 1.0, w, hh), "deadwood")
                B.pop()
                p = q
    return [stones, B.finish(coll)]


# =============================================================== fort: bays
def EB(B, v0, u, v, su, sv, mat, rot=0.0, depth=2.2):
    B.box((-3, u, v0 + v), (depth, su, sv), mat, rot=(rot, 0, 0))


def EP(B, v0, pts, mat, depth=2.2, mirror=False):
    B.prism([(u, v0 + v) for u, v in pts], -3 - depth / 2, -3 + depth / 2, mat)
    if mirror:
        B.prism([(-u, v0 + v) for u, v in pts], -3 - depth / 2, -3 + depth / 2, mat)


def EO(B, v0, u, v, r, mat, depth=2.2, n=8):
    EP(B, v0, [(u + r * cos(2 * math.pi * (i + 0.5) / n), v + r * sin(2 * math.pi * (i + 0.5) / n)) for i in range(n)], mat, depth)


def bay_shell(B, st, rng, w, h, H, sill=0.0, rdepth=2.5, crown=True, clear=4.6):
    """Wall cell with a real doorway recess. Local coords: x = depth (0 = wall face, + toward lane), y = along wall, z = up."""
    top = H - 0.8 if st["oath"] and crown else H
    pw = (BAY_W - w) / 2
    for s in (-1, 1):
        B.box((-3, s * (w / 2 + pw / 2), top / 2), (BAY_DEP, pw, top), st["stone"])
    B.box((-3, 0, (h + top) / 2), (BAY_DEP, w, top - h), st["stone"])
    if sill:
        B.box((-3, 0, sill / 2), (BAY_DEP, w, sill), st["stone"])
    B.bbox((-BAY_DEP, -w / 2, sill), (-rdepth, w / 2, h), "recess")
    if not crown:
        return
    if st["oath"]:
        B.box((-3, 0, H - 0.4), (BAY_DEP + 0.8, BAY_W, 0.8), st["trim"])
        for s in (-1, 1):
            for d in (-0.7, -5.3):
                B.box((d, s * 7.1, H + 0.75), (1.4, 2.8, 1.5), st["trim"])
    else:
        for u0, u1 in ((-8.5, -6.4), (-6.4, -clear), (clear, 6.4), (6.4, 8.5)):
            B.prism([(u0, H), (u1, H), (rng.uniform(u0, u1), H + rng.uniform(1.6, 3.8))], -BAY_DEP, 0, st["trim"])
        for s in (-1, 1):
            B.cyl((-0.4, s * 7.5, H - 2.2), 0.55, 0, 3.6, 4, st["bone"], rot=(0, 55, 0))
    B.box((-3, 0, H + 0.4), (2.8, 4.2, 1.2), st["stone_d"])  # emblem pedestal


def bay_mine(B, st, rng):
    H = 11
    bay_shell(B, st, rng, 6, 7, H)
    for s in (-1, 1):
        B.box((0.3, s * 3.3, 3.7), (1.1, 1.0, 7.4), st["wood"])
        B.box((0.3, s * 2.2, 6.2), (0.7, 0.6, 2.8), st["wood"], rot=(s * 45, 0, 0))
    B.box((0.35, 0, 7.6), (1.3, 8.6, 1.1), st["wood"])
    B.box((0.5, 0, 6.6), (0.7, 0.7, 0.8), "glow_gold_l")
    B.push(TR((2.2, 5.6, 0)) @ Matrix.Scale(0.45, 4))  # ore pile by the door
    crystal(B, "gold", False, 9)
    B.pop()
    B.box((1.6, -5.6, 0.9), (2.2, 3.0, 1.8), st["wood"])  # ore crate
    B.box((1.6, -5.6, 1.9), (1.8, 2.6, 0.5), "glow_gold")
    # emblem: crossed picks over a crystal, on a timber board
    EB(B, H, 0, 3.2, 8.6, 5.2, "wood_d", depth=1.2)
    EB(B, H, 0, 0.5, 9.2, 0.7, "o_gold", depth=1.6)
    for s in (-1, 1):
        th = s * 42
        EB(B, H, 0, 3.2, 0.7, 6.2, st["bone"], rot=th, depth=1.8)
        EB(B, H, -2.6 * sin(radians(th)), 3.2 + 2.6 * cos(radians(th)), 3.6, 0.9, "o_steel", rot=th, depth=2.0)
    EP(B, H, [(0, 1.0), (1.2, 3.0), (0, 5.2), (-1.2, 3.0)], "glow_gold_l", depth=2.8)


def bay_barracks(B, st, rng):
    H = 12
    bay_shell(B, st, rng, 8, 9, H)
    for s in (-1, 1):
        B.prism([(s * 4, 9), (s * 4, 6.4), (s * 1.4, 9)], -2.5, 0, st["stone_d"])  # chamfered square arch
        B.box((0.25, s * 4.5, 4.5), (0.6, 1.0, 9), "iron")
        B.box((-1.6, s * 3.0, 4.3), (0.5, 2.0, 8.6), st["wood"], rot=(0, 0, -s * 55))  # door leaf swung open
    B.box((0.25, 0, 9.5), (0.6, 10, 1.0), "iron")
    if st["oath"]:  # sword behind a heater shield
        EB(B, H, 0, 5.4, 0.9, 6.0, "o_trim", depth=1.6)
        EP(B, H, [(-0.45, 8.4), (0.45, 8.4), (0, 9.3)], "o_trim", depth=1.6)
        EB(B, H, 0, 2.3, 3.6, 0.6, "o_gold", depth=1.8)
        EP(B, H, [(-3, 6.4), (3, 6.4), (3, 3.4), (0, 0.6), (-3, 3.4)], "o_blue", depth=2.2)
        EB(B, H, 0, 4.4, 0.8, 3.0, "o_gold", depth=2.6)
        EB(B, H, 0, 5.0, 3.0, 0.8, "o_gold", depth=2.6)
    else:  # twin axes behind a spiked buckler
        for s in (-1, 1):
            th = s * 35
            EB(B, H, 0, 4.0, 0.6, 8.0, "g_black", rot=th, depth=1.4)
            EB(B, H, -3.2 * sin(radians(th)), 4.0 + 3.2 * cos(radians(th)), 2.8, 1.9, "g_bone", rot=th, depth=1.8)
        EO(B, H, 0, 3.4, 2.7, "g_crimson", depth=2.2)
        EO(B, H, 0, 3.4, 0.9, "g_bone", depth=3.2, n=4)


def bay_range(B, st, rng):
    H = 14
    bay_shell(B, st, rng, 5, 11, H)
    for s in (-1, 1):
        B.prism([(s * 2.5, 11), (s * 2.5, 7.2), (0, 11)], -2.5, 0, st["stone"])  # lancet point
        B.box((-0.15, s * 5.4, 6.5), (0.5, 0.8, 4.0), "recess")  # arrow slits
    B.push(TR((0.9, 6.3, 2.0), (0, -12, 0)))  # practice target leaning on the wall
    for r, m, d in ((1.9, "o_ivory", 0.5), (1.2, st["pri"], 0.7), (0.5, "o_ivory", 0.9)):
        B.prism([(r * cos(i * math.pi / 4 + 0.39), r * sin(i * math.pi / 4 + 0.39)) for i in range(8)], 0, d, m)
    B.pop()
    bow, tip = ("wood_d", "o_steel") if st["oath"] else ("g_black", "glow_green")
    EB(B, H, 0, 3.8, 6.4, 6.4, st["bone"], depth=1.2)
    EB(B, H, -1.6, 3.8, 0.7, 2.6, bow)
    EB(B, H, -0.6, 5.8, 0.7, 2.9, bow, rot=-51.3)
    EB(B, H, -0.6, 1.8, 0.7, 2.9, bow, rot=51.3)
    EB(B, H, 0.5, 3.8, 0.35, 5.6, "iron", depth=1.8)
    EB(B, H, 0.4, 3.8, 6.6, 0.5, st["pri"], depth=2.4)
    EP(B, H, [(3.6, 3.0), (4.9, 3.8), (3.6, 4.6)], tip, depth=2.4)
    EB(B, H, -3.2, 3.8, 1.0, 1.4, st["pri_d"], depth=2.4)


def bay_shrine(B, st, rng):
    H = 13
    bay_shell(B, st, rng, 8, 10, H)
    for s in (-1, 1):  # stepped arch + rune stones
        B.bbox((-2.5, s * 2.5, 7.5), (0, s * 4, 9), st["stone_d"])
        B.bbox((-2.5, s * 1.0, 9), (0, s * 4, 10), st["stone_d"])
        B.box((1.6, s * 6.2, 2.6), (1.7, 1.7, 5.2), st["stone_d"], taper=(0.65, 0.65))
        B.box((1.6, s * 6.2, 3.0), (1.75, 0.5, 2.2), st["glow"])
    B.bbox((0, -5, 0), (2.6, 5, 0.5), st["trim"])
    B.box((-1.6, 0, 1.6), (1.0, 1.4, 2.4), st["glow"])  # altar flame in the doorway
    if st["oath"]:  # radiant sun
        EO(B, H, 0, 3.9, 2.3, "o_gold", depth=1.6)
        for k in range(8):
            a = k * 45
            EB(B, H, 3.3 * cos(radians(a)), 3.9 + 3.3 * sin(radians(a)), 0.7, 1.4, "o_gold", rot=a - 90, depth=1.4)
        EO(B, H, 0, 3.9, 1.1, "glow_holy", depth=2.4)
    else:  # cracked blood moon with ritual horns
        EO(B, H, 0, 3.6, 2.7, "g_crimson", depth=1.6)
        EB(B, H, 0.2, 3.6, 0.5, 5.6, "recess", rot=22, depth=2.0)
        EP(B, H, [(2.0, 3.0), (4.4, 4.6), (4.0, 8.0), (3.3, 5.4), (1.8, 4.6)], "g_bone", depth=1.4, mirror=True)
        EO(B, H, -0.9, 2.6, 0.6, "glow_green", depth=2.6, n=4)


def bay_pit(B, st, rng):
    H = 16
    bay_shell(B, st, rng, 12, 13, H, rdepth=4.5, clear=5.8)
    B.bbox((-1, -7.6, 12.6), (1.6, 7.6, 15.4), st["stone_d"])  # brutalist lintel
    for s in (-1, 1):
        B.box((0.4, s * 6.9, 6.3), (2.0, 1.9, 12.6), st["stone_d"], taper=(0.85, 0.85))
        for u in (3.2, 4.8):
            B.box((1.0, s * u, 10.4 - (u - 3.2)), (0.45, 0.45, 5.0 + (u - 3.2) * 2), "iron")  # chains
    EP(B, H, [(-5.6, 0), (5.6, 0), (4.3, 5.8), (-4.3, 5.8)], "o_blue_d" if st["oath"] else "g_black", depth=1.4)
    if st["oath"]:  # gauntlet and boulder
        EB(B, H, -0.6, 1.6, 3.8, 1.5, "o_gold")
        EB(B, H, -0.6, 3.8, 3.4, 3.0, "o_steel")
        for k in range(4):
            EB(B, H, -1.8 + 0.8 * k, 5.5, 0.65, 0.7, "o_trim")
        EB(B, H, -2.7, 3.3, 0.8, 1.9, "o_steel")
        EO(B, H, 3.6, 1.7, 1.5, "rock_c", n=6)
    else:  # horned skull
        EB(B, H, 0, 4.2, 3.8, 3.0, "g_bone")
        EB(B, H, 0, 2.1, 2.4, 1.5, "g_bone")
        for s in (-1, 1):
            EB(B, H, s * 0.95, 4.3, 1.0, 1.0, "glow_green", depth=2.6)
        EB(B, H, 0, 3.1, 0.5, 0.7, "recess", depth=2.6)
        EP(B, H, [(1.9, 4.8), (4.6, 5.0), (5.4, 8.2), (3.8, 6.2), (1.9, 5.6)], "g_crimson", depth=1.6, mirror=True)


def bay_aerie(B, st, rng):
    H = 13  # eaves; gable peak at 19
    bay_shell(B, st, rng, 7, 13, H, sill=9, crown=False)
    B.prism([(-8.5, 13), (8.5, 13), (0, 19)], -BAY_DEP, 0, st["stone"])
    B.prism([(-3.5, 12.95), (3.5, 12.95), (0, 16)], -2.5, 0.08, "recess")  # open gable roost
    ang, ln = math.degrees(math.atan2(6, 8.5)), sqrt(8.5 ** 2 + 36)
    for s in (-1, 1):
        B.box((-3, s * 4.25, 16.25), (BAY_DEP + 1.2, ln + 0.9, 0.6), st["pri_d"] if st["oath"] else "g_black", rot=(-s * ang, 0, 0))
        B.prism([(s * 2.5, 8.4), (s * 4.0, 8.4), (s * 4.0, 6.4)], 0, 1.6, st["stone_d"])  # corbels
    B.bbox((0, -4.8, 8.4), (2.8, 4.8, 9.0), st["trim"])  # perch ledge
    B.box((1.8, 0, 14.6), (4.0, 0.5, 0.5), st["wood"])  # perch pole
    B.box((-0.1, 0, 4.2), (0.5, 0.9, 3.4), "recess")
    v0 = 19
    EB(B, v0, 0, 0.2, 2.2, 1.8, st["stone_d"], depth=2.8)
    EB(B, v0, 0, 2.0, 1.1, 3.6, st["acc"])
    for s in (-1, 1):
        for a, l in ((12, 4.6), (34, 4.2), (56, 3.6)):
            EB(B, v0, s * (0.3 + l / 2 * cos(radians(a))), 1.4 + l / 2 * sin(radians(a)), l, 0.85, st["pri"], rot=s * a, depth=1.6)


def bay_keep(B, st, rng):
    H = 17
    bay_shell(B, st, rng, 9, 13, H)
    if st["oath"]:  # double-pillared citadel gate + gonfalon
        for s in (-1, 1):
            for u in (5.5, 7.4):
                B.cyl((1.3, s * u, 0), 0.85, 0.75, 13, 8, "o_trim")
            B.box((1.3, s * 6.45, 0.4), (2.4, 4.2, 0.8), "o_stone_d")
        B.bbox((0, -8.5, 13), (2.6, 8.5, 14.6), "o_trim")
        B.prism([(-8.5, 14.6), (8.5, 14.6), (0, 17.8)], 0, 2.2, "o_blue")
        B.prism([(1.0 * cos(i * math.pi / 4), 15.7 + 1.0 * sin(i * math.pi / 4)) for i in range(8)], 2.0, 2.5, "o_gold")
        B.cyl((-3, 0, H), 0.3, 0.3, 11.4, 6, "wood_d")
        EB(B, H, 0, 10.4, 6.2, 0.5, "wood_d", depth=0.6)
        EB(B, H, 0, 6.8, 5.2, 7.0, "o_blue", depth=0.5)
        for u in (-1.73, 0, 1.73):
            EP(B, H, [(u - 0.86, 3.35), (u + 0.86, 3.35), (u, 1.9)], "o_blue", depth=0.5)
            EP(B, H, [(u * 0.6 - 0.45, 7.0), (u * 0.6 + 0.45, 7.0), (u * 0.6, 8.5)], "o_gold", depth=1.0)
        EB(B, H, 0, 6.5, 3.0, 1.0, "o_gold", depth=1.0)
        EO(B, H, 0, 11.8, 0.9, "o_gold", depth=1.6, n=4)
    else:  # fanged maw gate + obelisk
        for s in (-1, 1):
            for u, hh in ((5.6, 14.5), (7.5, 11.0)):
                B.box((1.3, s * u, hh / 2), (2.0, 1.9, hh), "g_black", taper=(0.55, 0.55))
                B.cyl((1.3, s * u, hh - 0.2), 0.5, 0, 2.4, 4, "g_bone")
        B.bbox((0, -6.4, 13), (2.2, 6.4, 14.4), "g_stone_d")
        for u in (-3.3, -1.1, 1.1, 3.3):
            B.prism([(u - 0.8, 13.05), (u + 0.8, 13.05), (u, 10.9)], 0.2, 1.5, "g_bone")
        B.box((-3, 0.3, H + 4.4), (2.8, 2.8, 9.5), "g_black", rot=(4, 0, 0), taper=(0.35, 0.35))
        B.box((-3, 0.1, H + 4.6), (3.0, 0.9, 1.8), "glow_green", rot=(4, 0, 0))
        for s in (-1, 1):
            B.cyl((-3, s * 1.9, H + 0.6), 0.55, 0, 3.4, 4, "g_bone", rot=(-s * 32, 0, 0))
        EB(B, H, 0, 7.4, 7.4, 0.5, "g_black", depth=0.5)
        EP(B, H, [(1.3, 7.3), (3.5, 7.3), (3.2, 3.4), (2.6, 4.9), (2.0, 2.6), (1.5, 4.4)], "g_crimson", depth=0.4, mirror=True)


BAY_FN = dict(MineOffice=bay_mine, Barracks=bay_barracks, Range=bay_range, Keep=bay_keep,
              Shrine=bay_shrine, ColossusPit=bay_pit, Aerie=bay_aerie)


def bay_z(i):  # Roblox Z of bay i
    return -51 + 17 * i


# =============================================================== fort: keep, walls
def build_keep(B, st):
    kx = -KEEP_X
    if st["oath"]:
        B.box((kx, 0, 1.25), (17, 17, 2.5), "o_stone_d")
        B.box((kx, 0, 12.5), (13, 13, 20), "o_stone")
        for sx in (-1, 1):
            for sy in (-1, 1):
                B.box((kx + sx * 6.5, sy * 6.5, 9.5), (3, 3, 14), "o_stone_d")
                B.box((kx + sx * 6.5, sy * 6.5, 17.25), (3, 3, 1.5), "o_trim", taper=(0.4, 0.4))
        B.box((kx, 0, 14.4), (13.5, 13.5, 0.8), "o_trim")
        B.box((kx, 0, 23.75), (16, 16, 2.5), "o_stone_d")
        for t in (-6.9, -2.3, 2.3, 6.9):
            for s in (-1, 1):
                B.box((kx + t, s * 7.3, 25.9), (2.2, 1.4, 1.8), "o_trim")
                if abs(t) < 3:
                    B.box((kx + s * 7.3, t, 25.9), (1.4, 2.2, 1.8), "o_trim")
        B.box((kx, 0, 25.75), (11, 11, 1.5), "o_stone")
        B.cyl((kx, 0, 26.5), 6.2 * sqrt(2), 0, 9, 4, "o_blue", phase=math.pi / 4)
        B.cyl((kx, 0, 35.0), 0.45, 0.45, 3.0, 6, "o_gold")
        B.box((kx, 0, 38.3), (1.1, 1.1, 1.1), "o_gold", rot=(0, 0, 45))
        B.prism([(kx + 0.3, 37.6), (kx + 0.3, 35.8), (kx + 3.6, 36.7)], -0.12, 0.12, "o_blue", axis="y")
        # door (faces the lane), banners, slits
        B.box((kx + 6.6, 0, 5.6), (0.5, 4.2, 6.2), "recess")
        for s in (-1, 1):
            B.box((kx + 6.65, s * 2.5, 5.6), (0.7, 0.8, 6.2), "o_trim")
        B.box((kx + 6.65, 0, 9.1), (0.7, 5.8, 0.8), "o_trim")
        B.box((kx + 6.7, 0, 15.5), (0.4, 4, 7), "o_blue")
        B.box((kx + 6.75, 0, 12.2), (0.6, 4.2, 0.6), "o_gold")
        B.prism([(0, 13.6), (1.3, 15.6), (0, 17.6), (-1.3, 15.6)], kx + 6.6, kx + 7.15, "o_gold")
        for s in (-1, 1):
            B.box((kx, s * 6.7, 15.5), (4, 0.4, 7), "o_blue")
            B.box((kx, s * 6.75, 12.2), (4.2, 0.6, 0.6), "o_gold")
            for t in (-3.6, 3.6):
                B.box((kx + t, s * 6.5, 19.8), (0.8, 0.3, 2.4), "recess")
                B.box((kx + s * 6.5, t, 19.8), (0.3, 0.8, 2.4), "recess")
    else:
        B.box((kx, 0, 0.75), (17, 17, 1.5), "g_stone_d")
        B.box((kx, 0, 2.25), (15.2, 15.2, 1.5), "g_black", rot=(0, 0, 7))
        B.box((kx, 0, 14), (13, 13, 22), "g_stone", taper=(0.72, 0.72))
        for sx, sy, hh in ((1, 1, 17), (1, -1, 13), (-1, 1, 12), (-1, -1, 20)):
            B.box((kx + sx * 6.3, sy * 6.3, 1.5 + hh / 2), (3.2, 3.2, hh), "g_black", rot=(-sy * 5, sx * 5, 0), taper=(0.25, 0.25))
        B.box((kx, 0, 25.2), (11, 11, 1.8), "g_black")
        for sx in (-1, 1):
            for sy in (-1, 1):
                B.cyl((kx + sx * 4.6, sy * 4.6, 25.6), 1.2, 0, 7.5, 5, "g_bone", rot=(-sy * 28, sx * 28, 0))
        B.cyl((kx - 0.5, 0.4, 26), 4.2, 0, 14, 5, "g_stone_d", rot=(4, -5, 0))
        B.cyl((kx + 2, -1.5, 26), 2.2, 0, 8.5, 4, "g_black", rot=(10, 14, 0))
        B.box((kx - 5.3, 0, 15.5), (1.2, 0.9, 7), "glow_green")
        for s in (-1, 1):
            B.box((kx, s * 5.3, 15.5), (0.9, 1.2, 7), "glow_green")
            B.cyl((kx + 7.0, s * 3.2, 1.3), 0.7, 0, 8, 4, "g_bone", rot=(s * 12, 0, 0))
        B.prism([(-2.6, 3), (2.6, 3), (0, 10)], kx + 5.0, kx + 6.56, "recess")
        B.prism([(-0.9, 3.6), (0.9, 3.6), (0, 6.2)], kx + 5.0, kx + 6.75, "glow_green")
        B.prism([(-2, 21), (2, 21), (1.3, 14.5), (0.5, 16.5), (-0.5, 12.5), (-1.4, 15.8)], kx + 5.0, kx + 6.15, "g_crimson")
        B.box((kx + 5.6, 0, 21.1), (1.4, 4.6, 0.5), "g_black")


def tower(B, st, rng, x, y, w, h):
    if st["oath"]:
        B.box((x, y, h / 2), (w, w, h), "o_stone")
        B.box((x, y, h + 0.6), (w + 1.2, w + 1.2, 1.2), "o_stone_d")
        for sx in (-1, 1):
            for sy in (-1, 1):
                B.box((x + sx * (w / 2 - 0.1), y + sy * (w / 2 - 0.1), h + 1.8), (1.4, 1.4, 1.2), "o_trim")
        B.cyl((x, y, h + 1.2), (w / 2 - 0.3) * sqrt(2), 0, w * 0.85, 4, "o_blue", phase=math.pi / 4)
        B.cyl((x, y, h + 1.2 + w * 0.8), 0.3, 0.3, 1.8, 4, "o_gold")
        for s in (-1, 1):
            B.box((x + s * w / 2, y, h * 0.62), (0.3, 0.7, 2.4), "recess")
    else:
        B.box((x, y, h / 2), (w, w, h), "g_stone", taper=(0.78, 0.78))
        B.box((x, y, h + 0.2), (w * 0.78 + 1.2, w * 0.78 + 1.2, 1.4), "g_black")
        r = w * 0.36
        for sx, sy in ((1, 1), (-1, -1), (1, -1), (-1, 1))[:rng.choice((2, 3, 4))]:
            B.cyl((x + sx * r, y + sy * r, h + 0.4), 0.7, 0, rng.uniform(3.5, 5.5), 4, "g_bone", rot=(-sy * 26, sx * 26, 0))
        B.cyl((x, y, h + 0.6), w * 0.3, 0, rng.uniform(4, 6.5), 5, "g_stone_d", rot=(rng.uniform(-9, 9), rng.uniform(-9, 9), 0))
        for s in (-1, 1):
            B.box((x + s * (w / 2 * 0.88 - 0.3), y, h * 0.55), (1.0, 0.6, 3.0), "glow_green")


def build_front_wall(B, st, rng):
    X = -FRONT_X
    for s in (-1, 1):
        yc, L = s * 39, 41.0  # |y| 18.5 .. 59.5
        B.box((X, yc, WALK_Y / 2), (5, L, WALK_Y), st["stone"])
        B.box((X - 2.2, yc, WALK_Y + 0.3), (0.6, L, 0.6), st["stone_d"])
        if st["oath"]:
            B.box((X + 2.0, yc, WALK_Y + 0.6), (1, L, 1.2), "o_stone_d")
            for i in range(9):
                y = yc + (i - 4) * 4.5
                B.box((X + 2.0, y, WALK_Y + 1.85), (1, 2.4, 1.3), "o_trim")
            B.box((X + 2.6, yc, 6.6), (0.5, L, 0.5), "o_gold")
            for k in (-13, 0, 13):
                B.box((X + 2.75, yc + k, 3.9), (0.5, 3, 4.6), "o_blue")
                B.box((X + 2.8, yc + k, 1.8), (0.7, 3.2, 0.6), "o_gold")
        else:
            B.box((X + 2.0, yc, WALK_Y + 0.5), (1, L, 1.0), "g_stone_d")
            y = yc - L / 2
            while y < yc + L / 2 - 0.5:
                y1 = min(y + rng.uniform(1.8, 3.2), yc + L / 2)
                B.prism([(y, WALK_Y + 1), (y1, WALK_Y + 1), (rng.uniform(y, y1), WALK_Y + 1 + rng.uniform(1.2, 3.2))], X + 1.5, X + 2.5, "g_black")
                y = y1
            for k in range(-3, 4):
                B.cyl((X + 2.2, yc + k * 5.6 + rng.uniform(-1, 1), rng.uniform(3.5, 5.5)), 0.55, 0, rng.uniform(3.8, 5.2), 4, "g_bone", rot=(rng.uniform(-12, 12), rng.uniform(55, 72), 0))
            for k in (-11, 9):
                y = yc + k
                B.prism([(y - 1.5, 7.2), (y + 1.5, 7.2), (y + 1.2, 2.5), (y + 0.4, 4), (y - 0.5, 1.8), (y - 1.2, 3.6)], X + 2.5, X + 2.95, "g_crimson")
        tower(B, st, rng, X, s * 15.5, 6.4, 14)       # gate tower, gap is |z| < 12.3
        tower(B, st, rng, X, s * 63, 7, 12.5)         # front corner tower
        if st["oath"]:  # gate banners facing the lane
            B.box((X + 3.35, s * 15.5, 8.5), (0.5, 3.2, 6), "o_blue")
            B.prism([(s * 15.5, 6.6), (s * 15.5 + 1.1, 8.5), (s * 15.5, 10.4), (s * 15.5 - 1.1, 8.5)], X + 3.3, X + 3.85, "o_gold")
        else:
            y = s * 15.5
            B.prism([(y - 1.6, 11.5), (y + 1.6, 11.5), (y + 1.1, 5.5), (y + 0.3, 7.4), (y - 0.6, 4.6), (y - 1.3, 7)], X + 2.6, X + 3.5, "g_crimson")


def build_side_walls(B, st, rng):
    x0, x1 = -236.5, -FRONT_X - 3.5
    for s in (-1, 1):
        B.bbox((x0, s * 63 - 1.5, 0), (x1, s * 63 + 1.5, 7.5), st["stone"])
        if st["oath"]:
            x = x0 + 3.5
            while x < x1 - 2:
                B.box((x, s * 63, 8.1), (2.6, 3.4, 1.2), "o_trim")
                x += 5.2
            B.bbox((x0, s * 63 - 1.75, 5.6), (x1, s * 63 + 1.75, 6.1), "o_gold")
        else:
            x = x0
            while x < x1 - 0.5:
                xn = min(x + rng.uniform(2.2, 4.0), x1)
                B.prism([(x, 7.5), (xn, 7.5), (rng.uniform(x, xn), 7.5 + rng.uniform(1.2, 3.6))], s * 63 - 1.5, s * 63 + 1.5, "g_black", axis="y")
                x = xn
        tower(B, st, rng, -233.5, s * 63, 7, 13)  # back corner tower


def build_fort(st, flip):
    coll, rng, name, objs = new_coll("Fort_" + st["id"]), random.Random(5), "Fort_" + st["id"], []
    B = Builder(name + "_Keep")
    build_keep(B, st)
    keep = B.finish(coll, origin=(-KEEP_X, 0, 0), flip_x=flip)
    assert max(keep.dimensions.x, keep.dimensions.y) <= 22 and all(abs(v.co.x) <= 9.01 and abs(v.co.y) <= 9.01 for v in keep.data.vertices if v.co.z < 3), "keep footprint"
    objs.append(keep)
    for i, bay in enumerate(BAYS):
        B = Builder(f"{name}_Bay_{bay}")
        B.push(Matrix.Translation((-BACK_X, -bay_z(i), 0)))
        BAY_FN[bay](B, st, rng)
        objs.append(B.finish(coll, origin=(-BACK_X - 3, -bay_z(i), 0), flip_x=flip))
    for suffix, fn, ox in (("FrontWall", build_front_wall, -FRONT_X), ("SideWalls", build_side_walls, -190)):
        B = Builder(f"{name}_{suffix}")
        fn(B, st, rng)
        objs.append(B.finish(coll, origin=(ox, 0, 0), flip_x=flip))
    return objs


# =============================================================== export / manifest
def tris(o):
    return len(o.data.polygons)


def rbx_bounds(objs, at_origin=False):
    lo, hi = Vector((1e9,) * 3), Vector((-1e9,) * 3)
    for o in objs:
        for v in o.data.vertices:
            w = v.co if at_origin else o.matrix_world @ v.co
            r = Vector((w.x, w.z, -w.y))
            lo, hi = Vector(map(min, lo, r)), Vector(map(max, hi, r))
    return [round(v, 2) for v in (lo + hi) / 2], [round(v, 2) for v in hi - lo]


def export_fbx(objs, path, at_origin=False):
    bpy.ops.object.select_all(action="DESELECT")
    saved = [o.location.copy() for o in objs]
    for o in objs:
        if at_origin:
            o.location = (0, 0, 0)
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    os.makedirs(os.path.dirname(path), exist_ok=True)
    # global_scale 0.01 + FBX_SCALE_ALL: file is in cm with raw values == studs, no scale on nodes.
    bpy.ops.export_scene.fbx(filepath=path, use_selection=True, object_types={"MESH"}, mesh_smooth_type="FACE",
                             global_scale=0.01, apply_scale_options="FBX_SCALE_ALL", bake_space_transform=True,
                             axis_forward="-Z", axis_up="Y", colors_type="SRGB", bake_anim=False, add_leaf_bones=False)
    for o, l in zip(objs, saved):
        o.location = l
    c, s = rbx_bounds(objs, at_origin)
    return dict(file=os.path.relpath(path, OUT).replace("\\", "/"), triangles=sum(tris(o) for o in objs), center=c, size=s,
                objects=[dict(name=o.name, triangles=tris(o), center=rbx_bounds([o], at_origin)[0], size=rbx_bounds([o], at_origin)[1]) for o in objs])


# =============================================================== renders
def setup_render():
    sc = bpy.context.scene
    for eng in ("BLENDER_EEVEE_NEXT", "BLENDER_EEVEE", "BLENDER_WORKBENCH"):
        try:
            sc.render.engine = eng
            break
        except TypeError:
            pass
    sc.view_settings.view_transform = "Standard"
    w = bpy.data.worlds.new("World")
    w.use_nodes = True
    bg = w.node_tree.nodes["Background"]
    bg.inputs[0].default_value = (0.62, 0.76, 0.92, 1)
    bg.inputs[1].default_value = 0.75
    sc.world = w
    sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
    sun.data.energy, sun.data.angle = 3.0, radians(4)
    sc.collection.objects.link(sun)
    cam = bpy.data.objects.new("Camera", bpy.data.cameras.new("Camera"))
    cam.data.clip_end = 3000
    sc.collection.objects.link(cam)
    sc.camera = cam
    return sun, cam


def render(sun, cam, name, loc, target, lens=35, ortho=None, res=(1600, 900), clip_start=1.0, sun_z=-35, show=None):
    sc = bpy.context.scene
    for c in sc.collection.children:
        c.hide_render = (c.name == "Props") if show is None else (c.name not in show)
    cam.location = loc
    cam.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    cam.data.type = "ORTHO" if ortho else "PERSP"
    if ortho:
        cam.data.ortho_scale = ortho
    cam.data.lens, cam.data.clip_start = lens, clip_start
    sun.rotation_euler = (radians(52), 0, radians(sun_z))
    sc.render.resolution_x, sc.render.resolution_y = res
    sc.render.filepath = os.path.join(OUT, "previews", name + ".png")
    bpy.ops.render.render(write_still=True)


# =============================================================== main
def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    os.makedirs(OUT, exist_ok=True)
    cmap = new_coll("Map")
    terrain = build_terrain(cmap)
    map_objs = [terrain, build_cliffs(cmap), build_dressing(cmap)] + build_heart(cmap)
    forts = {st["id"]: build_fort(st, flip) for st, flip in ((OATH, False), (GRAVE, True))}

    cprops, props = new_coll("Props"), []
    for i, (name, fn) in enumerate(PROPS):  # masters parked in a row in front of the map
        B = Builder(name)
        fn(B)
        props.append(B.finish(cprops, origin=(0, 0, 0)))
        props[-1].location = ((i - (len(PROPS) - 1) / 2) * 16, -170, 0)
    cnodes, pm = new_coll("Nodes"), {p.name: p for p in props}
    for i, (typ, x, z, rich) in enumerate(RESOURCES):  # preview only; the game spawns these from the prop FBX
        o = pm[f"Prop_Crystal_{typ}" + ("_Rich" if rich else "")].copy()
        o.name = f"Node_{typ}_{i + 1}"
        o.location, o.rotation_euler = (x, -z, 0), (0, 0, i * 1.3)
        cnodes.objects.link(o)

    # ---- budgets ----
    static = map_objs + forts["Oathbound"] + forts["Gravemark"]
    total = sum(tris(o) for o in static)
    assert total < 60000, f"map is {total} tris"
    assert all(tris(o) < 20000 for o in static + props), "mesh over the Roblox 20k limit"
    assert all(tris(p) < 1500 for p in props), "prop over 1.5k tris"

    sun, cam = setup_render()
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "defend_the_fort_map.blend"))

    man = dict(axis="Blender X = Roblox X, Blender Z = Roblox Y, Blender Y = Roblox -Z; FBX files are already Roblox-axis, 1 unit = 1 stud",
               map_triangles=total, files=[])
    man["files"].append(export_fbx(static, os.path.join(OUT, "map.fbx")))
    man["files"].append(export_fbx(map_objs, os.path.join(OUT, "terrain.fbx")))
    for fid, objs in forts.items():
        man["files"].append(export_fbx(objs, os.path.join(OUT, f"fort_{fid.lower()}.fbx")))
    for p in props:
        man["files"].append(export_fbx([p], os.path.join(OUT, "props", p.name + ".fbx"), at_origin=True))
    man["bays"] = [dict(bay=b, z=bay_z(i), door_x=BACK_X) for i, b in enumerate(BAYS)]
    with open(os.path.join(OUT, "manifest.json"), "w") as f:
        json.dump(man, f, indent=1)
    write_import_md(man)

    if RENDER:
        R = lambda *a, **k: render(sun, cam, *a, **k)
        R("top", (0, 0, 400), (0, 0.001, 0), ortho=540, res=(2160, 800))
        R("overview", (0, -330, 270), (0, -12, 0), lens=27, res=(1920, 760))
        R("fort_oathbound", (-118, -100, 78), (-196, 2, 6), lens=30, sun_z=45)
        R("fort_gravemark", (118, -100, 78), (196, 2, 6), lens=30, sun_z=-45)
        R("bays_oathbound", (-150, 0, 14), (-260, 0, 14), ortho=128, res=(2000, 520), clip_start=62, sun_z=70)
        R("bays_gravemark", (150, 0, 14), (260, 0, 14), ortho=128, res=(2000, 520), clip_start=62, sun_z=-70)
        R("heart", (20, -105, 70), (0, 4, 3), lens=32)
        R("props", (0, -320, 110), (0, -170, 4), ortho=220, res=(2200, 420), show=("Props",))

    verify(man)
    print(f"DONE map_triangles={total}")
    for f in man["files"]:
        print(f"  {f['file']:40s} {f['triangles']:6d} tris  size {f['size']}")


def write_import_md(man):
    L = ["# Map assets - Roblox import notes", "",
         "Generated by `tools/blender/map/build_map.py`. Do not edit by hand; re-run the script.", "",
         "## Axes and scale", "",
         "- 1 Blender unit = 1 stud. Blender X = Roblox X, Blender Z = Roblox Y (up), Blender Y = Roblox -Z.",
         "- The FBX files are exported Y-up with that conversion baked in, so they are already in Roblox axes.",
         "- Import scale **1** (3D Importer: *Scale Unit = Stud*). The file header says centimetres with raw values",
         "  equal to studs; if a mesh arrives 100x too small or large, check its size against the tables below.",
         "- For `map.fbx`, `terrain.fbx` and `fort_*.fbx` keep scene positions (*Insert Using Scene Position* on),",
         "  or set each MeshPart's Position to the **Centre** listed below (that is its bounding-box centre).",
         "- Colours are per-face vertex colours (attribute `Col`); leave MeshPart.Color white. The materials carry",
         "  the same flat base colours but no textures. Glow colours (crystals, runes, slits) are plain colours in",
         "  Roblox: add Neon parts or lights if you want them to glow.",
         "- Flat shaded: normals are per face. Do not let the importer recompute smooth normals.", "",
         f"Whole map: **{man['map_triangles']} triangles** (crystal nodes excluded, see below).", "",
         "## Files", "", "| File | What | Triangles | Centre (X, Y, Z) | Size (X, Y, Z) |", "|---|---|---|---|---|"]
    what = {"map.fbx": "Everything static: terrain, cliffs, dressing, the Heart, both forts",
            "terrain.fbx": "Terrain, cliffs, dressing and Heart only (no forts)",
            "fort_oathbound.fbx": "Team 1 fort (X < 0)", "fort_gravemark.fbx": "Team 2 fort (X > 0)"}
    for f in man["files"]:
        w = what.get(f["file"], "Prop, origin at base centre; place its base at Y = 0")
        L.append(f"| `{f['file']}` | {w} | {f['triangles']} | {tuple(f['center'])} | {tuple(f['size'])} |")
    L += ["", "## Objects inside map.fbx", "", "| Object | Triangles | Centre (X, Y, Z) | Size (X, Y, Z) |", "|---|---|---|---|"]
    for o in man["files"][0]["objects"]:
        L.append(f"| `{o['name']}` | {o['triangles']} | {tuple(o['center'])} | {tuple(o['size'])} |")
    L += ["", "## Gameplay anchors (Roblox coordinates)", "",
          f"- Keep towers: X = -{KEEP_X} / +{KEEP_X}, Z = 0 (`Fort_*_Keep`, footprint 17 x 17, door faces the lane).",
          f"- Bay doorways: mouth at X = -{BACK_X} (Oathbound) / +{BACK_X} (Gravemark), same Z on both sides:", "",
          "| Bay | Z |", "|---|---|"]
    L += [f"| {b['bay']} | {b['z']} |" for b in man["bays"]]
    L += ["", f"- Front wall: centre line X = -{FRONT_X} / +{FRONT_X}, gate gap Z -12.3 .. 12.3 (road is Z -10 .. 10).",
          f"  Walkway top Y = {WALK_Y}, stand archers at X = -{FRONT_X + 0.4} / +{FRONT_X + 0.4}, |Z| 19 .. 59.",
          "  The home veins (X = 170, 150) are inside the front wall on purpose so miners never cross it.",
          "- Side walls sit at |Z| 61.5 .. 64.5, outside the playable rectangle.",
          "- Playable rectangle X -230 .. 230, Z -60 .. 60 is exactly Y = 0. Terrain is flat out to |X| 240, |Z| 65.",
          "- Crystal nodes are NOT in map.fbx (they deplete). Clone the prop meshes at the Config positions:", "",
          "| Config type | Rich | Prop | Position (X, Z) |", "|---|---|---|---|"]
    for typ, x, z, rich in RESOURCES:
        L.append(f"| {typ} | {'yes' if rich else 'no'} | `Prop_Crystal_{typ}{'_Rich' if rich else ''}` | ({x}, {z}) |")
    L += ["", "- `Prop_Wall_Segment` and `Prop_Gate` are 8 studs long along X and snap end to end; `Prop_Tower_Base` is 7 x 7.",
          "- Heart dressing inside the playable area (`Heart_Stones`, low roots in `Heart_Roots`) is visual only: CanCollide off.",
          "", "## Previews", "", "`previews/top.png`, `overview.png`, `fort_oathbound.png`, `fort_gravemark.png`, `bays_oathbound.png`,",
          "`bays_gravemark.png`, `heart.png`, `props.png`.", ""]
    with open(os.path.join(OUT, "IMPORT.md"), "w") as f:
        f.write("\n".join(L))


def verify(man):
    """Re-import two FBX files and check size and axes survive the round trip."""
    for entry, y_up in ((man["files"][0], None), (next(f for f in man["files"] if "Gold_Rich" in f["file"]), 0.0)):
        before = set(bpy.data.objects)
        bpy.ops.import_scene.fbx(filepath=os.path.join(OUT, entry["file"]))
        new = [o for o in bpy.data.objects if o not in before and o.type == "MESH"]
        bpy.context.view_layer.update()
        # Blender reads the cm header and shrinks by 100; raw file values (what Roblox uses) are studs.
        c, s = ([round(v * 100, 1) for v in a] for a in rbx_bounds(new))
        assert all(abs(a - b) < 1.0 for a, b in zip(c + s, entry["center"] + entry["size"])), (entry["file"], c, s, entry["center"], entry["size"])
        if y_up is not None:
            assert abs(c[1] - s[1] / 2) < 1.0, "prop base is not at Y = 0"
        for o in new:
            bpy.data.objects.remove(o)
    print("VERIFY ok: FBX round trip keeps size and axes")


main()
