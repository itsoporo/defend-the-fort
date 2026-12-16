"""Original panel background textures, drawn from formulas. Writes assets/ui/bg_*.png.

Meant to sit behind the 9-slice frames (ScaleType Crop or Stretch), so they are not seamless:
stone or cloth texture, faint engraved filigree and a vignette, kept dark and low-contrast so text
stays readable. Run: python tools/ui/backgrounds.py
"""
import math
import os

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

from frames import OUT

SS = 2


def fbm(w, h, seed, octaves=((3, 1.0), (6, 0.55), (12, 0.3), (24, 0.16), (48, 0.08))):
    """Fractal value noise in about -1..1."""
    rng = np.random.default_rng(seed)
    acc = np.zeros((h, w), np.float32)
    total = 0.0
    for cells, amp in octaves:
        g = Image.fromarray(rng.random((cells + 1, cells + 1)).astype(np.float32), "F")
        acc += np.asarray(g.resize((w, h), Image.BICUBIC), np.float32) * amp
        total += amp
    acc /= total
    return (acc - acc.mean()) / (acc.std() + 1e-6) * 0.5


def grad(h, w, top, bottom):
    t = np.linspace(0, 1, h, dtype=np.float32)[:, None, None]
    return np.array(top, np.float32) * (1 - t) + np.array(bottom, np.float32) * t + np.zeros((h, w, 3), np.float32)


def vignette(h, w, strength, power=2.2):
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    d = np.hypot((xx / w - 0.5) * 2, (yy / h - 0.5) * 2) / math.sqrt(2)
    return 1 - strength * np.clip(d, 0, 1) ** power


def filigree(w, h, width):
    """Mirrored scrollwork: corner spirals, edge vines and a centre lozenge. Returns an L mask."""
    m = Image.new("L", (w, h), 0)
    d = ImageDraw.Draw(m)

    def spiral(cx, cy, r0, turns, a0, sign):
        pts = []
        for i in range(90):
            t = i / 89
            a = a0 + sign * t * turns * 2 * math.pi
            r = r0 * (1 - 0.82 * t)
            pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
        return pts

    q = []  # top-left quadrant curves, in 0..1 units
    q.append(spiral(0.16, 0.16, 0.11, 1.2, math.pi * 0.25, 1))
    q.append([(0.22 + t * 0.26, 0.07 + 0.018 * math.sin(t * math.pi * 4)) for t in np.linspace(0, 1, 60)])
    q.append([(0.07 + 0.018 * math.sin(t * math.pi * 4), 0.22 + t * 0.26) for t in np.linspace(0, 1, 60)])
    q.append(spiral(0.44, 0.105, 0.035, 0.9, math.pi, -1))
    q.append(spiral(0.105, 0.44, 0.035, 0.9, -math.pi / 2, 1))
    for curve in q:
        for fx, fy in ((False, False), (True, False), (False, True), (True, True)):
            pts = [((1 - x) * w if fx else x * w, (1 - y) * h if fy else y * h) for x, y in curve]
            d.line(pts, fill=255, width=width, joint="curve")
    cx, cy = w / 2, h / 2
    for s in (0.16, 0.12):
        d.polygon([(cx, cy - s * h), (cx + s * w, cy), (cx, cy + s * h), (cx - s * w, cy)], outline=255, width=width)
    d.ellipse([cx - 0.02 * w, cy - 0.02 * h, cx + 0.02 * w, cy + 0.02 * h], outline=255, width=width)
    return m


def engrave(rgb, mask, depth=0.22, light=0.07):
    """Cut the mask into the surface: dark groove with a lit lower lip."""
    a = np.asarray(mask.filter(ImageFilter.GaussianBlur(0.8)), np.float32)[..., None] / 255
    lip = np.roll(np.roll(a, 2, axis=0), 2, axis=1)
    rgb = rgb * (1 - a * depth)
    return rgb + (255 - rgb) * np.clip(lip - a, 0, 1) * light


