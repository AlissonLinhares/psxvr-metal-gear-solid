"""SOCOM pistol (H&K Mk23 Mod 0 style), modelled from scratch from public real-world dimensions.

Run:  blender -b --factory-startup --python socom_mk23.py -- <output dir>

Real reference dimensions (manufacturer data): overall length ~245 mm, barrel 149 mm,
height ~150 mm, width ~39 mm, 12-round .45 ACP double-stack magazine; KAC suppressor
~35 mm diameter; LAM under the dust cover. Geometry here is original (simple bevelled
profiles), only the proportions follow those numbers.

Moving parts are separate objects with their pivot at the real pivot:
  Slide (moves back along +Z in Godot), Magazine (removable), Trigger (pin),
  Hammer (pin), SlideStop, Safety, Decocker, MagRelease, Suppressor, LAM.
Empties mark points for the game: Muzzle, MuzzleSuppressed, SlideGrab, MagWell,
EjectionPort, LaserOrigin.

The grip is placed where the godot-nxr Glock grip was, so the existing pistol hand
poses (vr_hand_poses_pistol.tres) still fit.
"""
import math
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import vr_model_kit as kit  # noqa: E402

out_dir = kit.out_dir_from_args(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "build"))

kit.reset()

# Reference frame: u = metres forward from the slide's rear face, w = metres up from the
# slide's underside. R / S0 put the grip on the Glock grip of the old stand-in model.
R, S0 = -0.084, 0.022
GRIP_ANGLE = 17.0
SLIDE_LEN, SLIDE_H, SLIDE_HALF = 0.212, 0.032, 0.0145
FRAME_HALF = 0.0145
GRIP_HALF = 0.0145
BORE_W = 0.019             # bore axis above slide underside
BARREL_TIP = 0.222         # barrel protrudes ~10 mm (threaded Mk23 barrel)


def P(u, w):
    return (R + u, S0 + w)


def PS(points):
    return [P(u, w) for u, w in points]


def V(u, w, x=0.0):
    return (x, R + u, S0 + w)


root = kit.empty("SOCOM", (0, 0, 0), size=0.05)

# ---------------------------------------------------------------- frame (polymer)
frame_outline = PS([
    (-0.016, -0.004),   # beavertail tip
    (-0.012, 0.001),
    (-0.002, 0.003),
    (0.208, 0.003),     # dust cover top front
    (0.210, -0.016),    # dust cover front
    (0.124, -0.018),
    (0.127, -0.050),    # squared trigger guard front (finger hook)
    (0.120, -0.057),
    (0.062, -0.058),
    (0.049, -0.051),    # front strap top
    (0.044, -0.064),
    (0.040, -0.080),    # finger swell
    (0.036, -0.094),
    (0.030, -0.113),    # grip bottom front
    (-0.031, -0.113),   # grip bottom rear
    (0.000, -0.014),    # back strap up to the beavertail
    (-0.009, -0.010),
])
guard_hole = PS([
    (0.057, -0.023), (0.116, -0.023), (0.118, -0.046), (0.111, -0.050),
    (0.066, -0.050), (0.055, -0.041),
])
frame = kit.prism("Frame", frame_outline, FRAME_HALF, "polymer", holes=[guard_hole], bevel=0.0022)


# Magazine axis: downwards and back by the grip angle.
ang = math.radians(GRIP_ANGLE)
MAG_TOP = (0.032, -0.002)
MAG_LEN, MAG_DEPTH, MAG_HALF = 0.110, 0.032, 0.0110
down = (-math.sin(ang), -math.cos(ang))
fwd = (math.cos(ang), -math.sin(ang))


def mag_point(along, across):
    return (MAG_TOP[0] + down[0] * along + fwd[0] * across, MAG_TOP[1] + down[1] * along + fwd[1] * across)


# Empty magazine well (so an ejected magazine leaves a real hole).
well = kit.prism("WellCut", PS([mag_point(0.030, -MAG_DEPTH / 2 - 0.001), mag_point(0.030, MAG_DEPTH / 2 + 0.001),
                                 mag_point(0.150, MAG_DEPTH / 2 + 0.001), mag_point(0.150, -MAG_DEPTH / 2 - 0.001)]),
                 MAG_HALF + 0.001, "polymer", bevel=0.0)
