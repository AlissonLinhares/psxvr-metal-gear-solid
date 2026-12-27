"""Stinger (FIM-92 style) man-portable missile system, original geometry traced to the side view of
the user's reference photo, scaled to the real 1.52 m launch tube; shapes and finish follow two
later photos of it on the shoulder (wide black front cap with orange squares and a violet window,
plain dark tube, boxy gripstock, drum-shaped battery unit, sight tray standing above the tube).

Bare weapon only, as the player asked: no IFF antenna, IFF box, cable or carrying strap. Launch
tube with front window and flared rear, reusable gripstock near the front (handguard block,
trigger, safety, uncage bar), battery/coolant unit (BCU) under it and the sight on the left.
The sight's display (the "screen" coloured face at SCREEN) is drawn by vr_lens.gd, entry "stinger":
its place and size are repeated there.
The tube is open at the front and stays on the gun; the missile (the "Magazine" part) goes in
tail first through the muzzle.

Run: blender -b --factory-startup --python stinger.py -- <output dir> [--preview]

Outlines are in reference-photo pixels (P(x, y)): 1 px = 2.18 mm, front at x 28, rear at x 725;
the photo's slight tilt is taken out.
Parts: Gripstock, Trigger, Uncage, BCU (removable), Magazine (missile).
Markers: Muzzle, MagWell (tube mouth, where the missile goes in), Support, SightEye.
"""
import math
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import vr_model_kit as kit  # noqa: E402

out_dir = kit.out_dir_from_args(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "build"))
kit.reset()
root = kit.empty("STINGER", size=0.1)

PX = 1.520 / (725 - 28)
GRIP_X, GRIP_FRONT = 258, -0.055       # grip front strap: pixel, metres
TZ, TR = 0.075, 0.0450                 # tube axis height and radius
SIDES = (-1, 1)


def P(x, y):
    axis = 124 - (x - 45) * 0.011      # tube axis in the photo
    return (GRIP_FRONT + (GRIP_X - x) * PX, TZ + (axis - y) * PX)


def PS(points):
    return [P(x, y) for x, y in points]


def V(x, y, side=0.0):
    py, pz = P(x, y)
    return (side, py, pz)


def T(x, side=0.0, up=0.0):
    """Point on the tube axis at pixel x."""
    return (side, GRIP_FRONT + (GRIP_X - x) * PX, TZ + up)


def slab(name, points, half, color="launcher", bevel=0.0015, x=0.0, holes=(), resolution=2):
    return kit.prism(name, kit.inset(PS(points), bevel), half, color, bevel=bevel, x=x, resolution=resolution,
                     holes=[kit.inset(PS(hole), -bevel) for hole in holes])


def rod(name, x, y, side0, side1, radius, color="steel", segments=20, cap=None):
    return kit.cylinder(name, V(x, y, side0), V(x, y, side1), radius, color, segments=segments, cap_radius=cap)


def ring(name, x0, x1, radius, color="launcher", cap=None, segments=48):
    """Solid band of the tube between two pixel stations (front to rear)."""
    return kit.cylinder(name, T(x0), T(x1), radius, color, segments=segments, cap_radius=cap)


def hoop(name, x, radius, minor, color="launcher"):
    return kit.torus(name, T(x), (0, 1, 0), radius, minor, color, segments=48, ring=8)


curve = kit.curve

# ---------------------------------------------------------------- launch tube (open at the front)
tube = [ring("TubeBody", 60, 690, TR)]
# Forward section: plain sleeve between two low lips.
tube += [ring("Sleeve", 92, 236, TR + 0.0026), ring("SleeveLipA", 90, 96, TR + 0.0044), ring("SleeveLipB", 232, 238, TR + 0.0044)]
# Front: neck, taper and the wide smooth cap with its bright rim.
CAP = TR + 0.0110
tube += [ring("Neck", 60, 94, TR + 0.0012), ring("NeckRing", 78, 82, TR + 0.0034, "polymer"),
         ring("FrontCap", 31, 68, CAP, "polymer"), ring("CapTaper", 68, 76, CAP, "polymer", cap=TR + 0.0020),
         ring("CapLip", 62, 65, CAP + 0.0010, "slide"), ring("CapRim", 28.4, 30.6, CAP + 0.0014, "steel")]


