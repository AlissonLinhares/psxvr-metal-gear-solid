"""Nikita: shoulder-fired, remotely steered missile launcher. Original design for this project
(not copied from any game or product): a breech-loaded launch tube with flat bands and latched
straps, a guidance unit with cooling fins under the front, a fold-out monitor facing the shooter
on the left, a thumb joystick on the right of the guidance unit, above the front grip, a radio
mast, a carry handle, a rear blast cone. Aimed through the monitor only: it has no sight.
Finish and level of detail are the Stinger's (stinger.py): dark olive tube and housings, flat
graphite cover plates with screws, black front cap with orange squares.

Sizes are those of real light shoulder-fired launchers (tube ~0.9 m, missile ~0.1 m across).
The missile is loaded by hand into the rear of the tube (the "Magazine" part, one round).

Run: blender -b --factory-startup --python nikita.py -- <output dir> [--preview]
Parts: Launcher, Trigger, Joystick, Breech (opens), Monitor (folds), Magazine (missile).
Markers: Muzzle, MagWell (rear, where the missile goes in), Support, Screen, SightEye (eye in
front of the monitor).
The monitor's screen is drawn by vr_lens.gd, entry "nikita": its place and size are repeated there.
"""
import math
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import vr_model_kit as kit  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

out_dir = kit.out_dir_from_args(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "build"))
kit.reset()
root = kit.empty("NIKITA", size=0.1)
TZ, TR = 0.085, 0.058           # tube axis height and outer radius
FRONT, REAR = 0.480, -0.420
SIDES = (-1, 1)


def slab(name, points, half, color="polymer", bevel=0.0015, x=0.0, holes=(), resolution=1):
    """prism() ((y, z) outline in metres) whose finished outline is exactly `points`."""
    return kit.prism(name, kit.inset(points, bevel), half, color, bevel=bevel, x=x, resolution=resolution,
                     holes=[kit.inset(hole, -bevel) for hole in holes])


def ring(name, y0, y1, radius, color="launcher", cap=None, segments=48):
    return kit.cylinder(name, (0, y0, TZ), (0, y1, TZ), radius, color, segments=segments, cap_radius=cap)


def lathe_y(name, profile, y, color, segments=48, hollow=False):
    """Lathe whose axis runs along the tube, profile heights going forward from y. `hollow`: a ring
    around the bore, without the end discs kit.lathe() closes a solid with."""
    obj = kit.lathe(name, profile, color, segments=segments)
    if hollow:
        mesh = kit.bmesh.new()
        mesh.from_mesh(obj.data)
        kit.bmesh.ops.delete(mesh, geom=[face for face in mesh.faces if len(face.verts) > 4], context="FACES_ONLY")
        mesh.to_mesh(obj.data)
        mesh.free()
    obj.data.transform(kit.Matrix.Translation((0, y, TZ)) @ kit.Matrix.Rotation(math.radians(-90), 4, 'X'))
    return obj


def bolt(name, x, y, z, side, radius=0.0028):
    """Screw head on a side face (x = the face)."""
    return [kit.cylinder(name, (x - side * 0.001, y, z), (x + side * 0.0014, y, z), radius, "steel", segments=12)]


def around(angle, radius, y):
    """Point on a cylinder around the tube axis (degrees, 0 = the gun's right, 90 = up)."""
    a = math.radians(angle)
    return (math.cos(a) * radius, y, TZ + math.sin(a) * radius)


def patch(name, y0, y1, middle, width, color, radius, thickness=0.0):
    """Painted patch, or thin plate, lying on a cylinder around the tube axis; `width` metres.
    Runs from y1 back to y0, so that its face looks outwards (the game hides back faces)."""
    half = math.degrees(width / radius / 2)
    steps = max(2, round(half / 4))
    return kit.sheet(name, steps, 1, lambda u, v: around(middle - half + 2 * half * u, radius, y1 + (y0 - y1) * v), color, thickness)


curve = kit.curve
parts = []

# ---------------------------------------------------------------- launch tube (open both ends)
BORE = TR - 0.006
tube = kit.cylinder("Tube", (0, REAR + 0.06, TZ), (0, FRONT - 0.04, TZ), TR, "launcher", segments=48)
kit.cut(tube, kit.cylinder("Bore", (0, REAR, TZ), (0, FRONT + 0.01, TZ), BORE, "bore", segments=48))
kit._smooth(tube)
parts.append(tube)


