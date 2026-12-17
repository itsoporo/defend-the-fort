"""Hero Statue generator for Defend the Fort (Blender 4.4, headless). See README.md.

    blender --background --python tools/blender/statue/build_statue.py [-- norender]

A Spartan-style hero in marble: wide lunge, spear raised overhead (right hand), round shield forward
(left arm), crested helmet, cape, stepped plinth with a team plaque. Same blocky R6 body language as the
unit gear (head cube, 2x2x1 torso, 1x2x1 limbs) scaled 1.4x. Authored in ROBLOX space, studs, origin =
centre of the 6 x 6 footprint on the ground (plinth bottom at Y = 0), -Z = the statue's front, so the
numbers here are the numbers Roblox sees. Reuses the geometry primitives and exporter of
tools/blender/units/build_units.py. Five pieces per team (Plinth, Body, Spear, Shield, Cape).
"""
import bpy, bmesh, json, math, os, sys
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
OUT = os.path.join(ROOT, "assets", "statue")
ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
sys.path.insert(0, os.path.join(ROOT, "tools", "blender", "units"))
import build_units as BU  # noqa: E402  (importing does not build anything)
sys.path.insert(0, os.path.join(ROOT, "tools", "blender"))
import mesh_json  # noqa: E402
from build_units import Geo, arc  # noqa: E402

H = 12.1          # footprint height incl. spear tip (the old block statue was 11.4: the spear now reads taller)
HALF = 3.0        # footprint half size (Game.Statue.radius)
MAX_TRIS = 3000
PLINTH_TOP = 2.4

LOOKS = {  # team -> colours; marble stays neutral, the rest carries the team
    1: {"cloth": "#2256BE", "metal": "#D6B040", "trim": "#ECCE6E", "name": "Oathbound"},
    2: {"cloth": "#961628", "metal": "#26232A", "trim": "#C23346", "name": "Gravemark"},
}
COMMON = {"marble": "#EAE7E0", "marble_d": "#CFCBC3", "marble_dd": "#B2AEA7", "void": "#2B2B31", "wood": "#7A5230"}
for t, look in LOOKS.items():
    for k, v in {**COMMON, **{k: v for k, v in look.items() if k != "name"}}.items():
        BU.PAL[f"{k}{t}"] = v

BOXF = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
V3 = Vector


def limb(g, a, b, w0, d0, w1, d1, col):
    """Tapered box from a to b: w x d at a, w1 x d1 at b."""
    a, b = V3(a), V3(b)
    z = (b - a).normalized()
    up = V3((0, 0, -1)) if abs(z.y) > 0.8 else V3((0, 1, 0))
    x = up.cross(z).normalized()
    y = z.cross(x)
    vs = [(b if sz > 0 else a) + x * sx * (w1 if sz > 0 else w0) / 2 + y * sy * (d1 if sz > 0 else d0) / 2
          for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)]
    g._add(vs, BOXF, col)


def star(n, r0, r1):
    return [((r1 if i % 2 else r0) * math.cos(math.pi * i / n + math.pi / 2),
             (r1 if i % 2 else r0) * math.sin(math.pi * i / n + math.pi / 2)) for i in range(2 * n)]


# ------------------------------------------------------------------ pieces (one function each)

def plinth(g, c, team):
    g.box((6.0, 0.5, 6.0), c("marble_d"), (0, 0.25, 0))
    g.box((5.3, 0.9, 5.3), c("marble"), (0, 0.95, 0))
    g.box((5.45, 0.18, 5.45), c("metal"), (0, 1.49, 0))
    g.box((4.9, 0.62, 4.9), c("marble"), (0, 1.89, 0))
    g.box((5.3, 0.2, 5.3), c("marble_d"), (0, 2.3, 0))
    for sx in (-1, 1):
        for sz in (-1, 1):  # corner blocks on the base
            g.box((0.9, 0.3, 0.9), c("metal"), (sx * 2.55, 0.65, sz * 2.55))
    # plaque on the front (-Z) face of the middle step
    g.box((3.5, 0.78, 0.1), c("metal"), (0, 1.0, -2.69))
    g.box((3.2, 0.56, 0.14), c("cloth"), (0, 1.0, -2.7))
    g.prism(star(5, 0.17, 0.4), 0.1, c("trim"), (0, 1.0, -2.8), (1, 0, 0), (0, 1, 0))
    for s in (-1, 1):
        g.box((0.7, 0.1, 0.1), c("trim"), (s * 1.0, 1.0, -2.8))


