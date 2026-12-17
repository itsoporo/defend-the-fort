"""Original HUD icons, drawn from formulas (no source images). Writes assets/ui/icon_*.png + _icons_sheet.png.

Unit portraits are a head-and-shoulders bust of the in-game blocky R6 unit (colours from
src/client/Render/UnitLooks.luau) on a faction medallion; structures sit on a slate plate; powers
on a faction medallion with studs; actions are gilded glyphs on transparency.
256 px, drawn at 4x and downsampled. Run: python tools/ui/backgrounds.py && python tools/ui/icons.py
"""
import math
import os

import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageFilter

from frames import GOLD, GOLD_HI, GOLD_LO, INK, OUT, metal_ring, rounded_mask, vgrad, with_shadow

SIZE, SS = 256, 4
S = SIZE * SS
XX, YY = np.meshgrid(np.arange(S, dtype=np.float32), np.arange(S, dtype=np.float32))


# ---------------------------------------------------------------- primitives (coords in 256 space)
def k(v):
    return v * SS


def new():
    return Image.new("RGBA", (S, S), (0, 0, 0, 0))


def blank():
    return Image.new("L", (S, S), 0)


def poly_mask(pts):
    m = blank()
    ImageDraw.Draw(m).polygon([(k(x), k(y)) for x, y in pts], fill=255)
    return m


def ell_mask(box):
    m = blank()
    ImageDraw.Draw(m).ellipse([k(v) for v in box], fill=255)
    return m


def disc(cx, cy, r):
    return ell_mask((cx - r, cy - r, cx + r, cy + r))


def rrect_mask(box, r):
    m = blank()
    ImageDraw.Draw(m).rounded_rectangle([k(v) for v in box], k(r), fill=255)
    return m


def union(*ms):
    out = ms[0]
    for m in ms[1:]:
        out = ImageChops.lighter(out, m)
    return out


def cut(a, b):
    return ImageChops.subtract(a, b)


def soften(m, r):
    """Round convex corners: blur then threshold."""
    return m.filter(ImageFilter.GaussianBlur(k(r))).point(lambda v: 255 if v >= 128 else 0)


def dilate(m, px):
    return m.filter(ImageFilter.GaussianBlur(k(px) / 1.75)).point(lambda v: 255 if v > 10 else 0)


def erode(m, px):
    return ImageChops.invert(dilate(ImageChops.invert(m), px))


def solid(color, mask, alpha=1.0):
    layer = Image.new("RGBA", (S, S), tuple(color) + (0,))
    layer.putalpha(mask if alpha >= 1 else mask.point(lambda v: int(v * alpha)))
    return layer


def mulc(c, m):
    return tuple(int(max(0, min(255, v * m))) for v in c)


