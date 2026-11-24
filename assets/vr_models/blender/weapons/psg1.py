"""PSG1 (H&K PSG1 style semi-automatic sniper rifle), original geometry from public dimensions.

Real reference: overall length ~1208 mm, barrel 650 mm, 7.62x51 mm magazine in front of the
trigger guard, long stamped receiver with a welded scope rail, polymer trigger housing,
wide ventilated handguard, cocking lever on the left of the cocking tube, heavy barrel,
adjustable stock with a raised cheek piece and a tall adjustable butt plate, palm-shelf grip,
6x42 scope with an elevation turret on a claw mount. The bolt does not hold open when empty.

Run: blender -b --factory-startup --python psg1.py -- <output dir> [--preview]

Trigger at the nxr M4A1 trigger position (rifle hand poses fit).
Parts: Receiver, Stock, Handguard, Barrel, Scope, Charging_Handle (left, moves back),
Magazine, Trigger, Selector. Markers: Muzzle, SlideGrab, MagWell, Support, ScopeEye.
"""
import math
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import vr_model_kit as kit  # noqa: E402

out_dir = kit.out_dir_from_args(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "build"))
kit.reset()
root = kit.empty("PSG1", size=0.1)
BORE = 0.028
MUZZLE = 0.690
HALF = 0.021

# ---------------------------------------------------------------- receiver (stamped steel)
receiver = kit.prism("Receiver", [(-0.095, 0.050), (0.225, 0.050), (0.228, 0.046), (0.228, 0.004), (-0.095, 0.004)],
                     HALF, "slide", bevel=0.003)
kit.cut(receiver, kit.box("Port", (0.0, 0.030, 0.018), (0.03, 0.110, 0.042), "slide"))
for side in (-1, 1):
    kit.cut(receiver, kit.box("Flute", (side * HALF - 0.002, -0.080, 0.036), (side * HALF + 0.01, 0.215, 0.040), "slide"))
bolt = kit.box("BoltFace", (0.004, 0.032, 0.020), (0.016, 0.108, 0.040), "steel")
rail = kit.box("ScopeRail", (-0.011, -0.085, 0.050), (0.011, 0.170, 0.058), "steel", bevel=0.001)
for i in range(10):
    rail = kit.join("ScopeRail", rail, kit.box("Weld", (-0.012, -0.075 + i * 0.025, 0.048), (0.012, -0.070 + i * 0.025, 0.051), "steel"))
lower = kit.prism("Lower", [(-0.095, 0.006), (0.090, 0.006), (0.092, -0.030), (0.016, -0.034), (-0.095, -0.034)], 0.0195, "polymer", bevel=0.003)
kit.cut(lower, kit.box("Well", (-0.0125, 0.017, -0.06), (0.0125, 0.081, 0.010), "polymer"))
pins = [kit.cylinder("Pin", (-HALF - 0.001, y, -0.012), (HALF + 0.001, y, -0.012), 0.0025, "steel", segments=10) for y in (-0.080, 0.075)]
grip = kit.prism("Grip", [(-0.048, -0.032), (-0.082, -0.034), (-0.128, -0.120), (-0.120, -0.133), (-0.085, -0.135),
                          (-0.050, -0.068)], 0.0150, "polymer", bevel=0.005, resolution=3)
for k in range(6):
    z = -0.055 - k * 0.013
    grip = kit.join("Grip", grip, kit.box("Stipple", (-0.0157, -0.085 - (z + 0.055) * 0.5 - 0.006, z), (0.0157, -0.085 - (z + 0.055) * 0.5 + 0.006, z + 0.006), "rubber"))
shelf = kit.box("PalmShelf", (-0.024, -0.145, -0.150), (0.024, -0.060, -0.134), "polymer", bevel=0.004)
shelf_bar = kit.box("ShelfBar", (-0.006, -0.090, -0.142), (0.006, -0.070, -0.120), "steel")
guard = kit.prism("Guard", [(0.004, -0.032), (0.016, -0.032), (0.014, -0.074), (-0.054, -0.079), (-0.054, -0.069),
                            (0.002, -0.066)], 0.0090, "polymer", bevel=0.002)
receiver = kit.join("Receiver", receiver, bolt, rail, lower, *pins, grip, shelf, shelf_bar, guard)

# ---------------------------------------------------------------- adjustable stock
stock = kit.prism("Stock", [(-0.095, 0.046), (-0.170, 0.046), (-0.200, 0.040), (-0.470, 0.040), (-0.490, 0.030),
                            (-0.490, -0.110), (-0.300, -0.070), (-0.200, -0.050), (-0.130, -0.040), (-0.095, -0.034)],
                  0.0195, "polymer", bevel=0.006, resolution=3)