def body(g, c, team):
    yaw = -14.0
    ca, sa = math.cos(math.radians(yaw)), math.sin(math.radians(yaw))
    TC = V3((0, 6.55, 0))

    def T(p):  # torso-local -> statue space (yaw about Y through the torso centre)
        return TC + V3((p[0] * ca + p[2] * sa, p[1], -p[0] * sa + p[2] * ca))

    # --- legs: left leg strides forward and bends, right leg trails (a wide lunge)
    hipL, kneeL, ankL = V3((-0.85, 4.95, -0.15)), V3((-1.0, 4.1, -1.55)), V3((-1.0, 3.0, -1.5))
    hipR, kneeR, ankR = V3((0.85, 4.95, 0.15)), V3((1.0, 3.95, 0.85)), V3((1.1, 3.0, 1.45))
    for hip, kn, an, s in ((hipL, kneeL, ankL, -1), (hipR, kneeR, ankR, 1)):
        limb(g, hip, kn, 1.5, 1.5, 1.38, 1.38, c("marble"))
        limb(g, kn, an, 1.36, 1.36, 1.1, 1.1, c("marble"))
        g.box((1.5, 0.45, 1.5), c("marble_d"), (kn.x, kn.y, kn.z - 0.05))          # knee block
        limb(g, kn + (an - kn) * 0.2, an + V3((0, -0.05, 0)), 1.5, 1.5, 1.28, 1.28, c("metal"))  # greave
    g.box((1.5, 0.45, 1.8), c("marble_d"), (ankL.x, 2.62, ankL.z - 0.3))
    g.box((1.5, 0.45, 1.8), c("marble_d"), (ankR.x, 2.62, ankR.z - 0.05))
    for fx, fz in ((ankL.x, ankL.z - 1.12), (ankR.x, ankR.z - 0.87)):  # toe caps
        g.box((1.5, 0.25, 0.3), c("metal"), (fx, 2.7, fz))

    # --- hips and pteruges
    g.box((2.7, 0.95, 1.6), c("marble_d"), (0, 4.95, 0))
    for i in range(-3, 4):
        x = i * 0.41
        g.box((0.36, 0.95, 0.1), c("cloth"), (x, 4.35, -0.88 + 0.03 * abs(i)), (-8, 0, 0))
    for s in (-1, 1):
        g.box((0.1, 0.9, 0.9), c("cloth"), (s * 1.38, 4.4, -0.1), (0, 0, s * -6))

    # --- torso (twisted a little toward the raised arm), cuirass detail, belt
    g.box((2.8, 2.8, 1.4), c("marble"), TC, (0, yaw, 0))
    for sx in (-1, 1):
        g.box((1.2, 0.85, 0.22), c("marble"), T((sx * 0.66, 0.62, -0.78)), (0, yaw, 0))
        g.box((1.05, 0.28, 0.16), c("marble_d"), T((sx * 0.6, -0.1, -0.76)), (0, yaw, 0))
        g.box((1.05, 0.28, 0.16), c("marble_d"), T((sx * 0.58, -0.5, -0.76)), (0, yaw, 0))
    g.box((0.14, 1.5, 0.18), c("marble_d"), T((0, 0.45, -0.8)), (0, yaw, 0))
    g.box((3.0, 0.42, 1.62), c("metal"), T((0, -1.28, 0)), (0, yaw, 0))
    g.box((0.6, 0.5, 0.2), c("trim"), T((0, -1.28, -0.82)), (0, yaw, 0))
    g.box((2.9, 0.16, 1.5), c("cloth"), T((0, 1.05, 0)), (0, yaw, 0))   # sash across the chest
    g.box((0.9, 0.55, 0.9), c("marble"), (0, 8.1, -0.05))               # neck
    for sx in (-1, 1):  # shoulder pads
        g.box((1.5, 0.5, 1.75), c("metal"), T((sx * 1.85, 1.3, 0)), (0, yaw, 0))
        if team == 2:
            g.lathe([(0.34, 0), (0, 0.85)], 4, c("metal"), T((sx * 2.0, 1.55, -0.1)), up=(sx * 0.5, 1, -0.2))

    # --- head and crested corinthian helm
    HC = V3((0, 8.95, -0.12))
    g.box((1.7, 1.7, 1.7), c("marble"), HC)
    g.box((1.96, 0.75, 1.96), c("metal"), HC + V3((0, 0.7, 0)))
    for sx in (-1, 1):
        g.box((0.26, 1.15, 1.5), c("metal"), HC + V3((sx * 0.92, -0.2, -0.12)))
        g.box((0.5, 0.16, 0.1), c("void"), HC + V3((sx * 0.42, 0.02, -0.86)))   # eye slits
    g.box((1.9, 0.24, 0.24), c("metal"), HC + V3((0, 0.28, -0.88)))
    g.box((0.28, 1.0, 0.22), c("metal"), HC + V3((0, -0.25, -0.9)))
    g.box((1.8, 0.95, 0.26), c("metal"), HC + V3((0, -0.2, 0.92)))
    crest = [(-1.05, 9.6), (-0.95, 10.0), (-0.45, 10.45), (0.35, 10.6), (1.0, 10.4), (1.55, 9.8), (1.8, 9.0), (1.7, 8.35),
             (1.35, 8.7), (1.1, 9.35), (0.4, 9.75), (-0.5, 9.7)]
    if team == 2:  # Gravemark: a jagged crest
        crest = [(-1.05, 9.6), (-0.9, 10.2), (-0.4, 10.0), (-0.1, 10.7), (0.4, 10.15), (0.8, 10.8), (1.2, 10.0),
                 (1.7, 10.1), (1.8, 9.0), (1.7, 8.35), (1.35, 8.7), (1.1, 9.35), (0.4, 9.75), (-0.5, 9.7)]
    g.prism(crest, 0.36, c("cloth"), (0, 0, 0), (0, 0, 1), (0, 1, 0))
    g.box((0.4, 0.2, 2.2), c("trim"), (0, 9.9, 0.1))

    # --- right arm raised, fist closed round the spear shaft
    shR, elR, fistR = V3((2.1, 7.4, 0.0)), V3((3.0, 8.1, 0.3)), V3((2.35, 9.3, -0.3))
    limb(g, shR, elR, 1.4, 1.4, 1.25, 1.25, c("marble"))
    limb(g, elR, fistR, 1.25, 1.25, 1.1, 1.1, c("marble"))
    limb(g, elR + (fistR - elR) * 0.45, fistR, 1.4, 1.4, 1.3, 1.3, c("metal"))   # bracer
    g.box((1.15, 0.9, 1.05), c("marble_d"), fistR + V3((0, 0.12, 0)))

    # --- left arm braced forward behind the shield
    shL, elL, handL = V3((-2.1, 7.4, -0.2)), V3((-2.5, 6.45, -0.95)), V3((-1.55, 6.7, -1.75))
    limb(g, shL, elL, 1.4, 1.4, 1.25, 1.25, c("marble"))
    limb(g, elL, handL, 1.25, 1.25, 1.1, 1.1, c("marble"))
    limb(g, elL + (handL - elL) * 0.4, handL, 1.4, 1.4, 1.3, 1.3, c("metal"))


