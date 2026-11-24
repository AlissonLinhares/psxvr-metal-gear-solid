"""Inventory items, the radar tablet and the backpack: original low-poly models at real-world
size, made from real objects as reference (nothing copied from any game; boxes and labels
carry only generic markings). Shaped through several review rounds with the user.

Run: blender -b --factory-startup --python items.py -- <output dir> [names...] [--preview]
Writes vr_item_<name>.glb per item (ids as in vr_items.gd FILES), plus vr_item_tablet.glb
(radar tablet: marker "Screen" = centre of the display, "ScreenSize" = its corner) and
vr_item_backpack.glb.

Conventions as the weapons (see vr_model_kit.py): Blender +Y forward, +Z up; each model's
origin is where the hand holds it; moving parts are separate objects.
"""
import math
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import vr_model_kit as kit  # noqa: E402
import bmesh  # noqa: E402
import bpy  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

out_dir = kit.out_dir_from_args(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "build"))

def _box(name, lo, hi, color, bevel=0.0):
    return kit.box(name, lo, hi, color, bevel=bevel)

def _circuit(parts, x0, x1, z0, z1, y, seed, color="brass", pad_color="aluminium"):
    """Raised circuit traces and pads on a card face (plane y, between x0..x1, z0..z1)."""
    import random
    rnd = random.Random(seed)
    for i in range(14):
        z = z0 + (z1 - z0) * rnd.random()
        xa = x0 + (x1 - x0) * rnd.random() * 0.5
        xb = xa + (x1 - x0) * (0.2 + 0.4 * rnd.random())
        xb = min(xb, x1)
        parts.append(_box("Trace", (xa, y - 0.0001, z - 0.0003), (xb, y + 0.0001, z + 0.0003), color))
        zb = min(max(z + (rnd.random() - 0.5) * 0.02, z0), z1)
        parts.append(_box("Trace", (xb - 0.0003, y - 0.0001, min(z, zb)), (xb + 0.0003, y + 0.0001, max(z, zb)), color))
        parts.append(_box("Pad", (xb - 0.0012, y - 0.00015, zb - 0.0012), (xb + 0.0012, y + 0.00015, zb + 0.0012), pad_color))

def _mount(parts):
    """Helmet-mount assembly (no helmet): dovetail shoe, vertical adjust rail, flip arm."""
    parts.append(_box("Shoe", (-0.022, -0.020, 0.060), (0.022, 0.004, 0.072), "polymer", bevel=0.002))
    parts.append(_box("Rail", (-0.010, 0.000, 0.020), (0.010, 0.012, 0.068), "polymer", bevel=0.002))
    parts.append(kit.cylinder("AdjustKnob", (-0.016, 0.006, 0.050), (0.016, 0.006, 0.050), 0.006, "rubber", segments=14))
    parts.append(_box("FlipArm", (-0.008, 0.008, 0.010), (0.008, 0.040, 0.026), "polymer", bevel=0.002))
    parts.append(kit.cylinder("Pivot", (-0.012, 0.010, 0.018), (0.012, 0.010, 0.018), 0.005, "steel", segments=12))
    parts.append(kit.cylinder("Release", (0.010, 0.028, 0.020), (0.018, 0.028, 0.020), 0.004, "steel", segments=10))

def _recolor(obj, old, new):
    """Move every UV sitting on palette cell `old` onto cell `new` (for a joined mesh)."""
    a, b = kit.cell_uv(old), kit.cell_uv(new)
    for loop in obj.data.uv_layers.active.data:
        if abs(loop.uv[0] - a[0]) < 1e-4 and abs(loop.uv[1] - a[1]) < 1e-4:
            loop.uv = b
    return obj

def _intersect(target, shape):
    mod = target.modifiers.new("keep", 'BOOLEAN')
    mod.operation = 'INTERSECT'
    mod.solver = 'EXACT'
    mod.object = shape
    shape.hide_set(True)
    kit.apply_modifiers(target)
    bpy.data.objects.remove(shape, do_unlink=True)
    return target

def _rope_strands(name, path, radius, color):
    """A three-strand laid rope along `path`: a dark core plus three helical strands."""
    pts = [Vector(p) for p in path]
    lay = radius * 9.0                        # length of one full strand turn
    out = [kit.tube(name + "Core", path, radius * 0.55, "rubber")]
    for k in range(3):
        strand = []
        dist = 0.0
        prev = pts[0]
        ref = Vector((0, 0, 1))
        for i, c in enumerate(pts):
            dist += (c - prev).length
            prev = c
            t = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
            side = t.cross(ref)
            if side.length < 1e-4:
                side = t.cross(Vector((1, 0, 0)))
            side.normalize()
            up = side.cross(t).normalized()
            phi = dist / lay * 2 * math.pi + k * 2 * math.pi / 3
            strand.append(tuple(c + (side * math.cos(phi) + up * math.sin(phi)) * radius * 0.52))
        out.append(kit.tube(name, strand, radius * 0.50, color))
    return out

def cigs():
    pack = kit.box("Pack", (-0.0275, -0.011, 0.0), (0.0275, 0.011, 0.088), "white", bevel=0.001)
    band = kit.box("Band", (-0.0277, -0.0112, 0.050), (0.0277, 0.0112, 0.075), "red")
    lid = kit.box("Lid", (-0.0277, -0.0112, 0.082), (0.0277, 0.0112, 0.089), "white", bevel=0.0008)
    stick = kit.cylinder("Cigarette", (0.012, 0.0, 0.080), (0.012, 0.0, 0.102), 0.0039, "white", segments=10)
    filt = kit.cylinder("Filter", (0.012, 0.0, 0.102), (0.012, 0.0, 0.110), 0.004, "warning", segments=10)
    return [kit.join("Cigs", pack, band, lid, stick, filt)]

def binoculars():
    parts = []
    for side in (-1, 1):
        parts.append(kit.cylinder("Tube", (side * 0.032, -0.05, 0), (side * 0.032, 0.06, 0), 0.020, "polymer", segments=16))
        parts.append(kit.cylinder("Objective", (side * 0.032, 0.06, 0), (side * 0.032, 0.075, 0), 0.024, "polymer", segments=16))
        parts.append(kit.cylinder("Lens", (side * 0.032, 0.075, 0), (side * 0.032, 0.0755, 0), 0.020, "glass", segments=16))
        parts.append(kit.cylinder("Eyecup", (side * 0.032, -0.07, 0), (side * 0.032, -0.05, 0), 0.016, "rubber", segments=16))
    parts.append(kit.cylinder("Hinge", (0, -0.03, 0), (0, 0.04, 0), 0.010, "steel", segments=12))
    parts.append(kit.cylinder("Focus", (-0.010, -0.02, 0.012), (0.010, -0.02, 0.012), 0.009, "rubber", segments=12))
    return [kit.join("Scope", *parts)]

def cardboard(letter):
    W, D, H = 0.60, 0.45, 0.45
    body = kit.box("Box", (-W / 2, -D / 2, 0), (W / 2, D / 2, H), "kraft", bevel=0.004)
    kit.cut(body, kit.box("Inside", (-W / 2 + 0.004, -D / 2 + 0.004, 0.004 - 0.01), (W / 2 - 0.004, D / 2 - 0.004, H - 0.004), "kraft"))
    kit.cut(body, kit.box("Open", (-W / 2 + 0.004, -D / 2 + 0.004, -0.02), (W / 2 - 0.004, D / 2 - 0.004, 0.01), "kraft"))
    tape = kit.box("Tape", (-W / 2 - 0.001, -0.025, H - 0.001), (W / 2 + 0.001, 0.025, H + 0.001), "cloth")
    # Generic handling marks: an up arrow and a big letter.
    arrow = kit.prism("Arrow", [(-0.03, 0.30), (0.03, 0.30), (0.03, 0.34), (0.05, 0.34), (0.0, 0.40), (-0.05, 0.34), (-0.03, 0.34)],
                      0.0008, "polymer", bevel=0.0, x=W / 2 + 0.0005)
    mark = kit.text("Letter", letter, (0.0, -D / 2 - 0.0008, H * 0.45), 0.16, 0.0008, "polymer")
    # Hand slot (to carry it / peek out).
    kit.cut(body, kit.box("Slot", (-0.06, D / 2 - 0.01, H - 0.12), (0.06, D / 2 + 0.01, H - 0.09), "kraft"))
    return [kit.join("CardboardBox", body, tape, arrow, mark)]