kit.cut(frame, well)

# Grip texture panels: shallow raised stippled-look pads (just slightly proud of the grip).
for side in (-1, 1):
    pad = kit.prism("GripPad", PS([(0.002, -0.026), (0.040, -0.060), (0.030, -0.106), (-0.025, -0.106)]),
                    0.0010, "rubber", bevel=0.0006, x=side * (GRIP_HALF + 0.0006))
    frame = kit.join("Frame", frame, pad)

# Steel inserts: barrel hood (seen through the ejection port), rails, pins.
barrel = kit.cylinder("BarrelTube", V(0.150, BORE_W), V(BARREL_TIP, BORE_W), 0.0078, "steel", segments=20)
thread = kit.cylinder("BarrelThread", V(BARREL_TIP - 0.012, BORE_W), V(BARREL_TIP, BORE_W), 0.0072, "steel", segments=20)
oring = kit.cylinder("ORing", V(0.212, BORE_W), V(0.2145, BORE_W), 0.0081, "rubber", segments=20)
hood = kit.box("BarrelHood", V(0.084, 0.010, -0.0078), V(0.146, 0.028, 0.0078), "steel", bevel=0.0012)
bore = kit.cylinder("BoreCut", V(BARREL_TIP - 0.030, BORE_W), V(BARREL_TIP + 0.002, BORE_W), 0.0057, "bore")
kit.cut(barrel, bore)
barrel = kit.join("Barrel", barrel, thread, oring, hood)
bore_disc = kit.cylinder("BoreDark", V(BARREL_TIP - 0.020, BORE_W), V(BARREL_TIP - 0.019, BORE_W), 0.0056, "bore")
barrel = kit.join("Barrel", barrel, bore_disc)
pins = []
for u, w in ((0.072, -0.012), (0.004, -0.004), (0.010, -0.010)):
    pins.append(kit.cylinder("Pin", V(u, w, -FRAME_HALF - 0.0006), V(u, w, FRAME_HALF + 0.0006), 0.0018, "steel", segments=10))
frame = kit.join("Frame", frame, *pins)

# ---------------------------------------------------------------- slide
slide = kit.prism("Slide", PS([(0.0, 0.0), (SLIDE_LEN, 0.0), (SLIDE_LEN, 0.026), (SLIDE_LEN - 0.004, SLIDE_H),
                                (0.006, SLIDE_H), (0.0, SLIDE_H - 0.004)]), SLIDE_HALF, "slide", bevel=0.0025)
cutters = []
# Rear cocking serrations, both sides.
for i in range(8):
    u = 0.008 + i * 0.0042
    for side in (-1, 1):
        cutters.append(kit.box("Serr", V(u, 0.004, side * SLIDE_HALF - 0.0012), V(u + 0.0016, 0.027, side * SLIDE_HALF + 0.004), "slide"))
# Ejection port (right side, top).
cutters.append(kit.box("Port", V(0.090, 0.012, 0.0), V(0.142, SLIDE_H + 0.01, SLIDE_HALF + 0.01), "slide"))
# Muzzle opening in the slide front.
cutters.append(kit.cylinder("SlideBore", V(SLIDE_LEN - 0.02, BORE_W), V(SLIDE_LEN + 0.01, BORE_W), 0.0082, "slide"))
kit.cut(slide, *cutters)
# Sights: rear notch sight with two dots, front blade with one dot (3-dot).
rear = kit.box("RearSight", V(0.004, SLIDE_H - 0.001, -0.011), V(0.015, SLIDE_H + 0.0065, 0.011), "steel", bevel=0.0008)
kit.cut(rear, kit.box("Notch", V(0.0, SLIDE_H + 0.003, -0.0018), V(0.02, SLIDE_H + 0.01, 0.0018), "steel"))
front = kit.box("FrontSight", V(SLIDE_LEN - 0.012, SLIDE_H - 0.001, -0.0018), V(SLIDE_LEN - 0.006, SLIDE_H + 0.0065, 0.0018), "steel", bevel=0.0005)
dots = [kit.box("Dot", V(0.0038, SLIDE_H + 0.0035, x - 0.0012), V(0.0042, SLIDE_H + 0.0057, x + 0.0012), "dot") for x in (-0.0065, 0.0065)]
dots.append(kit.box("Dot", V(SLIDE_LEN - 0.0124, SLIDE_H + 0.0035, -0.0012), V(SLIDE_LEN - 0.0118, SLIDE_H + 0.0057, 0.0012), "dot"))
extractor = kit.box("Extractor", V(0.070, 0.016, SLIDE_HALF - 0.0004), V(0.088, 0.020, SLIDE_HALF + 0.0006), "steel")
slide = kit.join("Slide", slide, rear, front, extractor, *dots)
kit.set_origin(slide, V(0.0, 0.0))

