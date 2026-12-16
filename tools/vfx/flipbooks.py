"""Procedural flipbook sprite sheets. No source art: every effect is f(u, v, t) -> (rgb, alpha).

    python tools/vfx/flipbooks.py            # assets/vfx/<name>.png, manifest.json, src/client/Vfx/Manifest.luau
    python tools/vfx/flipbooks.py --preview [dir]   # also contact sheets (default: system temp dir)

u, v in -1..1 (v up), t in 0..1. One-shots reach t = 1 on the last frame (must be empty);
loops use t = i/64 and must be periodic in t. Sheets are 1024x1024, 8x8 frames (Grid8x8).
RGB is kept un-premultiplied and defined under transparent pixels, so filtering has no dark fringe.
"""

import json
import sys
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image

GRID, FRAME, SS = 8, 128, 3  # SS = supersampling factor (flat shapes, so AA comes from this)
FRAMES = GRID * GRID
ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "assets" / "vfx"
LUAU = ROOT / "src" / "client" / "Vfx" / "Manifest.luau"
TAU = 2 * np.pi

# ---------- maths helpers ----------


def ss(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def ease_out(t):
    return 1 - (1 - t) ** 3


_LATTICE = {}


def noise(x, y, seed=0, period=8, smooth=True):
    """Value noise in 0..1, tiling every `period` units on both axes."""
    key = (seed, period)
    if key not in _LATTICE:
        _LATTICE[key] = np.random.RandomState(seed).rand(period, period)
    g = _LATTICE[key]
    x, y = np.broadcast_arrays(np.asarray(x, float), np.asarray(y, float))
    xi, yi = np.floor(x).astype(int), np.floor(y).astype(int)
    fx, fy = x - xi, y - yi
    if smooth:
        fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
    x0, y0, x1, y1 = xi % period, yi % period, (xi + 1) % period, (yi + 1) % period
    return (g[y0, x0] * (1 - fx) + g[y0, x1] * fx) * (1 - fy) + (g[y1, x0] * (1 - fx) + g[y1, x1] * fx) * fy


def fbm(x, y, seed=0, octaves=3):
    total, amp = 0.0, 0.5
    for o in range(octaves):
        total = total + amp * noise(x * 2**o, y * 2**o, seed + o, 8 * 2**o)
        amp *= 0.5
    return total / (1 - 0.5**octaves)


def paint(shape, layers):
    """Flat colour bands: layers = [(mask 0..1, (r, g, b))], later ones on top. Returns rgb, alpha."""
    rgb = np.empty(shape + (3,))
    rgb[:] = layers[0][1]
    alpha = np.zeros(shape)
    for mask, colour in layers:
        m = np.clip(mask, 0, 1)[..., None]
        rgb = rgb * (1 - m) + np.array(colour, float) * m
        alpha = np.maximum(alpha, m[..., 0])
    return rgb, alpha


def rot(u, v, a):
    return u * np.cos(a) + v * np.sin(a), -u * np.sin(a) + v * np.cos(a)


# ---------- effects ----------


def impact_spark(u, v, t):
    r, th = np.hypot(u, v), np.arctan2(v, u)
    n = 9
    idx = np.floor((th / TAU + 0.5) * n).astype(int) % n
    length = 0.55 + 0.45 * np.random.RandomState(3).rand(n)[idx]
    spike = np.abs(np.sin((th / TAU + 0.5) * n * np.pi)) ** 5  # 0 between spikes, 1 on the axis
    outer = (0.42 + 0.56 * ease_out(t)) * (0.22 + 0.78 * spike * length)
    inner = outer * ss(0.15, 1.0, t)  # the hole grows until shards vanish
    star = (r < outer) & (r > inner)
    core = (r < outer * 0.62) & (r > inner * 1.25)
    flash = r < 0.24 * (1 - ss(0, 0.3, t))
    return paint(u.shape, [(star, (255, 176, 46)), (core, (255, 236, 150)), (flash, (255, 255, 255))])


def dust_puff(u, v, t):
    rs = np.random.RandomState(11)
    grow, fade = ss(0, 0.12, t), 1 - ss(0.35, 1.0, t)
    wob = (fbm(u * 3 + 4, v * 3 + t * 2, 5) - 0.5) * 0.25
    field = np.full(u.shape, -1.0)
    lit = np.full(u.shape, -1.0)
    for i in range(8):
        a = TAU * (i + rs.rand() * 0.6) / 8
        d = (0.12 + 0.5 * ease_out(t)) * (0.6 + 0.4 * rs.rand())
        cx, cy = np.cos(a) * d, np.sin(a) * d * 0.7 + 0.18 * t
        rad = (0.22 + 0.16 * rs.rand()) * grow * fade + 1e-6
        field = np.maximum(field, 1 - np.hypot(u - cx, v - cy) / rad)
        lit = np.maximum(lit, 1 - np.hypot(u - cx + 0.05, v - cy - 0.07) / (rad * 0.72))
    body = (field + wob) > 0
    return paint(u.shape, [(body * 0.92, (156, 136, 108)), (body & (lit + wob > 0), (214, 198, 168))])


def fire_burst(u, v, t):
    r = np.hypot(u, v * 1.05 - 0.06 * t)
    n = fbm(u * 2.6 + 9, v * 2.6 - t * 2.5, 21)
    heat = 1 - r / (0.25 + 0.7 * ease_out(t)) + (n - 0.5) * 0.9 - 1.5 * t**2
    return paint(u.shape, [
        (heat > 0, (214, 52, 24)),
        (heat > 0.2, (255, 122, 28)),
        (heat > 0.45, (255, 200, 56)),
        (heat > 0.72, (255, 248, 214)),
    ])


_FLICKER = [1, 1, 0.25, 1, 0.9, 0.3, 0.8, 0.6, 0.2, 0.55, 0.4, 0.15, 0.3, 0.2, 0.1, 0]


def lightning_strike(u, v, t):
    step = min(int(t * 16), 15)
    k, seed = _FLICKER[step], 40 + step // 3  # the path re-rolls every third flicker
    ground = -0.86
    pin = ss(ground, ground + 0.5, v)  # the foot always lands on the strike point

    def path(vv, s):
        return (noise(vv * 3.5, 0.5, s, 8, smooth=False) - 0.5) * 0.7 + (noise(vv * 9, 2.5, s + 1, 16, False) - 0.5) * 0.2

    x = path(v, seed) * pin
    d = np.abs(u - x)
    live = v > ground
    v0 = 0.25  # one side branch leaves the trunk here and dies out below
    side = 1 if seed % 2 else -1
    bx = path(v0, seed) * ss(ground, ground + 0.5, v0) + side * (v0 - v) * 0.75 + (noise(v * 8, 7.5, seed + 2, 16, False) - 0.5) * 0.18
    on_branch = (v < v0) & (v > v0 - 0.62)
    bw = 0.5 * ss(v0 - 0.62, v0, v)
    db = np.abs(u - bx)
    w = 0.05 * k
    glow = (live & (d < w * 2.7)) | (on_branch & (db < w * 2.7 * bw))
    core = (live & (d < w)) | (on_branch & (db < w * bw))
    splash = np.hypot(u, (v - ground) * 2.6) < 0.42 * k
    halo = np.hypot(u, (v - ground) * 2.6) < 0.62 * k
    return paint(u.shape, [((glow | halo) * 0.85, (96, 170, 255)), (core | splash, (240, 250, 255))])


def arcane_ring(u, v, t):
    r, th = np.hypot(u, v), np.arctan2(v, u)
    big = 0.16 + 0.76 * ease_out(t)
    gone = 1 - ss(0.55, 1.0, t)  # everything thins to nothing
    outer = np.abs(r - big) < 0.055 * gone
    inner = np.abs(r - big * 0.62) < 0.022 * gone
    dash = np.mod(th / TAU * 12 + t * 1.5, 1) < 0.5 * gone
    runes = (np.abs(r - big * 0.81) < 0.06 * gone) & dash
    tick = (np.mod(th / TAU * 4 - t * 0.7, 1) < 0.12) & (np.abs(r - big * 0.4) < 0.1 * gone)
    return paint(u.shape, [((runes | tick) * 0.9, (150, 96, 255)), (inner, (196, 160, 255)), (outer, (232, 214, 255))])


def heal_motes(u, v, t):
    rs = np.random.RandomState(7)
    glow = np.zeros(u.shape, bool)
    body = np.zeros(u.shape, bool)
    for i in range(9):
        x0, phase, size = (rs.rand() - 0.5) * 1.4, rs.rand(), 0.1 + 0.1 * rs.rand()
        life = (t + phase) % 1.0  # periodic in t, so the sheet loops
        dx = np.abs(u - x0 - 0.07 * np.sin(TAU * (life + phase)))
        dy = np.abs(v - (-0.8 + 1.6 * life))
        s = size * np.sin(np.pi * life) ** 0.7
        if i % 3 == 2:  # every third mote is a small diamond
            glow |= dx + dy < s * 0.75
            body |= dx + dy < s * 0.4
        else:  # the rest are plus signs
            glow |= (np.maximum(dx, dy) < s) & (np.minimum(dx, dy) < s * 0.36)
            body |= (np.maximum(dx, dy) < s * 0.72) & (np.minimum(dx, dy) < s * 0.15)
    return paint(u.shape, [(glow, (92, 232, 120)), (body, (226, 255, 222))])


def crystal_glint(u, v, t):
    def star(x, y, s, p=0.5):
        return (np.abs(x) ** p + np.abs(y) ** p) < max(s, 1e-6) ** p

    pulse = np.sin(np.pi * t) ** 0.8
    a, b = rot(u, v, 0.5 * t)
    c, d = rot(u, v, np.pi / 4 + 0.5 * t)
    big = star(a, b, 0.95 * pulse) | star(c, d, 0.42 * pulse)
    core = star(a, b, 0.5 * pulse) | (np.hypot(u, v) < 0.12 * pulse)
    small = np.zeros(u.shape, bool)
    for cx, cy, delay in ((0.55, 0.5, 0.25), (-0.6, -0.42, 0.45)):
        small |= star(u - cx, v - cy, 0.3 * np.sin(np.pi * np.clip((t - delay) / 0.5, 0, 1)))
    # near-white so ParticleEmitter.Color can tint it gold or mana
    return paint(u.shape, [(big | small, (190, 232, 255)), (core, (255, 255, 255))])


def arrow_trail_wisp(u, v, t):
    # head at +u, tail fading towards -u; noise scrolls one full period per loop
    taper = ss(-0.95, 0.55, u) * (1 - ss(0.62, 0.9, u))
    wobble = (noise(u * 2 + t * 8, 0.5, 60, 8) - 0.5) * 0.3 * (1 - ss(-0.2, 0.8, u))
    d = np.abs(v - wobble)
    holes = noise(u * 4 + t * 8, v * 7, 61, 8) < 0.42 * (1 - ss(-0.6, 0.6, u))
    body = (d < 0.2 * taper) & ~holes
    return paint(u.shape, [(body * 0.8, (206, 220, 232)), (d < 0.08 * taper, (255, 255, 255))])


# name -> (function, manifest hints). size = studs across, lifetime = seconds.
EFFECTS = {
    "impact_spark": (impact_spark, dict(loop=False, blend="additive", fps=160, lifetime=0.4, size=3)),
    "dust_puff": (dust_puff, dict(loop=False, blend="alpha", fps=80, lifetime=0.8, size=5)),
    "fire_burst": (fire_burst, dict(loop=False, blend="additive", fps=64, lifetime=1.0, size=22)),
    "lightning_strike": (lightning_strike, dict(loop=False, blend="additive", fps=85, lifetime=0.75, size=30)),
    "arcane_ring": (arcane_ring, dict(loop=False, blend="additive", fps=64, lifetime=1.0, size=14)),
    "heal_motes": (heal_motes, dict(loop=True, blend="additive", fps=32, lifetime=2.0, size=6)),
    "crystal_glint": (crystal_glint, dict(loop=False, blend="additive", fps=128, lifetime=0.5, size=2.5)),
    "arrow_trail_wisp": (arrow_trail_wisp, dict(loop=True, blend="alpha", fps=64, lifetime=0.5, size=3)),
}

# ---------- rendering ----------


def render(fn, loop):
    n = FRAME * SS
    c = (np.arange(n) + 0.5) / n * 2 - 1
    u, v = np.meshgrid(c, -c)
    sheet = np.zeros((GRID * FRAME, GRID * FRAME, 4), np.uint8)
    for i in range(FRAMES):
        rgb, alpha = fn(u, v, i / FRAMES if loop else i / (FRAMES - 1))
        alpha = alpha * ss(0.97, 0.9, np.maximum(np.abs(u), np.abs(v)))  # never bleed into the next cell
        a = alpha.reshape(FRAME, SS, FRAME, SS)
        weight = a.sum((1, 3))
        # alpha-weighted colour average; where nothing is drawn keep the plain average (no dark fringe)
        col = rgb.reshape(FRAME, SS, FRAME, SS, 3)
        avg = np.where(weight[..., None] > 0, (col * a[..., None]).sum((1, 3)) / np.maximum(weight, 1e-9)[..., None], col.mean((1, 3)))
        y, x = divmod(i, GRID)
        cell = sheet[y * FRAME:(y + 1) * FRAME, x * FRAME:(x + 1) * FRAME]
        cell[..., :3] = np.clip(avg, 0, 255).round()
        cell[..., 3] = np.clip(weight / SS**2 * 255, 0, 255).round()
    return sheet


def frame_alpha(sheet, i):
    y, x = divmod(i, GRID)
    return sheet[y * FRAME:(y + 1) * FRAME, x * FRAME:(x + 1) * FRAME, 3] / 255.0


def self_check(name, sheet, loop):
    assert sheet.shape == (1024, 1024, 4), f"{name}: sheet is {sheet.shape}"
    assert max(frame_alpha(sheet, i).mean() for i in range(8)) > 0.004, f"{name}: early frames are empty"
    for i in range(FRAMES):  # nothing may touch a cell border (would bleed into the neighbour)
        a = frame_alpha(sheet, i)
        assert max(a[0].max(), a[-1].max(), a[:, 0].max(), a[:, -1].max()) < 0.02, f"{name}: frame {i} touches its border"
    if loop:
        jump = np.abs(frame_alpha(sheet, 0) - frame_alpha(sheet, FRAMES - 1)).mean()
        step = np.abs(frame_alpha(sheet, 0) - frame_alpha(sheet, 1)).mean()
        assert jump < step * 3 + 0.002, f"{name}: loop seam ({jump:.4f} vs step {step:.4f})"
    else:
        assert frame_alpha(sheet, FRAMES - 1).max() < 0.02, f"{name}: last frame is not transparent"


def contact_sheet(sheet, path):
    """16 frames at game-ish size (64 px) on a grass-coloured ground, plus one row at 32 px."""
    img = Image.fromarray(sheet, "RGBA")
    out = Image.new("RGBA", (16 * 66 + 2, 66 + 34 + 2), (74, 104, 62, 255))
    for j in range(16):
        y, x = divmod(j * 4, GRID)
        cell = img.crop((x * FRAME, y * FRAME, (x + 1) * FRAME, (y + 1) * FRAME))
        for size, top in ((64, 2), (32, 68)):
            small = cell.resize((size, size), Image.LANCZOS)
            out.alpha_composite(small, (2 + j * 66, top))
    out.convert("RGB").save(path)


def write_luau(manifest):
    lines = ["-- Generated by tools/vfx/flipbooks.py. Do not edit: change the generator and re-run it.", "return {"]
    for m in manifest:
        lines.append(
            f'\t{m["name"]} = {{ fps = {m["fps"]}, lifetime = {m["lifetime"]}, size = {m["size"]}, '
            f'additive = {str(m["blend"] == "additive").lower()}, loop = {str(m["loop"]).lower()} }},'
        )
    lines.append("}")
    LUAU.parent.mkdir(parents=True, exist_ok=True)
    LUAU.write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")


def main(argv):
    preview = None
    if "--preview" in argv:
        rest = argv[argv.index("--preview") + 1:]
        preview = Path(rest[0]) if rest else Path(tempfile.gettempdir()) / "vfx_preview"
        preview.mkdir(parents=True, exist_ok=True)
    OUT.mkdir(parents=True, exist_ok=True)
    manifest = []
    for name, (fn, hints) in EFFECTS.items():
        sheet = render(fn, hints["loop"])
        self_check(name, sheet, hints["loop"])
        Image.fromarray(sheet, "RGBA").save(OUT / f"{name}.png", optimize=True)
        if preview:
            contact_sheet(sheet, preview / f"{name}_preview.png")
        manifest.append(dict(name=name, file=f"{name}.png", grid=[GRID, GRID], frames=FRAMES, **hints))
        print(f"ok  {name}")
    (OUT / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8", newline="\n")
    write_luau(manifest)
    print(f"{len(manifest)} sheets -> {OUT}" + (f"\npreviews -> {preview}" if preview else ""))


if __name__ == "__main__":
    main(sys.argv[1:])