def mix(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def shift(a, dx, dy):
    out = np.zeros_like(a)
    H, W = a.shape
    x0, x1, y0, y1 = max(0, dx), W + min(0, dx), max(0, dy), H + min(0, dy)
    out[y0:y1, x0:x1] = a[y0 - dy:y1 - dy, x0 - dx:x1 - dx]
    return out


def fblur(arr, r):
    im = Image.fromarray((np.clip(arr, 0, 1) * 255).astype(np.uint8))
    return np.asarray(im.filter(ImageFilter.GaussianBlur(r)), np.float32) / 255


def shade(mask, base, lo=0.62, hi=1.22, cyl=False, edge=0.45, ao=0.45):
    """Fill a mask with base colour lit from the top-left, a bright top-left bevel and a dark bottom edge."""
    a = np.asarray(mask, np.float32) / 255
    ys, xs = np.nonzero(a > 0.5)
    if len(xs) == 0:
        return new()
    x0, x1, y0, y1 = xs.min(), xs.max(), ys.min(), ys.max()
    u = np.clip((XX - x0) / max(1, x1 - x0), 0, 1)
    v = np.clip((YY - y0) / max(1, y1 - y0), 0, 1)
    if cyl:  # round log / shaft: bright stripe left of centre
        f = lo + (hi - lo) * np.sin(np.pi * np.clip(u, 0, 1) ** 0.7) * (1 - 0.18 * v)
    else:
        f = hi + (lo - hi) * (0.3 * u + 0.7 * v)
    rgb = np.array(base, np.float32)[None, None, :] * f[..., None]
    e = 3 * SS
    if edge:
        hl = fblur(a * (1 - shift(a, e, e)), SS * 1.5) * a
        rgb = rgb + (255 - rgb) * hl[..., None] * edge
    if ao:
        dk = fblur(a * (1 - shift(a, -e, -e)), SS * 2) * a
        rgb = rgb * (1 - dk[..., None] * ao)
    img = Image.fromarray(np.clip(rgb, 0, 255).astype(np.uint8), "RGB").convert("RGBA")
    img.putalpha(mask)
    return img


def part(c, mask, base, outline=2.2, **kw):
    if outline:
        c.alpha_composite(solid(INK, dilate(mask, outline)))
    c.alpha_composite(shade(mask, base, **kw))


def glow(c, mask, color, radius, strength=0.8):
    g = mask.filter(ImageFilter.GaussianBlur(k(radius)))
    c.alpha_composite(solid(color, g, strength))


def ribbon(pts, w):
    """Polygon around a centreline. w = number or callable(t in 0..1) -> width."""
    wf = w if callable(w) else (lambda t: w)
    left, right, n = [], [], len(pts)
    for i, (x, y) in enumerate(pts):
        a, b = pts[max(i - 1, 0)], pts[min(i + 1, n - 1)]
        dx, dy = b[0] - a[0], b[1] - a[1]
        ln = math.hypot(dx, dy) or 1
        nx, ny = -dy / ln, dx / ln
        h = wf(i / (n - 1)) / 2
        left.append((x + nx * h, y + ny * h))
        right.append((x - nx * h, y - ny * h))
    return left + right[::-1]


def bez(p0, p1, p2, n=28):
    return [((1 - t) ** 2 * p0[0] + 2 * (1 - t) * t * p1[0] + t * t * p2[0],
             (1 - t) ** 2 * p0[1] + 2 * (1 - t) * t * p1[1] + t * t * p2[1]) for t in np.linspace(0, 1, n)]


def line(p0, p1, n=2):
    return [(p0[0] + (p1[0] - p0[0]) * t, p0[1] + (p1[1] - p0[1]) * t) for t in np.linspace(0, 1, n)]


def rmask(pts, w):
    return poly_mask(ribbon(pts, w))


def taper(a, b):
    return lambda t: a + (b - a) * t


def bulge(a, b):
    return lambda t: a + (b - a) * math.sin(math.pi * t)


def star(cx, cy, r0, r1, n, rot=0.0):
    pts = []
    for i in range(n * 2):
        r = r0 if i % 2 == 0 else r1
        a = rot + i * math.pi / n - math.pi / 2
        pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    return poly_mask(pts)


def radial_layer(cx, cy, r, inner, outer, mask, gamma=1.0):
    d = np.clip(np.hypot(XX - k(cx), YY - k(cy)) / k(r), 0, 1) ** gamma
    rgb = np.array(inner, np.float32) * (1 - d[..., None]) + np.array(outer, np.float32) * d[..., None]
    img = Image.fromarray(rgb.astype(np.uint8), "RGB").convert("RGBA")
    img.putalpha(mask)
    return img


def finish(c, name, shadow=True):
    if shadow:
        c = with_shadow(c, 2.5 * SS, 160)
    img = c.resize((SIZE, SIZE), Image.LANCZOS)
    img.save(os.path.join(OUT, name + ".png"))
    return img


# ---------------------------------------------------------------- faction medallions
FAC = {
    "Oathbound": dict(inner=(64, 108, 186), outer=(10, 20, 54), motif=(150, 196, 255),
                      metal=(GOLD_HI, GOLD, GOLD_LO), rim=(255, 214, 130), stud=(GOLD_HI, GOLD, GOLD_LO)),
    "Gravemark": dict(inner=(156, 34, 40), outer=(24, 5, 9), motif=(12, 6, 8),
                      metal=((248, 240, 218), (198, 184, 150), (92, 78, 58)), rim=(255, 104, 90),
                      stud=((255, 120, 110), (170, 30, 36), (70, 8, 12))),
    "Wildkin": dict(inner=(104, 136, 62), outer=(18, 30, 14), motif=(36, 62, 24),
                    metal=((255, 226, 150), (226, 152, 56), (110, 62, 18)), rim=(255, 200, 100),
                    stud=((250, 244, 220), (214, 200, 160), (120, 104, 70))),
}
R_OUT, R_IN = 122, 111


def medallion_bg(fac):
    p = FAC[fac]
    c = new()
    inner = disc(128, 128, R_IN)
    c.alpha_composite(radial_layer(128, 110, 124, p["inner"], p["outer"], inner, 1.15))
    m = blank()
    d = ImageDraw.Draw(m)
    if fac == "Oathbound":  # sunburst
        for i in range(18):
            a0 = i * 2 * math.pi / 18 - math.pi / 2
            a1 = a0 + math.pi / 18
            d.polygon([(k(128), k(116)), (k(128 + 170 * math.cos(a0)), k(116 + 170 * math.sin(a0))),
                       (k(128 + 170 * math.cos(a1)), k(116 + 170 * math.sin(a1)))], fill=255)
        c.alpha_composite(solid(p["motif"], ImageChops.multiply(m, inner), 0.14))
        ring = cut(disc(128, 128, 96), disc(128, 128, 93))
        c.alpha_composite(solid(GOLD, ring, 0.35))
    elif fac == "Gravemark":  # thorns curling in from the rim
        for i in range(10):
            a = i * 2 * math.pi / 10 + 0.2
            p0 = (128 + 112 * math.cos(a), 128 + 112 * math.sin(a))
            p1 = (128 + 92 * math.cos(a + 0.22), 128 + 92 * math.sin(a + 0.22))
            p2 = (128 + 70 * math.cos(a + 0.18), 128 + 70 * math.sin(a + 0.18))
            part(c, ImageChops.multiply(rmask(bez(p0, p1, p2), taper(20, 1)), inner), (46, 16, 20), outline=0, edge=0.2)
    else:  # leaves and amber seeds
        for i in range(12):
            a = i * 2 * math.pi / 12 + 0.1
            p0 = (128 + 113 * math.cos(a), 128 + 113 * math.sin(a))
            p1 = (128 + 96 * math.cos(a + 0.12), 128 + 96 * math.sin(a + 0.12))
            p2 = (128 + 78 * math.cos(a + 0.02), 128 + 78 * math.sin(a + 0.02))
            part(c, ImageChops.multiply(rmask(bez(p0, p1, p2), bulge(1, 15)), inner), p["motif"], outline=0, edge=0.25)
            sx, sy = 128 + 104 * math.cos(a + 0.26), 128 + 104 * math.sin(a + 0.26)
            c.alpha_composite(solid((230, 160, 60), disc(sx, sy, 2.6), 0.8))
    # inner vignette
    vig = cut(inner, disc(128, 128, R_IN - 10)).filter(ImageFilter.GaussianBlur(k(8)))
    c.alpha_composite(solid(INK, ImageChops.multiply(vig, inner), 0.85))
    return c, inner


def stud(c, x, y, r, cols, round_=False):
    hi, mid, lo = cols
    if round_:
        part(c, disc(x, y, r), mid, outline=1.6, hi=1.35, lo=0.7)
        c.alpha_composite(solid((255, 255, 255), disc(x - r * 0.3, y - r * 0.3, r * 0.3), 0.8))
        return
    c.alpha_composite(solid(INK, dilate(poly_mask([(x, y - r), (x + r, y), (x, y + r), (x - r, y)]), 1.5)))
    for i, col in enumerate((lo, mid, hi)):
        q = r * (1 - i * 0.28)
        c.alpha_composite(solid(col, poly_mask([(x, y - q), (x + q, y), (x, y + q), (x - q, y)])))


def medallion_rim(c, fac, studs=4):
    p = FAC[fac]
    outer_ink = cut(disc(128, 128, R_OUT + 1.6), disc(128, 128, R_OUT - 0.5))
    ring = metal_ring(S, S, (k(128 - R_OUT), k(128 - R_OUT), k(128 + R_OUT), k(128 + R_OUT)), k(R_OUT), k(R_OUT - R_IN), *p["metal"])
    c.alpha_composite(ring)
    c.alpha_composite(solid(INK, outer_ink))
    c.alpha_composite(solid(INK, cut(disc(128, 128, R_IN + 0.5), disc(128, 128, R_IN - 1.5))))
    c.alpha_composite(solid(p["metal"][0], cut(disc(128, 128, R_OUT - 3.2), disc(128, 128, R_OUT - 4.4)), 0.6))
    for i in range(studs):
        a = -math.pi / 2 + i * 2 * math.pi / studs
        stud(c, 128 + (R_OUT - 5.5) * math.cos(a), 128 + (R_OUT - 5.5) * math.sin(a), 8 if studs == 4 else 6.5,
             p["stud"], round_=(fac == "Wildkin"))


# ---------------------------------------------------------------- R6 bust
HEAD, ARMS = (150, 138, 122), (42, 42, 47)
STEEL, WOOD, GOLDC = (166, 176, 186), (120, 84, 52), (217, 173, 66)
BLACK, CRIMSON = (32, 30, 36), (158, 31, 36)
BONE = (214, 204, 172)
IRON, ASH = (64, 64, 70), (150, 136, 112)  # Gravemark gear
MOSS, MOSS_DARK, AMBER, BARK = (96, 128, 56), (56, 76, 38), (224, 150, 40), (92, 64, 40)


def box3(c, x0, y0, x1, y1, dx, dy, color, rnd=0.0, top=1.28, side=0.66):
    front = [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]
    topf = [(x0, y0), (x0 + dx, y0 - dy), (x1 + dx, y0 - dy), (x1, y0)]
    sidef = [(x1, y0), (x1 + dx, y0 - dy), (x1 + dx, y1 - dy), (x1, y1)]
    un = poly_mask([(x0, y0), (x0 + dx, y0 - dy), (x1 + dx, y0 - dy), (x1 + dx, y1 - dy), (x1, y1), (x0, y1)])
    if rnd:
        un = soften(un, rnd)
    c.alpha_composite(solid(INK, dilate(un, 2.4)))
    tmp = new()
    for pts, m in ((front, 1.0), (topf, top), (sidef, side)):
        tmp.alpha_composite(shade(poly_mask(pts), mulc(color, m)))
    tmp.putalpha(ImageChops.multiply(tmp.getchannel("A"), un))
    c.alpha_composite(tmp)


def face(c, x0, y0, x1, y1):
    cx, w, h = (x0 + x1) / 2, x1 - x0, y1 - y0
    ey = y0 + h * 0.44
    for ex in (cx - w * 0.17, cx + w * 0.17):
        c.alpha_composite(solid((20, 18, 22), ell_mask((ex - 4.6, ey - 7.5, ex + 4.6, ey + 7.5))))
        c.alpha_composite(solid((255, 255, 255), disc(ex - 1.3, ey - 3.2, 1.5), 0.8))
    pts = [(cx + t * w * 0.24, y0 + h * 0.68 + (1 - t * t) * w * 0.085) for t in np.linspace(-1, 1, 20)]
    c.alpha_composite(solid((20, 18, 22), rmask(pts, bulge(2.2, 5))))


# hats: each draws on the head whose top face spans y 82..90, x 92..176
def hat_dome(color, sockets=False):
    def f(c):
        m = ell_mask((86, 56, 182, 128))
        m = ImageChops.multiply(m, rrect_mask((0, 0, 256, 100), 0))
        brim = rrect_mask((82, 94, 186, 106), 4)
        part(c, union(m, brim), color, hi=1.3, lo=0.6)
        c.alpha_composite(solid(mulc(color, 0.55), cut(brim, rrect_mask((0, 0, 256, 99), 0)), 0.8))
        if sockets:
            for x in (116, 146):
                c.alpha_composite(solid((40, 30, 26), ell_mask((x - 6, 74, x + 6, 86)), 0.85))
            c.alpha_composite(solid((90, 80, 60), rmask(bez((132, 60), (126, 68), (134, 78)), 2), 0.9))
        else:
            c.alpha_composite(solid(mulc(color, 0.6), rmask(line((134, 58), (134, 98)), 6), 0.7))
    return f


def hat_cap(color, h=12, tilt=0.0):
    def f(c):
        lay = new()
        band = rrect_mask((88, 92 - h, 180, 98), 3)
        top = ell_mask((88, 92 - h - 9, 180, 92 - h + 9))
        part(lay, band, color, hi=1.1, lo=0.6)
        part(lay, top, mulc(color, 1.25), outline=1.6, hi=1.3, lo=0.85)
        if tilt:
            lay = lay.rotate(tilt, resample=Image.BICUBIC, center=(k(134), k(92)))
        c.alpha_composite(lay)
    return f


def hat_fin(color):
    """A crest running front to back over the head."""
    def f(c):
        arc = bez((106, 94), (106, 34), (174, 40))
        part(c, soften(poly_mask(arc + [(176, 88), (130, 94)]), 3), color, hi=1.35, lo=0.6)
        c.alpha_composite(solid(mulc(color, 0.55), rmask(bez((116, 90), (118, 54), (168, 52)), 3), 0.7))
    return f


def hat_horn(color):
    def f(c):
        part(c, rmask(bez((116, 94), (122, 54), (166, 30)), taper(34, 4)), color, hi=1.3, lo=0.6)
    return f


def hat_wedge(color):
    def f(c):
        part(c, poly_mask([(152, 40), (166, 94), (184, 86)]), mulc(color, 0.62), lo=0.7, hi=1.0)
        part(c, soften(poly_mask([(86, 98), (168, 98), (152, 40)]), 2), color, hi=1.3, lo=0.65)
    return f


def hat_mitre(color, trim):
    def f(c):
        m = soften(poly_mask([(104, 96), (104, 58), (128, 32), (152, 58), (152, 96)]), 3)
        part(c, m, color, hi=1.15, lo=0.72)
        c.alpha_composite(solid(trim, ImageChops.multiply(rmask(line((128, 38), (128, 96)), 7), m)))
        c.alpha_composite(solid(trim, ImageChops.multiply(rrect_mask((100, 84, 156, 96), 0), m)))
    return f


def hat_halo(color):
    def f(c):
        ring = cut(ell_mask((84, 52, 184, 82)), ell_mask((94, 58, 174, 76)))
        glow(c, ring, (255, 236, 150), 7, 0.9)
        part(c, ring, color, outline=1.6, hi=1.4, lo=0.85)
    return f


def hat_tall(color, rim):
    def f(c):
        lay = new()
        body = poly_mask([(98, 96), (170, 96), (176, 34), (110, 28)])
        part(lay, soften(body, 2), color, hi=1.6, lo=0.9)
        part(lay, ell_mask((108, 20, 178, 40)), mulc(color, 1.8), outline=1.6, hi=1.4, lo=1.0)
        part(lay, rrect_mask((92, 86, 176, 100), 3), mulc(color, 1.3), outline=1.6)
        lay.alpha_composite(solid(rim, rmask(line((172, 40), (168, 92)), 3), 0.7))
        c.alpha_composite(lay.rotate(-8, resample=Image.BICUBIC, center=(k(134), k(96))))
    return f


# held items --------------------------------------------------------------------
def pickaxe(handle, head, back_spike=True):
    def f(c):
        part(c, rmask(line((198, 262), (190, 108)), 12), handle, cyl=True)
        w = bulge(5, 18) if back_spike else taper(8, 24)
        p0 = (148, 146) if back_spike else (174, 108)
        part(c, rmask(bez(p0, (190, 88), (240, 126)), w), head, hi=1.35, lo=0.55)
    return f


def sword(c):
    part(c, rmask(line((186, 248), (189, 212)), 12), (70, 46, 32), cyl=True)
    part(c, disc(186, 250, 9), GOLDC, hi=1.4)
    blade = [(174, 208), (204, 208), (222, 62), (206, 30), (188, 60)]
    part(c, poly_mask(blade), STEEL, hi=1.45, lo=0.55)
    c.alpha_composite(solid((90, 98, 110), rmask(line((190, 200), (202, 72)), 3), 0.8))
    part(c, rmask(line((162, 210), (216, 206)), 11), GOLDC, hi=1.4)


def cleaver(c):
    part(c, rmask(line((188, 250), (192, 206)), 11), ASH, cyl=True)
    blade = soften(poly_mask([(176, 208), (206, 210), (240, 100), (222, 76), (188, 92)]), 2)
    part(c, blade, IRON, hi=1.6, lo=0.7)
    c.alpha_composite(solid((206, 210, 218), ImageChops.multiply(rmask(line((232, 104), (202, 206)), 5), blade), 0.8))


def bow(color, thorns=False):
    def f(c):
        pts = bez((66, 40), (0, 128), (66, 216))
        c.alpha_composite(solid((236, 230, 210), rmask(line((66, 40), (66, 216)), 2.2)))
        part(c, rmask(pts, bulge(6, 15)), color, hi=1.35, lo=0.6)
        part(c, rrect_mask((24, 114, 44, 142), 4), (70, 46, 32), outline=1.5)
        if thorns:
            for t in (0.12, 0.28, 0.72, 0.88):
                i = int(t * (len(pts) - 1))
                x, y = pts[i]
                part(c, poly_mask([(x - 4, y - 5), (x - 16, y - 2 if t < 0.5 else y + 2), (x - 3, y + 5)]), (40, 70, 30), outline=1.2)
    return f


def quiver(c):
    for i, dx in enumerate((0, 10, 20)):
        x0, y0, x1, y1 = 196 + dx, 176, 206 + dx * 1.1, 98 - i * 4
        c.alpha_composite(solid(INK, dilate(rmask(line((x0, y0), (x1, y1)), 4), 1.5)))
        c.alpha_composite(solid((200, 170, 120), rmask(line((x0, y0), (x1, y1)), 4)))
        part(c, poly_mask([(x1 - 6, y1 + 18), (x1, y1), (x1 + 6, y1 + 18), (x1, y1 + 12)]), (236, 236, 236), outline=1.4)


def spear(shaft, head, collar):
    def f(c):
        part(c, rmask(line((220, 262), (202, 104)), 11), shaft, cyl=True)
        part(c, rmask(line((204, 116), (201, 96)), 17), collar, hi=1.4)
        part(c, rmask(line((201, 100), (192, 42)), bulge(4, 32)), head, hi=1.45, lo=0.55)
    return f


def shield(face_c, trim, sun=False):
    def f(c):
        m = rrect_mask((26, 146, 112, 262), 8)
        part(c, m, face_c, hi=1.4, lo=0.55)
        c.alpha_composite(solid(trim, cut(m, erode(m, 6))))
        c.alpha_composite(solid(INK, cut(erode(m, 6), erode(m, 8)), 0.6))
        if sun:
            part(c, star(69, 198, 24, 9, 8), trim, outline=1.4, hi=1.4)
        else:
            inner = erode(m, 8)
            for p0, p1 in (((26, 146), (112, 262)), ((112, 146), (26, 262))):
                c.alpha_composite(solid(trim, ImageChops.multiply(rmask(line(p0, p1), 12), inner)))
            part(c, disc(69, 202, 16), trim, hi=1.45, lo=0.6)
    return f


def staff(shaft, orb_c, extra=None):
    def f(c):
        part(c, rmask(line((210, 262), (204, 92)), 10), shaft, cyl=True)
        if extra:
            extra(c)
        glow(c, disc(204, 72, 26), orb_c, 12, 0.95)
        m = disc(204, 72, 18)
        c.alpha_composite(solid(INK, dilate(m, 2)))
        c.alpha_composite(radial_layer(198, 66, 22, mix(orb_c, (255, 255, 255), 0.8), orb_c, m))
        c.alpha_composite(solid((255, 255, 255), ell_mask((192, 60, 202, 68)), 0.9))
    return f


def rays(color):
    def f(c):
        glow(c, star(204, 72, 46, 8, 8), color, 3, 0.9)
    return f


def sparkles(color):
    def f(c):
        for x, y, r in ((170, 44, 10), (232, 108, 8), (176, 104, 6)):
            glow(c, star(x, y, r, r * 0.25, 4), color, 2, 0.9)
            c.alpha_composite(solid((255, 255, 255), star(x, y, r, r * 0.22, 4)))
    return f


def wisps(color):
    def f(c):
        for p in (((160, 120), (150, 70), (186, 62)), ((240, 140), (246, 96), (222, 78))):
            glow(c, rmask(bez(*p), taper(2, 8)), color, 3, 0.9)
    return f


def drain(c):
    for i, (x, y) in enumerate(((150, 118), (166, 96), (182, 84))):
        r = 4 + i * 1.5
        m = union(disc(x, y, r), poly_mask([(x - r * 0.8, y - r * 0.5), (x - r * 2.4, y + r * 1.4), (x + r * 0.1, y + r * 0.95)]))
        glow(c, m, (255, 40, 60), 3, 0.7)
        part(c, m, (200, 20, 40), outline=1.2, hi=1.4)


def bone_knife(c):
    part(c, rmask(line((196, 256), (200, 200)), 13), BARK, cyl=True, hi=1.6)
    edge = [(186, 204), (214, 204)]
    for i, y in enumerate(range(186, 70, -20)):  # jagged back edge
        edge.append((214 + (8 if i % 2 else 0) + (204 - y) * 0.12, y))
    edge += [(206, 52), (184, 120)]
    part(c, soften(poly_mask(edge), 1.5), BONE, hi=1.2, lo=0.6)


def knob_club(c):
    part(c, rmask(line((176, 262), (214, 96)), taper(13, 17)), BARK, cyl=True, hi=1.6)
    part(c, disc(218, 82, 26), BONE, hi=1.25, lo=0.55)


def wings(color, trim, ragged=False, shade_c=None):
    """A pair of feathered wings behind the shoulders, rimmed in `trim`; `ragged` = torn, jagged feather tips."""
    def f(c):
        for side in (1, -1):
            def X(x):
                return x if side < 0 else 256 - x
            n = 7
            lead = bez((94, 170), (60, 140), (44, 66), 18)
            lower = bez((44, 66), (-6, 170), (94, 220), n * 2 + 1)
            if ragged:
                lower = [(x + (10 if i % 2 else -4), y + (12 if i % 2 else -6)) for i, (x, y) in enumerate(lower)]
            else:
                lower = [(x + (6 if i % 2 else 0), y + (4 if i % 2 else 0)) for i, (x, y) in enumerate(lower)]
            m = soften(poly_mask([(X(x), y) for x, y in lead + lower[1:] + [(92, 206)]]), 0.8 if ragged else 1.5)
            part(c, m, color, hi=1.25, lo=0.6)
            c.alpha_composite(solid(trim, cut(m, erode(m, 5)), 0.95))
            for t in (0.3, 0.5, 0.7):  # feather ribs
                i = int(t * (len(lower) - 1))
                x1, y1 = lower[i]
                c.alpha_composite(solid(mulc(shade_c or color, 0.55), ImageChops.multiply(rmask([(X(88), 180), (X(x1 + 6), y1 - 6)], 2.4), m), 0.7))
    return f


def hammer(c):
    part(c, rmask(line((208, 264), (196, 84)), 12), WOOD, cyl=True)
    head = soften(rrect_mask((150, 44, 246, 112), 5), 1)
    part(c, head, STEEL, hi=1.4, lo=0.55)
    c.alpha_composite(solid((90, 98, 110), rrect_mask((152, 100, 244, 111), 3), 0.7))
    part(c, rrect_mask((190, 40, 206, 118), 3), GOLDC, outline=1.6, hi=1.4)  # gold collar band through the head
    part(c, rrect_mask((148, 52, 160, 104), 3), (196, 204, 214), outline=1.4, hi=1.3)  # striking face


def great_axe(c):
    part(c, rmask(line((200, 264), (186, 66)), 11), ASH, cyl=True)
    blade = soften(poly_mask([(188, 76), (216, 52), (238, 80), (234, 138), (208, 166), (188, 132)]), 2)
    part(c, blade, IRON, hi=1.6, lo=0.7)
    c.alpha_composite(solid((206, 210, 218), ImageChops.multiply(rmask(bez((214, 56), (242, 100), (210, 164)), 5), blade), 0.85))
    part(c, rmask(line((186, 130), (186, 80)), 12), (40, 40, 46), outline=1.4)  # iron socket
    skull(c, 186, 46, 0.55)


UNITS = {
    # Oathbound
    "Delver": dict(fac="Oathbound", torso=(58, 98, 150), hat=hat_dome(GOLDC), front=[pickaxe(WOOD, STEEL)]),
    "Bladesworn": dict(fac="Oathbound", torso=(43, 94, 168), hat=hat_cap(STEEL, 10), front=[sword]),
    "Longbow": dict(fac="Oathbound", torso=(74, 124, 190), hat=hat_wedge((43, 94, 168)), back=[quiver], front=[bow(WOOD)]),
    "Bulwark": dict(fac="Oathbound", torso=(30, 68, 132), hat=hat_fin(GOLDC), back=[spear(STEEL, STEEL, GOLDC)],
                    front=[shield((43, 94, 168), GOLDC, sun=True)]),
    "Lumen": dict(fac="Oathbound", torso=(86, 142, 214), hat=hat_mitre((245, 242, 230), GOLDC),
                  front=[staff(GOLDC, (255, 244, 190), rays((255, 240, 170)))]),
    "Mender": dict(fac="Oathbound", torso=(196, 214, 236), hat=hat_halo(GOLDC),
                   front=[staff(WOOD, (150, 255, 180), sparkles((150, 255, 190)))]),
    "Angel": dict(fac="Oathbound", torso=(238, 230, 200), hat=hat_halo((255, 226, 120)), back=[wings((246, 244, 236), GOLDC)],
                  front=[staff(GOLDC, (255, 250, 225))]),
    "Colossus": dict(fac="Oathbound", torso=(52, 88, 140), hat=hat_cap(GOLDC, 14), giant=True, front=[hammer]),
    # Gravemark
    "Thrall": dict(fac="Gravemark", torso=(139, 35, 35), hat=hat_cap(BLACK, 9, tilt=-10), front=[pickaxe(ASH, IRON, False)]),
    "Reaver": dict(fac="Gravemark", torso=(184, 29, 36), hat=hat_fin(BONE), front=[cleaver]),
    "Bonebow": dict(fac="Gravemark", torso=(200, 48, 52), hat=hat_wedge(BLACK), back=[quiver], front=[bow(BONE)]),
    "Dreadguard": dict(fac="Gravemark", torso=(130, 24, 30), hat=hat_cap(BLACK, 16), back=[spear(ASH, IRON, IRON)],
                       front=[shield(CRIMSON, IRON)]),
    "Hexer": dict(fac="Gravemark", torso=(150, 22, 48), hat=hat_tall(BLACK, (200, 90, 120)),
                  front=[staff(IRON, (140, 230, 70), wisps((150, 240, 80)))]),
    "Leech": dict(fac="Gravemark", torso=(176, 30, 44), hat=hat_dome(BONE, sockets=True),
                  front=[staff(BONE, (255, 50, 70), drain)]),
    "Demon": dict(fac="Gravemark", torso=(112, 18, 30), head=(168, 112, 100), arms=(36, 26, 30), hat=hat_fin(BLACK),
                  back=[wings((46, 16, 24), CRIMSON, ragged=True)], front=[staff(IRON, (255, 110, 30))]),
    "Gravelord": dict(fac="Gravemark", torso=(96, 18, 26), hat=hat_fin(BONE), giant=True, front=[great_axe]),
    # Wildkin (neutral camps)
    "Gnasher": dict(fac="Wildkin", torso=MOSS, head=AMBER, arms=BARK, hat=hat_fin(BONE), front=[bone_knife]),
    "Thornslinger": dict(fac="Wildkin", torso=(132, 162, 74), head=BONE, arms=BARK, hat=hat_wedge(AMBER), back=[quiver],
                         front=[bow(BONE, thorns=True)]),
    "OldTusk": dict(fac="Wildkin", torso=MOSS_DARK, head=BONE, arms=BARK, hat=hat_horn(AMBER), giant=True,
                    front=[knob_club]),
}


def portrait(tid, u):
    fac = u["fac"]
    bg, inner = medallion_bg(fac)
    head = u.get("head", HEAD)
    b = new()
    glow(b, disc(128, 120, 50), FAC[fac]["motif"] if fac != "Gravemark" else (255, 120, 90), 22, 0.35)
    for f in u.get("back", []):
        f(b)
    g = 12 if u.get("giant") else 0
    arms = u.get("arms", ARMS)
    box3(b, 184 + g, 174, 212 + g, 270, 12, 8, arms)  # far arm
    box3(b, 44 - g, 176, 76 - g, 270, 12, 8, arms)  # near arm
    box3(b, 76 - g, 172, 170 + g, 270, 14, 8, u["torso"])  # torso
    box3(b, 94, 98, 160, 166, 14, 8, head, rnd=5)  # head
    face(b, 94, 98, 160, 166)
    if u.get("face_extra"):
        u["face_extra"](b)
    u["hat"](b)
    for f in u.get("front", []):
        f(b)
    # rim light from the upper right in the faction's light colour
    a = np.asarray(b.getchannel("A"), np.float32) / 255
    e = 4 * SS
    band = fblur(a * (1 - shift(a, -e, e)), SS * 2) * a
    arr = np.asarray(b, np.float32).copy()
    rim = np.array(FAC[fac]["rim"], np.float32)
    arr[..., :3] = arr[..., :3] + (rim - arr[..., :3]) * band[..., None] * 0.55
    b = Image.fromarray(arr.astype(np.uint8), "RGBA")
    b.putalpha(ImageChops.multiply(b.getchannel("A"), inner))
    bg.alpha_composite(b)
    medallion_rim(bg, fac)
    return finish(bg, "icon_unit_" + tid)


# ---------------------------------------------------------------- structures (slate plate)
def plate():
    c = new()
    box = (k(10), k(10), k(246), k(246))
    m = rounded_mask(S, S, box, k(30))
    c.alpha_composite(radial_layer(128, 96, 170, (78, 104, 128), (16, 20, 32), m, 1.1))
    ground = ImageChops.multiply(ell_mask((-20, 186, 276, 300)), m)
    c.alpha_composite(radial_layer(128, 200, 150, (92, 118, 64), (30, 42, 24), ground))
    c.alpha_composite(solid(INK, ImageChops.multiply(cut(m, rounded_mask(S, S, (k(22), k(22), k(234), k(234)), k(22))).filter(ImageFilter.GaussianBlur(k(6))), m), 0.8))
    return c, m


def plate_rim(c):
    c.alpha_composite(metal_ring(S, S, (k(10), k(10), k(246), k(246)), k(30), k(8)))
    edge = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(edge).rounded_rectangle((k(10), k(10), k(246), k(246)), k(30), outline=INK + (255,), width=int(k(1.5)))
    c.alpha_composite(edge)
    stud(c, 24, 24, 6, (GOLD_HI, GOLD, GOLD_LO))
    stud(c, 232, 24, 6, (GOLD_HI, GOLD, GOLD_LO))


WOODL, WOODD = (150, 106, 64), (96, 64, 38)
STONE = (136, 134, 140)


def ground_shadow(c, x0, x1, y):
    c.alpha_composite(solid(INK, ell_mask((x0, y - 8, x1, y + 8)).filter(ImageFilter.GaussianBlur(k(4))), 0.6))


def stake(c, p0, p1, w=13):
    m = rmask(line(p0, p1, 12), lambda t: w if t < 0.78 else w * (1 - (t - 0.78) / 0.22) + 0.5)
    part(c, m, WOODL, cyl=True)
    tip = ImageChops.multiply(m, rmask(line(p0, p1, 12), lambda t: 0 if t < 0.8 else 40))
    c.alpha_composite(solid((226, 196, 150), tip, 0.75))


def s_stakes(c):
    ground_shadow(c, 30, 226, 208)
    for x in (70, 128, 186):
        stake(c, (x + 30, 212), (x - 28, 96))
    part(c, rmask(line((26, 172), (230, 160)), 20), WOODD, cyl=True)
    for x in (70, 128, 186):
        stake(c, (x - 30, 214), (x + 26, 92))
        c.alpha_composite(solid((60, 50, 40), rmask(line((x - 6, 158), (x + 6, 172)), 4), 0.8))


def s_post(c):
    ground_shadow(c, 84, 176, 212)
    box3(c, 104, 84, 144, 214, 14, 8, WOODL)
    part(c, poly_mask([(104, 84), (144, 84), (158, 76), (132, 34)]), (176, 128, 80), hi=1.3, lo=0.7)
    part(c, poly_mask([(144, 84), (158, 76), (132, 34)]), (110, 76, 46), outline=0)
    for y in (110, 186):
        box3(c, 100, y, 148, y + 10, 14, 8, (80, 84, 92))
    for x in (114, 126, 136):
        c.alpha_composite(solid(WOODD, rmask(line((x, 124), (x + 1, 176)), 1.6), 0.6))


def log(c, x0, x1, ytop, ybot):
    xm = (x0 + x1) / 2
    m = soften(poly_mask([(x0, ybot), (x0, ytop + 16), (xm, ytop), (x1, ytop + 16), (x1, ybot)]), 1.5)
    part(c, m, WOODL, cyl=True, outline=2)
    c.alpha_composite(solid((226, 196, 150), ImageChops.multiply(m, rrect_mask((0, 0, 256, ytop + 14), 0)), 0.5))


def s_wall(c):
    ground_shadow(c, 26, 230, 214)
    tops = (72, 60, 68, 56, 66, 74)
    for i, t in enumerate(tops):
        log(c, 36 + i * 31, 64 + i * 31, t, 214)
    for y in (112, 176):
        part(c, rmask(line((30, y), (226, y - 6)), 12), WOODD, cyl=True)
        for i in range(6):
            x = 50 + i * 31
            c.alpha_composite(solid((200, 180, 130), rmask(line((x - 5, y - 7), (x + 5, y + 5)), 3), 0.9))


def s_tower(c):
    ground_shadow(c, 50, 206, 216)
    for p in (((96, 214), (110, 112)), ((160, 214), (146, 112))):
        part(c, rmask(line(*p), 8), WOODD, cyl=True)  # back legs
    part(c, rmask(line((100, 196), (156, 130)), 6), WOODD)
    part(c, rmask(line((156, 196), (100, 130)), 6), WOODD)
    for p in (((62, 216), (88, 110)), ((194, 216), (168, 110))):
        part(c, rmask(line(*p), 13), WOODL, cyl=True)
    box3(c, 68, 102, 182, 116, 14, 8, WOODL)
    box3(c, 84, 62, 166, 102, 12, 7, (170, 126, 82))
    c.alpha_composite(solid(INK, rrect_mask((120, 74, 130, 94), 2)))
    part(c, poly_mask([(72, 66), (178, 66), (190, 59), (130, 16)]), (150, 54, 44), hi=1.3, lo=0.6)
    part(c, poly_mask([(178, 66), (190, 59), (130, 16)]), (96, 34, 30), outline=0)
    banner(c, 130, 16, (60, 110, 200))


def banner(c, x, y, color):
    part(c, rmask(line((x, y + 2), (x, y - 14)), 3), (60, 50, 40), outline=1.2)
    part(c, poly_mask([(x + 1, y - 14), (x + 24, y - 10), (x + 16, y - 7), (x + 24, y - 3), (x + 1, y - 4)]), color, outline=1.4)


def crystal_cluster(c, x, y, s=1.0):
    for dx, h, w, col in ((-10, 26, 10, (60, 130, 230)), (8, 20, 9, (90, 170, 255)), (0, 36, 12, (120, 190, 255))):
        x0 = x + dx * s
        pts = [(x0 - w * s / 2, y), (x0 - w * s / 2, y - h * s * 0.7), (x0, y - h * s), (x0 + w * s / 2, y - h * s * 0.7), (x0 + w * s / 2, y)]
        glow(c, poly_mask(pts), (120, 190, 255), 4, 0.5)
        part(c, poly_mask(pts), col, outline=1.6, hi=1.5, lo=0.7)


def s_outpost(c):
    ground_shadow(c, 40, 216, 214)
    box3(c, 60, 130, 160, 212, 22, 12, (162, 118, 74))
    for y in (148, 166, 184, 202):
        c.alpha_composite(solid(WOODD, rmask(line((62, y), (158, y)), 1.6), 0.55))
    part(c, poly_mask([(52, 134), (110, 76), (168, 134)]), (176, 132, 86), hi=1.2, lo=0.7)  # gable
    part(c, poly_mask([(110, 76), (168, 134), (190, 122), (132, 64)]), (138, 58, 44), hi=1.25, lo=0.6)  # roof slope
    part(c, poly_mask([(48, 138), (110, 74), (116, 80), (58, 140)]), (138, 58, 44), hi=1.3, lo=0.7)
    part(c, union(rrect_mask((96, 168, 124, 212), 0), disc(110, 168, 14)), (44, 30, 22), outline=1.6, hi=1.0, lo=0.6)
    banner(c, 132, 58, GOLD)
    crystal_cluster(c, 196, 214, 1.1)


def stone_face(c, x0, y0, x1, y1, dx, dy, color=STONE, rows=12):
    box3(c, x0, y0, x1, y1, dx, dy, color)
    m = rrect_mask((x0, y0, x1, y1), 0)
    lines = blank()
    d = ImageDraw.Draw(lines)
    for j, y in enumerate(np.arange(y0 + rows, y1, rows)):
        d.line([(k(x0), k(y)), (k(x1), k(y))], fill=255, width=int(k(1.2)))
        off = (j % 2) * rows
        for x in np.arange(x0 + off + rows, x1, rows * 2):
            d.line([(k(x), k(y - rows)), (k(x), k(y))], fill=255, width=int(k(1.2)))
    c.alpha_composite(solid((50, 48, 56), ImageChops.multiply(lines, m), 0.55))


def merlons(c, x0, x1, y, dx, dy, color=STONE, n=4):
    w = (x1 - x0) / (2 * n - 1)
    for i in range(n):
        xa = x0 + i * 2 * w
        box3(c, xa, y - 12, xa + w, y, dx * 0.5, dy * 0.5, color)


def round_tower(c, xc, ytop, ybot, r, roof):
    m = union(rrect_mask((xc - r, ytop, xc + r, ybot), 0), ell_mask((xc - r, ybot - r * 0.4, xc + r, ybot + r * 0.4)))
    part(c, m, (150, 148, 154), cyl=True, hi=1.3, lo=0.55)
    for y in np.arange(ytop + 10, ybot, 10):
        c.alpha_composite(solid((50, 48, 56), ImageChops.multiply(rmask(line((xc - r, y), (xc + r, y)), 1.1), m), 0.5))
    c.alpha_composite(solid(INK, rrect_mask((xc - 2.5, ytop + 16, xc + 2.5, ytop + 30), 1)))
    part(c, poly_mask([(xc - r - 5, ytop + 2), (xc + r + 5, ytop + 2), (xc, ytop - r * 2.2)]), roof, hi=1.35, lo=0.6)
    return ytop - r * 2.2


def keep_body(c, x0, y0, x1, y1, tall_banner=GOLD):
    stone_face(c, x0, y0, x1, y1, 16, 9)
    merlons(c, x0, x1 + 16 * 0.5, y0 - 4, 16, 9, n=4)
    xm = (x0 + x1) / 2
    part(c, union(rrect_mask((xm - 14, y1 - 36, xm + 14, y1), 0), disc(xm, y1 - 36, 14)), (52, 36, 26), outline=1.6, hi=1.0, lo=0.6)
    for x in (x0 + 16, x1 - 16):
        c.alpha_composite(solid(INK, rrect_mask((x - 3, y0 + 20, x + 3, y0 + 38), 2)))
    banner(c, xm + 4, y0 - 16, tall_banner)


def s_keep(c):
    ground_shadow(c, 50, 214, 216)
    keep_body(c, 74, 72, 170, 214)


def s_bastion(c):
    ground_shadow(c, 26, 232, 218)
    keep_body(c, 82, 66, 166, 206)
    round_tower(c, 52, 118, 216, 20, (150, 54, 44))
    round_tower(c, 204, 118, 216, 20, (150, 54, 44))
    part(c, rrect_mask((60, 170, 196, 218), 0), (126, 124, 130), hi=1.2, lo=0.6)
    merlons(c, 64, 196, 170, 8, 4, (126, 124, 130), n=6)


def s_citadel(c):
    ground_shadow(c, 20, 236, 220)
    t1 = round_tower(c, 62, 70, 160, 16, GOLD)
    t2 = round_tower(c, 194, 70, 160, 16, GOLD)
    banner(c, 62, t1 + 2, (200, 50, 50))
    banner(c, 194, t2 + 2, (200, 50, 50))
    keep_body(c, 86, 52, 170, 200, (200, 50, 50))
    part(c, poly_mask([(86, 40), (186, 40), (128, 10)]), GOLD, hi=1.35, lo=0.6)
    round_tower(c, 40, 124, 220, 22, (150, 54, 44))
    round_tower(c, 216, 124, 220, 22, (150, 54, 44))
    part(c, rrect_mask((56, 174, 200, 222), 0), (126, 124, 130), hi=1.2, lo=0.6)
    merlons(c, 60, 200, 174, 8, 4, (126, 124, 130), n=7)


def s_barracks(c):
    ground_shadow(c, 14, 226, 216)
    box3(c, 28, 150, 176, 214, 24, 12, (162, 118, 74))
    for x in (28, 102, 176):  # corner and bay posts
        c.alpha_composite(solid(WOODD, rmask(line((x + 1, 152), (x + 1, 212)), 5), 0.85))
    c.alpha_composite(solid(WOODD, rmask(line((28, 172), (176, 172)), 3), 0.5))
    for xm in (65, 139):  # two doors
        part(c, union(rrect_mask((xm - 15, 186, xm + 15, 214), 0), disc(xm, 186, 15)), (44, 30, 22), outline=1.6, hi=1.0, lo=0.6)
        c.alpha_composite(solid(INK, rmask(line((xm, 172), (xm, 214)), 2), 0.8))
    part(c, poly_mask([(176, 154), (200, 142), (190, 92)]), (110, 44, 34), hi=1.0, lo=0.7)  # gable end
    part(c, poly_mask([(16, 156), (178, 156), (190, 92), (30, 92)]), (150, 58, 44), hi=1.25, lo=0.65)  # front roof slope
    for t in (0.33, 0.66):
        y = 92 + (156 - 92) * t
        c.alpha_composite(solid((90, 34, 28), rmask(line((30 - 14 * t, y), (190 - 12 * t, y)), 1.6), 0.6))
    part(c, rmask(line((30, 92), (190, 92)), 6), (110, 44, 34), outline=1.4)  # ridge
    part(c, rmask(line((36, 94), (36, 34)), 4), (60, 50, 40), outline=1.2)
    part(c, poly_mask([(37, 34), (66, 40), (55, 47), (66, 54), (37, 58)]), (60, 110, 200), outline=1.4)
    box3(c, 208, 190, 230, 214, 6, 4, (130, 96, 60))  # weapon crate
    c.alpha_composite(solid(STEEL, rmask(line((214, 190), (211, 170)), 3), 0.95))
    c.alpha_composite(solid(STEEL, rmask(line((224, 190), (228, 166)), 3), 0.95))


STRUCTURES = {"Stakes": s_stakes, "Post": s_post, "Wall": s_wall, "Tower": s_tower, "Outpost": s_outpost,
              "Keep": s_keep, "Bastion": s_bastion, "Citadel": s_citadel, "Barracks": s_barracks}


def structure(tid, fn):
    c, m = plate()
    lay = new()
    fn(lay)
    lay.putalpha(ImageChops.multiply(lay.getchannel("A"), m))
    c.alpha_composite(lay)
    plate_rim(c)
    return finish(c, "icon_structure_" + tid)


# ---------------------------------------------------------------- powers (faction medallion, 8 studs)
def cloud(c, color, y=0):
    m = union(ell_mask((40, 26 + y, 118, 92 + y)), ell_mask((86, 6 + y, 176, 84 + y)), ell_mask((138, 28 + y, 216, 94 + y)),
              rrect_mask((50, 56 + y, 206, 96 + y), 18))
    part(c, m, color, hi=1.35, lo=0.55)


def p_strike_oath(c):
    cloud(c, (74, 86, 118))
    bolt = poly_mask([(150, 70), (100, 140), (130, 140), (90, 226), (178, 120), (144, 120), (176, 70)])
    glow(c, bolt, (140, 200, 255), 10, 1.0)
    glow(c, star(100, 214, 40, 10, 8), (180, 220, 255), 4, 0.8)
    c.alpha_composite(solid(INK, dilate(bolt, 2.2)))
    c.alpha_composite(radial_layer(140, 100, 140, (255, 255, 240), (255, 220, 110), bolt))


def bone(c, p0, p1, w=10):
    m = union(rmask(line(p0, p1), w))
    dx, dy = p1[0] - p0[0], p1[1] - p0[1]
    ln = math.hypot(dx, dy)
    nx, ny = -dy / ln * w * 0.45, dx / ln * w * 0.45
    for p in (p0, p1):
        m = union(m, disc(p[0] + nx, p[1] + ny, w * 0.62), disc(p[0] - nx, p[1] - ny, w * 0.62))
    part(c, m, (238, 228, 200), hi=1.15, lo=0.65)


def p_strike_grave(c):
    glow(c, star(128, 214, 46, 12, 9), (255, 90, 60), 5, 0.9)
    for x, y in ((70, 52), (130, 30), (186, 70), (104, 120), (160, 140)):
        trail = rmask(line((x + 26, y - 44), (x, y)), taper(1, 12))
        glow(c, trail, (255, 70, 60), 4, 0.8)
        bone(c, (x - 8, y + 12), (x + 8, y - 14), 10)
    part(c, star(128, 212, 26, 9, 7, 0.2), (255, 140, 90), outline=1.4, hi=1.3)


def banner_cloth(c, color, trim, tattered):
    xs = np.linspace(100, 206, 24)
    top = [(x, 50 + 5 * math.sin((x - 100) / 18)) for x in xs]
    if tattered:
        bottom = [(x, 186 + (16 if i % 2 else -6) + 6 * math.sin((x - 100) / 18)) for i, x in enumerate(xs[::-1])]
    else:
        bottom = [(x, 180 - 34 * (1 - abs((x - 153) / 53)) + 6 * math.sin((x - 100) / 18)) for x in xs[::-1]]
    m = poly_mask(top + bottom)
    part(c, m, color, hi=1.3, lo=0.55)
    folds = blank()
    for x in (126, 160, 190):
        ImageDraw.Draw(folds).line([(k(x), k(50)), (k(x + 4), k(200))], fill=255, width=int(k(10)))
    c.alpha_composite(solid(INK, ImageChops.multiply(folds.filter(ImageFilter.GaussianBlur(k(6))), m), 0.35))
    if not tattered:
        c.alpha_composite(solid(trim, cut(m, erode(m, 7)), 0.95))
    return m


def skull(c, cx, cy, s=1.0):
    m = union(disc(cx, cy, 24 * s), rrect_mask((cx - 15 * s, cy + 6 * s, cx + 15 * s, cy + 30 * s), 5 * s))
    part(c, m, (236, 226, 200), hi=1.15, lo=0.65)
    for ex in (cx - 10 * s, cx + 10 * s):
        c.alpha_composite(solid((30, 10, 12), disc(ex, cy + 2 * s, 7 * s)))
    c.alpha_composite(solid((30, 10, 12), poly_mask([(cx, cy + 10 * s), (cx - 4 * s, cy + 17 * s), (cx + 4 * s, cy + 17 * s)])))
    for x in (cx - 7 * s, cx, cx + 7 * s):
        c.alpha_composite(solid((30, 10, 12), rmask(line((x, cy + 22 * s), (x, cy + 30 * s)), 2 * s)))


def p_rally_oath(c):
    part(c, rmask(line((94, 236), (94, 36)), 10), GOLDC, cyl=True, hi=1.4)
    part(c, poly_mask([(84, 40), (94, 12), (104, 40)]), GOLD_HI, hi=1.3)
    banner_cloth(c, (42, 92, 176), GOLD, False)
    glow(c, star(153, 104, 26, 10, 8), (255, 230, 150), 3, 0.6)
    part(c, star(153, 104, 24, 10, 8), GOLDC, outline=1.4, hi=1.4)
    part(c, rmask(line((90, 48), (210, 48)), 8), GOLDC, cyl=True, hi=1.4)


def p_rally_grave(c):
    part(c, rmask(line((94, 236), (94, 36)), 10), (40, 34, 40), cyl=True, hi=1.8)
    part(c, poly_mask([(84, 42), (94, 8), (104, 42)]), BONE, hi=1.2)
    banner_cloth(c, (150, 24, 32), BONE, True)
    skull(c, 153, 100, 1.0)
    part(c, rmask(line((90, 48), (210, 48)), 8), (40, 34, 40), cyl=True, hi=1.8)


def p_mend_oath(c):
    cone = poly_mask([(102, 0), (154, 0), (212, 230), (44, 230)])
    c.alpha_composite(solid((255, 246, 200), ImageChops.multiply(cone, Image.fromarray((np.clip(1 - YY / S, 0, 1) * 150).astype(np.uint8))), 1.0))
    cross = union(rrect_mask((106, 70, 150, 210), 8), rrect_mask((58, 116, 198, 160), 8))
    glow(c, cross, (255, 236, 150), 12, 1.0)
    c.alpha_composite(solid(INK, dilate(cross, 2.2)))
    c.alpha_composite(radial_layer(116, 110, 120, (255, 255, 245), (250, 200, 90), cross))
    sparkles((255, 240, 170))(c)


def p_mend_grave(c):
    part(c, ell_mask((48, 196, 208, 246)), (58, 44, 36), hi=1.2, lo=0.6)
    stone = union(rrect_mask((86, 140, 170, 224), 4), disc(128, 142, 42).crop((0, 0, S, S)))
    stone = ImageChops.multiply(stone, rrect_mask((0, 98, 256, 224), 0))
    part(c, stone, (118, 116, 124), hi=1.3, lo=0.55)
    c.alpha_composite(solid((40, 38, 46), rmask([(116, 150), (124, 166), (118, 180), (128, 198)], 3), 0.9))
    for x, y, r in ((64, 170, 6), (196, 160, 7), (90, 110, 5), (170, 104, 5)):
        m = union(disc(x, y, r), poly_mask([(x - r * 0.9, y - r * 0.4), (x, y - r * 2.6), (x + r * 0.9, y - r * 0.4)]))
        glow(c, m, (255, 50, 60), 3, 0.7)
        part(c, m, (210, 24, 40), outline=1.4, hi=1.4)
    heart = union(disc(112, 62, 22), disc(144, 62, 22), poly_mask([(92, 72), (164, 72), (128, 114)]))
    heart = soften(heart, 2)
    glow(c, heart, (255, 50, 60), 12, 1.0)
    part(c, heart, (220, 30, 46), hi=1.45, lo=0.55)
    c.alpha_composite(solid((255, 220, 220), ell_mask((102, 50, 116, 62)), 0.8))


POWERS = {("Strike", "Oathbound"): p_strike_oath, ("Strike", "Gravemark"): p_strike_grave,
          ("Rally", "Oathbound"): p_rally_oath, ("Rally", "Gravemark"): p_rally_grave,
          ("Mend", "Oathbound"): p_mend_oath, ("Mend", "Gravemark"): p_mend_grave}


def power(pid, fac, fn):
    bg, inner = medallion_bg(fac)
    lay = new()
    fn(lay)
    lay.putalpha(ImageChops.multiply(lay.getchannel("A"), inner))
    bg.alpha_composite(lay)
    medallion_rim(bg, fac, studs=8)
    return finish(bg, "icon_power_%s_%s" % (pid, fac))


# ---------------------------------------------------------------- action glyphs (gilded, transparent)
def gild(name, mask, cutouts=()):
    c = new()
    for m in cutouts:
        mask = cut(mask, m)
    c.alpha_composite(solid(INK, dilate(mask, 4)))
    a = np.asarray(mask, np.float32) / 255
    ys, xs = np.nonzero(a > 0.5)
    t = np.clip((YY - ys.min()) / max(1, ys.max() - ys.min()), 0, 1)
    top, midc, bot = np.array((255, 250, 228), np.float32), np.array((242, 204, 112), np.float32), np.array((170, 112, 40), np.float32)
    rgb = np.where(t[..., None] < 0.5, top + (midc - top) * (t[..., None] * 2), midc + (bot - midc) * ((t[..., None] - 0.5) * 2))
    e = 4 * SS
    hl = fblur(a * (1 - shift(a, e, e)), SS * 1.5) * a
    dk = fblur(a * (1 - shift(a, -e, -e)), SS * 2) * a
    rgb = rgb + (255 - rgb) * hl[..., None] * 0.7
    rgb = rgb * (1 - dk[..., None] * 0.45)
    img = Image.fromarray(np.clip(rgb, 0, 255).astype(np.uint8), "RGB").convert("RGBA")
    img.putalpha(mask)
    c.alpha_composite(img)
    return finish(c, "icon_action_" + name)


def chevrons(direction, n=2):
    ms = []
    for i in range(n):
        x = 70 + i * 66
        pts = [(x, 48), (x + 58, 128), (x, 208)]
        if direction < 0:
            pts = [(256 - px, py) for px, py in pts]
        ms.append(rmask(pts, 30))
    return soften(union(*ms), 2)


def arrow(p0, p1, w=26, head=62):
    dx, dy = p1[0] - p0[0], p1[1] - p0[1]
    ln = math.hypot(dx, dy)
    ux, uy = dx / ln, dy / ln
    base = (p1[0] - ux * head * 0.8, p1[1] - uy * head * 0.8)
    shaft = rmask(line(p0, base), w)
    tri = poly_mask([(p1[0] + ux * 4, p1[1] + uy * 4), (base[0] - uy * head * 0.6, base[1] + ux * head * 0.6),
                     (base[0] + uy * head * 0.6, base[1] - ux * head * 0.6)])
    return union(shaft, tri)


def heater(box):
    x0, y0, x1, y1 = box
    xm = (x0 + x1) / 2
    left = bez((x0, y0 + (y1 - y0) * 0.45), (x0, y1 - (y1 - y0) * 0.2), (xm, y1))
    right = bez((xm, y1), (x1, y1 - (y1 - y0) * 0.2), (x1, y0 + (y1 - y0) * 0.45))
    return poly_mask([(x0, y0)] + left + right + [(x1, y0)])


def tower_glyph(x0, x1, y0, y1):
    w = (x1 - x0) / 5
    m = rrect_mask((x0, y0 + 22, x1, y1), 0)
    for i in (0, 2, 4):
        m = union(m, rrect_mask((x0 + i * w, y0, x0 + (i + 1) * w, y0 + 24), 0))
    xm = (x0 + x1) / 2
    door = union(rrect_mask((xm - 18, y1 - 50, xm + 18, y1 + 2), 0), disc(xm, y1 - 50, 18))
    return m, door


def a_garrison(into):
    t, door = tower_glyph(20, 136, 34, 222)
    ar = arrow((244, 192), (88, 192), 26, 58) if into else arrow((66, 192), (244, 192), 26, 58)
    return union(cut(cut(t, door), dilate(ar, 7)), ar), []


def a_attack_move():
    blade = poly_mask([(84, 172), (100, 188), (214, 74), (228, 28), (182, 42)])
    guard = rmask(line((64, 156), (116, 208)), 18)
    grip = rmask(line((88, 184), (56, 216)), 16)
    pommel = disc(48, 224, 14)
    m = union(blade, guard, grip, pommel)
    lines = union(rmask(line((40, 110), (90, 110)), 12), rmask(line((24, 140), (66, 140)), 12), rmask(line((130, 230), (130, 186)), 12),
                  rmask(line((160, 238), (160, 206)), 12))
    return union(m, lines)


def a_build():
    ux, uy = 0.6, -0.8
    nx, ny = 0.8, 0.6
    cx, cy = 156, 82
    head = poly_mask([(cx + nx * sx * 70 + ux * sy * 30, cy + ny * sx * 70 + uy * sy * 30) for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))])
    handle = rmask(line((58, 232), (cx, cy)), 26)
    return soften(union(handle, head), 4)