def save(name, rgb, w, h):
    img = Image.fromarray(np.clip(rgb, 0, 255).astype(np.uint8), "RGB").resize((w, h), Image.LANCZOS)
    img.save(os.path.join(OUT, name + ".png"))
    return img


def stone(w, h, top, bottom, seed, grain=5.0, mottle=0.10, crack=0.12):
    rgb = grad(h, w, top, bottom)
    n = fbm(w, h, seed)
    veins = np.abs(fbm(w, h, seed + 7, ((4, 1.0), (9, 0.5), (20, 0.25))))  # faint cracks along noise zero lines
    rgb *= (1 + mottle * n)[..., None]
    rgb *= (1 - crack * np.clip(1 - veins * 10, 0, 1))[..., None]
    rgb += np.random.default_rng(seed + 1).normal(0, grain, (h, w, 1))
    return rgb


def bg_panel():
    w = h = 512 * SS
    rgb = stone(w, h, (46, 54, 72), (20, 24, 36), 11)
    rgb = engrave(rgb, filigree(w, h, 3 * SS), 0.28, 0.09)
    rgb *= vignette(h, w, 0.55)[..., None]
    return save("bg_panel", rgb, 512, 512)


def bg_card():
    w = h = 512 * SS
    rgb = stone(w, h, (58, 66, 86), (34, 40, 56), 23, grain=4.0, mottle=0.07, crack=0.03)
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    hatch = (np.sin((xx + yy) / (6 * SS)) > 0.92).astype(np.float32)
    rgb *= (1 - 0.05 * hatch)[..., None]
    rgb *= vignette(h, w, 0.35)[..., None]
    return save("bg_card", rgb, 512, 512)


def bg_slot():
    w = h = 512 * SS
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    d = np.clip(np.hypot(xx / w - 0.5, yy / h - 0.42) * 1.7, 0, 1)
    rgb = np.array((34, 40, 56), np.float32) * (1 - d[..., None]) + np.array((8, 10, 16), np.float32) * d[..., None]
    rgb *= (1 + 0.08 * fbm(w, h, 31))[..., None]
    edge = np.minimum(np.minimum(xx, w - 1 - xx), np.minimum(yy, h - 1 - yy)) / w
    rgb *= (0.45 + 0.55 * np.clip(edge / 0.12, 0, 1) ** 0.7)[..., None]  # inner shadow
    rgb += np.random.default_rng(32).normal(0, 3.0, (h, w, 1))
    return save("bg_slot", rgb, 512, 512)


def bg_banner():
    w, h = 512 * SS, 128 * SS
    rgb = grad(h, w, (138, 36, 42), (66, 12, 20))
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    weave = 0.5 * np.sin(xx / (1.6 * SS)) * np.sin(yy / (1.6 * SS) + np.sin(xx / (40 * SS)))
    rgb *= (1 + 0.05 * weave + 0.10 * fbm(w, h, 41, ((4, 1.0), (10, 0.4), (30, 0.2))))[..., None]
    glow = np.exp(-(((xx / w - 0.5) / 0.35) ** 2) - (((yy / h - 0.45) / 0.6) ** 2))
    rgb += (glow * 26)[..., None] * np.array((1.0, 0.55, 0.4), np.float32)
    for y in (10 * SS, h - 11 * SS):  # gold thread lines
        band = np.exp(-((yy - y) / (1.2 * SS)) ** 2)
        rgb += (band * 70)[..., None] * np.array((1.0, 0.8, 0.45), np.float32)
    rgb *= vignette(h, w, 0.5, 3.0)[..., None]
    return save("bg_banner", rgb, 512, 128)


def main():
    for f in (bg_panel, bg_card, bg_slot, bg_banner):
        f()
    print("wrote 4 backgrounds to", os.path.normpath(OUT))


if __name__ == "__main__":
    main()
