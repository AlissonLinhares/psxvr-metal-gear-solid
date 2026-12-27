"""Inventory items, the radar tablet and the backpack: original low-poly models at real-world
size, made from real objects as reference (nothing copied from any game; boxes and labels
carry only generic markings). Shaped through several review rounds with the user.

Run: blender -b --factory-startup --python items.py -- <output dir> [names...] [--preview]
Writes vr_item_<name>.glb per item (ids as in vr_items.gd FILES), plus vr_item_tablet.glb
(radar tablet: marker "Screen" = centre of the display, "ScreenSize" = its corner) and
vr_item_backpack.glb and vr_item_watch.glb (wrist watch of vr_watch.gd: mesh "Screen" = the
display surface with UVs 0..1, mesh "Glass" = the cover glass).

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

CIGS_ART = os.path.join(os.path.dirname(os.path.abspath(__file__)), "cigs_art", "cigs_print.png")
CIGS_ATLAS = (2048, 1408)
CIGS_RECTS = {      # pixel rectangles in cigs_print.png (see cigs_art/make_cigs_art.py)
    "front": (0, 0, 660, 1056), "back": (660, 0, 1320, 1056), "left": (1320, 0, 1584, 1056),
    "right": (1584, 0, 1848, 1056), "top": (0, 1080, 660, 1344), "filter": (700, 1080, 1000, 1380),
}

def _atlas_uv(rect, s, t):
    """Atlas UV of a point (s, t in 0..1 from the rectangle's top left)."""
    x0, y0, x1, y1 = rect
    return ((x0 + s * (x1 - x0)) / CIGS_ATLAS[0], 1.0 - (y0 + t * (y1 - y0)) / CIGS_ATLAS[1])

def cigs():
    """Soft cigarette pack (55 x 22 x 88 mm) with printed sides (atlas cigs_art/cigs_print.png,
    material "CigsPrint"): foil top torn open on one side, three filters inside and one cigarette
    pulled up. Front faces +Y, origin at the middle of the bottom."""
    W, D, H = 0.055, 0.022, 0.088
    pack = kit.box("Pack", (-W / 2, -D / 2, 0.0), (W / 2, D / 2, H), "white")
    mod = pack.modifiers.new("round", 'BEVEL')
    mod.width, mod.segments, mod.limit_method = 0.0016, 3, 'NONE'
    kit.apply_modifiers(pack)
    hole = (0.0088, 0.0255, -0.0088, 0.0088)                       # torn opening (x0, x1, y0, y1)
    kit.cut(pack, kit.box("Opening", (hole[0], hole[2], H - 0.016), (hole[1], hole[3], H + 0.01), "white"))
    # Print on the outside by the way each face looks; the opening's inside is foil (palette).
    mesh = pack.data
    bm = bmesh.new()
    bm.from_mesh(mesh)
    uv = bm.loops.layers.uv.active
    inside = []
    for f in bm.faces:
        c, n = f.calc_center_median(), f.normal
        if hole[0] - 1e-5 < c.x < hole[1] + 1e-5 and abs(c.y) < hole[3] + 1e-5 and H - 0.0161 < c.z < H - 1e-5:
            inside.append(f)
            continue
        for loop in f.loops:
            p = loop.vert.co
            v = 1.0 - p.z / H
            if n.z > 0.8:
                loop[uv].uv = _atlas_uv(CIGS_RECTS["top"], 0.5 - p.x / W, 0.5 + p.y / D)
            elif abs(n.y) >= abs(n.x):
                name = "front" if n.y > 0 else "back"
                loop[uv].uv = _atlas_uv(CIGS_RECTS[name], 0.5 + (-p.x if n.y > 0 else p.x) / W, v)
            else:
                name = "right" if n.x > 0 else "left"
                loop[uv].uv = _atlas_uv(CIGS_RECTS[name], 0.5 + (p.y if n.x > 0 else -p.y) / D, v)
    lining = bm.copy()
    keep = {f.index for f in inside}
    bmesh.ops.delete(bm, geom=inside, context='FACES')
    bmesh.ops.delete(lining, geom=[f for f in lining.faces if f.index not in keep], context='FACES')
    bm.to_mesh(mesh)
    bm.free()
    foil = bpy.data.objects.new("Lining", bpy.data.meshes.new("Lining"))
    bpy.context.scene.collection.objects.link(foil)
    lining.to_mesh(foil.data)
    lining.free()
    kit.paint(foil, "graphite")
    kit._smooth(pack)

    printed = bpy.data.materials.new("CigsPrint")
    printed.use_nodes = True
    bsdf = printed.node_tree.nodes.get("Principled BSDF")
    tex = printed.node_tree.nodes.new("ShaderNodeTexImage")
    tex.image = bpy.data.images.load(CIGS_ART, check_existing=True)
    printed.node_tree.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.5

    # Torn foil lip round the opening: thin flaps bent up and outwards, uneven.
    dull = [foil]
    x0, x1, y0, y1 = hole
    edges = (((x0, y0), (x1, y0), (0, -1)), ((x1, y1), (x0, y1), (0, 1)), ((x0, y1), (x0, y0), (-1, 0)))
    heights = (0.0022, 0.0034, 0.0016, 0.0040, 0.0024, 0.0030, 0.0014)
    for e, (a, b, out) in enumerate(edges):
        def flap(u, v, a=a, b=b, out=out, e=e):
            tall = heights[(int(round(u * 8)) * 3 + e) % 7] * (0.35 if u in (0.0, 1.0) else 1.0)
            lean = (0.0005 + 0.0010 * v) * v
            return (a[0] + (b[0] - a[0]) * u + out[0] * lean, a[1] + (b[1] - a[1]) * u + out[1] * lean, H - 0.0006 + tall * v)
        dull.append(kit.sheet("Foil", 8, 2, flap, "engrave", thickness=0.00015))

    sticks, ends = [pack], []
    r = 0.0038
    for x, y, tip, lean in ((0.0130, -0.0043, 0.0895, 0.0), (0.0211, -0.0043, 0.0888, 0.0), (0.0211, 0.0043, 0.0892, 0.0), (0.0130, 0.0040, 0.1100, 0.0012)):
        filt = kit.cylinder("Filter", (x, y, H - 0.0159), (x + lean, y, tip), r, "white", segments=24)
        layer = filt.data.uv_layers.active.data
        for poly in filt.data.polygons:
            wrap = [math.atan2(filt.data.vertices[filt.data.loops[i].vertex_index].co.y - y,
                               filt.data.vertices[filt.data.loops[i].vertex_index].co.x - x - lean * (filt.data.vertices[filt.data.loops[i].vertex_index].co.z - H + 0.0159) / (tip - H + 0.0159)) for i in poly.loop_indices]
            if max(wrap) - min(wrap) > math.pi:
                wrap = [w + 2 * math.pi if w < 0 else w for w in wrap]
            for i, w in zip(poly.loop_indices, wrap):
                z = filt.data.vertices[filt.data.loops[i].vertex_index].co.z
                layer[i].uv = _atlas_uv(CIGS_RECTS["filter"], min(max(w / (2 * math.pi) * 0.96 + 0.5, 0.0), 0.999) if max(wrap) <= math.pi else (w - math.pi) / (2 * math.pi) * 0.96, min((tip - z) / 0.025, 1.0))
        sticks.append(filt)
        ends.append(kit.cylinder("FilterEnd", (x + lean, y, tip - 0.0002), (x + lean, y, tip + 0.00005), r * 0.88, "white", segments=24))
    front = kit.join("PackPrint", *sticks)
    _own(front, printed)
    return [front, kit.join("Cigs", *dull, *ends)]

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

DISC_ART = os.path.join(os.path.dirname(os.path.abspath(__file__)), "disc_art", "disc_print.png")
DISC_ATLAS = 2048
DISC_RECTS = {      # pixel rectangles in disc_print.png (see disc_art/make_disc_art.py)
    "cover": (0, 0, 1024, 1024), "label": (1024, 0, 2048, 1024), "back": (55, 1024, 1225, 2024),
    "spine_l": (0, 1024, 55, 2024), "spine_r": (1225, 1024, 1280, 2024),
    "note": (1280, 1024, 2048, 1536), "tape": (1280, 1560, 2048, 1688),
}

def _disc_materials():
    """Own materials of the optical disc (kept by kit.assign_material): the printed atlas and
    the clear polystyrene of the case."""
    printed = bpy.data.materials.get("DiscPrint")
    if printed is None:
        printed = bpy.data.materials.new("DiscPrint")
        printed.use_nodes = True
        bsdf = printed.node_tree.nodes.get("Principled BSDF")
        tex = printed.node_tree.nodes.new("ShaderNodeTexImage")
        tex.image = bpy.data.images.load(DISC_ART, check_existing=True)
        printed.node_tree.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
        printed.node_tree.nodes.active = tex
        bsdf.inputs["Roughness"].default_value = 0.62
    clear = bpy.data.materials.get("DiscCaseClear")
    if clear is None:
        clear = bpy.data.materials.new("DiscCaseClear")
        clear.use_nodes = True
        bsdf = clear.node_tree.nodes.get("Principled BSDF")
        bsdf.inputs["Base Color"].default_value = (0.92, 0.95, 0.96, 1.0)
        bsdf.inputs["Roughness"].default_value = 0.04
        bsdf.inputs["IOR"].default_value = 1.59
        bsdf.inputs["Transmission Weight"].default_value = 1.0
        clear.surface_render_method = 'BLENDED'
    return printed, clear

def _own(obj, material):
    obj.data.materials.clear()
    obj.data.materials.append(material)
    obj["own_material"] = True
    return obj

def _print_mesh(name, outline, centre, right, up, rect, material, size, fan_from=None):
    """Flat printed surface: outline = [(s, t)] in metres on the print (s right, t up as the
    reader sees it, centred), mapped onto the atlas rectangle rect that covers size = (w, h)."""
    centre, right, up = Vector(centre), Vector(right).normalized(), Vector(up).normalized()
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    verts = [bm.verts.new(centre + right * s + up * t) for s, t in outline]
    if fan_from is None:
        faces = [bm.faces.new(verts)]
    else:                             # concave outline: fan from an inside point
        hub = bm.verts.new(centre + right * fan_from[0] + up * fan_from[1])
        faces = [bm.faces.new((hub, verts[k], verts[(k + 1) % len(verts)])) for k in range(len(verts))]
    x0, y0, x1, y1 = rect
    for loop in (l for f in faces for l in f.loops):
        d = loop.vert.co - centre
        s, t = d.dot(right), d.dot(up)
        px = x0 + (s / size[0] + 0.5) * (x1 - x0)
        py = y0 + (0.5 - t / size[1]) * (y1 - y0)
        loop[uv].uv = (px / DISC_ATLAS, 1.0 - py / DISC_ATLAS)
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    return _own(obj, material)

def _rect(w, h):
    return [(-w / 2, -h / 2), (w / 2, -h / 2), (w / 2, h / 2), (-w / 2, h / 2)]

def _turn(vec_a, vec_b, deg):
    a, b, r = Vector(vec_a), Vector(vec_b), math.radians(deg)
    return a * math.cos(r) + b * math.sin(r), b * math.cos(r) - a * math.sin(r)

def disc():
    """Optical disc: a standard CD jewel case (142 x 125 x 10.4 mm) in clear polystyrene with a
    black tray, a printed data CD-R (120 mm) and paper inserts: front cover and back inlay of the
    Metal Gear REX test data (ArmsTech), and a torn notepad scrap with Meryl's Codec frequency
    taped on the lid. Printed surfaces use the atlas disc_art/disc_print.png (material
    "DiscPrint"), the clear plastic its own material "DiscCaseClear"; the rest the palette.
    Front (lid) faces +Y, hinge on the right edge seen from the back (+X), origin at the middle of
    the bottom edge. "Lid" is a separate object with its origin on the hinge axis (Z): rotate it
    about local Z from 0 to ~110 deg to open the case."""
    printed, clear = _disc_materials()
    W, T, H = 0.142, 0.0104, 0.125
    wall = 0.0012
    yb = -T / 2                       # back face
    yf = T / 2                        # front face
    zc = H / 2
    FRONT_R, BACK_R, UP = (-1, 0, 0), (1, 0, 0), (0, 0, 1)

    # Base: clear back plate with the two spine walls; the back inlay sits inside it.
    base = kit.join("CaseBase",
                    kit.box("BackPlate", (-W / 2, yb, wall), (W / 2, yb + wall, H - wall), "white", bevel=0.0003),
                    *[kit.box("SpineWall", (x0, yb, wall), (x0 + wall, yb + 0.0074, H - wall), "white", bevel=0.0003)
                      for x0 in (-W / 2, W / 2 - wall)])
    _own(base, clear)
    inlay_y = yb + wall + 0.0001
    back_art = _print_mesh("BackInlay", _rect(0.138, 0.118), (0, inlay_y, zc), BACK_R, UP, DISC_RECTS["back"], printed, (0.138, 0.118))
    spines = [_print_mesh("SpineLeft", _rect(0.0065, 0.118), (-W / 2 + wall + 0.0001, yb + 0.0005 + 0.00325, zc), (0, -1, 0), UP, DISC_RECTS["spine_l"], printed, (0.0065, 0.118)),
              _print_mesh("SpineRight", _rect(0.0065, 0.118), (W / 2 - wall - 0.0001, yb + 0.0005 + 0.00325, zc), (0, 1, 0), UP, DISC_RECTS["spine_r"], printed, (0.0065, 0.118))]
    for s in spines:                  # printed side faces outwards
        s.data.flip_normals()

    # Black tray with the hub rosette, the finger recesses and the corner ribs.
    ty0, ty1 = inlay_y + 0.0002, inlay_y + 0.0020
    tray = [kit.box("Tray", (-W / 2 + wall + 0.0002, ty0, wall + 0.0004), (W / 2 - wall - 0.0002, ty1, H - wall - 0.0004), "polymer", bevel=0.0003)]
    tray.append(kit.cylinder("TrayWell", (0, ty1 - 0.0004, zc), (0, ty1 + 0.0001, zc), 0.0605, "rubber", segments=96))
    tray.append(kit.cylinder("HubBase", (0, ty1, zc), (0, ty1 + 0.0008, zc), 0.0118, "polymer", segments=48))
    for k in range(12):
        a = 2 * math.pi * (k + 0.5) / 12
        p = Vector((math.cos(a) * 0.0068, 0, math.sin(a) * 0.0068))
        tray.append(kit.box("HubTooth", (p.x - 0.0008, ty1, zc + p.z - 0.0008), (p.x + 0.0008, ty1 + 0.0030, zc + p.z + 0.0008), "polymer", bevel=0.0002))
    for x in (-W / 2 + 0.0080, W / 2 - 0.0080):
        for z in (0.0080, H - 0.0080):
            tray.append(kit.cylinder("TrayPost", (x, ty1, z), (x, ty1 + 0.0010, z), 0.0016, "polymer", segments=12))
    tray = kit.join("Tray", *tray)

    # The CD: silver disc (polycarbonate under aluminium), clear hub ring, printed label on top.
    cy0, cy1 = ty1 + 0.0006, ty1 + 0.0018
    cd = kit.cylinder("Disc", (0, cy0, zc), (0, cy1, zc), 0.060, "aluminium", segments=96)
    kit.cut(cd, kit.cylinder("Hole", (0, cy0 - 0.01, zc), (0, cy1 + 0.01, zc), 0.0075, "aluminium", segments=48))
    for poly in cd.data.polygons:
        poly.use_smooth = False
    # Label: flat annulus (outer ring to the centre hole) on the top face.
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    n = 96
    outer = [bm.verts.new((-math.cos(2 * math.pi * k / n) * 0.0598, cy1 + 0.00004, zc + math.sin(2 * math.pi * k / n) * 0.0598)) for k in range(n)]
    inner = [bm.verts.new((-math.cos(2 * math.pi * k / n) * 0.0076, cy1 + 0.00004, zc + math.sin(2 * math.pi * k / n) * 0.0076)) for k in range(n)]
    x0, y0, x1, y1 = DISC_RECTS["label"]
    for k in range(n):
        q = [inner[k], inner[(k + 1) % n], outer[(k + 1) % n], outer[k]]
        f = bm.faces.new(q)
        for loop in f.loops:
            s, t = -loop.vert.co.x, loop.vert.co.z - zc
            loop[uv].uv = ((x0 + (s / 0.12 + 0.5) * (x1 - x0)) / DISC_ATLAS, 1.0 - (y0 + (0.5 - t / 0.12) * (y1 - y0)) / DISC_ATLAS)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    for f in bm.faces:
        if f.normal.y < 0:
            f.normal_flip()
    mesh = bpy.data.meshes.new("DiscLabel")
    bm.to_mesh(mesh)
    bm.free()
    label = bpy.data.objects.new("DiscLabel", mesh)
    bpy.context.scene.collection.objects.link(label)
    _own(label, printed)

    # Lid: clear front plate wrapping the top and bottom edges, hinge knuckles on +X, tabs that
    # hold the front insert; the insert (cover), the note and its tape go with the lid.
    hinge = (W / 2 - 0.0016, yf - 0.0030, 0.0)
    shell = [kit.box("LidFront", (-W / 2, yf - wall, 0.0), (W / 2 - 0.0010, yf, H), "white", bevel=0.0004)]
    for z0, z1 in ((0.0, wall), (H - wall, H)):
        shell.append(kit.box("LidLip", (-W / 2, yb + 0.0006, z0), (W / 2 - 0.0034, yf, z1), "white", bevel=0.0003))
        for x in (-W / 2 + 0.030, -W / 2 + 0.062):
            shell.append(kit.box("LidTab", (x, yf - 0.0030, z0 + (wall if z0 == 0 else -0.0016)), (x + 0.010, yf - wall, z0 + (wall + 0.0016 if z0 == 0 else 0)), "white"))
    for z0, z1 in ((wall + 0.0002, wall + 0.0102), (H - wall - 0.0102, H - wall - 0.0002)):
        shell.append(kit.cylinder("Knuckle", (hinge[0], hinge[1], z0), (hinge[0], hinge[1], z1), 0.0019, "white", segments=20))
    shell.append(kit.box("InsertTab", (-W / 2 + 0.0008, yf - 0.0026, zc - 0.012), (-W / 2 + 0.0030, yf - wall, zc + 0.012), "white"))
    lid = _own(kit.join("Lid", *shell), clear)
    cover_x = W / 2 - 0.0165 - 0.060
    booklet = kit.box("Booklet", (cover_x - 0.060, yf - wall - 0.0009, zc - 0.060), (cover_x + 0.060, yf - wall - 0.0002, zc + 0.060), "white")
    cover = _print_mesh("CoverInsert", _rect(0.120, 0.120), (cover_x, yf - wall - 0.0001, zc), FRONT_R, UP, DISC_RECTS["cover"], printed, (0.120, 0.120))

    # Torn notepad scrap with Meryl's frequency, taped on the lid, sticking out past the edge.
    import random
    rnd = random.Random(14015)
    nw, nh = 0.072, 0.048
    torn = [(nw / 2 - nw * k / 18, nh / 2 - 0.0012 * rnd.random() - (0.0006 if k % 3 == 0 else 0)) for k in range(19)]
    outline = [(-nw / 2, -nh / 2), (nw / 2, -nh / 2)] + torn
    n_right, n_up = _turn(FRONT_R, UP, 6.0)
    n_centre = Vector((-0.040, yf + 0.00012, 0.040))
    note = _print_mesh("CodecNote", outline, n_centre, n_right, n_up, DISC_RECTS["note"], printed, (nw, nh), fan_from=(0, 0))
    note_back = _print_mesh("CodecNoteBack", list(reversed(outline)), n_centre + Vector((0, -0.00006, 0)), n_right, n_up, DISC_RECTS["note"], printed, (nw, nh), fan_from=(0, 0))
    del note_back["own_material"]
    note_back.data.materials.clear()
    kit.paint(note_back, "white")
    t_right, t_up = _turn(n_right, n_up, -78.0)
    t_centre = n_centre + n_right * (-nw / 2 + 0.006) + n_up * 0.004 + Vector((0, 0.0001, 0))
    tape = _print_mesh("NoteTape", [(-0.019, -0.0065), (0.019, -0.0062), (0.0192, 0.0064), (-0.0188, 0.0066)], t_centre, t_right, t_up, DISC_RECTS["tape"], printed, (0.038, 0.013))
    kit.set_origin(lid, hinge)
    for part in (booklet, cover, note, note_back, tape):
        kit.parent(part, lid)
    return [base, back_art, *spines, tray, cd, label, lid]

def keycard(color):
    """Level card: CARD KEY LV1, contact chip and a black magnetic stripe across the front."""
    card = _stack("Card", [(0.0425, 0.0267, 0.0030, -0.0004), (0.0428, 0.0270, 0.0032, -0.0002), (0.0428, 0.0270, 0.0032, 0.0002), (0.0425, 0.0267, 0.0030, 0.0004)], color)
    card.data.transform(Matrix.Translation((0, 0, 0.027)) @ Matrix.Rotation(math.radians(90), 4, 'X'))
    parts = [card]
    parts.append(_box("ChipBase", (-0.034, 0.0003, 0.012), (-0.022, 0.0007, 0.022), "brass"))
    for i in range(3):
        parts.append(_box("ChipLine", (-0.034, 0.0006, 0.014 + i * 0.003), (-0.022, 0.0008, 0.0145 + i * 0.003), "polymer"))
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
    # One label per card level (LV1..LV7), separate objects: the game shows the one it owns
    # (vr_items.gd show_card_level); only Level1 is rendered in the preview.
    labels = [kit.text("Level%d" % level, "CARD KEY LV%d" % level, (0.008, 0.0006, 0.027), 0.0075, 0.0002, "polymer", rotation=(math.radians(90), 0, math.radians(180)))
              for level in range(1, 8)]
    for label in labels[1:]:
        label.hide_render = True
    return [kit.join("Keycard", *parts)] + labels

# PAL key: matt black card the size of the card key (85.6 x 54 mm) with raised enamel shapes.
# Face coordinates (u, v): metres from the front's bottom-left corner as seen from the front
# (+Y); u grows to the viewer's right, which is -X.
PAL_W, PAL_H = 0.0856, 0.054
PAL_GROOVE = 0.0010                      # black grooves between the raised pieces
PAL_SYMBOL = (0.0050, 0.0509, 0.0210)    # top-left corner (u, v) and size of the small symbol
PAL_PANEL = (0.0594, PAL_H - 0.0007, PAL_W - 0.0007 - 0.0594, PAL_H - 0.0014)  # left, top, width, height
PAL_SHAPES = (("ShapeNormal", "pal_yellow"), ("ShapeHot", "pal_red"), ("ShapeCold", "pal_cyan"))


def _pal_plate(name, points, color, y0=0.0002, y1=0.0007):
    """Raised flat piece on the PAL key's front: polygon of face points (u, v)."""
    mesh = bpy.data.meshes.new(name)
    bm = bmesh.new()
    lo = [bm.verts.new((PAL_W / 2 - u, y0, v)) for u, v in points]
    hi = [bm.verts.new((PAL_W / 2 - u, y1, v)) for u, v in points]
    n = len(points)
    bm.faces.new(lo)
    bm.faces.new(hi)
    for i in range(n):
        bm.faces.new((lo[i], lo[(i + 1) % n], hi[(i + 1) % n], hi[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    return kit.paint(obj, color)


def _pal_symbol(strokes, color, width=0.075):
    """Small outlined symbol (top left): strokes are polylines in the symbol's unit square
    (x right, y down), drawn width wide with square caps so the joints close."""
    u0, v0, size = PAL_SYMBOL
    half = width * size / 2
    parts = []
    for line in strokes:
        points = [(u0 + x * size, v0 - y * size) for x, y in line]
        for (ua, va), (ub, vb) in zip(points, points[1:]):
            length = math.hypot(ub - ua, vb - va)
            du, dv = (ub - ua) / length * half, (vb - va) / length * half
            ua, va, ub, vb = ua - du, va - dv, ub + du, vb + dv
            parts.append(_pal_plate("Symbol", [(ua + dv, va - du), (ub + dv, vb - du), (ub - dv, vb + du), (ua - dv, va + du)], color))
    return parts


def _pal_panel(pieces, color, slits=()):
    """Coloured panel on the right: pieces are polygons in the panel's unit square (x right,
    y down) that tile it; each is shrunk so black grooves show between them. slits: grooves
    (x0, x1, y) cut into the pieces. The panel's corners follow the card's rounded corners."""
    left, top, width, height = PAL_PANEL
    parts = []
    for piece in pieces:
        points = kit.inset([(left + x * width, top - y * height) for x, y in piece], PAL_GROOVE / 2)
        parts.append(_pal_plate("Panel", points, color))
    panel = kit.join("Panel", *parts)
    for x0, x1, y in slits:
        u0, u1, v = left + x0 * width, left + x1 * width + 0.001, top - y * height
        kit.cut(panel, _box("Slit", (PAL_W / 2 - u1, 0.0, v - PAL_GROOVE / 2), (PAL_W / 2 - u0, 0.001, v + PAL_GROOVE / 2), color))
    edge = _stack("Edge", [(0.0428 - 0.0007, 0.0270 - 0.0007, 0.0024, -0.002), (0.0428 - 0.0007, 0.0270 - 0.0007, 0.0024, 0.002)], color)
    edge.data.transform(Matrix.Translation((0, 0, 0.027)) @ Matrix.Rotation(math.radians(90), 4, 'X'))
    mod = panel.modifiers.new("edge", 'BOOLEAN')
    mod.operation = 'INTERSECT'
    mod.solver = 'EXACT'
    mod.object = edge
    edge.hide_set(True)
    kit.apply_modifiers(panel)
    bpy.data.objects.remove(edge, do_unlink=True)
    return panel


def pal_key():
    """PAL key (Permissive Action Link key): matt black card, white "Permissive Action Link Key"
    lettering, a small outlined symbol top left and a raised coloured panel on the right. The
    key has three shapes, separate meshes: yellow "ShapeNormal", red "ShapeHot", cyan
    "ShapeCold"; vr_items.gd show_pal_shape shows the one the game has (GM_ShapeKeyState).
    Only the normal shape is rendered in the main preview."""
    card = _stack("Card", [(0.0425, 0.0267, 0.0030, -0.0004), (0.0428, 0.0270, 0.0032, -0.0002), (0.0428, 0.0270, 0.0032, 0.0002), (0.0425, 0.0267, 0.0030, 0.0004)], "pal_black")
    card.data.transform(Matrix.Translation((0, 0, 0.027)) @ Matrix.Rotation(math.radians(90), 4, 'X'))
    label = kit.text("Label", "Permissive Action Link Key", (PAL_W / 2 - 0.0285, 0.0004, 0.0047), 0.0064, 0.00015, "white", rotation=(math.radians(90), 0, math.radians(180)), bold=0.00012)
    # Condensed lettering: squeeze the line to the width left of the panel.
    xs = [v.co.x for v in label.data.vertices]
    middle, scale = (min(xs) + max(xs)) / 2, 0.0510 / (max(xs) - min(xs))
    for v in label.data.vertices:
        v.co.x = middle + (v.co.x - middle) * scale
    body = kit.join("PalKey", card, label)
    h = 0.075 / 2
    frame = [[(h, h), (1 - h, h), (1 - h, 1 - h), (h, 1 - h), (h, h)]]
    designs = {
        # Normal: nested L corners and a short bar (a squared "G").
        "ShapeNormal": (frame + [[(0.22, 1 - h), (0.22, 0.22), (1 - h, 0.22)], [(0.52, 0.60), (1 - h, 0.60)]],
                        [[(0, 0), (1, 0), (1, 0.06), (0.14, 0.06), (0.14, 1), (0, 1)],
                         [(0.14, 0.06), (1, 0.06), (1, 0.135), (0.34, 0.135), (0.34, 1), (0.14, 1)],
                         [(0.34, 0.135), (1, 0.135), (1, 1), (0.34, 1)]],
                        [(0.60, 1.0, 0.575)]),
        # Hot: bars top and bottom, a diagonal between them.
        "ShapeHot": (frame + [[(h, 0.22), (1 - h, 0.22)], [(h, 0.80), (1 - h, 0.80)], [(h + 0.03, 0.31), (1 - h - 0.03, 0.72)]],
                     [[(0, 0), (1, 0), (1, 0.065), (0, 0.065)],
                      [(0, 0.065), (1, 0.065), (1, 0.935)],
                      [(0, 0.065), (1, 0.935), (0, 0.935)],
                      [(0, 0.935), (1, 0.935), (1, 1), (0, 1)]], []),
        # Cold: long triangles pointing up and down (a "W").
        "ShapeCold": (frame + [[(0.17, h + 0.02), (0.33, 1 - h - 0.03), (0.5, h + 0.02), (0.67, 1 - h - 0.03), (0.83, h + 0.02)]],
                      [[(0, 0), (0.25, 1), (0, 1)],
                       [(0, 0), (0.5, 0), (0.25, 1)],
                       [(0.5, 0), (0.75, 1), (0.25, 1)],
                       [(0.5, 0), (1, 0), (0.75, 1)],
                       [(1, 0), (1, 1), (0.75, 1)]], []),
    }
    shapes = []
    for name, color in PAL_SHAPES:
        strokes, pieces, slits = designs[name]
        shape = kit.join(name, _pal_panel(pieces, color, slits), *_pal_symbol(strokes, color))
        shape.hide_render = name != "ShapeNormal"
        shapes.append(shape)
    return [body] + shapes


def _pal_key_previews(out):
    """Front renders of the hot and cold shapes too (the main previews show the normal one)."""
    view = dict(distance=None, azimuth=90, elevation=6)
    for shown, _ in PAL_SHAPES[1:]:
        for name, _ in PAL_SHAPES:
            bpy.data.objects[name].hide_render = name != shown
        kit.render_preview(os.path.join(out, "vr_item_pal_key_preview_%s.png" % shown[5:].lower()), **view)
    for name, _ in PAL_SHAPES:
        bpy.data.objects[name].hide_render = name != "ShapeNormal"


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

# Front view outline of a face (x across, z up; eyes at z 0.024): forehead, temples, cheekbones,
# jaw, chin. The mask covers it like a rubber facepiece.
MASK_FACE = [(0.000, 0.064), (0.030, 0.062), (0.055, 0.052), (0.070, 0.034), (0.076, 0.012), (0.074, -0.012),
             (0.068, -0.040), (0.056, -0.068), (0.040, -0.090), (0.020, -0.104), (0.000, -0.108)]
MASK_CENTRE = (0.0, -0.012)
MASK_EYE = (0.0335, 0.024)               # lens centre (x, z), mirrored
MASK_EYE_TILT = 11.0                     # degrees each lens looks outwards
MASK_LENS = 0.0215                       # clear radius of a lens

def _smoothstep(a, b, x):
    t = min(max((x - a) / (b - a), 0.0), 1.0)
    return t * t * (3.0 - 2.0 * t)

def _mask_edge(count):
    """MASK_FACE as a closed smooth outline: radius from MASK_CENTRE for each of count angles."""
    pts = MASK_FACE + [(-x, z) for x, z in reversed(MASK_FACE[1:-1])]
    for _ in range(3):                    # Chaikin
        pts = [tuple(p * w + q * (1 - w) for p, q in zip(pts[i], pts[(i + 1) % len(pts)])) for i in range(len(pts)) for w in (0.75, 0.25)]
    polar = sorted((math.atan2(z - MASK_CENTRE[1], x - MASK_CENTRE[0]) % (2 * math.pi), math.hypot(x - MASK_CENTRE[0], z - MASK_CENTRE[1])) for x, z in pts)
    polar = [(polar[-1][0] - 2 * math.pi, polar[-1][1])] + polar + [(polar[0][0] + 2 * math.pi, polar[0][1])]
    radii = []
    for i in range(count):
        a = 2 * math.pi * i / count
        k = next(k for k in range(1, len(polar)) if polar[k][0] >= a)
        (a0, r0), (a1, r1) = polar[k - 1], polar[k]
        radii.append(r0 + (r1 - r0) * (a - a0) / max(a1 - a0, 1e-9))
    return radii

def _mask_depth(x, z, dome):
    """Depth (y) of the facepiece in front of (x, z): dome plus the moulded brow, eye sockets,
    nose bridge, cheeks and chin."""
    def bump(cx, cz, wx, wz, height):
        return height * math.exp(-((abs(x) - cx) / wx) ** 2 - ((z - cz) / wz) ** 2)
    y = dome
    y += bump(0.033, 0.053, 0.026, 0.0055, 0.0075)       # brow over each eye
    y += bump(0.0, -0.004, 0.0075, 0.026, 0.0170)        # nose bridge
    y += bump(0.0, 0.050, 0.0045, 0.016, 0.0050)         # moulded seam up the forehead
    y -= bump(0.024, -0.016, 0.0100, 0.0110, 0.0060)     # hollows beside the nose
    for s in (-1, 1):                                    # flat, tilted seats for the lenses
        dx, dz = x - s * MASK_EYE[0], z - MASK_EYE[1]
        w = 1.0 - _smoothstep(0.0255, 0.0350, math.hypot(dx, dz))
        seat = 0.0950 - s * dx * math.tan(math.radians(MASK_EYE_TILT))
        y += (seat - y) * w
    return y

def _mask_surface(x, z, edge):
    """Depth (y) of the finished facepiece at (x, z); edge = _mask_edge(n)."""
    dx, dz = x - MASK_CENTRE[0], z - MASK_CENTRE[1]
    at = (math.atan2(dz, dx) % (2 * math.pi)) / (2 * math.pi) * len(edge)
    k = int(at) % len(edge)
    radius = edge[k] + (edge[(k + 1) % len(edge)] - edge[k]) * (at - int(at))
    up = math.sqrt(max(0.0, 1.0 - min(math.hypot(dx, dz) / radius, 1.0) ** (2 / 0.92)))      # cos(phi)
    dome = 0.0120 + 0.0850 * up ** 0.62
    return dome + (_mask_depth(x, z, dome) - dome) * _smoothstep(0.0, 0.25, up)

def _mask_side(y, z, edge):
    """Half width (x) of the facepiece at depth y and height z."""
    lo, hi = 0.030, 0.080
    for _ in range(24):
        mid = (lo + hi) / 2
        lo, hi = (mid, hi) if _mask_surface(mid, z, edge) > y else (lo, mid)
    return lo

def _mask_facepiece():
    """Smooth rubber shell, open at the back and at the two lenses, 3 mm thick, with a rolled
    edge and the inner face seal."""
    count, rings, thick = 88, 32, 0.0030
    edge = _mask_edge(count)
    def surface(i, j, inner):
        phi = math.pi / 2 * (j / rings)
        shrink = thick if inner else 0.0
        a, r = 2 * math.pi * i / count, (edge[i % count] - shrink) * math.sin(phi) ** 0.92
        x, z = MASK_CENTRE[0] + math.cos(a) * r, MASK_CENTRE[1] + math.sin(a) * r
        up = max(math.cos(phi), 0.0)
        dome = 0.0120 + 0.0850 * up ** 0.62
        return (x, dome + (_mask_depth(x, z, dome) - dome) * _smoothstep(0.0, 0.25, up) - shrink, z)
    bm = bmesh.new()
    layers = []
    for inner in (False, True):
        hub = bm.verts.new(surface(0, 0, inner))
        grid = [[bm.verts.new(surface(i, j, inner)) for i in range(count)] for j in range(1, rings + 1)]
        for i in range(count):
            n = (i + 1) % count
            quads = [(hub, grid[0][i], grid[0][n])] + [(grid[j][i], grid[j + 1][i], grid[j + 1][n], grid[j][n]) for j in range(rings - 1)]
            for quad in quads:
                bm.faces.new(quad if inner else tuple(reversed(quad)))
        layers.append(grid)
    for i in range(count):
        n = (i + 1) % count
        bm.faces.new((layers[0][-1][i], layers[0][-1][n], layers[1][-1][n], layers[1][-1][i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    mesh = bpy.data.meshes.new("Facepiece")
    bm.to_mesh(mesh)
    bm.free()
    shell = bpy.data.objects.new("Facepiece", mesh)
    bpy.context.scene.collection.objects.link(shell)
    kit.paint(shell, "black_rubber")
    for s in (-1, 1):
        centre, axis = _mask_lens(s)
        kit.cut(shell, kit.cylinder("LensHole", tuple(centre - axis * 0.03), tuple(centre + axis * 0.03), MASK_LENS + 0.0015, "black_rubber", segments=48))
    shell.data.set_sharp_from_angle(angle=math.radians(50))
    for poly in shell.data.polygons:
        poly.use_smooth = True
    rim = [surface(i, rings, False) for i in range(count)]
    rim = [(x * 0.985, y, z * 0.985) for x, y, z in rim]
    seal = kit.tube("Seal", rim + rim[:2], 0.0042, "rubber")
    return shell, seal

def _mask_lens(s):
    """Centre and outward axis of a lens (s = -1 or 1)."""
    t = math.radians(MASK_EYE_TILT)
    return Vector((s * MASK_EYE[0], 0.0950, MASK_EYE[1])), Vector((s * math.sin(t), math.cos(t), 0.0))

def _lathe_along(name, profile, start, axis, color, segments=48):
    """kit.lathe turned so that its height runs from start along axis."""
    obj = kit.lathe(name, profile, color, segments=segments)
    bm = bmesh.new()                      # one vertex on the axis, not a ring of them (shading)
    bm.from_mesh(obj.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-6)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.to_mesh(obj.data)
    bm.free()
    obj.data.set_sharp_from_angle(angle=math.radians(40))
    turn = Vector((0, 0, 1)).rotation_difference(Vector(axis).normalized()).to_matrix().to_4x4()
    obj.data.transform(Matrix.Translation(Vector(start)) @ turn)
    return obj

def _around(axis, count, phase=0.0):
    """count unit vectors around axis."""
    axis = Vector(axis).normalized()
    u = axis.cross(Vector((0, 0, 1))).normalized()
    w = axis.cross(u)
    return [u * math.cos(2 * math.pi * (k + phase) / count) + w * math.sin(2 * math.pi * (k + phase) / count) for k in range(count)]

def _mask_eyepiece(s):
    """Rubber socket, blackened retaining ring with screws, and the lens itself (own material)."""
    c, axis = _mask_lens(s)
    R = MASK_LENS
    parts = [
        _lathe_along("Socket", [(R + 0.0010, -0.0060), (R + 0.0075, -0.0045), (R + 0.0078, 0.0015), (R + 0.0060, 0.0040), (R + 0.0010, 0.0045), (R + 0.0010, -0.0060)], c, axis, "rubber"),
        _lathe_along("Ring", [(R, -0.0020), (R + 0.0056, 0.0030), (R + 0.0056, 0.0066), (R + 0.0046, 0.0076), (R + 0.0014, 0.0076), (R, 0.0062), (R, -0.0020)], c, axis, "watch_steel", segments=64)]
    for d in _around(axis, 6, 0.5):
        at = c + d * (R + 0.0030)
        parts.append(kit.cylinder("RingScrew", tuple(at + axis * 0.0070), tuple(at + axis * 0.0084), 0.0015, "steel", segments=12))
    for d in _around(axis, 24):                          # grip notches round the ring
        at = c + d * (R + 0.0056)
        parts.append(kit.cylinder("RingKnurl", tuple(at + axis * 0.0034), tuple(at + axis * 0.0064), 0.0008, "watch_steel", segments=6))
    lens = _lathe_along("Lens", [(R + 0.0004, 0.0010), (R + 0.0004, 0.0032), (R * 0.80, 0.0046), (R * 0.45, 0.0056), (0.0, 0.0060), (0.0, 0.0034), (R * 0.6, 0.0026), (R + 0.0004, 0.0010)], c, axis, "glass", segments=48)
    return parts, lens

def _mask_canister():
    """Front filter: threaded collar, pressed olive drum with a label, knurled cap with inlet
    holes. Same place and size as always (the hand pose in vr_grips.json holds the mask here)."""
    c0, c1 = Vector((0, 0.116, -0.060)), Vector((0, 0.162, -0.0738))
    axis = (c1 - c0).normalized()
    parts = [
        _lathe_along("Collar", [(0.0, -0.034), (0.0270, -0.034), (0.0265, -0.012), (0.0240, -0.009), (0.0240, -0.006), (0.0262, -0.005), (0.0262, 0.001), (0.0, 0.001)], c0, axis, "rubber"),
        _lathe_along("Drum", [(0.0, 0.0), (0.0262, 0.0), (0.0288, 0.0020), (0.0288, 0.0070), (0.0276, 0.0082), (0.0276, 0.0098), (0.0288, 0.0110), (0.0288, 0.0280),
                              (0.0276, 0.0292), (0.0276, 0.0308), (0.0288, 0.0320), (0.0288, 0.0385), (0.0, 0.0385)], c0, axis, "olive", segments=64),
        _lathe_along("Cap", [(0.0, 0.0380), (0.0302, 0.0380), (0.0310, 0.0390), (0.0310, 0.0450), (0.0298, 0.0466), (0.0262, 0.0470), (0.0250, 0.0452), (0.0, 0.0452)], c0, axis, "parkerized", segments=64)]
    for d in _around(axis, 36):
        parts.append(kit.cylinder("CapKnurl", tuple(c0 + axis * 0.0394 + d * 0.0310), tuple(c0 + axis * 0.0448 + d * 0.0310), 0.0009, "parkerized", segments=5))
    face = c0 + axis * 0.0452
    for count, radius in ((1, 0.0), (6, 0.0075), (12, 0.0145), (18, 0.0212)):
        for d in _around(axis, count):
            parts.append(kit.cylinder("Inlet", tuple(face + d * radius - axis * 0.001), tuple(face + d * radius + axis * 0.0002), 0.0020, "bore", segments=12))
    parts.append(kit.torus("CapRing", tuple(face), tuple(axis), 0.0180, 0.0005, "parkerized", segments=48, ring=6))
    # Label plate on the drum's upper right, three printed lines.
    ring = lambda a, h, r: c0 + axis * h + (Vector((1, 0, 0)) * math.cos(a) + axis.cross(Vector((-1, 0, 0))).normalized() * math.sin(a)) * r
    def patch(name, a0, a1, h0, h1, r, color):
        return kit.sheet(name, 10, 1, lambda u, v: tuple(ring(a0 + (a1 - a0) * u, h0 + (h1 - h0) * v, r)), color, thickness=0.0001)
    for turn in (0.35, math.pi - 1.45):
        parts.append(patch("Label", turn, turn + 1.1, 0.0125, 0.0265, 0.02895, "cloth"))
        for k, wide in enumerate((0.92, 0.70, 0.80)):
            parts.append(patch("LabelLine", turn + 0.09, turn + 0.09 + wide, 0.0150 + k * 0.0036, 0.0164 + k * 0.0036, 0.02915, "bore"))
    return parts

def _mask_side_filter(s):
    """Side inlet valve: ribbed body and a slotted cap."""
    p0, p1 = Vector((s * 0.050, 0.067, -0.050)), Vector((s * 0.0865, 0.0738, -0.0632))
    axis = (p1 - p0).normalized()
    length = (p1 - p0).length
    parts = [
        _lathe_along("SideBody", [(0.0, 0.0), (0.0200, 0.0), (0.0200, 0.0120), (0.0168, 0.0150), (0.0168, length - 0.009), (0.0, length - 0.009)], p0, axis, "black_rubber", segments=40),
        _lathe_along("SideCap", [(0.0, length - 0.0100), (0.0182, length - 0.0100), (0.0190, length - 0.0090), (0.0190, length - 0.0020), (0.0176, length), (0.0140, length), (0.0130, length - 0.0012), (0.0, length - 0.0012)], p0, axis, "olive", segments=48)]
    for d in _around(axis, 20):
        parts.append(kit.cylinder("SideRib", tuple(p0 + axis * 0.0150 + d * 0.0168), tuple(p0 + axis * (length - 0.0105) + d * 0.0168), 0.0009, "black_rubber", segments=6))
    face = p0 + axis * (length - 0.0012)
    for count, radius in ((1, 0.0), (6, 0.0050), (12, 0.0098)):
        for d in _around(axis, count):
            parts.append(kit.cylinder("SideHole", tuple(face + d * radius - axis * 0.001), tuple(face + d * radius + axis * 0.0002), 0.0015, "bore", segments=10))
    return parts

def _mask_strap():
    """One belt-like strap at brow height, from the tabs on the mask's sides round the back of
    the head: the only strap (the user's choice)."""
    z, edge = 0.040, _mask_edge(88)
    path = []
    for i in range(49):
        a = math.radians(6 - 192 * i / 48)               # right buckle, round the back, left buckle
        path.append((math.cos(a) * 0.080, math.sin(a) * 0.100 + 0.012, z + 0.004 * math.sin(math.pi * i / 48)))
    belt = kit.strap("HeadBelt", path, 0.018, 0.0028, "rubber", across=(0, 0, 1))
    kit._smooth(belt)
    parts = [belt]
    for dz in (-0.0065, 0.0065):                         # stitched edges
        parts.append(kit.tube("Stitch", [(x * 1.018, 0.012 + (y - 0.012) * 1.015, h + dz) for x, y, h in path[4:-4]], 0.0005, "graphite"))
    for s in (-1, 1):
        # Tab moulded on the mask, following its side, held by a stud; the buckle behind it.
        x0 = _mask_side(0.0580, z, edge) + 0.0014
        tab = []
        for k in range(8):
            t = k / 7
            y = 0.0580 - 0.0380 * t
            tab.append((s * max(x0 + (0.0800 - x0) * t ** 0.8, _mask_side(y, z, edge) + 0.0014), y, z))
        strap = kit.strap("Tab", tab, 0.0220, 0.0040, "black_rubber", across=(0, 0, 1))
        kit._smooth(strap)
        parts.append(strap)
        x, y, _ = tab[2]
        parts.append(kit.cylinder("Stud", (x - s * 0.0010, y - 0.0005, z), (x + s * 0.0032, y + 0.0016, z), 0.0048, "steel", segments=24))
        for lo, hi in (((0.0195, -0.0125), (0.0225, 0.0125)), ((0.0045, -0.0125), (0.0075, 0.0125)), ((0.0045, 0.0100), (0.0225, 0.0125)), ((0.0045, -0.0125), (0.0225, -0.0100)), ((0.0120, -0.0110), (0.0145, 0.0110))):
            xs = sorted((s * 0.0800, s * 0.0840))
            parts.append(_box("Buckle", (xs[0], lo[0], z + lo[1]), (xs[1], hi[0], z + hi[1]), "steel", bevel=0.0006))
        tail = [(s * math.cos(a) * 0.0828, math.sin(a) * 0.1030 + 0.012, z) for a in (math.radians(-4 - 5 * k) for k in range(8))]
        parts.append(kit.strap("StrapEnd", tail, 0.0160, 0.0022, "rubber", across=(0, 0, 1)))
        kit._smooth(parts[-1])
    def pad(u, v):
        a = math.radians(-90 + (u - 0.5) * 48)
        return (math.cos(a) * 0.080, math.sin(a) * 0.1035 + 0.012, z + 0.004 + (v - 0.5) * 0.034 * (1 - 0.35 * abs(2 * u - 1) ** 3))
    parts.append(kit.sheet("BackPad", 16, 4, pad, "black_rubber", thickness=0.0050))
    return parts

def _mask_own_lens(lens):
    """Tinted clear lens: its own material, made transparent in vr_items.gd ("MaskLens")."""
    tint = bpy.data.materials.new("MaskLens")
    tint.use_nodes = True
    bsdf = tint.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (0.05, 0.08, 0.07, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.05
    bsdf.inputs["Alpha"].default_value = 0.55
    tint.surface_render_method = 'BLENDED'
    return _own(lens, tint)

def gas_mask():
    """Full-face military gas mask: smooth rubber facepiece that follows a face, two tilted
    round lenses to see through, a front filter canister, two side valves, an outlet valve
    under the chin and one strap round the back of the head."""
    parts = [*_mask_facepiece(), *_mask_canister(), *_mask_strap()]
    lenses = []
    for s in (-1, 1):
        eye, lens = _mask_eyepiece(s)
        parts += [*eye, *_mask_side_filter(s)]
        lenses.append(lens)
    # Outlet valve below the canister.
    c = Vector((0, 0.074, -0.0880))
    axis = Vector((0, 0.72, -0.69)).normalized()
    parts.append(_lathe_along("Outlet", [(0.0, -0.005), (0.0165, -0.005), (0.0165, 0.0030), (0.0140, 0.0056), (0.0, 0.0056)], c, axis, "rubber", segments=40))
    for k in range(-2, 3):
        half = math.sqrt(0.0115 ** 2 - (k * 0.0042) ** 2)
        up = axis.cross(Vector((1, 0, 0))).normalized()
        slot = _box("OutletSlot", (-half, -0.0007, -0.0002), (half, 0.0007, 0.0004), "bore")
        slot.data.transform(Matrix.Translation(c + axis * 0.0056 + up * k * 0.0042) @ Matrix((Vector((1, 0, 0)), -up, axis)).transposed().to_4x4())
        parts.append(slot)
    # Inner nose cup: covers the backs of the canister and the side valves.
    def cup(u, v):
        a, b = 2 * math.pi * u, math.pi / 2 * v
        return (math.cos(a) * 0.0500 * math.sin(b) ** 0.8, 0.0830 - 0.0400 * math.cos(b), -0.0500 + math.sin(a) * 0.0360 * math.sin(b) ** 0.8)
    parts.append(kit.sheet("NoseCup", 32, 10, cup, "rubber", thickness=0.0015))
    clear = _mask_own_lens(kit.join("Lenses", *lenses))
    return [kit.join("GasMask", *parts), clear]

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


# ---- Tactical wrist watch (vr_watch.gd) ------------------------------------------------
# Original rugged octagonal design, no brand, landscape (wide along the forearm). Blender frame: face up (+Z), 12 o'clock +Y,
# 3 o'clock +X, case bottom at z = 0 (Godot: face +Y, 12 o'clock -Z, 3 o'clock +X). The strap
# wraps an elliptical wrist centred 24 mm under the case (Y half 35 mm, Z half 25 mm).
WATCH_W, WATCH_D, WATCH_CHAMFER = 0.030, 0.025, 0.0115  # case half width (X) / depth (Y), corner cut: 60 x 50 mm
WATCH_GLASS_INSET = 0.0070                              # glass / screen outline, inset from the case: 46 x 36 mm
WATCH_SCREEN_Z = 0.0118
WATCH_BEZEL_TOP = 0.0138
WRIST_C, WRIST_Y, WRIST_Z = -0.024, 0.035, 0.025
STRAP_HALF, STRAP_THICK = 0.013, 0.0028                 # 26 mm strap

def _oct(inset, z=0.0):
    """Case outline shrunk by inset (counter-clockwise seen from above, starting at 6 o'clock)."""
    w, d = WATCH_W - inset, WATCH_D - inset
    c = WATCH_CHAMFER - inset * (2 - math.sqrt(2))
    return [(-w + c, -d, z), (w - c, -d, z), (w, -d + c, z), (w, d - c, z),
            (w - c, d, z), (-w + c, d, z), (-w, d - c, z), (-w, -d + c, z)]

def _mesh(name, bm, color):
    mesh = bpy.data.meshes.new(name)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    return kit.paint(obj, color)

def _loft(name, rings, color, closed=False):
    """Solid through rings of points (same count each): capped ends, or a closed ring profile."""
    bm = bmesh.new()
    verts = [[bm.verts.new(p) for p in ring] for ring in rings]
    n, m = len(rings), len(rings[0])
    pairs = list(zip(range(n - 1), range(1, n))) + ([(n - 1, 0)] if closed else [])
    for a, b in pairs:
        for i in range(m):
            j = (i + 1) % m
            bm.faces.new((verts[a][i], verts[a][j], verts[b][j], verts[b][i]))
    if not closed:
        bm.faces.new(list(reversed(verts[0])))
        bm.faces.new(verts[-1])
    return _mesh(name, bm, color)

def _bevel(obj, width, segments=2, angle=30):
    mod = obj.modifiers.new("bevel", 'BEVEL')
    mod.width = width
    mod.segments = segments
    mod.limit_method = 'ANGLE'
    mod.angle_limit = math.radians(angle)
    mod.miter_outer = 'MITER_ARC'
    kit.apply_modifiers(obj)
    return obj

def _shade(obj, angle=50):
    for poly in obj.data.polygons:
        poly.use_smooth = True
    try:
        obj.data.set_sharp_from_angle(angle=math.radians(angle))
    except AttributeError:
        pass
    return obj

def _engrave(target, cutters):
    """Cut all cutters out of target in one exact boolean (cutters may overlap each other)."""
    if not cutters:
        return target
    cutter = kit.join("Cutter", *cutters) if len(cutters) > 1 else cutters[0]
    mod = target.modifiers.new("engrave", 'BOOLEAN')
    mod.operation = 'DIFFERENCE'
    mod.solver = 'EXACT'
    mod.use_self = True
    mod.use_hole_tolerant = True
    mod.object = cutter
    cutter.hide_set(True)
    kit.apply_modifiers(target)
    bpy.data.objects.remove(cutter, do_unlink=True)
    return target

def _placed(obj, matrix):
    obj.data.transform(matrix)
    return obj

def _flat_text(name, body, centre, size, depth, color, angle):
    """Lettering lying flat on a face looking up (+Z), its letters' up turned by angle."""
    curve = bpy.data.curves.new(name, 'FONT')
    curve.body = body
    curve.size = size
    curve.extrude = depth / 2
    curve.align_x = 'CENTER'
    curve.align_y = 'CENTER'
    curve.space_character = 1.15
    obj = bpy.data.objects.new(name, curve)
    bpy.context.scene.collection.objects.link(obj)
    obj.matrix_world = Matrix.Translation(Vector(centre)) @ Matrix.Rotation(angle, 4, 'Z')
    return kit._to_mesh(obj, color)

class _WristPath:
    """Strap centre path around the wrist in the YZ plane, by arc length s from the top
    (s grows towards 12 o'clock, down the 12 o'clock side, under the wrist and back up).
    The upper half is a superellipse so the strap leaves the housings flat; the lower half
    follows the wrist ellipse."""
    def __init__(self, steps=2880, gap=0.0005):
        pts = []
        for i in range(steps):
            t = 2 * math.pi * i / steps
            s, c = math.sin(t), math.cos(t)
            p = 0.4 if c > 0 else 1.0
            a, b = WRIST_Y + gap, WRIST_Z + gap
            pts.append(Vector((0.0, math.copysign(abs(s) ** p, s) * a, WRIST_C + math.copysign(abs(c) ** p, c) * b)))
        self.points = pts
        self.lengths = [0.0]
        for i in range(steps):
            self.lengths.append(self.lengths[-1] + (pts[(i + 1) % steps] - pts[i]).length)
        self.total = self.lengths[-1]

    def at_y(self, y):
        """Arc length where the 12 o'clock side of the strap reaches y (y > 0)."""
        for i in range(len(self.points) // 4):
            if self.points[i].y >= y:
                return self.lengths[i]
        return self.lengths[len(self.points) // 4]

    def frame(self, s, lift=0.0):
        """Matrix at arc length s: X across the strap, Y along it, Z out of the wrist; origin
        on the strap's inner surface raised by lift."""
        s %= self.total
        n = len(self.points)
        lo, hi = 0, n
        while hi - lo > 1:
            mid = (lo + hi) // 2
            if self.lengths[mid] <= s:
                lo = mid
            else:
                hi = mid
        i = lo
        f = (s - self.lengths[i]) / max(self.lengths[i + 1] - self.lengths[i], 1e-9)
        p = self.points[i].lerp(self.points[(i + 1) % n], f)
        tangent = (self.points[(i + 2) % n] - self.points[(i - 1) % n]).normalized()
        normal = Vector((0.0, -tangent.z, tangent.y))
        across = Vector((1.0, 0.0, 0.0))
        origin = p + normal * lift
        return Matrix(((across.x, tangent.x, normal.x, origin.x), (across.y, tangent.y, normal.y, origin.y),
                       (across.z, tangent.z, normal.z, origin.z), (0, 0, 0, 1)))

def _strap_profile(half, thick, radius=0.0009, seg=3):
    pts = []
    for cx, cy, a0 in ((half - radius, thick - radius, 0), (-half + radius, thick - radius, 90),
                       (-half + radius, radius, 180), (half - radius, radius, 270)):
        for k in range(seg + 1):
            a = math.radians(a0 + 90 * k / seg)
            pts.append((cx + radius * math.cos(a), cy + radius * math.sin(a)))
    return pts

def _strap_sweep(name, path, s0, s1, lift, tip=0.0, step=0.0011):
    """Rubber strap from s0 to s1 along the wrist path; lift(s) raises it off the wrist (for
    the end lying over the buckle strap); tip > 0 rounds the s1 end over that length."""
    profile = _strap_profile(STRAP_HALF, STRAP_THICK)
    count = max(2, int(abs(s1 - s0) / step))
    bm = bmesh.new()
    rings = []
    for k in range(count + 1):
        s = s0 + (s1 - s0) * k / count
        width = 1.0
        if tip > 0 and abs(s1 - s) < tip:
            u = 1.0 - abs(s1 - s) / tip
            width = max(math.sqrt(max(1.0 - u * u, 0.0)), 0.18)
        m = path.frame(s, lift(s))
        rings.append([bm.verts.new(m @ Vector((x * width, 0.0, y))) for x, y in profile])
    for a, b in zip(rings, rings[1:]):
        for i in range(len(profile)):
            j = (i + 1) % len(profile)
            bm.faces.new((a[i], a[j], b[j], b[i]))
    bm.faces.new(list(reversed(rings[0])))
    bm.faces.new(rings[-1])
    return _shade(_mesh(name, bm, "black_rubber"), 40)

def _watch_case():
    parts = []
    # Body: bevelled caseback edge, straight flanks, a chamfered shoulder under the bezel.
    case = _loft("Case", [_oct(0.0032, 0.0), _oct(0.0, 0.0024), _oct(0.0, 0.0086), _oct(0.0014, 0.0104)], "graphite")
    _bevel(case, 0.00035, 2, 25)
    # Buttons on the 3 o'clock flank, each between two guard shoulders, with a rubber gasket.
    w = WATCH_W
    for yc in (-0.0080, 0.0080):
        parts.append(_box("Gasket", (w - 0.0004, yc - 0.0036, 0.0034), (w + 0.0004, yc + 0.0036, 0.0078), "rubber", bevel=0.0003))
        pusher = _box("Pusher", (w - 0.0003, yc - 0.0031, 0.0039), (w + 0.0021, yc + 0.0031, 0.0073), "watch_steel", bevel=0.0006)
        _engrave(pusher, [_box("PusherRib", (w + 0.0017, yc - 0.0040, z - 0.00025), (w + 0.0030, yc + 0.0040, z + 0.00025), "watch_steel")
                          for z in (0.0048, 0.0056, 0.0064)])
        parts.append(pusher)
        for dy in (-0.0045, 0.0045):
            parts.append(_box("ButtonGuard", (w - 0.0008, yc + dy - 0.0009, 0.0026), (w + 0.0028, yc + dy + 0.0009, 0.0086), "graphite", bevel=0.0006))
    # Reinforced corners: a raised block on each diagonal flank with a cross-hatched grip face.
    for sx, sy in ((1, 1), (-1, 1), (-1, -1), (1, -1)):
        ring = _oct(0.0)
        i = {(1, -1): 1, (1, 1): 3, (-1, 1): 5, (-1, -1): 7}[(sx, sy)]
        a, b = Vector(ring[i][:2]), Vector(ring[(i + 1) % 8][:2])
        mid, along = (a + b) / 2, (b - a).normalized()
        out = Vector((along.y, -along.x))           # outline runs counter-clockwise: right = out
        # Local X = out of the flank, Y = along it, Z = up (right-handed).
        frame = Matrix(((out.x, along.x, 0, mid.x), (out.y, along.y, 0, mid.y), (0, 0, 1, 0), (0, 0, 0, 1)))
        half = (b - a).length / 2 - 0.0012
        guard = _box("CornerGuard", (-0.0018, -half, 0.0014), (0.0012, half, 0.0098), "graphite", bevel=0.0006)
        hatch = []
        for slope in (1, -1):
            for k in range(-14, 15):
                cut = _box("Hatch", (0.00085, -0.012, -0.00022), (0.0030, 0.012, 0.00022), "graphite")
                cut.data.transform(Matrix.Translation((0, 0, 0.0056)) @ Matrix.Rotation(math.radians(45 * slope), 4, 'X')
                                   @ Matrix.Translation((0, 0, k * 0.00125)))
                hatch.append(cut)
        _engrave(guard, hatch)
        parts.append(_placed(guard, frame))
    # Strap housings at 12 and 6 o'clock: stepped blocks curving down over the strap ends.
    d = WATCH_D
    for side in (1, -1):
        outline = [(d - 0.0012, 0.0066), (d + 0.0038, 0.0066), (d + 0.0058, 0.0046), (d + 0.0060, -0.0040),
                   (d + 0.0030, -0.0034), (d - 0.0012, -0.0010)]
        if side < 0:
            outline = [(-y, z) for y, z in reversed(outline)]
        parts.append(kit.prism("Housing", kit.inset(outline, 0.0007), STRAP_HALF + 0.0025, "graphite", bevel=0.0007))
        parts.append(_box("HousingStep", (-STRAP_HALF - 0.0003, side * (d + 0.0004) - 0.0016, 0.0066), (STRAP_HALF + 0.0003, side * (d + 0.0004) + 0.0016, 0.0076), "graphite", bevel=0.0004))
        for x in (-STRAP_HALF - 0.0026, STRAP_HALF + 0.0026):     # spring bar ends
            parts.append(kit.cylinder("SpringBar", (x, side * (d + 0.0035), 0.0008), (x + math.copysign(0.0004, x), side * (d + 0.0035), 0.0008), 0.0007, "watch_steel", segments=12))
    body = kit.join("Case", case, *parts)
    return _shade(body, 40)

def _watch_bezel():
    g = WATCH_GLASS_INSET
    profile = [(0.0012, 0.0100), (0.0012, 0.0128), (0.0021, WATCH_BEZEL_TOP), (0.0052, WATCH_BEZEL_TOP),
               (g, 0.0127), (g, 0.0112), (g, 0.0100)]
    bezel = _loft("Bezel", [_oct(i, z) for i, z in profile], "graphite", closed=True)
    _bevel(bezel, 0.0003, 2, 30)
    top, mid = WATCH_BEZEL_TOP, 0.0036          # bezel top, flat band centre inset
    cutters, fills = [], []
    # Screw counterbores on the four corner chamfers.
    screw_at = []
    ring = _oct(mid)
    for i in (1, 3, 5, 7):
        p = (Vector(ring[i]) + Vector(ring[(i + 1) % 8])) / 2
        screw_at.append((p.x, p.y))
        cutters.append(kit.cylinder("Counterbore", (p.x, p.y, top - 0.0005), (p.x, p.y, top + 0.001), 0.00185, "graphite", segments=24))
    # Engraved, paint-filled markings: OPEN / DOWN beside the buttons, II at 3 and 9 o'clock.
    x3 = WATCH_W - mid
    for label, y in (("OPEN", 0.0080), ("DOWN", -0.0080)):
        cutters.append(_flat_text("Label", label, (x3, y, top), 0.0019, 0.0008, "graphite", math.radians(90)))
        fills.append(_flat_text("LabelPaint", label, (x3, y, top - 0.00028), 0.0019, 0.0002, "engrave", math.radians(90)))
    for x in (x3, -x3):
        for dy in (-0.0006, 0.0006):
            cutters.append(_box("Groove", (x - 0.0009, dy - 0.00018, top - 0.0003), (x + 0.0009, dy + 0.00018, top + 0.001), "graphite"))
            fills.append(_box("GroovePaint", (x - 0.0008, dy - 0.00016, top - 0.0003), (x + 0.0008, dy + 0.00016, top - 0.00011), "engrave"))
    _engrave(bezel, cutters)
    return _shade(bezel, 40), fills, screw_at

def _watch_details(screw_at):
    top = WATCH_BEZEL_TOP
    parts, fills = [], []
    # Screws: domed heads in their counterbores, a real slot cut across each.
    screws = []
    for k, (x, y) in enumerate(screw_at):
        head = kit.lathe("Screw", [(0.0, top - 0.0005), (0.0016, top - 0.0005), (0.0016, top + 0.0003), (0.00145, top + 0.0007),
                                   (0.0009, top + 0.00088), (0.0, top + 0.00092)], "watch_steel", segments=20, axis_point=(x, y, 0))
        slot = _box("Slot", (-0.0022, -0.00022, top + 0.0002), (0.0022, 0.00022, top + 0.0015), "watch_steel")
        slot.data.transform(Matrix.Translation((x, y, 0)) @ Matrix.Rotation(math.radians(35 + 50 * k), 4, 'Z'))
        screws.append(_engrave(head, [slot]))
    parts.append(_shade(kit.join("Screws", *screws), 45))
    # Guard bars across the bezel at 12 and 6 o'clock: II at 6, a red index triangle at 12.
    y_bar = WATCH_D - 0.0036
    for side in (1, -1):
        bar = _box("GuardBar", (-0.0125, side * y_bar - 0.0012, top - 0.0004), (0.0125, side * y_bar + 0.0012, top + 0.0012), "graphite", bevel=0.00045)
        caps = [_box("BarCap", (x - 0.0009, side * y_bar - 0.0013, top - 0.0004), (x + 0.0009, side * y_bar + 0.0013, top + 0.0014), "watch_steel", bevel=0.0004)
                for x in (-0.0116, 0.0116)]
        if side > 0:
            tri = [(0.0, side * y_bar - 0.0010), (0.0013, side * y_bar + 0.0008), (-0.0013, side * y_bar + 0.0008)]
            cutter = _prism_z("TriCut", tri, top + 0.0008, top + 0.002, "graphite")
            _engrave(bar, [cutter])
            fills.append(_prism_z("Index", [(x * 0.9, y + (side * y_bar - y) * 0.1) for x, y in tri], top + 0.0008, top + 0.00105, "red"))
        else:
            cut = []
            for dx in (-0.0006, 0.0006):
                cut.append(_box("Groove", (dx - 0.00018, side * y_bar - 0.0008, top + 0.0009), (dx + 0.00018, side * y_bar + 0.0008, top + 0.002), "graphite"))
                fills.append(_box("GroovePaint", (dx - 0.00016, side * y_bar - 0.0007, top + 0.0009), (dx + 0.00016, side * y_bar + 0.0007, top + 0.00104), "engrave"))
            _engrave(bar, cut)
        parts += [bar, *caps]
    return parts, fills

def _prism_z(name, outline, z0, z1, color):
    """Flat polygon (x, y) extruded from z0 to z1."""
    return _loft(name, [[(x, y, z0) for x, y in outline], [(x, y, z1) for x, y in outline]], color)

def _watch_strap():
    path = _WristPath()
    s12 = path.at_y(WATCH_D + 0.0010)                 # 12 o'clock strap leaves its housing
    s6 = path.total - s12                             # 6 o'clock strap
    bottom = path.total / 2
    layer = STRAP_THICK + 0.0004                     # the free end lies on the buckle strap
    ramp0, ramp1 = bottom - 0.016, bottom - 0.004

    def over(s):
        if s <= ramp0:
            return 0.0
        u = min((s - ramp0) / (ramp1 - ramp0), 1.0)
        return layer * u * u * (3 - 2 * u)

    flat = lambda s: 0.0
    pin = bottom + 0.004                             # buckle strap folds round the pin bar here
    tip = bottom + 0.041
    holed = _strap_sweep("StrapHoles", path, s12 - 0.0025, tip, over, tip=STRAP_HALF)
    buckle_strap = _strap_sweep("StrapBuckle", path, pin, s6 + 0.0025, flat)
    # Tyre-tread chevrons cut into both straps next to the case.
    for strap, start, direction in ((holed, s12, 1), (buckle_strap, s6, -1)):
        cutters = []
        for k in range(7):
            s = start + direction * (0.0040 + k * 0.0031)
            m = path.frame(s, 0.0)
            for sx in (-1, 1):
                block = _box("Tread", (-0.0059, -0.00055, STRAP_THICK - 0.0006), (0.0059, 0.00055, STRAP_THICK + 0.001), "rubber")
                block.data.transform(m @ Matrix.Translation((sx * 0.0066, 0, 0)) @ Matrix.Rotation(math.radians(28 * sx * direction), 4, 'Z'))
                cutters.append(block)
            for sx in (-1, 1):
                side = _box("TreadSide", (-0.0006, -0.0004, STRAP_THICK - 0.0005), (0.0006, 0.0004, STRAP_THICK + 0.001), "rubber")
                cutters.append(_placed(side, m @ Matrix.Translation((sx * (STRAP_HALF - 0.0003), 0.0, 0.0))))
        _engrave(strap, cutters)
    # Holes along the free end; the tongue goes through the one at the buckle.
    engaged = bottom - 0.006
    holes = []
    keepers = (bottom + 0.0135, bottom + 0.0245)
    hole_at = [engaged + k * 0.0065 for k in range(-4, 5)]
    hole_at = [s for s in hole_at if all(abs(s - k) > 0.004 for k in keepers) and s < tip - 0.008]
    for s in hole_at:
        m = path.frame(s, over(s))
        hole = kit.cylinder("Hole", (0, 0, -0.002), (0, 0, STRAP_THICK + 0.002), 0.00105, "rubber", segments=14)
        hole.data.transform(m @ Matrix.Scale(1.35, 4, (0, 1, 0)))
        holes.append(hole)
    _engrave(holed, holes)
    parts = [_shade(holed, 30), _shade(buckle_strap, 30)]
    # Keepers: rubber loops round both layers.
    loops = []
    for s in keepers:
        m = path.frame(s, 0.0)
        loop = _box("Keeper", (-STRAP_HALF - 0.0013, -0.0023, -0.0003), (STRAP_HALF + 0.0013, 0.0023, 2 * STRAP_THICK + 0.0012), "black_rubber", bevel=0.0005)
        _engrave(loop, [_box("KeeperHole", (-STRAP_HALF - 0.0003, -0.004, 0.0002), (STRAP_HALF + 0.0003, 0.004, 2 * STRAP_THICK + 0.0005), "rubber")])
        loops.append(_placed(loop, m))
    parts.append(_shade(kit.join("Keepers", *loops), 40))
    # Buckle: steel frame round the strap, pin bar, tongue through the engaged hole.
    near, far = path.frame(pin, 0.0), path.frame(bottom - 0.012, over(bottom - 0.012))
    pin_h = STRAP_THICK * 0.5
    far_h = STRAP_THICK + 0.0009
    corners = [near @ Vector((-STRAP_HALF - 0.0013, 0, pin_h)), near @ Vector((STRAP_HALF + 0.0013, 0, pin_h)),
               far @ Vector((STRAP_HALF + 0.0013, 0, far_h)), far @ Vector((-STRAP_HALF - 0.0013, 0, far_h))]
    frame_parts = [kit.tube("BuckleFrame", corners + [corners[0]], 0.0011, "watch_steel")]
    frame_parts += [kit.sphere("BuckleCorner", c, 0.0011, "watch_steel", segments=10, rings=6) for c in corners]
    hole = path.frame(engaged, over(engaged))
    top_h = STRAP_THICK + 0.0008
    tongue = [near @ Vector((0, 0, pin_h)), path.frame(pin - 0.0016, over(pin - 0.0016)) @ Vector((0, 0, top_h)),
              hole @ Vector((0, 0.0014, top_h)), hole @ Vector((0, 0.0002, STRAP_THICK * 0.55)), hole @ Vector((0, -0.0001, -0.0002))]
    frame_parts.append(kit.tube("BuckleTongue", tongue, 0.0007, "watch_steel"))
    parts.append(_shade(kit.join("Buckle", *frame_parts), 45))
    return parts

def _watch_screen():
    """The display surface: octagon inside the glass, UV 0..1 over its bounding box
    (glTF v = 0 at 12 o'clock, u = 0 at 9 o'clock); vr_watch.gd puts the live display on it."""
    ring = _oct(WATCH_GLASS_INSET, WATCH_SCREEN_Z)
    bm = bmesh.new()
    face = bm.faces.new([bm.verts.new(p) for p in ring])
    uv = bm.loops.layers.uv.new("UVMap")
    w, d = WATCH_W - WATCH_GLASS_INSET, WATCH_D - WATCH_GLASS_INSET
    for loop in face.loops:
        co = loop.vert.co
        loop[uv].uv = ((co.x + w) / (2 * w), (co.y + d) / (2 * d))
    mesh = bpy.data.meshes.new("Screen")
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new("Screen", mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj["palette"] = "screen"
    return obj

def watch():
    """Rugged octagonal tactical watch on its rubber strap. Separate objects: "Case" (case,
    buttons, corner guards, strap housings), "Bezel", "Screws", "Markings", "Glass", "Screen"
    (display surface, real UVs) and the strap parts."""
    case = _watch_case()
    bezel, fills, screw_at = _watch_bezel()
    details, more_fills = _watch_details(screw_at)
    markings = _shade(kit.join("Markings", *fills, *more_fills), 40)
    glass = _loft("Glass", [_oct(WATCH_GLASS_INSET - 0.0003, 0.01215), _oct(WATCH_GLASS_INSET - 0.0003, 0.01255)], "glass")
    _bevel(glass, 0.00015, 1, 30)
    details = [d for d in details if d.name.startswith("Screws")] + [kit.join("GuardBars", *[d for d in details if not d.name.startswith("Screws")])]
    parts = [case, bezel, *details, markings, _shade(glass, 40), _watch_screen(), *_watch_strap()]
    w, d = WATCH_W - WATCH_GLASS_INSET, WATCH_D - WATCH_GLASS_INSET
    print(f"WATCH_SCREEN size x {2 * w:.4f} z {2 * d:.4f} chamfer {WATCH_CHAMFER - WATCH_GLASS_INSET * (2 - math.sqrt(2)):.5f} height y {WATCH_SCREEN_Z:.4f}")
    return parts

def _watch_preview_screen(out_dir):
    """Preview renders only: show a capture of the live display on the screen."""
    for path in (os.path.join(out_dir, "vr_item_watch_display.png"),
                 os.path.join(os.path.dirname(os.path.abspath(__file__)), "vr_item_watch_display.png")):
        if not os.path.exists(path):
            continue
        screen = bpy.data.objects.get("Screen")
        mat = bpy.data.materials.new("WatchDisplay")
        mat.use_nodes = True
        tex = mat.node_tree.nodes.new("ShaderNodeTexImage")
        tex.image = bpy.data.images.load(path)
        bsdf = mat.node_tree.nodes.get("Principled BSDF")
        mat.node_tree.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
        mat.node_tree.nodes.active = tex
        screen.data.materials.clear()
        screen.data.materials.append(mat)
        glass = bpy.data.objects.get("Glass")
        if glass is not None:
            glass.hide_render = True
        return
    screen = bpy.data.objects.get("Screen")
    kit.paint(screen, "screen")


PREVIEW_AZIMUTH = {"bandana": 40, "scope": 55, "camera": 60, "suppressor": 50, "rope": -40, "nvg": 40, "thermal": 40, "ration": 60, "gas_mask": 50, "body_armor": 50, "backpack": 50, "tablet": 120, "stealth": 60, "card": 120, "pal_key": 120, "disc": 120, "medicine": 50}

ITEMS = {
    "cigs": cigs, "scope": binoculars,
    "box_a": lambda: cardboard("A"), "box_b": lambda: cardboard("B"), "box_c": lambda: cardboard("C"),
    "nvg": lambda: goggles(False), "thermal": lambda: goggles(True), "gas_mask": gas_mask, "body_armor": body_armor,
    "ketchup": ketchup, "stealth": stealth, "bandana": bandana, "camera": camera, "ration": ration,
    "medicine": medicine, "diazepam": diazepam, "pal_key": pal_key, "card": lambda: keycard("white"),
    "time_bomb": time_bomb, "mine_detector": mine_detector, "disc": disc, "rope": rope, "handkerchief": handkerchief,
    "suppressor": suppressor, "tablet": tablet, "backpack": backpack, "watch": watch,
}
# Models with several preview angles (default: one "view" from PREVIEW_AZIMUTH).
PREVIEWS = {
    "watch": [("view", dict(target=(0, 0, -0.012), distance=0.19, azimuth=-55, elevation=32)),
              ("front", dict(target=(0, 0, 0.012), distance=0.15, azimuth=-90, elevation=89)),
              ("side", dict(target=(0, 0, -0.018), distance=0.20, azimuth=0, elevation=4)),
              ("closeup", dict(target=(0.011, 0.006, 0.010), distance=0.075, azimuth=-35, elevation=34)),
              ("strap", dict(target=(0, 0, -0.03), distance=0.20, azimuth=-120, elevation=-38))],
}
PREVIEWS["pal_key"] = [("normal", dict(distance=None, azimuth=90, elevation=6)), ("view", dict(distance=None, azimuth=125, elevation=25))]
_DISC_VIEW = dict(target=(0, 0, 0.0625), engine='CYCLES')
PREVIEWS["disc"] = [("view", dict(_DISC_VIEW, distance=0.36, azimuth=68, elevation=14)),
                    ("front", dict(_DISC_VIEW, distance=0.30, azimuth=90, elevation=0)),
                    ("note", dict(_DISC_VIEW, target=(-0.045, 0.005, 0.040), distance=0.15, azimuth=100, elevation=10)),
                    ("back", dict(_DISC_VIEW, distance=0.32, azimuth=-90, elevation=0)),
                    ("spine", dict(_DISC_VIEW, distance=0.30, azimuth=-150, elevation=12))]

def _disc_previews(out_dir):
    """Preview renders only: the case opened, showing the disc (rendered before the closed shots)."""
    lid = bpy.data.objects["Lid"]
    lid.rotation_euler = (0, 0, math.radians(105))
    bpy.context.view_layer.update()
    kit.render_preview(os.path.join(out_dir, "vr_item_disc_preview_open.png"), **dict(_DISC_VIEW, distance=0.38, azimuth=112, elevation=32))
    kit.render_preview(os.path.join(out_dir, "vr_item_disc_preview_label.png"), **dict(_DISC_VIEW, target=(0, 0, 0.0625), distance=0.24, azimuth=90, elevation=0))
    lid.rotation_euler = (0, 0, 0)
    bpy.context.view_layer.update()

PREVIEW_SETUP = {"watch": _watch_preview_screen, "pal_key": _pal_key_previews, "disc": _disc_previews}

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
    previews = PREVIEWS.get(name, [("view", dict(distance=None, azimuth=PREVIEW_AZIMUTH.get(name, -60), elevation=20))])
    kit.finish("vr_item_" + name, out_dir, previews=previews, before_preview=PREVIEW_SETUP.get(name))
