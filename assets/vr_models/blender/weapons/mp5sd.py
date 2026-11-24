"""MP5 SD (H&K MP5SD2 style integrally suppressed submachine gun), original geometry traced to the
side silhouette of the user's reference photo (an MP5A2, scaled to its real 680 mm length). In
the game it replaces the FA-MAS on VERY EASY.

The SD keeps the photo's frame (receiver, trigger group, grip, stock, magazine, sights, cocking
tube) and has a ribbed handguard and the integral suppressor in front. VARIANT "A2" builds the
photo's own front (tapered handguard, bare barrel) instead.
The roller bolt does not hold open on an empty magazine.

Run: blender -b --factory-startup --python mp5sd.py -- <output dir> [--preview] [--a2]

Outlines are written in reference-photo pixels (P(x, y)): 1 px = 0.552 mm, butt at x 23, muzzle
at x 1254, bore at y 367. Placed so grip and trigger sit where the hand poses are.
Parts: Receiver, Stock, Suppressor, Charging_Handle (left, moves back), Magazine, Trigger,
Selector. Markers: Muzzle, SlideGrab, MagWell, Support, SightEye.
"""
import math
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import vr_model_kit as kit  # noqa: E402

out_dir = kit.out_dir_from_args(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "build"))
VARIANT = "A2" if "--a2" in sys.argv else "SD"
kit.reset()
root = kit.empty("MP5SD", size=0.1)

PX = 0.680 / (1254 - 23)
Y0 = -0.3974
BORE, BORE_Y = 0.034, 367
SIDES = (-1, 1)


def P(x, y):
    return (Y0 + x * PX, BORE + (BORE_Y - y) * PX)


def PS(points):
    return [P(x, y) for x, y in points]


def V(x, y, side=0.0):
    py, pz = P(x, y)
    return (side, py, pz)


def slab(name, points, half, color="polymer", bevel=0.0012, x=0.0, resolution=2):
    """prism() (pixel outline) whose finished outline is exactly `points`."""
    return kit.prism(name, kit.inset(PS(points), bevel), half, color, bevel=bevel, x=x, resolution=resolution)


def rod(name, x, y, side0, side1, radius, color="steel", segments=20, cap=None):
    return kit.cylinder(name, V(x, y, side0), V(x, y, side1), radius, color, segments=segments, cap_radius=cap)


def tube(name, x0, x1, y, radius, color="slide", segments=24, side=0.0, cap=None):
    return kit.cylinder(name, V(x0, y, side), V(x1, y, side), radius, color, segments=segments, cap_radius=cap)


curve = kit.curve
RECEIVER, LOWER, STOCK = 0.0160, 0.0170, 0.0190
SIGHT_Y = 277

# ---------------------------------------------------------------- receiver (stamped) + trigger group
def port_cut(obj):
    """Open the ejection port (right side) in one closed part, before the parts are joined."""
    kit.cut(obj, kit.box("PortCut", V(735, 356, -0.0060), V(803, 322, 0.0300), "slide"))
    return obj


parts = [port_cut(slab("ReceiverTop", [(516, 338), (516, 318), (531, 304), (862, 303), (862, 338)], 0.0120, "slide", bevel=0.0045, resolution=3))]
box = slab("ReceiverBox", [(516, 332), (864, 332), (864, 426), (852, 420), (846, 404), (540, 404), (516, 396)], RECEIVER, "slide", bevel=0.0024)
well = slab("MagHousing", [(772, 398), (852, 400), (846, 462), (792, 483), (776, 476)], 0.0150, "slide", bevel=0.0016)
port_cut(box)
for obj in (box, well):
    kit.cut(obj, kit.box("Well", V(782, 500, -0.0104), V(844, 380, 0.0104), "slide"))
parts += [box, well]
for side in SIDES:
    # Pressed ribs of the stamping, the weld rail and its claw-mount pads.
    for x0, x1, y0, y1 in ((548, 800, 365, 370), (548, 800, 379, 384)):
        parts.append(slab("Rib", [(x0, y0), (x1, y0), (x1, y1), (x0, y1)], 0.0008, "slide", bevel=0.0004, x=side * RECEIVER))
    parts.append(slab("SideStep", [(808, 345), (850, 345), (858, 352), (858, 398), (808, 398)], 0.0008, "slide", bevel=0.0005, x=side * RECEIVER))
    parts.append(port_cut(slab("WeldRail", [(588, 318), (950, 316), (950, 332), (588, 333)], 0.0016, "slide", bevel=0.0007, x=side * 0.0122)))
    for x0, x1 in ((690, 732), (822, 866)):
        parts.append(slab("ClawPad", [(x0, 321), (x1, 320), (x1, 334), (x0, 335)], 0.0016, "slide", bevel=0.0007, x=side * 0.0146))
    parts.append(slab("WellPanel", [(788, 412), (832, 412), (838, 455), (796, 470), (784, 462)], 0.0007, "slide", bevel=0.0004, x=side * 0.0151))
    parts.append(rod("Rivet", 836, 371, side * (RECEIVER - 0.001), side * (RECEIVER + 0.0008), 0.0042, "slide", 20))