def band(name, y0, y1, lift, color="launcher", edge=0.0008):
    """Flat band around the tube with small bevelled edges."""
    return lathe_y(name, [(TR - 0.001, 0.0), (TR + lift - edge, 0.0), (TR + lift, edge), (TR + lift, y1 - y0 - edge), (TR + lift - edge, y1 - y0), (TR - 0.001, y1 - y0)], y0, color, hollow=True)


# Front: neck ring, taper and the wide smooth cap with its bright rim.
CAP = TR + 0.0120
parts.append(lathe_y("FrontCap", [(TR - 0.001, 0.0), (TR + 0.0030, 0.0), (CAP, 0.0120), (CAP, 0.0690), (CAP - 0.0015, 0.0705), (BORE, 0.0705), (BORE, 0.0)], FRONT - 0.0725, "polymer", hollow=True))
parts.append(lathe_y("CapRim", [(BORE, 0.0), (CAP + 0.0010, 0.0), (CAP + 0.0014, 0.0006), (CAP + 0.0014, 0.0024), (CAP + 0.0006, 0.0030), (BORE + 0.0006, 0.0030), (BORE, 0.0022)], FRONT - 0.0030, "steel", hollow=True))
parts.append(band("CapLip", FRONT - 0.0560, FRONT - 0.0510, CAP - TR + 0.0010, "slide"))
parts += [patch("Square", FRONT - 0.0400, FRONT - 0.0120, angle, 0.0280, "marking", CAP + 0.0004) for angle in (25, 155, 270)]
parts += [patch("Stencil", FRONT - y - 0.0018, FRONT - y, 90, width, "engrave", CAP + 0.0004) for y, width in ((0.0130, 0.034), (0.0195, 0.025), (0.0260, 0.030))]
parts.append(band("NeckRing", 0.3900, 0.3960, 0.0034, "polymer"))
# Forward sleeve between two low lips, then few bands along the plain tube.
parts += [band("Sleeve", 0.2750, 0.3760, 0.0026), band("SleeveLipA", 0.3700, 0.3790, 0.0044), band("SleeveLipB", 0.2720, 0.2810, 0.0044)]
for y in (0.1400, -0.2160):
    parts += [band("Band", y, y + 0.0130, 0.0018), band("BandEdge", y + 0.0045, y + 0.0085, 0.0028, "slide")]
parts.append(band("BandDark", -0.3480, -0.3260, 0.0016, "slide"))
# Two flat straps hold the guidance unit and the grip to the tube, latched on the right.
STRAP = 0.0052
for y0, y1 in ((0.2260, 0.2500), (-0.1200, -0.0980)):
    parts.append(band("Strap", y0, y1, STRAP, "slide"))
    x = TR + 0.0030
    parts.append(kit.box("Latch", (x, y0 + 0.0020, TZ - 0.0130), (x + 0.0085, y1 - 0.0020, TZ + 0.0110), "steel", bevel=0.0015))
    parts.append(kit.cylinder("LatchPin", (x + 0.0060, y0 - 0.0020, TZ - 0.0080), (x + 0.0060, y1 + 0.0020, TZ - 0.0080), 0.0028, "slide", segments=12))
    parts.append(kit.box("LatchTongue", (x + 0.0070, y0 + 0.0070, TZ - 0.0200), (x + 0.0100, y1 - 0.0070, TZ - 0.0020), "slide", bevel=0.0010))
# Curved cover plate on the right rear of the tube: raised step, screws and data plate.
parts.append(patch("CoverPlate", -0.0800, 0.0600, 8, 0.0480, "graphite", TR + 0.0002, 0.0014))
parts.append(patch("CoverStep", -0.0600, 0.0000, 8, 0.0300, "launcher", TR + 0.0010, 0.0016))
for y in (-0.0740, 0.0540):
    for angle in (-11, 27):
        parts.append(kit.cylinder("CoverScrew", around(angle, TR, y), around(angle, TR + 0.0030, y), 0.0027, "steel", segments=12))
LIFT = TR + 0.0023


def data_plate(y, angle, color="engrave", ink="polymer", length=0.032, width=0.020, lift=LIFT):
    """Small printed plate: a painted patch with four lines on it."""
    made = [patch("Label", y, y + length, angle, width, color, lift)]
    step = math.degrees(width / 5 / lift)
    return made + [patch("LabelLine", y + 0.0030, y + length - (0.0030 if k != 3 else 0.0110), angle + (1.5 - k) * step, 0.0012, ink, lift + 0.0003) for k in range(4)]