def patch(name, x0, x1, middle, width, color):
    """Painted square on the front cap: `middle` angle (degrees, 0 = the gun's right), `width` metres."""
    radius, half = CAP + 0.0004, width / CAP / 2

    def point(u, v):
        a = math.radians(middle) + (u - 0.5) * 2 * half
        return (math.cos(a) * radius, T(x0 + (x1 - x0) * v)[1], TZ + math.sin(a) * radius)
    return kit.sheet(name, 6, 1, point, color)


tube += [patch("Square", 43, 56, angle, 0.0280, "marking") for angle in (25, 155, 270)]
# Small stencil lines beside the squares.
tube += [patch("Stencil", x, x + 0.9, 90, width, "engrave") for x, width in ((44, 0.030), (47, 0.022), (50, 0.026))]
# Few bands along the plain rear half, seam line and hanger lugs (no strap).
for x in (318, 612):
    tube += [ring("Band", x, x + 6, TR + 0.0018), ring("BandEdge", x + 2, x + 4, TR + 0.0026, "slide")]
tube += [ring("BandDark", 640, 652, TR + 0.0014, "slide")]
tube.append(kit.box("Conduit", (-0.0050, T(640)[1], TZ - TR - 0.0040), (0.0050, T(310)[1], TZ - TR + 0.0020), "launcher", bevel=0.0015))
for x in (345, 628):
    tube.append(kit.box("Lug", (-0.0090, T(x + 8)[1], TZ - TR - 0.0090), (0.0090, T(x)[1], TZ - TR + 0.0020), "slide", bevel=0.0020))
# Flared rear end (a smooth bell) with the blowout disk.
bell = [(660, 0.0), (676, 0.0012), (690, 0.0050), (702, 0.0120), (711, 0.0205), (716, 0.0225)]
for (x0, r0), (x1, r1) in zip(bell, bell[1:]):
    tube.append(ring("Flare", x0, x1, TR + r0, "polymer", cap=TR + r1))
tube += [ring("RearRing", 716, 722, TR + 0.0225, "polymer"), ring("RearBevel", 722, 725, TR + 0.0225, "polymer", cap=TR + 0.0180),
         ring("BlowoutDisk", 725, 725.6, 0.0470, "slide"), hoop("BlowoutRim", 725, 0.0490, 0.0030, "steel")]
# Bore: every band the missile passes through is hollowed out, then lined in black.
BORE, BORE_END = 0.0395, T(28)[1] - 0.860


def bore(part):
    """Cut the bore through a part."""
    kit.cut(part, kit.cylinder("BoreCut", (0, T(28)[1] + 0.050, TZ), (0, BORE_END, TZ), BORE, "bore", segments=48))
    kit._smooth(part)
    return part


for part in tube:
    if part.name.split(".")[0] in ("TubeBody", "Sleeve", "SleeveLipA", "SleeveLipB", "Neck", "NeckRing", "FrontCap", "CapTaper", "CapLip", "CapRim", "Band", "BandEdge"):
        bore(part)
lining = kit.lathe("BoreLining", [(BORE - 0.0003, 0.0), (0.0, 0.0)], "bore", segments=48)
lining.data.transform(kit.Matrix.Translation((0, BORE_END + 0.0005, TZ)) @ kit.Matrix.Rotation(math.radians(-90), 4, "X"))
tube += [lining, hoop("MouthEdge", 28.8, BORE + 0.0022, 0.0018, "slide")]

# ---------------------------------------------------------------- missile (reloadable part)
MR, TIP, TAIL = 0.0375, T(44)[1], T(44)[1] - 0.800


def lathe_y(name, profile, y, color, segments=40):
    """Lathe along +Y: profile = [(radius, distance forward of y), ...]."""
    obj = kit.lathe(name, profile, color, segments=segments)
    obj.data.transform(kit.Matrix.Translation((0, y, TZ)) @ kit.Matrix.Rotation(math.radians(-90), 4, "X"))
    return obj


