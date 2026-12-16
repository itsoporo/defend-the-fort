# Beam textures for Render/Overlays: a dash (dashed rings) and a chevron (order path lines).
# White core + dark rim, so Beam.Color tints the core and the rim keeps it readable on any ground.
# Roblox maps the image's Y axis along the Beam (top = toward Attachment1) and X across it, so both
# are drawn along X and turned 90 degrees on save. Run: python tools/overlays/textures.py
from pathlib import Path
from PIL import Image, ImageDraw

OUT = Path(__file__).resolve().parents[2] / "assets" / "overlays"
S = 4  # supersampling for smooth edges


def save(img: Image.Image, name: str, size):
    img.resize(size, Image.LANCZOS).rotate(90, expand=True).save(OUT / name)


def dash():
    w, h = 256 * S, 64 * S
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    # one dash over 55 % of the period, rounded ends, centred in the period
    x0, x1, y0, y1 = int(w * 0.225), int(w * 0.775), int(h * 0.12), int(h * 0.88)
    r = (y1 - y0) // 2
    d.rounded_rectangle((x0, y0, x1, y1), radius=r, fill=(20, 20, 24, 130))
    e = int(h * 0.07)
    d.rounded_rectangle((x0 + e, y0 + e, x1 - e, y1 - e), radius=r - e, fill=(255, 255, 255, 255))
    save(img, "dash.png", (256, 64))


def chevron():
    w, h = 128 * S, 128 * S
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    pts = [(int(w * 0.30), int(h * 0.14)), (int(w * 0.70), int(h * 0.50)), (int(w * 0.30), int(h * 0.86))]
    d.line(pts, fill=(20, 20, 24, 130), width=int(w * 0.24), joint="curve")
    for p in (pts[0], pts[2]):
        rr = int(w * 0.12)
        d.ellipse((p[0] - rr, p[1] - rr, p[0] + rr, p[1] + rr), fill=(20, 20, 24, 130))
    d.line(pts, fill=(255, 255, 255, 255), width=int(w * 0.18), joint="curve")
    for p in (pts[0], pts[2]):
        rr = int(w * 0.09)
        d.ellipse((p[0] - rr, p[1] - rr, p[0] + rr, p[1] + rr), fill=(255, 255, 255, 255))
    save(img, "chevron.png", (128, 128))


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    dash()
    chevron()
    print("wrote", OUT)
