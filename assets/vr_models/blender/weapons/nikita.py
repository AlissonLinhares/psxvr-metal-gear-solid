"""Nikita: shoulder-fired, remotely steered missile launcher. Original design for this project
(not copied from any game or product): a breech-loaded launch tube with ribbed reinforcement
bands, a guidance unit with cooling fins under the front, a fold-out monitor facing the shooter
on the left, a thumb joystick on the right of the guidance unit, above the front grip, a radio mast, a tube sight, a carry handle, a
rear blast cone.

Sizes are those of real light shoulder-fired launchers (tube ~0.9 m, missile ~0.1 m across).
The missile is loaded by hand into the rear of the tube (the "Magazine" part, one round).

Run: blender -b --factory-startup --python nikita.py -- <output dir> [--preview]
Parts: Launcher, Trigger, Joystick, Breech (opens), Monitor (folds), Magazine (missile).
Markers: Muzzle, MagWell (rear, where the missile goes in), Support, Screen, SightEye.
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


def slab(name, points, half, color="polymer", bevel=0.0015, x=0.0, holes=(), resolution=2):
    """prism() ((y, z) outline in metres) whose finished outline is exactly `points`."""
    return kit.prism(name, kit.inset(points, bevel), half, color, bevel=bevel, x=x, resolution=resolution,
                     holes=[kit.inset(hole, -bevel) for hole in holes])


def ring(name, y0, y1, radius, color="olive", cap=None, segments=48):
    return kit.cylinder(name, (0, y0, TZ), (0, y1, TZ), radius, color, segments=segments, cap_radius=cap)


def hoop(name, y, radius, minor, color="polymer"):
    return kit.torus(name, (0, y, TZ), (0, 1, 0), radius, minor, color, segments=48, ring=8)


def lathe_y(name, profile, y, color, segments=48):
    """Lathe whose axis runs along the tube, profile heights going forward from y."""
    obj = kit.lathe(name, profile, color, segments=segments)
    obj.data.transform(kit.Matrix.Translation((0, y, TZ)) @ kit.Matrix.Rotation(math.radians(-90), 4, 'X'))
    return obj


def bolt(name, x, y, z, side, radius=0.0032):
    """Screw head on a side face (x = the face)."""
    return [kit.cylinder(name, (x - side * 0.001, y, z), (x + side * 0.0016, y, z), radius, "steel", segments=18),
            kit.cylinder(name + "Hex", (x, y, z), (x + side * 0.0019, y, z), radius * 0.5, "bore", segments=6)]


curve = kit.curve
parts = []

# ---------------------------------------------------------------- launch tube (open both ends)
tube = kit.cylinder("Tube", (0, REAR + 0.06, TZ), (0, FRONT - 0.04, TZ), TR, "olive", segments=48)
kit.cut(tube, kit.cylinder("Bore", (0, REAR, TZ), (0, FRONT + 0.01, TZ), TR - 0.006, "bore", segments=48))
parts.append(tube)
parts.append(lathe_y("Muzzle", [(TR - 0.006, 0.0), (TR + 0.004, 0.0), (TR + 0.006, 0.006), (TR + 0.006, 0.012), (TR + 0.010, 0.018), (TR + 0.012, 0.040), (TR + 0.009, 0.044), (TR - 0.006, 0.044), (TR - 0.006, 0.0)], FRONT - 0.044, "polymer"))
for k in range(16):         # scallops around the muzzle ring
    a = 2 * math.pi * k / 16
    dx, dz = math.cos(a) * (TR + 0.0112), math.sin(a) * (TR + 0.0112)
    parts.append(kit.cylinder("MuzzleRib", (dx, FRONT - 0.026, TZ + dz), (dx, FRONT - 0.008, TZ + dz), 0.0024, "polymer", segments=6))
# Reinforcement bands: raised band with a thin groove line on each side.
for y in (-0.300, -0.150, 0.040, 0.250, 0.380):
    band = lathe_y("Rib", [(TR - 0.001, 0.0), (TR + 0.003, 0.001), (TR + 0.005, 0.004), (TR + 0.005, 0.014), (TR + 0.003, 0.017), (TR - 0.001, 0.018)], y, "polymer")
    parts.append(band)
    parts += [hoop("RibLine", y + 0.009, TR + 0.0048, 0.0009, "steel")]
    for side in SIDES:
        parts += bolt("RibBolt", side * (TR + 0.0046), y + 0.009, TZ, side, 0.0042)
parts += [ring("Yellow", 0.300, 0.306, TR + 0.0012, "warning"), ring("YellowB", 0.311, 0.317, TR + 0.0012, "warning")]
parts += [ring("Seam", y, y + 0.0015, TR + 0.0009, "slide") for y in (-0.225, 0.140, 0.345)]
# Raised side panels following the tube, each side different (hatch right, cable duct left).
for angle, y0, y1 in ((20, -0.130, 0.025), (-20, -0.130, 0.025), (20, -0.282, -0.165), (-20, -0.282, -0.165)):
    a = math.radians(angle)
    x, z = math.cos(a) * (TR + 0.0006), TZ + math.sin(a) * (TR + 0.0006)
    parts.append(kit.box("PanelRib", (x - 0.003, y0, z - 0.0025), (x + 0.0022, y1, z + 0.0025), "olive", bevel=0.0012))
duct = [(-TR + 0.004, 0.235, TZ - 0.032), (-TR - 0.001, 0.180, TZ - 0.024), (-TR - 0.003, 0.060, TZ - 0.020), (-TR - 0.003, -0.030, TZ - 0.016)]
parts.append(kit.tube("CableDuct", duct, 0.0050, "rubber"))
for y in (0.165, 0.090, 0.015):
    parts.append(kit.box("DuctClip", (-TR - 0.0095, y - 0.005, TZ - 0.030), (-TR + 0.006, y + 0.005, TZ - 0.012), "steel", bevel=0.0015))
# Top accessory rail.
parts.append(kit.box("RailBase", (-0.0090, -0.020, TZ + TR - 0.004), (0.0090, 0.230, TZ + TR + 0.005), "polymer", bevel=0.001))
for k in range(12):
    parts.append(kit.box("RailTooth", (-0.0110, -0.014 + k * 0.020, TZ + TR + 0.004), (0.0110, -0.004 + k * 0.020, TZ + TR + 0.0085), "polymer", bevel=0.001))

# ---------------------------------------------------------------- guidance unit under the front
G0, G1 = TZ - TR - 0.055, TZ - TR + 0.016
body = [(0.056, G1), (0.056, G0 + 0.016), (0.068, G0), (0.226, G0), (0.246, G0 + 0.022), (0.246, G1)]
parts.append(slab("GuidanceBox", body, 0.0380, bevel=0.0060, resolution=3))
parts.append(slab("GuidanceLip", [(0.052, G1 + 0.003), (0.052, G1 - 0.009), (0.250, G1 - 0.009), (0.250, G1 + 0.003)], 0.0410, "olive", bevel=0.0025))
for side in SIDES:
    face = side * 0.0380
    parts.append(slab("AccessPanel", [(0.142, G0 + 0.010), (0.142, G0 + 0.046), (0.212, G0 + 0.046), (0.224, G0 + 0.034), (0.224, G0 + 0.022), (0.212, G0 + 0.010)], 0.0012, "olive", bevel=0.0009, x=face))
    for y, z in ((0.148, G0 + 0.016), (0.148, G0 + 0.040), (0.207, G0 + 0.016), (0.207, G0 + 0.040)):
        parts += bolt("PanelBolt", face + side * 0.0010, y, z, side, 0.0026)
    for k in range(6):      # cooling fins
        y = 0.072 + k * 0.011
        parts.append(slab("Fin", [(y, G0 + 0.012), (y + 0.005, G0 + 0.012), (y + 0.005, G0 + 0.045), (y, G0 + 0.045)], 0.0018, "rubber", bevel=0.0006, x=face))
parts.append(kit.cylinder("Plug", (-0.038, 0.183, G0 + 0.028), (-0.050, 0.183, G0 + 0.028), 0.0090, "steel", segments=24))
parts.append(kit.cylinder("PlugRing", (-0.042, 0.183, G0 + 0.028), (-0.046, 0.183, G0 + 0.028), 0.0104, "slide", segments=24))
parts.append(kit.cylinder("PlugCore", (-0.0500, 0.183, G0 + 0.028), (-0.0506, 0.183, G0 + 0.028), 0.0060, "bore", segments=20))
for k, color in enumerate(("green", "warning", "red")):
    parts.append(kit.cylinder("StatusLamp", (-0.0388, 0.072 + k * 0.010, G0 + 0.052), (-0.0402, 0.072 + k * 0.010, G0 + 0.052), 0.0026, color, segments=14))
# Camera window in the unit's front face.
parts.append(kit.cylinder("CameraRim", (0, 0.244, G0 + 0.044), (0, 0.252, G0 + 0.044), 0.0130, "slide", segments=32))
parts.append(kit.cylinder("CameraLens", (0, 0.2518, G0 + 0.044), (0, 0.2526, G0 + 0.044), 0.0100, "glass", segments=28))

# ---------------------------------------------------------------- pistol grip, guard, front grip
grip = [(-0.048, -0.030), (-0.050, -0.066)] + curve((-0.057, -0.074), (-0.052, -0.084), (-0.061, -0.092), 3) + curve((-0.067, -0.100), (-0.063, -0.110), (-0.073, -0.118), 3)
grip += [(-0.084, -0.139), (-0.118, -0.138), (-0.126, -0.126), (-0.104, -0.080), (-0.086, -0.046), (-0.084, -0.030)]
parts.append(slab("Grip", grip, 0.0152, bevel=0.0045, resolution=3))
for side in SIDES:
    parts.append(slab("GripPanel", [(-0.060, -0.058), (-0.082, -0.056), (-0.115, -0.122), (-0.090, -0.128), (-0.072, -0.100)], 0.0012, "rubber", bevel=0.0008, x=side * 0.0152))
    for k in range(6):
        y, z = -0.066 - k * 0.0052, -0.064 - k * 0.0105
        parts.append(slab("GripRib", [(y, z), (y - 0.018, z + 0.001), (y - 0.0195, z - 0.0025), (y - 0.0015, z - 0.0035)], 0.0008, "rubber", bevel=0.0004, x=side * 0.0164))
parts.append(slab("GripMount", [(-0.122, 0.036), (-0.122, -0.020), (-0.108, -0.038), (0.030, -0.038), (0.048, -0.018), (0.048, 0.036)], 0.0215, bevel=0.0040, resolution=3))
for side in SIDES:
    parts.append(slab("MountPlate", [(-0.112, 0.022), (-0.112, -0.016), (-0.102, -0.029), (0.024, -0.029), (0.038, -0.014), (0.038, 0.022)], 0.0010, "olive", bevel=0.0008, x=side * 0.0215))
    for y, z in ((-0.104, 0.014), (-0.100, -0.020), (0.026, -0.018), (0.030, 0.014)):
        parts += bolt("MountBolt", side * 0.0223, y, z, side, 0.0030)
parts.append(kit.cylinder("SafetyDial", (-0.0222, -0.040, -0.006), (-0.0268, -0.040, -0.006), 0.0085, "steel", segments=24))
parts.append(kit.box("SafetyLever", (-0.0290, -0.054, -0.0085), (-0.0260, -0.036, -0.0035), "steel", bevel=0.0008))
parts.append(kit.box("SafetyMark", (-0.0230, -0.028, 0.004), (-0.0224, -0.022, 0.008), "red"))
parts.append(kit.tube("Guard", [(0, 0.006, -0.036), (0, 0.011, -0.052), (0, 0.006, -0.068), (0, -0.006, -0.075), (0, -0.034, -0.077), (0, -0.056, -0.073)], 0.0038, "polymer"))
front_grip = [(0.171, G0 + 0.004), (0.216, G0 + 0.004)] + curve((0.214, -0.044), (0.218, -0.056), (0.212, -0.066), 3) + [(0.212, -0.084), (0.206, -0.093), (0.182, -0.094), (0.176, -0.086), (0.174, -0.050)]
parts.append(slab("FrontGrip", front_grip, 0.0158, bevel=0.0055, resolution=3))
for k in range(4):
    z = -0.046 - k * 0.011
    parts.append(kit.box("FrontGripRib", (-0.0163, 0.180, z - 0.0030), (0.0163, 0.205, z), "rubber", bevel=0.0008))

# ---------------------------------------------------------------- shoulder pad, handle, mast, sight
pad = [(-0.344, TZ - TR + 0.006), (-0.344, TZ - TR - 0.020)] + curve((-0.336, TZ - TR - 0.034), (-0.262, TZ - TR - 0.018), (-0.196, TZ - TR - 0.034), 5) + [(-0.186, TZ - TR - 0.020), (-0.186, TZ - TR + 0.006)]
parts.append(slab("ShoulderPad", pad, 0.0300, "rubber", bevel=0.0070, resolution=3))
parts.append(slab("PadPlate", [(-0.338, TZ - TR + 0.012), (-0.338, TZ - TR - 0.004), (-0.192, TZ - TR - 0.004), (-0.192, TZ - TR + 0.012)], 0.0340, "olive", bevel=0.0025))
parts.append(kit.strap("CarryHandle", [(0.0, 0.095, TZ + TR + 0.004), (0.0, 0.108, TZ + TR + 0.045), (0.0, 0.205, TZ + TR + 0.045), (0.0, 0.218, TZ + TR + 0.004)], 0.018, 0.009, "polymer", across=(1, 0, 0)))
parts.append(kit.box("HandleGrip", (-0.0110, 0.118, TZ + TR + 0.037), (0.0110, 0.195, TZ + TR + 0.052), "rubber", bevel=0.004))
mx, mz = TR * 0.62, TZ + TR * 0.72
parts.append(kit.cylinder("MastBase", (mx, 0.270, mz), (mx, 0.270, mz + 0.026), 0.0085, "polymer", segments=24))
parts.append(kit.cylinder("MastNut", (mx, 0.270, mz + 0.022), (mx, 0.270, mz + 0.032), 0.0062, "steel", segments=6))
parts.append(kit.cylinder("MastSpring", (mx, 0.270, mz + 0.030), (mx, 0.270, mz + 0.060), 0.0036, "slide", segments=16))
parts += [kit.torus("MastCoil", (mx, 0.270, mz + 0.033 + k * 0.004), (0, 0, 1), 0.0038, 0.0009, "steel", segments=16, ring=5) for k in range(7)]
parts.append(kit.cylinder("Mast", (mx, 0.270, mz + 0.058), (mx, 0.258, mz + 0.185), 0.0018, "slide", segments=10))
parts.append(kit.sphere("MastTip", (mx, 0.258, mz + 0.186), 0.0035, "rubber"))
# Tube sight on a riser (it looks over the carry handle): see-through body with a red ring reticle.
SZ, S0, S1 = TZ + TR + 0.072, -0.010, 0.050
parts.append(kit.box("SightFoot", (-0.0130, S0 + 0.008, TZ + TR + 0.006), (0.0130, S1 - 0.008, TZ + TR + 0.018), "slide", bevel=0.002))
parts.append(slab("SightRiser", [(S0 + 0.010, TZ + TR + 0.014), (S0 + 0.016, SZ - 0.0185), (S1 - 0.016, SZ - 0.0185), (S1 - 0.010, TZ + TR + 0.014)], 0.0090, "slide", bevel=0.002))
sight = kit.cylinder("SightTube", (0, S0, SZ), (0, S1, SZ), 0.0205, "polymer", segments=40)
kit.cut(sight, kit.cylinder("SightBore", (0, S0 - 0.01, SZ), (0, S1 + 0.01, SZ), 0.0165, "bore", segments=40))
parts.append(sight)
for y in (S0, S1):
    parts.append(kit.torus("SightLip", (0, y, SZ), (0, 1, 0), 0.0186, 0.0026, "rubber", segments=36, ring=8))
parts.append(kit.torus("SightReticle", (0, S1 - 0.012, SZ), (0, 1, 0), 0.0050, 0.0005, "lens", segments=28, ring=6))
for dx, dz in ((1, 0), (-1, 0), (0, 1), (0, -1)):
    parts.append(kit.cylinder("SightHair", (dx * 0.0050, S1 - 0.012, SZ + dz * 0.0050), (dx * 0.0166, S1 - 0.012, SZ + dz * 0.0166), 0.0005, "lens", segments=6))
parts.append(kit.cylinder("SightKnob", (0.0190, 0.020, SZ), (0.0300, 0.020, SZ), 0.0080, "slide", segments=24))
launcher = kit.join("Launcher", *parts)

# ---------------------------------------------------------------- moving parts
# Monitor on a folding arm (left): the screen faces the shooter.
MX0, MX1, MY, MZ0, MZ1 = -TR - 0.130, -TR - 0.026, -0.052, TZ + 0.022, TZ + 0.104
mon_parts = [kit.box("MonitorBody", (MX0, MY, MZ0), (MX1, MY + 0.030, MZ1), "polymer", bevel=0.005),
             kit.box("MonitorBack", (MX0 + 0.012, MY + 0.028, MZ0 + 0.010), (MX1 - 0.012, MY + 0.040, MZ1 - 0.010), "olive", bevel=0.004),
             kit.box("Bezel", (MX0 + 0.006, MY - 0.0015, MZ0 + 0.014), (MX1 - 0.006, MY + 0.002, MZ1 - 0.006), "slide", bevel=0.001),
             kit.box("Screen", (MX0 + 0.011, MY - 0.0022, MZ0 + 0.019), (MX1 - 0.011, MY - 0.0012, MZ1 - 0.011), "screen")]
mon_parts += [kit.box("Hood", (MX0, MY - 0.034, MZ1 - 0.004), (MX1, MY + 0.002, MZ1), "rubber"),
              kit.box("HoodL", (MX0, MY - 0.028, MZ0 + 0.016), (MX0 + 0.004, MY + 0.002, MZ1), "rubber"),
              kit.box("HoodR", (MX1 - 0.004, MY - 0.028, MZ0 + 0.016), (MX1, MY + 0.002, MZ1), "rubber")]
for k in range(5):
    x = MX0 + 0.018 + k * 0.017
    mon_parts.append(kit.cylinder("Button", (x, MY, MZ0 + 0.008), (x, MY - 0.003, MZ0 + 0.008), 0.0040, "red" if k == 4 else "rubber", segments=16))
for k in range(6):
    z = MZ0 + 0.022 + k * 0.008
    mon_parts.append(kit.box("BackVent", (MX0 + 0.025, MY + 0.0395, z), (MX1 - 0.025, MY + 0.0408, z + 0.0035), "bore"))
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
              kit.box("HingeFoot", (-TR - 0.006, hy - 0.016, TZ + 0.026), (-TR + 0.030, hy + 0.016, TZ + 0.046), "polymer", bevel=0.003)]
monitor = kit.join("Monitor", *mon_parts)
kit.set_origin(monitor, (-TR - 0.010, hy, TZ + 0.057))

# Breech: rear blast cone that swings on its hinge.
breech = lathe_y("Breech", [(TR - 0.006, 0.0), (TR + 0.006, 0.0), (TR + 0.007, -0.010), (TR + 0.012, -0.020), (TR + 0.028, -0.052), (TR + 0.030, -0.060), (TR + 0.025, -0.063), (TR + 0.018, -0.050), (TR - 0.002, -0.008), (TR - 0.006, 0.0)], REAR + 0.060, "polymer")
breech_parts = [kit.torus("BreechRim", (0, REAR - 0.001, TZ), (0, 1, 0), TR + 0.0275, 0.0030, "slide", segments=48, ring=8)]
for k in range(12):
    a = 2 * math.pi * (k + 0.5) / 12
    c, s = math.cos(a), math.sin(a)
    breech_parts.append(kit.cylinder("ConeRib", (c * (TR + 0.010), REAR + 0.042, TZ + s * (TR + 0.010)), (c * (TR + 0.027), REAR + 0.006, TZ + s * (TR + 0.027)), 0.0026, "polymer", segments=6))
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
joy_x, joy_y, joy_z = 0.0394, 0.183, G0 + 0.028
parts_joy = kit.cylinder("StickBase", (joy_x - 0.001, joy_y, joy_z), (joy_x + 0.003, joy_y, joy_z), 0.0125, "slide", segments=28)
joystick = kit.join("Joystick", kit.cylinder("Stick", (joy_x, joy_y, joy_z), (joy_x + 0.018, joy_y, joy_z), 0.0036, "steel", segments=16),
                    kit.sphere("StickBoot", (joy_x + 0.002, joy_y, joy_z), 0.0095, "rubber", scale=(0.6, 1, 1)),
                    kit.cylinder("StickCap", (joy_x + 0.0165, joy_y, joy_z), (joy_x + 0.0215, joy_y, joy_z), 0.0082, "rubber", segments=24, cap_radius=0.0072))
kit.set_origin(joystick, (joy_x, joy_y, joy_z))
launcher = kit.join("Launcher", launcher, parts_joy)

# Missile: 0.7 m long, 0.098 m across, ogive nose with a camera eye, fins and nozzle.
MR = TR - 0.009
missile = [ring("MissileBody", REAR + 0.090, REAR + 0.600, MR, "explosive"),
           lathe_y("MissileNose", [(MR, 0.0), (MR * 0.97, 0.022), (MR * 0.88, 0.046), (MR * 0.72, 0.070), (MR * 0.48, 0.092), (MR * 0.26, 0.104), (0.0, 0.106)], REAR + 0.600, "explosive"),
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
kit.empty("Screen", mon_point(((MX0 + MX1) / 2, MY - 0.0022, (MZ0 + MZ1) / 2)), root)
kit.empty("SightEye", (0, S0 - 0.02, SZ), root)

kit.finish("vr_gun_nikita", out_dir, previews=[
    ("left", dict(target=(0, 0.03, 0.05), distance=1.35, azimuth=165, elevation=12)),
    ("right", dict(target=(0, 0.03, 0.05), distance=1.35, azimuth=-30, elevation=14)),
    ("rear", dict(target=(-0.04, -0.05, 0.10), distance=0.95, azimuth=-112, elevation=16)),
    ("aim", dict(target=(0, S1, SZ), distance=0.40, azimuth=-90, elevation=0)),
])