def mring(name, y0, y1, radius, color="launcher", cap=None, segments=40):
    return kit.cylinder(name, (0, y0, TZ), (0, y1, TZ), radius, color, segments=segments, cap_radius=cap)


missile = [mring("Body", TAIL + 0.090, TIP - 0.090, MR),
           mring("Boat", TAIL + 0.030, TAIL + 0.090, MR * 0.84, "steel", cap=MR),
           lathe_y("Nozzle", [(MR * 0.45, 0.034), (MR * 0.66, 0.0), (MR * 0.74, 0.0), (MR * 0.74, 0.034)], TAIL, "slide"),
           mring("NozzleDark", TAIL + 0.0300, TAIL + 0.0290, MR * 0.45, "bore"),
           # Guidance section, then the rounded seeker window.
           lathe_y("Ogive", [(MR, 0.0), (MR * 0.96, 0.020), (MR * 0.84, 0.042), (MR * 0.84, 0.066), (0.0, 0.066)], TIP - 0.090, "slide"),
           # Violet infrared window: loaded, it fills the mouth of the tube like in the photo.
           lathe_y("Seeker", [(MR * 0.84, 0.0), (MR * 0.84, 0.016), (MR * 0.78, 0.028), (MR * 0.64, 0.038), (MR * 0.44, 0.0450), (MR * 0.22, 0.049), (0.0, 0.050)], TIP - 0.0242, "window"),
           mring("Guidance", TIP - 0.200, TIP - 0.090, MR + 0.0002, "steel"),
           mring("Motor", TAIL + 0.230, TAIL + 0.236, MR + 0.0006, "slide"),
           mring("BandYellow", TIP - 0.262, TIP - 0.250, MR + 0.0005, "warning"),
           mring("BandBrown", TAIL + 0.300, TAIL + 0.312, MR + 0.0005, "wood")]
missile += [mring("Joint", y, y + 0.003, MR + 0.0006, "slide") for y in (TIP - 0.203, TIP - 0.093, TAIL + 0.420, TAIL + 0.093)]
for k in range(4):          # wrap-around tail fins and the nose canards, folded flush
    a = math.pi / 2 * k + math.pi / 4
    c, d = math.cos(a), math.sin(a)
    missile.append(kit.cylinder("FoldedFin", (c * (MR - 0.0008), TAIL + 0.105, TZ + d * (MR - 0.0008)), (c * (MR - 0.0008), TAIL + 0.215, TZ + d * (MR - 0.0008)), 0.0022, "steel", segments=8))
    missile.append(kit.cylinder("Canard", (c * (MR - 0.0008), TIP - 0.170, TZ + d * (MR - 0.0008)), (c * (MR - 0.0008), TIP - 0.115, TZ + d * (MR - 0.0008)), 0.0020, "slide", segments=8))
    c, d = math.cos(a + math.pi / 4), math.sin(a + math.pi / 4)
    missile.append(kit.cylinder("SideScrew", (c * (MR - 0.001), TIP - 0.145, TZ + d * (MR - 0.001)), (c * (MR + 0.0007), TIP - 0.145, TZ + d * (MR + 0.0007)), 0.0028, "slide", segments=12))
magazine = kit.join("Magazine", *missile)
kit.set_origin(magazine, (0, 0.0, TZ))

# ---------------------------------------------------------------- gripstock
parts = tube
# Cradle: two flat straps that hold the tube, latched on the right.
for x0, x1 in ((99, 111), (283, 293)):
    parts.append(bore(ring("Strap", x0, x1, TR + 0.0052, "slide")))
    parts.append(kit.box("Latch", (TR + 0.0030, T(x1)[1], TZ - 0.0110), (TR + 0.0110, T(x0)[1], TZ + 0.0110), "steel", bevel=0.0015))
    parts.append(kit.cylinder("LatchPin", (TR + 0.0090, T(x1 + 1)[1], TZ - 0.0060), (TR + 0.0090, T(x0 - 1)[1], TZ - 0.0060), 0.0026, "slide", segments=12))
