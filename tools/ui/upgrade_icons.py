"""Research icons for the castle yard / building panels: assets/ui/upgrade_<Id>.png (256 px, transparent) + _upgrade_sheet.png.

Pictograms in the same inked, top-left-lit style as the structure / action icons (reuses tools/ui/icons.py
primitives). Run: python tools/ui/upgrade_icons.py
"""
import math
import os

import numpy as np
from PIL import Image, ImageDraw

import icons as I
from icons import (INK, OUT, SIZE, SS, blank, bez, bulge, cut, disc, finish, line, new, part, poly_mask, rmask,
                   rrect_mask, soften, solid, taper, union)

STEEL, STEEL_HI, IRON = (170, 180, 192), (206, 214, 226), (92, 100, 114)
WOOD, WOOD_HI, WOOD_LO = (128, 88, 54), (156, 110, 70), (96, 64, 40)
GOLD, GOLD_HI = (217, 173, 66), (250, 214, 112)
RED, RED_HI = (178, 48, 44), (214, 78, 62)
STONE, STONE_HI = (150, 150, 146), (182, 182, 176)
SKIN = (192, 146, 104)
DARK = (24, 26, 34)


def T(pts, dx=0, dy=0, ang=0.0, sx=1.0):
    """Rotate (degrees, clockwise on screen) about the origin, then translate."""
    a = math.radians(ang)
    ca, sa = math.cos(a), math.sin(a)
    return [(x * sx * ca - y * sa + dx, x * sx * sa + y * ca + dy) for x, y in pts]


def P(c, pts, base, **kw):
    part(c, poly_mask(pts), base, **kw)


def mirror(pts):
    return [(-x, y) for x, y in pts[::-1]]


def up_arrow(c, cx, cy, h=84, w=58, col=GOLD_HI):
    """Chunky gold up-arrow, bottom-centre at (cx, cy)."""
    pts = [(0, -h), (w / 2, -h * 0.42), (w * 0.2, -h * 0.42), (w * 0.2, 0), (-w * 0.2, 0), (-w * 0.2, -h * 0.42), (-w / 2, -h * 0.42)]
    P(c, T(pts, cx, cy), col, hi=1.3, lo=0.7)


def rivets(c, pts, r=4.2, col=GOLD):
    for x, y in pts:
        part(c, disc(x, y, r), col, outline=1.4, hi=1.4)


def sword_pts():
    return [(-15, 6), (15, 6), (11, -128), (0, -150), (-11, -128)]


def melee(c):
    # sword on the diagonal, pommel low-left; gold up-arrow in the lower right
    ang, ox, oy = 38, 104, 170
    part(c, rmask(T(line((0, 44), (0, 10)), ox, oy, ang), 15), WOOD, cyl=True)
    part(c, poly_mask(T(sword_pts(), ox, oy, ang)), STEEL, hi=1.45, lo=0.55)
    c.alpha_composite(solid((100, 110, 124), rmask(T(line((0, 2), (0, -126)), ox, oy, ang), 3.5), 0.8))
    part(c, rmask(T(line((-36, 6), (36, 6)), ox, oy, ang), 13), GOLD, hi=1.4)
    part(c, disc(*T([(0, 52)], ox, oy, ang)[0], 11), GOLD, hi=1.4)
    up_arrow(c, 206, 238, 92, 60)


def barbed(c):
    # big barbed broadhead, point up, tilted; red-fletched shaft
    ang, ox, oy = 24, 118, 150
    shaft = T(line((0, -10), (0, 150)), ox, oy, ang)
    part(c, rmask(shaft, 13), WOOD, cyl=True)
    for sgn in (-1, 1):
        fl = [(0, 90), (sgn * 30, 76), (sgn * 30, 144), (0, 150)]
        P(c, T(fl, ox, oy, ang), RED, outline=1.8, hi=1.2)
    right = [(0, -128), (30, -70), (58, -2), (66, 40), (14, 0)]
    head = right + [(0, 6)] + mirror(right)
    P(c, T(head, ox, oy, ang), STEEL, hi=1.5, lo=0.5)
    c.alpha_composite(solid((96, 106, 120), rmask(T(line((0, -112), (0, -4)), ox, oy, ang), 3.5), 0.8))
    P(c, T([(-10, 30), (10, 30), (10, 50), (-10, 50)], ox, oy, ang), GOLD, outline=1.6, hi=1.4)