parts += data_plate(0.0130, 8)
# Left rear: warning plate and stencil lines beside it.
parts += data_plate(-0.2000, 168, "warning", length=0.038, width=0.026, lift=TR + 0.0004)
parts += [patch("Stencil", -0.2960 + k * 0.0100, -0.2960 + k * 0.0100 + 0.0020, 168, width, "engrave", TR + 0.0004) for k, width in enumerate((0.030, 0.022, 0.026))]
# Monitor cable: down the left side of the tube into the guidance unit.
cable = [around(angle, TR + 0.0042, y) for angle, y in ((163, -0.0300), (166, -0.0100), (174, 0.0100), (186, 0.0300), (199, 0.0520), (209, 0.0720), (217, 0.0860), (221, 0.0920))]
parts.append(kit.tube("MonitorCable", cable, 0.0034, "rubber"))
for angle, y in ((180, 0.0200), (204, 0.0620)):
    x, _, z = around(angle, TR + 0.0030, y)
    parts.append(kit.box("CableClip", (x - 0.0060, y - 0.0040, z - 0.0070), (x + 0.0050, y + 0.0040, z + 0.0070), "slide", bevel=0.0014))
parts.append(kit.cylinder("CableBoot", around(215, TR + 0.0042, 0.0850), around(224, TR + 0.0042, 0.0950), 0.0056, "polymer", segments=16))
parts.append(kit.box("CableSocket", (-0.0500, 0.0850, 0.0360), (-0.0360, 0.1060, 0.0470), "slide", bevel=0.0018))

# ---------------------------------------------------------------- guidance unit under the front
# Box-shaped housing: straight sides, flat plates, square corners.
G0, G1 = TZ - TR - 0.055, TZ - TR + 0.016
body = [(0.056, G1), (0.056, G0 + 0.016), (0.068, G0), (0.226, G0), (0.246, G0 + 0.022), (0.246, G1)]
parts.append(slab("GuidanceBox", body, 0.0360, "launcher", bevel=0.0024))
parts.append(slab("Saddle", [(-0.126, G1 + 0.006), (-0.126, G1 - 0.008), (0.252, G1 - 0.008), (0.252, G1 + 0.006)], 0.0400, "launcher", bevel=0.0020))
FACE = 0.0360
for side in SIDES:
    face = side * FACE
    panel = [(0.140, G0 + 0.006), (0.140, G0 + 0.050), (0.240, G0 + 0.050), (0.240, G0 + 0.026), (0.222, G0 + 0.006)]
    parts.append(slab("CoverPlate", panel, 0.0018, "graphite", bevel=0.0009, x=face))
    for y, z in ((0.146, G0 + 0.011), (0.146, G0 + 0.045), (0.234, G0 + 0.045), (0.218, G0 + 0.011)):
        parts += bolt("PanelBolt", face + side * 0.0016, y, z, side, 0.0025)
    parts.append(slab("FinPlate", [(0.064, G0 + 0.012), (0.070, G0 + 0.006), (0.134, G0 + 0.006), (0.134, G0 + 0.050), (0.064, G0 + 0.050)], 0.0010, "polymer", bevel=0.0006, x=face))
    for k in range(7):      # cooling fins
        y = 0.0705 + k * 0.0085
        parts.append(slab("Fin", [(y, G0 + 0.012), (y + 0.0042, G0 + 0.012), (y + 0.0042, G0 + 0.041), (y, G0 + 0.041)], 0.0034, "slide", bevel=0.0007, x=face))
# Joystick base plate (right, under the thumb); socket, lamps and data plate on the left.
parts.append(slab("StickPlate", [(0.164, G0 + 0.010), (0.164, G0 + 0.046), (0.202, G0 + 0.046), (0.202, G0 + 0.010)], 0.0026, "launcher", bevel=0.0010, x=FACE))
parts.append(kit.cylinder("PlugRing", (-FACE - 0.0010, 0.180, G0 + 0.024), (-FACE - 0.0052, 0.180, G0 + 0.024), 0.0112, "slide", segments=24))
parts.append(kit.cylinder("Plug", (-FACE - 0.0050, 0.180, G0 + 0.024), (-FACE - 0.0110, 0.180, G0 + 0.024), 0.0090, "steel", segments=24))
parts.append(kit.cylinder("PlugCore", (-FACE - 0.0110, 0.180, G0 + 0.024), (-FACE - 0.0114, 0.180, G0 + 0.024), 0.0060, "bore", segments=18))
for k, color in enumerate(("green", "warning", "red")):
    parts.append(kit.cylinder("StatusLamp", (-FACE - 0.0008, 0.106 + k * 0.0090, G0 + 0.0455), (-FACE - 0.0024, 0.106 + k * 0.0090, G0 + 0.0455), 0.0023, color, segments=12))