def camera():
    body = kit.box("Body", (-0.060, -0.018, 0.0), (0.060, 0.018, 0.070), "polymer", bevel=0.005)
    lens = kit.cylinder("Lens", (0.0, 0.018, 0.035), (0.0, 0.055, 0.035), 0.026, "polymer", segments=18)
    glass = kit.cylinder("Glass", (0.0, 0.055, 0.035), (0.0, 0.0555, 0.035), 0.022, "glass", segments=18)
    finder = kit.box("Finder", (-0.050, -0.019, 0.055), (-0.030, -0.017, 0.066), "glass")
    shutter = kit.cylinder("Shutter", (0.040, 0.0, 0.070), (0.040, 0.0, 0.077), 0.006, "steel", segments=12)
    return [kit.join("Camera", body, lens, glass, finder, shutter)]

def time_bomb():
    pipe = kit.cylinder("Charge", (-0.09, 0, 0.025), (0.09, 0, 0.025), 0.025, "explosive", segments=16)
    tape = [kit.cylinder("Tape", (x, 0, 0.025), (x + 0.02, 0, 0.025), 0.0258, "polymer", segments=16) for x in (-0.06, 0.04)]
    timer = kit.box("Timer", (-0.035, -0.015, 0.045), (0.035, 0.015, 0.070), "polymer", bevel=0.003)
    display = kit.box("Display", (-0.025, -0.0105, 0.0695), (0.025, 0.0105, 0.0705), "red")
    wires = [kit.cylinder("Wire", (x, 0.012, 0.050), (x * 2.2, 0.018, 0.030), 0.0015, c, segments=6) for x, c in ((-0.02, "red"), (0.02, "blue"))]
    return [kit.join("TimeBomb", pipe, *tape, timer, display, *wires)]

def suppressor():
    tube = kit.cylinder("Tube", (0, 0, 0), (0, 0.170, 0), 0.0175, "suppressor", segments=24)
    cap = kit.cylinder("Cap", (0, 0.170, 0), (0, 0.174, 0), 0.016, "suppressor", segments=24)
    kit.cut(tube, kit.cylinder("Bore", (0, -0.01, 0), (0, 0.18, 0), 0.0062, "bore"))
    return [kit.join("Suppressor", tube, cap)]

def diazepam():
    """One capsule (two-tone, 2 cm), held between the fingers and brought to the mouth."""
    a = kit.cylinder("CapA", (0, -0.005, 0), (0, 0.0, 0), 0.0035, "white", segments=14)
    b = kit.cylinder("CapB", (0, 0.0, 0), (0, 0.005, 0), 0.0035, "warning", segments=14)
    ends = [kit.sphere("End", (0, y, 0), 0.0035, c, segments=14, rings=7) for y, c in ((-0.005, "white"), (0.005, "warning"))]
    return [kit.join("Diazepam", a, b, *ends)]

def bandana():
    """Untied bandana: a long cloth strip lying loose, gently curved and twisted, with tapered,
    slightly frayed ends."""
    def path(u):
        x = (u - 0.5) * 0.62
        y = 0.08 * math.sin(u * math.pi * 1.6) + 0.03 * math.sin(u * math.pi * 5.0)
        return x, y

    def fn(u, v):
        x, y = path(u)
        width = 0.075 * (0.55 + 0.45 * math.sin(math.pi * min(max(u, 0.0), 1.0)) ** 0.4)
        twist = 0.6 * math.sin(u * math.pi * 2.0)
        w = (v - 0.5) * width
        return (x, y + w * math.cos(twist), 0.004 + w * math.sin(twist) * 0.3 + 0.004 * math.sin(u * 23) * (v - 0.5))
    strip = kit.sheet("Strip", 80, 6, fn, "red", thickness=0.0025)
    fold = kit.sheet("Fold", 40, 2, lambda u, v: (fn(0.3 + u * 0.4, v)[0], fn(0.3 + u * 0.4, v)[1], fn(0.3 + u * 0.4, v)[2] + 0.0018), "red", thickness=0.0008)
    return [kit.join("Bandana", strip, fold)]

def ketchup():
    """Glass ketchup bottle: round body, shoulder, long neck, screw cap, paper label with
    the word KETCHUP."""
    profile = [(0.000, 0.000), (0.030, 0.000), (0.033, 0.004), (0.034, 0.020), (0.034, 0.105), (0.031, 0.125),
               (0.022, 0.150), (0.016, 0.170), (0.0145, 0.200), (0.0150, 0.205), (0.0150, 0.210)]
    glass = kit.lathe("Bottle", profile, "red", segments=28)
    cap = kit.lathe("Cap", [(0.0, 0.208), (0.0165, 0.208), (0.0170, 0.212), (0.0170, 0.228), (0.0150, 0.232), (0.0, 0.232)], "white", segments=24)
    label = kit.lathe("Label", [(0.0345, 0.040), (0.0345, 0.095)], "white", segments=28)
    text = kit.text("Word", "KETCHUP", (0, 0, 0), 0.0105, 0.0004, "red", rotation=(math.radians(90), 0, 0))
    # Wrap the flat word around the label.
    for v in text.data.vertices:
        a = v.co.x / 0.0352
        y = v.co.y
        r = 0.0357 + (-y)
        v.co.x, v.co.y = math.sin(a) * r, -math.cos(a) * r
        v.co.z += 0.072
    stripe = kit.lathe("Stripe", [(0.0347, 0.050), (0.0347, 0.054)], "warning", segments=28)
    stripe2 = kit.lathe("Stripe2", [(0.0347, 0.082), (0.0347, 0.086)], "warning", segments=28)
    return [kit.join("Ketchup", glass, cap, label, text, stripe, stripe2)]

def ration():
    """Field ration: a yellow sealed tin with rounded corners, pull-ring lid, a dark band with
    stencilled RATION, and embossed ribs."""
    tin = _box("Tin", (-0.055, -0.025, 0.0), (0.055, 0.025, 0.072), "warning", bevel=0.010)
    lid = _box("Lid", (-0.057, -0.027, 0.068), (0.057, 0.027, 0.077), "warning", bevel=0.006)
    seam = _box("Seam", (-0.0575, -0.0275, 0.066), (0.0575, 0.0275, 0.069), "aluminium", bevel=0.002)
    ring = kit.torus("PullRing", (0.030, 0.0, 0.078), (0, 0, 1), 0.010, 0.0016, "steel", segments=16, ring=4)
    tab = _box("Tab", (0.018, -0.003, 0.0772), (0.030, 0.003, 0.0785), "steel")
    band = _box("Band", (-0.0555, -0.0255, 0.018), (0.0555, 0.0255, 0.050), "polymer")
    word_f = kit.text("Word", "RATION", (0, 0.0258, 0.034), 0.017, 0.0004, "warning", rotation=(math.radians(90), 0, math.radians(180)))
    word_b = kit.text("WordB", "RATION", (0, -0.0258, 0.034), 0.017, 0.0004, "warning", rotation=(math.radians(90), 0, 0))
    ribs = [_box("Rib", (-0.0560, -0.0260, z), (0.0560, 0.0260, z + 0.0015), "warning") for z in (0.008, 0.058)]
    return [kit.join("Ration", tin, lid, seam, ring, tab, band, word_f, word_b, *ribs)]