def longbow(c):
    # bow on the left, arrow loosed over a dashed flight arc onto a target
    # target first (behind everything)
    tx, ty = 206, 202
    for r, col in ((36, RED), (26, (236, 228, 208)), (16, RED), (7, (236, 228, 208))):
        part(c, disc(tx, ty, r), col, outline=2 if r == 36 else 0, hi=1.15, lo=0.8, edge=0.2, ao=0.2)
    # dashed arc
    arc = bez((84, 120), (140, -34), (210, 160), n=120)
    for i in range(0, 108, 16):
        seg = arc[i:i + 10]
        if len(seg) > 2:
            part(c, rmask(seg, 15), GOLD_HI, outline=1.8, hi=1.2)
    # arrowhead landing on the target (pointing down-right)
    head = T([(0, -4), (13, -28), (0, -22 + 10), (-13, -28)], 0, 0)
    ex, ey = arc[-1]
    dx, dy = arc[-1][0] - arc[-4][0], arc[-1][1] - arc[-4][1]
    ang = math.degrees(math.atan2(dy, dx)) + 90
    tip = [(0, 12), (16, -22), (0, -12), (-16, -22)]
    P(c, T(tip, ex, ey, ang), STEEL_HI, outline=2, hi=1.4)
    # bow
    limb = bez((70, 34), (-6, 128), (70, 226), n=40)
    part(c, rmask(limb, 22) if False else rmask(limb, taper(10, 10)), WOOD, outline=2.6, cyl=True)
    part(c, rmask(limb, bulge(12, 20)), WOOD_HI, outline=2.6, cyl=True, hi=1.3)
    c.alpha_composite(solid((240, 232, 214), rmask(line((70, 34), (92, 130), 2) + line((92, 130), (70, 226), 2), 4), 0.95))
    # nocked arrow short shaft + head over the string
    part(c, rmask(line((92, 130), (148, 96)), 9), WOOD_HI, outline=1.8, cyl=True)
    P(c, T([(0, -22), (11, 4), (0, -2), (-11, 4)], 152, 93, 60), STEEL_HI, outline=1.8, hi=1.4)


def mail(c):
    pts = [(98, 30), (158, 30), (214, 54), (240, 112), (204, 128), (192, 104), (192, 222), (64, 222),
           (64, 104), (52, 128), (16, 112), (42, 54)]
    m = poly_mask(pts)
    m = cut(m, I.ell_mask((100, 18, 156, 56)))
    part(c, m, (150, 160, 174), hi=1.4, lo=0.55)
    # ring texture
    rings = blank()
    d = ImageDraw.Draw(rings)
    k = I.k
    for r in range(11):
        for q in range(14):
            x = 24 + q * 16 + (8 if r % 2 else 0)
            y = 38 + r * 17
            d.ellipse([k(x - 6), k(y - 6), k(x + 6), k(y + 6)], outline=255, width=k(2))
    c.alpha_composite(solid((52, 62, 78), I.ImageChops.multiply(rings, m), 0.55))
    # hem + sleeve cuffs in gold, short belt-line shade
    part(c, rrect_mask((64, 208, 192, 224), 6), GOLD, outline=1.6, hi=1.4)
    part(c, poly_mask([(240, 112), (204, 128), (212, 142), (246, 124)]), GOLD, outline=1.6, hi=1.3)
    part(c, poly_mask([(16, 112), (52, 128), (44, 142), (10, 124)]), GOLD, outline=1.6, hi=1.3)
    # neck opening dark
    c.alpha_composite(solid(DARK, I.ell_mask((106, 24, 150, 52)), 0.85))
    up_arrow(c, 214, 244, 78, 52, GOLD_HI)


