"""MP5 SD (H&K MP5SD3 style integrally suppressed submachine gun), original geometry from
public real-world dimensions. In the game it replaces the FA-MAS on VERY EASY.

Real reference: overall length ~780 mm with the fixed stock, 9x19 mm curved 30-round
magazine in front of the trigger guard, slim stamped receiver, cocking tube above the
barrel with the cocking handle at the front left, integral suppressor (~50 mm across),
drum rear sight and hooded front sight, polymer trigger group and fixed stock. The roller
bolt does not hold open on an empty magazine.

Run: blender -b --factory-startup --python mp5sd.py -- <output dir> [--preview]

Trigger at the nxr M4A1 trigger position (rifle hand poses fit).
Parts: Receiver, Stock, Suppressor, Charging_Handle (left, moves back), Magazine, Trigger,
Selector. Markers: Muzzle, SlideGrab, MagWell, Support.
"""
import math
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import vr_model_kit as kit  # noqa: E402

out_dir = kit.out_dir_from_args(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "build"))
kit.reset()
root = kit.empty("MP5SD", size=0.1)
BORE = 0.034
HALF = 0.017
MUZZLE = 0.470

# ---------------------------------------------------------------- receiver (stamped) + trigger group
receiver = kit.prism("Receiver", [(-0.095, 0.058), (0.170, 0.058), (0.172, 0.050), (0.172, 0.006), (-0.095, 0.006)],
                     HALF, "slide", bevel=0.003)
kit.cut(receiver, kit.box("Port", (0.0, 0.040, 0.026), (0.03, 0.090, 0.046), "slide"))
for side in (-1, 1):
    kit.cut(receiver, kit.box("Rib", (side * HALF - 0.0015, -0.085, 0.044), (side * HALF + 0.01, 0.165, 0.047), "slide"))
bolt = kit.box("BoltFace", (0.004, 0.042, 0.028), (0.013, 0.088, 0.044), "steel")
mag_housing = kit.prism("MagHousing", [(0.012, 0.008), (0.078, 0.008), (0.080, -0.028), (0.016, -0.030)], 0.0145, "slide", bevel=0.002)
kit.cut(mag_housing, kit.box("Well", (-0.0105, 0.020, -0.05), (0.0105, 0.072, 0.010), "slide"))
paddle = kit.box("MagRelease", (-0.008, 0.002, -0.034), (0.008, 0.012, -0.026), "steel", bevel=0.001)
lower = kit.prism("TriggerGroup", [(-0.095, 0.008), (0.010, 0.008), (0.010, -0.030), (-0.030, -0.034), (-0.095, -0.030)],
                  0.0175, "polymer", bevel=0.003)
grip = kit.prism("Grip", [(-0.046, -0.032), (-0.080, -0.034), (-0.126, -0.122), (-0.118, -0.136), (-0.084, -0.138),
                          (-0.050, -0.068)], 0.0150, "polymer", bevel=0.005, resolution=3)
for k in range(6):
    z = -0.055 - k * 0.013
    grip = kit.join("Grip", grip, kit.box("Stipple", (-0.0157, -0.083 - (z + 0.055) * 0.5 - 0.006, z), (0.0157, -0.083 - (z + 0.055) * 0.5 + 0.006, z + 0.006), "rubber"))
guard = kit.prism("Guard", [(0.004, -0.032), (0.014, -0.032), (0.012, -0.072), (-0.050, -0.077), (-0.050, -0.068),
                            (0.002, -0.064)], 0.0080, "polymer", bevel=0.002)
pins = [kit.cylinder("Pin", (-HALF - 0.001, y, z), (HALF + 0.001, y, z), 0.0025, "steel", segments=10) for y, z in ((-0.085, -0.012), (0.000, 0.000))]
rear_sight = kit.cylinder("RearDrum", (-0.012, -0.075, 0.076), (0.012, -0.075, 0.076), 0.012, "slide", segments=16)
rear_base = kit.box("RearBase", (-0.012, -0.088, 0.056), (0.012, -0.062, 0.072), "slide", bevel=0.002)
claw = [kit.box("Claw", (-0.011, y - 0.008, 0.058), (0.011, y + 0.008, 0.062), "steel") for y in (-0.040, 0.080)]
receiver = kit.join("Receiver", receiver, bolt, mag_housing, paddle, lower, grip, guard, *pins, rear_sight, rear_base, *claw)

# ---------------------------------------------------------------- fixed stock
stock = kit.prism("Stock", [(-0.095, 0.054), (-0.160, 0.050), (-0.330, 0.048), (-0.345, 0.044), (-0.345, -0.090),
                            (-0.320, -0.094), (-0.200, -0.040), (-0.120, -0.022), (-0.095, -0.020)],
                  0.0185, "polymer", bevel=0.006, resolution=3)
butt = kit.box("ButtPad", (-0.020, -0.356, -0.094), (0.020, -0.344, 0.050), "rubber", bevel=0.004)
stock = kit.join("Stock", stock, butt)