def handkerchief():
    """A white cotton handkerchief draped and softly folded, with a blue double border and
    a small blue corner motif."""
    S = 0.24

    def drape(u, v):
        x, y = (u - 0.5) * S, (v - 0.5) * S
        r = math.hypot(x, y)
        z = 0.035 * math.exp(-(r / 0.06) ** 2) + 0.006 * math.sin(u * 9.0) * math.sin(v * 7.0) - 0.02 * (r / (S * 0.7)) ** 2
        # A diagonal fold across the cloth.
        z += 0.012 * math.exp(-((x - y) / 0.02) ** 2)
        return (x, y, z)

    def region(u0, u1, v0, v1, nu, nv, color, lift):
        return kit.sheet("Cloth", nu, nv, lambda a, b: tuple(c + (0, 0, lift)[k] for k, c in enumerate(drape(u0 + (u1 - u0) * a, v0 + (v1 - v0) * b))), color, thickness=0.0012)

    parts = [region(0.0, 1.0, 0.0, 1.0, 36, 36, "white", 0.0)]
    for b0, b1 in ((0.04, 0.07), (0.09, 0.105)):
        parts.append(region(b0, b1, b0, 1 - b0, 1, 30, "blue", 0.0007))
        parts.append(region(1 - b1, 1 - b0, b0, 1 - b0, 1, 30, "blue", 0.0007))
        parts.append(region(b0, 1 - b0, b0, b1, 30, 1, "blue", 0.0007))
        parts.append(region(b0, 1 - b0, 1 - b1, 1 - b0, 30, 1, "blue", 0.0007))
    for i in range(4):
        a = i * math.pi / 2
        parts.append(region(0.13 + 0.02 * math.cos(a), 0.16 + 0.02 * math.cos(a), 0.13 + 0.02 * math.sin(a), 0.16 + 0.02 * math.sin(a), 2, 2, "blue", 0.0008))
    return [kit.join("Handkerchief", *parts)]

def disc():
    """Clear CD case showing the disc inside: disc with a printed circuit design, case drawn as
    clear edges (hinge, spine, frame) so the disc stays visible; the back insert carries the
    Codec frequency."""
    W, T, H = 0.142, 0.0104, 0.125
    tray = _box("Tray", (-W / 2, -T / 2, 0.0), (W / 2, -T / 2 + 0.0025, H), "polymer", bevel=0.0008)
    back = _box("BackInsert", (-W / 2 + 0.003, -T / 2 - 0.0006, 0.004), (W / 2 - 0.003, -T / 2, H - 0.004), "white")
    freq = kit.text("Frequency", "140.15", (0, -T / 2 - 0.0008, 0.068), 0.026, 0.0004, "polymer", rotation=(math.radians(90), 0, 0))
    codec = kit.text("CodecLabel", "CODEC", (0, -T / 2 - 0.0008, 0.035), 0.012, 0.0004, "green", rotation=(math.radians(90), 0, 0))
    spine = _box("Spine", (-W / 2 - 0.004, -T / 2, 0.0), (-W / 2, T / 2, H), "polymer", bevel=0.0006)
    frame = [_box("Edge", (-W / 2, T / 2 - 0.0012, z), (W / 2, T / 2, z + 0.003), "glass") for z in (0.0, H - 0.003)]
    frame.append(_box("EdgeR", (W / 2 - 0.003, T / 2 - 0.0012, 0.0), (W / 2, T / 2, H), "glass"))
    hub_ring = kit.cylinder("HubRing", (0, -T / 2 + 0.0025, H / 2), (0, -T / 2 + 0.0045, H / 2), 0.012, "polymer", segments=20)
    cy = -T / 2 + 0.0045
    cd = kit.cylinder("Disc", (0, cy, H / 2), (0, cy + 0.0012, H / 2), 0.060, "aluminium", segments=40)
    kit.cut(cd, kit.cylinder("Hole", (0, cy - 0.01, H / 2), (0, cy + 0.01, H / 2), 0.0075, "aluminium", segments=16))
    face = cy + 0.0013
    parts = [tray, back, freq, codec, spine, *frame, hub_ring, cd]
    # Printed circuit design: concentric rings, radial traces with pads, a chip.
    for r in (0.020, 0.052):
        ring = kit.torus("Ring", (0, face, H / 2), (0, 1, 0), r, 0.0006, "green", segments=40, ring=4)
        parts.append(ring)
    for i in range(12):
        a = i * math.pi / 6 + 0.13
        r0, r1 = 0.021, 0.050 - 0.006 * (i % 3)
        p0 = (math.cos(a) * r0, face, H / 2 + math.sin(a) * r0)
        p1 = (math.cos(a) * r1, face, H / 2 + math.sin(a) * r1)
        parts.append(kit.cylinder("Trace", p0, p1, 0.0005, "green", segments=4))
        parts.append(kit.cylinder("Pad", (p1[0], face - 0.0002, p1[2]), (p1[0], face + 0.0004, p1[2]), 0.0016, "brass", segments=8))
        b = a + 0.25
        p2 = (math.cos(b) * (r1 + 0.004), face, H / 2 + math.sin(b) * (r1 + 0.004))
        parts.append(kit.cylinder("Trace", p1, p2, 0.0005, "green", segments=4))
    parts.append(_box("Chip", (0.024, face - 0.0002, H / 2 - 0.006), (0.036, face + 0.0008, H / 2 + 0.006), "polymer"))
    return [kit.join("Disc", *parts)]

def keycard(color, notch=False):
    """Level card: CARD KEY LV1, contact chip and a black magnetic stripe across the front.
    PAL card: printed-circuit look (traces, pads, black chips) with a black bar on the left."""
    card = _box("Card", (-0.0428, -0.0004, 0.0), (0.0428, 0.0004, 0.054), color, bevel=0.0003)
    if notch:
        kit.cut(card, _box("Notch", (0.030, -0.01, 0.046), (0.045, 0.01, 0.060), color))
    parts = [card]
    parts.append(_box("ChipBase", (-0.034, 0.0003, 0.012), (-0.022, 0.0007, 0.022), "brass"))
    for i in range(3):
        parts.append(_box("ChipLine", (-0.034, 0.0006, 0.014 + i * 0.003), (-0.022, 0.0008, 0.0145 + i * 0.003), "polymer"))
    if notch:
        # Black bar along the left edge, front and back.
        parts.append(_box("EdgeBar", (-0.0428, -0.0007, 0.0), (-0.0368, 0.0007, 0.054), "polymer"))
        _circuit(parts, -0.018, 0.040, 0.006, 0.036, 0.00045, seed=7, color="green")
        for x, z, w, h in ((-0.004, 0.018, 0.012, 0.008), (0.014, 0.024, 0.008, 0.008), (0.026, 0.012, 0.010, 0.006), (0.006, 0.008, 0.006, 0.005)):
            parts.append(_box("ICChip", (x - w / 2, 0.0004, z - h / 2), (x + w / 2, 0.0011, z + h / 2), "polymer"))
            for k in range(3):
                zk = z - h / 2 + 0.0015 + k * (h - 0.003) / 2
                for sx in (-1, 1):
                    xl = x + sx * (w / 2 + 0.0008)
                    parts.append(_box("ICLeg", (xl - 0.0004, 0.0004, zk - 0.0003), (xl + 0.0004, 0.0007, zk + 0.0003), "aluminium"))
        parts.append(kit.text("Label", "PAL KEY", (0.010, 0.0006, 0.047), 0.006, 0.0002, "white", rotation=(math.radians(90), 0, math.radians(180))))
    else:
        # Magnetic stripe across the top of the front face (and the back, as on real cards).
        parts.append(_box("Stripe", (-0.0428, 0.0003, 0.040), (0.0428, 0.0008, 0.049), "polymer"))
        parts.append(_box("StripeBack", (-0.0428, -0.0008, 0.040), (0.0428, -0.0003, 0.049), "polymer"))
        parts.append(kit.text("Label", "CARD KEY LV1", (0.008, 0.0006, 0.027), 0.0075, 0.0002, "polymer", rotation=(math.radians(90), 0, math.radians(180))))
    return [kit.join("Keycard", *parts)]