def plate(c):
    for cx in (58, 198):
        part(c, disc(cx, 74, 40), (176, 186, 200), hi=1.5, lo=0.55)
        part(c, disc(cx, 74, 24), (150, 160, 176), outline=1.4, hi=1.5, lo=0.6)
    body = [(74, 40), (182, 40), (200, 110), (178, 224), (78, 224), (56, 110)]
    m = soften(poly_mask(body), 3)
    m = cut(m, I.ell_mask((104, 22, 152, 62)))
    part(c, m, (190, 200, 214), hi=1.5, lo=0.55)
    # gold trim and centre ridge
    part(c, rmask(body + [body[0]], 9), GOLD, outline=0, hi=1.3) if False else None
    c.alpha_composite(solid(GOLD, I.cut(I.dilate(m, 1), I.erode(m, 9)), 0.95))
    c.alpha_composite(solid((250, 252, 255), rmask(line((128, 62), (128, 214)), 7), 0.7))
    c.alpha_composite(solid((92, 100, 118), rmask(line((133, 62), (133, 214)), 5), 0.45))
    c.alpha_composite(solid((92, 100, 118), rmask(bez((82, 150), (128, 178), (174, 150)), 5), 0.7))
    rivets(c, [(88, 84), (168, 84), (92, 190), (164, 190)])
    c.alpha_composite(solid(DARK, I.ell_mask((110, 22, 146, 54)), 0.85))


def giants(c):
    # gold rite burst behind
    burst = I.star(128, 132, 84, 124, 10)
    c.alpha_composite(solid((120, 84, 34), I.dilate(burst, 3)))
    c.alpha_composite(I.shade(burst, GOLD, lo=0.8, hi=1.2, edge=0.3, ao=0.2))
    # legs, torso, left arm (hanging), right arm raised with the fist up, head
    part(c, rrect_mask((84, 176, 124, 238), 8), (96, 70, 52))
    part(c, rrect_mask((132, 176, 172, 238), 8), (96, 70, 52))
    part(c, rrect_mask((62, 90, 194, 190), 14), SKIN, hi=1.3, lo=0.6)
    part(c, rrect_mask((62, 160, 194, 190), 6), (100, 66, 42), hi=1.3)  # belt / loincloth band
    part(c, rrect_mask((22, 92, 66, 204), 12), SKIN, hi=1.3, lo=0.6)
    part(c, rrect_mask((14, 188, 72, 236), 12), (214, 166, 120), hi=1.35, lo=0.65)  # left fist
    part(c, rmask(line((176, 108), (216, 52)), 40), SKIN, hi=1.3, lo=0.6)
    part(c, rrect_mask((190, 6, 250, 62), 12), (214, 166, 120), hi=1.35, lo=0.65)  # raised fist
    c.alpha_composite(solid((120, 80, 52), rmask(line((198, 40), (242, 40)), 3), 0.8))
    part(c, rrect_mask((96, 28, 160, 96), 12), SKIN, hi=1.35, lo=0.6)
    # brow, eyes, jaw
    c.alpha_composite(solid(DARK, rrect_mask((106, 52, 150, 58), 2), 0.9))
    c.alpha_composite(solid((252, 238, 200), rrect_mask((112, 60, 124, 68), 2)))
    c.alpha_composite(solid((252, 238, 200), rrect_mask((132, 60, 144, 68), 2)))
    c.alpha_composite(solid(DARK, rrect_mask((112, 78, 144, 84), 2), 0.8))


