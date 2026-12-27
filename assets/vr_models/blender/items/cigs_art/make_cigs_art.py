"""Printed artwork of the cigarette pack (items.py cigs()): one 2048 x 1408 atlas with the four
sides, the foil top and the cork filter paper. Plain Python + Pillow (not Blender); the result,
cigs_print.png, is kept in git next to this script, so the model build needs neither.

Run: python make_cigs_art.py <fonts dir> [out.png]
Fonts (SIL Open Font License, from Google Fonts): Cinzel, Oswald, Inter (variable files).

Atlas layout (12 pixels per mm, origin top left; items.py CIGS_RECTS repeats it):
  FRONT  55 x 88 mm  (0, 0) - (660, 1056)        BACK   (660, 0) - (1320, 1056)
  LEFT   22 x 88 mm  (1320, 0) - (1584, 1056)    RIGHT  (1584, 0) - (1848, 1056)
  TOP    55 x 22 mm  (0, 1080) - (660, 1344)     FILTER (700, 1080) - (1000, 1380)
"Lone Fox" is an invented brand; nothing here copies a real pack or the game's artwork.
"""
import os
import random
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

FONTS_DIR = sys.argv[1]
OUT = sys.argv[2] if len(sys.argv) > 2 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "cigs_print.png")
FRONT, BACK = (0, 0), (660, 0)
LEFT, RIGHT = (1320, 0), (1584, 0)
TOP, FILTER = (0, 1080), (700, 1080)
W, D, H = 660, 264, 1056
BAND = (250, 560)                 # the red band runs round the whole pack

PAPER, RED, DARK_RED = (232, 228, 214), (158, 24, 24), (112, 14, 16)
GOLD, INK, STAMP = (190, 150, 74), (34, 30, 30), (70, 98, 122)
rnd = random.Random(7)


def font(name, size, weight):
    f = ImageFont.truetype(os.path.join(FONTS_DIR, name + ".ttf"), size)
    axes = f.get_variation_axes()
    f.set_variation_by_axes([weight if b"eight" in (a["name"] if isinstance(a["name"], bytes) else a["name"].encode()) else a["default"] for a in axes])
    return f


def centred(d, x, y, text, f, fill, spacing=0):
    """Text centred on x, its middle at y, with letter spacing."""
    widths = [d.textlength(c, font=f) for c in text]
    x -= (sum(widths) + spacing * (len(text) - 1)) / 2
    for c, w in zip(text, widths):
        d.text((x, y), c, font=f, fill=fill, anchor="lm")
        x += w + spacing


def fox(d, cx, cy, s, light, dark):
    """Fox head seen from the front, in flat facets."""
    def poly(points, fill):
        d.polygon([(cx + x * s, cy + y * s) for x, y in points], fill=fill)
    for m in (-1, 1):
        poly([(0, -.30), (m * .42, -.42), (m * .78, -1.0), (m * .86, -.12), (m * .60, .28), (0, .98)], light)
        poly([(m * .50, -.40), (m * .74, -.82), (m * .76, -.20)], dark)       # ear
        poly([(m * .86, -.12), (m * .60, .28), (m * .10, .80), (m * .26, .24)], dark)   # cheek
        poly([(m * .18, .10), (m * .50, -.10), (m * .42, .10)], INK)           # eye
    poly([(-.11, .76), (.11, .76), (0, .98)], INK)


def side(w):
    """Blank side: paper with the red band and its gold rules."""
    img = Image.new("RGB", (w, H), PAPER)
    d = ImageDraw.Draw(img)
    for y in range(*BAND):
        t = (y - BAND[0]) / (BAND[1] - BAND[0])
        d.line([(0, y), (w, y)], fill=tuple(int(a + (b - a) * t * 0.6) for a, b in zip(RED, DARK_RED)))
    for y in (BAND[0] - 16, BAND[1] + 10):
        d.rectangle([0, y, w, y + 5], fill=GOLD)
    for y in (BAND[0] + 12, BAND[1] - 15):
        d.rectangle([0, y, w, y + 2], fill=GOLD)
    return img, d


def main_side(back):
    img, d = side(W)
    fox(d, W / 2, 150, 66, GOLD, (140, 100, 44))
    centred(d, W / 2, 372, "LONE FOX", font("Cinzel", 92, 800), (240, 234, 218), 4)
    centred(d, W / 2, 490, "FILTER CIGARETTES", font("Oswald", 40, 400), (226, 190, 118), 9)
    small = font("Inter", 23, 500)
    if back:
        lines = ["A blend of sun-cured and burley tobaccos,", "rolled for long nights and cold weather.", "", "Keep dry. Keep quiet."]
        for i, line in enumerate(lines):
            centred(d, W / 2, 625 + i * 34, line, small, INK)
    else:
        centred(d, W / 2, 640, "FULL FLAVOR", font("Oswald", 50, 600), RED, 10)
        centred(d, W / 2, 708, "20 CLASS A CIGARETTES", font("Oswald", 32, 400), INK, 6)
    d.rectangle([40, 850, W - 40, 1000], outline=INK, width=4)
    bold = font("Inter", 29, 700)
    for i, line in enumerate(("WARNING: SMOKING IS", "HAZARDOUS TO YOUR HEALTH.", "IT WILL DRAIN YOUR LIFE.")):
        centred(d, W / 2, 886 + i * 39, line, bold, INK)
    d.rectangle([W / 2 - 80, 0, W / 2 + 80, 44], fill=STAMP)          # end of the tax stamp
    for y in range(6, 42, 7):
        d.line([(W / 2 - 74, y), (W / 2 + 74, y)], fill=(150, 170, 184), width=2)
    return img