for x0, x1 in ((690, 726), (560, 575), (820, 838)):
    parts.append(slab("TopLug", [(x0, 298), (x1, 298), (x1, 308), (x0, 308)], 0.0060, "slide", bevel=0.0006))
# Frame around the ejection port (right); the bolt is its own part.
for x0, x1, y0, y1 in ((731, 807, 356, 360), (731, 735, 334, 360), (803, 807, 334, 360)):
    parts.append(slab("PortFrame", [(x0, y0), (x1, y0), (x1, y1), (x0, y1)], 0.0010, "slide", bevel=0.0003, x=RECEIVER - 0.0002))

group = [(510, 403), (762, 406), (760, 428), (748, 462), (736, 487), (622, 487), (560, 484), (548, 462), (540, 446), (510, 440)]
parts.append(slab("TriggerGroup", group, LOWER, bevel=0.0024))
for side in SIDES:
    parts.append(slab("GroupPanel", [(520, 411), (752, 413), (750, 428), (738, 462), (730, 479), (630, 479), (566, 476), (556, 456), (520, 432)], 0.0007, bevel=0.0004, x=side * LOWER))
    # Fire-mode pictograms as plain coloured bars, white and red.
    x = side * (LOWER + 0.0006)
    parts.append(kit.box("MarkWhite", V(634, 476, x - 0.0003), V(648, 470, x + 0.0003), "white"))
    parts.append(kit.box("MarkRed", V(660, 460, x - 0.0003), V(676, 453, x + 0.0003), "red"))
    for k in range(4):
        parts.append(kit.box("MarkRed", V(600 + k * 26, 418, x - 0.0003), V(616 + k * 26, 412, x + 0.0003), "red"))
    for px, py, r in ((764, 441, 0.0050), (764, 471, 0.0045)):
        parts.append(rod("Pin", px, py, side * 0.0120, side * (RECEIVER + 0.0012), r, "slide", 20))
        parts.append(rod("PinHead", px, py, side * 0.0120, side * (RECEIVER + 0.0018), r * 0.55, "steel", 16))
parts.append(slab("PinPlate", [(754, 402), (780, 402), (780, 484), (752, 484)], 0.0150, "slide", bevel=0.0010))
# Pistol grip: raked back, smooth, with a flared front lip at the base.
grip = [(548, 462), (624, 462), (624, 490)] + curve((623, 515), (621, 532), (606, 553), 3) + [(584, 600), (571, 630), (569, 656), (552, 655), (478, 608), (520, 545)] + curve((540, 515), (550, 498), (550, 480), 2)
parts.append(slab("Grip", grip, 0.0150, bevel=0.0045, resolution=3))
guard = [(749, 484), (725, 545)] + curve((721, 554), (712, 554), (704, 554), 3) + [(645, 554), (604, 547), (610, 538), (646, 546), (704, 546)] + curve((710, 546), (714, 545), (716, 541), 3) + [(737, 484)]
parts.append(slab("Guard", guard, 0.0075, bevel=0.0014))
parts.append(slab("MagRelease", [(756, 482), (770, 482), (766, 500), (759, 514), (754, 510), (758, 498)], 0.0070, "steel", bevel=0.0007))
# Rear diopter sight: rotary drum between two protective ears on a low base. The drum is
# hollow; its aperture is a real hole on the line to the front post.
parts.append(slab("SightBase", [(524, 320), (592, 320), (592, 307), (584, 303), (532, 303), (524, 309)], 0.0134, "slide", bevel=0.0010))
ear = [(526, 310), (528, 288)] + curve((530, 271), (546, 269), (556, 276), 5) + [(562, 290), (584, 296), (588, 310)]
for side in SIDES:
    parts.append(slab("SightEar", ear, 0.0013, "slide", bevel=0.0006, x=side * 0.0120))
    parts.append(rod("EarScrew", 540, 298, side * 0.0125, side * 0.0146, 0.0042, "steel", 18))
    parts.append(rod("EarScrewSlot", 540, 298, side * 0.0140, side * 0.0148, 0.0018, "bore", 6))
