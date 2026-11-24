"""Nikita: shoulder-fired, remotely steered missile launcher. Original design for this project
(not copied from any game or product): a breech-loaded launch tube with ribbed reinforcement
bands, a rectangular guidance box under the front, a fold-out monitor with a sun hood on the
left, a thumb joystick on the front grip, a radio mast, a carry handle, a rear blast cone.

Sizes are those of real light shoulder-fired launchers (tube ~0.9 m, missile ~0.1 m across).
The missile is loaded by hand into the rear of the tube (the "Magazine" part, one round).

Run: blender -b --factory-startup --python nikita.py -- <output dir> [--preview]
Parts: Launcher, Trigger, Joystick, Breech (opens), Monitor (folds), Magazine (missile).
Markers: Muzzle, MagWell (rear, where the missile goes in), Support, Screen.
"""
import math
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import vr_model_kit as kit  # noqa: E402

out_dir = kit.out_dir_from_args(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "build"))
kit.reset()
root = kit.empty("NIKITA", size=0.1)
TZ, TR = 0.085, 0.058           # tube axis height and outer radius
FRONT, REAR = 0.480, -0.420

parts = []
tube = kit.cylinder("Tube", (0, REAR + 0.06, TZ), (0, FRONT - 0.04, TZ), TR, "olive", segments=28)
kit.cut(tube, kit.cylinder("Bore", (0, REAR, TZ), (0, FRONT + 0.01, TZ), TR - 0.006, "bore"))
parts.append(tube)
parts.append(kit.cylinder("Inner", (0, REAR + 0.07, TZ), (0, FRONT - 0.005, TZ), TR - 0.0065, "bore", segments=28))
muzzle = kit.lathe("MuzzleCone", [(TR - 0.006, 0.0), (TR + 0.006, 0.0), (TR + 0.010, 0.012), (TR + 0.012, 0.040), (TR + 0.004, 0.044), (TR - 0.006, 0.044)], "polymer", segments=28)
muzzle.data.transform(kit.Matrix.Translation((0, FRONT - 0.044, TZ)) @ kit.Matrix.Rotation(math.radians(-90), 4, 'X'))
parts.append(muzzle)
for y in (-0.300, -0.150, 0.040, 0.250, 0.380):
    parts.append(kit.cylinder("Rib", (0, y, TZ), (0, y + 0.018, TZ), TR + 0.005, "polymer", segments=28))
parts.append(kit.cylinder("Band", (0, 0.300, TZ), (0, 0.318, TZ), TR + 0.0025, "warning", segments=28))
# Guidance box under the front of the tube, with vents and a data plug.
gbox = kit.box("GuidanceBox", (-0.040, 0.060, TZ - TR - 0.055), (0.040, 0.240, TZ - TR + 0.012), "polymer", bevel=0.006)
for i in range(6):
    kit.cut(gbox, kit.box("Vent", (0.035, 0.080 + i * 0.022, TZ - TR - 0.040), (0.05, 0.090 + i * 0.022, TZ - TR - 0.006), "polymer"))
parts.append(gbox)
parts.append(kit.cylinder("Plug", (-0.040, 0.200, TZ - TR - 0.025), (-0.052, 0.200, TZ - TR - 0.025), 0.009, "steel", segments=12))
# Pistol grip (aligned with the rifle hand poses), trigger guard, front grip.
grip = kit.prism("Grip", [(-0.050, -0.032), (-0.082, -0.036), (-0.128, -0.124), (-0.120, -0.138), (-0.086, -0.140),
                          (-0.052, -0.068)], 0.0150, "polymer", bevel=0.005, resolution=3)
for k in range(5):
    z = -0.055 - k * 0.016
    grip = kit.join("Grip", grip, kit.box("GripRib", (-0.0157, -0.088 - (z + 0.055) * 0.5 - 0.005, z), (0.0157, -0.088 - (z + 0.055) * 0.5 + 0.005, z + 0.005), "rubber"))
parts.append(grip)
parts.append(kit.box("GripMount", (-0.020, -0.115, -0.040), (0.020, 0.045, TZ - TR + 0.01), "polymer", bevel=0.005))
parts.append(kit.prism("Guard", [(0.004, -0.034), (0.014, -0.038), (0.010, -0.074), (-0.052, -0.078), (-0.052, -0.069),
                                 (0.001, -0.066)], 0.0060, "polymer", bevel=0.0015))