# Box-shaped electronics housing under the tube: straight sides, flat plates, square corners.
block = [(68, 134), (240, 136), (240, 164), (230, 178), (184, 187), (78, 185), (68, 176)]
parts.append(bore(slab("Housing", block, 0.0285, "launcher", bevel=0.0022)))
parts.append(bore(slab("Saddle", [(84, 126), (240, 128), (240, 143), (84, 143)], 0.0345, "launcher", bevel=0.0020)))
for side in SIDES:
    face = side * 0.0285
    parts.append(slab("CoverPlate", [(112, 147), (180, 147), (180, 181), (112, 180)], 0.0018, "graphite", bevel=0.0010, x=face))
    parts.append(slab("CoverStep", [(120, 153), (152, 153), (152, 175), (120, 175)], 0.0032, "launcher", bevel=0.0010, x=face))
    parts.append(slab("SidePlate", [(188, 147), (234, 147), (234, 161), (225, 173), (188, 181)], 0.0014, "graphite", bevel=0.0009, x=face))
    parts.append(slab("Label", [(158, 154), (175, 154), (175, 164), (158, 164)], 0.0022, "engrave", bevel=0.0002, x=face))
    for y in (155.8, 158.2, 160.6):
        parts.append(slab("LabelLine", [(160, y), (173, y), (173, y + 0.9), (160, y + 0.9)], 0.0024, "polymer", bevel=0.0001, x=face))
    # Front corner: box with its two spring latches.
    parts.append(slab("LatchBox", [(70, 145), (105, 145), (105, 181), (80, 181), (70, 172)], 0.0034, "polymer", bevel=0.0014, x=face))
    for x in (77, 91):
        parts.append(slab("SpringLatch", [(x, 150), (x + 9, 150), (x + 9, 171), (x, 171)], 0.0050, "slide", bevel=0.0012, x=face))
        parts.append(slab("LatchTongue", [(x + 2, 167), (x + 7, 167), (x + 7, 177), (x + 2, 177)], 0.0062, "steel", bevel=0.0008, x=face))
    for x, y in ((115, 150), (177, 150), (115, 177), (177, 178), (192, 151), (230, 151), (192, 176)):
        parts.append(rod("Screw", x, y, side * 0.0280, side * 0.0310, 0.0026, "steel", 12))
parts.append(slab("FrontPlate", [(65, 141), (70, 139), (70, 174), (65, 170)], 0.0235, "polymer", bevel=0.0012))
for x in (-0.0125, 0.0125):
    parts.append(kit.box("FrontLatch", (x - 0.0070, T(66)[1], V(65, 166)[2]), (x + 0.0070, T(61.5)[1], V(65, 147)[2]), "slide", bevel=0.0014))
parts.append(slab("BcuSocket", [(182, 181), (228, 175), (228, 188), (182, 190)], 0.0320, "slide", bevel=0.0025))
# Rear strut from the cradle down to the pistol grip, open behind the trigger.
strut = [(232, 138), (302, 138), (302, 152), (292, 166), (288, 178), (254, 178), (256, 160), (246, 150), (232, 150)]
parts.append(slab("Strut", strut, 0.0160, bevel=0.0030, resolution=3, holes=[[(268, 148), (290, 148), (290, 153), (281, 163), (268, 163)]]))
parts.append(bore(slab("StrutSaddle", [(278, 132), (300, 132), (300, 142), (278, 142)], 0.0260, bevel=0.0030)))
# Pistol grip: black, finger swells, flared base.
grip = [(256, 170), (287, 168), (290, 190), (297, 226), (297, 234), (290, 237), (264, 237), (261, 232)]
grip += curve((258, 226), (264, 219), (259, 213), 3) + curve((256, 207), (262, 200), (258, 194), 3) + [(256, 184)]
parts.append(slab("Grip", grip, 0.0158, "polymer", bevel=0.0045, resolution=3))
for side in SIDES:
    parts.append(slab("GripPanel", [(266, 184), (284, 182), (290, 224), (269, 227)], 0.0012, "rubber", bevel=0.0008, x=side * 0.0158))
    for k in range(7):
        y = 187 + k * 5.5
        parts.append(slab("GripRib", [(268 + k * 0.5, y), (283 + k * 0.9, y), (283 + k * 0.9, y + 2), (268 + k * 0.5, y + 2)], 0.0008, "rubber", bevel=0.0003, x=side * 0.0171))
    parts.append(rod("GripScrew", 276, 231, side * 0.0140, side * 0.0166, 0.0030, "steel", 12))