DRUM_X, DRUM_TILT = 570, 5    # drum centre; pixels its top leans backwards
drum_low, drum_top = V(DRUM_X + DRUM_TILT, 306), V(DRUM_X - DRUM_TILT, 266)
drum = kit.cylinder("RearDrum", drum_low, drum_top, 0.0098, "slide", segments=36)
hollow = kit.cylinder("DrumHollow", V(DRUM_X + 3, 296), V(DRUM_X - DRUM_TILT - 1, 252), 0.0072, "bore", segments=28)
holes = [kit.cylinder("Aperture", V(DRUM_X - 30, SIGHT_Y), V(DRUM_X + 30, SIGHT_Y), 0.0034, "bore", segments=20),
         kit.cylinder("SideAperture", V(DRUM_X, 279, -0.02), V(DRUM_X, 279, 0.02), 0.0022, "bore", segments=16)]
kit.cut(drum, hollow)
kit.cut(drum, *holes)
parts.append(drum)
# Grip ring with ribs under the apertures, and a bright rim around the one in use.
axis = tuple(b - a for a, b in zip(drum_low, drum_top))
parts.append(kit.cylinder("DrumRing", tuple(a + d * 0.18 for a, d in zip(drum_low, axis)), tuple(a + d * 0.40 for a, d in zip(drum_low, axis)), 0.0104, "slide", segments=36))
for k in range(18):
    a = 2 * math.pi * k / 18
    off = (math.cos(a) * 0.0104, math.sin(a) * 0.0104, 0.0)
    parts.append(kit.cylinder("DrumRib", tuple(p0 + d * 0.18 + o for p0, d, o in zip(drum_low, axis, off)), tuple(p0 + d * 0.42 + o for p0, d, o in zip(drum_low, axis, off)), 0.0008, "slide", segments=4))
length = math.sqrt(sum(d * d for d in axis))
back = (0.0, -axis[2] / length, axis[1] / length)      # out of the drum, towards the eye
hit = (V(DRUM_X, SIGHT_Y)[2] - drum_low[2]) / axis[2]
centre = tuple(a + d * hit + n * 0.0098 for a, d, n in zip(drum_low, axis, back))
parts.append(kit.torus("ApertureRim", centre, back, 0.0040, 0.0006, "steel", segments=24, ring=6))
# Closed cap with its screw.
parts.append(kit.cylinder("DrumCap", tuple(a + d * 0.94 for a, d in zip(drum_low, axis)), tuple(a + d * 1.06 for a, d in zip(drum_low, axis)), 0.0100, "slide", segments=36, cap_radius=0.0086))
parts.append(kit.cylinder("DrumScrew", tuple(a + d * 1.02 for a, d in zip(drum_low, axis)), tuple(a + d * 1.10 for a, d in zip(drum_low, axis)), 0.0042, "steel", segments=20))
parts.append(kit.cylinder("DrumScrewSlot", tuple(a + d * 1.08 for a, d in zip(drum_low, axis)), tuple(a + d * 1.105 for a, d in zip(drum_low, axis)), 0.0018, "bore", segments=6))
receiver = kit.join("Receiver", *parts)

# ---------------------------------------------------------------- fixed stock
# The front tongue overlaps the receiver's rear.
stock = [(543, 404), (543, 340), (519, 330), (519, 304), (486, 294), (462, 306)]
stock += curve((405, 342), (385, 357), (340, 358), 4) + [(120, 364), (40, 363), (25, 372), (30, 450), (38, 562), (74, 566), (110, 554), (365, 441)]
stock += [(400, 433), (440, 443), (512, 443), (512, 404)]
stock_parts = [slab("Stock", stock, STOCK, bevel=0.0048, resolution=3)]
stock_parts.append(slab("ButtPad", [(24, 367), (42, 363), (48, 450), (56, 566), (40, 567), (29, 450)], STOCK + 0.0006, "rubber", bevel=0.0020))
for side in SIDES:
    for x in (133, 207):
        stock_parts.append(rod("StockScrewRim", x, 439, side * (STOCK - 0.002), side * (STOCK + 0.0006), 0.0066, "rubber", 24))
        stock_parts.append(rod("StockScrew", x, 439, side * (STOCK - 0.002), side * (STOCK + 0.0011), 0.0050, "aluminium", 20))
        stock_parts.append(rod("StockScrewHex", x, 439, side * (STOCK - 0.002), side * (STOCK + 0.0013), 0.0024, "bore", 6))
    stock_parts.append(rod("StockPin", 487, 420, side * (STOCK - 0.002), side * (STOCK + 0.0008), 0.0050, "rubber", 20))
    stock_parts.append(rod("StockPinHole", 487, 420, side * (STOCK - 0.002), side * (STOCK + 0.0010), 0.0030, "bore", 16))