# ---------------------------------------------------------------- suppressor, handguard, cocking tube, front sight
SR = 0.025
suppressor = kit.cylinder("SuppressorTube", (0, 0.230, BORE), (0, MUZZLE - 0.006, BORE), SR, "suppressor", segments=24)
cap = kit.lathe("Cap", [(SR, 0.0), (SR, 0.004), (SR - 0.004, 0.008), (0.0065, 0.008), (0.0065, 0.004), (0.0, 0.004)], "suppressor", segments=24)
cap.data.transform(kit.Matrix.Translation((0, MUZZLE - 0.008, BORE)) @ kit.Matrix.Rotation(math.radians(-90), 4, 'X'))
bore_dark = kit.cylinder("BoreDark", (0, MUZZLE - 0.004, BORE), (0, MUZZLE - 0.003, BORE), 0.0060, "bore", segments=14)
collar = kit.cylinder("Collar", (0, 0.222, BORE), (0, 0.236, BORE), SR + 0.002, "slide", segments=24)
hood = kit.box("FrontHoodBase", (-0.009, MUZZLE - 0.040, BORE + SR - 0.003), (0.009, MUZZLE - 0.020, BORE + SR + 0.022), "slide", bevel=0.002)
kit.cut(hood, kit.cylinder("HoodHole", (0, MUZZLE - 0.045, BORE + SR + 0.012), (0, MUZZLE - 0.015, BORE + SR + 0.012), 0.006, "slide", segments=12))
post = kit.box("FrontPost", (-0.0012, MUZZLE - 0.032, BORE + SR), (0.0012, MUZZLE - 0.028, BORE + SR + 0.012), "steel")
handguard = kit.prism("Handguard", [(0.170, 0.050), (0.235, 0.050), (0.240, 0.044), (0.240, 0.006), (0.235, 0.000), (0.170, 0.000)],
                      0.022, "polymer", bevel=0.006, resolution=3)
for i in range(3):
    kit.cut(handguard, kit.box("Groove", (-0.03, 0.184 + i * 0.016, -0.002), (0.03, 0.190 + i * 0.016, 0.004), "polymer"))
tube = kit.cylinder("CockingTube", (0, 0.170, 0.058), (0, 0.330, 0.058), 0.0095, "slide", segments=14)
tube_cap = kit.cylinder("TubeCap", (0, 0.330, 0.058), (0, 0.338, 0.058), 0.0085, "slide", segments=14)
slot = kit.box("LeverSlot", (-0.0105, 0.250, 0.054), (-0.0085, 0.320, 0.062), "bore")
suppressor = kit.join("Suppressor", suppressor, cap, bore_dark, collar, hood, post, handguard, tube, tube_cap, slot)

# ---------------------------------------------------------------- moving parts
charging = kit.prism("Charging_Handle", [(0.302, 0.054), (0.316, 0.054), (0.316, 0.062), (0.302, 0.062)], 0.004, "steel", bevel=0.001, x=-0.012)
knob = kit.cylinder("Knob", (-0.012, 0.309, 0.058), (-0.034, 0.300, 0.060), 0.0045, "steel", segments=12, cap_radius=0.0065)
charging = kit.join("Charging_Handle", charging, knob)
kit.set_origin(charging, (-0.012, 0.309, 0.058))

# Trigger set 16 mm back from the guard's front: room for the finger in front of it and a
# normal reach from the grip.
TRIGGER_BACK = 0.016
trigger = kit.prism("Trigger", [(y - TRIGGER_BACK, z) for y, z in ((-0.012, -0.032), (-0.004, -0.034), (-0.007, -0.055), (-0.016, -0.060),
                                                                   (-0.015, -0.050), (-0.012, -0.042))], 0.0035, "steel", bevel=0.0010)
kit.set_origin(trigger, (0, -0.010 - TRIGGER_BACK, -0.032))
selector = kit.prism("Selector", [(-0.040, 0.000), (-0.020, 0.004), (-0.022, 0.012), (-0.040, 0.010)], 0.0012, "steel",
                     bevel=0.0004, x=-(0.0175 + 0.0012))
kit.set_origin(selector, (-(0.0175 + 0.0012), -0.032, 0.006))

# Curved 30-round 9 mm magazine: a stack of slightly rotated slices.
mag_parts = []
segments = 8
for i in range(segments):
    t0, t1 = i / segments, (i + 1) / segments
    a0, a1 = math.radians(14) * t0, math.radians(14) * t1
    def pt(t, a, along):
        cy, cz = 0.046 + 0.045 * t * t, 0.004 - 0.200 * t
        return (cy + along * math.cos(a), cz + along * math.sin(a))
    quad = [pt(t0, a0, -0.0245), pt(t0, a0, 0.0245), pt(t1, a1, 0.0245), pt(t1, a1, -0.0245)]
    mag_parts.append(kit.prism("MagSlice", quad, 0.0095, "steel", bevel=0.0006))
base = kit.prism("MagBase", [(0.064, -0.196), (0.118, -0.180), (0.120, -0.190), (0.066, -0.206)], 0.0112, "slide", bevel=0.0015)
rnd = kit.cylinder("Round", (0, 0.030, 0.004), (0, 0.052, 0.004), 0.0049, "brass", segments=12)
tip = kit.cylinder("Tip", (0, 0.052, 0.004), (0, 0.062, 0.004), 0.0049, "brass", segments=12, cap_radius=0.0020)
magazine = kit.join("Magazine", *mag_parts, base, rnd, tip)
kit.set_origin(magazine, (0, 0.046, 0.004))

for part in (receiver, stock, suppressor, charging, trigger, selector, magazine):
    kit.parent(part, root)
kit.empty("Muzzle", (0, MUZZLE, BORE), root)
kit.empty("SlideGrab", (-0.030, 0.302, 0.059), root)
kit.empty("MagWell", (0, 0.092, -0.205), root)
kit.empty("Support", (0, 0.205, 0.000), root)

kit.finish("vr_gun_mp5sd", out_dir, previews=[
    ("left", dict(target=(0, 0.05, -0.02), distance=1.15, azimuth=180, elevation=6)),
    ("right", dict(target=(0, 0.05, -0.02), distance=1.15, azimuth=-30, elevation=18)),
])