# Trigger guard and the safety / actuator lever.
parts.append(kit.tube("TriggerGuard", [V(*p) for p in ((226, 158), (222, 170), (223, 182), (230, 189), (244, 190), (258, 188))], 0.0036, "polymer"))
parts.append(slab("TriggerHousing", [(228, 148), (256, 148), (256, 168), (236, 168), (228, 160)], 0.0125, bevel=0.0020))
parts.append(slab("Safety", [(243, 154), (256, 154), (260, 160), (256, 164), (243, 162)], 0.0022, "steel", bevel=0.0008, x=-0.0172))
parts.append(rod("SafetyPivot", 247, 158, -0.0120, -0.0205, 0.0042, "steel", 18))
# Sight on the left: arm hinged on the tube, display facing the shooter and, over it, the long tray
# that stands above the tube in the photos (rounded front end, ribs underneath).
SX = -0.0800                                            # sight line: left of the tube axis
SCREEN, SCREEN_SIZE = (SX, -0.1120, 0.1450), (0.0940, 0.0590)   # centre and width x height
back, front = SCREEN[1], 0.2300                         # tray, along the gun
HALF, WALL = 0.0520, 0.0025                             # tray half width, skirt thickness


def under(y):
    """Height of the tray's underside: it climbs a little towards the front."""
    return 0.1830 + (y - back) * 0.045


arm_z = 0.1000
parts.append(kit.box("SightArm", (-0.0640, back + 0.0150, arm_z - 0.0080), (-0.0500, 0.0900, arm_z + 0.0080), "slide", bevel=0.0025))
for y in (-0.0500, 0.0600):
    parts.append(kit.box("ArmBracket", (-0.0580, y - 0.0140, arm_z - 0.0130), (-0.0300, y + 0.0140, arm_z + 0.0060), "slide", bevel=0.0025))
    parts.append(kit.cylinder("ArmPin", (-0.0570, y - 0.0180, arm_z + 0.0090), (-0.0570, y + 0.0180, arm_z + 0.0090), 0.0050, "steel", segments=16))
    parts.append(kit.cylinder("ArmScrew", (-0.0630, y, arm_z), (-0.0660, y, arm_z), 0.0042, "steel", segments=14))
# Display: housing, raised frame, dark face, buttons and its cable.
hw, hh = SCREEN_SIZE[0] / 2 + 0.0070, SCREEN_SIZE[1] / 2 + 0.0070
parts.append(kit.box("ScreenBody", (SX - hw, back + 0.0020, SCREEN[2] - hh), (SX + hw, back + 0.0260, SCREEN[2] + hh), "polymer", bevel=0.0035))
parts.append(kit.box("ScreenBack", (SX - hw + 0.0120, back + 0.0240, SCREEN[2] - hh + 0.0100), (SX + hw - 0.0120, back + 0.0400, SCREEN[2] + hh - 0.0060), "slide", bevel=0.0040))
for x0, x1, z0, z1 in ((-hw, hw, hh - 0.0065, hh), (-hw, hw, -hh, 0.0065 - hh), (-hw, 0.0065 - hw, 0.0062 - hh, hh - 0.0062), (hw - 0.0065, hw, 0.0062 - hh, hh - 0.0062)):
    parts.append(kit.box("ScreenFrame", (SX + x0, back - 0.0040, SCREEN[2] + z0), (SX + x1, back + 0.0060, SCREEN[2] + z1), "rubber", bevel=0.0014))
parts.append(kit.box("ScreenFace", (SX - SCREEN_SIZE[0] / 2, back + 0.0008, SCREEN[2] - SCREEN_SIZE[1] / 2), (SX + SCREEN_SIZE[0] / 2, back + 0.0030, SCREEN[2] + SCREEN_SIZE[1] / 2), "screen"))
for k in range(3):
    parts.append(kit.cylinder("ScreenButton", (SX - hw, back + 0.0140, SCREEN[2] - 0.0140 + k * 0.0140), (SX - hw - 0.0022, back + 0.0140, SCREEN[2] - 0.0140 + k * 0.0140), 0.0036, "steel", segments=14))