def medicine():
    """Medicine case: white box with a red cross on both large faces, black bands on the
    sides, and a carrying handle with two mounts on top, like a small briefcase."""
    W, D, H = 0.090, 0.030, 0.065
    parts = [_box("Box", (-W / 2, -D / 2, 0.0), (W / 2, D / 2, H), "white", bevel=0.0015)]
    for side in (-1, 1):
        y = side * (D / 2 + 0.0003)
        parts.append(_box("CrossV", (-0.006, y - 0.0003, 0.012), (0.006, y + 0.0003, 0.053), "red"))
        parts.append(_box("CrossH", (-0.020, y - 0.0003, 0.0265), (0.020, y + 0.0003, 0.0385), "red"))
    for side in (-1, 1):
        x = side * (W / 2 + 0.0003)
        for z in (0.010, 0.050):
            parts.append(_box("Band", (x - 0.0003, -D / 2 - 0.0002, z), (x + 0.0003, D / 2 + 0.0002, z + 0.006), "polymer"))
    # Lid seam and two latches.
    parts.append(_box("Seam", (-W / 2 - 0.0002, -D / 2 - 0.0002, H - 0.012), (W / 2 + 0.0002, D / 2 + 0.0002, H - 0.011), "polymer"))
    for x in (-0.030, 0.030):
        parts.append(_box("Latch", (x - 0.005, D / 2, H - 0.016), (x + 0.005, D / 2 + 0.0025, H - 0.007), "steel", bevel=0.0005))
    # Carrying handle: two mounts and a rounded grip.
    for x in (-0.022, 0.022):
        parts.append(_box("Mount", (x - 0.004, -0.004, H - 0.0005), (x + 0.004, 0.004, H + 0.005), "polymer", bevel=0.001))
    grip = [(-0.022, 0.0, H + 0.004), (-0.020, 0.0, H + 0.014), (-0.012, 0.0, H + 0.019), (0.012, 0.0, H + 0.019),
            (0.020, 0.0, H + 0.014), (0.022, 0.0, H + 0.004)]
    parts.append(kit.tube("Handle", grip, 0.0032, "polymer"))
    return [kit.join("Medicine", *parts)]

def stealth():
    """Optical camouflage unit in military finish, without the corner bumpers: olive drab case,
    stencilled marking, rivets, status display and LEDs, switch, antenna and belt clip."""
    unit = _box("Unit", (-0.036, -0.013, 0.0), (0.036, 0.013, 0.105), "olive", bevel=0.004)
    panel = _box("Panel", (-0.026, 0.0125, 0.055), (0.026, 0.0135, 0.088), "screen")
    leds = [_box("Led", (x - 0.003, 0.0128, 0.045), (x + 0.003, 0.0140, 0.049), c) for x, c in ((-0.015, "green"), (0.0, "warning"), (0.015, "red"))]
    marking = kit.text("Stencil", "OPT-CAMO", (0, 0.0136, 0.028), 0.0075, 0.0003, "polymer", rotation=(math.radians(90), 0, math.radians(180)))
    rivets = [kit.cylinder("Rivet", (x, 0.0128, z), (x, 0.0140, z), 0.0014, "steel", segments=8) for x in (-0.030, 0.030) for z in (0.008, 0.097)]
    clip = _box("Clip", (-0.016, -0.022, 0.055), (0.016, -0.013, 0.100), "steel", bevel=0.001)
    switch = kit.cylinder("Switch", (0.020, 0.0, 0.105), (0.020, 0.0, 0.114), 0.004, "steel", segments=10)
    antenna = kit.cylinder("Antenna", (-0.022, 0.0, 0.105), (-0.022, 0.0, 0.135), 0.0018, "rubber", segments=8)
    return [kit.join("Stealth", unit, panel, *leds, marking, *rivets, clip, switch, antenna)]

def goggles(thermal):
    """Head-mounted vision device on its mount, no helmet. Night vision: binocular unit with
    two objectives, two eyepieces, IR illuminator, battery pack and focus rings. Thermal:
    monocular with a large germanium objective, control buttons, eyepiece and battery."""
    parts = []
    _mount(parts)
    body_z = -0.005
    if not thermal:
        parts.append(_box("Bridge", (-0.040, 0.030, body_z - 0.018), (0.040, 0.062, body_z + 0.012), "polymer", bevel=0.006))
        for s in (-1, 1):
            x = s * 0.032
            parts.append(kit.lathe("Objective", [(0.0, 0.0), (0.0165, 0.0), (0.0175, 0.006), (0.0175, 0.030), (0.0190, 0.034), (0.0190, 0.046), (0.0, 0.046)],
                                   "polymer", segments=20))
            obj = parts[-1]
            obj.data.transform(Matrix.Translation((x, 0.060, body_z)) @ Matrix.Rotation(math.radians(-90), 4, 'X'))
            parts.append(kit.cylinder("Lens", (x, 0.1065, body_z), (x, 0.1070, body_z), 0.016, "green", segments=20))
            for k in range(3):
                parts.append(kit.cylinder("Grip", (x, 0.075 + k * 0.008, body_z), (x, 0.078 + k * 0.008, body_z), 0.0185, "rubber", segments=20))
            parts.append(kit.cylinder("Eyepiece", (x, 0.004, body_z), (x, 0.032, body_z), 0.0145, "polymer", segments=18))
            parts.append(kit.lathe("Eyecup", [(0.0145, 0.0), (0.0165, -0.004), (0.0175, -0.014), (0.0125, -0.014)], "rubber", segments=18))
            parts[-1].data.transform(Matrix.Translation((x, 0.004, body_z)) @ Matrix.Rotation(math.radians(90), 4, 'X'))
        parts.append(kit.cylinder("IRLamp", (0.0, 0.062, body_z + 0.020), (0.0, 0.080, body_z + 0.020), 0.006, "polymer", segments=12))
        parts.append(kit.cylinder("IRLens", (0.0, 0.080, body_z + 0.020), (0.0, 0.0805, body_z + 0.020), 0.0048, "red", segments=12))
        parts.append(_box("Battery", (0.040, 0.030, body_z - 0.012), (0.062, 0.058, body_z + 0.010), "olive", bevel=0.004))
        parts.append(kit.cylinder("BatteryCap", (0.062, 0.044, body_z - 0.001), (0.067, 0.044, body_z - 0.001), 0.009, "rubber", segments=14))
        parts.append(kit.cylinder("PowerKnob", (-0.012, 0.046, body_z + 0.012), (-0.012, 0.046, body_z + 0.020), 0.006, "rubber", segments=12))
    else:
        parts.append(_box("Housing", (-0.026, 0.028, body_z - 0.024), (0.026, 0.090, body_z + 0.020), "polymer", bevel=0.007))
        parts.append(kit.lathe("Objective", [(0.0, 0.0), (0.022, 0.0), (0.027, 0.010), (0.028, 0.034), (0.029, 0.040), (0.0, 0.040)], "polymer", segments=24))
        parts[-1].data.transform(Matrix.Translation((0.0, 0.088, body_z - 0.002)) @ Matrix.Rotation(math.radians(-90), 4, 'X'))
        parts.append(kit.cylinder("Germanium", (0.0, 0.1275, body_z - 0.002), (0.0, 0.128, body_z - 0.002), 0.025, "warning", segments=24))
        parts.append(kit.cylinder("Focus", (0.0, 0.100, body_z - 0.002), (0.0, 0.110, body_z - 0.002), 0.0295, "rubber", segments=24))
        parts.append(kit.cylinder("Eyepiece", (0.0, 0.004, body_z), (0.0, 0.030, body_z), 0.0145, "polymer", segments=18))
        parts.append(kit.lathe("Eyecup", [(0.0145, 0.0), (0.0170, -0.004), (0.0180, -0.016), (0.0125, -0.016)], "rubber", segments=18))
        parts[-1].data.transform(Matrix.Translation((0.0, 0.004, body_z)) @ Matrix.Rotation(math.radians(90), 4, 'X'))
        for i, c in enumerate(("rubber", "rubber", "red")):
            parts.append(kit.cylinder("Button", (-0.012 + i * 0.012, 0.050, body_z + 0.020), (-0.012 + i * 0.012, 0.050, body_z + 0.025), 0.0040, c, segments=10))
        parts.append(_box("Battery", (0.026, 0.035, body_z - 0.018), (0.044, 0.080, body_z + 0.010), "olive", bevel=0.004))
        parts.append(_box("Cooler", (-0.044, 0.045, body_z - 0.014), (-0.026, 0.075, body_z + 0.010), "aluminium", bevel=0.002))
        for k in range(4):
            parts.append(_box("Fin", (-0.046, 0.048 + k * 0.007, body_z - 0.012), (-0.044, 0.051 + k * 0.007, body_z + 0.008), "aluminium"))
    return [kit.join("Goggles", *parts)]