stock = kit.join("Stock", *stock_parts)

# ---------------------------------------------------------------- cocking tube, front sight
front = [tube("CockingTube", 850, 1135, 318, 0.0078), tube("TubeEnd", 1128, 1160, 318, 0.0068), tube("TubeNut", 1156, 1194, 318, 0.0088)]
front.append(kit.box("LeverSlot", V(925, 320, -0.0082), V(1050, 312, -0.0060), "bore"))
front.append(slab("SightTower", [(1160, 340), (1160, 304), (1166, 296), (1188, 296), (1194, 306), (1194, 340)], 0.0075, "slide", bevel=0.0014))
front.append(kit.torus("SightHood", V(1176, SIGHT_Y), (0, 1, 0), 0.0122, 0.0022, "slide", segments=32, ring=8))
for x in (1170, 1182):
    front.append(kit.torus("SightHoodRim", V(x, SIGHT_Y), (0, 1, 0), 0.0122, 0.0020, "slide", segments=32, ring=8))
front.append(slab("SightPost", [(1173, 300), (1174, SIGHT_Y), (1177, SIGHT_Y), (1178, 300)], 0.0011, "steel", bevel=0.0003))
front.append(slab("BarrelLug", [(1162, 338), (1192, 338), (1192, 384), (1186, 389), (1163, 389)], 0.0090, "slide", bevel=0.0012))
front.append(slab("GuardBracket", [(1118, 345), (1132, 337), (1160, 337), (1160, 362), (1140, 364), (1124, 356)], 0.0150 if VARIANT == "A2" else 0.0100, "slide", bevel=0.0010))

# ---------------------------------------------------------------- handguard + muzzle
if VARIANT == "A2":
    MUZZLE_X = 1254
    front.append(slab("Handguard", [(863, 337), (1158, 335), (1160, 394), (1000, 412), (880, 428), (863, 424)], 0.0195, bevel=0.0060, resolution=3))
    for side in SIDES:
        front.append(rod("GuardPin", 1144, 348, side * 0.0150, side * 0.0178, 0.0042, "steel", 16))
    front += [tube("Barrel", 1150, 1200, BORE_Y, 0.0080), tube("Lugs", 1198, 1222, BORE_Y, 0.0088, "steel", cap=0.0072), tube("Muzzle", 1220, 1250, BORE_Y, 0.0062, "steel"), tube("MuzzleRim", 1248, 1254, BORE_Y, 0.0070, "steel")]
    front.append(tube("BoreDark", 1253.6, 1254.4, BORE_Y, 0.0045, "bore"))
else:
    MUZZLE_X = (0.405 - Y0) / PX
    SR = 0.0200
    front.append(slab("Handguard", [(863, 340), (1148, 340), (1158, 348), (1158, 418), (1148, 428), (876, 428), (863, 420)], 0.0215, bevel=0.0075, resolution=3))
    for k in range(8):
        x = 890 + k * 32
        for side in SIDES:
            front.append(slab("GuardRib", [(x, 362), (x + 14, 362), (x + 14, 408), (x, 408)], 0.0010, "rubber", bevel=0.0006, x=side * 0.0214))
        front.append(kit.box("GuardRibUnder", V(x, 430, -0.0120), V(x + 14, 426, 0.0120), "rubber", bevel=0.0006))
    front += [tube("SuppressorTube", 1140, MUZZLE_X - 8, BORE_Y, SR, "suppressor", 36), tube("Collar", 1156, 1176, BORE_Y, SR + 0.0016, "slide", 36),
              tube("SupBandA", MUZZLE_X - 40, MUZZLE_X - 34, BORE_Y, SR + 0.0007, "suppressor", 36), tube("SupBandB", MUZZLE_X - 30, MUZZLE_X - 24, BORE_Y, SR + 0.0007, "suppressor", 36),
              tube("SupCap", MUZZLE_X - 8, MUZZLE_X, BORE_Y, SR, "suppressor", 36, cap=SR - 0.0030), tube("SupFace", MUZZLE_X - 1, MUZZLE_X + 0.8, BORE_Y, 0.0105, "slide", 28)]
    front.append(tube("BoreDark", MUZZLE_X, MUZZLE_X + 1.4, BORE_Y, 0.0060, "bore", 20))
suppressor = kit.join("Suppressor", *front)