def left_side():
    img, d = side(D)
    centred(d, D / 2, 405, "LF", font("Cinzel", 104, 800), (226, 190, 118), 2)
    f = font("Oswald", 30, 400)
    for i, line in enumerate(("TAR 12 mg", "NICOTINE 1.0 mg", "CO 13 mg")):
        centred(d, D / 2, 660 + i * 46, line, f, INK, 1)
    return img


def right_side():
    img, d = side(D)
    strip = Image.new("L", (300, 70), 0)
    centred(ImageDraw.Draw(strip), 150, 35, "LONE FOX", font("Cinzel", 42, 800), 255, 2)
    strip = strip.rotate(90, expand=True)
    img.paste((240, 234, 218), (D // 2 - 35, 255), strip)
    x = 42
    while x < D - 44:
        bar = rnd.choice((2, 2, 4, 6))
        d.rectangle([x, 660, x + bar - 1, 900], fill=INK)
        x += bar + rnd.choice((3, 3, 5))
    centred(d, D / 2, 924, "0 14015 140852", font("Inter", 22, 500), INK)
    return img


def top():
    """Folded foil with the tax stamp across it (the torn opening is real geometry)."""
    g = np.random.default_rng(3)
    noise = Image.fromarray((g.random((22, 55)) * 255).astype("uint8")).resize((W, D), Image.BICUBIC)
    fine = Image.fromarray((g.random((88, 220)) * 255).astype("uint8")).resize((W, D), Image.BICUBIC)
    v = 168 + (np.asarray(noise, "float32") - 128) * 0.10 + (np.asarray(fine, "float32") - 128) * 0.06
    img = Image.fromarray(np.clip(np.stack([v, v, v * 1.02], -1), 0, 255).astype("uint8"))
    d = ImageDraw.Draw(img)
    for a, b in (((0, 0), (D // 2, D // 2)), ((0, D), (D // 2, D // 2)), ((W, 0), (W - D // 2, D // 2)), ((W, D), (W - D // 2, D // 2)), ((D // 2, D // 2), (W - D // 2, D // 2))):
        d.line([a, b], fill=(112, 114, 118), width=4)
        d.line([(a[0], a[1] + 4), (b[0], b[1] + 4)], fill=(214, 216, 220), width=2)
    x0, x1 = W // 2 - 80, W // 2 + 80
    d.rectangle([x0, 0, x1, D], fill=STAMP)
    for y in range(6, D, 7):
        d.line([(x0 + 6, y), (x1 - 6, y)], fill=(150, 170, 184), width=2)
    return img


def filter_paper():
    img = Image.new("RGB", (300, 300), (196, 138, 72))
    d = ImageDraw.Draw(img)
    for _ in range(900):
        x, y, r = rnd.randrange(300), rnd.randrange(300), rnd.choice((1, 1, 2, 3))
        d.ellipse([x, y, x + r * 2, y + r], fill=rnd.choice(((214, 164, 100), (170, 112, 54), (224, 178, 118))))
    d.rectangle([0, 262, 300, 300], fill=PAPER)          # cigarette paper below the filter
    d.rectangle([0, 246, 300, 251], fill=GOLD)
    return img


def wear(img, seed):
    """Paper grain, softly rubbed edges and a few creases."""
    g = np.random.default_rng(seed)
    w, h = img.size
    px = np.asarray(img, "float32")
    px += g.normal(0, 2.6, (h, w, 1))
    cloud = Image.fromarray((g.random((h // 60 + 2, w // 60 + 2)) * 255).astype("uint8")).resize((w, h), Image.BICUBIC)
    px *= 1 + (np.asarray(cloud, "float32")[..., None] / 255 - 0.5) * 0.07
    y, x = np.mgrid[0:h, 0:w]
    edge = np.minimum(np.minimum(x, w - 1 - x), np.minimum(y, h - 1 - y)).astype("float32")
    rub = np.clip(1 - edge / 9, 0, 1) * (np.asarray(cloud, "float32") / 255)
    px += (np.array([222, 216, 202]) - px) * (rub * 0.75)[..., None]
    out = Image.fromarray(np.clip(px, 0, 255).astype("uint8"))
    crease = Image.new("L", (w, h), 128)
    d = ImageDraw.Draw(crease)
    r = random.Random(seed)
    for _ in range(2):
        x0, y0 = r.randrange(w), r.randrange(h)
        x1, y1 = x0 + r.randrange(-w // 3, w // 3), y0 + r.randrange(-170, 170)
        d.line([(x0, y0), (x1, y1)], fill=165, width=2)
        d.line([(x0, y0 + 3), (x1, y1 + 3)], fill=98, width=2)
    c = (np.asarray(crease.filter(ImageFilter.GaussianBlur(1.2)), "float32") - 128)[..., None]
    return Image.fromarray(np.clip(np.asarray(out, "float32") + c * 0.6, 0, 255).astype("uint8"))


atlas = Image.new("RGB", (2048, 1408), PAPER)
for seed, (at, img) in enumerate(((FRONT, main_side(False)), (BACK, main_side(True)), (LEFT, left_side()), (RIGHT, right_side()))):
    atlas.paste(wear(img, seed + 1), at)
atlas.paste(top(), TOP)
atlas.paste(filter_paper(), FILTER)
atlas.save(OUT)
print("wrote", OUT)