def _gas_mask_shell():
    """Low-poly rigid face mask whose edge follows a human face: from just above the brows,
    around the temples in front of the ears, along the cheekbones and jaw to under the chin.
    Round goggles in brass rims, a front respirator canister with a grille, two side filters,
    a rubber seal on the edge and head straps."""
    parts = []
    shell = kit.sphere("Shell", (0, 0.0, 0.010), 0.110, "polymer", segments=14, rings=10, scale=(0.84, 1.00, 1.12), flat=True)
    kit.cut(shell, kit.sphere("Inside", (0, 0.0, 0.010), 0.100, "polymer", segments=14, rings=10, scale=(0.84, 1.00, 1.12), flat=True))
    # Front view outline of a face (x across, z up; eyes at z 0.022): forehead, temples,
    # cheekbones, jaw, chin. Extruded along depth and kept only where the face is.
    face = [(0.000, 0.064), (0.030, 0.062), (0.055, 0.052), (0.070, 0.034), (0.076, 0.012), (0.074, -0.012),
            (0.068, -0.040), (0.056, -0.068), (0.040, -0.090), (0.020, -0.104), (0.000, -0.108)]
    outline = face + [(-x, z) for x, z in reversed(face[1:-1])]
    # prism takes (y, z) points extruded along x; build it and turn it so it extrudes along y.
    keep = kit.prism("FaceOutline", outline, 0.15, "polymer", bevel=0.0)
    keep.data.transform(kit.Matrix(((0, 1, 0, 0), (1, 0, 0, 0.10), (0, 0, 1, 0), (0, 0, 0, 1))))
    _intersect(shell, keep)
    kit.cut(shell, _box("BehindEars", (-0.3, -0.3, -0.3), (0.3, 0.012, 0.3), "polymer"))
    parts.append(shell)
    seal = []
    for x, z in outline + [outline[0]]:
        r = math.hypot(x / 0.084, (z - 0.010) / 0.112)
        y = max(0.0, 1 - min(r, 1.0) ** 2) ** 0.5 * 0.100 + 0.004
        seal.append((x * 1.02, y, z * 1.0 + (0.002 if z > 0 else -0.002)))
    parts.append(kit.tube("Seal", seal, 0.0045, "rubber"))
    for s in (-1, 1):
        x, z = s * 0.033, 0.024
        parts.append(kit.cylinder("GoggleCup", (x, 0.080, z), (x, 0.104, z), 0.024, "polymer", segments=10))
        parts.append(kit.cylinder("GoggleRim", (x, 0.100, z), (x, 0.108, z), 0.027, "brass", segments=10))
        parts.append(kit.cylinder("Lens", (x, 0.107, z), (x, 0.109, z), 0.020, "glass", segments=10))
        for k in range(5):
            a = k * 2 * math.pi / 5
            parts.append(kit.cylinder("Rivet", (x + math.cos(a) * 0.024, 0.108, z + math.sin(a) * 0.024),
                                      (x + math.cos(a) * 0.024, 0.111, z + math.sin(a) * 0.024), 0.0020, "brass", segments=6))
    parts.append(kit.cylinder("Snout", (0, 0.088, -0.050), (0, 0.118, -0.060), 0.025, "polymer", segments=8))
    parts.append(kit.cylinder("Canister", (0, 0.116, -0.060), (0, 0.156, -0.072), 0.029, "olive", segments=8))
    parts.append(kit.cylinder("CanisterCap", (0, 0.154, -0.071), (0, 0.162, -0.074), 0.031, "brass", segments=8))
    for k in range(4):
        parts.append(_box("Grille", (-0.019, 0.161, -0.084 + k * 0.007), (0.019, 0.164, -0.081 + k * 0.007), "polymer"))
    for s in (-1, 1):
        parts.append(kit.cylinder("SideFilter", (s * 0.055, 0.068, -0.052), (s * 0.083, 0.073, -0.062), 0.017, "olive", segments=8))
        parts.append(kit.cylinder("SideCap", (s * 0.082, 0.073, -0.062), (s * 0.087, 0.074, -0.064), 0.019, "brass", segments=8))
        for z0 in (0.040, -0.050):
            # Anchored on the mask's side edge, then around the back of the head.
            pts = [(s * 0.060, 0.040, z0), (s * 0.074, 0.012, z0 + 0.002), (s * 0.088, -0.030, z0 + 0.006), (s * 0.080, -0.075, z0 + 0.010), (s * 0.045, -0.100, z0 + 0.012)]
            parts.append(kit.strap("HeadStrap", pts, 0.014, 0.003, "rubber", across=(0, 0, 1)))
            parts.append(kit.cylinder("StrapRivet", (s * 0.056, 0.042, z0), (s * 0.066, 0.040, z0), 0.0035, "brass", segments=6))
    return [kit.join("GasMask", *parts)]

def _gas_mask_face():
    """The face mask with a face silhouette moulded into it: brow ridge over the goggles,
    a nose bridge running down to the respirator, cheekbone plates, and a chin cup."""
    mask = _gas_mask_shell()[0]
    parts = [mask]
    # Brow ridge: a low faceted bar arching over both goggles.
    brow = [(-0.064, 0.070, 0.044), (-0.034, 0.092, 0.054), (0.0, 0.098, 0.056), (0.034, 0.092, 0.054), (0.064, 0.070, 0.044)]
    parts.append(kit.strap("Brow", brow, 0.010, 0.008, "polymer", across=(0, 0.3, 1)))
    # Nose bridge: from between the goggles down to the respirator snout.
    nose = kit.prism("Nose", [(0.090, 0.040), (0.100, 0.034), (0.108, -0.010), (0.106, -0.030), (0.090, -0.040), (0.086, 0.000)],
                     0.010, "polymer", bevel=0.002, resolution=1)
    parts.append(nose)
    # Cheekbone plates under each goggle.
    for s in (-1, 1):
        plate = kit.prism("Cheek", [(0.070, -0.004), (0.090, -0.004), (0.094, -0.022), (0.082, -0.036), (0.066, -0.030)],
                          0.012, "polymer", bevel=0.002, resolution=1, x=s * 0.050)
        parts.append(plate)
    # Chin cup under the respirator.
    parts.append(kit.sphere("Chin", (0.0, 0.070, -0.090), 0.030, "polymer", segments=10, rings=6, scale=(1.0, 0.6, 0.6), flat=True))
    return [kit.join("GasMask", *parts)]

def gas_mask():
    """The face mask with its face silhouette; only the upper strap remains, running from
    one side of the mask round the back of the head to the other side like a belt."""
    # Rebuild round 6's mask without round 5's straps: build the round-5 mask parts, then
    # drop the strap objects before joining.
    joined = _gas_mask_face()[0]
    # The straps are joined in; remove their faces by colour + position (rubber, behind y 0.03).
    mesh = joined.data
    import bmesh
    bm = bmesh.new()
    bm.from_mesh(mesh)
    uv_layer = bm.loops.layers.uv.active
    rubber = kit.cell_uv("rubber")
    doomed = []
    for f in bm.faces:
        c = f.calc_center_median()
        uv = f.loops[0][uv_layer].uv
        is_rubber = abs(uv[0] - rubber[0]) < 1e-4 and abs(uv[1] - rubber[1]) < 1e-4
        if is_rubber and c.y < 0.036 and abs(c.x) > 0.040:
            doomed.append(f)
    bmesh.ops.delete(bm, geom=doomed, context='FACES')
    bm.to_mesh(mesh)
    bm.free()
    parts = [joined]
    # One belt-like strap at brow height: from the mask's side edges round the back of the head.
    z = 0.040
    pts = []
    for i in range(19):
        a = math.radians(15 - 210 * i / 18)          # right side edge, round the back, left side edge
        pts.append((math.cos(a) * 0.080, math.sin(a) * 0.100 + 0.012, z + 0.004 * math.sin(math.pi * i / 18)))
    parts.append(kit.strap("HeadBelt", pts, 0.018, 0.004, "rubber", across=(0, 0, 1)))
    for end in (pts[0], pts[-1]):
        parts.append(kit.cylinder("Rivet", (end[0] * 0.92, end[1], z), (end[0] * 1.04, end[1], z), 0.0045, "brass", segments=8))
    parts.append(_box("BackPad", (-0.030, -0.094, z - 0.016), (0.030, -0.086, z + 0.016), "rubber", bevel=0.003))
    return [kit.join("GasMask", *parts)]

