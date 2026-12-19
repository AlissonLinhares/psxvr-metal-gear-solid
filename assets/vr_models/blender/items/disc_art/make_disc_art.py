"""Printed artwork of the optical disc (items.py disc()): one 2048 x 2048 atlas with the front
insert, the disc label, the back inlay (with both spines) and the hand-written note taped on the
case. Plain Python + Pillow (not Blender); the result, disc_print.png, is kept in git next to
this script, so the model build does not need Pillow or the fonts.

Run: python make_disc_art.py <fonts dir> [out.png]
Fonts (all SIL Open Font License, from Google Fonts): Inter (Regular, Bold, Black),
Oswald Bold, IBM Plex Mono (Regular, SemiBold), Special Elite, Stardos Stencil Bold, Caveat,
Permanent Marker. File names as in FONTS below.

Atlas layout (pixels, origin top left; items.py maps the UVs from these rectangles):
  COVER  front insert, 120 x 120 mm         (0, 0) - (1024, 1024)
  LABEL  disc label, 120 mm disc            (1024, 0) - (2048, 1024)
  BACK   back inlay, 151 x 118 mm, spines   (0, 1024) - (1280, 2024)
  NOTE   torn paper note, 72 x 48 mm        (1280, 1024) - (2048, 1536)
  TAPE   masking tape strip                 (1280, 1560) - (2048, 1688)
The contents are made up for the game's story (Metal Gear REX test data, Shadow Moses, Meryl's
Codec frequency 140.15); no logos or artwork from the game.
"""
import math
import os
import random
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

FONTS_DIR = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), "fonts")
OUT = sys.argv[2] if len(sys.argv) > 2 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "disc_print.png")

FONTS = {
    "sans": "Inter-Regular.ttf", "sans_bold": "Inter-Bold.ttf", "sans_black": "Inter-Black.ttf",
    "cond": "Oswald-Bold.ttf", "mono": "IBMPlexMono-Regular.ttf", "mono_bold": "IBMPlexMono-SemiBold.ttf",
    "type": "SpecialElite.ttf", "stencil": "StardosStencil-Bold.ttf", "hand": "Caveat.ttf",
    "marker": "PermanentMarker.ttf",
}

COVER = (0, 0, 1024, 1024)
LABEL = (1024, 0, 2048, 1024)
BACK = (0, 1024, 1280, 2024)
NOTE = (1280, 1024, 2048, 1536)
TAPE = (1280, 1560, 2048, 1688)

INK = (24, 24, 26)
GREY = (92, 94, 96)
RED = (168, 30, 28)
OLIVE = (74, 82, 56)
PAPER = (236, 233, 222)
BLUE_INK = (28, 46, 120)

rnd = random.Random(140)


def font(kind, size):
    return ImageFont.truetype(os.path.join(FONTS_DIR, FONTS[kind]), size)


