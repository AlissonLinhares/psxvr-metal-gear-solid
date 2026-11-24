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
    parts.append(kit.cylinder("AdjustKnob", (-0.016, 0.006, 0.050), (0.016, 0.006, 0.050), 0.006, "rubber", segments=28))
    for x in (-0.0135, 0.0135):
        _knurl(parts, "AdjustRib", (x, 0.006, 0.050), "x", 0.006, 0.004, 18, "polymer", 0.0006)
    parts += [_box("RailTooth", (-0.0070, 0.0115, 0.026 + k * 0.0048), (0.0070, 0.0130, 0.0284 + k * 0.0048), "slide", bevel=0.0004) for k in range(8)]
    parts += [_box("ShoeGroove", (s * 0.0222 - 0.0005, -0.0180, 0.0645), (s * 0.0222 + 0.0005, 0.0020, 0.0675), "bore") for s in (-1, 1)]
    parts += [kit.cylinder("ShoeScrew", (x, -0.008, 0.0715), (x, -0.008, 0.0728), 0.0024, "steel", segments=16) for x in (-0.013, 0.013)]
    parts.append(_box("FlipArm", (-0.008, 0.008, 0.010), (0.008, 0.040, 0.026), "polymer", bevel=0.002))
    parts.append(kit.cylinder("Pivot", (-0.012, 0.010, 0.018), (0.012, 0.010, 0.018), 0.005, "steel", segments=24))
    parts.append(kit.cylinder("Release", (0.010, 0.028, 0.020), (0.018, 0.028, 0.020), 0.004, "steel", segments=20))