def stakes(c):
    def stake(ang, ox, oy, col):
        body = [(-17, -118), (17, -118), (17, 0), (-17, 0)]
        P(c, T(body, ox, oy, ang), col, outline=2.4, cyl=True)
        tip = [(-17, -118), (17, -118), (0, -176)]
        P(c, T(tip, ox, oy, ang), STEEL, outline=2.4, hi=1.5, lo=0.55)
        band = [(-18, -128), (18, -128), (18, -114), (-18, -114)]
        P(c, T(band, ox, oy, ang), GOLD, outline=1.6, hi=1.4)
    stake(-30, 128, 232, WOOD)
    stake(30, 128, 232, WOOD_HI)
    stake(0, 128, 238, WOOD)
    # crossbar tie
    part(c, rmask(line((70, 188), (186, 188)), 16), WOOD_LO, outline=2.2, cyl=True)
    rivets(c, [(84, 188), (172, 188)])


def post(c):
    # braces first (behind), post on top
    for s in (-1, 1):
        part(c, rmask(line((128 + s * 20, 150), (128 + s * 84, 218)), 20), WOOD_HI, outline=2.4, cyl=True)
    part(c, rrect_mask((40, 208, 216, 238), 8), STONE, hi=1.4, lo=0.6)
    P(c, [(80, 56), (176, 56), (176, 218), (80, 218)], WOOD, outline=2.6, cyl=True)
    P(c, [(80, 56), (176, 56), (128, 10)], WOOD_HI, outline=2.6, hi=1.3)
    for y in (82, 150):
        part(c, rrect_mask((76, y, 180, y + 22), 4), IRON, outline=2, hi=1.5)
        rivets(c, [(92, y + 11), (164, y + 11)], 3.8, STEEL_HI)
    part(c, rrect_mask((84, 112, 172, 120), 2), WOOD_LO, outline=0, hi=1.0, lo=0.9)


def wall(c):
    xs = [(14, 62, 64), (66, 114, 52), (118, 166, 68), (170, 218, 56), (222, 244, 76)]
    # five pointed logs, then two iron straps across
    for i, (x0, x1, top) in enumerate([(12, 62, 66), (62, 112, 48), (112, 162, 58), (162, 212, 44), (200, 244, 68)]):
        base = WOOD_HI if i % 2 else WOOD
        P(c, [(x0, 226), (x1, 226), (x1, top + 28), ((x0 + x1) / 2, top), (x0, top + 28)], base, outline=2.4, cyl=True)
    for y in (116, 178):
        part(c, rrect_mask((8, y, 248, y + 22), 5), IRON, outline=2.2, hi=1.5)
        rivets(c, [(x, y + 11) for x in (38, 88, 138, 188, 228)], 3.6, STEEL_HI)


def tower(c):
    for s in (-1, 1):
        part(c, rmask(line((128 + s * 36, 130), (128 + s * 76, 232)), 24), WOOD, outline=2.4, cyl=True)
    for a, b in (((70, 224), (186, 150)), ((186, 224), (70, 150))):
        part(c, rmask(line(a, b), 14), WOOD_LO, outline=2, cyl=True)
    part(c, rrect_mask((60, 118, 196, 140), 4), WOOD_LO, outline=2.2)  # platform beam
    P(c, [(66, 52), (190, 52), (190, 122), (66, 122)], WOOD_HI, outline=2.6, cyl=False, hi=1.25)
    part(c, rrect_mask((112, 74, 144, 108), 3), DARK, outline=1.6, hi=1.0, lo=1.0)  # window
    for x in (84, 172):
        c.alpha_composite(solid(WOOD_LO, rmask(line((x, 56), (x, 120)), 5), 0.8))
    P(c, [(42, 56), (214, 56), (128, 6)], RED, outline=2.6, hi=1.35, lo=0.55)
    part(c, rrect_mask((40, 52, 216, 66), 5), RED_HI, outline=2.2, hi=1.2)