SPEAR_F = V3((2.35, 9.3, -0.3))
SPEAR_D = V3((0.15, 0.9, -0.4)).normalized()


def spear(g, c, team):
    d = SPEAR_D
    tail, headbase = SPEAR_F - d * 3.0, SPEAR_F + d * 1.6
    g.lathe([(0.17, 0), (0.17, (headbase - tail).length)], 6, c("wood"), tail, up=d)
    g.lathe([(0.0, -0.4), (0.26, 0.0), (0.2, 0.25)], 6, c("metal"), tail, up=-d)        # butt spike (points down the tail)
    g.lathe([(0.3, -0.12), (0.3, 0.16)], 6, c("trim"), headbase, up=d)                    # collar
    g.lathe([(0.22, 0.0), (0.22, 0.3), (0.34, 0.5)], 6, c("cloth"), SPEAR_F + d * 0.4, up=d)  # pennant tie
    leaf = [(0, 0), (0.32, 0.3), (0.46, 0.78), (0, 1.35), (-0.46, 0.78), (-0.32, 0.3)]
    U = V3((1, 0, 0)) - d * d.x
    g.prism(leaf, 0.14, c("trim"), headbase + d * 0.1, U.normalized(), d)
    g.prism(leaf, 0.14, c("trim"), headbase + d * 0.1, U.cross(d).normalized(), d)       # crossed blades keep it solid from any side


def shield(g, c, team):
    n = V3((-0.25, 0.0, -1.0)).normalized()
    at = V3((-1.5, 6.75, -2.3))
    g.lathe([(1.82, -0.24), (1.82, 0.14)], 16, c("metal"), at, up=n)
    g.lathe([(1.58, 0.14), (1.58, 0.28)], 16, c("marble"), at, up=n)
    g.lathe([(1.1, 0.28), (1.1, 0.38)], 16, c("cloth"), at, up=n)
    g.lathe([(0.72, 0.38), (0.72, 0.46)], 8, c("trim"), at, up=n)
    g.lathe([(0.4, 0.46), (0.3, 0.62), (0.0, 0.7)], 8, c("metal"), at, up=n)
    g.lathe([(1.35, 0.28), (1.35, 0.34)], 16, c("trim"), at, up=n)                        # trim ring