def _stack(name, sections, color, corner=6):
    """Closed loft of rounded rectangles: sections = [(half x, half y, corner radius, z), ...]."""
    mesh = bpy.data.meshes.new(name)
    bm = bmesh.new()
    rings = []
    for hx, hy, r, z in sections:
        ring = []
        for k, (sx, sy) in enumerate(((1, 1), (-1, 1), (-1, -1), (1, -1))):
            for i in range(corner + 1):
                a = math.pi / 2 * (k + i / corner)
                ring.append(bm.verts.new((sx * (hx - r) + math.cos(a) * r, sy * (hy - r) + math.sin(a) * r, z)))
        rings.append(ring)
    n = len(rings[0])
    for a, b in zip(rings, rings[1:]):
        for i in range(n):
            bm.faces.new((a[i], a[(i + 1) % n], b[(i + 1) % n], b[i]))
    bm.faces.new(list(reversed(rings[0])))
    bm.faces.new(rings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    return kit.paint(obj, color)

def _knurl(parts, name, centre, axis, radius, length, count, color, size=0.0009):
    """Ribs around a cylinder: centre = middle of the band, axis = 'x', 'y' or 'z'."""
    k = "xyz".index(axis)
    others = [i for i in range(3) if i != k]
    for n in range(count):
        a = 2 * math.pi * n / count
        p, q = list(centre), list(centre)
        for point, sign in ((p, -1), (q, 1)):
            point[k] += sign * length / 2
            point[others[0]] += math.cos(a) * radius
            point[others[1]] += math.sin(a) * radius
        parts.append(kit.cylinder(name, tuple(p), tuple(q), size, color, segments=4))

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
    """Military binoculars: rubber-armoured barrels, recessed coated lenses, ribbed eyecups, two
    hinge bridges and a focus wheel."""
    def barrel(name, profile, x, color):
        obj = kit.lathe(name, profile, color, segments=40)
        obj.data.transform(Matrix.Translation((x, 0, 0)) @ Matrix.Rotation(math.radians(-90), 4, 'X'))
        return obj
    parts = []
    for side in (-1, 1):
        x = side * 0.032
        parts.append(barrel("Barrel", [(0.0, -0.0500), (0.0165, -0.0500), (0.0180, -0.0470), (0.0200, -0.0380), (0.0200, 0.0180), (0.0208, 0.0260), (0.0232, 0.0540), (0.0240, 0.0580),
                                       (0.0240, 0.0740), (0.0232, 0.0750), (0.0212, 0.0750), (0.0206, 0.0740), (0.0206, 0.0690), (0.0, 0.0690)], x, "polymer"))
        parts += [kit.cylinder("Lens", (x, 0.0688, 0), (x, 0.0697, 0), 0.0204, "glass", segments=36), kit.torus("LensRing", (x, 0.0700, 0), (0, 1, 0), 0.0200, 0.0008, "slide", segments=36, ring=6)]
        # Rubber armour: ribs around the barrel, bumper at the front.
        parts += [kit.torus("ArmourRib", (x, y, 0), (0, 1, 0), 0.0200, 0.0009, "rubber", segments=40, ring=6) for y in (-0.030, -0.025, -0.020, -0.015, 0.008, 0.013)]
        parts += [kit.torus("Bumper", (x, y, 0), (0, 1, 0), 0.0236, 0.0011, "rubber", segments=40, ring=6) for y in (0.060, 0.073)]
        for k in range(10):     # grip pads on the outer side
            a = math.radians(-54 + k * 12)
            c, t = side * math.cos(a) * 0.0203, math.sin(a) * 0.0203
            parts.append(kit.cylinder("GripRib", (x + c, -0.0100, t), (x + c, 0.0040, t), 0.0009, "rubber", segments=6))
        # Eyepiece: diopter ring with ribs, soft cup, recessed lens.
        parts.append(barrel("Eyepiece", [(0.0, -0.0585), (0.0148, -0.0585), (0.0148, -0.0500), (0.0, -0.0500)], x, "slide"))
        for k in range(24):
            a = 2 * math.pi * k / 24
            parts.append(kit.cylinder("DiopterRib", (x + math.cos(a) * 0.0149, -0.0575, math.sin(a) * 0.0149), (x + math.cos(a) * 0.0149, -0.0515, math.sin(a) * 0.0149), 0.0008, "slide", segments=4))
        parts.append(barrel("Eyecup", [(0.0, -0.0640), (0.0100, -0.0640), (0.0118, -0.0690), (0.0140, -0.0700), (0.0158, -0.0690), (0.0158, -0.0640), (0.0150, -0.0580), (0.0, -0.0580)], x, "rubber"))
        parts.append(kit.cylinder("EyeLens", (x, -0.0646, 0), (x, -0.0638, 0), 0.0098, "glass", segments=28))
        parts.append(kit.torus("StrapLug", (side * 0.0525, -0.0360, 0.0060), (0, 1, 0), 0.0034, 0.0010, "steel", segments=18, ring=6))
        # Hinge bridges reach from each barrel to the centre bar.
        for y0, y1 in ((-0.034, -0.022), (0.022, 0.038)):
            lo, hi = sorted((side * 0.004, side * 0.020))
            parts.append(_box("Bridge", (lo, y0, -0.0060), (hi, y1, 0.0070), "polymer", bevel=0.0025))
    parts += [kit.cylinder("Hinge", (0, -0.0380, 0), (0, 0.0420, 0), 0.0072, "slide", segments=28), kit.cylinder("HingeCap", (0, 0.0420, 0), (0, 0.0455, 0), 0.0080, "polymer", segments=28, cap_radius=0.0066),
              kit.cylinder("HingeScrew", (0, 0.0450, 0), (0, 0.0462, 0), 0.0036, "steel", segments=6), kit.cylinder("FocusShaft", (0, -0.0480, 0.0020), (0, -0.0360, 0.0020), 0.0050, "steel", segments=20),
              kit.cylinder("Focus", (0, -0.0180, 0.0040), (0, 0.0020, 0.0040), 0.0112, "rubber", segments=36)]
    for k in range(26):
        a = 2 * math.pi * k / 26
        parts.append(kit.cylinder("FocusRib", (math.cos(a) * 0.0112, -0.0165, 0.0040 + math.sin(a) * 0.0112), (math.cos(a) * 0.0112, 0.0005, 0.0040 + math.sin(a) * 0.0112), 0.0009, "polymer", segments=4))
    for k in range(5):      # interpupillary scale
        parts.append(_box("Scale", (-0.0045 + k * 0.0022, -0.0300, 0.0071), (-0.0040 + k * 0.0022, -0.0260, 0.0074), "white"))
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
    """Compact film camera: metal top plate, textured grip, ribbed lens, flash, finder, film back."""
    cyl, box = kit.cylinder, _box
    parts = [box("Body", (-0.060, -0.018, 0.0), (0.060, 0.018, 0.058), "polymer", bevel=0.005),
             box("TopPlate", (-0.060, -0.017, 0.055), (0.060, 0.017, 0.070), "aluminium", bevel=0.004),
             box("BottomPlate", (-0.058, -0.0165, -0.0008), (0.058, 0.0165, 0.005), "slide", bevel=0.002)]
    # Leather front and back, finger grip with ribs, thumb rest.
    parts.append(box("SkinFront", (-0.056, 0.0170, 0.008), (0.056, 0.0188, 0.053), "rubber", bevel=0.0008))
    parts.append(box("SkinBack", (-0.056, -0.0188, 0.008), (0.056, -0.0170, 0.053), "rubber", bevel=0.0008))
    parts.append(box("Grip", (0.040, 0.0170, 0.009), (0.055, 0.0235, 0.052), "rubber", bevel=0.0025))
    parts += [box("GripRib", (0.0405, 0.0230, 0.014 + k * 0.006), (0.0545, 0.0243, 0.0165 + k * 0.006), "polymer", bevel=0.0005) for k in range(6)]
    parts.append(box("ThumbRest", (0.040, -0.0215, 0.020), (0.052, -0.0180, 0.046), "rubber", bevel=0.0015))
    # Lens: mount, focus ring and aperture ring with ribs, front element.
    for y0, y1, r, color in ((0.017, 0.022, 0.0285, "aluminium"), (0.022, 0.030, 0.0250, "polymer"), (0.030, 0.043, 0.0262, "polymer"), (0.043, 0.0445, 0.0240, "steel"), (0.0445, 0.053, 0.0255, "polymer")):
        parts.append(cyl("LensRing", (0, y0, 0.032), (0, y1, 0.032), r, color, segments=40))
    for k in range(40):
        a = 2 * math.pi * k / 40
        c, s = math.cos(a) * 0.0262, math.sin(a) * 0.0262
        parts.append(cyl("FocusRib", (c, 0.0315, 0.032 + s), (c, 0.0415, 0.032 + s), 0.0009, "rubber", segments=4))
    for k, color in enumerate(("white", "white", "red", "white", "white")):
        a = math.radians(62 + k * 14)
        parts.append(box("LensMark", (math.cos(a) * 0.0251 - 0.0006, 0.0250, 0.032 + math.sin(a) * 0.0251 - 0.0006), (math.cos(a) * 0.0251 + 0.0006, 0.0285, 0.032 + math.sin(a) * 0.0251 + 0.0006), color))
    parts += [kit.torus("LensLip", (0, 0.0530, 0.032), (0, 1, 0), 0.0238, 0.0020, "polymer", segments=40, ring=8),
              cyl("LensInner", (0, 0.0528, 0.032), (0, 0.0534, 0.032), 0.0220, "slide", segments=36),
              cyl("Glass", (0, 0.0532, 0.032), (0, 0.0540, 0.032), 0.0165, "glass", segments=32),
              cyl("GlassInner", (0, 0.0538, 0.032), (0, 0.0543, 0.032), 0.0070, "bore", segments=24)]
    # Front windows: flash, finder, light meter, timer lamp.
    parts += [box("FlashFrame", (-0.054, 0.0160, 0.0560), (-0.026, 0.0182, 0.0685), "slide", bevel=0.0008), box("Flash", (-0.052, 0.0178, 0.0580), (-0.028, 0.0188, 0.0665), "white")]
    parts += [box("FlashLine", (-0.0515 + k * 0.004, 0.0186, 0.0585), (-0.0510 + k * 0.004, 0.0190, 0.0660), "aluminium") for k in range(6)]
    parts += [box("FinderFrame", (-0.014, 0.0160, 0.0570), (0.014, 0.0182, 0.0690), "slide", bevel=0.0008), box("FinderGlass", (-0.011, 0.0178, 0.0590), (0.011, 0.0187, 0.0670), "glass"),
              cyl("Meter", (0.026, 0.0165, 0.0625), (0.026, 0.0182, 0.0625), 0.0042, "glass", segments=20), cyl("TimerLamp", (0.038, 0.0165, 0.0625), (0.038, 0.0180, 0.0625), 0.0024, "red", segments=16)]
    # Top: shutter, advance dial, rewind knob, flash shoe.
    parts += [cyl("ShutterBase", (0.040, 0.002, 0.069), (0.040, 0.002, 0.0725), 0.0085, "slide", segments=28), cyl("Shutter", (0.040, 0.002, 0.0720), (0.040, 0.002, 0.0770), 0.0055, "steel", segments=24)]
    for x, r in ((0.022, 0.0075), (-0.046, 0.0085)):
        parts.append(cyl("Dial", (x, -0.003, 0.069), (x, -0.003, 0.0750), r, "slide", segments=28))
        for k in range(20):
            a = 2 * math.pi * k / 20
            parts.append(cyl("DialRib", (x + math.cos(a) * r, -0.003 + math.sin(a) * r, 0.0705), (x + math.cos(a) * r, -0.003 + math.sin(a) * r, 0.0745), 0.0007, "slide", segments=4))
        parts.append(cyl("DialFace", (x, -0.003, 0.0748), (x, -0.003, 0.0753), r * 0.65, "aluminium", segments=24))
    parts += [box("Shoe", (-0.010, -0.010, 0.0695), (0.010, 0.010, 0.0712), "slide"), box("ShoeL", (-0.010, -0.010, 0.0710), (-0.0075, 0.010, 0.0738), "steel"), box("ShoeR", (0.0075, -0.010, 0.0710), (0.010, 0.010, 0.0738), "steel")]
    # Back: eyepiece, film window, door seam, screws; side strap lugs.
    parts += [box("Eyepiece", (-0.013, -0.0215, 0.0560), (0.013, -0.0165, 0.0690), "rubber", bevel=0.0015), box("EyeGlass", (-0.0085, -0.0222, 0.0590), (0.0085, -0.0212, 0.0665), "glass"),
              box("FilmFrame", (-0.040, -0.0196, 0.018), (-0.018, -0.0184, 0.044), "slide", bevel=0.0005), box("FilmWindow", (-0.0375, -0.0201, 0.021), (-0.0205, -0.0192, 0.041), "glass"),
              box("DoorSeam", (0.0335, -0.0192, 0.006), (0.0343, -0.0180, 0.054), "bore"), box("DoorLatch", (0.0590, -0.008, 0.024), (0.0612, 0.004, 0.042), "steel", bevel=0.0006)]
    for side in (-1, 1):
        parts.append(kit.torus("StrapLug", (side * 0.0615, 0.004, 0.0600), (0, 1, 0), 0.0032, 0.0009, "steel", segments=18, ring=6))
        parts += [cyl("Screw", (side * 0.050, side_y, 0.0100), (side * 0.050, side_y * 1.04, 0.0100), 0.0015, "steel", segments=12) for side_y in (-0.0185,)]
    parts.append(cyl("Tripod", (0, 0, -0.0004), (0, 0, -0.0012), 0.0050, "steel", segments=20))
    return [kit.join("Camera", *parts)]

def time_bomb():
    """Prop time bomb: capped charge with straps, and a timer box with a lit display, buttons,
    warning stripes and looped wires."""
    C, R = 0.025, 0.025
    profile = [(0.0, -0.0900), (0.0200, -0.0900), (0.0235, -0.0885), (0.0240, -0.0800), (0.0232, -0.0790), (0.0232, -0.0760), (0.0243, -0.0750),
               (0.0243, 0.0750), (0.0232, 0.0760), (0.0232, 0.0790), (0.0240, 0.0800), (0.0235, 0.0885), (0.0200, 0.0900), (0.0, 0.0900)]
    charge = kit.lathe("Charge", profile, "explosive", segments=40)
    charge.data.transform(Matrix.Translation((0, 0, C)) @ Matrix.Rotation(math.radians(90), 4, 'Y'))
    parts = [charge]
    for side in (-1, 1):
        x = side * 0.0800
        parts.append(kit.cylinder("EndCap", (x, 0, C), (side * 0.0892, 0, C), R, "slide", segments=40, cap_radius=0.0235))
        for k in range(28):
            a = 2 * math.pi * k / 28
            parts.append(kit.cylinder("CapRib", (x + side * 0.0010, math.cos(a) * 0.0248, C + math.sin(a) * 0.0248), (x + side * 0.0070, math.cos(a) * 0.0242, C + math.sin(a) * 0.0242), 0.0009, "slide", segments=4))
        parts.append(kit.cylinder("EndPlug", (side * 0.0885, 0, C), (side * 0.0905, 0, C), 0.0095, "steel", segments=6))
        # Strap with a buckle in front.
        x0 = side * 0.050
        parts.append(kit.cylinder("Strap", (x0 - 0.0090, 0, C), (x0 + 0.0090, 0, C), R + 0.0004, "rubber", segments=40))
        for edge in (-0.0078, 0.0078):
            parts.append(kit.torus("StrapEdge", (x0 + edge, 0, C), (1, 0, 0), R + 0.0003, 0.0007, "polymer", segments=40, ring=6))
        parts.append(_box("Buckle", (x0 - 0.0105, R - 0.0020, C - 0.0075), (x0 + 0.0105, R + 0.0030, C + 0.0075), "steel", bevel=0.0012))
        parts.append(_box("BuckleGap", (x0 - 0.0072, R + 0.0020, C - 0.0045), (x0 + 0.0072, R + 0.0034, C + 0.0045), "bore"))
    parts += [_box("Stripe", (x - 0.0015, -0.0005, C - R - 0.0002), (x + 0.0015, 0.0005, C - R + 0.0010), "warning") for x in (-0.02, 0.0, 0.02)]
    # Timer: saddle, case, display with a fixed reading, keys, lamps, screws.
    parts += [_stack("Saddle", [(0.0330, 0.0170, 0.003, 0.0420), (0.0345, 0.0160, 0.003, 0.0500)], "slide"),
              _stack("Timer", [(0.0360, 0.0160, 0.004, 0.0475), (0.0375, 0.0175, 0.004, 0.0490), (0.0375, 0.0175, 0.004, 0.0660), (0.0355, 0.0155, 0.004, 0.0690)], "polymer"),
              _box("DisplayFrame", (-0.0265, -0.0035, 0.0685), (0.0150, 0.0130, 0.0700), "slide", bevel=0.0006), _box("Display", (-0.0245, -0.0018, 0.0698), (0.0130, 0.0113, 0.0704), "bore")]
    parts.append(kit.text("Reading", "05:00", (-0.0058, 0.0048, 0.0705), 0.0115, 0.0002, "red", rotation=(0, 0, 0)))
    for k in range(4):
        parts.append(_box("Key", (-0.0255 + k * 0.0105, -0.0128, 0.0685), (-0.0180 + k * 0.0105, -0.0068, 0.0706), "red" if k == 3 else "rubber", bevel=0.0007))
    for k, color in enumerate(("red", "warning", "green")):
        parts.append(kit.sphere("Lamp", (0.0230, 0.0100 - k * 0.0070, 0.0690), 0.0021, color, segments=14, rings=8))
    for x, y in ((-0.0320, -0.0120), (-0.0320, 0.0120), (0.0320, -0.0120), (0.0320, 0.0120)):
        parts.append(kit.cylinder("Screw", (x, y, 0.0680), (x, y, 0.0698), 0.0018, "steel", segments=14))
    # Wires from the case into the end caps, in smooth loops, with terminals.
    for side, color, y in ((-1, "red", 0.0100), (-1, "warning", -0.0040), (1, "blue", 0.0080), (1, "green", -0.0060)):
        pts = kit.curve((side * 0.0368, y, 0.0580), (side * 0.0640, y * 1.4, 0.0700), (side * 0.0745, y * 0.9, 0.0475), 8)
        parts.append(kit.tube("Wire", pts, 0.0013, color))
        parts.append(kit.cylinder("Terminal", (side * 0.0360, y, 0.0580), (side * 0.0395, y, 0.0585), 0.0022, "brass", segments=14))
        end = pts[-1]
        parts.append(kit.cylinder("Terminal", (end[0], end[1], end[2] + 0.0010), (end[0], end[1], end[2] - 0.0030), 0.0022, "brass", segments=14))
    return [kit.join("TimeBomb", *parts)]

def suppressor():
    return [kit.join("Suppressor", *kit.suppressor(0.0, thread=True))]

def diazepam():
    """One capsule (two-tone, 2 cm), held between the fingers and brought to the mouth."""
    R, L = 0.0035, 0.005
    # Cap slides over the narrower base: a small lip where they meet.
    dome = [(math.sin(math.radians(a)), math.cos(math.radians(a))) for a in range(0, 91, 10)]
    cap = [(r * R, L + z * R) for r, z in dome] + [(R, 0.0002), (R - 0.00008, 0.0), (0.0, 0.0)]
    base = [(r * (R - 0.00015), -L - z * R) for r, z in dome] + [(R - 0.00015, 0.0006), (0.0, 0.0006)]
    a = kit.lathe("CapB", cap, "warning", segments=36)
    b = kit.lathe("CapA", base, "white", segments=36)
    groove = [kit.torus("Groove", (0, 0, 0.0012), (0, 0, 1), R - 0.00002, 0.00009, "warning", segments=36, ring=6)]
    parts = [a, b, *groove]
    for obj in parts:
        obj.data.transform(Matrix.Rotation(math.radians(-90), 4, 'X'))
    parts += [_box("Imprint", (-0.0006, y, 0.00325), (0.0006, y + 0.0004, 0.00338), "polymer") for y in (-0.0038, -0.0030)]
    return [kit.join("Diazepam", *parts)]

def bandana():
    """Bandana rolled up like a red bandage: a real spiral of cloth seen from both ends, hemmed
    edges and a loose end with frayed threads."""
    CY, CZ, HALF = 0.018, -0.032, 0.031     # axis along X, centre of the roll, half width
    R0, R1, TURNS = 0.0055, 0.0260, 7
    path = []
    steps = TURNS * 36
    start = -math.pi / 2 - TURNS * 2 * math.pi      # ends at the bottom, heading forwards
    for k in range(steps + 1):
        t = k / steps
        a = start + t * TURNS * 2 * math.pi
        r = R0 + (R1 - R0) * t
        path.append((CY + math.cos(a) * r, CZ + math.sin(a) * r))
    y0, z0 = path[-1]
    for k in range(1, 31):      # loose end: leaves the roll, dips and curls up a little
        t = k / 30
        path.append((y0 + 0.095 * t, z0 - 0.016 * math.sin(t * math.pi * 0.9) + 0.010 * t ** 3 + 0.0035 * math.sin(t * 9.0) * t))
    n = len(path) - 1

    def fn(u, v):
        k = min(max(u, 0.0), 1.0) * n
        a, b = int(k), min(int(k) + 1, n)
        f = k - a
        y, z = (path[a][m] + (path[b][m] - path[a][m]) * f for m in (0, 1))
        wrap = k / (steps / TURNS)
        jitter = 0.0007 * math.sin(wrap * 2.1) + 0.0004 * math.sin(k * 0.31)     # layers never line up exactly
        tail = max(0.0, (k - steps) / (n - steps))
        x = (v - 0.5) * 2 * (HALF - 0.004 * tail) + jitter
        crease = 0.0004 * math.sin(v * 17.0 + k * 0.05) * (0.4 + tail * 3.0)
        return (x, y, z + crease)
    parts = [kit.sheet("Roll", n, 6, fn, "red", thickness=0.0019)]
    core = kit.cylinder("Core", (-HALF + 0.002, CY, CZ), (HALF - 0.002, CY, CZ), R0 - 0.0006, "red", segments=24)
    parts.append(core)
    for v in (0.006, 0.994):    # rolled hems along both edges, all the way through the spiral
        parts.append(kit.tube("Hem", [fn(k / n, v) for k in range(0, n + 1, 2)], 0.00115, "red"))
    for k in range(16):         # frayed end
        x, y, z = fn(1.0, 0.04 + 0.92 * k / 15)
        parts.append(kit.tube("Thread", [(x, y - 0.001, z), (x + 0.0012 * ((k * 7) % 5 - 2), y + 0.004 + 0.0022 * (k % 3), z - 0.0012)], 0.00045, "red"))
    return [kit.join("Bandana", *parts)]

def ketchup():
    """Glass ketchup bottle: faceted lower body, rounded shoulder, long neck, ribbed screw cap
    with a seal ring, wrap-around paper label and neck label."""
    profile = [(0.000, 0.003), (0.022, 0.003), (0.026, 0.000), (0.030, 0.000), (0.0332, 0.003), (0.0340, 0.008), (0.0340, 0.036), (0.0334, 0.0375), (0.0334, 0.0975), (0.0340, 0.0990),
               (0.0340, 0.106), (0.0330, 0.116), (0.0305, 0.127), (0.0260, 0.139), (0.0215, 0.151), (0.0180, 0.163), (0.0158, 0.176), (0.0147, 0.190), (0.0145, 0.200), (0.0150, 0.2035),
               (0.0165, 0.2045), (0.0165, 0.2070), (0.0150, 0.2080), (0.0, 0.2080)]
    parts = [kit.lathe("Bottle", profile, "red", segments=48)]
    for k in range(16):         # moulded flutes around the base and shoulder
        a = 2 * math.pi * k / 16
        c, t = math.cos(a), math.sin(a)
        parts.append(kit.cylinder("Flute", (c * 0.0338, t * 0.0338, 0.009), (c * 0.0338, t * 0.0338, 0.034), 0.0011, "red", segments=6))
        parts.append(kit.cylinder("Flute", (c * 0.0300, t * 0.0300, 0.1280), (c * 0.0190, t * 0.0190, 0.1590), 0.0011, "red", segments=6))
    parts.append(kit.lathe("Cap", [(0.0, 0.2075), (0.0166, 0.2075), (0.0172, 0.2082), (0.0172, 0.2280), (0.0164, 0.2305), (0.0148, 0.2320), (0.0, 0.2320)], "white", segments=40))
    _knurl(parts, "CapRib", (0, 0, 0.2190), "z", 0.0170, 0.0170, 36, "white", 0.0009)
    parts.append(kit.lathe("SealRing", [(0.0150, 0.2040), (0.0174, 0.2040), (0.0174, 0.2068), (0.0150, 0.2068)], "white", segments=40))
    parts.append(kit.lathe("Label", [(0.0330, 0.0395), (0.03440, 0.0395), (0.03440, 0.0955), (0.0330, 0.0955)], "white", segments=48))
    for z0, z1, color in ((0.0405, 0.0425, "red"), (0.0450, 0.0485, "warning"), (0.0865, 0.0900, "warning"), (0.0925, 0.0945, "red"), (0.0520, 0.0526, "green"), (0.0824, 0.0830, "green")):
        parts.append(kit.lathe("Stripe", [(0.0335, z0), (0.03452, z0), (0.03452, z1), (0.0335, z1)], color, segments=48))
    parts.append(kit.lathe("NeckLabel", [(0.0150, 0.1700), (0.01735, 0.1700), (0.0152, 0.1880), (0.0140, 0.1880)], "warning", segments=40))

    def wrapped(word, size, z, turn):
        text = kit.text("Word", word, (0, 0, 0), size, 0.0003, "red", rotation=(math.radians(90), 0, 0))
        for v in text.data.vertices:
            a = v.co.x / 0.0346 + turn
            r = 0.0347 - v.co.y
            v.co.x, v.co.y = math.sin(a) * r, -math.cos(a) * r
            v.co.z += z
        return text
    parts += [wrapped("KETCHUP", 0.0125, 0.0675, turn) for turn in (0.0, math.pi)]
    # A simple tomato on each side between the words.
    for s in (-1, 1):
        parts.append(kit.sphere("Tomato", (s * 0.0333, 0, 0.0655), 0.0075, "red", segments=24, rings=14, scale=(0.35, 1, 0.9)))
        for k in range(5):
            a = math.radians(50 + k * 20)
            parts.append(kit.cylinder("Leaf", (s * 0.0352, 0, 0.0718), (s * 0.0352, math.cos(a) * 0.0055, 0.0718 + math.sin(a) * 0.0040 - 0.001), 0.0009, "green", segments=6))
    return [kit.join("Ketchup", *parts)]

def ration():
    """Field ration: a yellow tin with rounded corners, rolled seams, pressed ribs, a recessed
    pull-ring lid and a dark label that wraps the can."""
    X, Y, R = 0.0550, 0.0250, 0.0110
    sections = [(X - 0.002, Y - 0.002, R - 0.002, 0.0008), (X + 0.0005, Y + 0.0005, R, 0.0), (X + 0.0015, Y + 0.0015, R + 0.001, 0.0008), (X + 0.0015, Y + 0.0015, R + 0.001, 0.0030), (X, Y, R, 0.0040)]
    for z in (0.0085, 0.0130, 0.0570, 0.0615):       # pressed ribs
        sections += [(X, Y, R, z - 0.0016), (X + 0.0007, Y + 0.0007, R, z - 0.0007), (X + 0.0007, Y + 0.0007, R, z + 0.0007), (X, Y, R, z + 0.0016)]
    sections += [(X, Y, R, 0.0680)]
    parts = [_stack("Tin", sections, "warning")]
    parts.append(_stack("RolledSeam", [(X, Y, R, 0.0675), (X + 0.0018, Y + 0.0018, R + 0.001, 0.0688), (X + 0.0022, Y + 0.0022, R + 0.0013, 0.0715), (X + 0.0018, Y + 0.0018, R + 0.001, 0.0742), (X + 0.0006, Y + 0.0006, R, 0.0750), (X - 0.0010, Y - 0.0010, R - 0.001, 0.0742), (X - 0.0014, Y - 0.0014, R - 0.001, 0.0725)], "aluminium"))
    parts.append(_stack("Lid", [(X - 0.0012, Y - 0.0012, R - 0.001, 0.0718), (X - 0.0012, Y - 0.0012, R - 0.001, 0.0730), (X - 0.0040, Y - 0.0040, R - 0.003, 0.0730), (X - 0.0050, Y - 0.0050, R - 0.004, 0.0737), (X - 0.0080, Y - 0.0080, R - 0.005, 0.0737), (X - 0.0090, Y - 0.0090, R - 0.006, 0.0731)], "warning"))
    # Rivet, tab and pull ring lying on the lid; the score line around it.
    parts += [kit.cylinder("Rivet", (0.014, 0, 0.0725), (0.014, 0, 0.0752), 0.0032, "aluminium", segments=24, cap_radius=0.0026),
              _box("Tab", (0.011, -0.0042, 0.0742), (0.026, 0.0042, 0.0752), "steel", bevel=0.0004), kit.cylinder("TabNose", (0.011, 0, 0.0742), (0.011, 0, 0.0752), 0.0042, "steel", segments=20),
              kit.torus("PullRing", (0.0335, 0.0, 0.0757), (0, 0, 1), 0.0092, 0.0014, "steel", segments=36, ring=8), _box("Punch", (-0.030, -0.0012, 0.0729), (-0.010, 0.0012, 0.0735), "aluminium")]
    # Label sleeve, its borders and the stencilled word on both long sides.
    parts.append(_stack("Label", [(X + 0.0004, Y + 0.0004, R, 0.0180), (X + 0.0004, Y + 0.0004, R, 0.0520)], "polymer"))
    for z in (0.0205, 0.0485):
        parts.append(_stack("LabelLine", [(X + 0.0006, Y + 0.0006, R, z), (X + 0.0006, Y + 0.0006, R, z + 0.0009)], "warning"))
    parts.append(kit.text("Word", "RATION", (0, Y + 0.0006, 0.0350), 0.017, 0.0003, "warning", rotation=(math.radians(90), 0, math.radians(180))))
    parts.append(kit.text("WordB", "RATION", (0, -Y - 0.0006, 0.0350), 0.017, 0.0003, "warning", rotation=(math.radians(90), 0, 0)))
    for side in (-1, 1):       # plain data block on the short ends
        for k, half in enumerate((0.011, 0.009, 0.011, 0.006)):
            z = 0.0430 - k * 0.0050
            parts.append(_box("DataLine", (side * (X + 0.0005) - 0.0002, -half, z), (side * (X + 0.0005) + 0.0002, half, z + 0.0018), "warning"))
    return [kit.join("Ration", *parts)]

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

    def at(u, v, lift):
        x, y, z = drape(u, v)
        return (x, y, z + lift)
    edge = [(k / 40, 0.006) for k in range(41)] + [(0.994, k / 40) for k in range(41)] + [(1 - k / 40, 0.994) for k in range(41)] + [(0.006, 1 - k / 40) for k in range(41)]
    parts.append(kit.tube("Hem", [at(u, v, 0.0006) for u, v in edge], 0.0011, "white"))
    for k in range(40):             # blue stitches inside the hem
        a, b = 0.03 + 0.94 * k / 40, 0.03 + 0.94 * (k + 0.5) / 40
        for p, q in (((a, 0.024), (b, 0.024)), ((a, 0.976), (b, 0.976)), ((0.024, a), (0.024, b)), ((0.976, a), (0.976, b))):
            parts.append(kit.tube("Stitch", [at(*p, 0.0010), at(*q, 0.0010)], 0.0004, "blue"))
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
    hub_ring = kit.cylinder("HubRing", (0, -T / 2 + 0.0025, H / 2), (0, -T / 2 + 0.0045, H / 2), 0.012, "polymer", segments=36)
    cy = -T / 2 + 0.0045
    cd = kit.cylinder("Disc", (0, cy, H / 2), (0, cy + 0.0012, H / 2), 0.060, "aluminium", segments=72)
    kit.cut(cd, kit.cylinder("Hole", (0, cy - 0.01, H / 2), (0, cy + 0.01, H / 2), 0.0075, "aluminium", segments=32))
    for poly in cd.data.polygons:
        poly.use_smooth = False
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
    # Case details: hub teeth, data rings, rim, finger notches, hinge pins and lid tabs.
    for k in range(10):
        a = 2 * math.pi * k / 10
        parts.append(kit.cylinder("HubTooth", (math.cos(a) * 0.0052, cy - 0.001, H / 2 + math.sin(a) * 0.0052), (math.cos(a) * 0.0052, cy + 0.0026, H / 2 + math.sin(a) * 0.0052), 0.0012, "polymer", segments=10))
    for r, w, color in ((0.0590, 0.0005, "slide"), (0.0180, 0.0004, "slide"), (0.0135, 0.0003, "slide")):
        parts.append(kit.torus("DataRing", (0, face - 0.0001, H / 2), (0, 1, 0), r, w, color, segments=64, ring=5))
    for z0, z1 in ((0.0, 0.0028), (H - 0.0028, H)):
        for x in (-0.034, 0.034):
            parts.append(_box("LidTab", (x - 0.0090, T / 2 - 0.0026, z0), (x + 0.0090, T / 2 - 0.0008, z1 + (0.0020 if z0 == 0.0 else 0.0) - (0.0)), "glass", bevel=0.0004))
        parts.append(kit.cylinder("HingePin", (-W / 2 - 0.0005, 0.0015, z0 + 0.0004), (-W / 2 - 0.0005, 0.0015, z1 - 0.0004), 0.0020, "polymer", segments=16))
    parts += [_box("SpineRib", (-W / 2 - 0.0043, -0.0030, 0.006 + k * 0.0062), (-W / 2 - 0.0037, 0.0030, 0.0085 + k * 0.0062), "slide") for k in range(18)]
    parts += [_box("ChipLeg", (x, face - 0.0002, H / 2 - 0.0050 + k * 0.0024), (x + 0.0016, face + 0.0004, H / 2 - 0.0042 + k * 0.0024), "aluminium") for x in (0.0226, 0.0358) for k in range(5)]
    for side in (-1, 1):
        parts.append(_box("BackBorder", (-W / 2 + 0.005, -T / 2 - 0.0009, H / 2 + side * 0.054 - 0.0008), (W / 2 - 0.005, -T / 2 - 0.0004, H / 2 + side * 0.054 + 0.0008), "green"))
    return [kit.join("Disc", *parts)]

def keycard(color, notch=False):
    """Level card: CARD KEY LV1, contact chip and a black magnetic stripe across the front.
    PAL card: printed-circuit look (traces, pads, black chips) with a black bar on the left."""
    card = _stack("Card", [(0.0425, 0.0267, 0.0030, -0.0004), (0.0428, 0.0270, 0.0032, -0.0002), (0.0428, 0.0270, 0.0032, 0.0002), (0.0425, 0.0267, 0.0030, 0.0004)], color)
    card.data.transform(Matrix.Translation((0, 0, 0.027)) @ Matrix.Rotation(math.radians(90), 4, 'X'))
    if notch:
        kit.cut(card, _box("Notch", (0.030, -0.01, 0.046), (0.045, 0.01, 0.060), color))
    parts = [card]
    parts.append(_box("ChipBase", (-0.034, 0.0003, 0.012), (-0.022, 0.0007, 0.022), "brass"))
    for i in range(3):
        parts.append(_box("ChipLine", (-0.034, 0.0006, 0.014 + i * 0.003), (-0.022, 0.0008, 0.0145 + i * 0.003), "polymer"))
    if notch:
        # Black bar along the left edge, front and back.
        parts.append(_box("EdgeBar", (-0.0428, -0.0007, 0.0030), (-0.0368, 0.0007, 0.0510), "polymer"))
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
        # Chip frame and contact pads, printed lines, a level bar and the signature panel.
        parts.append(_box("ChipFrame", (-0.0346, 0.0002, 0.0114), (-0.0214, 0.0005, 0.0226), "polymer"))
        parts += [_box("ChipLineV", (x, 0.0006, 0.0120), (x + 0.0004, 0.0008, 0.0220), "polymer") for x in (-0.0305, -0.0262)]
        parts += [_box("PrintLine", (x0, 0.0003, z), (x1, 0.0005, z + 0.0012), "polymer") for x0, x1, z in ((-0.012, 0.034, 0.0170), (0.004, 0.034, 0.0135), (-0.004, 0.034, 0.0100))]
        parts += [_box("LevelBar", (0.0100 + k * 0.0052, 0.0003, 0.0045), (0.0140 + k * 0.0052, 0.0006, 0.0075), "red" if k == 4 else "white" if k < 0 else "aluminium") for k in range(5)]
        parts.append(_box("Accent", (-0.0395, 0.0003, 0.0030), (0.0060, 0.0005, 0.0046), "blue"))
        parts.append(_box("Signature", (-0.034, -0.0006, 0.0240), (0.020, -0.0003, 0.0330), "cloth"))
        parts += [_box("BackLine", (-0.034, -0.0006, 0.0170 - k * 0.0040), (0.030 - k * 0.010, -0.0003, 0.0180 - k * 0.0040), "polymer") for k in range(3)]
        # Magnetic stripe across the top of the front face (and the back, as on real cards).
        parts.append(_box("Stripe", (-0.0428, 0.0003, 0.040), (0.0428, 0.0008, 0.049), "polymer"))
        parts.append(_box("StripeBack", (-0.0428, -0.0008, 0.040), (0.0428, -0.0003, 0.049), "polymer"))
        parts.append(kit.text("Label", "CARD KEY LV1", (0.008, 0.0006, 0.027), 0.0075, 0.0002, "polymer", rotation=(math.radians(90), 0, math.radians(180))))
    return [kit.join("Keycard", *parts)]

def medicine():
    """Medicine case: rounded white box with moulded ribs, red cross in a frame on both faces,
    seal strip, hinged latches, corner guards and a carrying handle."""
    W, D, H = 0.090, 0.030, 0.065
    X, Y, R = W / 2, D / 2, 0.0045
    parts = [_stack("Box", [(X - 0.0015, Y - 0.0015, R, 0.0), (X, Y, R, 0.0015), (X, Y, R, H - 0.0130)], "white"),
             _stack("Gasket", [(X - 0.0006, Y - 0.0006, R, H - 0.0132), (X - 0.0006, Y - 0.0006, R, H - 0.0110)], "polymer"),
             _stack("LidBox", [(X, Y, R, H - 0.0112), (X, Y, R, H - 0.0020), (X - 0.0020, Y - 0.0020, R, H)], "white"),
             _stack("LidLip", [(X + 0.0006, Y + 0.0006, R, H - 0.0112), (X + 0.0006, Y + 0.0006, R, H - 0.0092)], "white")]
    for side in (-1, 1):
        y = side * (Y + 0.0002)
        # Raised round shield with the cross.
        parts += [kit.cylinder("Shield", (0, side * (Y - 0.001), 0.0265), (0, side * (Y + 0.0004), 0.0265), 0.0215, "white", segments=48), kit.torus("ShieldRim", (0, side * (Y + 0.0003), 0.0265), (0, 1, 0), 0.0215, 0.0006, "red", segments=48, ring=6)]
        lo, hi = sorted((side * Y, side * (Y + 0.0008)))
        parts += [_box("CrossV", (-0.0055, lo, 0.0110), (0.0055, hi, 0.0420), "red"), _box("CrossH", (-0.0155, lo, 0.0210), (0.0155, hi, 0.0320), "red")]
        for x in (-0.034, 0.034):
            parts += [_box("Rib", (x + dx - 0.0011, side * Y - 0.0006, 0.008), (x + dx + 0.0011, side * Y + 0.0006, 0.045), "white", bevel=0.0003) for dx in (-0.0045, 0.0, 0.0045)]
    for side in (-1, 1):
        x = side * X
        for z in (0.010, 0.036):
            parts.append(_box("Band", (x - 0.0005, -Y + 0.004, z), (x + 0.0005, Y - 0.004, z + 0.006), "polymer"))
        for sy in (-1, 1):      # corner guards
            parts.append(kit.cylinder("Corner", (side * (X - 0.0036), sy * (Y - 0.0036), 0.0004), (side * (X - 0.0036), sy * (Y - 0.0036), 0.0080), 0.0049, "polymer", segments=24))
        # Latches: plate, hinged lever, catch; hinges on the other face.
        lx = side * 0.030
        parts += [_box("LatchPlate", (lx - 0.0062, Y - 0.0005, H - 0.0230), (lx + 0.0062, Y + 0.0010, H - 0.0040), "steel", bevel=0.0005), _box("LatchLever", (lx - 0.0045, Y + 0.0005, H - 0.0205), (lx + 0.0045, Y + 0.0026, H - 0.0080), "aluminium", bevel=0.0008),
                  kit.cylinder("LatchPin", (lx - 0.0055, Y + 0.0016, H - 0.0195), (lx + 0.0055, Y + 0.0016, H - 0.0195), 0.0010, "steel", segments=14),
                  kit.cylinder("Hinge", (lx - 0.0080, -Y - 0.0004, H - 0.0120), (lx + 0.0080, -Y - 0.0004, H - 0.0120), 0.0016, "steel", segments=16)]
        mx = side * 0.022
        parts += [_box("Mount", (mx - 0.0045, -0.0045, H - 0.0010), (mx + 0.0045, 0.0045, H + 0.0045), "polymer", bevel=0.0012), kit.cylinder("MountPin", (mx, -0.0052, H + 0.0028), (mx, 0.0052, H + 0.0028), 0.0015, "steel", segments=14)]
    grip = [(-0.022, 0.0, H + 0.003)] + kit.curve((-0.0218, 0.0, H + 0.009), (-0.0200, 0.0, H + 0.0190), (-0.0100, 0.0, H + 0.0190), 6) + kit.curve((0.0100, 0.0, H + 0.0190), (0.0200, 0.0, H + 0.0190), (0.0218, 0.0, H + 0.009), 6) + [(0.022, 0.0, H + 0.003)]
    parts.append(kit.tube("Handle", grip, 0.0027, "polymer"))
    parts.append(kit.cylinder("HandleGrip", (-0.0110, 0, H + 0.0190), (0.0110, 0, H + 0.0190), 0.0032, "rubber", segments=20))
    return [kit.join("Medicine", *parts)]

def stealth():
    """Optical camouflage unit in military finish: olive case with rubber sides, framed display,
    lamps in bezels, keys, guarded switch, antenna, connector, vents and a belt clip."""
    parts = [_stack("Unit", [(0.0335, 0.0105, 0.005, 0.0), (0.0360, 0.0130, 0.006, 0.0025), (0.0360, 0.0130, 0.006, 0.1025), (0.0335, 0.0105, 0.005, 0.1050)], "olive")]
    for z in (0.0500, 0.0930):
        parts.append(_stack("SeamLine", [(0.03625, 0.01325, 0.006, z), (0.03625, 0.01325, 0.006, z + 0.0010)], "polymer"))
    parts += [_box("DisplayFrame", (-0.0285, 0.0122, 0.0535), (0.0285, 0.0140, 0.0900), "slide", bevel=0.0008), _box("Panel", (-0.0255, 0.0136, 0.0560), (0.0255, 0.0143, 0.0875), "screen")]
    # Lines lit on the display: a body outline bar graph and a status row.
    parts += [_box("Bar", (0.0210 - k * 0.0052, 0.0141, 0.0590), (0.0240 - k * 0.0052, 0.0145, 0.0590 + 0.004 + 0.0022 * ((k * 5) % 8)), "green") for k in range(8)]
    parts += [_box("ScreenLine", (-0.0230, 0.0141, 0.0835), (0.0230, 0.0145, 0.0842), "green"), _box("ScreenText", (-0.0230, 0.0141, 0.0790 - 0.0), (-0.0060, 0.0145, 0.0802), "green")]
    for x, color in ((-0.015, "green"), (0.0, "warning"), (0.015, "red")):
        parts += [kit.cylinder("LedBezel", (x, 0.0125, 0.0460), (x, 0.0140, 0.0460), 0.0036, "slide", segments=24), kit.sphere("Led", (x, 0.0138, 0.0460), 0.0024, color, segments=16, rings=10)]
    for k in range(3):
        for r in range(2):
            x, z = -0.0180 + k * 0.0180, 0.0340 - r * 0.0075
            parts.append(_box("Key", (x - 0.0068, 0.0126, z), (x + 0.0068, 0.0146, z + 0.0052), "rubber", bevel=0.0008))
    parts.append(kit.text("Stencil", "OPT-CAMO", (0, 0.0132, 0.0140), 0.0075, 0.0003, "polymer", rotation=(math.radians(90), 0, math.radians(180))))
    for x in (-0.0295, 0.0295):
        for z in (0.0070, 0.0980):
            parts += [kit.cylinder("Screw", (x, 0.0120, z), (x, 0.0138, z), 0.0020, "steel", segments=18), _box("ScrewSlot", (x - 0.0014, 0.0136, z - 0.0002), (x + 0.0014, 0.0140, z + 0.0002), "bore")]
    for s in (-1, 1):
        parts.append(_box("SideGrip", (s * 0.0360 - 0.0010, -0.0075, 0.0180), (s * 0.0360 + 0.0010, 0.0075, 0.0880), "rubber", bevel=0.0007))
        parts += [_box("SideRib", (s * 0.0368 - 0.0006, -0.0070, 0.0220 + k * 0.0075), (s * 0.0368 + 0.0006, 0.0070, 0.0250 + k * 0.0075), "rubber", bevel=0.0003) for k in range(9)]
    # Back: battery door, vents, belt clip with its spring bend.
    parts += [_box("BatteryDoor", (-0.0260, -0.0138, 0.0100), (0.0260, -0.0125, 0.0460), "slide", bevel=0.0006), _box("DoorThumb", (-0.0060, -0.0146, 0.0400), (0.0060, -0.0134, 0.0440), "rubber", bevel=0.0005)]
    parts += [_box("Vent", (-0.0240, -0.0134, 0.0900 + k * 0.0030), (0.0240, -0.0126, 0.0912 + k * 0.0030), "bore") for k in range(3)]
    parts.append(kit.strap("Clip", [(0, -0.0130, 0.0860), (0, -0.0180, 0.0880), (0, -0.0210, 0.0840), (0, -0.0205, 0.0600), (0, -0.0180, 0.0535), (0, -0.0205, 0.0490)], 0.0240, 0.0014, "steel", across=(1, 0, 0)))
    # Top: guarded toggle, antenna on a collar, round connector.
    parts += [kit.cylinder("SwitchNut", (0.020, 0.0, 0.1040), (0.020, 0.0, 0.1070), 0.0056, "steel", segments=6), kit.cylinder("SwitchLever", (0.020, 0.0, 0.1065), (0.020, 0.0016, 0.1130), 0.0016, "aluminium", segments=14, cap_radius=0.0024), kit.sphere("SwitchTip", (0.020, 0.0017, 0.1130), 0.0025, "red", segments=16, rings=10)]
    for dx in (-0.0075, 0.0075):
        parts.append(_box("Guard", (0.020 + dx - 0.0008, -0.0040, 0.1045), (0.020 + dx + 0.0008, 0.0040, 0.1120), "slide", bevel=0.0004))
    parts += [kit.cylinder("AntennaBase", (-0.022, 0.0, 0.1040), (-0.022, 0.0, 0.1100), 0.0046, "slide", segments=24), kit.cylinder("Antenna", (-0.022, 0.0, 0.1095), (-0.022, 0.0, 0.1330), 0.0024, "rubber", segments=18, cap_radius=0.0018), kit.sphere("AntennaTip", (-0.022, 0.0, 0.1335), 0.0021, "rubber", segments=14, rings=8),
              kit.cylinder("Connector", (0.0, 0.0, 0.1040), (0.0, 0.0, 0.1072), 0.0060, "steel", segments=28), kit.cylinder("ConnectorHole", (0.0, 0.0, 0.1071), (0.0, 0.0, 0.1075), 0.0044, "bore", segments=24)]
    _knurl(parts, "AntennaRib", (-0.022, 0, 0.1068), "z", 0.0046, 0.0050, 18, "slide", 0.0006)
    parts += [kit.cylinder("ConnectorPin", (math.cos(a) * 0.0024, math.sin(a) * 0.0024, 0.1072), (math.cos(a) * 0.0024, math.sin(a) * 0.0024, 0.1079), 0.0005, "brass", segments=8) for a in (0.4, 2.0, 3.6, 5.2)]
    return [kit.join("Stealth", *parts)]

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
                                   "polymer", segments=40))
            obj = parts[-1]
            obj.data.transform(Matrix.Translation((x, 0.060, body_z)) @ Matrix.Rotation(math.radians(-90), 4, 'X'))
            parts.append(kit.cylinder("Lens", (x, 0.1065, body_z), (x, 0.1070, body_z), 0.016, "green", segments=40))
            for k in range(3):
                parts.append(kit.cylinder("Grip", (x, 0.075 + k * 0.008, body_z), (x, 0.078 + k * 0.008, body_z), 0.0185, "rubber", segments=40))
            parts.append(kit.cylinder("Eyepiece", (x, 0.004, body_z), (x, 0.032, body_z), 0.0145, "polymer", segments=36))
            parts.append(kit.lathe("Eyecup", [(0.0145, 0.0), (0.0165, -0.004), (0.0175, -0.014), (0.0125, -0.014)], "rubber", segments=36))
            parts[-1].data.transform(Matrix.Translation((x, 0.004, body_z)) @ Matrix.Rotation(math.radians(90), 4, 'X'))
        parts.append(kit.cylinder("IRLamp", (0.0, 0.062, body_z + 0.020), (0.0, 0.080, body_z + 0.020), 0.006, "polymer", segments=24))
        parts.append(kit.cylinder("IRLens", (0.0, 0.080, body_z + 0.020), (0.0, 0.0805, body_z + 0.020), 0.0048, "red", segments=24))
        parts.append(_box("Battery", (0.040, 0.030, body_z - 0.012), (0.062, 0.058, body_z + 0.010), "olive", bevel=0.004))
        _knurl(parts, "CapRib", (0.0645, 0.044, body_z - 0.001), "x", 0.009, 0.004, 22, "polymer", 0.0007)
        parts.append(kit.cylinder("BatteryCap", (0.062, 0.044, body_z - 0.001), (0.067, 0.044, body_z - 0.001), 0.009, "rubber", segments=28))
        parts.append(kit.cylinder("PowerKnob", (-0.012, 0.046, body_z + 0.012), (-0.012, 0.046, body_z + 0.020), 0.006, "rubber", segments=24))
        for s in (-1, 1):
            x = s * 0.032
            parts += [kit.torus("LensRim", (x, 0.1062, body_z), (0, 1, 0), 0.0172, 0.0014, "slide", segments=40, ring=8), kit.cylinder("Iris", (x, 0.1068, body_z), (x, 0.1073, body_z), 0.0070, "bore", segments=28)]
            for k in range(3):
                _knurl(parts, "GripRib", (x, 0.0765 + k * 0.008, body_z), "y", 0.0185, 0.0026, 30, "polymer", 0.0006)
            _knurl(parts, "Diopter", (x, 0.024, body_z), "y", 0.0146, 0.008, 26, "slide", 0.0007)
            parts += [kit.cylinder("EyeLens", (x, 0.0035, body_z), (x, 0.0028, body_z), 0.0118, "glass", segments=32), kit.torus("PurgeRing", (x, 0.1000, body_z), (0, 1, 0), 0.0190, 0.0008, "steel", segments=40, ring=6)]
            parts += [kit.cylinder("BridgeScrew", (x + dx, 0.0615, body_z + 0.0085), (x + dx, 0.0630, body_z + 0.0085), 0.0018, "steel", segments=14) for dx in (-0.004, 0.004)]
        parts += [_box("BridgePlate", (-0.0150, 0.0345, body_z + 0.0115), (0.0150, 0.0575, body_z + 0.0130), "slide", bevel=0.0005), kit.sphere("Status", (0.0105, 0.0400, body_z + 0.0130), 0.0016, "green", segments=12, rings=8)]
        _knurl(parts, "PowerRib", (-0.012, 0.046, body_z + 0.016), "z", 0.006, 0.006, 18, "polymer", 0.0006)
        parts += [kit.torus("IRRim", (0.0, 0.0800, body_z + 0.020), (0, 1, 0), 0.0055, 0.0008, "steel", segments=24, ring=6)]
    else:
        parts.append(_box("Housing", (-0.026, 0.028, body_z - 0.024), (0.026, 0.090, body_z + 0.020), "polymer", bevel=0.007))
        parts.append(kit.lathe("Objective", [(0.0, 0.0), (0.022, 0.0), (0.027, 0.010), (0.028, 0.034), (0.029, 0.040), (0.0, 0.040)], "polymer", segments=48))
        parts[-1].data.transform(Matrix.Translation((0.0, 0.088, body_z - 0.002)) @ Matrix.Rotation(math.radians(-90), 4, 'X'))
        parts.append(kit.cylinder("Germanium", (0.0, 0.1278, body_z - 0.002), (0.0, 0.1288, body_z - 0.002), 0.025, "warning", segments=48))
        parts.append(kit.cylinder("Focus", (0.0, 0.100, body_z - 0.002), (0.0, 0.110, body_z - 0.002), 0.0295, "rubber", segments=48))
        parts.append(kit.cylinder("Eyepiece", (0.0, 0.004, body_z), (0.0, 0.030, body_z), 0.0145, "polymer", segments=36))
        parts.append(kit.lathe("Eyecup", [(0.0145, 0.0), (0.0170, -0.004), (0.0180, -0.016), (0.0125, -0.016)], "rubber", segments=36))
        parts[-1].data.transform(Matrix.Translation((0.0, 0.004, body_z)) @ Matrix.Rotation(math.radians(90), 4, 'X'))
        for i, c in enumerate(("rubber", "rubber", "red")):
            parts.append(kit.cylinder("Button", (-0.012 + i * 0.012, 0.050, body_z + 0.020), (-0.012 + i * 0.012, 0.050, body_z + 0.025), 0.0040, c, segments=20))
        parts.append(_box("Battery", (0.026, 0.035, body_z - 0.018), (0.044, 0.080, body_z + 0.010), "olive", bevel=0.004))
        parts.append(_box("Cooler", (-0.044, 0.045, body_z - 0.014), (-0.026, 0.075, body_z + 0.010), "aluminium", bevel=0.002))
        for k in range(4):
            parts.append(_box("Fin", (-0.046, 0.048 + k * 0.007, body_z - 0.012), (-0.044, 0.051 + k * 0.007, body_z + 0.008), "aluminium"))
    if thermal:
        z = body_z - 0.002
        parts += [kit.torus("LensRim", (0, 0.1278, z), (0, 1, 0), 0.0268, 0.0018, "slide", segments=48, ring=8), kit.torus("LensRing", (0, 0.1288, z), (0, 1, 0), 0.0170, 0.0004, "brass", segments=48, ring=6)]
        _knurl(parts, "FocusRib", (0, 0.105, z), "y", 0.0295, 0.0085, 40, "polymer", 0.0008)
        _knurl(parts, "Diopter", (0, 0.022, body_z), "y", 0.0146, 0.008, 26, "slide", 0.0007)
        parts += [kit.cylinder("EyeLens", (0, 0.0035, body_z), (0, 0.0028, body_z), 0.0118, "glass", segments=32), _box("TopPlate", (-0.0200, 0.0430, body_z + 0.0190), (0.0200, 0.0800, body_z + 0.0208), "slide", bevel=0.0006)]
        parts += [_box("ModeBar", (-0.0150, 0.0640 + k * 0.0045, body_z + 0.0206), (0.0150 - 0.006 * k, 0.0655 + k * 0.0045, body_z + 0.0212), "white") for k in range(3)]
        parts += [kit.cylinder("HousingScrew", (x, 0.0885, z0), (x, 0.0905, z0), 0.0020, "steel", segments=16) for x in (-0.0185, 0.0185) for z0 in (body_z - 0.0185, body_z + 0.0150)]
        parts += [_box("BatteryRib", (0.0437, 0.0400 + k * 0.0075, body_z - 0.0140), (0.0447, 0.0435 + k * 0.0075, body_z + 0.0060), "polymer", bevel=0.0003) for k in range(5)]
        parts += [kit.tube("Cable", kit.curve((0.0350, 0.0350, body_z - 0.004), (0.0300, 0.0130, body_z - 0.012), (0.0160, 0.0290, body_z - 0.0170), 8), 0.0016, "rubber")]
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
        parts.append(kit.cylinder("GoggleCup", (x, 0.080, z), (x, 0.104, z), 0.024, "polymer", segments=36))
        parts.append(kit.cylinder("GoggleRim", (x, 0.100, z), (x, 0.108, z), 0.027, "brass", segments=36))
        parts.append(kit.cylinder("Lens", (x, 0.107, z), (x, 0.109, z), 0.020, "glass", segments=36))
        for k in range(8):
            a = k * 2 * math.pi / 8
            parts.append(kit.cylinder("Rivet", (x + math.cos(a) * 0.024, 0.108, z + math.sin(a) * 0.024),
                                      (x + math.cos(a) * 0.024, 0.111, z + math.sin(a) * 0.024), 0.0017, "brass", segments=14))
    parts.append(kit.cylinder("Snout", (0, 0.088, -0.050), (0, 0.118, -0.060), 0.025, "polymer", segments=32))
    parts.append(kit.cylinder("Canister", (0, 0.116, -0.060), (0, 0.156, -0.072), 0.029, "olive", segments=36))
    parts.append(kit.cylinder("CanisterCap", (0, 0.154, -0.071), (0, 0.162, -0.074), 0.031, "brass", segments=36))
    for k in range(4):
        parts.append(_box("Grille", (-0.019, 0.161, -0.084 + k * 0.007), (0.019, 0.164, -0.081 + k * 0.007), "polymer"))
    for s in (-1, 1):
        parts.append(kit.cylinder("SideFilter", (s * 0.055, 0.068, -0.052), (s * 0.083, 0.073, -0.062), 0.017, "olive", segments=32))
        parts.append(kit.cylinder("SideCap", (s * 0.082, 0.073, -0.062), (s * 0.087, 0.074, -0.064), 0.019, "brass", segments=32))
        for z0 in (0.040, -0.050):
            # Anchored on the mask's side edge, then around the back of the head.
            pts = [(s * 0.060, 0.040, z0), (s * 0.074, 0.012, z0 + 0.002), (s * 0.088, -0.030, z0 + 0.006), (s * 0.080, -0.075, z0 + 0.010), (s * 0.045, -0.100, z0 + 0.012)]
            parts.append(kit.strap("HeadStrap", pts, 0.014, 0.003, "rubber", across=(0, 0, 1)))
    for s in (-1, 1):
        x, z = s * 0.033, 0.024
        parts += [kit.torus("RimInner", (x, 0.1085, z), (0, 1, 0), 0.0208, 0.0010, "slide", segments=40, ring=6), kit.torus("CupSeal", (x, 0.0990, z), (0, 1, 0), 0.0246, 0.0016, "rubber", segments=40, ring=8)]
        # Threaded side filters: ribs along the body, vent holes in the cap.
        p0, p1 = Vector((s * 0.055, 0.068, -0.052)), Vector((s * 0.083, 0.073, -0.062))
        axis = (p1 - p0).normalized()
        u = axis.cross(Vector((0, 0, 1))).normalized()
        w = axis.cross(u)
        for k in range(16):
            a = 2 * math.pi * k / 16
            off = (u * math.cos(a) + w * math.sin(a)) * 0.0170
            parts.append(kit.cylinder("FilterRib", tuple(p0.lerp(p1, 0.45) + off), tuple(p0.lerp(p1, 0.92) + off), 0.0010, "olive", segments=6))
        tip = Vector((s * 0.0871, 0.0740, -0.0640))
        for k in range(7):
            a = 2 * math.pi * k / 6
            off = (u * math.cos(a) + w * math.sin(a)) * (0.0100 if k < 6 else 0.0)
            parts.append(kit.cylinder("FilterHole", tuple(tip + off - axis * 0.0010), tuple(tip + off + axis * 0.0004), 0.0026, "bore", segments=14))
    # Canister: pressed bands and a wing grip around the front.
    c0, c1 = Vector((0, 0.116, -0.060)), Vector((0, 0.156, -0.072))
    axis = (c1 - c0).normalized()
    for t in (0.18, 0.34, 0.50, 0.80):
        parts.append(kit.torus("CanBand", tuple(c0.lerp(c1, t)), tuple(axis), 0.0290, 0.0010, "olive", segments=40, ring=6))
    parts.append(kit.torus("SnoutRing", tuple(c0), tuple(axis), 0.0285, 0.0022, "rubber", segments=40, ring=8))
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
        a = math.radians(31 - 242 * i / 18)          # right side edge, round the back, left side edge
        pts.append((math.cos(a) * 0.080, math.sin(a) * 0.100 + 0.012, z + 0.004 * math.sin(math.pi * i / 18)))
    parts.append(kit.strap("HeadBelt", pts, 0.018, 0.004, "rubber", across=(0, 0, 1)))
    for end in (pts[0], pts[-1]):
        parts.append(kit.cylinder("Rivet", (end[0] * 0.92, end[1], z), (end[0] * 1.04, end[1], z), 0.0045, "brass", segments=24))
    parts.append(_box("BackPad", (-0.030, -0.094, z - 0.016), (0.030, -0.086, z + 0.016), "rubber", bevel=0.003))
    for s in (-1, 1):       # slide buckles on the strap
        parts += [_box("StrapSlide", (s * 0.0800 - 0.0045, -0.0300, z - 0.0100), (s * 0.0800 + 0.0045, -0.0180, z + 0.0130), "steel", bevel=0.0015)]
    parts += [_box("PadStitch", (-0.0250, -0.0948, z + dz - 0.0008), (0.0250, -0.0936, z + dz + 0.0008), "polymer") for dz in (-0.0110, 0.0110)]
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
    parts.append(kit.cylinder("ShaftUpper", tuple(a), tuple(mid), 0.013, "aluminium", segments=32))
    parts.append(kit.cylinder("ShaftLower", tuple(mid), tuple(b), 0.010, "aluminium", segments=32))
    for t in (0.35, 0.55, 0.75):
        p = a.lerp(b, t)
        parts.append(kit.cylinder("Collar", tuple(p - (b - a).normalized() * 0.01), tuple(p + (b - a).normalized() * 0.01), 0.0155, "polymer", segments=32))
    head = kit.cylinder("Head", (0, 0.62, -0.475), (0, 0.62, -0.455), 0.12, "olive", segments=64)
    head.data.transform(Matrix.Translation((0, 0.62, -0.465)) @ Matrix.Scale(1.0, 4, (1, 0, 0)) @ Matrix.Scale(0.72, 4, (0, 1, 0)) @ Matrix.Translation((0, -0.62, 0.465)))
    rim = kit.torus("HeadRim", (0, 0.62, -0.455), (0, 0, 1), 0.112, 0.006, "polymer", segments=64, ring=8)
    rim.data.transform(Matrix.Translation((0, 0.62, 0)) @ Matrix.Scale(0.72, 4, (0, 1, 0)) @ Matrix.Translation((0, -0.62, 0)))
    yoke = [_box("Yoke", (s * 0.018 - 0.004, 0.58, -0.455), (s * 0.018 + 0.004, 0.62, -0.40), "polymer", bevel=0.002) for s in (-1, 1)]
    parts += [head, rim, *yoke]
    parts.append(kit.cylinder("YokeBolt", (-0.025, 0.565, -0.415), (0.025, 0.565, -0.415), 0.006, "steel", segments=24))
    box_c = a.lerp(b, 0.18)
    parts.append(_box("Control", (box_c.x - 0.045, box_c.y - 0.06, box_c.z + 0.012), (box_c.x + 0.045, box_c.y + 0.06, box_c.z + 0.07), "olive", bevel=0.008))
    parts.append(_box("Display", (box_c.x - 0.030, box_c.y - 0.03, box_c.z + 0.0695), (box_c.x + 0.030, box_c.y + 0.02, box_c.z + 0.0715), "screen"))
    for i, c in enumerate(("rubber", "rubber", "red")):
        parts.append(kit.cylinder("Knob", (box_c.x - 0.025 + i * 0.025, box_c.y + 0.040, box_c.z + 0.07), (box_c.x - 0.025 + i * 0.025, box_c.y + 0.040, box_c.z + 0.078), 0.006, c, segments=28))
    grip_c = a.lerp(b, 0.07)
    parts.append(kit.cylinder("Handle", (0, grip_c.y - 0.05, grip_c.z - 0.012), (0, grip_c.y + 0.05, grip_c.z - 0.060), 0.016, "rubber", segments=32))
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
    # Search head: raised coil rings, centre hub, cable gland and screws.
    for r, tube_r, color in ((0.088, 0.0040, "olive"), (0.050, 0.0035, "olive"), (0.102, 0.0015, "slide")):
        coil_ring = kit.torus("CoilRing", (0, 0.62, -0.4545), (0, 0, 1), r, tube_r, color, segments=64, ring=8)
        coil_ring.data.transform(Matrix.Translation((0, 0.62, 0)) @ Matrix.Scale(0.72, 4, (0, 1, 0)) @ Matrix.Translation((0, -0.62, 0)))
        parts.append(coil_ring)
    for k in range(4):      # spokes between the rings
        ang = math.pi / 4 + k * math.pi / 2
        parts.append(kit.cylinder("Spoke", (math.cos(ang) * 0.022, 0.62 + math.sin(ang) * 0.022 * 0.72, -0.4540), (math.cos(ang) * 0.104, 0.62 + math.sin(ang) * 0.104 * 0.72, -0.4540), 0.0045, "olive", segments=12))
    parts += [kit.cylinder("Hub", (0, 0.62, -0.457), (0, 0.62, -0.447), 0.026, "polymer", segments=36, cap_radius=0.022), kit.cylinder("Gland", (0, 0.612, -0.448), (0, 0.606, -0.436), 0.0070, "rubber", segments=20)]
    parts += [kit.cylinder("HubScrew", (math.cos(ang) * 0.0165, 0.62 + math.sin(ang) * 0.0165, -0.4475), (math.cos(ang) * 0.0165, 0.62 + math.sin(ang) * 0.0165, -0.4458), 0.0026, "steel", segments=14) for ang in (0.5, 2.07, 3.64, 5.21)]
    for s in (-1, 1):
        parts.append(kit.cylinder("YokeNut", (s * 0.0235, 0.565, -0.415), (s * 0.0300, 0.565, -0.415), 0.0095, "polymer", segments=24))
        _knurl(parts, "YokeRib", (s * 0.0268, 0.565, -0.415), "x", 0.0095, 0.0060, 18, "rubber", 0.0010)
    # Locking levers on the shaft collars.
    axis = (b - a).normalized()
    for t in (0.35, 0.55, 0.75):
        p = a.lerp(b, t)
        for e in (-0.0085, 0.0085):
            parts.append(kit.torus("CollarLip", tuple(p + axis * e), tuple(axis), 0.0155, 0.0013, "slide", segments=32, ring=6))
        parts += [_box("CollarCam", (0.0125, p.y - 0.0060, p.z - 0.0060), (0.0215, p.y + 0.0060, p.z + 0.0060), "steel", bevel=0.0018), kit.cylinder("CollarLever", (0.0200, p.y, p.z), tuple(Vector((0.0200, p.y, p.z)) - axis * 0.026), 0.0028, "polymer", segments=14)]
    # Control box: screen frame, sweep meter, speaker, screws, connector and side ribs.
    cx, cy, cz = box_c.x, box_c.y, box_c.z
    parts += [_box("DisplayFrame", (cx - 0.0345, cy - 0.0345, cz + 0.0685), (cx + 0.0345, cy + 0.0245, cz + 0.0705), "slide", bevel=0.0008)]
    parts += [_box("Meter", (cx - 0.0260 + k * 0.0068, cy - 0.0260, cz + 0.0712), (cx - 0.0215 + k * 0.0068, cy - 0.0260 + 0.008 + 0.0036 * k, cz + 0.0719), "red" if k > 5 else "green") for k in range(8)]
    for i in range(3):
        _knurl(parts, "KnobRib", (cx - 0.025 + i * 0.025, cy + 0.040, cz + 0.074), "z", 0.006, 0.0065, 16, "polymer", 0.0007)
    parts += [kit.cylinder("SpeakerHole", (cx - 0.0455, cy - 0.020 + (k % 3) * 0.010, cz + 0.0300 + (k // 3) * 0.010), (cx - 0.0446, cy - 0.020 + (k % 3) * 0.010, cz + 0.0300 + (k // 3) * 0.010), 0.0026, "bore", segments=14) for k in range(9)]
    parts += [_box("BoxRib", (cx + 0.0446, cy - 0.040 + k * 0.016, cz + 0.0250), (cx + 0.0462, cy - 0.033 + k * 0.016, cz + 0.0580), "polymer", bevel=0.0006) for k in range(6)]
    parts += [kit.cylinder("BoxScrew", (cx + sx * 0.0370, cy + sy * 0.0505, cz + 0.0690), (cx + sx * 0.0370, cy + sy * 0.0505, cz + 0.0706), 0.0026, "steel", segments=16) for sx in (-1, 1) for sy in (-1, 1)]
    parts += [kit.cylinder("Socket", (cx + 0.020, cy + 0.0590, cz + 0.030), (cx + 0.020, cy + 0.0670, cz + 0.030), 0.0075, "steel", segments=24), kit.cylinder("SocketHole", (cx + 0.020, cy + 0.0668, cz + 0.030), (cx + 0.020, cy + 0.0674, cz + 0.030), 0.0052, "bore", segments=20)]
    # Handle ribs and end caps.
    h0, h1 = Vector((0, grip_c.y - 0.05, grip_c.z - 0.012)), Vector((0, grip_c.y + 0.05, grip_c.z - 0.060))
    haxis = (h1 - h0).normalized()
    parts += [kit.torus("HandleRib", tuple(h0.lerp(h1, 0.16 + 0.085 * k)), tuple(haxis), 0.0157, 0.0012, "polymer", segments=32, ring=6) for k in range(9)]
    parts += [kit.torus("HandleEnd", tuple(h0.lerp(h1, t)), tuple(haxis), 0.0155, 0.0022, "slide", segments=32, ring=8) for t in (0.02, 0.98)]
    parts += [kit.cylinder("CuffRivet", (s * 0.0440, a.y - 0.02, a.z + 0.0110), (s * 0.0500, a.y - 0.02, a.z + 0.0110), 0.0050, "steel", segments=20) for s in (-1, 1)]
    return [kit.join("MineDetector", *parts)]

def body_armor():
    """Tactical vest: plate carrier with front and back plate pockets, webbing rows, magazine
    pouches, padded shoulders with quick-release buckles, cummerbund, side pouches, drag handle."""
    parts = []
    A, B, H = 0.20, 0.135, 0.50          # half width, half depth, height

    def radius(a, z, grow):
        taper = (1.0 - 0.10 * (z / H)) * grow
        return math.cos(a) * A * taper, math.sin(a) * B * taper

    # Closed tapered elliptic tube (outer minus inner), so the boolean cuts below stay solid.
    shell = kit.lathe("Shell", [(0.0, 0.0), (1.0, 0.0), (0.97, H * 0.5), (0.90, H), (0.0, H)], "polymer", segments=48)
    shell.data.transform(kit.Matrix.Scale(A, 4, (1, 0, 0)) @ kit.Matrix.Scale(B, 4, (0, 1, 0)))
    inner = kit.lathe("Inner", [(0.0, -0.05), (1.0, -0.05), (0.97, H * 0.5), (0.90, H + 0.05), (0.0, H + 0.05)], "polymer", segments=48)
    inner.data.transform(kit.Matrix.Scale(A - 0.014, 4, (1, 0, 0)) @ kit.Matrix.Scale(B - 0.014, 4, (0, 1, 0)))
    kit.cut(shell, inner)
    kit.cut(shell, kit.cylinder("Neck", (0, -0.3, H + 0.02), (0, 0.3, H + 0.02), 0.085, "polymer", segments=32))
    for s in (-1, 1):
        kit.cut(shell, kit.cylinder("ArmHole", (s * 0.30, 0, H - 0.07), (s * 0.12, 0, H - 0.07), 0.105, "polymer", segments=32))
    for poly in shell.data.polygons:
        poly.use_smooth = False
    parts.append(shell)

    def panel(name, centre, half, z0, z1, grow, color, thick=0.006, rows=1, n=16):
        """Curved panel around angle `centre` (degrees, 90 = front, 270 = back)."""
        def fn(u, v):
            a = math.radians(centre + half * (1 - 2 * u))
            z = z0 + (z1 - z0) * v
            x, y = radius(a, z, grow)
            return (x, y, z)
        return kit.sheet(name, n, rows, fn, color, thickness=thick)

    for centre in (90, 270):
        parts.append(panel("PlatePocket", centre, 50, 0.085, 0.405, 1.06, "polymer", 0.010, rows=2, n=20))
        parts.append(panel("PocketHem", centre, 50, 0.397, 0.409, 1.09, "rubber", 0.006, n=20))
        parts.append(panel("PocketFloor", centre, 50, 0.083, 0.095, 1.09, "rubber", 0.006, n=20))
        rows = (0.345, 0.305) if centre == 90 else (0.345, 0.305, 0.265, 0.225, 0.185, 0.145)
        for z in rows:          # webbing, with its stitch bars
            parts.append(panel("Webbing", centre, 46, z, z + 0.020, 1.085, "rubber", 0.004, n=18))
            for k in range(-4, 5):
                parts.append(panel("Stitch", centre + k * 10, 0.55, z - 0.0005, z + 0.0205, 1.112, "polymer", 0.0015, n=1))
    # Chest patch and three magazine pouches with flaps and snaps.
    parts.append(panel("Patch", 90, 15, 0.368, 0.392, 1.10, "cloth", 0.003, n=8))
    for centre in (62, 90, 118):
        a = math.radians(centre)
        x, y = radius(a, 0.190, 1.12)
        turn = centre - 90
        pouch = [_stack("Pouch", [(0.0340, 0.0150, 0.006, 0.105), (0.0370, 0.0180, 0.007, 0.112), (0.0370, 0.0180, 0.007, 0.245), (0.0350, 0.0165, 0.007, 0.252)], "polymer"),
                 _stack("Flap", [(0.0385, 0.0198, 0.007, 0.222), (0.0388, 0.0200, 0.007, 0.250), (0.0370, 0.0185, 0.007, 0.259)], "rubber"),
                 _box("PouchStrap", (-0.0090, 0.0170, 0.150), (0.0090, 0.0215, 0.250), "rubber", bevel=0.0010), kit.cylinder("Snap", (0, 0.0205, 0.175), (0, 0.0228, 0.175), 0.0055, "steel", segments=20),
                 _box("PouchSeam", (-0.0355, 0.0168, 0.125), (0.0355, 0.0186, 0.128), "rubber")]
        for obj in pouch:
            obj.data.transform(kit.Matrix.Translation((x, y + 0.004, 0)) @ kit.Matrix.Rotation(math.radians(turn), 4, 'Z'))
        parts += pouch
    # Padded shoulders, quick-release buckles, strap tails.
    for s in (-1, 1):
        x = s * 0.105
        pts = [(x, 0.106, H - 0.075), (x, 0.107, H - 0.020), (x, 0.106, H + 0.012)] + kit.curve((x, B * 0.75, H + 0.035), (x, 0.0, H + 0.066), (x, -B * 0.75, H + 0.035), 8) + [(x, -0.106, H + 0.012), (x, -0.107, H - 0.020), (x, -0.106, H - 0.075)]
        parts.append(kit.strap("Shoulder", pts, 0.050, 0.014, "polymer", across=(1, 0, 0)))
        for e in (-0.024, 0.024):   # piped edges
            parts.append(kit.tube("ShoulderPiping", [(x + e, py, pz + 0.002) for _, py, pz in pts], 0.0035, "rubber"))
        parts += [_box("Buckle", (x - 0.025, B * 0.72, H + 0.018), (x + 0.025, B * 0.86, H + 0.052), "rubber", bevel=0.004), _box("BuckleLatch", (x - 0.018, B * 0.83, H + 0.022), (x + 0.018, B * 0.91, H + 0.044), "polymer", bevel=0.003),
                  _box("BuckleGap", (x - 0.012, B * 0.90, H + 0.026), (x + 0.012, B * 0.915, H + 0.030), "bore"), _box("StrapTail", (x - 0.014, 0.108, H - 0.120), (x + 0.014, 0.117, H - 0.030), "rubber", bevel=0.0015),
                  kit.torus("DRing", (x, 0.119, H - 0.055), (0, 1, 0), 0.011, 0.0020, "steel", segments=24, ring=8)]
        # Cummerbund wing with ribs, side pouch with flap and snap.
        parts.append(panel("Cummerbund", 0 if s > 0 else 180, 44, 0.075, 0.245, 1.07, "rubber", 0.010, rows=2, n=16))
        for z in (0.100, 0.150, 0.200):
            parts.append(panel("SideWebbing", 0 if s > 0 else 180, 38, z, z + 0.018, 1.105, "polymer", 0.004, n=14))
        side = [_stack("SidePouch", [(0.0160, 0.0320, 0.006, 0.112), (0.0185, 0.0345, 0.007, 0.120), (0.0185, 0.0345, 0.007, 0.232), (0.0170, 0.0330, 0.007, 0.240)], "polymer"),
                _stack("SideFlap", [(0.0200, 0.0362, 0.007, 0.208), (0.0204, 0.0366, 0.007, 0.238), (0.0185, 0.0345, 0.007, 0.247)], "rubber"),
                kit.cylinder("SideSnap", (s * 0.0185, 0, 0.216), (s * 0.0218, 0, 0.216), 0.0055, "steel", segments=20)]
        for obj in side:
            obj.data.transform(kit.Matrix.Translation((s * A * 1.135, 0.030, 0)))
        parts += side
    # Drag handle on the back, and the lower skirt seam.
    parts.append(kit.strap("DragHandle", kit.curve((-0.040, -B * 0.97, H - 0.105), (0.0, -B * 1.28, H - 0.060), (0.040, -B * 0.97, H - 0.105), 8), 0.022, 0.006, "rubber", across=(0, 0, 1)))
    parts += [panel("SkirtHem", centre, 88, 0.004, 0.014, 1.015, "rubber", 0.004, n=28) for centre in (90, 270)]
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
    # Rubber corner bumpers, a screen frame, screws and a raised back plate with ribs.
    for sx in (-1, 1):
        for sz in (-1, 1):
            cx, cz = sx * (W / 2 - 0.0110), sz * (H / 2 - 0.0110)
            lo_x, hi_x = sorted((cx - sx * 0.0050, sx * (W / 2 + 0.0016)))
            lo_z, hi_z = sorted((cz - sz * 0.0050, sz * (H / 2 + 0.0016)))
            parts.append(_box("Bumper", (lo_x, -T / 2 - 0.0012, lo_z), (hi_x, T / 2 - 0.0016, hi_z), "rubber", bevel=0.0035))
    fy0, fy1 = T / 2 - 0.0020, T / 2 + 0.0004
    for z0, z1 in ((-sh / 2 - 0.0022, -sh / 2), (sh / 2, sh / 2 + 0.0022)):
        parts.append(_box("FrameH", (-sw / 2 - 0.0022, fy0, z0), (sw / 2 + 0.0022, fy1, z1), "slide"))
    for x0, x1 in ((-sw / 2 - 0.0022, -sw / 2), (sw / 2, sw / 2 + 0.0022)):
        parts.append(_box("FrameV", (x0, fy0, -sh / 2), (x1, fy1, sh / 2), "slide"))
    parts.append(_box("BackPlate", (-0.066, -T / 2 - 0.0016, -0.052), (0.066, -T / 2 + 0.0010, 0.052), "slide", bevel=0.0012))
    for k in range(5):
        for s in (-1, 1):
            z = s * (0.0270 + k * 0.0048)
            parts.append(_box("BackRib", (-0.052, -T / 2 - 0.0026, z - 0.0010), (0.052, -T / 2 - 0.0010, z + 0.0010), "rubber", bevel=0.0004))
    for k in range(4):          # side grips between the buttons and the edge
        parts.append(_box("SideRib", (-W / 2 - 0.0012, -0.0060, -0.030 + k * 0.0120), (-W / 2 + 0.0006, 0.0060, -0.0250 + k * 0.0120), "rubber", bevel=0.0005))
    parts += [kit.cylinder("PowerRim", (-W / 2 - 0.0008, 0.0, 0.040), (-W / 2 + 0.0005, 0.0, 0.040), 0.0054, "steel", segments=24), kit.cylinder("AntennaStub", (0.060, -0.002, H / 2 - 0.001), (0.060, -0.002, H / 2 + 0.0050), 0.0040, "rubber", segments=20, cap_radius=0.0034),
              kit.torus("CameraRim", (0.0, T / 2 + 0.0002, H / 2 - 0.0065), (0, 1, 0), 0.0026, 0.0006, "steel", segments=20, ring=6)]
    parts += [_box("PortRib", (-0.0150 + k * 0.0060, -0.0030, -H / 2 - 0.0026), (-0.0130 + k * 0.0060, 0.0030, -H / 2 - 0.0016), "polymer") for k in range(6)]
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


PREVIEW_AZIMUTH = {"bandana": 40, "scope": 55, "camera": 60, "suppressor": 50, "rope": -40, "nvg": 40, "thermal": 40, "ration": 60, "gas_mask": 50, "body_armor": 50, "backpack": 50, "tablet": 120, "stealth": 60, "card": 120, "pal_key": 120, "disc": 120, "medicine": 50}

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