parts.append(kit.prism("FrontGrip", [(0.172, TZ - TR - 0.050), (0.215, TZ - TR - 0.050), (0.210, -0.090), (0.180, -0.092)], 0.0155, "polymer", bevel=0.006, resolution=3))
# Shoulder pad, carry handle, radio mast, sight.
parts.append(kit.box("ShoulderPad", (-0.032, -0.340, TZ - TR - 0.032), (0.032, -0.190, TZ - TR + 0.010), "rubber", bevel=0.010))
handle_pts = [(0.0, -0.06, TZ + TR), (0.0, -0.04, TZ + TR + 0.045), (0.0, 0.10, TZ + TR + 0.045), (0.0, 0.12, TZ + TR)]
parts.append(kit.strap("CarryHandle", handle_pts, 0.022, 0.012, "polymer", across=(1, 0, 0)))
parts.append(kit.cylinder("Mast", (TR * 0.6, 0.180, TZ + TR * 0.7), (TR * 0.6 + 0.02, 0.150, TZ + TR + 0.20), 0.0025, "steel", segments=8))
parts.append(kit.cylinder("MastBase", (TR * 0.6, 0.180, TZ + TR * 0.7), (TR * 0.6, 0.180, TZ + TR * 0.7 + 0.02), 0.007, "polymer", segments=10))
parts.append(kit.box("Sight", (-0.012, -0.020, TZ + TR - 0.004), (0.012, 0.050, TZ + TR + 0.028), "polymer", bevel=0.004))
parts.append(kit.box("SightLens", (-0.009, -0.0215, TZ + TR + 0.004), (-0.0, -0.019, TZ + TR + 0.022), "lens"))
parts.append(kit.text("Marking", "NIKITA", (TR + 0.0012, -0.05, TZ), 0.020, 0.0004, "warning", rotation=(math.radians(90), 0, math.radians(90))))
launcher = kit.join("Launcher", *parts)

# Monitor on a folding arm (left side), with a sun hood.
mon = kit.box("MonitorBody", (-TR - 0.120, -0.110, TZ + 0.020), (-TR - 0.090, 0.010, TZ + 0.110), "polymer", bevel=0.005)
screen = kit.box("Screen", (-TR - 0.0905, -0.100, TZ + 0.030), (-TR - 0.0895, 0.000, TZ + 0.100), "screen")
hood = [kit.box("Hood", (-TR - 0.090, -0.110, TZ + 0.106), (-TR - 0.060, 0.010, TZ + 0.112), "rubber"),
        kit.box("HoodL", (-TR - 0.090, -0.110, TZ + 0.020), (-TR - 0.060, -0.104, TZ + 0.112), "rubber"),
        kit.box("HoodR", (-TR - 0.090, 0.004, TZ + 0.020), (-TR - 0.060, 0.010, TZ + 0.112), "rubber")]
arm = kit.box("MonitorArm", (-TR - 0.092, -0.060, TZ + 0.050), (-TR + 0.002, -0.040, TZ + 0.064), "steel", bevel=0.002)
hinge = kit.cylinder("MonitorHinge", (-TR - 0.004, -0.050, TZ + 0.040), (-TR - 0.004, -0.050, TZ + 0.074), 0.008, "steel", segments=12)
monitor = kit.join("Monitor", mon, screen, *hood, arm, hinge)
kit.set_origin(monitor, (-TR - 0.004, -0.050, TZ + 0.057))

breech = kit.lathe("Breech", [(TR - 0.006, 0.0), (TR + 0.004, 0.0), (TR + 0.030, -0.060), (TR + 0.024, -0.064), (TR - 0.002, -0.006), (TR - 0.006, -0.006)], "polymer", segments=28)
breech.data.transform(kit.Matrix.Translation((0, REAR + 0.060, TZ)) @ kit.Matrix.Rotation(math.radians(-90), 4, 'X'))
hinge_b = kit.cylinder("BreechHinge", (TR + 0.014, REAR + 0.050, TZ - 0.02), (TR + 0.014, REAR + 0.050, TZ + 0.02), 0.007, "steel", segments=10)
latch = kit.box("BreechLatch", (-TR - 0.016, REAR + 0.030, TZ - 0.010), (-TR - 0.004, REAR + 0.058, TZ + 0.010), "steel", bevel=0.002)
breech = kit.join("Breech", breech, hinge_b, latch)
kit.set_origin(breech, (TR + 0.014, REAR + 0.050, TZ))