def outpost(c):
    # stone footing, timber hut, red roof, crystal
    part(c, rrect_mask((22, 196, 234, 238), 9), STONE, hi=1.4, lo=0.6)
    for x in (66, 112, 160, 206):
        c.alpha_composite(solid((86, 88, 90), rmask(line((x, 200), (x, 234)), 3), 0.55))
    P(c, [(44, 100), (172, 100), (172, 198), (44, 198)], WOOD_HI, outline=2.6, hi=1.25)
    for x in (70, 98, 126, 150):
        c.alpha_composite(solid(WOOD_LO, rmask(line((x, 104), (x, 196)), 4), 0.55))
    P(c, [(26, 106), (108, 30), (190, 106)], RED, outline=2.6, hi=1.35, lo=0.55)
    part(c, rrect_mask((76, 136, 126, 198), 14), DARK, outline=1.8, hi=1.0, lo=1.0)
    # crystal
    cr = [(206, 112), (232, 150), (220, 214), (194, 214), (182, 150)]
    P(c, cr, (86, 196, 214), outline=2.4, hi=1.5, lo=0.6)
    c.alpha_composite(solid((226, 248, 255), rmask(line((202, 138), (198, 190)), 5), 0.7))


def walltier(c):
    # three tiers: timber, iron-bound, stone; climbing left to right
    # timber logs (short)
    for i, x in enumerate((14, 36, 58)):
        P(c, [(x, 226), (x + 22, 226), (x + 22, 150), (x + 11, 138), (x, 150)], WOOD_HI if i % 2 else WOOD, outline=2, cyl=True)
    # iron plates (middle)
    part(c, rrect_mask((84, 100, 156, 226), 5), IRON, outline=2.4, hi=1.5, lo=0.6)
    for y in (140, 184):
        c.alpha_composite(solid((40, 46, 58), rmask(line((86, y), (154, y)), 4), 0.8))
    rivets(c, [(98, 116), (142, 116), (98, 160), (142, 160), (98, 204), (142, 204)], 3.8, STEEL_HI)
    # stone blocks (tall)
    part(c, rrect_mask((176, 44, 246, 226), 4), STONE, outline=2.4, hi=1.4, lo=0.6)
    for y in (80, 116, 152, 188):
        c.alpha_composite(solid((78, 80, 82), rmask(line((178, y), (244, y)), 3.5), 0.75))
    for y, x in ((62, 214), (98, 196), (134, 220), (170, 200), (206, 214)):
        c.alpha_composite(solid((78, 80, 82), rmask(line((x, y - 18), (x, y + 18)), 3.5), 0.7))
    # up arrow over the short timber tier
    up_arrow(c, 40, 118, 80, 56)


ICONS = {
    "MeleeDamage": melee, "ArcherDamage": barbed, "ArcherRange": longbow, "UnitHp": mail, "Armor": plate,
    "GiantsRite": giants, "StakesHp": stakes, "PostHp": post, "WallHp": wall, "TowerHp": tower,
    "OutpostHp": outpost, "WallTier": walltier,
}


def main():
    imgs = {}
    for key, fn in ICONS.items():
        c = new()
        fn(c)
        imgs[key] = finish(c, "upgrade_" + key)
    sheet(imgs)


def sheet(imgs):
    """Contact sheet on the slate the HUD uses: two rows of six, each at 128 / 64 / 40 px."""
    per = 6
    W, H = 16 + per * 140, 2 * 250 + 16
    sh = Image.new("RGBA", (W, H), (30, 36, 54, 255))
    for i, im in enumerate(imgs.values()):
        x, y0 = 16 + (i % per) * 140, 16 + (i // per) * 250
        for size, y in ((128, 0), (64, 134), (40, 204)):
            sh.alpha_composite(im.resize((size, size), Image.LANCZOS), (x + (128 - size) // 2, y0 + y))
    sh.save(os.path.join(OUT, "_upgrade_sheet.png"))


if __name__ == "__main__":
    main()