parts.append(kit.box("ScreenFoot", (-0.0700, back + 0.0060, arm_z - 0.0060), (-0.0480, back + 0.0300, SCREEN[2] - hh + 0.0040), "slide", bevel=0.0025))
parts.append(kit.tube("ScreenCable", [(-0.0480, back + 0.0360, SCREEN[2] - 0.0100), (-0.0350, back + 0.0580, 0.1380), (-0.0380, back + 0.0820, 0.1220), (-0.0440, back + 0.1000, 0.1060)], 0.0026, "rubber"))


def tray_edge(inside=0.0, steps=14):
    """Tray outline from above: square at the shooter's end, half round at the front."""
    r = HALF - inside
    y1 = front - HALF
    arc = [(SX + r * math.cos(math.pi * k / steps), y1 + r * math.sin(math.pi * k / steps)) for k in range(steps + 1)]
    return [(SX + r, back + inside)] + arc + [(SX - r, back + inside)]


def tray_plate(name, outline, z0, z1, color):
    """Plate over `outline`, z0..z1 above the tray's sloping underside."""
    n = len(outline)
    vertices = [(x, y, under(y) + z) for z in (z0, z1) for x, y in outline]
    faces = [tuple(reversed(range(n))), tuple(range(n, 2 * n))] + [(k, (k + 1) % n, n + (k + 1) % n, n + k) for k in range(n)]
    mesh = kit.bpy.data.meshes.new(name)
    mesh.from_pydata(vertices, [], faces)
    obj = kit._link(kit.bpy.data.objects.new(name, mesh))
    kit.paint(obj, color)
    return obj


parts.append(tray_plate("TrayTop", tray_edge(), 0.0100, 0.0135, "polymer"))
parts.append(tray_plate("TrayRidge", [(SX - 0.0300, back + 0.0200), (SX + 0.0300, back + 0.0200), (SX + 0.0300, front - 0.0560), (SX - 0.0300, front - 0.0560)], 0.0135, 0.0155, "graphite"))
rim, inner = tray_edge(), tray_edge(WALL)
for k in range(len(rim)):                               # skirt around the edge, open towards the shooter
    if k == len(rim) - 1:
        break
    parts.append(tray_plate("TraySkirt", [rim[k], rim[k + 1], inner[k + 1], inner[k]], -0.0070, 0.0105, "polymer"))


def tray_rib(a, b, width=0.0011):
    dx, dy = b[0] - a[0], b[1] - a[1]
    length = math.hypot(dx, dy)
    nx, ny = -dy / length * width, dx / length * width
    parts.append(tray_plate("TrayRib", [(a[0] - nx, a[1] - ny), (b[0] - nx, b[1] - ny), (b[0] + nx, b[1] + ny), (a[0] + nx, a[1] + ny)], -0.0020, 0.0105, "graphite"))


stations = [back + 0.0400 + k * 0.0480 for k in range(6)]
for k, y in enumerate(stations):
    tray_rib((SX + HALF - WALL, y), (SX - HALF + WALL, y))
    if k + 1 < len(stations):                           # the triangles between the cross ribs
        side = 1 if k % 2 else -1
        tray_rib((SX - side * (HALF - WALL), y), (SX + side * (HALF - WALL), stations[k + 1]))
# Folding link that holds the tray up from the arm, with its pins.
link_low, link_high = (-0.0570, 0.0600, arm_z + 0.0090), (-0.0400, 0.1150, under(0.1150) + 0.0040)
parts.append(kit.cylinder("TrayLink", link_low, link_high, 0.0042, "slide", segments=12))
parts.append(kit.cylinder("LinkPin", (-0.0480, 0.1150, link_high[2]), (-0.0260, 0.1150, link_high[2]), 0.0050, "steel", segments=14))
for y in (0.1040, 0.1260):
    parts.append(kit.box("LinkEar", (-0.0330, y - 0.0040, under(y) - 0.0040), (-0.0240, y + 0.0040, under(y) + 0.0130), "steel", bevel=0.0012))
