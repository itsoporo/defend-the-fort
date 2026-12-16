"""Original HUD frame art, drawn from formulas (no source images). Writes assets/ui/*.png.

Every frame is a 9-slice: corners keep their ornament, edges and centre stretch. Drawn at 4x
and downsampled for clean edges. Run: python tools/ui/frames.py
"""
import math
import os

import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageFilter

OUT = os.path.join(os.path.dirname(__file__), "..", "..", "assets", "ui")
SS = 4  # supersampling

GOLD_HI, GOLD, GOLD_LO = (255, 232, 160), (214, 170, 82), (120, 84, 34)
INK = (12, 14, 20)


def lerp(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


def vgrad(w, h, top, bottom, noise=0.0, seed=1):
    """Vertical gradient with a little grain so large panels don't band."""
    t = np.linspace(0, 1, h)[:, None, None]
    img = np.array(top)[None, None, :] * (1 - t) + np.array(bottom)[None, None, :] * t
    img = np.repeat(img, w, axis=1)
    if noise:
        rng = np.random.default_rng(seed)
        img += rng.normal(0, noise, (h, w, 1))
    return Image.fromarray(np.clip(img, 0, 255).astype("uint8"), "RGB")


def rounded_mask(w, h, box, r):
    m = Image.new("L", (w, h), 0)
    ImageDraw.Draw(m).rounded_rectangle(box, r, fill=255)
    return m


def metal_ring(w, h, box, r, width, hi=GOLD_HI, mid=GOLD, lo=GOLD_LO):
    """A bevelled metal border: light on the top-left, dark on the bottom-right."""
    outer = rounded_mask(w, h, box, r)
    inner = rounded_mask(w, h, (box[0] + width, box[1] + width, box[2] - width, box[3] - width), max(1, r - width))
    ring = ImageChops.subtract(outer, inner)
    yy, xx = np.mgrid[0:h, 0:w]
    t = np.clip((xx / w + yy / h) / 2, 0, 1)[..., None]
    col = np.where(t < 0.5, np.array(hi) + (np.array(mid) - np.array(hi)) * (t * 2), np.array(mid) + (np.array(lo) - np.array(mid)) * ((t - 0.5) * 2))
    layer = Image.fromarray(col.astype("uint8"), "RGB").convert("RGBA")
    layer.putalpha(ring)
    return layer


def corner_ornament(size):
    """A gold corner: a diamond stud with two curling leaves along the edges."""
    s = size
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    c = s * 0.30
    for i, col in enumerate((GOLD_LO, GOLD, GOLD_HI)):
        k = s * (0.19 - i * 0.05)
        d.polygon([(c, c - k), (c + k, c), (c, c + k), (c - k, c)], fill=col + (255,))
    for flip in (False, True):
        pts = []
        for j in range(40):
            t = j / 39
            along = c + s * 0.14 + t * s * 0.52
            off = c - s * 0.05 + math.sin(t * math.pi) * s * 0.11 * (1 - t * 0.4)
            pts.append((off, along) if flip else (along, off))
        d.line(pts, fill=GOLD + (255,), width=max(2, int(s * 0.045)), joint="curve")
        end = pts[-1]
        rr = s * 0.045
        d.ellipse([end[0] - rr, end[1] - rr, end[0] + rr, end[1] + rr], fill=GOLD_HI + (255,))
    return img


def with_shadow(img, blur, alpha=150):
    sh = Image.new("RGBA", img.size, (0, 0, 0, 0))
    a = img.getchannel("A").filter(ImageFilter.GaussianBlur(blur))
    sh.putalpha(a.point(lambda v: int(v * alpha / 255)))
    return Image.alpha_composite(sh, img)


def frame(name, w, h, top, bottom, radius=10, border=5, inner_line=True, ornaments=0, pad=6, gloss=0.0, metal=(GOLD_HI, GOLD, GOLD_LO)):
    W, H, p, r, b = w * SS, h * SS, pad * SS, radius * SS, border * SS
    box = (p, p, W - p, H - p)
    fill = vgrad(W, H, top, bottom, noise=2.2).convert("RGBA")
    fill.putalpha(rounded_mask(W, H, box, r))
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    img = Image.alpha_composite(img, fill)
    if gloss:  # soft light band across the top half
        g = Image.new("RGBA", (W, H), (255, 255, 255, 0))
        gm = rounded_mask(W, H, (p + b, p + b, W - p - b, H // 2), max(1, r - b))
        g.putalpha(gm.point(lambda v: int(v * gloss)))
        img = Image.alpha_composite(img, g)
    # inner shadow so the fill sits below the rim
    sh = Image.new("L", (W, H), 0)
    ImageDraw.Draw(sh).rounded_rectangle((p + b, p + b, W - p - b, H - p - b), max(1, r - b), outline=255, width=6 * SS)
    sh = sh.filter(ImageFilter.GaussianBlur(4 * SS))
    dark = Image.new("RGBA", (W, H), INK + (0,))
    dark.putalpha(ImageChops.multiply(sh, rounded_mask(W, H, box, r)).point(lambda v: int(v * 0.7)))
    img = Image.alpha_composite(img, dark)
    img = Image.alpha_composite(img, metal_ring(W, H, box, r, b, *metal))
    edge = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(edge).rounded_rectangle(box, r, outline=INK + (255,), width=SS)
    img = Image.alpha_composite(img, edge)
    if inner_line:
        k = p + b + 4 * SS
        line = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        ImageDraw.Draw(line).rounded_rectangle((k, k, W - k, H - k), max(1, r - b - 3 * SS), outline=metal[1] + (150,), width=SS)
        img = Image.alpha_composite(img, line)
    if ornaments:
        o = corner_ornament(ornaments * SS)
        for i, (x, y) in enumerate(((p, p), (W - p, p), (W - p, H - p), (p, H - p))):
            oo = o.rotate(-90 * i)
            img.alpha_composite(oo, (x if i in (0, 3) else x - oo.width, y if i in (0, 1) else y - oo.height))
    img = with_shadow(img, 3 * SS)
    img = img.resize((w, h), Image.LANCZOS)
    img.save(os.path.join(OUT, name + ".png"))
    return img


def icon(name, draw_fn, size=96):
    S = size * SS
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    draw_fn(ImageDraw.Draw(img), S)
    img = with_shadow(img, 2 * SS, 170).resize((size, size), Image.LANCZOS)
    img.save(os.path.join(OUT, name + ".png"))
    return img


def coin(d, S):
    d.ellipse([S * 0.12, S * 0.12, S * 0.88, S * 0.88], fill=GOLD_LO + (255,))
    d.ellipse([S * 0.15, S * 0.13, S * 0.85, S * 0.83], fill=GOLD + (255,))
    d.ellipse([S * 0.25, S * 0.23, S * 0.75, S * 0.73], outline=GOLD_HI + (255,), width=int(S * 0.035))
    k = S * 0.13
    d.polygon([(S / 2, S * 0.48 - k), (S / 2 + k, S * 0.48), (S / 2, S * 0.48 + k), (S / 2 - k, S * 0.48)], fill=GOLD_HI + (255,))


def crystal(d, S):
    hi, mid, lo = (190, 230, 255), (84, 160, 255), (30, 70, 170)
    top, left, right, bot, cx = (S * 0.5, S * 0.08), (S * 0.22, S * 0.42), (S * 0.78, S * 0.42), (S * 0.5, S * 0.92), S * 0.5
    d.polygon([top, left, (cx, S * 0.42)], fill=hi + (255,))
    d.polygon([top, right, (cx, S * 0.42)], fill=mid + (255,))
    d.polygon([left, bot, (cx, S * 0.42)], fill=mid + (255,))
    d.polygon([right, bot, (cx, S * 0.42)], fill=lo + (255,))
    d.line([top, left, bot, right, top], fill=(14, 30, 80, 255), width=int(S * 0.02))


def helm(d, S):
    hi, mid, lo = (236, 240, 246), (170, 180, 194), (84, 92, 108)
    d.pieslice([S * 0.16, S * 0.12, S * 0.84, S * 0.92], 180, 360, fill=mid + (255,))
    d.rectangle([S * 0.16, S * 0.50, S * 0.84, S * 0.70], fill=mid + (255,))
    d.polygon([(S * 0.16, S * 0.70), (S * 0.40, S * 0.70), (S * 0.34, S * 0.90), (S * 0.20, S * 0.84)], fill=lo + (255,))
    d.polygon([(S * 0.84, S * 0.70), (S * 0.60, S * 0.70), (S * 0.66, S * 0.90), (S * 0.80, S * 0.84)], fill=lo + (255,))
    d.rectangle([S * 0.26, S * 0.50, S * 0.74, S * 0.58], fill=INK + (255,))
    d.rectangle([S * 0.46, S * 0.20, S * 0.54, S * 0.78], fill=hi + (255,))


def main():
    os.makedirs(OUT, exist_ok=True)
    slate_top, slate_bot = (44, 52, 70), (20, 24, 36)
    made = {
        # big panels: slate glass with a gold rim and corner leaves
        "panel": frame("panel", 192, 192, slate_top, slate_bot, radius=12, border=5, ornaments=44),
        # small surfaces: tooltip, toast, cards
        "card": frame("card", 96, 96, (38, 44, 60), (18, 21, 32), radius=8, border=3, inner_line=False),
        # title plate that sits on top of a panel
        "plate": frame("plate", 192, 64, (132, 34, 40), (70, 14, 22), radius=8, border=4, gloss=0.10),
        # buttons: idle steel-blue, hover brighter, active crimson, disabled grey
        "button": frame("button", 128, 64, (62, 78, 108), (30, 38, 60), radius=9, border=4, gloss=0.12),
        "button_hover": frame("button_hover", 128, 64, (84, 104, 140), (40, 52, 80), radius=9, border=4, gloss=0.18),
        "button_active": frame("button_active", 128, 64, (176, 48, 52), (96, 20, 28), radius=9, border=4, gloss=0.14),
        "button_disabled": frame("button_disabled", 128, 64, (64, 66, 72), (38, 40, 46), radius=9, border=4,
                                 metal=((170, 170, 170), (120, 120, 120), (70, 70, 70))),
        # square slot behind a unit / structure icon
        "slot": frame("slot", 96, 96, (30, 36, 50), (12, 14, 22), radius=8, border=4),
        # progress / health bar trough and its white fill (tint with ImageColor3)
        "bar": frame("bar", 96, 32, (16, 18, 26), (26, 30, 42), radius=6, border=3, inner_line=False, pad=3),
        "bar_fill": frame("bar_fill", 64, 24, (255, 255, 255), (170, 170, 170), radius=4, border=0, inner_line=False, pad=2, gloss=0.25,
                          metal=((255, 255, 255),) * 3),
        "icon_gold": icon("icon_gold", coin),
        "icon_mana": icon("icon_mana", crystal),
        "icon_pop": icon("icon_pop", helm),
    }
    # contact sheet on a busy background, to judge the art in context
    sheet = vgrad(900, 420, (96, 132, 70), (70, 96, 58), noise=6).convert("RGBA")
    x = y = 12
    for name, img in made.items():
        if x + img.width > 890:
            x, y = 12, y + 204
        sheet.alpha_composite(img, (x, y))
        x += img.width + 12
    sheet.convert("RGB").save(os.path.join(OUT, "_contact_sheet.png"))
    print("wrote", len(made), "images to", os.path.normpath(OUT))


if __name__ == "__main__":
    main()