def a_train():
    m = union(rrect_mask((72, 22, 136, 84), 12), rrect_mask((52, 92, 156, 176), 6), rrect_mask((14, 92, 46, 172), 6),
              rrect_mask((162, 92, 194, 172), 6), rrect_mask((52, 182, 100, 246), 6), rrect_mask((108, 182, 156, 246), 6))
    plus = union(rrect_mask((178, 144, 206, 236), 4), rrect_mask((146, 176, 238, 204), 4))
    ring = dilate(plus, 8)
    return union(cut(m, ring), plus)


def a_queue():
    top = poly_mask([(68, 50), (188, 50), (128, 128)])
    bot = poly_mask([(128, 128), (68, 206), (188, 206)])
    bars = union(rrect_mask((52, 28, 204, 50), 8), rrect_mask((52, 206, 204, 228), 8))
    m = union(soften(union(top, bot), 4), bars)
    sand_hole = union(poly_mask([(84, 62), (172, 62), (128, 116)]), poly_mask([(128, 142), (84, 194), (172, 194)]))
    sand = union(poly_mask([(106, 90), (150, 90), (128, 116)]), poly_mask([(128, 160), (92, 194), (164, 194)]))
    return cut(m, cut(sand_hole, sand))


def a_locked():
    shackle = rmask(bez((80, 120), (80, 30), (128, 30), 12) + bez((128, 30), (176, 30), (176, 120), 12)[1:], 24)
    body = rrect_mask((50, 112, 206, 232), 18)
    key = union(disc(128, 160, 15), poly_mask([(120, 164), (136, 164), (142, 206), (114, 206)]))
    return cut(union(shackle, body), key)


