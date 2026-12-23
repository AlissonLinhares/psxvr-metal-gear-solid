"""M60 (US 7.62 mm general purpose machine gun, original M60 layout) WITHOUT bipod, tripod or
carrying handle: original geometry from the real dimensions (1105 mm long, 560 mm barrel,
7.62x51 belt), laid out from the user's profile reference photos.

Flat-sided stock with fine horizontal ribs, a low comb notched for the spring tube, a thick butt
plate and an underside sweeping down to the toe. Stamped receiver: a flat-sided channel with pressed
panels, on it the round operating spring tube rising into a box-shaped, flat-topped feed cover
(hinged at the front, two raised ribs across it); tall ladder rear sight just ahead of the cover;
feed tray on the left, ejection window on the right at bore height (cases and links leave through
it); charging handle low on the right (slim round knob standing 40 mm out of the receiver, running
in a thin slot inside a long raised guide rail: 150 mm of travel back from its forward rest above
the front of the trigger guard);
cross-bolt safety above the grip; smooth raked pistol grip with horizontal grooves and a compact
rounded trigger guard. Ribbed forearm with a rail along each side, under a separate half-round heat
shield of thin hoops (the barrel shows through the slots). Thin barrel with the gas cylinder
underneath held by two clamps, tall A-frame front sight near the muzzle, long open-pronged
flash hider. A closed olive drab ammo pouch hangs on the left under the feed tray; only the
belt (M13 sheet-steel links, plain brass cases, copper bullets) comes out of a slot in its lid
and climbs into the feed tray. Ammunition is infinite: the belt never ends, the pouch never opens.

Run: blender -b --factory-startup --python m60.py -- <output dir> [--preview]

Flat stamped or machined parts are extruded side profiles with small bevels; only what is round on
the real gun (spring tube, heat shield, forearm underside, barrel, gas tube) is lofted or turned.

Outlines are written in millimetres (P(x, y)): x from the butt (0) to the muzzle (1105), y down
from the bore. Trigger and pistol grip sit where the rifle (M4A1) hand poses expect them, like
famas_f1.py / psg1.py (trigger pivot at Godot (0, -0.031, 0.020)).

Parts: Receiver, Stock, Handguard, Barrel, AmmoBox (static), FeedCover (hinge at its front),
Charging_Handle (right, origin at its forward rest at the front of the slot; does not reciprocate
when firing), Bolt (seen through the ejection port, open bolt: rests at the rear), Trigger, Safety,
Belt_Link_00..14 with Round_00..14 (children), Case and Link (ejected; at rest hidden inside the
receiver).
Markers: Muzzle, Support, Ejection, LinkEjection, FeedTray, ChargingGrab (child of Charging_Handle,
centre of its knob).
Animations (glTF, one per NLA track): fire_cycle (0.1 s = 600 rpm, loops seamlessly: the belt
moves exactly one link; the Case leaves the port and is hidden only 19 cm out), trigger_pull
(0.1 s, trigger stays pulled), charge (0.6 s: the handle runs 150 mm back along the slot, pushes
the bolt 30 mm past the sear, then the bolt snaps back onto the sear and the handle goes forward),
idle (rest pose).
"""
import math
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import vr_model_kit as kit  # noqa: E402
import bpy  # noqa: E402
import bmesh  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

out_dir = kit.out_dir_from_args(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "build"))
kit.reset()
# Blue-black finish of the reference photo (this gun only; the shared palette is left alone).
kit.PALETTE["parkerized"] = ((43, 45, 51), 0.62, 0.35)
kit.PALETTE["polymer"] = ((33, 34, 39), 0.74, 0.0)
root = kit.empty("M60", size=0.1)

MM = 0.001
Y0 = -0.380                    # butt; puts the trigger pivot 0.36 m forward of it at Godot z 0.020
BORE = 0.031                   # bore height above the trigger pivot (62 mm below the bore)
LENGTH = 1105
SIDES = (-1, 1)


def P(x, y):
    return (Y0 + x * MM, BORE - y * MM)


def PS(points):
    return [P(x, y) for x, y in points]


def V(x, y, side=0.0):
    py, pz = P(x, y)
    return (side, py, pz)


def slab(name, points, half, color="parkerized", bevel=0.0012, x=0.0, holes=(), resolution=1):
    """prism() (mm outline) whose finished outline is exactly `points`."""
    return kit.prism(name, kit.inset(PS(points), bevel), half, color, bevel=bevel, x=x, resolution=resolution,
                     holes=[kit.inset(PS(hole), -bevel) for hole in holes])


def rod(name, x, y, side0, side1, radius, color="steel", segments=20, cap=None):
    """Cylinder across the gun (along X)."""
    return kit.cylinder(name, V(x, y, side0), V(x, y, side1), radius, color, segments=segments, cap_radius=cap)


def tube(name, x0, x1, y, radius, color="parkerized", segments=28, side=0.0, cap=None):
    """Cylinder along the gun."""
    return kit.cylinder(name, V(x0, y, side), V(x1, y, side), radius, color, segments=segments, cap_radius=cap)


def rivet(x, y, side, radius=0.0021, half=None):
    face = (half if half is not None else RECEIVER) - 0.0004
    return kit.sphere("Rivet", V(x, y, side * face), radius, "parkerized", segments=6, rings=3, scale=(0.45, 1, 1))


def screw(x, y, side, face, radius=0.0036, color="steel"):
    """Slotted screw head on a side face (face = distance of that face from the centre)."""
    head = rod("Screw", x, y, side * (face - 0.0010), side * (face + 0.0012), radius, color, 8)
    slot = kit.box("ScrewSlot", V(x - radius * 900, y - 0.5, side * (face + 0.0008)), V(x + radius * 900, y + 0.5, side * (face + 0.0014)), "bore")
    return [head, slot]


def slot_box(name, y0, y1, r0, r1, width, angle, color="steel"):
    """Box along the bore from y0 to y1 (Blender), radially r0..r1, turned `angle` degrees about the bore."""
    obj = kit.box(name, (-width / 2, y0, BORE + r0), (width / 2, y1, BORE + r1), color)
    return kit.rotate_about(obj, (0, 0, BORE), 'Y', angle)


def rrect(x0, y0, x1, y1, r, steps=3):
    """Rounded rectangle outline (mm), corners of radius r."""
    out = []
    for cx, cy, a0 in ((x1 - r, y0 + r, -90), (x1 - r, y1 - r, 0), (x0 + r, y1 - r, 90), (x0 + r, y0 + r, 180)):
        for i in range(steps + 1):
            a = math.radians(a0 + 90 * i / steps)
            out.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    return out


curve = kit.curve


def drop_back(obj, out, limit=-0.7):
    """Delete the faces of a thin part lying on a surface that face into it (normal against `out`):
    they are never seen."""
    out = Vector(out).normalized()
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.normal.dot(out) < limit], context='FACES')
    bm.to_mesh(obj.data)
    bm.free()
    return obj


def side_span(outline, y):
    """Rear and front (mm) of an outline (mm points) on the horizontal line at height y."""
    return span([(b, a) for a, b in outline], y)


def across_cutter(points, side0, side1, color="slide"):
    """Boolean cutter: a side outline (mm) extruded across the gun from side0 to side1 (m).
    (kit.box faces inwards for V() corners, which makes a boolean do nothing.)"""
    bm = bmesh.new()
    rings = [[bm.verts.new(V(x, y, side)) for x, y in points] for side in (side0, side1)]
    n = len(points)
    for i in range(n):
        bm.faces.new((rings[0][i], rings[0][(i + 1) % n], rings[1][(i + 1) % n], rings[1][i]))
    bm.faces.new(rings[0])
    bm.faces.new(list(reversed(rings[1])))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    mesh = bpy.data.meshes.new("AcrossCut")
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new("AcrossCut", mesh)
    bpy.context.scene.collection.objects.link(obj)
    return kit.paint(obj, color)


def rect(x0, y0, x1, y1):
    return [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]


