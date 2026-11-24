"""Stinger (FIM-92 style) man-portable missile system, original geometry traced to the side view of
the user's reference photo, scaled to the real 1.52 m launch tube.

Bare weapon only, as the player asked: no IFF antenna, IFF box, cable or carrying strap. Launch
tube with front window and flared rear, reusable gripstock near the front (handguard block,
trigger, safety, uncage bar), battery/coolant unit (BCU) under it and the sight on the left.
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


def slab(name, points, half, color="olive", bevel=0.0015, x=0.0, holes=(), resolution=2):
    return kit.prism(name, kit.inset(PS(points), bevel), half, color, bevel=bevel, x=x, resolution=resolution,
                     holes=[kit.inset(PS(hole), -bevel) for hole in holes])


def rod(name, x, y, side0, side1, radius, color="steel", segments=20, cap=None):
    return kit.cylinder(name, V(x, y, side0), V(x, y, side1), radius, color, segments=segments, cap_radius=cap)


def ring(name, x0, x1, radius, color="olive", cap=None, segments=48):
    """Solid band of the tube between two pixel stations (front to rear)."""
    return kit.cylinder(name, T(x0), T(x1), radius, color, segments=segments, cap_radius=cap)


def hoop(name, x, radius, minor, color="olive"):
    return kit.torus(name, T(x), (0, 1, 0), radius, minor, color, segments=48, ring=8)


curve = kit.curve

# ---------------------------------------------------------------- launch tube (open at the front)
tube = [ring("TubeBody", 60, 690, TR)]
# Forward section: reinforced sleeve with its ribs.
tube += [ring("Sleeve", 92, 236, TR + 0.0030), ring("SleeveLipA", 92, 98, TR + 0.0050), ring("SleeveLipB", 230, 238, TR + 0.0050)]
tube += [ring("SleeveRib", x, x + 3, TR + 0.0042) for x in (118, 160, 196)]
# Front: neck, knurled ring, cap with the infrared window.
tube += [ring("Neck", 60, 94, TR + 0.0006), ring("NeckRing", 70, 78, TR + 0.0040, "polymer"), ring("FrontCap", 30, 62, TR + 0.0060, "polymer"),
         ring("CapBand", 46, 50, TR + 0.0070, "steel"), ring("CapLip", 58, 63, TR + 0.0075, "polymer")]
for k in range(24):
    a = 2 * math.pi * k / 24
    dx, dz = math.cos(a) * (TR + 0.0060), math.sin(a) * (TR + 0.0060)
    tube.append(kit.cylinder("CapRib", T(44, dx, dz), T(33, dx, dz), 0.0011, "polymer", segments=4))
# Bands along the rear half, seam line and hanger lugs (no strap).
for x in (298, 362, 490, 546, 612):
    tube += [ring("Band", x, x + 5, TR + 0.0022), ring("BandEdge", x + 1.5, x + 3.5, TR + 0.0032, "slide")]
tube += [ring("BandDark", 640, 652, TR + 0.0014, "slide"), ring("YellowBand", 386, 389, TR + 0.0008, "warning")]
tube.append(kit.box("Conduit", (-0.0050, T(640)[1], TZ - TR - 0.0040), (0.0050, T(310)[1], TZ - TR + 0.0020), "olive", bevel=0.0015))
for x in (345, 628):
    tube.append(kit.box("Lug", (-0.0090, T(x + 8)[1], TZ - TR - 0.0090), (0.0090, T(x)[1], TZ - TR + 0.0020), "slide", bevel=0.0020))
# Flared rear end with the blowout disk.
tube += [ring("RearNeck", 660, 684, TR, cap=TR + 0.0060), ring("Flare", 676, 690, TR + 0.0060, "polymer", cap=0.0640), ring("RearRing", 688, 718, 0.0670, "polymer"),
         ring("RearBevel", 718, 725, 0.0670, "polymer", cap=0.0600), ring("RearGrooveA", 696, 698, 0.0680, "slide"), ring("RearGrooveB", 708, 710, 0.0680, "slide"),
         ring("BlowoutDisk", 725, 725.6, 0.0440, "slide"), hoop("BlowoutRim", 725, 0.0460, 0.0030, "steel")]
# Bore: every band the missile passes through is hollowed out, then lined in black.
BORE, BORE_END = 0.0395, T(28)[1] - 0.860


def bore(part):
    """Cut the bore through a part."""
    kit.cut(part, kit.cylinder("BoreCut", (0, T(28)[1] + 0.050, TZ), (0, BORE_END, TZ), BORE, "bore", segments=48))
    kit._smooth(part)
    return part


for part in tube:
    if part.name.split(".")[0] in ("TubeBody", "Sleeve", "SleeveLipA", "SleeveLipB", "SleeveRib", "Neck", "NeckRing", "FrontCap", "CapBand", "CapLip", "Band", "BandEdge", "YellowBand"):
        bore(part)
lining = kit.lathe("BoreLining", [(BORE - 0.0003, 0.0), (0.0, 0.0)], "bore", segments=48)
lining.data.transform(kit.Matrix.Translation((0, BORE_END + 0.0005, TZ)) @ kit.Matrix.Rotation(math.radians(-90), 4, "X"))
tube += [lining, hoop("MouthRim", 29.4, (BORE + TR + 0.0060) / 2, (TR + 0.0060 - BORE) / 2, "polymer"), hoop("MouthEdge", 28.2, BORE + 0.0026, 0.0016, "steel")]

# ---------------------------------------------------------------- missile (reloadable part)
MR, TIP, TAIL = 0.0375, T(44)[1], T(44)[1] - 0.800


def lathe_y(name, profile, y, color, segments=40):
    """Lathe along +Y: profile = [(radius, distance forward of y), ...]."""
    obj = kit.lathe(name, profile, color, segments=segments)
    obj.data.transform(kit.Matrix.Translation((0, y, TZ)) @ kit.Matrix.Rotation(math.radians(-90), 4, "X"))
    return obj


def mring(name, y0, y1, radius, color="olive", cap=None, segments=40):
    return kit.cylinder(name, (0, y0, TZ), (0, y1, TZ), radius, color, segments=segments, cap_radius=cap)


missile = [mring("Body", TAIL + 0.090, TIP - 0.090, MR),
           mring("Boat", TAIL + 0.030, TAIL + 0.090, MR * 0.84, "steel", cap=MR),
           lathe_y("Nozzle", [(MR * 0.45, 0.034), (MR * 0.66, 0.0), (MR * 0.74, 0.0), (MR * 0.74, 0.034)], TAIL, "slide"),
           mring("NozzleDark", TAIL + 0.0300, TAIL + 0.0290, MR * 0.45, "bore"),
           # Guidance section, then the rounded seeker window.
           lathe_y("Ogive", [(MR, 0.0), (MR * 0.96, 0.020), (MR * 0.84, 0.042), (MR * 0.66, 0.062), (MR * 0.60, 0.066), (0.0, 0.066)], TIP - 0.090, "slide"),
           lathe_y("Seeker", [(MR * 0.56, 0.0), (MR * 0.53, 0.009), (MR * 0.40, 0.018), (MR * 0.20, 0.0230), (0.0, 0.0242)], TIP - 0.0242, "glass"),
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
# Cradle: hoops that hold the tube.
for x in (103, 108, 222, 227, 285, 290):
    parts.append(hoop("Hoop", x, TR + 0.0062, 0.0030))
for x in (105, 225, 287):
    parts.append(kit.box("Latch", (TR + 0.0050, T(x + 5)[1], TZ - 0.0110), (TR + 0.0140, T(x - 5)[1], TZ + 0.0110), "steel", bevel=0.0015))
    parts.append(kit.cylinder("LatchPin", (TR + 0.0110, T(x + 6)[1], TZ - 0.0060), (TR + 0.0110, T(x - 6)[1], TZ - 0.0060), 0.0026, "slide", segments=12))
# Handguard block under the tube, with its recessed pads.
block = [(66, 139), (178, 141), (186, 141), (240, 141), (240, 160), (226, 178), (184, 188), (74, 182), (66, 174)]
parts.append(bore(slab("Handguard", block, 0.0285, bevel=0.0045, resolution=3)))
parts.append(bore(slab("Saddle", [(92, 128), (240, 130), (240, 146), (92, 146)], 0.0330, bevel=0.0040, resolution=2)))
for side in SIDES:
    parts.append(slab("Pad", [(104, 147), (110, 142), (174, 142), (178, 147), (178, 162), (174, 165), (108, 165), (104, 161)], 0.0020, "rubber", bevel=0.0012, x=side * 0.0284))
    parts.append(slab("PadFrame", [(100, 143), (106, 138), (178, 138), (182, 144), (182, 166), (177, 169), (106, 169), (100, 164)], 0.0010, bevel=0.0008, x=side * 0.0284))
    for k in range(6):
        parts.append(slab("PadRib", [(112 + k * 11, 146), (116 + k * 11, 146), (116 + k * 11, 162), (112 + k * 11, 162)], 0.0010, "rubber", bevel=0.0004, x=side * 0.0303))
    parts.append(slab("SidePlate", [(188, 145), (232, 145), (234, 160), (222, 173), (190, 180)], 0.0010, bevel=0.0007, x=side * 0.0285))
    parts.append(slab("LowRail", [(74, 172), (182, 177), (182, 182), (76, 178)], 0.0012, bevel=0.0007, x=side * 0.0284))
    for x, y in ((84, 148), (84, 166), (196, 150), (226, 152), (196, 172)):
        parts.append(rod("Screw", x, y, side * 0.0270, side * 0.0302, 0.0034, "steel", 14))
parts.append(slab("FrontPlate", [(64, 146), (68, 142), (68, 174), (64, 170)], 0.0220, "slide", bevel=0.0010))
parts.append(slab("BcuSocket", [(184, 182), (226, 178), (226, 190), (184, 192)], 0.0300, "slide", bevel=0.0030))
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
# Desiccant / humidity indicator cylinder on the left of the tube.
desiccant = [kit.cylinder("Desiccant", T(196, -TR - 0.0150, 0.0240), T(128, -TR - 0.0150, 0.0240), 0.0125, "olive", segments=28),
             kit.cylinder("DesiccantCap", T(202, -TR - 0.0150, 0.0240), T(194, -TR - 0.0150, 0.0240), 0.0140, "slide", segments=28),
             kit.cylinder("DesiccantWindow", T(126, -TR - 0.0150, 0.0240), T(129, -TR - 0.0150, 0.0240), 0.0080, "glass", segments=24),
             kit.cylinder("DesiccantRim", T(128, -TR - 0.0150, 0.0240), T(134, -TR - 0.0150, 0.0240), 0.0138, "slide", segments=28)]
for x in (142, 184):
    desiccant.append(kit.box("DesiccantClip", (-TR - 0.0180, T(x + 4)[1], TZ + 0.0100), (-TR + 0.0060, T(x)[1], TZ + 0.0300), "olive", bevel=0.0020))
parts += desiccant
# Sight on the left: side rail, front range ring with its reticle, rear peep with rubber cup.
SX, SUP = -0.0800, 0.0620          # sight line: left of and above the tube axis
FRONT_X, REAR_X = 206, 300
parts.append(kit.box("SightBracket", (SX - 0.0080, T(262)[1], TZ + 0.0180), (-TR + 0.0060, T(238)[1], TZ + 0.0330), "slide", bevel=0.0030))
parts.append(kit.box("SightRail", (SX - 0.0070, T(REAR_X + 2)[1], TZ + 0.0240), (SX + 0.0070, T(FRONT_X - 4)[1], TZ + 0.0360), "slide", bevel=0.0025))
parts.append(kit.box("SightPod", (SX - 0.0110, T(282)[1], TZ + 0.0200), (SX + 0.0110, T(244)[1], TZ + 0.0400), "polymer", bevel=0.0035))
for x in (250, 276):
    parts.append(kit.cylinder("PodScrew", T(x, SX - 0.0105, 0.0300), T(x, SX - 0.0125, 0.0300), 0.0030, "steel", segments=12))
parts.append(kit.box("FrontPost", (SX - 0.0040, T(FRONT_X + 3)[1], TZ + 0.0340), (SX + 0.0040, T(FRONT_X - 3)[1], TZ + SUP - 0.0200), "slide", bevel=0.0010))
parts.append(kit.torus("RangeRing", T(FRONT_X, SX, SUP), (0, 1, 0), 0.0210, 0.0022, "slide", segments=40, ring=8))
parts.append(kit.torus("RangeInner", T(FRONT_X, SX, SUP), (0, 1, 0), 0.0070, 0.0006, "lens", segments=28, ring=6))
for dx, dz in ((1, 0), (0, 1)):
    for sign in SIDES:
        a, b = T(FRONT_X, SX + sign * dx * 0.0070, SUP + sign * dz * 0.0070), T(FRONT_X, SX + sign * dx * 0.0205, SUP + sign * dz * 0.0205)
        parts.append(kit.cylinder("Reticle", a, b, 0.0006, "lens", segments=6))
parts.append(kit.box("RearPost", (SX - 0.0040, T(REAR_X)[1], TZ + 0.0340), (SX + 0.0040, T(REAR_X - 5)[1], TZ + SUP - 0.0110), "slide", bevel=0.0010))
parts.append(kit.torus("RearPeep", T(REAR_X - 2, SX, SUP), (0, 1, 0), 0.0110, 0.0024, "polymer", segments=32, ring=8))
parts.append(kit.torus("RearCup", T(REAR_X + 1, SX, SUP), (0, 1, 0), 0.0126, 0.0026, "rubber", segments=32, ring=8))
parts[0].name = "Tube"
gripstock = kit.join("Gripstock", *parts)

# ---------------------------------------------------------------- moving parts
# Battery / coolant unit: flange, neck with ribs, wide knurled base.
bcu_y = T(205)[1]
top = V(205, 190)[2]
profile = [(0.0, 0.0), (0.0260, 0.0), (0.0260, -0.006), (0.0230, -0.010), (0.0230, -0.048), (0.0300, -0.056), (0.0300, -0.094), (0.0270, -0.100), (0.0, -0.100)]
bcu = kit.lathe("BCU", profile, "polymer", segments=36)
bcu.data.transform(kit.Matrix.Translation((0, bcu_y, top)))
bcu_parts = [kit.torus("BcuRing", (0, bcu_y, top - z), (0, 0, 1), 0.0230, 0.0016, "slide", segments=32, ring=6) for z in (0.018, 0.028, 0.038)]
for k in range(28):
    a = 2 * math.pi * k / 28
    dx, dy = math.cos(a) * 0.0300, math.sin(a) * 0.0300
    bcu_parts.append(kit.cylinder("BcuRib", (dx, bcu_y + dy, top - 0.060), (dx, bcu_y + dy, top - 0.090), 0.0013, "polymer", segments=4))
bcu_parts.append(kit.cylinder("BcuBand", (0, bcu_y, top - 0.0500), (0, bcu_y, top - 0.0530), 0.0268, "warning", segments=32, cap_radius=0.0280))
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
kit.empty("SightEye", T(REAR_X + 10, SX, SUP), root)

kit.finish("vr_gun_stinger", out_dir, previews=[
    ("left", dict(target=(0, -0.31, 0.02), distance=2.2, azimuth=180, elevation=4)),
    ("right", dict(target=(0, -0.31, 0.02), distance=2.2, azimuth=-20, elevation=14)),
    ("front", dict(target=(0, 0.08, 0.02), distance=0.95, azimuth=140, elevation=14)),
    ("mouth", dict(target=T(40), distance=0.45, azimuth=115, elevation=14)),
    ("aim", dict(target=T(FRONT_X, SX, SUP), distance=0.50, azimuth=-90, elevation=0)),
])