def actions():
    out = {}
    shield_m = heater((50, 30, 206, 232))
    inner = heater((74, 52, 182, 202))
    out["Defend"] = (shield_m, [cut(inner, heater((84, 62, 172, 190)))])
    out["Advance"] = (chevrons(1), [])
    out["Retreat"] = (chevrons(-1), [])
    octo = [(128 + 104 * math.cos(math.pi / 8 + i * math.pi / 4), 128 + 104 * math.sin(math.pi / 8 + i * math.pi / 4)) for i in range(8)]
    out["Stop"] = (soften(poly_mask(octo), 3), [rrect_mask((70, 112, 186, 144), 6)])
    out["Hold"] = (union(arrow((14, 128), (104, 128), 24, 56), arrow((242, 128), (152, 128), 24, 56), rrect_mask((116, 30, 140, 226), 6)), [])
    sq = []
    for row in range(3):
        for col in range(row + 1):
            x = 128 + (col - row / 2) * 62
            y = 58 + row * 66
            sq.append(rrect_mask((x - 24, y - 24, x + 24, y + 24), 8))
    out["Formation"] = (union(*sq), [])
    g, gc = a_garrison(True)
    out["Garrison"] = (g, gc)
    u, uc = a_garrison(False)
    out["Ungarrison"] = (u, uc)
    out["Upgrade"] = (union(arrow((128, 160), (128, 24), 44, 110), rmask([(60, 236), (128, 180), (196, 236)], 30)), [])
    out["Cancel"] = (soften(union(rmask(line((52, 52), (204, 204)), 44), rmask(line((204, 52), (52, 204)), 44)), 3), [])
    out["AttackMove"] = (a_attack_move(), [])
    out["Build"] = (a_build(), [])
    out["Train"] = (a_train(), [])
    out["Queue"] = (a_queue(), [])
    out["Locked"] = (a_locked(), [])
    return out