def rope():
    """Military rope hank, three-strand laid rope: half as many loops under the binding, the
    same tight wraps, the small top loop and the whipped tail."""
    parts = []
    Wd = 0.085
    bind_top = 0.150
    bind_bottom = 0.012
    loop_bottom = bind_bottom - 0.075
    centre = (bind_top + loop_bottom) / 2
    half = (bind_top - loop_bottom) / 2
    R = 0.0045
    count = 5
    for k in range(count):
        off = (k - (count - 1) / 2) * 0.0075
        pts = []
        for i in range(96):
            a = 2 * math.pi * i / 96
            z = centre + math.sin(a) * half
            x = math.cos(a) * Wd / 2
            t = min(max((z - (bind_bottom - 0.03)) / 0.03, 0.0), 1.0)
            t = t * t * (3 - 2 * t)
            x *= 1.0 - 0.72 * t
            pts.append((x, off, z))
        pts.append(pts[0])
        parts += _rope_strands("Loop", pts, R, "olive")
    wraps = []
    turns = 15
    for i in range(turns * 32 + 1):
        t = i / (turns * 32)
        a = t * 2 * math.pi * turns
        wraps.append((math.cos(a) * 0.020, math.sin(a) * 0.024, bind_bottom + t * (bind_top - bind_bottom)))
    parts += _rope_strands("Wraps", wraps, R + 0.0002, "olive")
    loop = []
    for i in range(33):
        a = 2 * math.pi * i / 32
        loop.append((math.sin(a) * 0.012, 0.0, bind_top + 0.012 - math.cos(a) * 0.012))
    parts += _rope_strands("TopLoop", loop, R * 0.95, "olive")
    tail = [(0.020, 0.010, bind_bottom), (0.022, 0.014, bind_bottom - 0.015), (0.024, 0.018, bind_bottom - 0.03),
            (0.022, 0.020, bind_bottom - 0.045), (0.020, 0.022, bind_bottom - 0.06)]
    parts += _rope_strands("Tail", tail, R, "olive")
    parts.append(kit.cylinder("Whip", tail[-1], (0.019, 0.023, bind_bottom - 0.075), 0.0052, "polymer", segments=10))
    return [kit.join("Rope", *parts)]

def mine_detector():
    """Handheld mine detector: telescopic shaft with locking collars, oval search head on a
    yoke, control box with display and knobs, padded handle, arm-rest cuff, coiled cable."""
    parts = []
    # Shaft from the cuff (back, high) down to the head (front, low).
    a = Vector((0, -0.28, 0.08))
    b = Vector((0, 0.55, -0.42))
    mid = a.lerp(b, 0.55)
    parts.append(kit.cylinder("ShaftUpper", tuple(a), tuple(mid), 0.013, "aluminium", segments=14))
    parts.append(kit.cylinder("ShaftLower", tuple(mid), tuple(b), 0.010, "aluminium", segments=14))
    for t in (0.35, 0.55, 0.75):
        p = a.lerp(b, t)
        parts.append(kit.cylinder("Collar", tuple(p - (b - a).normalized() * 0.01), tuple(p + (b - a).normalized() * 0.01), 0.0155, "polymer", segments=14))
    head = kit.cylinder("Head", (0, 0.62, -0.475), (0, 0.62, -0.455), 0.12, "olive", segments=32)
    head.data.transform(Matrix.Translation((0, 0.62, -0.465)) @ Matrix.Scale(1.0, 4, (1, 0, 0)) @ Matrix.Scale(0.72, 4, (0, 1, 0)) @ Matrix.Translation((0, -0.62, 0.465)))
    rim = kit.torus("HeadRim", (0, 0.62, -0.455), (0, 0, 1), 0.112, 0.006, "polymer", segments=32, ring=4)
    rim.data.transform(Matrix.Translation((0, 0.62, 0)) @ Matrix.Scale(0.72, 4, (0, 1, 0)) @ Matrix.Translation((0, -0.62, 0)))
    yoke = [_box("Yoke", (s * 0.018 - 0.004, 0.58, -0.455), (s * 0.018 + 0.004, 0.62, -0.40), "polymer", bevel=0.002) for s in (-1, 1)]
    parts += [head, rim, *yoke]
    parts.append(kit.cylinder("YokeBolt", (-0.025, 0.565, -0.415), (0.025, 0.565, -0.415), 0.006, "steel", segments=10))
    box_c = a.lerp(b, 0.18)
    parts.append(_box("Control", (box_c.x - 0.045, box_c.y - 0.06, box_c.z + 0.012), (box_c.x + 0.045, box_c.y + 0.06, box_c.z + 0.07), "olive", bevel=0.008))
    parts.append(_box("Display", (box_c.x - 0.030, box_c.y - 0.03, box_c.z + 0.0695), (box_c.x + 0.030, box_c.y + 0.02, box_c.z + 0.0715), "screen"))
    for i, c in enumerate(("rubber", "rubber", "red")):
        parts.append(kit.cylinder("Knob", (box_c.x - 0.025 + i * 0.025, box_c.y + 0.040, box_c.z + 0.07), (box_c.x - 0.025 + i * 0.025, box_c.y + 0.040, box_c.z + 0.078), 0.006, c, segments=12))
    grip_c = a.lerp(b, 0.07)
    parts.append(kit.cylinder("Handle", (0, grip_c.y - 0.05, grip_c.z - 0.012), (0, grip_c.y + 0.05, grip_c.z - 0.060), 0.016, "rubber", segments=14))
    cuff_pts = []
    for i in range(17):
        t = math.pi * i / 16
        cuff_pts.append((math.cos(t) * 0.045, a.y - 0.02, a.z + math.sin(t) * 0.045 + 0.01))
    parts.append(kit.strap("Cuff", cuff_pts, 0.05, 0.006, "polymer", across=(0, 1, 0)))
    parts.append(_box("CuffPad", (-0.04, a.y - 0.05, a.z + 0.005), (0.04, a.y + 0.01, a.z + 0.02), "rubber", bevel=0.005))
    coil = []
    for i in range(240):
        t = i / 239
        p = a.lerp(b, 0.22 + t * 0.6)
        axis = (b - a).normalized()
        side = axis.cross(Vector((1, 0, 0))).normalized()
        up = axis.cross(side).normalized()
        ang = t * 2 * math.pi * 26
        coil.append(tuple(p + (side * math.cos(ang) + up * math.sin(ang)) * 0.019))
    parts.append(kit.tube("Cable", coil, 0.0022, "rubber"))
    return [kit.join("MineDetector", *parts)]