# ---------------------------------------------------------------- small moving parts
trigger = kit.prism("Trigger", PS([(0.069, -0.012), (0.077, -0.014), (0.082, -0.026), (0.083, -0.042),
                                   (0.079, -0.046), (0.076, -0.034), (0.071, -0.022)]), 0.0035, "steel", bevel=0.0012)
kit.set_origin(trigger, V(0.072, -0.012))

hammer = kit.prism("Hammer", PS([(-0.002, -0.009), (0.005, -0.005), (0.002, 0.010), (-0.005, 0.017),
                                 (-0.013, 0.017), (-0.011, 0.012), (-0.004, 0.009)]), 0.0042, "steel", bevel=0.0010)
kit.set_origin(hammer, V(0.004, -0.004))

slide_stop = kit.prism("SlideStop", PS([(0.070, -0.004), (0.098, -0.001), (0.100, 0.003), (0.074, 0.002)]),
                       0.0011, "steel", bevel=0.0004, x=-(FRAME_HALF + 0.0012))
slide_stop = kit.join("SlideStop", slide_stop,
                      kit.cylinder("StopPin", V(0.074, -0.001, -FRAME_HALF - 0.002), V(0.074, -0.001, FRAME_HALF + 0.0008), 0.0022, "steel", segments=10))
kit.set_origin(slide_stop, V(0.074, -0.001))

safety = []
for side in (-1, 1):
    safety.append(kit.prism("SafetyLever", PS([(0.002, -0.006), (0.016, -0.004), (0.024, -0.009), (0.016, -0.014), (0.004, -0.013)]),
                            0.0012, "steel", bevel=0.0005, x=side * (GRIP_HALF + 0.0006)))
safety = kit.join("Safety", *safety)
kit.set_origin(safety, V(0.010, -0.010))

decocker = kit.prism("Decocker", PS([(0.034, -0.007), (0.050, -0.004), (0.054, -0.011), (0.040, -0.014)]),
                     0.0012, "steel", bevel=0.0005, x=-(FRAME_HALF + 0.0016))
kit.set_origin(decocker, V(0.036, -0.010))

mag_release = kit.prism("MagRelease", PS([(0.050, -0.052), (0.064, -0.054), (0.066, -0.060), (0.052, -0.060)]),
                        0.0075, "steel", bevel=0.0010)
kit.set_origin(mag_release, V(0.058, -0.054))

# ---------------------------------------------------------------- magazine
mag_body = kit.prism("MagBody", PS([mag_point(0.0, -MAG_DEPTH / 2), mag_point(0.0, MAG_DEPTH / 2 - 0.006),
                                     mag_point(0.004, MAG_DEPTH / 2), mag_point(MAG_LEN, MAG_DEPTH / 2),
                                     mag_point(MAG_LEN, -MAG_DEPTH / 2)]), MAG_HALF, "steel", bevel=0.0010)
mag_base = kit.prism("MagBase", PS([mag_point(MAG_LEN - 0.002, -MAG_DEPTH / 2 - 0.003), mag_point(MAG_LEN - 0.002, MAG_DEPTH / 2 + 0.003),
                                     mag_point(MAG_LEN + 0.008, MAG_DEPTH / 2 + 0.002), mag_point(MAG_LEN + 0.008, -MAG_DEPTH / 2 - 0.002)]),
                     MAG_HALF + 0.0025, "polymer", bevel=0.0018)