# ---------------------------------------------------------------- moving parts
charging = slab("Charging_Handle", [(1014, 313), (1042, 313), (1042, 323), (1014, 323)], 0.0035, "steel", bevel=0.0008, x=-0.0095)
knob = kit.cylinder("Knob", V(1028, 317, -0.0100), V(1024, 303, -0.0260), 0.0042, "slide", segments=16, cap_radius=0.0060)
tip_knob = kit.cylinder("KnobTip", V(1024, 303, -0.0260), V(1023, 300, -0.0300), 0.0072, "slide", segments=20, cap_radius=0.0060)
charging = kit.join("Charging_Handle", charging, knob, tip_knob)
kit.set_origin(charging, V(1028, 317, -0.0095))

# Bolt behind the ejection port (moves back 40 mm).
bolt = kit.join("Bolt", slab("Bolt", [(737, 325), (801, 325), (801, 353), (737, 353)], 0.0070, "steel", bevel=0.0016, x=0.0032),
                *[slab("BoltGroove", [(742 + k * 8, 331), (745 + k * 8, 331), (745 + k * 8, 347), (742 + k * 8, 347)], 0.0005, "slide", bevel=0.0002, x=0.0102) for k in range(4)],
                slab("Extractor", [(778, 336), (800, 336), (800, 342), (778, 342)], 0.0007, "aluminium", bevel=0.0003, x=0.0103))
kit.set_origin(bolt, V(801, 339, 0.0))

blade = [(650, 484), (669, 484)] + curve((664, 500), (660, 522), (674, 540), 5) + curve((668, 541), (654, 528), (653, 500), 5)
trigger = slab("Trigger", blade, 0.0036, "steel", bevel=0.0007)
kit.set_origin(trigger, V(660, 486))

lever = [(603, 415), (618, 416), (640, 423)] + curve((652, 428), (656, 442), (646, 455), 4) + curve((636, 462), (624, 455), (621, 444), 4) + [(612, 428)]
selector = [slab("SelectorLever", lever, 0.0014, "polymer", bevel=0.0006, x=side * (LOWER + 0.0018)) for side in SIDES]
selector += [kit.box("SelectorMark", V(636, 455, side * (LOWER + 0.0031) - 0.0002), V(638.5, 444, side * (LOWER + 0.0031) + 0.0002), "white") for side in SIDES]
selector = kit.join("Selector", *selector)
kit.set_origin(selector, V(637, 443))

# Curved 30-round magazine (a little longer than on the photo, for the hand that holds it).
left = [(782, 392), (788, 470), (798, 530), (812, 585), (832, 635), (858, 688), (896, 758)]
right = [(839, 392), (845, 470), (856, 530), (871, 583), (891, 633), (913, 676), (943, 730)]
magazine = slab("Magazine", left + right[::-1], 0.0098, "slide", bevel=0.0012)
mag_parts = []


def across(i, t):
    return tuple(a + (b - a) * t for a, b in zip(left[i], right[i]))


for side in SIDES:
    for t0, t1, proud in ((0.06, 0.16, 0.0006), (0.66, 0.72, 0.0006), (0.84, 0.92, 0.0006)):
        strip = [across(i, t0) for i in range(1, 7)] + [across(i, t1) for i in range(6, 0, -1)]
        mag_parts.append(slab("MagStrip", strip, 0.0007, "slide", bevel=0.0003, x=side * 0.0099))
base = [(893, 752), (940, 724), (947, 733), (946, 737), (900, 764), (896, 763)]
mag_parts.append(slab("MagBase", base, 0.0112, "slide", bevel=0.0009))
magazine = kit.join("Magazine", magazine, *mag_parts)
kit.set_origin(magazine, V(812, 400))

for part in (receiver, stock, suppressor, charging, bolt, trigger, selector, magazine):
    kit.parent(part, root)
kit.empty("Muzzle", V(MUZZLE_X, BORE_Y), root)
kit.empty("SlideGrab", V(1025, 303, -0.0260), root)
kit.empty("MagWell", V(921, 748), root)
kit.empty("Support", (0, 0.205, 0.000), root)
kit.empty("SightEye", V(500, SIGHT_Y), root)

kit.finish("vr_gun_mp5sd", out_dir, previews=[
    ("left", dict(target=(0, 0.0, -0.02), distance=1.15, azimuth=180, elevation=4)),
    ("right", dict(target=(0, 0.0, -0.02), distance=1.15, azimuth=-12, elevation=10)),
    ("sight", dict(target=V(565, 290), distance=0.16, azimuth=-60, elevation=22)),
    ("aim", dict(target=V(1176, SIGHT_Y), distance=0.62, azimuth=-90, elevation=0)),
])