# ---------------------------------------------------------------- run
def sheet(groups):
    slot = Image.open(os.path.join(OUT, "slot.png")).convert("RGBA")
    rows = []
    for title, imgs in groups:
        rows.append(imgs)
    W = 16 + 9 * 140
    H = 16 + sum(((len(r) + 8) // 9) * 216 for r in rows) + 320
    sh = vgrad(W, H, (96, 132, 70), (60, 84, 52), noise=6).convert("RGBA")
    y = 16
    for imgs in rows:
        for i, img in enumerate(imgs):
            x = 16 + (i % 9) * 140
            yy = y + (i // 9) * 216
            sh.alpha_composite(img.resize((128, 128), Image.LANCZOS), (x, yy))
            s = slot.resize((76, 76), Image.LANCZOS)
            sh.alpha_composite(s, (x, yy + 134))
            sh.alpha_composite(img.resize((64, 64), Image.LANCZOS), (x + 6, yy + 140))
            sh.alpha_composite(img.resize((40, 40), Image.LANCZOS), (x + 84, yy + 152))
        y += ((len(imgs) + 8) // 9) * 216
    x = 16
    for name in ("bg_panel", "bg_card", "bg_slot", "bg_banner"):
        p = os.path.join(OUT, name + ".png")
        if os.path.exists(p):
            im = Image.open(p).convert("RGBA")
            im.thumbnail((300, 300))
            sh.alpha_composite(im, (x, y))
            x += im.width + 12
    sh.convert("RGB").save(os.path.join(OUT, "_icons_sheet.png"))


def main(only=None):
    groups = []
    units = [portrait(t, u) for t, u in UNITS.items() if not only or t in only]
    groups.append(("units", units))
    groups.append(("structures", [structure(t, f) for t, f in STRUCTURES.items() if not only or t in only]))
    if not only:
        groups.append(("powers", [power(p, f, fn) for (p, f), fn in POWERS.items()]))
        groups.append(("actions", [gild(n, m, cs) for n, (m, cs) in actions().items()]))
        sheet(groups)  # a partial run must not overwrite the full contact sheet
    print("wrote", sum(len(g[1]) for g in groups), "icons")


if __name__ == "__main__":
    import sys
    main(sys.argv[1:] or None)