kit.cut(stock, kit.box("Thumbhole", (-0.03, -0.230, -0.030), (0.03, -0.160, 0.020), "polymer"))
cheek = kit.prism("CheekPiece", [(-0.240, 0.044), (-0.440, 0.044), (-0.440, 0.084), (-0.420, 0.090), (-0.260, 0.090), (-0.240, 0.080)],
                  0.0210, "polymer", bevel=0.006, resolution=3)
cheek_posts = [kit.cylinder("CheekPost", (0, y, 0.035), (0, y, 0.050), 0.004, "steel", segments=10) for y in (-0.280, -0.400)]
plate = kit.prism("ButtPlate", [(-0.488, 0.078), (-0.510, 0.078), (-0.512, -0.135), (-0.498, -0.150), (-0.488, -0.130)],
                  0.0220, "rubber", bevel=0.004)
plate_rail = kit.box("PlateRail", (-0.008, -0.496, -0.100), (0.008, -0.486, 0.060), "steel")
adjust = kit.cylinder("AdjustKnob", (-0.024, -0.475, -0.020), (0.024, -0.475, -0.020), 0.008, "steel", segments=12)
stock = kit.join("Stock", stock, cheek, *cheek_posts, plate, plate_rail, adjust)

# ---------------------------------------------------------------- handguard and cocking tube
handguard = kit.prism("Handguard", [(0.220, 0.048), (0.460, 0.046), (0.480, 0.034), (0.480, 0.006), (0.465, -0.004), (0.220, -0.006)],
                      0.026, "polymer", bevel=0.010, resolution=3)
for i in range(9):
    y = 0.240 + i * 0.024
    for side in (-1, 1):
        kit.cut(handguard, kit.box("Vent", (side * 0.026 - 0.006, y, 0.008), (side * 0.026 + 0.006, y + 0.012, 0.032), "polymer"))
    kit.cut(handguard, kit.box("VentB", (-0.010, y, -0.012), (0.010, y + 0.012, -0.002), "polymer"))
tube = kit.cylinder("CockingTube", (0, 0.220, 0.040), (0, 0.480, 0.040), 0.012, "slide", segments=14)
slot = kit.box("LeverSlot", (-0.0135, 0.330, 0.036), (-0.0105, 0.400, 0.044), "bore")
handguard = kit.join("Handguard", handguard, tube, slot)

barrel = kit.cylinder("Barrel", (0, 0.460, BORE), (0, MUZZLE - 0.014, BORE), 0.0118, "steel", segments=20)
crown = kit.cylinder("Crown", (0, MUZZLE - 0.014, BORE), (0, MUZZLE, BORE), 0.0110, "steel", segments=20, cap_radius=0.0100)
kit.cut(crown, kit.cylinder("Bore", (0, MUZZLE - 0.03, BORE), (0, MUZZLE + 0.01, BORE), 0.0045, "bore"))
barrel = kit.join("Barrel", barrel, crown,
                  kit.cylinder("BoreDark", (0, MUZZLE - 0.012, BORE), (0, MUZZLE - 0.011, BORE), 0.0044, "bore"))