parts.append(slab("Label", [(0.200, G0 + 0.026), (0.200, G0 + 0.040), (0.226, G0 + 0.040), (0.226, G0 + 0.026)], 0.0022, "engrave", bevel=0.0002, x=-FACE))
for k in range(3):
    z = G0 + 0.0290 + k * 0.0036
    parts.append(slab("LabelLine", [(0.203, z), (0.203, z + 0.0014), (0.223, z + 0.0014), (0.223, z)], 0.0024, "polymer", bevel=0.0001, x=-FACE))
# Front face: camera window in a square frame, with two spring latches under the strap.
parts.append(slab("FrontPlate", [(0.2440, G0 + 0.026), (0.2440, G0 + 0.062), (0.2500, G0 + 0.060), (0.2500, G0 + 0.028)], 0.0300, "polymer", bevel=0.0012))
parts.append(kit.cylinder("CameraRim", (0, 0.2490, G0 + 0.044), (0, 0.2555, G0 + 0.044), 0.0130, "slide", segments=32))
parts.append(kit.cylinder("CameraLens", (0, 0.2553, G0 + 0.044), (0, 0.2561, G0 + 0.044), 0.0100, "window", segments=28))
for x in (-0.0225, 0.0225):
    parts.append(kit.box("FrontLatch", (x - 0.0050, 0.2490, G0 + 0.032), (x + 0.0050, 0.2530, G0 + 0.056), "slide", bevel=0.0012))
    parts.append(kit.box("FrontTongue", (x - 0.0028, 0.2520, G0 + 0.029), (x + 0.0028, 0.2548, G0 + 0.041), "steel", bevel=0.0008))

# ---------------------------------------------------------------- pistol grip, guard, front grip
grip = [(-0.048, -0.030), (-0.050, -0.066)] + curve((-0.057, -0.074), (-0.052, -0.084), (-0.061, -0.092), 3) + curve((-0.067, -0.100), (-0.063, -0.110), (-0.073, -0.118), 3)
grip += [(-0.084, -0.139), (-0.118, -0.138), (-0.126, -0.126), (-0.104, -0.080), (-0.086, -0.046), (-0.084, -0.030)]
parts.append(slab("Grip", grip, 0.0152, bevel=0.0045, resolution=3))
for side in SIDES:
    parts.append(slab("GripPanel", [(-0.060, -0.058), (-0.082, -0.056), (-0.115, -0.122), (-0.090, -0.128), (-0.072, -0.100)], 0.0012, "rubber", bevel=0.0008, x=side * 0.0152))
    for k in range(6):
        y, z = -0.066 - k * 0.0052, -0.064 - k * 0.0105
        parts.append(slab("GripRib", [(y, z), (y - 0.018, z + 0.001), (y - 0.0195, z - 0.0025), (y - 0.0015, z - 0.0035)], 0.0008, "rubber", bevel=0.0004, x=side * 0.0164))
parts.append(slab("GripMount", [(-0.122, 0.036), (-0.122, -0.020), (-0.108, -0.038), (0.030, -0.038), (0.048, -0.018), (0.048, 0.036)], 0.0215, "launcher", bevel=0.0024))
for side in SIDES:
    face = side * 0.0215
    parts.append(slab("MountPlate", [(-0.114, 0.026), (-0.114, -0.017), (-0.104, -0.030), (0.026, -0.030), (0.040, -0.014), (0.040, 0.026)], 0.0016, "graphite", bevel=0.0009, x=face))
    parts.append(slab("MountStep", [(-0.094, 0.019), (-0.094, -0.014), (-0.062, -0.014), (-0.062, 0.019)], 0.0030, "launcher", bevel=0.0010, x=face))
    for y, z in ((-0.108, 0.020), (-0.101, -0.022), (0.022, -0.023), (0.034, 0.020)):
        parts += bolt("MountBolt", face + side * 0.0014, y, z, side, 0.0027)
    parts += bolt("GripScrew", side * 0.0150, -0.098, -0.131, side, 0.0030)
parts.append(slab("Label", [(-0.010, 0.004), (-0.010, 0.017), (0.018, 0.017), (0.018, 0.004)], 0.0020, "engrave", bevel=0.0002, x=0.0215))
for k in range(3):
    z = 0.0066 + k * 0.0034
    parts.append(slab("LabelLine", [(-0.007, z), (-0.007, z + 0.0013), (0.015, z + 0.0013), (0.015, z)], 0.0022, "polymer", bevel=0.0001, x=0.0215))
