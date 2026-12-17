"""Mesh dump for the in-Studio EditableMesh import route (used when Open Cloud upload is unavailable).

dump(path, objs): objs are Blender objects made by the Roblox-space builders (units/build_units.py
convention: Blender = (-x, z, y) of Roblox, mesh data relative to an object origin that is at Roblox
(0,0,0) or `origin` per object). Writes {palette: [#hex], pieces: {name: {v, f, c, o}}}:
  v = flat x,y,z in Roblox studs (statue/territory space, origin included), f = flat triangle indices,
  c = palette index per triangle (flat colour per face), o = bounding-box centre.
tools/studio/bake_*.luau read it over HTTP (a local `python -m http.server` on assets/) and build
EditableMeshes with AssetService:CreateMeshPartAsync.
"""
import json


def dump(path, objs, digits=3):
    palette, pieces = [], {}
    for o in objs:
        me = o.data
        attr = me.color_attributes["Col"]
        cols = []
        for p in me.polygons:
            r, g, b, _ = attr.data[p.loop_indices[0]].color_srgb
            h = "#%02X%02X%02X" % (round(r * 255), round(g * 255), round(b * 255))
            if h not in palette:
                palette.append(h)
            cols.append(palette.index(h))
        loc = o.location
        v, lo, hi = [], [1e9] * 3, [-1e9] * 3
        for vert in me.vertices:
            bx, by, bz = vert.co.x + loc.x, vert.co.y + loc.y, vert.co.z + loc.z
            x, y, z = -bx, bz, by  # inverse of build_units.to_blender
            for i, c in enumerate((x, y, z)):
                lo[i], hi[i] = min(lo[i], c), max(hi[i], c)
            v += [round(x, digits), round(y, digits), round(z, digits)]
        f = [i for p in me.polygons for i in p.vertices]
        pieces[o.name] = {"v": v, "f": f, "c": cols, "o": [round((a + b) / 2, digits) for a, b in zip(lo, hi)]}
        assert all(len(p.vertices) == 3 for p in me.polygons), o.name + " is not triangulated"
    with open(path, "w") as fh:
        json.dump({"palette": palette, "pieces": pieces}, fh, separators=(",", ":"))