# ---------------------------------------------------------------- 6x42 scope on a claw mount
SZ = 0.108
scope = kit.cylinder("ScopeTube", (0, -0.090, SZ), (0, 0.120, SZ), 0.013, "slide", segments=24)
eyepiece = kit.lathe("Eyepiece", [(0.0, 0.0), (0.017, 0.0), (0.019, 0.010), (0.019, 0.040), (0.015, 0.060), (0.013, 0.062)], "slide", segments=24)
eyepiece.data.transform(kit.Matrix.Translation((0, -0.152, SZ)) @ kit.Matrix.Rotation(math.radians(-90), 4, 'X'))
objective = kit.lathe("Objective", [(0.013, 0.0), (0.016, 0.020), (0.025, 0.065), (0.026, 0.095), (0.0, 0.095)], "slide", segments=24)
objective.data.transform(kit.Matrix.Translation((0, 0.120, SZ)) @ kit.Matrix.Rotation(math.radians(-90), 4, 'X'))
lens_f = kit.cylinder("LensF", (0, 0.2145, SZ), (0, 0.2155, SZ), 0.022, "lens", segments=24)
lens_r = kit.cylinder("LensR", (0, -0.1525, SZ), (0, -0.1515, SZ), 0.014, "lens", segments=24)
turret_t = kit.cylinder("TurretT", (0, 0.020, SZ), (0, 0.020, SZ + 0.032), 0.014, "slide", segments=20)
turret_cap = kit.cylinder("TurretCap", (0, 0.020, SZ + 0.032), (0, 0.020, SZ + 0.036), 0.012, "steel", segments=20)
turret_r = kit.cylinder("TurretR", (0, 0.020, SZ), (0.028, 0.020, SZ), 0.011, "slide", segments=18)
saddle = kit.box("Saddle", (-0.016, 0.000, SZ - 0.016), (0.016, 0.040, SZ + 0.016), "slide", bevel=0.004)
mounts = [kit.box("Mount", (-0.012, y - 0.014, 0.056), (0.012, y + 0.014, SZ - 0.004), "steel", bevel=0.002) for y in (-0.040, 0.090)]
rings = [kit.cylinder("Ring", (0, y - 0.011, SZ), (0, y + 0.011, SZ), 0.0158, "steel", segments=24) for y in (-0.040, 0.090)]
levers = [kit.box("ClawLever", (0.012, y - 0.004, 0.060), (0.024, y + 0.004, 0.090), "steel", bevel=0.001) for y in (-0.040, 0.090)]
scope = kit.join("Scope", scope, eyepiece, objective, lens_f, lens_r, turret_t, turret_cap, turret_r, saddle, *mounts, *rings, *levers)

# ---------------------------------------------------------------- moving parts
charging = kit.prism("Charging_Handle", [(0.380, 0.034), (0.398, 0.034), (0.398, 0.046), (0.380, 0.046)],
                     0.004, "steel", bevel=0.001, x=-0.032)
knob = kit.cylinder("Knob", (-0.032, 0.389, 0.040), (-0.054, 0.384, 0.040), 0.0055, "steel", segments=12, cap_radius=0.0075)
charging = kit.join("Charging_Handle", charging, knob)
kit.set_origin(charging, (-0.03, 0.389, 0.040))

trigger = kit.prism("Trigger", [(-0.012, -0.032), (-0.004, -0.034), (-0.007, -0.055), (-0.016, -0.060), (-0.015, -0.050),
                                (-0.012, -0.042)], 0.0045, "steel", bevel=0.0010)
kit.set_origin(trigger, (0, -0.010, -0.032))
selector = kit.prism("Selector", [(-0.030, 0.000), (-0.010, 0.004), (-0.012, 0.012), (-0.030, 0.010)], 0.0012, "steel",
                     bevel=0.0004, x=-(HALF + 0.0012))
kit.set_origin(selector, (-(HALF + 0.0012), -0.024, 0.006))

magazine = kit.prism("Magazine", [(0.019, 0.004), (0.079, 0.004), (0.082, -0.075), (0.024, -0.078)], 0.0118, "steel", bevel=0.0015)
for k in range(3):
    magazine = kit.join("Magazine", magazine, kit.box("MagRib", (-0.0125, 0.030, -0.025 - k * 0.018), (0.0125, 0.072, -0.021 - k * 0.018), "steel"))
base = kit.prism("MagBase", [(0.022, -0.075), (0.084, -0.071), (0.085, -0.080), (0.022, -0.086)], 0.0132, "slide", bevel=0.002)
rnd = kit.cylinder("Round", (0, 0.025, -0.002), (0, 0.065, -0.002), 0.0060, "brass", segments=12)
tip = kit.cylinder("Tip", (0, 0.065, -0.002), (0, 0.083, -0.002), 0.0060, "brass", segments=12, cap_radius=0.0015)
magazine = kit.join("Magazine", magazine, base, rnd, tip)
kit.set_origin(magazine, (0, 0.049, -0.010))

for part in (receiver, stock, handguard, barrel, scope, charging, trigger, selector, magazine):
    kit.parent(part, root)
kit.empty("Muzzle", (0, MUZZLE, BORE), root)
kit.empty("SlideGrab", (-0.045, 0.385, 0.040), root)
kit.empty("MagWell", (0, 0.053, -0.090), root)
kit.empty("Support", (0, 0.330, -0.006), root)
kit.empty("ScopeEye", (0, -0.152, SZ), root)

kit.finish("vr_gun_psg1", out_dir, previews=[
    ("left", dict(target=(0, 0.08, 0.0), distance=1.55, azimuth=180, elevation=6)),
    ("right", dict(target=(0, 0.08, 0.0), distance=1.55, azimuth=-30, elevation=18)),
])