# Plain sights on top of the tray, for playing with the display off.
SIGHT_Z = 0.2230
for side in SIDES:
    parts.append(kit.box("RearNotch", (SX + side * 0.0065 - 0.0035, back + 0.0060, under(back) + 0.0120), (SX + side * 0.0065 + 0.0035, back + 0.0110, SIGHT_Z), "slide", bevel=0.0008))
parts.append(kit.box("RearNotchBase", (SX - 0.0100, back + 0.0040, under(back) + 0.0120), (SX + 0.0100, back + 0.0130, SIGHT_Z - 0.0080), "slide", bevel=0.0008))
parts.append(kit.box("FrontPost", (SX - 0.0014, front - 0.0480, under(front) + 0.0080), (SX + 0.0014, front - 0.0440, SIGHT_Z), "white", bevel=0.0003))
parts[0].name = "Tube"
gripstock = kit.join("Gripstock", *parts)

# ---------------------------------------------------------------- moving parts
# Battery / coolant unit: flange, neck with ribs, wide knurled base.
bcu_y = T(205)[1]
top = V(205, 190)[2]
profile = [(0.0, 0.0), (0.0290, 0.0), (0.0290, -0.008), (0.0370, -0.012), (0.0370, -0.058), (0.0350, -0.062), (0.0230, -0.062), (0.0215, -0.070), (0.0, -0.070)]
bcu = kit.lathe("BCU", profile, "polymer", segments=40)
bcu.data.transform(kit.Matrix.Translation((0, bcu_y, top)))
bcu_parts = [kit.torus("BcuRing", (0, bcu_y, top - z), (0, 0, 1), 0.0370, 0.0013, "slide", segments=40, ring=6) for z in (0.0160, 0.0540)]


def bcu_label(name, middle, z0, z1, half, color, lift):
    def point(u, v):
        a = math.radians(middle) + (u - 0.5) * 2 * half
        return (math.cos(a) * (0.0370 + lift), bcu_y + math.sin(a) * (0.0370 + lift), top - z0 - (z1 - z0) * v)
    return kit.sheet(name, 8, 1, point, color)


for middle in (0, 180):
    bcu_parts.append(bcu_label("BcuLabel", middle, 0.0220, 0.0480, 0.52, "warning", 0.0003))
    bcu_parts += [bcu_label("BcuPrint", middle, z, z + 0.0016, 0.40, "polymer", 0.0006) for z in (0.0265, 0.0315, 0.0365, 0.0415)]
bcu = kit.join("BCU", bcu, *bcu_parts)
kit.set_origin(bcu, (0, bcu_y, top))

blade = [(238, 164), (250, 164)] + curve((246, 172), (248, 178), (243, 185), 4) + [(239, 185)] + curve((242, 178), (241, 172), (238, 168), 3)
trigger = slab("Trigger", blade, 0.0042, "steel", bevel=0.0008)
kit.set_origin(trigger, V(246, 165))
uncage = kit.box("Uncage", (0.0150, T(252)[1], V(252, 163)[2]), (0.0200, T(238)[1], V(238, 157)[2]), "steel", bevel=0.0010)
kit.set_origin(uncage, V(245, 160, 0.0150))

for part in (gripstock, bcu, trigger, uncage, magazine):
    kit.parent(part, root)
kit.empty("Muzzle", T(28), root)
kit.empty("MagWell", T(28), root)
kit.empty("Support", V(118, 184), root)
kit.empty("SightEye", (SCREEN[0], SCREEN[1] - 0.0560, SCREEN[2]), root)

kit.finish("vr_gun_stinger", out_dir, previews=[
    ("left", dict(target=(0, -0.31, 0.02), distance=2.2, azimuth=180, elevation=4)),
    ("right", dict(target=(0, -0.31, 0.02), distance=2.2, azimuth=-20, elevation=14)),
    ("front", dict(target=(0, 0.08, 0.02), distance=0.95, azimuth=140, elevation=14)),
    ("mouth", dict(target=T(40), distance=0.45, azimuth=115, elevation=14)),
    ("aim", dict(target=SCREEN, distance=0.50, azimuth=-90, elevation=4)),
])