parts.append(kit.cylinder("SafetyDial", (-0.0222, -0.040, -0.006), (-0.0268, -0.040, -0.006), 0.0085, "slide", segments=24))
parts.append(kit.box("SafetyLever", (-0.0290, -0.054, -0.0085), (-0.0260, -0.036, -0.0035), "steel", bevel=0.0008))
parts.append(kit.box("SafetyMark", (-0.0234, -0.028, 0.004), (-0.0229, -0.022, 0.008), "red"))
parts.append(kit.tube("Guard", [(0, 0.006, -0.036), (0, 0.011, -0.052), (0, 0.006, -0.068), (0, -0.006, -0.075), (0, -0.034, -0.077), (0, -0.056, -0.073)], 0.0038, "polymer"))
front_grip = [(0.171, G0 + 0.004), (0.216, G0 + 0.004)] + curve((0.214, -0.044), (0.218, -0.056), (0.212, -0.066), 3) + [(0.212, -0.084), (0.206, -0.093), (0.182, -0.094), (0.176, -0.086), (0.174, -0.050)]
parts.append(slab("FrontGrip", front_grip, 0.0158, bevel=0.0055, resolution=3))
for k in range(4):
    z = -0.046 - k * 0.011
    parts.append(kit.box("FrontGripRib", (-0.0163, 0.180, z - 0.0030), (0.0163, 0.205, z), "rubber", bevel=0.0008))

# ---------------------------------------------------------------- shoulder pad, handle, mast
pad = [(-0.344, TZ - TR + 0.006), (-0.344, TZ - TR - 0.020)] + curve((-0.336, TZ - TR - 0.034), (-0.262, TZ - TR - 0.018), (-0.196, TZ - TR - 0.034), 6) + [(-0.186, TZ - TR - 0.020), (-0.186, TZ - TR + 0.006)]
parts.append(slab("ShoulderPad", pad, 0.0300, "rubber", bevel=0.0060, resolution=3))
parts.append(slab("PadPlate", [(-0.338, TZ - TR + 0.012), (-0.338, TZ - TR - 0.004), (-0.192, TZ - TR - 0.004), (-0.192, TZ - TR + 0.012)], 0.0340, "launcher", bevel=0.0020))
for side in SIDES:
    for y in (-0.322, -0.265, -0.208):
        parts += bolt("PadBolt", side * 0.0340, y, TZ - TR + 0.004, side, 0.0028)
# Carry handle on its own base plate, one bolt on each side of both feet.
TOP = TZ + TR
parts.append(kit.box("HandleBase", (-0.0130, 0.0820, TOP - 0.004), (0.0130, 0.2220, TOP + 0.0040), "slide", bevel=0.0015))
parts.append(kit.strap("CarryHandle", [(0.0, 0.0950, TOP + 0.002), (0.0, 0.1040, TOP + 0.036), (0.0, 0.1130, TOP + 0.045), (0.0, 0.1910, TOP + 0.045), (0.0, 0.2000, TOP + 0.036), (0.0, 0.2090, TOP + 0.002)], 0.016, 0.0075, "polymer", across=(1, 0, 0)))
parts.append(kit.box("HandleGrip", (-0.0110, 0.1160, TOP + 0.0375), (0.0110, 0.1880, TOP + 0.0525), "rubber", bevel=0.0040))
for k in range(6):
    y = 0.1240 + k * 0.0104
    parts.append(kit.box("HandleRib", (-0.0116, y, TOP + 0.0410), (0.0116, y + 0.0040, TOP + 0.0531), "rubber", bevel=0.0008))
for y in (0.0950, 0.2090):
    parts.append(kit.box("HandleFoot", (-0.0110, y - 0.0085, TOP + 0.002), (0.0110, y + 0.0085, TOP + 0.0110), "slide", bevel=0.0018))
    parts.append(kit.cylinder("HandleBolt", (-0.0126, y, TOP + 0.0068), (0.0126, y, TOP + 0.0068), 0.0030, "steel", segments=12))