# Top round (.45 ACP, 11.5 mm case, ~32 mm long) lying in the feed lips.
top_a = P(*mag_point(-0.004, -MAG_DEPTH / 2 + 0.003))
top_b = P(*mag_point(-0.004, MAG_DEPTH / 2 - 0.008))
case = kit.cylinder("Round", (0, *top_a), (0, *top_b), 0.0057, "brass", segments=14)
bullet = kit.cylinder("Bullet", (0, *top_b), (0, top_b[0] + 0.008, top_b[1]), 0.0057, "steel", segments=14, cap_radius=0.0035)
magazine = kit.join("Magazine", mag_body, mag_base, case, bullet)
kit.set_origin(magazine, (0, *P(*mag_point(0.0, 0.0))))

# ---------------------------------------------------------------- attachments
SUP_LEN, SUP_R = 0.170, 0.0175
suppressor = kit.cylinder("Suppressor", V(BARREL_TIP - 0.008, BORE_W), V(BARREL_TIP - 0.008 + SUP_LEN, BORE_W), SUP_R, "suppressor", segments=24)
sup_cap = kit.cylinder("SupCap", V(BARREL_TIP - 0.008 + SUP_LEN, BORE_W), V(BARREL_TIP - 0.004 + SUP_LEN, BORE_W), SUP_R - 0.0015, "suppressor", segments=24)
sup_hole = kit.cylinder("SupHole", V(BARREL_TIP + SUP_LEN - 0.03, BORE_W), V(BARREL_TIP + SUP_LEN + 0.01, BORE_W), 0.0062, "bore")
suppressor = kit.join("Suppressor", suppressor, sup_cap)
kit.cut(suppressor, sup_hole)
sup_dark = kit.cylinder("SupDark", V(BARREL_TIP + SUP_LEN - 0.02, BORE_W), V(BARREL_TIP + SUP_LEN - 0.019, BORE_W), 0.0061, "bore")
suppressor = kit.join("Suppressor", suppressor, sup_dark)
kit.set_origin(suppressor, V(BARREL_TIP - 0.008, BORE_W))

lam = kit.prism("LAM", PS([(0.128, -0.016), (0.206, -0.016), (0.209, -0.022), (0.206, -0.044), (0.140, -0.044), (0.128, -0.030)]),
                0.0170, "lam", bevel=0.0035, resolution=3)
lens = kit.cylinder("LamLens", V(0.205, -0.024, 0.006), V(0.2095, -0.024, 0.006), 0.0042, "lens", segments=14)
lens2 = kit.cylinder("LamLight", V(0.205, -0.036, -0.004), V(0.2095, -0.036, -0.004), 0.0060, "dot", segments=14)
toggle = kit.box("LamSwitch", V(0.125, -0.040, -0.006), V(0.131, -0.032, 0.006), "rubber", bevel=0.001)
lam = kit.join("LAM", lam, lens, lens2, toggle)
kit.set_origin(lam, V(0.128, -0.016))

# ---------------------------------------------------------------- hierarchy + markers
for part in (frame, barrel, slide, trigger, hammer, slide_stop, safety, decocker, mag_release, magazine, suppressor, lam):
    kit.parent(part, root)
kit.empty("Muzzle", V(BARREL_TIP, BORE_W), root)
kit.empty("MuzzleSuppressed", V(BARREL_TIP - 0.004 + SUP_LEN, BORE_W), root)
kit.empty("SlideGrab", V(0.024, 0.020), root)
kit.empty("MagWell", (0, *P(*mag_point(MAG_LEN, 0.0))), root)
kit.empty("EjectionPort", V(0.116, 0.026, SLIDE_HALF), root)
kit.empty("LaserOrigin", V(0.2095, -0.024, 0.006), root)

images = kit.palette_images("vr_gun_socom", out_dir)
kit.assign_material(kit.palette_material("socom_palette", images))
kit.report()

import bpy  # noqa: E402
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(out_dir, "vr_gun_socom.blend"))
kit.export_glb(os.path.join(out_dir, "vr_gun_socom.glb"))

if "--preview" in sys.argv:
    kit.render_preview(os.path.join(out_dir, "vr_gun_socom_preview_left.png"), target=(0, 0.0, -0.01), distance=0.62, azimuth=180, elevation=8)
    kit.render_preview(os.path.join(out_dir, "vr_gun_socom_preview_right.png"), target=(0, 0.02, -0.01), distance=0.62, azimuth=-25, elevation=18)
print("SOCOM_DONE")