# ---------------------------------------------------------------- rounded lofts
# The parts that really are round (receiver tube, heat shield, ribbed forearm) are lofted along the
# gun from cross-sections; everything stamped or machined flat is an extruded side profile (slab)
# with small bevels. A shape(x) gives, at x (mm), the
# section's top and bottom (mm, the side profile) plus its half-widths at the top, middle and
# bottom (m) and the superellipse exponents of its upper and lower halves (2 = ellipse, higher =
# squarer). The side profile stays exactly the drawn outline.
def smoothstep(a, b, x):
    t = min(1.0, max(0.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


def span(outline, x):
    """Top and bottom (mm) of an outline (mm points) on the vertical line at x."""
    ys = []
    for (x0, y0), (x1, y1) in zip(outline, outline[1:] + outline[:1]):
        if x0 != x1 and min(x0, x1) - 1e-6 <= x <= max(x0, x1) + 1e-6:
            ys.append(y0 + (y1 - y0) * (x - x0) / (x1 - x0))
    return min(ys), max(ys)


def _width(wt, wm, wb, v):
    """Half-width at relative height v (-1 top .. 1 bottom): quadratic through the three widths."""
    return wm + v * (wb - wt) / 2 + v * v * ((wt + wb) / 2 - wm)


def half(shape, x, y):
    """Half-width (m) of a lofted part's surface at x, y (mm): where side details sit."""
    top, bot, wt, wm, wb, nt, nb = shape(x)
    yc, h = (top + bot) / 2, (bot - top) / 2
    v = max(-1.0, min(1.0, (y - yc) / h))
    n = nt if v < 0 else nb
    return _width(wt, wm, wb, v) * max(0.0, 1 - abs(v) ** n) ** (1 / n)


def filleted(base, x0, x1, r0, r1, top=True, bottom=True):
    """base shape with its ends rounded off (radius r0 at x0, r1 at x1, mm); top/bottom False keeps
    that edge straight (a part sitting on another)."""
    def shape(x):
        t, b, wt, wm, wb, nt, nb = base(min(max(x, x0), x1))
        d = 0.0
        for r, s in ((r0, x - x0), (r1, x1 - x)):
            if r and s < r:
                d = max(d, r - math.sqrt(max(0.0, r * r - (r - max(s, 0.0)) ** 2)))
        return (t + d if top else t, b - d if bottom else b, wt - d * MM, wm - d * MM, wb - d * MM, nt, nb)
    return shape


def stations(x0, x1, r0, r1, step, breaks=(), round_steps=2):
    """Loft stations from x0 to x1 (mm): quarter-circle spacing in the rounded ends, `step` between,
    plus the outline's corners (breaks)."""
    xs = {x0, x1}
    for r, start, sign in ((r0, x0, 1), (r1, x1, -1)):
        for k in range(1, round_steps + 1) if r else ():
            xs.add(start + sign * r * (1 - math.cos(math.pi / 2 * k / round_steps)))
    count = max(1, math.ceil((x1 - x0) / step))
    xs.update(x0 + (x1 - x0) * i / count for i in range(count + 1))
    xs.update(b for b in breaks if x0 < b < x1)
    out = []
    for x in sorted(xs):
        if not out or x - out[-1] > 0.05:
            out.append(x)
    return out


def loft(name, shape, xs, color, segments=24, groove=None, colors=None, warp=None, offset=0.0):
    """Closed rounded body through the sections shape(x) at stations xs (mm).
    groove(x, theta) -> inset (mm) along the section normal (theta 0 = right side, pi/2 = bottom);
    colors(y_mm) -> palette colour per face; warp(x, y) -> x (mm), e.g. a leaning butt plate;
    offset: centre of the sections across the gun (m)."""
    bm = bmesh.new()
    rings = []
    for x in xs:
        top, bot, wt, wm, wb, nt, nb = shape(x)
        yc, h = (top + bot) / 2, (bot - top) / 2
        pts = []
        for i in range(segments):
            theta = 2 * math.pi * i / segments
            c, s = math.cos(theta), math.sin(theta)
            n = nt if s < 0 else nb
            u = math.copysign(abs(c) ** (2 / n), c)
            v = math.copysign(abs(s) ** (2 / n), s)
            pts.append([u * _width(wt, wm, wb, v) / MM, yc + v * h, theta])
        if groove is not None:
            moved = []
            for i, (sx, y, theta) in enumerate(pts):
                depth = groove(x, theta)
                if depth:
                    a, b = pts[i - 1], pts[(i + 1) % segments]
                    tx, ty = b[0] - a[0], b[1] - a[1]
                    length = math.hypot(tx, ty) or 1.0
                    nx, ny = ty / length, -tx / length       # outward normal (ring runs right, bottom, left, top)
                    moved.append([sx - nx * depth, y - ny * depth, theta])
                else:
                    moved.append([sx, y, theta])
            pts = moved
        ring = []
        for sx, y, _ in pts:
            xx = warp(x, y) if warp else x
            ring.append(bm.verts.new(V(xx, y, sx * MM + offset)))
        rings.append(ring)
    for a, b in zip(rings, rings[1:]):
        for i in range(segments):
            bm.faces.new((a[i], a[(i + 1) % segments], b[(i + 1) % segments], b[i]))
    bm.faces.new(list(reversed(rings[0])))
    bm.faces.new(rings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    kit._smooth(obj)
    kit.paint(obj, color)
    if colors is not None:
        uv = obj.data.uv_layers.active.data
        for poly in obj.data.polygons:
            cell = kit.cell_uv(colors((BORE - poly.center.z) / MM))
            for li in poly.loop_indices:
                uv[li].uv = cell
    return obj


def stadium_cutter(x, along, across, y_top, y_bottom, steps=4):
    """Vertical cutter with a slot outline (rounded ends) centred on x (mm): `along` the gun and
    `across` it are full lengths (mm); the ends are the rounded ones."""
    r = along / 2
    c = across / 2 - r
    outline = []
    for sign in (1, -1):
        for k in range(steps + 1):
            a = -math.pi / 2 + math.pi * k / steps
            outline.append((sign * (c + r * math.cos(a)), sign * r * math.sin(a)))
    bm = bmesh.new()
    rings = [[bm.verts.new(V(x + dx, y, s * MM)) for s, dx in outline] for y in (y_top, y_bottom)]
    n = len(outline)
    for i in range(n):
        bm.faces.new((rings[0][i], rings[0][(i + 1) % n], rings[1][(i + 1) % n], rings[1][i]))
    bm.faces.new(rings[0])
    bm.faces.new(list(reversed(rings[1])))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    mesh = bpy.data.meshes.new("SlotCut")
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new("SlotCut", mesh)
    bpy.context.scene.collection.objects.link(obj)
    return kit.paint(obj, "slide")


def side_slot_cutter(x0, x1, yc, r, rings, color, steps=4):
    """Cutter through the right side with a slot outline lying along the gun (x0..x1 mm, rounded
    ends of radius r mm, centred on height yc mm). rings = [(side m, outward growth mm)] from the
    inside out: growing rings make a chamfer round the slot's edge."""
    bm = bmesh.new()
    loops = []
    for side, grow in rings:
        radius = r + grow
        ring = []
        for cx, a0 in ((x1 - r, -90.0), (x0 + r, 90.0)):
            for k in range(steps + 1):
                a = math.radians(a0 + 180.0 * k / steps)
                ring.append(bm.verts.new(V(cx + radius * math.cos(a), yc + radius * math.sin(a), side)))
        loops.append(ring)
    n = len(loops[0])
    for a, b in zip(loops, loops[1:]):
        for i in range(n):
            bm.faces.new((a[i], a[(i + 1) % n], b[(i + 1) % n], b[i]))
    bm.faces.new(loops[0])
    bm.faces.new(list(reversed(loops[-1])))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    mesh = bpy.data.meshes.new("HandleSlotCut")
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new("HandleSlotCut", mesh)
    bpy.context.scene.collection.objects.link(obj)
    return kit.paint(obj, color)


RECEIVER, STOCK, HOUSING, GUARD, COVER = 0.0220, 0.0205, 0.0165, 0.0290, 0.0236
# Charging handle slot on the right: 150 mm of travel for a stem of radius 2.4 mm, from the forward
# rest (stem at x 427, above the front of the trigger guard) back to x 277. A raised guide rail frames it.
HANDLE_REST_MM, HANDLE_TRAVEL_MM, HANDLE_Y = 427.0, 150.0, 31.0
SLOT_R = 2.8
SLOT_X0, SLOT_X1 = 235.0, 431.0       # the stem's whole travel and the free rear end of the slot
RAIL_X0, RAIL_X1, RAIL_TOP, RAIL_BOT, RAIL_OUT = 216.0, 435.0, HANDLE_Y - 6.5, HANDLE_Y + 7.5, 0.0018
SLOT_FLOOR, SLOT_CHAMFER = 0.0140, 0.5
STATION_MM = 400.0             # cartridge centre along the gun in the feed tray (rim 364.5 .. tip 435.5)
STATION = STATION_MM * MM
BELT_Y = -22                   # cartridge axis height in the feed tray (mm below the bore)
COVER_Y = -12.5                # bottom edge of the feed cover
FLOOR_Y = 48                   # underside of the receiver channel

# ---------------------------------------------------------------- receiver (stamped sheet steel)
# Flat-sided channel along the whole gun; on it, behind the feed cover, the round operating spring
# tube, which rises and squares off into the feed cover; under the cover a flat-sided feed block
# with the ejection window on the right.
body = slab("ReceiverBody", rect(96, 6, 452, FLOOR_Y), RECEIVER, "parkerized", bevel=0.0014, resolution=1)
kit.cut(body, side_slot_cutter(SLOT_X0, SLOT_X1, HANDLE_Y, SLOT_R,
                               [(RECEIVER - SLOT_CHAMFER * MM, 0.0), (RECEIVER, SLOT_CHAMFER), (RECEIVER + 0.004, SLOT_CHAMFER + 4.0)], "steel"),
        side_slot_cutter(SLOT_X0, SLOT_X1, HANDLE_Y, SLOT_R, [(SLOT_FLOOR, 0.0), (RECEIVER + 0.004, 0.0)], "slide"))


def tube_shape(x):
    rise = smoothstep(226, 304, x)
    w = 0.0190 + (COVER - 0.0004 - 0.0190) * rise
    return -21 - 4 * (x - 90) / 136 - 13.0 * rise, 9, w, w, w, 2.2 + 2.6 * rise, 9.0


FEED0, FEED1 = STATION_MM - 40, STATION_MM + 40
PORT = (335, -9, 391, 5.5)     # ejection window, at bore height
block = slab("FeedBlock", rect(298, COVER_Y - 1, 440, 8), COVER - 0.0004, "parkerized", bevel=0.0008)
kit.cut(block, across_cutter(rect(*PORT), 0.0100, 0.0300))
parts = [body, block,
         loft("SpringTube", tube_shape, stations(88, 306, 0, 0, 80, (226, 240, 253, 265, 278, 291)), "parkerized", segments=24),
         loft("TubeCollar", lambda x: (lambda t, b, wt, wm, wb, nt, nb: (t - 1.3, 7, wt + 0.0013, wm + 0.0013, wb + 0.0013, nt, nb))(*tube_shape(222)),
              [219, 226], "parkerized", segments=24),
         kit.box("PortBack", V(PORT[0], PORT[1], 0.0098), V(PORT[2], PORT[3], 0.0104), "bore"),
         kit.box("FeedWall", V(FEED0, -30, -0.0122), V(FEED1, COVER_Y, -0.0116), "bore"),
         slab("TubeStud", rect(250, -33, 257, -26), 0.0040, "parkerized", bevel=0.0008)]
for side in SIDES:
    # Pressed relief of the channel sides: long rear panel, oval front boss, pins.
    parts.append(slab("SidePanel", rect(140, 12, 284, 20), 0.0009, bevel=0.0006, x=side * RECEIVER))
    oval = rrect(322, 9.5, 420, 20.5, 5.4, steps=4)
    parts.append(slab("SideBoss", oval, 0.0009, bevel=0.0006, x=side * RECEIVER))
    for x in (295, 304, 313):
        parts.append(rod("SideHole", x, 14, side * (RECEIVER - 0.001), side * (RECEIVER + 0.0002), 0.0015, "bore", 8))
    for x, y in ((204, 27), (288, 22), (366, 22.6), (445, 12), (445, 40), (156, 43), (240, 44), (330, 44), (410, 44)):
        parts.append(rivet(x, y, side, 0.0020))
    parts.append(rod("FrontPin", 444, 32, side * (RECEIVER - 0.001), side * (RECEIVER + 0.0008), 0.0036, "parkerized", 12))
    parts.append(kit.box("SeamLine", V(98, 7.6, side * (RECEIVER - 0.0004)), V(296, 8.4, side * (RECEIVER + 0.0001)), "bore"))
# Left side: the same long guide strip without a slot.
parts.append(slab("LeftStrip", rect(RAIL_X0, RAIL_TOP, RAIL_X1, RAIL_BOT), 0.0010, "parkerized", bevel=0.0005, x=-RECEIVER))
# Dark floor of the handle slot (the carrier inside), just proud of the cut floor.
parts.append(kit.box("SlotBack", V(SLOT_X0 + 1.0, HANDLE_Y - SLOT_R + 0.5, SLOT_FLOOR - 0.0004),
                     V(SLOT_X1 - 1.0, HANDLE_Y + SLOT_R - 0.5, SLOT_FLOOR + 0.0004), "bore"))
# Raised guide rail round the slot (rounded front end, square rear end), with the two small
# retaining tabs and the end rivets of the stamped original.
rail = curve((RAIL_X1 - 7, RAIL_TOP), (RAIL_X1, RAIL_TOP), (RAIL_X1, HANDLE_Y + 0.5), 4) \
    + curve((RAIL_X1, HANDLE_Y + 0.5), (RAIL_X1, RAIL_BOT), (RAIL_X1 - 7, RAIL_BOT), 4)[1:] \
    + [(RAIL_X0 + 1, RAIL_BOT), (RAIL_X0, RAIL_BOT - 1), (RAIL_X0, RAIL_TOP + 1), (RAIL_X0 + 1, RAIL_TOP)]
rail_slot = [(cx + (SLOT_R + 0.3) * math.cos(math.radians(a0 + 45 * k)), HANDLE_Y + (SLOT_R + 0.3) * math.sin(math.radians(a0 + 45 * k)))
             for cx, a0 in ((SLOT_X1 - SLOT_R, -90), (SLOT_X0 + SLOT_R, 90)) for k in range(5)]
parts.append(slab("HandleRail", rail, RAIL_OUT, "parkerized", bevel=0.0006, x=RECEIVER, holes=[rail_slot]))
for x, y in ((400, RAIL_BOT - 0.6), (292, RAIL_TOP + 0.6)):
    parts.append(slab("RailTab", [(x - 6, y - 1.9), (x + 6, y - 1.9), (x + 6, y + 1.9), (x - 6, y + 1.9)], RAIL_OUT + 0.0007,
                      "parkerized", bevel=0.0004, x=RECEIVER))
parts.append(rivet(225, HANDLE_Y + 0.5, 1, 0.0026, half=RECEIVER + RAIL_OUT))
# Barrel socket / trunnion at the front (flat plates, sloping up to the barrel), barrel latch on the left.
parts.append(slab("Trunnion", [(438, -13), (450, -13), (466, -9), (466, 12), (461, 30), (461, 46), (438, 47)], 0.0226, "parkerized", bevel=0.0016))
parts.append(tube("BarrelSocket", 452, 506, 0, 0.0158, "parkerized", 24))
parts.append(tube("SocketRing", 484, 490, 0, 0.0172, "parkerized", 24))
parts.append(rod("BarrelLatch", 448, -4, -0.0258, -0.0220, 0.0060, "steel", 12))
parts.append(slab("LatchLever", [(410, -10), (448, -7), (448, -1), (410, -5)], 0.0012, "steel", bevel=0.0005, x=-0.0247))
# Feed tray: plate under the belt on the left, link chute on the right, cartridge stops.
parts.append(slab("FeedTray", [(FEED0, -15), (FEED1, -15), (FEED1, -10), (FEED0, -10)], 0.0230, "parkerized", bevel=0.0018, x=-0.0230))
for x0 in (FEED0 - 4, FEED1 - 1):
    parts.append(slab("TrayStop", [(x0, -33), (x0 + 5, -33), (x0 + 5, -10), (x0, -10)], 0.0120, "parkerized", bevel=0.0006, x=-0.0340))
parts.append(slab("TrayLip", [(FEED0, -19), (FEED1, -19), (FEED1, -13), (FEED0, -13)], 0.0015, "steel", bevel=0.0005, x=-0.0450))

# Rear sight: tall thin ladder leaf (raised) on its base just ahead of the cover, knobs at the base.
for side in SIDES:
    parts.append(kit.box("LadderRail", V(444, -88, side * 0.0068 - 0.0015), V(450, -35, side * 0.0068 + 0.0015), "steel"))
for k in range(7):
    y = -42 - k * 6.5
    parts.append(kit.box("LadderBar", V(445, y - 1.2, -0.0068), V(449, y, 0.0068), "steel"))
parts.append(kit.box("Aperture", V(442.5, -66, -0.0058), V(451.5, -60, 0.0058), "parkerized", bevel=0.0006))
parts.append(tube("ApertureHole", 442, 452, -63, 0.0011, "bore", 6))
parts.append(kit.box("LeafCap", V(442, -93, -0.0085), V(452, -87, 0.0085), "parkerized", bevel=0.0008))
parts.append(kit.box("CapNotch", V(441.5, -94, -0.0013), V(452.5, -90.5, 0.0013), "bore"))
# Sight base: a block with two ears carrying the leaf.
parts.append(slab("SightBase", [(437, -11), (462, -11), (460, -26), (455, -31), (441, -31), (437, -26)], 0.0125, "parkerized", bevel=0.0010))
for side in SIDES:
    parts.append(slab("SightEar", [(439, -24), (457, -24), (456, -36), (452, -41), (445, -41), (441, -36)], 0.0016, "parkerized", bevel=0.0006, x=side * 0.0108))
parts.append(rod("SightHinge", 447, -36, -0.0132, 0.0132, 0.0030, "steel", 8))
for side in SIDES:
    parts.append(rod("SightKnob", 450, -22, side * 0.0120, side * 0.0200, 0.0055, "parkerized", 12))
    for k in range(12):
        a = 2 * math.pi * (k + 0.5) / 12
        c0, c1 = V(450, -22, side * 0.0126), V(450, -22, side * 0.0198)
        dy, dz = math.cos(a) * 0.0055, math.sin(a) * 0.0055
        parts.append(kit.cylinder("KnobRib", (c0[0], c0[1] + dy, c0[2] + dz), (c1[0], c1[1] + dy, c1[2] + dz), 0.0007, "steel", segments=3))

# Trigger housing, pistol grip, trigger guard.
# Flat-sided housing under the receiver, one piece with a smooth raked grip (straight horizontal
# grooves, no finger notches) and a compact rounded guard.
housing_shape = lambda x: (47, 62, HOUSING, HOUSING, HOUSING, 40.0, 40.0)
parts.append(slab("TriggerHousing", [(266, 47), (424, 47), (424, 62), (412, 64), (284, 64), (272, 62), (266, 58)], HOUSING, "parkerized", bevel=0.0014))
for side in SIDES:
    for x, radius in ((336, 0.0040), (356, 0.0034), (376, 0.0044), (394, 0.0034)):
        parts.append(rod("HousingPin", x, 55, side * (HOUSING - 0.002), side * (HOUSING + 0.0010), radius, "parkerized", 12))
grip = [(282, 60), (352, 60), (352, 84)] + curve((346, 88), (336, 98), (330, 118), 4) + [(322, 146), (322, 164), (319, 167), (274, 162)] \
    + curve((267, 157), (264, 150), (269, 138), 3) + curve((278, 118), (291, 96), (289, 80), 5) + [(286, 68)]
parts.append(slab("Grip", grip, 0.0150, "polymer", bevel=0.0042, resolution=2))
for side in SIDES:
    for k in range(11):
        y = 92 + k * 6.2
        x0, x1 = side_span(grip, y)
        parts.append(drop_back(kit.box("GripGroove", V(x0 + 6, y, side * 0.0146), V(x1 - 6, y + 1.5, side * 0.0153), "rubber"), (side, 0, 0)))
guard_outer = rrect(334, 52, 430, 110, 15, steps=4)
guard_hole = rrect(343, 64, 420, 103, 13, steps=4)
parts.append(slab("TriggerGuard", guard_outer, 0.0085, "parkerized", bevel=0.0022, resolution=1, holes=[guard_hole]))
receiver = kit.join("Receiver", *parts)

# ---------------------------------------------------------------- stock
# Flat-sided moulding: low straight comb behind the spring tube, notched where the tube ends, with a
# tongue along the receiver sides and an underside sweeping down to the toe. Fine horizontal ribs.
STOCK_HALF = 0.0232
stock_outline = [(18, -28), (60, -26), (89, -20), (90, 2), (95, 10), (148, 10), (148, 60), (124, 61)] \
    + curve((114, 63), (96, 72), (76, 90), 4) + curve((62, 102), (46, 112), (22, 114), 3)
stock_parts = [slab("Stock", stock_outline, STOCK_HALF, "polymer", bevel=0.0032, resolution=2)]
# Thick butt plate, a little larger all round, separated by a dark joint.
stock_parts.append(slab("ButtJoint", [(16, -27), (22, -27), (27, 112), (21, 112)], STOCK_HALF - 0.0012, "bore", bevel=0.0010))
stock_parts.append(slab("ButtPlate", [(0, -26), (4, -30), (17, -30), (23, 116), (11, 117), (7, 113)], STOCK_HALF + 0.0010, "polymer", bevel=0.0040, resolution=2))
for side in SIDES:
    for k in range(20):
        y = -12 + k * 6
        x0, x1 = side_span(stock_outline, y + 0.6)
        x0 += 9
        x1 -= 5
        if x1 - x0 > 6:
            stock_parts.append(drop_back(kit.box("StockRib", V(x0, y, side * (STOCK_HALF - 0.0004)), V(x1, y + 1.6, side * (STOCK_HALF + 0.0006)), "polymer"), (side, 0, 0)))
    for x, y in ((54, 21), (75, 32), (96, 21), (117, 21), (140, 21)):
        stock_parts += screw(x, y, side, STOCK_HALF + 0.0004, 0.0032)
# Takedown latch lever on the right, slanting across the end of the tube.
stock_parts.append(slab("LatchPlate", [(114, -12), (120, -9), (107, 18), (101, 15)], 0.0012, "parkerized", bevel=0.0004, x=STOCK_HALF + 0.0016))
stock_parts.append(rod("LatchPivot", 105, 14, 0.0200, STOCK_HALF + 0.0036, 0.0028, "steel", 10))
for x, y in ((117, -7), (112, 3)):
    stock_parts.append(rod("LatchHole", x, y, STOCK_HALF + 0.0020, STOCK_HALF + 0.0030, 0.0013, "bore", 8))
stock_parts.append(kit.torus("SlingSwivelRear", V(134, 69, 0.0), (1, 0, 0), 0.0085, 0.0015, "steel", segments=12, ring=4))
stock_parts.append(slab("SwivelBase", rect(127, 58, 141, 63), 0.0060, "steel", bevel=0.0008))
stock = kit.join("Stock", *stock_parts)

# ---------------------------------------------------------------- long handguard
# Ribbed polymer forearm (flat sides, rounded underside, fine ribs running round it) between two
# smooth end bands, a steel rail along each side on top of it, and over the barrel a separate
# half-round heat shield: thin hoops with open slots, the barrel seen through them.
GUARD_X0, GUARD_X1 = 456, 722
RIB_X0, RIB_X1, RIB_COUNT = 470, 706, 38


def forearm_shape(x):
    return 16, 68, GUARD - 0.0006, GUARD, GUARD - 0.0030, 9.0, 3.6


def forearm_groove(x, theta):
    """The ribs run round the sides and underside: every other station inside the ribbed part is sunk."""
    if not RIB_X0 < x < RIB_X1:
        return 0.0
    phase = (x - RIB_X0) / (RIB_X1 - RIB_X0) * RIB_COUNT
    return 1.3 if abs(phase - round(phase)) > 0.25 else 0.0


rib_stations = [RIB_X0 + (RIB_X1 - RIB_X0) * k / (2 * RIB_COUNT) for k in range(2 * RIB_COUNT + 1)]
guard_parts = [loft("Handguard", filleted(forearm_shape, GUARD_X0, GUARD_X1, 1.5, 1.5, top=False),
                    [456, 457.5] + rib_stations + [720.5, 722], "polymer", segments=24, groove=forearm_groove)]
guard_parts.append(slab("ForearmTop", rect(458, 8, 720, 18), 0.0262, "parkerized", bevel=0.0012))
SHIELD_X0, SHIELD_X1 = 504, 722


def shield_shape(x):
    return -24, 22, 0.0232, 0.0235, 0.0235, 2.1, 12.0


shield = loft("HeatShield", shield_shape, [SHIELD_X0, SHIELD_X1], "parkerized", segments=32)
hollow = loft("ShieldHollow", lambda x: (-21.8, 19.8, 0.0212, 0.0215, 0.0215, 2.1, 12.0), [SHIELD_X0 - 5, SHIELD_X1 + 5], "bore", segments=32)
kit.cut(shield, hollow)
for k in range(11):                             # open slots over the top and down both sides
    x = 520 + k * 18.2
    kit.cut(shield, across_cutter([(x - 4.6, -40), (x + 4.6, -40)] + [(x + 4.6 * math.cos(math.radians(a)), 1.5 + 4.6 * math.sin(math.radians(a))) for a in (0, 45, 90, 135, 180)],
                                  -0.040, 0.040, "parkerized"))
guard_parts.append(shield)
guard_parts.append(tube("ShieldBarrel", 500, 726, 0, 0.0132, "slide", 20))
guard_parts.append(slab("ShieldFront", rrect(716, -20, 722, 14, 1), 0.0120, "bore", bevel=0.0005))
for side in SIDES:
    guard_parts.append(slab("SideRail", rrect(452, 11, 720, 18.5, 3), 0.0017, "parkerized", bevel=0.0010, x=side * (GUARD + 0.0002)))
    guard_parts.append(slab("RailWeb", rect(458, 12, 718, 17.5), 0.0022, "parkerized", bevel=0.0004, x=side * 0.0275))
    for x in (516, 610, 696):
        guard_parts += screw(x, 21.5, side, GUARD - 0.0003, 0.0030)
    for x, y in ((463, 30), (463, 50), (714, 28), (714, 48)):
        guard_parts.append(rivet(x, y, side, 0.0018, half=GUARD - 0.0004))
    guard_parts.append(rod("TripodSocket", 590, 47, side * 0.0270, side * (GUARD + 0.0004), 0.0062, "parkerized", 14))
    guard_parts.append(rod("TripodHole", 590, 47, side * 0.0270, side * (GUARD + 0.0009), 0.0038, "bore", 12))
handguard = kit.join("Handguard", *guard_parts)

# ---------------------------------------------------------------- barrel, gas system, sights
bar = [tube("BarrelCollar", 715, 738, 0, 0.0160, "parkerized", 20),         # the rest is inside the handguard
       tube("BarrelStep", 736, 744, 0, 0.0140, "parkerized", 20, cap=0.0112),
       tube("Barrel", 742, 1004, 0, 0.0112, "parkerized", 18)]
# Gas cylinder under the barrel (from inside the handguard to just behind the front sight),
# two clamps around barrel and cylinder, gas nut and plug, front sling swivel.
GAS_Y = 33
bar.append(tube("GasCylinder", 718, 902, GAS_Y, 0.0136, "parkerized", 20))
bar.append(tube("GasRing", 720, 728, GAS_Y, 0.0146, "steel", 20))
bar.append(tube("GasStep", 902, 908, GAS_Y, 0.0118, "parkerized", 18))
bar.append(tube("GasTube", 906, 958, GAS_Y, 0.0094, "parkerized", 16, cap=0.0084))
for x in (818, 878):
    bar.append(tube("ClampBarrel", x, x + 9, 0, 0.0135, "parkerized", 18))
    bar.append(tube("ClampGas", x, x + 9, GAS_Y, 0.0146, "parkerized", 20))
    bar.append(kit.box("ClampWeb", V(x, 8, -0.0070), V(x + 9, 24, 0.0070), "parkerized", bevel=0.0028))
    for side in SIDES:
        bar.append(rod("ClampBolt", x + 4.5, 16, side * 0.0068, side * 0.0092, 0.0032, "steel", 6))
bar.append(slab("GasLug", rect(817, 44, 829, 53), 0.0055, "parkerized", bevel=0.0010))
bar.append(kit.torus("SlingSwivelFront", V(930, 51), (1, 0, 0), 0.0090, 0.0016, "steel", segments=12, ring=4))
bar.append(slab("SwivelLug", [(924, 39), (936, 39), (934, 47), (926, 47)], 0.0040, "steel", bevel=0.0006))
# Tall A-frame front sight on its barrel band, blade on the apex.
bar.append(tube("SightBand", 958, 1002, 0, 0.0140, "parkerized", 20))
bar.append(slab("FrontSight", [(960, -10), (1000, -10), (998, -64), (994, -72), (989, -72)], 0.0040, bevel=0.0010,
                holes=[[(974, -17), (993, -17), (992, -57)]]))
bar.append(slab("SightBlade", [(990, -80), (993.5, -80), (994, -71), (989.5, -71)], 0.0013, "steel", bevel=0.0004))
for side in SIDES:
    bar.append(rod("SightPin", 980, -5, side * 0.0135, side * 0.0150, 0.0024, "steel", 6))
# Long open-pronged flash hider.
profile = [(0.0, 0.0), (0.0125, 0.0), (0.0134, 0.003), (0.0134, 0.014), (0.0142, 0.040), (0.0142, 0.070), (0.0112, 0.103), (0.0068, 0.103), (0.0068, 0.090), (0.0, 0.090)]
hider = kit.lathe("FlashHider", profile, "parkerized", segments=24)
hider.data.transform(Matrix.Translation(V(1002, 0)) @ Matrix.Rotation(math.radians(-90), 4, 'X'))
for k in range(5):
    yy = P(1020, 0)[0], P(1112, 0)[0]
    kit.cut(hider, slot_box("HiderSlot", yy[0], yy[1], 0.0080, 0.0160, 0.0068, 18 + k * 72))
bar += [hider, tube("HiderCore", 1012, 1102, 0, 0.0080, "bore", 12), tube("HiderBore", 1104.6, 1105.4, 0, 0.0060, "bore", 12)]
barrel = kit.join("Barrel", *bar)

# ---------------------------------------------------------------- closed ammo pouch (left, under the feed tray)
# Stiff olive canvas pouch, rounded all round, standing out to the left of the gun by its whole
# width; stitched seams, a flap on the outer face, lid with straps.
BOX_IN, BOX_OUT = -0.026, -0.112
BOX_MID, BOX_HALF = (BOX_IN + BOX_OUT) / 2, (BOX_IN - BOX_OUT) / 2
BX0, BX1 = 352, 448
pouch_shape = filleted(lambda x: (66, 160, BOX_HALF, BOX_HALF, BOX_HALF - 0.001, 16.0, 10.0), BX0, BX1, 5, 5, top=False)
lid_shape = filleted(lambda x: (62, 76, BOX_HALF + 0.0025, BOX_HALF + 0.003, BOX_HALF + 0.003, 9.0, 12.0), BX0 - 3, BX1 + 3, 4, 4)


def on_pouch(shape, x, y, side, out=0.0):
    """Point on the outer (side -1) or inner (side 1) face of the pouch/lid, `out` m proud of it."""
    return V(x, y, BOX_MID + side * (half(shape, x, y) + out))


def over_lid(x, out=0.0012, steps=8):
    """Points over the lid's top from its inner to its outer edge, following its rounded section."""
    top, bot, wt, wm, wb, nt, nb = lid_shape(x)
    yc, h = (top + bot) / 2, (bot - top) / 2
    pts = []
    for i in range(steps + 1):
        theta = -0.05 - (math.pi - 0.1) * i / steps          # inner side, over the top, outer side
        c, s = math.cos(theta), math.sin(theta)
        u, v = math.copysign(abs(c) ** (2 / nt), c), math.copysign(abs(s) ** (2 / nt), s)
        w = _width(wt, wm, wb, v)
        scale = 1 + out / max(w, h * MM)
        pts.append(V(x, yc + v * h * scale, BOX_MID + u * w * scale))
    return pts


box_parts = [loft("Pouch", pouch_shape, stations(BX0, BX1, 5, 5, 80, round_steps=3), "canvas", segments=24, offset=BOX_MID)]
box_parts.append(loft("Lid", lid_shape, stations(BX0 - 3, BX1 + 3, 4, 4, 120), "canvas", segments=24, offset=BOX_MID))
box_parts.append(drop_back(slab("LidFlap", [(366, 74), (434, 74), (434, 104)] + curve((428, 118), (400, 122), (372, 118), 3) + [(366, 104)],
                                0.0016, "canvas", bevel=0.0010, x=BOX_OUT - 0.0014), (-1, 0, 0), -0.95))
box_parts.append(kit.box("FlapSeam", V(368, 77, BOX_OUT - 0.0034), V(432, 78.5, BOX_OUT - 0.0028), "olive"))
box_parts.append(kit.box("Buckle", V(390, 104, BOX_OUT - 0.0048), V(410, 117, BOX_OUT - 0.0026), "steel", bevel=0.0006))
box_parts.append(kit.box("BuckleBar", V(393, 109, BOX_OUT - 0.0052), V(407, 112, BOX_OUT - 0.0044), "parkerized"))
box_parts.append(drop_back(kit.strap("BuckleStrap", [on_pouch(pouch_shape, 400, y, -1, 0.0009) for y in (116, 136, 150)], 0.018, 0.0016,
                                     "canvas", across=(0, 1, 0)), (-1, 0, 0)))
for x in (BX0 + 13, BX1 - 13):                             # stitched seams near the rounded corners
    for side in SIDES:
        box_parts.append(drop_back(kit.strap("Seam", [on_pouch(pouch_shape, x, y, side, 0.0002) for y in range(80, 151, 35)], 0.0016, 0.0010,
                                             "olive", across=(0, 1, 0)), (side, 0, 0)))
for side in SIDES:
    box_parts.append(drop_back(kit.strap("Seam", [on_pouch(pouch_shape, x, 148, side, 0.0002) for x in range(BX0 + 14, BX1 - 13, 23)],
                                         0.0016, 0.0010, "olive", across=(0, 0, 1)), (side, 0, 0)))
for x in (364, 436):                                    # straps over the lid
    box_parts.append(kit.strap("LidStrap", over_lid(x), 0.012, 0.0018, "olive", across=(0, 1, 0)))
# Belt slot in the lid (the belt below the lid is hidden by the pouch).
box_parts.append(kit.box("BeltSlot", V(STATION_MM - 36, 62.5, -0.1030), V(STATION_MM + 36, 61.2, -0.0870), "bore"))
box_parts.append(kit.box("SlotRim", V(STATION_MM - 39, 62.4, -0.1060), V(STATION_MM + 39, 60.8, -0.1030), "steel", bevel=0.0004))
box_parts.append(kit.box("SlotRim", V(STATION_MM - 39, 62.4, -0.0870), V(STATION_MM + 39, 60.8, -0.0840), "steel", bevel=0.0004))
# Hanger bracket from the receiver's left side to the pouch.
box_parts.append(kit.box("HangerPlate", V(374, 30, BOX_IN - 0.0005), V(426, 66, BOX_IN + 0.0045), "parkerized", bevel=0.0008))
for x in (384, 416):
    box_parts.append(rod("HangerRivet", x, 48, BOX_IN - 0.0015, BOX_IN + 0.0005, 0.0030, "steel", 8))
ammo_box = kit.join("AmmoBox", *box_parts)

# ---------------------------------------------------------------- moving parts
# Feed cover, stepped profile, hinged at its front; latch at the rear; feed cam hump on top.
# Flat-sided box with a flat top, stepping down behind to the spring tube; two raised ribs across it.
cover_outline = [(300, COVER_Y), (439, COVER_Y), (439, -47), (436, -50), (322, -50), (312, -42), (300, -39)]
cover = slab("FeedCover", cover_outline, COVER, "parkerized", bevel=0.0022, resolution=2)
kit.cut(cover, across_cutter(rect(FEED0 - 1, -32, 445, 0), -0.0400, -0.0118))      # the belt comes in on the left
cover_parts = [cover,
               slab("CoverRib", [(318, -48), (344, -48), (340, -54), (322, -54)], 0.0150, "parkerized", bevel=0.0010),
               slab("CoverRib", [(350, -48), (378, -48), (374, -55.5), (354, -55.5)], 0.0170, "parkerized", bevel=0.0010),
               slab("CoverRidge", [(376, -49), (432, -49), (430, -51.5), (376, -51.5)], 0.0060, "parkerized", bevel=0.0006)]
cover_parts.append(kit.box("PanelLine", V(406, -46, COVER - 0.0002), V(406.8, COVER_Y - 1, COVER + 0.0001), "bore"))
for x, y in ((420, -20), (420, -40), (312, -20)):
    cover_parts.append(rivet(x, y, 1, 0.0022, half=COVER))
cover_parts.append(rod("CoverHinge", 434, -32, -0.0110, COVER + 0.0022, 0.0052, "parkerized", 14))
cover_parts.append(rod("HingePin", 434, -32, COVER, COVER + 0.0028, 0.0026, "steel", 10))
cover_parts.append(slab("CoverLatch", [(290, -44), (304, -44), (304, -36), (290, -36)], 0.0090, "parkerized", bevel=0.0010))
feed_cover = kit.join("FeedCover", *cover_parts)
kit.set_origin(feed_cover, V(434, -32))

# Charging handle on the right, at its forward rest above the front of the trigger guard
# (non-reciprocating: it stays forward while firing; pulled 150 mm back along the slot to cock).
# One turned piece: thin stem through the slot, flat round shoe riding on the guide rail, slim neck,
# and a plain round knob whose domed end is 40 mm from the receiver.
HX = HANDLE_REST_MM
KNOB_SIDE = 0.0500                              # centre of the knob across the gun


def turned(name, profile, color, segments=16):
    """Solid of revolution across the gun, centred on the handle: profile = [(radius mm, side m), ...]
    from the inside out."""
    obj = kit.lathe(name, [(radius * MM, side) for radius, side in profile], color, segments=segments)
    axis = Vector(V(HX, HANDLE_Y))
    obj.data.transform(Matrix.Translation(axis) @ Matrix.Rotation(math.radians(90), 4, 'Y'))
    return obj


SHOE = RECEIVER + RAIL_OUT + 0.0002             # inner face of the shoe, just clear of the rail
handle_parts = [
    turned("HandleStem", [(2.4, SLOT_FLOOR + 0.0006), (2.4, SHOE + 0.0004)], "steel", 10),
    turned("HandleShoe", [(5.7, SHOE), (6.2, SHOE + 0.0005), (6.2, SHOE + 0.0017), (5.6, SHOE + 0.0023), (4.0, SHOE + 0.0026)], "parkerized", 20),
    turned("HandleKnob", [(4.6, SHOE + 0.0022), (3.7, SHOE + 0.0040), (3.5, SHOE + 0.0080), (3.9, 0.0360), (4.9, 0.0395), (5.6, 0.0425),
                          (5.8, 0.0460), (5.8, 0.0580), (5.4, 0.0600), (4.2, 0.0614), (2.2, 0.0620)], "parkerized", 20),
    # Worn bright ring where the hand rubs the parkerizing off the knob's edge.
    turned("KnobRing", [(5.8, 0.0566), (5.98, 0.0569), (5.98, 0.0576), (5.8, 0.0579)], "steel", 20),
]
handle = kit.join("Charging_Handle", *handle_parts)
kit.set_origin(handle, V(HX, HANDLE_Y, RECEIVER))
CHARGING_GRAB = Vector(V(HX, HANDLE_Y, KNOB_SIDE))

# Bolt + operating rod behind the ejection port. Open bolt: rests at the rear (front face at x 340).
BOLT_TRAVEL = 0.055
bolt = kit.join("Bolt",
                slab("BoltBody", [(282, -11), (340, -11), (340, 11), (282, 11)], 0.0110, "steel", bevel=0.0016, x=0.0045),
                slab("BoltLug", [(330, -7), (340, -7), (340, 5), (330, 5)], 0.0012, "aluminium", bevel=0.0004, x=0.0155),
                rod("FiringPin", 336, -1, 0.0150, 0.0165, 0.0018, "bore", 6),
                tube("OperatingRod", 282, 440, 27, 0.0050, "steel", 10, side=0.0020),
                slab("RodYoke", [(296, 8), (326, 8), (326, 31), (296, 31)], 0.0050, "parkerized", bevel=0.0008, x=0.0100))
kit.set_origin(bolt, V(340, 0))

blade = [(355, 60), (367, 60), (366, 76)] + curve((366, 90), (372, 96), (376, 100), 3) + [(370, 102)] + curve((360, 96), (356, 84), (355, 70), 3)
trigger = slab("Trigger", blade, 0.0035, "steel", bevel=0.0007)
kit.set_origin(trigger, V(360, 62))

# Cross-bolt safety through the housing above the grip (push button, red ring on the fire side).
SAFETY_FACE = HOUSING
safety = kit.join("Safety",
                  rod("SafetyBolt", 316, 55, -(SAFETY_FACE + 0.0035), SAFETY_FACE + 0.0015, 0.0045, "steel", 12),
                  rod("SafetyRing", 316, 55, -(SAFETY_FACE + 0.0028), -(SAFETY_FACE + 0.0012), 0.0047, "red", 12),
                  rod("SafetyBoss", 316, 55, -(SAFETY_FACE + 0.0010), -(SAFETY_FACE - 0.0004), 0.0065, "parkerized", 12))
kit.set_origin(safety, V(316, 55, 0.0))

# ---------------------------------------------------------------- 7.62x51 round, M13 link, belt
CASE_R, RIM = 0.00595, 35.5 * MM      # round centred on its own origin, bullet towards +Y
# Plain bottlenecked case: rim, one extraction groove, straight body, shoulder, neck.
# Profiles end on their outer radius: lathe() closes the ends with flat caps (no fan of slivers);
# the case's front cap and the bullet's base sit inside the neck, out of sight.
case_profile = [(0.0060, 0.0), (0.0060, 0.0013), (0.0050, 0.0018), (0.0050, 0.0030), (0.00597, 0.0040),
                (0.00575, 0.0400), (0.00445, 0.0440), (0.00440, 0.0510)]
bullet_profile = [(0.00392, 0.0), (0.00392, 0.0060)] + [(0.00392 * math.cos(t * 1.35) + 0.0002, 0.0060 + 0.0140 * math.sin(t * 1.35) / math.sin(1.35))
                                                        for t in (0.3, 0.6, 0.85)] + [(0.0006, 0.0198)]
ROUND_SIDES = 10


def lathe_y(name, profile, color, y0, segments=ROUND_SIDES):
    obj = kit.lathe(name, profile, color, segments=segments)
    obj.data.transform(Matrix.Translation((0, y0, 0)) @ Matrix.Rotation(math.radians(-90), 4, 'X'))
    return obj


round_mesh = kit.join("Round_00", lathe_y("Case", case_profile, "brass", -RIM),
                      lathe_y("Bullet", bullet_profile, "copper", -RIM + 0.0510),
                      kit.cylinder("Primer", (0, -RIM - 0.0002, 0), (0, -RIM + 0.0004, 0), 0.0024, "steel", segments=6))
# M13 link: dark sheet-steel hoops round the case (a double hoop at the rear, one at the front),
# joined by a spine underneath, with the tabs that hook into the neighbouring links.
HOOPS = ((-0.0280, -0.0236), (-0.0226, -0.0182), (-0.0060, -0.0010))


def link_parts():
    out = []
    for y0, y1 in HOOPS:
        out.append(kit.cylinder("LinkHoop", (0, y0, 0), (0, y1, 0), 0.0068, "slide", segments=ROUND_SIDES))
    out.append(kit.box("LinkSpine", (-0.0026, HOOPS[0][0], -0.0078), (0.0026, HOOPS[2][1], -0.0062), "slide"))
    out.append(kit.box("LinkTab", (0.0026, -0.0205, -0.0078), (0.0092, -0.0150, -0.0066), "slide"))
    out.append(kit.box("LinkTab", (-0.0092, -0.0115, -0.0078), (-0.0026, -0.0060, -0.0066), "slide"))
    return out


link_mesh = kit.join("Belt_Link_00", *link_parts())
case_only = kit.join("Case", lathe_y("CaseBody", case_profile + [(0.0040, 0.0510), (0.0040, 0.0480)], "brass", -0.0255),
                     kit.cylinder("CaseMouth", (0, 0.0222, 0), (0, 0.0256, 0), 0.0039, "bore", segments=ROUND_SIDES),
                     kit.cylinder("Primer", (0, -0.0257, 0), (0, -0.0251, 0), 0.0024, "steel", segments=6))
ejected_link = kit.join("Link", *link_parts())

PITCH = 14.0                                  # M13 link pitch, mm
ARC_R = 35.0
SEG_A, SEG_B = 60.0, 60.0 + math.pi * ARC_R / 2
BELT_COUNT = 15                               # s = 0 (centre of the tray) .. 196 mm (inside the pouch)


def belt_point(s):
    """Belt path in the gun's cross-section plane: (side mm, y mm) and the unit direction towards
    the gun, from s (mm) along the belt: 0 = centre of the feed tray, growing out to the pouch;
    below 0 the front round is pulled down towards the chamber (hidden in the receiver)."""
    if s < 0:                             # the stripped round drops into the receiver, out of sight
        return (0.0, BELT_Y - s), (1.0, 0.0)
    if s <= SEG_A:
        return (-s, BELT_Y), (1.0, 0.0)
    if s <= SEG_B:
        t = (s - SEG_A) / ARC_R
        return (-SEG_A - ARC_R * math.sin(t), BELT_Y + ARC_R * (1 - math.cos(t))), (math.cos(t), -math.sin(t))
    return (-SEG_A - ARC_R, BELT_Y + ARC_R + (s - SEG_B)), (0.0, -1.0)


def belt_pose(s, sway):
    """World location and Y rotation of a belt element at s, swayed `sway` m across the path."""
    (side, y), (dx, dy) = belt_point(s)
    gx, gz = dx, -dy                      # direction towards the gun in Blender X/Z
    weight = math.sin(math.pi * (s - 30) / 140) if 30 < s < 170 else 0.0
    nx, nz = -gz, gx
    location = Vector((side * MM + nx * sway * weight, Y0 + STATION, BORE - y * MM + nz * sway * weight))
    return location, math.atan2(-gz, gx)


belt = []
for k in range(BELT_COUNT):
    link = link_mesh if k == 0 else link_mesh.copy()
    rnd = round_mesh if k == 0 else round_mesh.copy()
    if k:
        bpy.context.scene.collection.objects.link(link)
        bpy.context.scene.collection.objects.link(rnd)
    link.name, rnd.name = f"Belt_Link_{k:02d}", f"Round_{k:02d}"
    rnd.parent = link
    rnd.matrix_parent_inverse = Matrix.Identity(4)
    rnd.matrix_basis = Matrix.Identity(4)
    location, angle = belt_pose(k * PITCH, 0.0)
    link.location, link.rotation_euler = location, (0.0, angle, 0.0)
    kit.parent(link, root)
    belt.append(link)

# Ejected case and link rest hidden inside the solid middle of the receiver (scale stays 1: a zero
# scale breaks Godot's basis maths); fire_cycle brings them out once per shot.
EJECTION = Vector(V(362, -1.5, 0.0130))          # case leaves from inside the port, straight out to the right
case_only.location = Vector(V(352, 14, 0.0))
ejected_link.location = Vector((0.0, Y0 + STATION, BORE - BELT_Y * MM))

for part in (receiver, stock, handguard, barrel, ammo_box, feed_cover, handle, bolt, trigger, safety, case_only, ejected_link):
    kit.parent(part, root)
kit.empty("Muzzle", V(LENGTH, 0), root)
kit.empty("Support", V(680, 48), root)
kit.empty("Ejection", V(362, -1.5, 0.0236), root)
kit.empty("LinkEjection", V(376, -1.5, 0.0260), root)
kit.empty("FeedTray", V(STATION_MM, BELT_Y, -0.0330), root)
kit.empty("ChargingGrab", CHARGING_GRAB, handle)

# ---------------------------------------------------------------- animations (NLA track per clip)
FPS = 240
CYCLE = 24                                    # 0.1 s = 600 rounds per minute
scene = bpy.context.scene
scene.render.fps = FPS
scene.frame_start, scene.frame_end = 0, CYCLE


def smooth(f, a, b):
    t = min(1.0, max(0.0, (f - a) / (b - a)))
    return t * t * (3 - 2 * t)


def bake(obj, track, frames, sample):
    """Key location/rotation/scale of obj on every frame from sample(f) -> (loc, euler, scale), then
    move the action into an NLA track named `track` (the glTF exporter makes one animation per name)."""
    data = obj.animation_data or obj.animation_data_create()
    action = bpy.data.actions.new(f"{obj.name}|{track}")
    data.action = action
    rest = obj.location.copy(), obj.rotation_euler.copy(), obj.scale.copy()
    for f in frames:
        loc, rot, scale = sample(f)
        obj.location, obj.rotation_euler, obj.scale = loc, rot, scale
        for path in ("location", "rotation_euler", "scale"):
            obj.keyframe_insert(path, frame=f)
    data.action = None
    nla = data.nla_tracks.new()
    nla.name = track
    nla.strips.new(track, frames[0], action)
    obj.location, obj.rotation_euler, obj.scale = rest


FRAMES = list(range(CYCLE + 1))
CHARGE = 144                                  # 0.6 s
CHARGE_FRAMES = list(range(CHARGE + 1))
rest_of = {obj.name: (obj.location.copy(), obj.rotation_euler.copy(), obj.scale.copy())
           for obj in [bolt, trigger, case_only, ejected_link, handle] + belt}


def still(obj):
    loc, rot, scale = rest_of[obj.name]
    return lambda f: (loc, rot, scale)


def belt_sample(k):
    def sample(f):
        progress = smooth(f, 2, 15)          # the belt moves one link while the bolt runs forward
        sway = 0.0028 * math.sin(2 * math.pi * f / CYCLE)
        location, angle = belt_pose((k - progress) * PITCH, sway)
        return location, Vector((0.0, angle, 0.0)), Vector((1, 1, 1))
    return sample


def bolt_sample(f):
    loc, rot, scale = rest_of["Bolt"]
    travel = smooth(f, 0, 7) - smooth(f, 9, 18)   # forward (strips, chambers, fires), back to the sear
    return loc + Vector((0, BOLT_TRAVEL * travel, 0)), rot, scale


CASE_OUT = 9                                  # the bolt starts back: the case appears in the port


def case_sample(f):
    """Thrown straight out of the port to the right at 3.4 m/s (no tumbling until it is clear of the
    receiver, so it never cuts through the port's edges), then tumbles and drops; it is still in
    sight at the cycle's last frame (23), 19 cm out, and is hidden only at the loop point."""
    loc, rot, scale = rest_of["Case"]
    if f < CASE_OUT or f >= CYCLE:
        return loc, rot, scale
    t = (f - CASE_OUT) / FPS
    spin = max(0.0, t - 0.006)
    offset = Vector((3.4 * t, -0.30 * t, -0.753 * t - 4.9 * t * t))   # ends where vr_guns.gd takes over (case_handoff)
    return EJECTION + offset, Vector((spin * 20.0, 0.0, -spin * 55.0)), scale


def link_sample(f):
    loc, rot, scale = rest_of["Link"]
    if f < 6 or f >= CYCLE:
        return loc, rot, scale
    loc = Vector(V(376, -1.5, 0.0))
    slide = smooth(f, 6, 14) * 0.036          # slides out through the ejection window, then drops
    t = max(0.0, (f - 14) / FPS)
    offset = Vector((slide + 1.6 * t, 0.0, -9.8 * 2.0 * t * t))
    return loc + offset, Vector((0.0, t * 30.0, 0.0)), scale


def trigger_sample(f):
    loc, rot, scale = rest_of["Trigger"]
    return loc, Vector((math.radians(-14.0) * smooth(f, 0, 12), 0, 0)), scale


# charge: the handle runs back along the slot (frames 0..54), is held at the end (54..66), then is
# pushed forward again (66..132). Over its last 30 mm back it carries the bolt 30 mm past the sear;
# let go at frame 66 the bolt snaps forward onto the sear (66..72) and stays there.
HANDLE_TRAVEL = HANDLE_TRAVEL_MM * MM
BOLT_OVERTRAVEL = 0.030
CHARGE_BACK, CHARGE_HOLD, CHARGE_HOME = 54, 66, 132


def handle_travel(f):
    return HANDLE_TRAVEL * (smooth(f, 0, CHARGE_BACK) - smooth(f, CHARGE_HOLD, CHARGE_HOME))


def handle_sample(f):
    loc, rot, scale = rest_of["Charging_Handle"]
    return loc - Vector((0, handle_travel(f), 0)), rot, scale


def bolt_charge_sample(f):
    loc, rot, scale = rest_of["Bolt"]
    if f <= CHARGE_HOLD:
        back = max(0.0, handle_travel(f) - (HANDLE_TRAVEL - BOLT_OVERTRAVEL))
    else:
        back = BOLT_OVERTRAVEL * (1.0 - smooth(f, CHARGE_HOLD, CHARGE_HOLD + 6))
    return loc - Vector((0, back, 0)), rot, scale


# Track order: trigger_pull, fire_cycle, charge, then idle on top (rest pose of everything the
# other clips move). The Charging_Handle has no fire_cycle track: it never moves when firing.
bake(trigger, "trigger_pull", FRAMES, trigger_sample)
for k, link in enumerate(belt):
    bake(link, "fire_cycle", FRAMES, belt_sample(k))
bake(bolt, "fire_cycle", FRAMES, bolt_sample)
bake(case_only, "fire_cycle", FRAMES, case_sample)
bake(ejected_link, "fire_cycle", FRAMES, link_sample)
bake(handle, "charge", CHARGE_FRAMES, handle_sample)
bake(bolt, "charge", CHARGE_FRAMES, bolt_charge_sample)
for obj in [bolt, case_only, ejected_link, handle] + belt:
    bake(obj, "idle", FRAMES, still(obj))
scene.frame_set(0)


def show(track, frame):
    """Evaluate one clip for the preview renders (mute the other tracks)."""
    playing = ("idle",) if track == "idle" else (track, "trigger_pull")
    for obj in bpy.data.objects:
        if obj.animation_data:
            for nla in obj.animation_data.nla_tracks:
                nla.mute = nla.name not in playing
    scene.frame_set(frame)


def godot(v):
    """Blender world point -> Godot (the glTF's Y-up axes)."""
    return (round(v.x, 4), round(v.z, 4), round(-v.y, 4))


def report_animations():
    for track in ("idle", "fire_cycle", "trigger_pull"):
        print(f"ANIM {track} frames 0..{CYCLE} at {FPS} fps = {CYCLE / FPS:.3f} s")
    print(f"ANIM charge frames 0..{CHARGE} at {FPS} fps = {CHARGE / FPS:.3f} s")
    rest = rest_of["Charging_Handle"][0]
    print("CHARGING_HANDLE rest godot", godot(rest), "grab godot", godot(CHARGING_GRAB),
          f"travel godot +Z {HANDLE_TRAVEL:.3f} m (grab back at {godot(CHARGING_GRAB - Vector((0, HANDLE_TRAVEL, 0)))})")
    last = CYCLE - 1
    case_at = case_sample(last)[0]
    print(f"CASE last shown at fire_cycle frame {last} ({last / FPS:.4f} s) godot {godot(case_at)}, "
          f"{(case_at - Vector(V(362, -1.5, 0.0236))).length:.3f} m from Ejection; hidden from frame {CYCLE} (loop point)")


def before_preview(out):
    show("idle", 0)


def report_triangles():
    """Real triangle count per part and in total (what the GPU draws; belt rounds included)."""
    total = 0
    for obj in sorted(bpy.data.objects, key=lambda o: o.name):
        if obj.type == 'MESH':
            obj.data.calc_loop_triangles()
            count = len(obj.data.loop_triangles)
            total += count
            print(f"TRIS {obj.name:16s} {count}")
    print(f"TRIS_TOTAL {total}")


def render_ortho(path, columns, centre=(-0.035, 0.172, 0.0), scale=1.22):
    """Orthographic render; columns = the camera's right, up and back axes in Blender world space."""
    scene = bpy.context.scene
    scene.render.engine = 'BLENDER_WORKBENCH'
    scene.display.shading.light = 'STUDIO'
    scene.display.shading.color_type = 'TEXTURE'
    scene.display.shading.show_cavity = True
    scene.display.shading.show_shadows = False
    scene.render.resolution_x, scene.render.resolution_y = 1600, 620
    cam_data = bpy.data.cameras.new("ortho")
    cam_data.type = 'ORTHO'
    cam_data.ortho_scale = scale
    cam = bpy.data.objects.new("OrthoCamera", cam_data)
    scene.collection.objects.link(cam)
    right, up, back = (Vector(c) for c in columns)
    rot = Matrix((right, up, back)).transposed()
    cam.matrix_world = Matrix.Translation(Vector(centre) + back * 1.0) @ rot.to_4x4()
    scene.camera = cam
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    bpy.data.objects.remove(cam, do_unlink=True)


def render_wire(path, target, distance, azimuth, elevation, size=(2800, 1800)):
    """Grey model with every triangle's edges drawn in black (shows the mesh density)."""
    scene = bpy.context.scene
    scene.render.engine = 'BLENDER_WORKBENCH'
    scene.display.shading.light = 'STUDIO'
    scene.display.shading.color_type = 'OBJECT'
    scene.display.shading.show_cavity = False
    scene.display.shading.show_shadows = False
    scene.render.resolution_x, scene.render.resolution_y = size
    wires = []
    for obj in [o for o in bpy.data.objects if o.type == 'MESH']:
        obj.color = (0.70, 0.70, 0.70, 1.0)
        wire = obj.copy()
        scene.collection.objects.link(wire)
        wire.matrix_world = obj.matrix_world.copy()
        wire.parent = None
        wire.animation_data_clear()
        wire.matrix_world = obj.matrix_world.copy()
        wire.modifiers.new("tri", 'TRIANGULATE')
        mod = wire.modifiers.new("wire", 'WIREFRAME')
        mod.thickness, mod.use_even_offset, mod.use_replace = 0.00022, True, True
        wire.color = (0.02, 0.02, 0.02, 1.0)
        wires.append(wire)
    cam_data = bpy.data.cameras.new("wire")
    cam_data.lens, cam_data.clip_start = 50, 0.002
    cam = bpy.data.objects.new("WireCamera", cam_data)
    scene.collection.objects.link(cam)
    az, el, t = math.radians(azimuth), math.radians(elevation), Vector(target)
    cam.location = t + Vector((math.cos(el) * math.cos(az), math.cos(el) * math.sin(az), math.sin(el))) * distance
    cam.rotation_euler = (t - cam.location).to_track_quat('-Z', 'Y').to_euler()
    scene.camera = cam
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    for obj in wires + [cam]:
        bpy.data.objects.remove(obj, do_unlink=True)
    scene.display.shading.color_type = 'TEXTURE'


report_animations()
report_triangles()
kit.finish("vr_gun_m60", out_dir, previews=[
    ("right", dict(target=(0, 0.17, 0.0), distance=1.9, azimuth=0, elevation=4)),
    ("left", dict(target=(0, 0.17, -0.02), distance=1.9, azimuth=180, elevation=6)),
    ("top34", dict(target=(0, 0.17, 0.0), distance=1.8, azimuth=140, elevation=35)),
    ("feed", dict(target=V(400, 10, -0.04), distance=0.55, azimuth=200, elevation=22)),
], before_preview=before_preview, export_options=dict(export_animation_mode='NLA_TRACKS', export_optimize_animation_size=False,
                                                                       export_optimize_animation_keep_anim_object=True))

if "--preview" in sys.argv:
    for index, frame in enumerate((0, 8, 14, 20)):
        show("fire_cycle", frame)
        kit.render_preview(os.path.join(out_dir, f"vr_gun_m60_preview_fire_{index}_f{frame:02d}.png"),
                           target=V(385, 10, 0.075), distance=0.72, azimuth=-90, elevation=62)
    # Charging handle close-ups from the right: at rest, and at the end of its travel (charge clip).
    show("idle", 0)
    close = dict(target=V(350, 10, 0.035), distance=0.50, azimuth=38, elevation=30)
    kit.render_preview(os.path.join(out_dir, "vr_gun_m60_preview_charge_rest.png"), **close)
    show("charge", (CHARGE_BACK + CHARGE_HOLD) // 2)
    kit.render_preview(os.path.join(out_dir, "vr_gun_m60_preview_charge_back.png"), **close)
    show("idle", 0)
    # Barrel to the right: from above the gun's left side is at the top of the picture, from below at the bottom.
    render_ortho(os.path.join(out_dir, "vr_gun_m60_preview_top.png"), ((0, 1, 0), (-1, 0, 0), (0, 0, 1)))
    render_ortho(os.path.join(out_dir, "vr_gun_m60_preview_bottom.png"), ((0, 1, 0), (1, 0, 0), (0, 0, -1)))
    render_wire(os.path.join(out_dir, "vr_gun_m60_preview_wire.png"), (0, 0.17, 0.0), 1.9, 0, 4)
    render_wire(os.path.join(out_dir, "vr_gun_m60_preview_wire_close.png"), V(330, 20, 0.0), 0.62, 0, 4)
    print("FIRE_PREVIEWS_DONE")