mx, mz = TR * 0.62, TZ + TR * 0.72
parts.append(kit.box("MastFoot", (mx - 0.0100, 0.2580, mz - 0.006), (mx + 0.0100, 0.2820, mz + 0.0080), "slide", bevel=0.0020))
parts.append(kit.cylinder("MastBase", (mx, 0.270, mz), (mx, 0.270, mz + 0.026), 0.0078, "polymer", segments=20))
parts.append(kit.cylinder("MastNut", (mx, 0.270, mz + 0.022), (mx, 0.270, mz + 0.032), 0.0062, "steel", segments=6))
parts.append(kit.cylinder("MastSpring", (mx, 0.270, mz + 0.030), (mx, 0.270, mz + 0.060), 0.0036, "slide", segments=12))
parts += [kit.torus("MastCoil", (mx, 0.270, mz + 0.033 + k * 0.0045), (0, 0, 1), 0.0038, 0.0009, "steel", segments=12, ring=4) for k in range(6)]
parts.append(kit.cylinder("Mast", (mx, 0.270, mz + 0.058), (mx, 0.258, mz + 0.185), 0.0018, "slide", segments=8))
parts.append(kit.sphere("MastTip", (mx, 0.258, mz + 0.186), 0.0035, "rubber", segments=12, rings=6))
launcher = kit.join("Launcher", *parts)

# ---------------------------------------------------------------- moving parts
# Monitor on a folding arm (left): the screen faces the shooter.
MX0, MX1, MY, MZ0, MZ1 = -TR - 0.130, -TR - 0.026, -0.052, TZ + 0.022, TZ + 0.104
mon_parts = [kit.box("MonitorBody", (MX0, MY, MZ0), (MX1, MY + 0.030, MZ1), "polymer", bevel=0.005),
             kit.box("MonitorBack", (MX0 + 0.012, MY + 0.028, MZ0 + 0.010), (MX1 - 0.012, MY + 0.040, MZ1 - 0.010), "launcher", bevel=0.003),
             kit.box("Bezel", (MX0 + 0.006, MY - 0.0015, MZ0 + 0.014), (MX1 - 0.006, MY + 0.002, MZ1 - 0.006), "slide", bevel=0.001),
             kit.box("Screen", (MX0 + 0.011, MY - 0.0022, MZ0 + 0.019), (MX1 - 0.011, MY - 0.0012, MZ1 - 0.011), "screen")]
mon_parts += [kit.box("Hood", (MX0 - 0.0008, MY - 0.034, MZ1 - 0.004), (MX1 + 0.0008, MY + 0.008, MZ1 + 0.0010), "rubber", bevel=0.0010),
              kit.box("HoodL", (MX0 - 0.0008, MY - 0.028, MZ0 + 0.016), (MX0 + 0.004, MY + 0.008, MZ1 - 0.001), "rubber", bevel=0.0010),
              kit.box("HoodR", (MX1 - 0.004, MY - 0.028, MZ0 + 0.016), (MX1 + 0.0008, MY + 0.008, MZ1 - 0.001), "rubber", bevel=0.0010)]
for k in range(5):
    x = MX0 + 0.018 + k * 0.017
    mon_parts.append(kit.cylinder("Button", (x, MY, MZ0 + 0.008), (x, MY - 0.003, MZ0 + 0.008), 0.0040, "red" if k == 4 else "rubber", segments=16))
for k in range(5):
    z = MZ0 + 0.034 + k * 0.0075
    mon_parts.append(kit.box("BackVent", (MX0 + 0.022, MY + 0.0385, z), (MX1 - 0.022, MY + 0.0408, z + 0.0034), "bore"))
mon_parts.append(kit.box("BackLabel", (MX0 + 0.022, MY + 0.0395, MZ0 + 0.0170), (MX0 + 0.050, MY + 0.0404, MZ0 + 0.0280), "engrave"))
mon_parts += [kit.box("BackLabelLine", (MX0 + 0.025, MY + 0.0400, MZ0 + z), (MX0 + 0.047, MY + 0.0407, MZ0 + z + 0.0011), "polymer") for z in (0.0192, 0.0220, 0.0248)]
for x in (MX0 + 0.0065, MX1 - 0.0065):     # corner screws of the housing
    for z in (MZ0 + 0.0065, MZ1 - 0.0065):
        mon_parts.append(kit.cylinder("BackScrew", (x, MY + 0.0290, z), (x, MY + 0.0311, z), 0.0022, "steel", segments=12))
for k in range(3):                         # keys on the outer side
    z = MZ0 + 0.030 + k * 0.012
    mon_parts.append(kit.box("SideKey", (MX0 - 0.0016, MY + 0.0100, z), (MX0 + 0.0010, MY + 0.0200, z + 0.0070), "slide", bevel=0.0006))
