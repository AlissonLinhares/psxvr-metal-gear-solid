"""Stinger (FIM-92 style) man-portable missile system, original geometry from public dimensions.

Real reference: launch tube ~1.52 m long, missile 70 mm across, sealed front cover, reusable
gripstock with handguard, trigger, safety/actuator and uncage switch, folding IFF antenna
(grid of dipoles) on the left, sight assembly with a front reticle frame and rear eyepiece,
acquisition-tone speaker by the cheek, IFF interrogator box under the tube, battery/coolant
unit (BCU) plugged into the handguard. Each missile comes in its own tube: reloading means
fitting a new tube (the "Magazine" part) to the gripstock.

Run: blender -b --factory-startup --python stinger.py -- <output dir> [--preview]
Parts: Gripstock, Trigger, Uncage, Antenna (folds), BCU (removable), Magazine (launch tube).
Markers: Muzzle, MagWell (where the left hand holds a new tube), Support, SightEye.
"""
import math
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import vr_model_kit as kit  # noqa: E402

out_dir = kit.out_dir_from_args(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "build"))
kit.reset()
root = kit.empty("STINGER", size=0.1)
TZ, TR = 0.075, 0.045
FRONT, REAR = 0.870, -0.650

# ---------------------------------------------------------------- gripstock
grip = kit.prism("Grip", [(-0.050, -0.030), (-0.082, -0.034), (-0.128, -0.124), (-0.120, -0.138), (-0.086, -0.140),
                          (-0.052, -0.066)], 0.0150, "polymer", bevel=0.005, resolution=3)
for k in range(5):
    z = -0.055 - k * 0.016
    grip = kit.join("Grip", grip, kit.box("GripRib", (-0.0157, -0.088 - (z + 0.055) * 0.5 - 0.005, z), (0.0157, -0.088 - (z + 0.055) * 0.5 + 0.005, z + 0.005), "rubber"))
guard = kit.prism("Guard", [(0.004, -0.030), (0.014, -0.034), (0.010, -0.072), (-0.052, -0.076), (-0.052, -0.067),
                            (0.001, -0.064)], 0.0060, "polymer", bevel=0.0015)
body = kit.prism("GripBody", [(-0.120, -0.036), (0.150, -0.036), (0.165, -0.010), (0.160, TZ - TR + 0.004), (-0.130, TZ - TR + 0.004), (-0.135, -0.010)],
                 0.024, "olive", bevel=0.005, resolution=2)
handguard = kit.prism("Handguard", [(0.040, -0.036), (0.160, -0.036), (0.150, -0.060), (0.060, -0.062)], 0.022, "olive", bevel=0.006, resolution=3)
clamps = []
for y in (-0.110, 0.130):
    clamps.append(kit.cylinder("Clamp", (0, y, TZ), (0, y + 0.028, TZ), TR + 0.008, "olive", segments=24))
    clamps.append(kit.box("Latch", (TR + 0.004, y + 0.004, TZ - 0.010), (TR + 0.014, y + 0.024, TZ + 0.010), "steel", bevel=0.002))
# Sight assembly on the left: front reticle frame with range rings, rear eyepiece on an arm.
sight_arm = kit.box("SightArm", (-0.115, 0.030, TZ - 0.004), (-TR, 0.046, TZ + 0.006), "steel", bevel=0.002)
frame = kit.box("SightFrame", (-0.118, 0.026, TZ - 0.012), (-0.104, 0.050, TZ + 0.100), "steel", bevel=0.002)
kit.cut(frame, kit.box("SightHole", (-0.13, 0.031, TZ - 0.002), (-0.09, 0.045, TZ + 0.090), "steel"))
frame_wide = kit.box("SightFrameWide", (-0.118, 0.030, TZ - 0.012), (-0.104, 0.110, TZ + 0.100), "steel")
kit.cut(frame_wide, kit.box("WideHole", (-0.13, 0.036, TZ - 0.002), (-0.09, 0.104, TZ + 0.090), "steel"))
reticle = [kit.torus("RangeRing", (-0.111, 0.070, TZ + 0.044), (1, 0, 0), r, 0.0008, "lens", segments=24, ring=4) for r in (0.012, 0.026)]
cross = [kit.box("Cross", (-0.1115, 0.069, TZ + 0.000), (-0.1105, 0.071, TZ + 0.088), "lens"),
         kit.box("CrossH", (-0.1115, 0.036, TZ + 0.0435), (-0.1105, 0.104, TZ + 0.0445), "lens")]