def cape(g, c, team):
    path = [(7.75, 0.95, 0.0, 3.0), (6.7, 1.15, 0.12, 3.15), (5.6, 1.55, -0.12, 3.35), (4.55, 2.05, 0.15, 3.55), (3.65, 2.6, -0.05, 3.7)]
    for (y0, z0, x0, w0), (y1, z1, x1, w1) in zip(path, path[1:]):
        limb(g, (x0, y0, z0), (x1, y1, z1), w0, 0.2, w1, 0.2, c("cloth"))
    y, z, x, w = path[-1]
    if team == 2:  # ragged hem
        for i in range(5):
            g.box((0.6, 0.55 + 0.35 * (i % 2), 0.2), c("cloth"), (x - 1.4 + i * 0.7, y - 0.35, z + 0.08), (-28, 0, 0))
    limb(g, (x, y + 0.1, z - 0.02), (x, y - 0.2, z + 0.12), w + 0.1, 0.28, w + 0.1, 0.28, c("trim"))
    for sx in (-1, 1):  # clasps
        g.lathe([(0.34, 0), (0.34, 0.16)], 8, c("trim"), (sx * 1.3, 7.55, 0.7), up=(0, 0, -1))


PIECES = [("Plinth", plinth, "Marble"), ("Body", body, "SmoothPlastic"), ("Spear", spear, "SmoothPlastic"),
          ("Shield", shield, "SmoothPlastic"), ("Cape", cape, "SmoothPlastic")]


# ------------------------------------------------------------------ build / export / checks

r3 = lambda v: [round(x, 3) + 0.0 for x in v]


def build():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    os.makedirs(os.path.join(OUT, "previews"), exist_ok=True)
    colls, pieces, allobjs = {}, [], []
    for team, look in LOOKS.items():
        coll = BU.new_collection(f"Statue{team}")
        colls[team] = coll
        objs = []
        for pname, fn, material in PIECES:
            g = Geo()
            fn(g, lambda n, t=team: f"{n}{t}", team)
            obj, info = BU.make_object(f"Statue{team}_{pname}", g, (0, 0, 0), coll)
            assert info["triangles"] <= MAX_TRIS, f"{obj.name}: {info['triangles']} tris"
            lo, hi = info["center"] - info["size"] / 2, info["center"] + info["size"] / 2
            assert lo.y >= -0.01 and hi.y <= H + 0.01, f"{obj.name} height {lo.y:.2f}..{hi.y:.2f}"
            assert max(abs(lo.x), abs(hi.x), abs(lo.z), abs(hi.z)) <= HALF + 0.75, f"{obj.name} outside footprint"
            objs.append(obj)
            allobjs.append(obj)
            pieces.append({"name": obj.name, "team": team, "faction": look["name"], "piece": pname, "file": f"Statue{team}.fbx",
                           "material": material, "size": r3(info["size"]), "center": r3(info["center"]),
                           "triangles": info["triangles"], "colors": info["colors"]})
        BU.export_fbx(os.path.join(OUT, f"Statue{team}.fbx"), objs)
    mesh_json.dump(os.path.join(OUT, "mesh_data.json"), allobjs)
    manifest = {
        "units": "studs",
        "axes": "Roblox: -Z = the statue's front, +Y up. Origin = centre of the 6 x 6 footprint on the ground (plinth bottom).",
        "footprint": [2 * HALF, H, 2 * HALF],
        "notes": "center = the piece's bounding-box centre relative to the footprint ground centre: that is the MeshPart "
                 "position relative to the root Part's ground point. size = bounding box. Colours are vertex colours: "
                 "MeshPart.Color stays white, no TextureID. Plinth uses Material Marble, the rest SmoothPlastic.",
        "pieces": pieces,
    }
    with open(os.path.join(OUT, "manifest.json"), "w") as f:
        json.dump(manifest, f, indent=1)
    return colls, pieces