hy = MY + 0.018
# The monitor is 25% larger than first drawn (user's request): its body grows out from the arm.
MON_SCALE = 1.25
MON_PIVOT = Vector((MX1, hy, TZ + 0.055))
_grow = Matrix.Translation(MON_PIVOT) @ Matrix.Scale(MON_SCALE, 4) @ Matrix.Translation(-MON_PIVOT)
for part in mon_parts:
    part.data.transform(part.matrix_world.inverted() @ _grow @ part.matrix_world)


def mon_point(point):
    return tuple(_grow @ Vector(point))


mon_parts += [kit.box("MonitorArm", (MX1 - 0.004, hy - 0.008, TZ + 0.048), (-TR + 0.002, hy + 0.008, TZ + 0.062), "steel", bevel=0.002),
              kit.cylinder("MonitorHinge", (-TR - 0.010, hy, TZ + 0.036), (-TR - 0.010, hy, TZ + 0.074), 0.0085, "slide", segments=24),
              kit.cylinder("HingeCap", (-TR - 0.010, hy, TZ + 0.072), (-TR - 0.010, hy, TZ + 0.079), 0.0062, "steel", segments=6),
              kit.box("HingeFoot", (-TR - 0.006, hy - 0.016, TZ + 0.026), (-TR + 0.030, hy + 0.016, TZ + 0.046), "slide", bevel=0.003),
              kit.cylinder("FootBolt", (-TR + 0.004, hy - 0.0180, TZ + 0.035), (-TR + 0.004, hy + 0.0180, TZ + 0.035), 0.0036, "steel", segments=12)]
monitor = kit.join("Monitor", *mon_parts)
kit.set_origin(monitor, (-TR - 0.010, hy, TZ + 0.057))

# Breech: rear blast cone that swings on its hinge.
breech = lathe_y("Breech", [(TR - 0.006, 0.0), (TR + 0.006, 0.0), (TR + 0.007, -0.010), (TR + 0.0095, -0.018), (TR + 0.0140, -0.027), (TR + 0.0205, -0.038), (TR + 0.0270, -0.049), (TR + 0.0290, -0.053), (TR + 0.0290, -0.060), (TR + 0.025, -0.063), (TR + 0.018, -0.050), (TR - 0.002, -0.008), (TR - 0.006, 0.0)], REAR + 0.060, "polymer", hollow=True)
breech_parts = [lathe_y("BreechRim", [(TR + 0.0225, 0.0), (TR + 0.0290, 0.0), (TR + 0.0302, 0.0008), (TR + 0.0302, 0.0040), (TR + 0.0290, 0.0048), (TR + 0.0225, 0.0048)], REAR - 0.0040, "steel", hollow=True),
                lathe_y("BreechCollar", [(TR + 0.004, 0.0), (TR + 0.0085, 0.0), (TR + 0.0085, 0.0070), (TR + 0.004, 0.0070)], REAR + 0.0510, "slide", hollow=True)]
breech_parts += [kit.cylinder("BreechHinge", (TR + 0.014, REAR + 0.050, TZ - 0.024), (TR + 0.014, REAR + 0.050, TZ + 0.024), 0.0070, "steel", segments=20),
                 kit.cylinder("HingePin", (TR + 0.014, REAR + 0.050, TZ - 0.028), (TR + 0.014, REAR + 0.050, TZ + 0.028), 0.0036, "slide", segments=14),
                 kit.box("BreechLatch", (-TR - 0.018, REAR + 0.026, TZ - 0.011), (-TR - 0.004, REAR + 0.060, TZ + 0.011), "steel", bevel=0.0025),
                 kit.box("LatchGrip", (-TR - 0.024, REAR + 0.022, TZ - 0.007), (-TR - 0.015, REAR + 0.036, TZ + 0.007), "red", bevel=0.0020)]
breech = kit.join("Breech", breech, *breech_parts)
kit.set_origin(breech, (TR + 0.014, REAR + 0.050, TZ))

blade = [(-0.014, -0.032), (-0.003, -0.032)] + curve((-0.007, -0.042), (-0.009, -0.052), (-0.005, -0.060), 4) + [(-0.011, -0.063)] + curve((-0.016, -0.055), (-0.014, -0.044), (-0.014, -0.038), 4)
trigger = slab("Trigger", blade, 0.0036, "steel", bevel=0.0007)
kit.set_origin(trigger, (0, -0.010, -0.034))