eye_arm = kit.box("EyeArm", (-0.114, -0.200, TZ + 0.020), (-0.106, 0.030, TZ + 0.028), "steel", bevel=0.001)
eyepiece = kit.cylinder("Eyepiece", (-0.110, -0.215, TZ + 0.040), (-0.110, -0.185, TZ + 0.040), 0.012, "polymer", segments=16)
eyecup = kit.lathe("Eyecup", [(0.012, 0.0), (0.016, -0.004), (0.017, -0.016), (0.012, -0.016)], "rubber", segments=16)
eyecup.data.transform(kit.Matrix.Translation((-0.110, -0.215, TZ + 0.040)) @ kit.Matrix.Rotation(math.radians(90), 4, 'X'))
eye_post = kit.box("EyePost", (-0.114, -0.205, TZ + 0.020), (-0.106, -0.195, TZ + 0.034), "steel")
# Acquisition-tone speaker by the cheek and the IFF interrogator box under the tube.
speaker = kit.box("Speaker", (-TR - 0.030, -0.170, TZ - 0.010), (-TR + 0.002, -0.120, TZ + 0.030), "olive", bevel=0.004)
grille = [kit.box("Grille", (-TR - 0.031, -0.165 + i * 0.008, TZ - 0.002), (-TR - 0.029, -0.161 + i * 0.008, TZ + 0.022), "rubber") for i in range(5)]
iff_box = kit.box("IFFBox", (-0.070, 0.040, TZ - 0.040), (-TR + 0.002, 0.120, TZ + 0.012), "olive", bevel=0.004)
cable = kit.tube("Cable", [(-0.060, 0.040, TZ - 0.030), (-0.050, 0.000, -0.020), (-0.020, -0.040, -0.030)], 0.004, "rubber")
safety = kit.box("Safety", (-0.018, 0.010, -0.024), (0.018, 0.022, -0.016), "steel", bevel=0.001)
gripstock = kit.join("Gripstock", grip, guard, body, handguard, *clamps, sight_arm, frame, frame_wide, *reticle, *cross,
                     eye_arm, eyepiece, eyecup, eye_post, speaker, *grille, iff_box, cable, safety)

# ---------------------------------------------------------------- IFF antenna (folding dipole grid)
antenna = kit.box("AntennaArm", (-0.072, 0.074, TZ + 0.010), (-0.064, 0.086, TZ + 0.060), "steel")
grid = []
for i in range(4):
    z = TZ + 0.062 + i * 0.014
    grid.append(kit.cylinder("Dipole", (-0.140, 0.080, z), (-0.000, 0.080, z), 0.0018, "steel", segments=6))
for x in (-0.135, -0.095, -0.050, -0.005):
    grid.append(kit.cylinder("Spine", (x, 0.080, TZ + 0.060), (x, 0.080, TZ + 0.106), 0.0016, "steel", segments=6))
hub = kit.box("AntennaHub", (-0.080, 0.074, TZ + 0.056), (-0.056, 0.086, TZ + 0.070), "olive", bevel=0.002)
antenna = kit.join("Antenna", antenna, *grid, hub)
kit.set_origin(antenna, (-0.068, 0.080, TZ + 0.010))

bcu = kit.lathe("BCU", [(0.0, 0.0), (0.020, 0.0), (0.020, -0.110), (0.022, -0.112), (0.022, -0.124), (0.016, -0.128), (0.0, -0.128)], "olive", segments=18)
bcu.data.transform(kit.Matrix.Translation((0, 0.105, -0.050)))
bcu_band = kit.cylinder("BCUBand", (0, 0.105, -0.080), (0, 0.105, -0.086), 0.0205, "warning", segments=18)
bcu = kit.join("BCU", bcu, bcu_band)
kit.set_origin(bcu, (0, 0.105, -0.050))