def body_armor():
    """Low-poly tactical vest that reads as armour: a rounded torso shell with a scooped neck
    and arm holes, shoulder straps with quick-release buckles, chest webbing bands, a wide
    belly band, side cummerbund pads with pouches, the front skirt below the band. Black."""
    parts = []
    A, B, H = 0.20, 0.135, 0.50          # half width, half depth, height

    def radius(a, z, grow):
        taper = (1.0 - 0.10 * (z / H)) * grow
        return math.cos(a) * A * taper, math.sin(a) * B * taper

    def torso(u, v):
        a = 2 * math.pi * u
        z = v * H
        x, y = radius(a, z, 1.0)
        return (x, y, z)
    # Closed tapered elliptic tube (outer minus inner), so the boolean cuts below stay solid.
    shell = kit.lathe("Shell", [(1.0, 0.0), (0.97, H * 0.5), (0.90, H)], "polymer", segments=20)
    shell.data.transform(kit.Matrix.Scale(A, 4, (1, 0, 0)) @ kit.Matrix.Scale(B, 4, (0, 1, 0)))
    inner = kit.lathe("Inner", [(1.0, -0.05), (0.97, H * 0.5), (0.90, H + 0.05)], "polymer", segments=20)
    inner.data.transform(kit.Matrix.Scale(A - 0.014, 4, (1, 0, 0)) @ kit.Matrix.Scale(B - 0.014, 4, (0, 1, 0)))
    kit.cut(shell, inner)
    kit.cut(shell, kit.cylinder("Neck", (0, -0.3, H + 0.02), (0, 0.3, H + 0.02), 0.085, "polymer", segments=14))
    for s in (-1, 1):
        kit.cut(shell, kit.cylinder("ArmHole", (s * 0.30, 0, H - 0.07), (s * 0.12, 0, H - 0.07), 0.105, "polymer", segments=14))
    parts.append(shell)
    for s in (-1, 1):
        x = s * 0.105
        pts = [(x, B * 0.95, H - 0.05), (x, B * 0.75, H + 0.035), (x, 0.0, H + 0.055), (x, -B * 0.75, H + 0.035), (x, -B * 0.95, H - 0.05)]
        parts.append(kit.strap("Shoulder", pts, 0.050, 0.014, "polymer", across=(1, 0, 0)))
        parts.append(_box("Buckle", (x - 0.025, B * 0.70, H + 0.018), (x + 0.025, B * 0.85, H + 0.052), "rubber", bevel=0.004))
        parts.append(_box("BuckleLatch", (x - 0.018, B * 0.82, H + 0.022), (x + 0.018, B * 0.90, H + 0.044), "polymer", bevel=0.002))

    def band(name, z0, z1, grow, color):
        def fn(u, v):
            a = math.pi * 0.08 + math.pi * 0.84 * u      # front half (y > 0)
            z = z0 + (z1 - z0) * v
            x, y = radius(a, z, grow)
            return (x, y, z)
        return kit.sheet(name, 14, 1, fn, color, thickness=0.006)
    parts.append(band("ChestBand", 0.355, 0.385, 1.08, "rubber"))
    parts.append(band("ChestBand2", 0.300, 0.325, 1.08, "rubber"))
    parts.append(band("BellyBand", 0.090, 0.230, 1.10, "rubber"))
    for z in (0.120, 0.175):
        parts.append(band("Molle", z, z + 0.018, 1.14, "polymer"))
    for s in (-1, 1):
        parts.append(_box("Cummerbund", (s * A * 1.02 - 0.02, -0.07, 0.07), (s * A * 1.02 + 0.02, 0.09, 0.25), "rubber", bevel=0.012))
        parts.append(_box("SidePouch", (s * A * 1.10 - 0.018, 0.030, 0.17), (s * A * 1.10 + 0.018, 0.095, 0.27), "polymer", bevel=0.008))
        parts.append(_box("PouchFlap", (s * A * 1.10 - 0.020, 0.028, 0.25), (s * A * 1.10 + 0.020, 0.097, 0.28), "polymer", bevel=0.005))
    return [kit.join("BodyArmor", *parts)]

def tablet():
    """Rugged tablet: one-piece rounded body, a screen sunk 4 mm into a chamfered bezel, side
    buttons, speaker grille, camera, a hand strap on the back and port covers. The marker
    "Screen" is the middle of the display surface; "ScreenSize" its corner."""
    W, H, T = 0.170, 0.132, 0.020
    body = _box("Body", (-W / 2, -T / 2, -H / 2), (W / 2, T / 2, H / 2), "polymer", bevel=0.010)
    sw, sh = 0.142, 0.142 * 54 / 71
    depth = 0.004
    # Chamfered recess: a wider shallow cut, then the deep display pocket.
    kit.cut(body, _box("Bezel", (-sw / 2 - 0.004, T / 2 - 0.0015, -sh / 2 - 0.004), (sw / 2 + 0.004, T, sh / 2 + 0.004), "polymer"))
    kit.cut(body, _box("Pocket", (-sw / 2, T / 2 - 0.0015 - depth, -sh / 2), (sw / 2, T, sh / 2), "polymer"))
    glass = _box("Glass", (-sw / 2, T / 2 - 0.0015 - depth, -sh / 2), (sw / 2, T / 2 - 0.0013 - depth, sh / 2), "screen")
    parts = [body, glass]
    for i in range(3):
        parts.append(_box("SideButton", (W / 2 - 0.0005, -0.004, 0.030 - i * 0.016), (W / 2 + 0.0025, 0.004, 0.038 - i * 0.016), "rubber", bevel=0.0008))
    parts.append(kit.cylinder("Power", (-W / 2 - 0.0025, 0.0, 0.040), (-W / 2 + 0.0005, 0.0, 0.040), 0.004, "red", segments=12))
    for i in range(6):
        parts.append(_box("Grille", (-0.020 + i * 0.008, T / 2 - 0.0012, -H / 2 + 0.006), (-0.017 + i * 0.008, T / 2 + 0.0003, -H / 2 + 0.0095), "rubber"))
    parts.append(kit.cylinder("Camera", (0.0, T / 2 - 0.0012, H / 2 - 0.0065), (0.0, T / 2 + 0.0003, H / 2 - 0.0065), 0.0022, "glass", segments=12))
    parts.append(_box("Led", (W / 2 - 0.016, T / 2 - 0.0012, H / 2 - 0.0075), (W / 2 - 0.010, T / 2 + 0.0003, H / 2 - 0.0055), "green"))
    parts.append(_box("PortCover", (-0.018, -0.004, -H / 2 - 0.002), (0.018, 0.004, -H / 2 + 0.002), "rubber", bevel=0.001))
    # Hand strap across the back.
    pts = [(-0.06, -T / 2, 0.0), (-0.045, -T / 2 - 0.018, 0.0), (0.045, -T / 2 - 0.018, 0.0), (0.06, -T / 2, 0.0)]
    parts.append(kit.strap("HandStrap", pts, 0.035, 0.005, "rubber", across=(0, 0, 1)))
    for s in (-1, 1):
        parts.append(_box("StrapAnchor", (s * 0.062 - 0.006, -T / 2 - 0.004, -0.02), (s * 0.062 + 0.006, -T / 2 + 0.001, 0.02), "steel", bevel=0.001))
    body = kit.join("Tablet", *parts)
    face_y = T / 2 - 0.0013 - depth
    return [body], [("Screen", (0, face_y, 0)), ("ScreenSize", (sw / 2, face_y, sh / 2))]