def verify(pieces):
    """Self-check: the FBX files round-trip to the sizes and centres the manifest promises."""
    for team in LOOKS:
        before = set(bpy.data.objects)
        bpy.ops.import_scene.fbx(filepath=os.path.join(OUT, f"Statue{team}.fbx"))
        got = {o.name.split(".")[0]: o for o in set(bpy.data.objects) - before}
        mine = [p for p in pieces if p["team"] == team]
        assert len(got) == len(mine), f"team {team}: expected {len(mine)} objects, FBX has {len(got)}"
        for p in mine:
            o = got[p["name"]]
            bpy.context.view_layer.update()
            for a, b in zip(o.dimensions * 100, p["size"]):  # file unit 1 = 1 stud reads back as cm
                assert abs(a - b) < 0.02, f"{p['name']} size {tuple(o.dimensions)} != {p['size']}"
            to_file = o.matrix_world.to_3x3().normalized().inverted()
            origin = to_file @ o.matrix_world.translation * 100
            assert origin.length < 0.02, f"{p['name']} origin {tuple(origin)}"
            centre = origin + sum((Vector(cc) for cc in o.bound_box), Vector()) / 8
            assert (centre - Vector(p["center"])).length < 0.02, f"{p['name']} centre {tuple(centre)}"
        for o in got.values():
            bpy.data.objects.remove(o)
    print(f"verify: {len(pieces)} pieces round-trip OK")


def render(colls):
    scene = bpy.context.scene
    line = BU.new_collection("Lineup")
    for team, x in ((1, -12), (2, 12)):
        e = bpy.data.objects.new(f"inst{team}", None)
        e.instance_type, e.instance_collection = "COLLECTION", colls[team]
        e.location = BU.to_blender(Vector((x, 0, 0)))
        line.objects.link(e)
    mesh = bpy.data.meshes.new("Ground")
    bm = bmesh.new()
    bmesh.ops.create_grid(bm, x_segments=1, y_segments=1, size=200)
    bm.to_mesh(mesh)
    bm.free()
    BU.PAL["_ground"] = "#7C8F5A"
    mesh.materials.append(BU.material("_ground"))
    line.objects.link(bpy.data.objects.new("Ground", mesh))
    sun = bpy.data.lights.new("Sun", "SUN")
    sun.energy, sun.angle = 2.6, math.radians(8)
    so = bpy.data.objects.new("Sun", sun)
    so.rotation_euler = (math.radians(50), 0, math.radians(-35))
    line.objects.link(so)
    world = scene.world or bpy.data.worlds.new("World")
    scene.world, world.use_nodes = world, True
    bg = world.node_tree.nodes["Background"]
    bg.inputs[0].default_value, bg.inputs[1].default_value = (1, 1, 1, 1), 0.8
    for c in colls.values():
        bpy.context.view_layer.layer_collection.children[c.name].exclude = True
    scene.render.engine = "BLENDER_EEVEE_NEXT"
    scene.eevee.taa_render_samples = 16
    scene.view_settings.view_transform = "Standard"
    scene.render.image_settings.file_format = "PNG"
    cam = bpy.data.cameras.new("Cam")
    co = bpy.data.objects.new("Cam", cam)
    line.objects.link(co)
    scene.camera = co

    def shot(name, target, pos, res, ortho=None, lens=50):
        """target/pos in Roblox space."""
        cam.type = "ORTHO" if ortho else "PERSP"
        cam.ortho_scale, cam.lens = ortho or 10, lens
        co.location = BU.to_blender(Vector(pos))
        d = BU.to_blender(Vector(target)) - co.location
        co.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
        scene.render.resolution_x, scene.render.resolution_y = res
        scene.render.resolution_percentage = 100
        scene.render.filepath = os.path.join(OUT, "previews", name)
        bpy.ops.render.render(write_still=True)

    # statue 1 stands at X = -12, statue 2 at X = +12 (front = -Z)
    for team, ox in ((1, -12), (2, 12)):
        o = lambda x, y, z: (ox + x, y, z)
        shot(f"s{team}_front.png", o(0, 5.8, 0), o(-7, 8, -24), (640, 640), lens=62)
        shot(f"s{team}_side.png", o(0, 5.8, 0), o(24, 8, -7), (640, 640), lens=62)
        shot(f"s{team}_back.png", o(0, 5.8, 0), o(8, 9, 24), (640, 640), lens=62)
    # RTS camera: far and steep, both statues in frame
    shot("rts_tiny.png", (0, 5, 0), (0, 60, 40), (640, 320), ortho=40)
    for c in colls.values():
        bpy.context.view_layer.layer_collection.children[c.name].exclude = False
    bpy.context.view_layer.layer_collection.children["Lineup"].exclude = True


if __name__ == "__main__":
    colls, pieces = build()
    if "norender" not in ARGS:
        render(colls)
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "statue.blend"))
    verify(pieces)
    for p in pieces:
        print(f"{p['name']:20s} {p['triangles']:5d} tris  size {p['size']}  centre {p['center']}")