trigger = kit.prism("Trigger", [(-0.012, -0.030), (-0.004, -0.032), (-0.007, -0.053), (-0.016, -0.058), (-0.015, -0.048),
                                (-0.012, -0.040)], 0.0032, "steel", bevel=0.0010)
kit.set_origin(trigger, (0, -0.010, -0.030))
uncage = kit.box("Uncage", (-0.017, -0.060, -0.034), (-0.010, -0.045, -0.026), "steel", bevel=0.001)
kit.set_origin(uncage, (-0.013, -0.052, -0.030))

# ---------------------------------------------------------------- launch tube (reloadable part)
tube = kit.cylinder("TubeBody", (0, REAR + 0.05, TZ), (0, FRONT - 0.07, TZ), TR, "olive", segments=28)
rear_cap = kit.lathe("RearCap", [(0.0, 0.0), (TR + 0.010, 0.0), (TR + 0.014, 0.012), (TR + 0.014, 0.050), (TR + 0.004, 0.060)], "polymer", segments=28)
rear_cap.data.transform(kit.Matrix.Translation((0, REAR, TZ)) @ kit.Matrix.Rotation(math.radians(-90), 4, 'X'))
front_cap = kit.lathe("FrontCap", [(TR + 0.004, 0.0), (TR + 0.014, 0.010), (TR + 0.014, 0.060), (TR + 0.006, 0.070), (0.020, 0.082), (0.0, 0.085)], "polymer", segments=28)
front_cap.data.transform(kit.Matrix.Translation((0, FRONT - 0.085, TZ)) @ kit.Matrix.Rotation(math.radians(-90), 4, 'X'))
bands = [kit.cylinder("Band", (0, y, TZ), (0, y + 0.012, TZ), TR + 0.0015, c, segments=28)
         for y, c in ((0.50, "warning"), (0.53, "warning"), (-0.40, "polymer"), (0.30, "polymer"), (-0.20, "polymer"))]
conduit = kit.box("Conduit", (-0.006, REAR + 0.07, TZ + TR - 0.002), (0.006, FRONT - 0.10, TZ + TR + 0.008), "olive", bevel=0.002)
shoulder = kit.box("Shoulder", (-0.028, -0.420, TZ - TR - 0.024), (0.028, -0.240, TZ - TR + 0.006), "rubber", bevel=0.008)
sling = [kit.torus("StrapRing", (0, y, TZ + TR + 0.006), (0, 1, 0), 0.011, 0.0022, "steel", segments=14, ring=4) for y in (-0.55, 0.62)]
strap = kit.strap("Strap", [(0, -0.55, TZ + TR + 0.014), (0, -0.20, TZ + TR + 0.040), (0, 0.25, TZ + TR + 0.040), (0, 0.62, TZ + TR + 0.014)], 0.030, 0.003, "olive", across=(1, 0, 0))
label = kit.text("Label", "GUIDED MISSILE SURFACE TO AIR", (TR + 0.0010, 0.20, TZ), 0.011, 0.0003, "warning",
                 rotation=(math.radians(90), 0, math.radians(90)))
magazine = kit.join("Magazine", tube, rear_cap, front_cap, *bands, conduit, shoulder, *sling, strap, label)
kit.set_origin(magazine, (0, 0.0, TZ))

for part in (gripstock, antenna, bcu, trigger, uncage, magazine):
    kit.parent(part, root)
kit.empty("Muzzle", (0, FRONT, TZ), root)
kit.empty("MagWell", (0, 0.250, TZ - TR - 0.030), root)
kit.empty("Support", (0, 0.250, TZ - TR - 0.010), root)
kit.empty("SightEye", (-0.110, -0.230, TZ + 0.040), root)

kit.finish("vr_gun_stinger", out_dir, previews=[
    ("left", dict(target=(0, 0.10, 0.03), distance=2.0, azimuth=160, elevation=12)),
    ("right", dict(target=(0, 0.10, 0.03), distance=2.0, azimuth=-35, elevation=18)),
])