def _backpack_shell():
    """Low-poly field backpack with a one-piece body (main bag and lid in one shape); every
    detail sits flush on its faces: front pocket with zipper and MOLLE rows, lid straps and
    buckles, side bottle pockets, compression straps, padded back panel, shoulder straps
    that start and end on the back panel, sternum strap and a grab handle."""
    parts = []
    W, D, H = 0.30, 0.17, 0.48
    # Side profile (y = depth, z = height): flat back, slightly bulging front, rounded lid.
    profile = [(-D / 2, 0.0), (D / 2 - 0.01, 0.0), (D / 2, 0.02), (D / 2 + 0.008, 0.20), (D / 2, 0.38),
               (D / 2 + 0.012, 0.40), (D / 2 + 0.010, H - 0.02), (D / 2 - 0.02, H + 0.010), (-D / 2 + 0.02, H + 0.010),
               (-D / 2, H - 0.02)]
    body = kit.prism("Body", profile, W / 2, "olive", bevel=0.022, resolution=2)
    # Lid seam: a shallow groove right round the bag under the lid.
    kit.cut(body, _box("LidSeam", (-W, -D, 0.392), (W, D, 0.398), "olive"))
    parts.append(body)
    F = D / 2 + 0.022            # front face incl. bevel
    S = W / 2                    # side faces (the extrude keeps the width exact)
    Bk = -D / 2 - 0.022          # back face incl. bevel
    for x in (-0.075, 0.075):
        parts.append(_box("LidStrap", (x - 0.012, F + 0.006, 0.300), (x + 0.012, F + 0.011, H + 0.02), "rubber"))
        parts.append(_box("Buckle", (x - 0.017, F + 0.008, 0.330), (x + 0.017, F + 0.018, 0.355), "polymer", bevel=0.002))
    parts.append(_box("Pocket", (-0.110, F - 0.012, 0.050), (0.110, F + 0.045, 0.270), "olive", bevel=0.020))
    parts.append(_box("Zip", (-0.095, F + 0.042, 0.252), (0.095, F + 0.048, 0.256), "rubber"))
    parts.append(_box("Puller", (0.080, F + 0.045, 0.236), (0.086, F + 0.050, 0.254), "steel"))
    for k in range(3):
        z = 0.080 + k * 0.045
        parts.append(_box("Molle", (-0.102, F + 0.041, z), (0.102, F + 0.047, z + 0.020), "rubber"))
    for s in (-1, 1):
        cx = s * (S + 0.018)
        parts.append(kit.cylinder("SidePocket", (cx, 0.0, 0.030), (cx, 0.0, 0.210), 0.032, "olive", segments=12))
        parts.append(kit.cylinder("Bottle", (cx, 0.0, 0.210), (cx, 0.0, 0.265), 0.026, "polymer", segments=12))
        parts.append(kit.cylinder("BottleCap", (cx, 0.0, 0.265), (cx, 0.0, 0.280), 0.014, "polymer", segments=10))
        parts.append(_box("Compression", (s * S - 0.003, -0.05, 0.325), (s * S + 0.004, 0.05, 0.345), "rubber"))
    parts.append(_box("BackPanel", (-W / 2 + 0.02, Bk - 0.022, 0.050), (W / 2 - 0.02, Bk + 0.004, H - 0.050), "rubber", bevel=0.012))
    P = Bk - 0.022               # back panel surface
    for s in (-1, 1):
        x = s * 0.075
        pts = []
        for i in range(12):
            t = i / 11
            pts.append((x + s * 0.010 * math.sin(t * math.pi), P - 0.008 - 0.026 * math.sin(t * math.pi), H - 0.055 - t * 0.34))
        parts.append(kit.strap("Shoulder", pts, 0.056, 0.016, "rubber", across=(1, 0, 0)))
        end = pts[-1]
        parts.append(kit.strap("Webbing", [end, (x + s * 0.035, P - 0.004, 0.090), (s * (W / 2 - 0.02), P + 0.002, 0.060)], 0.022, 0.004, "polymer", across=(1, 0, 0)))
    parts.append(_box("Sternum", (-0.082, P - 0.038, H - 0.20), (0.082, P - 0.032, H - 0.182), "polymer"))
    parts.append(_box("SternumBuckle", (-0.014, P - 0.041, H - 0.205), (0.014, P - 0.029, H - 0.177), "polymer", bevel=0.002))
    parts.append(kit.strap("Handle", [(-0.04, Bk + 0.03, H + 0.028), (-0.025, Bk + 0.03, H + 0.055), (0.025, Bk + 0.03, H + 0.055), (0.04, Bk + 0.03, H + 0.028)],
                           0.025, 0.006, "rubber", across=(0, 1, 0)))
    return [kit.join("Backpack", *parts)]

def backpack():
    """The one-piece backpack in black, with military details: MOLLE webbing on the front,
    sides and lid, stitched seams, a velcro ID patch, D-rings, a drain grommet and olive
    drab accents on the straps' keepers."""
    bag = _backpack_shell()[0]
    _recolor(bag, "olive", "polymer")
    parts = [bag]
    W, D, H = 0.30, 0.17, 0.48
    F = D / 2 + 0.022
    # MOLLE rows on both sides and on the lid.
    for s in (-1, 1):
        x = s * (W / 2 + 0.0015)
        for k in range(4):
            z = 0.06 + k * 0.035
            parts.append(_box("SideMolle", (x - 0.0015, -0.055, z), (x + 0.0015, 0.055, z + 0.018), "rubber"))
            for j in range(4):
                y = -0.050 + j * 0.033
                parts.append(_box("Bartack", (x - 0.002, y, z - 0.001), (x + 0.002, y + 0.004, z + 0.019), "olive"))
    for k in range(2):
        z = 0.41 + k * 0.03
        parts.append(_box("LidMolle", (-0.12, F + 0.010, z), (0.12, F + 0.016, z + 0.016), "rubber"))
    # Stitched seams along the pocket and lid edges.
    for z in (0.052, 0.268):
        for i in range(22):
            x = -0.105 + i * 0.01
            parts.append(_box("Stitch", (x, F + 0.0455, z), (x + 0.005, F + 0.0475, z + 0.0012), "slide"))
    for i in range(28):
        x = -0.135 + i * 0.01
        parts.append(_box("Stitch", (x, F + 0.0115, 0.386), (x + 0.005, F + 0.0135, 0.3872), "slide"))
    # Velcro ID patch on the lid, with a generic stencil.
    parts.append(_box("Velcro", (-0.055, F + 0.009, 0.440), (0.055, F + 0.015, 0.470), "olive"))
    parts.append(kit.text("Stencil", "TAC-01", (0, F + 0.0155, 0.455), 0.014, 0.0004, "polymer", rotation=(math.radians(90), 0, math.radians(180))))
    # D-rings on the shoulder straps and a drain grommet at the bottom.
    back = -D / 2 - 0.044
    for s in (-1, 1):
        parts.append(kit.torus("DRing", (s * 0.075, back - 0.025, 0.30), (1, 0, 0), 0.010, 0.0018, "steel", segments=12, ring=4))
        parts.append(_box("Keeper", (s * 0.075 - 0.030, back - 0.030, 0.20), (s * 0.075 + 0.030, back - 0.022, 0.215), "olive"))
    parts.append(kit.torus("Grommet", (0.0, 0.0, -0.001), (0, 0, 1), 0.008, 0.002, "steel", segments=12, ring=4))
    return [kit.join("Backpack", *parts)]


PREVIEW_AZIMUTH = {"rope": -40, "nvg": 40, "thermal": 40, "ration": 60, "gas_mask": 50, "body_armor": 50, "backpack": 50, "tablet": 120, "stealth": 60, "card": 120, "pal_key": 120, "disc": 120, "medicine": 50}

ITEMS = {
    "cigs": cigs, "scope": binoculars,
    "box_a": lambda: cardboard("A"), "box_b": lambda: cardboard("B"), "box_c": lambda: cardboard("C"),
    "nvg": lambda: goggles(False), "thermal": lambda: goggles(True), "gas_mask": gas_mask, "body_armor": body_armor,
    "ketchup": ketchup, "stealth": stealth, "bandana": bandana, "camera": camera, "ration": ration,
    "medicine": medicine, "diazepam": diazepam, "pal_key": lambda: keycard("blue", notch=True), "card": lambda: keycard("white"),
    "time_bomb": time_bomb, "mine_detector": mine_detector, "disc": disc, "rope": rope, "handkerchief": handkerchief,
    "suppressor": suppressor, "tablet": tablet, "backpack": backpack,
}

wanted = [a for a in sys.argv[sys.argv.index("--") + 2:] if not a.startswith("--")] if "--" in sys.argv else []
for name, build in ITEMS.items():
    if wanted and name not in wanted:
        continue
    kit.reset()
    root = kit.empty(name.upper(), size=0.05)
    result = build()
    parts, markers = (result if isinstance(result, tuple) else (result, []))
    for part in parts:
        kit.parent(part, root)
    for marker, at in markers:
        kit.empty(marker, at, root)
    kit.finish("vr_item_" + name, out_dir, previews=[("view", dict(distance=None, azimuth=PREVIEW_AZIMUTH.get(name, -60), elevation=20))])