# On the right access panel, where the thumb of the front hand rests.
joy_x, joy_y, joy_z = 0.0394, 0.183, G0 + 0.028     # FACE + the base plate
parts_joy = kit.cylinder("StickBase", (joy_x - 0.001, joy_y, joy_z), (joy_x + 0.003, joy_y, joy_z), 0.0125, "slide", segments=28)
joystick = kit.join("Joystick", kit.cylinder("Stick", (joy_x, joy_y, joy_z), (joy_x + 0.018, joy_y, joy_z), 0.0036, "steel", segments=16),
                    kit.sphere("StickBoot", (joy_x + 0.002, joy_y, joy_z), 0.0095, "rubber", scale=(0.6, 1, 1)),
                    kit.cylinder("StickCap", (joy_x + 0.0165, joy_y, joy_z), (joy_x + 0.0215, joy_y, joy_z), 0.0082, "rubber", segments=24, cap_radius=0.0072))
kit.set_origin(joystick, (joy_x, joy_y, joy_z))
launcher = kit.join("Launcher", launcher, parts_joy)

# Missile: 0.7 m long, 0.098 m across, ogive nose with a camera eye, fins and nozzle.
MR = TR - 0.009
missile = [ring("MissileBody", REAR + 0.090, REAR + 0.600, MR),
           lathe_y("MissileNose", [(MR, 0.0), (MR * 0.97, 0.022), (MR * 0.88, 0.046), (MR * 0.72, 0.070), (MR * 0.48, 0.092), (MR * 0.26, 0.104), (0.0, 0.106)], REAR + 0.600, "slide"),
           ring("MissileTail", REAR + 0.030, REAR + 0.090, MR * 0.80, "steel", cap=MR),
           lathe_y("Nozzle", [(MR * 0.40, 0.030), (MR * 0.62, 0.0), (MR * 0.66, 0.0), (MR * 0.66, 0.030)], REAR + 0.018, "slide"),
           ring("NozzleDark", REAR + 0.034, REAR + 0.0295, MR * 0.40, "bore"),
           ring("Seeker", REAR + 0.700, REAR + 0.709, 0.0110, "slide"), ring("SeekerEye", REAR + 0.7088, REAR + 0.7100, 0.0080, "lens")]
missile += [ring("JointRing", y, y + 0.004, MR + 0.0007, "steel") for y in (REAR + 0.200, REAR + 0.480, REAR + 0.596)]
missile += [ring("MissileBand", REAR + 0.400, REAR + 0.412, MR + 0.0006, "warning"), ring("MissileBandB", REAR + 0.420, REAR + 0.424, MR + 0.0006, "red")]
for k in range(4):          # fins folded flush along the tail, canards behind the nose
    a = math.pi / 2 * k + math.pi / 4
    c, s = math.cos(a), math.sin(a)
    missile.append(kit.cylinder("FoldedFin", (c * (MR - 0.001), REAR + 0.095, TZ + s * (MR - 0.001)), (c * (MR - 0.001), REAR + 0.180, TZ + s * (MR - 0.001)), 0.0026, "steel", segments=8))
    missile.append(kit.cylinder("Canard", (c * (MR - 0.001), REAR + 0.505, TZ + s * (MR - 0.001)), (c * (MR - 0.001), REAR + 0.560, TZ + s * (MR - 0.001)), 0.0022, "steel", segments=8))
magazine = kit.join("Magazine", *missile)
kit.set_origin(magazine, (0, REAR + 0.020, TZ))

for part in (launcher, monitor, breech, trigger, joystick, magazine):
    kit.parent(part, root)
kit.empty("Muzzle", (0, FRONT, TZ), root)
kit.empty("MagWell", (0, REAR + 0.020, TZ), root)
kit.empty("Support", (0, 0.192, -0.040), root)
screen_at = mon_point(((MX0 + MX1) / 2, MY - 0.0022, (MZ0 + MZ1) / 2))
kit.empty("Screen", screen_at, root)
kit.empty("SightEye", (screen_at[0], screen_at[1] - 0.12, screen_at[2]), root)

kit.finish("vr_gun_nikita", out_dir, previews=[
    ("left", dict(target=(0, 0.03, 0.05), distance=1.35, azimuth=165, elevation=12)),
    ("right", dict(target=(0, 0.03, 0.05), distance=1.35, azimuth=-30, elevation=14)),
    ("rear", dict(target=(-0.04, -0.05, 0.10), distance=0.95, azimuth=-112, elevation=16)),
    ("aim", dict(target=screen_at, distance=0.60, azimuth=-90, elevation=4)),
])