trigger = kit.prism("Trigger", [(-0.012, -0.034), (-0.004, -0.036), (-0.007, -0.055), (-0.016, -0.060), (-0.015, -0.050),
                                (-0.012, -0.042)], 0.0032, "steel", bevel=0.0010)
kit.set_origin(trigger, (0, -0.010, -0.034))
stick = kit.cylinder("Stick", (0.0, 0.205, TZ - TR - 0.050), (0.0, 0.212, TZ - TR - 0.030), 0.004, "steel", segments=10)
boot = kit.sphere("StickBoot", (0.0, 0.205, TZ - TR - 0.050), 0.009, "rubber", scale=(1, 1, 0.5))
cap = kit.sphere("StickCap", (0.0, 0.213, TZ - TR - 0.026), 0.008, "rubber")
joystick = kit.join("Joystick", stick, boot, cap)
kit.set_origin(joystick, (0.0, 0.205, TZ - TR - 0.050))

# Missile: 0.6 m long, 0.09 m across, folding fins, rocket nozzle at the back.
MR = TR - 0.009
m_body = kit.cylinder("MissileBody", (0, REAR + 0.090, TZ), (0, REAR + 0.600, TZ), MR, "explosive", segments=24)
m_nose = kit.lathe("MissileNose", [(MR, 0.0), (MR * 0.95, 0.03), (MR * 0.7, 0.07), (MR * 0.3, 0.10), (0.0, 0.11)], "explosive", segments=24)
m_nose.data.transform(kit.Matrix.Translation((0, REAR + 0.600, TZ)) @ kit.Matrix.Rotation(math.radians(-90), 4, 'X'))
m_tail = kit.cylinder("MissileTail", (0, REAR + 0.020, TZ), (0, REAR + 0.090, TZ), MR * 0.8, "steel", segments=24, cap_radius=MR)
m_band = kit.cylinder("MissileBand", (0, REAR + 0.400, TZ), (0, REAR + 0.420, TZ), MR + 0.0005, "warning", segments=24)
m_seeker = kit.cylinder("Seeker", (0, REAR + 0.708, TZ), (0, REAR + 0.712, TZ), 0.008, "lens", segments=12)
fins = []
for ax, az in ((1, 0), (-1, 0), (0, 1), (0, -1)):
    fins.append(kit.box("Fin", (ax * MR - 0.0015 if ax else -0.0015, REAR + 0.030, TZ + az * MR - 0.0015 if az else TZ - 0.0015),
                        (ax * MR + 0.0015 if ax else 0.0015, REAR + 0.090, TZ + az * MR + 0.0015 if az else TZ + 0.0015), "steel"))
    fins.append(kit.box("Canard", (ax * MR - 0.001 if ax else -0.001, REAR + 0.520, TZ + az * MR - 0.001 if az else TZ - 0.001),
                        (ax * MR + 0.001 if ax else 0.001, REAR + 0.550, TZ + az * MR + 0.001 if az else TZ + 0.001), "steel"))
magazine = kit.join("Magazine", m_body, m_nose, m_tail, m_band, m_seeker, *fins)
kit.set_origin(magazine, (0, REAR + 0.020, TZ))

for part in (launcher, monitor, breech, trigger, joystick, magazine):
    kit.parent(part, root)
kit.empty("Muzzle", (0, FRONT, TZ), root)
kit.empty("MagWell", (0, REAR + 0.020, TZ), root)
kit.empty("Support", (0, 0.192, -0.040), root)
kit.empty("Screen", (-TR - 0.0895, -0.050, TZ + 0.065), root)

kit.finish("vr_gun_nikita", out_dir, previews=[
    ("left", dict(target=(0, 0.03, 0.03), distance=1.35, azimuth=165, elevation=12)),
    ("right", dict(target=(0, 0.03, 0.03), distance=1.35, azimuth=-35, elevation=18)),
])