def paper(w, h, base, grain=5, seed=0):
    """Paper colour with a fine grain and faint fibres."""
    g = np.random.default_rng(seed)
    noise = g.normal(0, grain, (h, w, 1))
    blotch = np.array(Image.fromarray(g.normal(128, 40, (h // 16 + 1, w // 16 + 1)).clip(0, 255).astype(np.uint8)).resize((w, h), Image.BICUBIC), dtype=np.float32)[..., None]
    arr = np.array(base, dtype=np.float32)[None, None, :] + noise + (blotch - 128) * 0.035
    return Image.fromarray(arr.clip(0, 255).astype(np.uint8), "RGB")


def text(d, xy, s, f, fill=INK, anchor="la", spacing=0):
    if spacing:
        x, y = xy
        for ch in s:
            d.text((x, y), ch, font=f, fill=fill, anchor=anchor)
            x += f.getlength(ch) + spacing
        return x
    d.text(xy, s, font=f, fill=fill, anchor=anchor)
    return xy[0] + f.getlength(s)


def barcode(d, x, y, w, h, seed):
    r = random.Random(seed)
    cx = x
    while cx < x + w - 4:
        bw = r.choice((2, 2, 3, 4, 6))
        if r.random() < 0.6:
            d.rectangle((cx, y, cx + bw - 1, y + h), fill=INK)
        cx += bw + r.choice((2, 3, 4))


def trefoil(d, cx, cy, r, fill):
    """Radiation symbol: three 60-degree blades around a disc."""
    d.ellipse((cx - r * 0.18, cy - r * 0.18, cx + r * 0.18, cy + r * 0.18), fill=fill)
    for k in range(3):
        a0 = 90 + 120 * k - 30
        d.pieslice((cx - r, cy - r, cx + r, cy + r), a0, a0 + 60, fill=fill)
    d.ellipse((cx - r * 0.28, cy - r * 0.28, cx + r * 0.28, cy + r * 0.28), fill=None)


def stamp(img, s, centre, size, angle, color, box=True):
    """Rubber stamp: boxed letters, rotated, with worn ink."""
    f = font("stencil", size)
    tw = int(f.getlength(s)) + size
    th = int(size * 1.5)
    layer = Image.new("L", (tw + 20, th + 20), 0)
    d = ImageDraw.Draw(layer)
    d.text(((tw + 20) / 2, (th + 20) / 2), s, font=f, fill=255, anchor="mm")
    if box:
        d.rectangle((6, 6, tw + 13, th + 13), outline=255, width=max(4, size // 10))
    wear = np.array(Image.fromarray((np.random.default_rng(7).random((layer.height // 3 + 1, layer.width // 3 + 1)) * 255).astype(np.uint8)).resize(layer.size, Image.BILINEAR), dtype=np.float32)
    a = np.array(layer, dtype=np.float32) * np.clip((wear - 40) / 120, 0.15, 0.92)
    layer = Image.fromarray(a.clip(0, 255).astype(np.uint8)).rotate(angle, resample=Image.BICUBIC, expand=True)
    ink = Image.new("RGB", layer.size, color)
    img.paste(ink, (int(centre[0] - layer.width / 2), int(centre[1] - layer.height / 2)), layer)


# ---------------------------------------------------------------- front insert (120 x 120 mm)
def cover():
    W = H = 1024
    img = paper(W, H, PAPER, seed=1)
    d = ImageDraw.Draw(img)
    m = 44
    # Black header band with the maker.
    d.rectangle((0, 0, W, 112), fill=INK)
    text(d, (m, 34), "ARMSTECH, INC.", font("sans_black", 34), PAPER, spacing=3)
    text(d, (m, 76), "ADVANCED WEAPONS RESEARCH DIVISION", font("sans", 17), (190, 190, 182), spacing=2)
    d.text((W - m, 40), "DARPA", font=font("sans_black", 30), fill=PAPER, anchor="ra")
    d.text((W - m, 78), "JOINT DEVELOPMENT PROGRAM", font=font("sans", 15), fill=(190, 190, 182), anchor="ra")
    d.rectangle((0, 112, W, 122), fill=RED)

    # Title block.
    text(d, (m, 158), "PROJECT", font("mono_bold", 26), GREY, spacing=8)
    d.text((m - 4, 186), "METAL GEAR", font=font("cond", 150), fill=INK)
    d.text((m - 2, 352), "REX", font=font("stencil", 230), fill=INK)
    # Spec column next to REX.
    x0 = 560
    d.line((x0 - 24, 380, x0 - 24, 560), fill=INK, width=3)
    lines = [("TYPE", "BIPEDAL ARMORED"), ("", "NUCLEAR LAUNCH PLATFORM"), ("ARMAMENT", "RAIL GUN / ATGM / 30MM"),
             ("STATUS", "PROTOTYPE - FINAL TEST")]
    y = 384
    for k, v in lines:
        if k:
            d.text((x0, y), k, font=font("mono_bold", 17), fill=GREY)
            y += 22
        d.text((x0, y), v, font=font("mono", 21), fill=INK)
        y += 34
    trefoil(d, W - m - 52, 610 - 40, 46, INK)

    # Rule + subtitle.
    d.rectangle((m, 610, W - m, 616), fill=INK)
    text(d, (m, 630), "PROTOTYPE TEST DATA  //  SIMULATION + LIVE FIRE LOGS", font("sans_bold", 25), INK, spacing=1)

    # Fill-in record form, values typed on a typewriter.
    top = 690
    rows = [("SITE", "SHADOW MOSES IS., FOX ARCHIPELAGO, AK"), ("CONTENTS", "RAIL GUN TRIALS / LAUNCH SEQ. / TELEMETRY"),
            ("REC. DATE", "2005 . 02 . 22"), ("MEDIA", "CD-R  650 MB  ISO 9660"), ("DISC", "01  OF  01")]
    rh = 46
    d.rectangle((m, top, W - m, top + rh * len(rows)), outline=INK, width=3)
    for i, (k, v) in enumerate(rows):
        y = top + i * rh
        if i:
            d.line((m, y, W - m, y), fill=INK, width=2)
        d.text((m + 14, y + rh / 2), k, font=font("mono_bold", 18), fill=GREY, anchor="lm")
        d.text((m + 196, y + rh / 2 + 2), v, font=font("type", 27), fill=(40, 38, 44), anchor="lm")
    d.line((m + 182, top, m + 182, top + rh * len(rows)), fill=INK, width=2)

    # Footer: serial, barcode, handling caveat.
    fy = top + rh * len(rows) + 22
    d.text((m, fy), "SERIAL  AT-REX-TD-0451", font=font("mono_bold", 20), fill=INK)
    d.text((m, fy + 30), "HANDLE VIA SPECIAL ACCESS CHANNELS ONLY", font=font("mono", 17), fill=GREY)
    barcode(d, W - m - 260, fy + 2, 260, 46, 451)

    stamp(img, "TOP SECRET", (812, 176), 40, 8, RED)
    # Hand-written initials of the custodian in the form margin.
    d.text((W - m - 18, top + rh * 4 + rh / 2), "H.E.", font=font("hand", 44), fill=BLUE_INK, anchor="rm")
    return img


# ---------------------------------------------------------------- disc label (120 mm disc)
def label():
    S = 1024
    img = Image.new("RGB", (S, S), (200, 202, 206))
    c = S / 2
    px_mm = S / 120.0
    # Printable white top, 118 mm to 42 mm.
    face = paper(S, S, (232, 232, 228), grain=3, seed=3)
    mask = Image.new("L", (S, S), 0)
    md = ImageDraw.Draw(mask)
    md.ellipse((c - 59 * px_mm, c - 59 * px_mm, c + 59 * px_mm, c + 59 * px_mm), fill=255)
    md.ellipse((c - 21 * px_mm, c - 21 * px_mm, c + 21 * px_mm, c + 21 * px_mm), fill=0)
    img.paste(face, (0, 0), mask)
    d = ImageDraw.Draw(img)
    # Black arc band with the maker, red accent ring.
    for r, w, col in ((57.2, 2.2, INK), (53.6, 0.7, RED), (22.4, 0.5, INK)):
        rr = r * px_mm
        d.ellipse((c - rr, c - rr, c + rr, c + rr), outline=col, width=int(w * px_mm))
    # Text along the top arc.
    def arc_text(s, radius, f, fill, start_deg, step=None):
        total = sum(f.getlength(ch) for ch in s)
        ang = start_deg - math.degrees(total / radius) / 2
        for ch in s:
            wch = f.getlength(ch)
            a = math.radians(ang + math.degrees(wch / 2 / radius))
            x, y = c + radius * math.sin(a), c - radius * math.cos(a)
            tile = Image.new("L", (int(f.size * 1.6), int(f.size * 1.6)), 0)
            ImageDraw.Draw(tile).text((tile.width / 2, tile.height / 2), ch, font=f, fill=255, anchor="mm")
            tile = tile.rotate(-math.degrees(a), resample=Image.BICUBIC)
            img.paste(Image.new("RGB", tile.size, fill), (int(x - tile.width / 2), int(y - tile.height / 2)), tile)
            ang += math.degrees(wch / radius)
    arc_text("ARMSTECH, INC.  -  ADVANCED WEAPONS RESEARCH DIVISION", 50.0 * px_mm, font("sans_bold", 26), INK, 0)
    arc_text("PROPERTY OF THE U.S. GOVERNMENT  -  DO NOT REMOVE FROM SITE", 50.0 * px_mm, font("mono", 20), GREY, 180)
    # Title left of the hub, data right of it.
    d.text((c - 25 * px_mm, c - 11 * px_mm), "METAL GEAR", font=font("cond", 40), fill=INK, anchor="rm")
    d.text((c - 25 * px_mm, c + 4 * px_mm), "REX", font=font("stencil", 96), fill=INK, anchor="rm")
    for i, s in enumerate(("TEST DATA", "AT-REX-TD-0451", "2005.02.22", "DISC 01/01")):
        d.text((c + 25 * px_mm, c - 13 * px_mm + i * 9 * px_mm), s, font=font("mono_bold", 30 if i == 0 else 25), fill=INK, anchor="lm")
    # Outside the printable area: silver (the model's disc rim) and the clear hub.
    out = Image.new("L", (S, S), 255)
    od = ImageDraw.Draw(out)
    od.ellipse((c - 59 * px_mm, c - 59 * px_mm, c + 59 * px_mm, c + 59 * px_mm), fill=0)
    od.ellipse((c - 21 * px_mm, c - 21 * px_mm, c + 21 * px_mm, c + 21 * px_mm), fill=255)
    od.ellipse((c - 17 * px_mm, c - 17 * px_mm, c + 17 * px_mm, c + 17 * px_mm), fill=0)
    img.paste(Image.new("RGB", (S, S), (196, 198, 204)), (0, 0), out)
    d.ellipse((c - 17 * px_mm, c - 17 * px_mm, c + 17 * px_mm, c + 17 * px_mm), fill=(214, 220, 222))
    d.ellipse((c - 17 * px_mm, c - 17 * px_mm, c + 17 * px_mm, c + 17 * px_mm), outline=(170, 176, 180), width=3)
    d.text((c, c + 11 * px_mm), "CD-R 74 650MB", font=font("mono", 15), fill=(150, 154, 158), anchor="mm")
    return img


# ---------------------------------------------------------------- back inlay (151 x 118 mm)
def back():
    W, H = 1280, 1000
    px = W / 151.0
    spine = int(6.5 * px)
    img = paper(W, H, PAPER, seed=5)
    d = ImageDraw.Draw(img)
    # Spines: black band with the title, read bottom-to-top on the left, top-to-bottom on the right.
    for x0, rot in ((0, 90), (W - spine, -90)):
        d.rectangle((x0, 0, x0 + spine, H), fill=INK)
        s = Image.new("RGB", (H, spine), INK)
        sd = ImageDraw.Draw(s)
        sd.text((40, spine / 2), "METAL GEAR REX", font=font("cond", 36), fill=PAPER, anchor="lm")
        sd.text((H / 2 + 60, spine / 2), "PROTOTYPE TEST DATA", font=font("mono_bold", 22), fill=(200, 200, 192), anchor="mm")
        sd.text((H - 40, spine / 2), "AT-REX-TD-0451", font=font("mono", 20), fill=(200, 200, 192), anchor="rm")
        sd.rectangle((0, spine - 6, H, spine), fill=RED)
        img.paste(s.rotate(rot, expand=True), (x0, 0))
    d.line((spine, 0, spine, H), fill=(150, 150, 140), width=2)
    d.line((W - spine, 0, W - spine, H), fill=(150, 150, 140), width=2)
    m = spine + 46
    d.text((m, 46), "DISC CONTENTS", font=font("sans_black", 34), fill=INK)
    d.text((W - m, 52), "AT-REX-TD-0451", font=font("mono_bold", 24), fill=GREY, anchor="ra")
    d.rectangle((m, 98, W - m, 103), fill=INK)
    files = [("01", "\\REX_SPEC", "airframe, armor, power plant", "112 MB"),
             ("02", "\\RAILGUN", "live fire trials, ranges 1-7", "164 MB"),
             ("03", "\\LAUNCH_SEQ", "stealth warhead launch sequence", "38 MB"),
             ("04", "\\TELEMETRY", "cockpit + sensor logs", "205 MB"),
             ("05", "\\AI_SIM", "pilot-free simulation runs", "71 MB"),
             ("06", "\\PAL_SYSTEM", "permissive action link codes", "2 MB"),
             ("07", "README.TXT", "custodian notes", "4 KB")]
    y = 130
    for n, path, desc, size in files:
        d.text((m, y), n, font=font("mono_bold", 26), fill=RED)
        d.text((m + 58, y), path, font=font("mono_bold", 26), fill=INK)
        d.text((m + 330, y + 3), desc, font=font("mono", 22), fill=GREY)
        d.text((W - m, y), size, font=font("mono", 24), fill=INK, anchor="ra")
        d.line((m, y + 46, W - m, y + 46), fill=(196, 194, 184), width=1)
        y += 58
    d.text((m, y + 18), "TOTAL  596 MB  -  FINAL SESSION CLOSED", font=font("mono_bold", 22), fill=INK)
    # Warning box, barcode, logo text.
    wy = y + 80
    d.rectangle((m, wy, W - m, wy + 150), outline=RED, width=4)
    trefoil(d, m + 74, wy + 75, 48, RED)
    lines = ["WARNING: THIS DISC CONTAINS CLASSIFIED INFORMATION",
             "AFFECTING THE NATIONAL DEFENSE OF THE UNITED STATES.",
             "UNAUTHORIZED DISCLOSURE SUBJECT TO CRIMINAL SANCTIONS."]
    for i, s in enumerate(lines):
        d.text((m + 150, wy + 34 + i * 34), s, font=font("mono_bold", 21), fill=RED)
    by = H - 130
    barcode(d, m, by, 300, 64, 1405)
    d.text((m, by + 72), "0 45 1 2005 0222 1", font=font("mono", 18), fill=INK)
    d.text((W - m, by + 10), "ARMSTECH, INC.", font=font("sans_black", 32), fill=INK, anchor="ra")
    d.text((W - m, by + 52), "SHADOW MOSES  -  FOX ARCHIPELAGO  -  ALASKA", font=font("sans", 18), fill=GREY, anchor="ra")
    return img


# ---------------------------------------------------------------- note (torn notepad paper)
def note():
    W, H = 768, 512
    img = paper(W, H, (240, 236, 214), grain=4, seed=9)
    d = ImageDraw.Draw(img)
    for k in range(5):            # ruled lines and a red margin line
        y = 96 + k * 86
        d.line((0, y, W, y), fill=(128, 158, 198), width=4)
    d.line((92, 0, 92, H), fill=(214, 120, 120), width=3)
    ink = Image.new("L", (W, H), 0)
    idr = ImageDraw.Draw(ink)
    idr.text((128, 42), "Meryl", font=font("hand", 120), fill=255)
    idr.line((132, 176, 420, 166), fill=255, width=7)            # underline
    idr.text((150, 200), "140.15", font=font("hand", 196), fill=255)
    idr.text((470, 70), "codec", font=font("hand", 72), fill=255)
    # Circle around the frequency, two loops a little off.
    for off in (0, 7):
        idr.arc((118 + off, 196 - off, 690 - off, 448 + off), 200, 520, fill=255, width=6)
    ink = ink.rotate(-3.5, resample=Image.BICUBIC, center=(W / 2, H / 2)).filter(ImageFilter.GaussianBlur(0.8))
    a = np.array(ink, dtype=np.float32) * (0.82 + 0.18 * np.random.default_rng(4).random((H, W)))
    img.paste(Image.new("RGB", (W, H), BLUE_INK), (0, 0), Image.fromarray(a.clip(0, 255).astype(np.uint8)))
    # Darker torn edge along the top (the model cuts the same jagged edge).
    d.rectangle((0, 0, W, 6), fill=(214, 208, 186))
    return img


def tape():
    W, H = 768, 128
    img = paper(W, H, (196, 174, 122), grain=7, seed=11)
    d = ImageDraw.Draw(img)
    for x in range(0, W, 9):
        d.line((x, 0, x + rnd.randint(-3, 3), H), fill=(186, 164, 114), width=1)
    return img


atlas = Image.new("RGB", (2048, 2048), (128, 128, 128))
for box, make in ((COVER, cover), (LABEL, label), (BACK, back), (NOTE, note), (TAPE, tape)):
    atlas.paste(make(), box[:2])
atlas.save(OUT)
print("wrote", OUT)
