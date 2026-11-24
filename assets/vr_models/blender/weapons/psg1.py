"""PSG1 (H&K PSG1 style semi-automatic sniper rifle), original geometry traced to the side
silhouette of the user's reference photo, scaled to the real 1208 mm length.

Long stamped receiver with a welded-on 6x42 scope, trigger group, anatomical wooden grip with a
palm shelf, shoe trigger, 20-round 7.62 mm magazine, wide slotted handguard, cocking tube with
the lever on the left, heavy barrel, stock with adjustable cheek piece and curved butt pad. The
bolt does not hold open when empty.

Run: blender -b --factory-startup --python psg1.py -- <output dir> [--preview]

Outlines are written in reference-photo pixels (P(x, y)): 1 px = 0.517 mm, butt at x 40, muzzle
at x 2378, bore at y 610.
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

PX = 1.208 / (2378 - 40)
Y0 = -0.4615                   # puts trigger and grip where the hand poses are
BORE, BORE_Y = 0.028, 610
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


def tube(name, x0, x1, y, radius, color="slide", segments=28, side=0.0, cap=None):
    return kit.cylinder(name, V(x0, y, side), V(x1, y, side), radius, color, segments=segments, cap_radius=cap)


def wheel(name, x, y, side0, side1, radius, ribs, color="slide"):
    """Knurled knob across the rifle."""
    out = [rod(name, x, y, side0, side1, radius, color, 32)]
    for k in range(ribs):
        a = 2 * math.pi * k / ribs
        c0, c1 = V(x, y, side0), V(x, y, side1)
        dy, dz = math.cos(a) * radius, math.sin(a) * radius
        out.append(kit.cylinder(name + "Rib", (c0[0], c0[1] + dy, c0[2] + dz), (c1[0], c1[1] + dy, c1[2] + dz), radius * 0.07, color, segments=4))
    return out


curve = kit.curve
RECEIVER, LOWER, STOCK, GUARD = 0.0195, 0.0185, 0.0185, 0.0255

# ---------------------------------------------------------------- receiver (stamped steel) + trigger group
def port_cut(obj):
    """Open the ejection port (right side) in one closed part, before the parts are joined."""
    kit.cut(obj, kit.box("PortCut", V(962, 587, -0.0075), V(1105, 555, 0.0300), "slide"))
    return obj


parts = [port_cut(slab("ReceiverTop", [(571, 600), (571, 568), (588, 548), (606, 541), (1142, 543), (1142, 600)], 0.0150, "slide", bevel=0.0050, resolution=3))]
box = slab("ReceiverBox", [(572, 584), (1142, 584), (1142, 668), (1120, 672), (960, 650), (692, 645), (690, 679), (572, 679)], RECEIVER, "slide", bevel=0.0024)
housing = slab("MagHousing", [(952, 634), (1136, 636), (1134, 670), (1108, 682), (990, 724), (950, 724)], 0.0170, "slide", bevel=0.0016)
port_cut(box)
for obj in (box, housing):
    kit.cut(obj, kit.box("Well", V(994, 740, -0.0124), V(1128, 622, 0.0124), "slide"))
parts += [box, housing]
for side in SIDES:
    # Pressed ribs, side rail, and the housing's triangular panel.
    for y0, y1 in ((598, 609), (630, 636)):
        parts.append(slab("Rib", [(600, y0 + 4), (612, y0), (686, y0), (686, y1), (600, y1)], 0.0009, "slide", bevel=0.0005, x=side * RECEIVER))
    parts.append(slab("SideRail", [(655, 588), (950, 588), (950, 608), (690, 608), (680, 600), (655, 600)], 0.0009, "slide", bevel=0.0005, x=side * RECEIVER))
    parts.append(slab("WellPanel", [(992, 650), (1098, 652), (1096, 670), (1004, 706), (992, 706)], 0.0008, "slide", bevel=0.0005, x=side * 0.0171))
    parts.append(port_cut(slab("TopRail", [(640, 552), (1140, 553), (1140, 566), (640, 566)], 0.0016, "slide", bevel=0.0007, x=side * 0.0148)))
    for x in (620, 671):       # stock pins
        parts.append(rod("StockPin", x, 655, side * (RECEIVER - 0.002), side * (RECEIVER + 0.0014), 0.0068, "slide", 28, cap=0.0060))
        parts.append(rod("StockPinHead", x, 655, side * RECEIVER, side * (RECEIVER + 0.0018), 0.0040, "steel", 20))
        parts.append(rod("StockPinHole", x, 655, side * RECEIVER, side * (RECEIVER + 0.0020), 0.0018, "bore", 6))
    parts.append(rod("GroupPin", 964, 682, side * 0.0150, side * 0.0194, 0.0050, "slide", 24))
    parts.append(rod("GroupPinHole", 964, 682, side * 0.0150, side * 0.0197, 0.0022, "bore", 6))
# Ejection side (right): port with the bolt and its spring, deflector, forward lever.
parts.append(port_cut(slab("PortFrame", [(955, 550), (1112, 550), (1112, 592), (955, 592)], 0.0030, "slide", bevel=0.0008, x=0.0150)))
parts.append(slab("Deflector", [(816, 541), (831, 541), (831, 597), (822, 597), (816, 588)], 0.0035, "slide", bevel=0.0007, x=0.0195))
parts.append(slab("DeflectorBlock", [(831, 544), (890, 544), (912, 556), (912, 574), (831, 574)], 0.0030, "slide", bevel=0.0007, x=0.0165))

group = [(688, 614), (958, 614), (972, 690), (990, 724), (982, 726), (764, 726), (752, 712), (738, 682), (694, 678)]
parts.append(slab("TriggerGroup", group, LOWER, "slide", bevel=0.0022))
for side in SIDES:
    for x0 in (783, 890):
        parts.append(slab("GroupBoss", [(x0, 709), (x0 + 14, 709), (x0 + 14, 720), (x0, 720)], 0.0006, "slide", bevel=0.0003, x=side * LOWER))
    mark = side * (LOWER + 0.0003)
    parts.append(kit.box("MarkWhite", V(807, 666, mark - 0.0003), V(814, 658, mark + 0.0003), "white"))
    parts.append(kit.box("MarkRed", V(801, 684, mark - 0.0003), V(809, 677, mark + 0.0003), "red"))
parts.append(slab("MagCatch", [(962, 722), (978, 722), (972, 748), (962, 752)], 0.0070, "steel", bevel=0.0008))

# Anatomical wooden grip with the palm shelf.
grip = [(694, 674), (740, 676), (754, 700), (768, 722), (818, 724), (812, 762)]
grip += curve((800, 786), (782, 796), (778, 812), 3) + [(780, 830), (766, 850), (758, 884), (640, 872), (648, 846), (674, 806)]
grip += curve((690, 766), (716, 742), (714, 720), 3) + [(706, 700)]
parts.append(slab("Grip", grip, 0.0172, "wood", bevel=0.0048, resolution=3))
for side in SIDES:
    parts.append(rod("GripScrew", 728, 802, side * 0.0150, side * 0.0175, 0.0054, "bore", 20))
shelf = [(566, 892), (574, 874), (592, 851), (640, 853), (762, 876), (786, 886), (770, 916), (700, 921), (572, 904)]
parts.append(slab("PalmShelf", shelf, 0.0300, "rubber", bevel=0.0060, resolution=3))
for side in SIDES:
    parts.append(rod("ShelfScrew", 668, 894, side * 0.0290, side * 0.0303, 0.0050, "bore", 6))
parts.append(slab("GripFoot", [(608, 914), (738, 914), (726, 934), (690, 941), (622, 936)], 0.0170, "wood", bevel=0.0035))
parts.append(kit.tube("TriggerGuard", [V(*p) for p in ((800, 766), (814, 778), (830, 791), (850, 796), (900, 796), (918, 788), (930, 758), (938, 722))], 0.0021, "slide"))
receiver = kit.join("Receiver", *parts)

# ---------------------------------------------------------------- adjustable stock
body = [(118, 578), (440, 592), (500, 598), (544, 590), (576, 572), (576, 682), (532, 686), (470, 726), (408, 756), (394, 780), (391, 842), (376, 849), (118, 863)]
stock_parts = [slab("Stock", body, STOCK, bevel=0.0050, resolution=3)]
cheek = [(132, 574), (142, 562), (428, 562), (447, 576), (446, 592), (416, 622), (402, 704), (386, 720), (186, 720), (164, 704), (148, 672)]
stock_parts.append(slab("CheekPiece", cheek, 0.0260, bevel=0.0060, resolution=3))
butt = [(40, 582), (50, 572), (112, 580), (132, 592), (122, 640), (122, 826), (134, 862), (74, 885), (50, 872), (46, 846), (60, 780), (60, 690), (46, 620)]
stock_parts.append(slab("ButtPad", butt, 0.0215, "rubber", bevel=0.0045, resolution=3))
stock_parts.append(slab("ButtPlate", [(112, 584), (126, 586), (120, 640), (120, 826), (130, 860), (112, 862)], 0.0222, bevel=0.0012))
for k in range(17):
    y = 606 + k * 15
    edge = 47 + (14 * min(1.0, (y - 600) / 90) if y < 780 else 14 * max(0.0, 1 - (y - 780) / 70))
    stock_parts.append(kit.box("PadRib", V(edge - 2.0, y + 5, -0.0150), V(edge + 10, y, 0.0150), "rubber", bevel=0.0004))
for side in SIDES:
    out = side * 0.0260
    stock_parts.append(slab("CheekSlot", curve((314, 632), (322, 612), (331, 632), 4) + curve((331, 664), (322, 688), (314, 664), 4), 0.0010, "bore", bevel=0.0003, x=out - side * 0.0006))
    stock_parts.append(slab("CheekSeam", [(176, 704), (396, 704), (394, 708), (178, 708)], 0.0006, "rubber", bevel=0.0002, x=out))
    for px, py in ((153, 732), (160, 778), (281, 778)):
        stock_parts.append(rod("StockBoltRim", px, py, side * (STOCK - 0.002), side * (STOCK + 0.0008), 0.0060, "rubber", 24))
        stock_parts.append(rod("StockBolt", px, py, side * (STOCK - 0.002), side * (STOCK + 0.0011), 0.0044, "bore" if py == 732 else "steel", 20))
        stock_parts.append(rod("StockBoltHole", px, py, side * (STOCK - 0.002), side * (STOCK + 0.0013), 0.0021, "bore", 6))
stock = kit.join("Stock", *stock_parts)

# ---------------------------------------------------------------- handguard and cocking tube
shell = [(1140, 573), (1788, 569), (1800, 580), (1823, 638), (1814, 653), (1140, 671)]
guard_parts = [slab("Handguard", shell, GUARD, bevel=0.0070, resolution=3)]
for side in SIDES:
    for x0 in (1300, 1394, 1587, 1775):
        y0 = 648 - (x0 - 1300) * 0.026
        guard_parts.append(slab("Slot", curve((x0 - 8, y0 - 6), (x0, y0 - 18), (x0 + 8, y0 - 6), 3) + [(x0 + 4, y0 + 14), (x0 - 10, y0 + 14)], 0.0030, "bore", bevel=0.0004, x=side * (GUARD - 0.0029)))
    for x0 in (1230, 1330, 1430, 1530, 1630, 1730):
        guard_parts.append(slab("GuardRib", [(x0, 586), (x0 + 5, 586), (x0 + 5, 634), (x0, 634)], 0.0006, bevel=0.0003, x=side * GUARD))
    guard_parts.append(rod("GuardScrew", 1172, 655, side * 0.0190, side * 0.0258, 0.0028, "aluminium", 14))
guard_parts += [tube("CockingTube", 1120, 1770, 559, 0.0090), tube("TubeCap", 1764, 1788, 559, 0.0100)]
guard_parts.append(slab("TubeShroud", [(1118, 546), (1276, 546), (1276, 576), (1118, 576)], 0.0120, "slide", bevel=0.0030))
guard_parts.append(rod("TubePin", 1250, 556, -0.0126, 0.0126, 0.0032, "steel", 16))
guard_parts.append(kit.box("LeverSlot", V(1470, 562, -0.0096), V(1665, 553, -0.0070), "bore"))
guard_parts.append(slab("TubeLug", [(1532, 548), (1538, 539), (1578, 537), (1582, 548)], 0.0050, "slide", bevel=0.0010))
handguard = kit.join("Handguard", *guard_parts)

barrel = tube("Barrel", 1780, 2370, BORE_Y, 0.0098, "slide", 32)
crown = tube("Crown", 2370, 2378, BORE_Y, 0.0098, "slide", 32, cap=0.0084)
barrel = kit.join("Barrel", barrel, crown, tube("CrownFace", 2377, 2378.6, BORE_Y, 0.0068, "steel", 24), tube("BoreDark", 2378, 2379.2, BORE_Y, 0.0044, "bore", 20))

# ---------------------------------------------------------------- 6x42 scope
SCOPE_Y = 470
scope_parts = []


def ring(x0, x1, r0, r1=None, color="slide"):
    scope_parts.append(tube("ScopeRing", x0, x1, SCOPE_Y, r0 * PX, color, 36, cap=None if r1 is None else r1 * PX))


# Open rubber eyecup: lips as rings, so the rear lens shows.
for x0, radius in ((466, 45), (474, 42), (484, 38), (500, 38), (516, 38), (531, 37)):
    scope_parts.append(kit.torus("EyecupRing", V(x0, SCOPE_Y), (0, 1, 0), radius * PX, 4.0 * PX, "rubber", segments=36, ring=8))
ring(478, 540, 36, 36, "rubber")
ring(538, 612, 39)
ring(608, 616, 37)
ring(614, 690, 36)
ring(690, 745, 36, 23)
ring(740, 988, 23)
ring(984, 1058, 23, 39)
ring(1056, 1110, 39, 44)
ring(1106, 1192, 50)
ring(1190, 1216, 53)
scope_parts.append(kit.torus("ObjectiveLip", V(1216, SCOPE_Y), (0, 1, 0), 49 * PX, 4.5 * PX, "rubber", segments=40, ring=8))
scope_parts.append(tube("LensFront", 1214, 1217, SCOPE_Y, 46 * PX, "glass", 36))
scope_parts.append(tube("LensRear", 475, 478.5, SCOPE_Y, 30 * PX, "glass", 32))
scope_parts.append(slab("ObjectiveTab", [(1168, 452), (1190, 448), (1190, 496), (1168, 500)], 0.0010, "rubber", bevel=0.0004, x=50 * PX))
# Adjustment block, turrets, side disc and the mount with its clamp screws.
scope_parts.append(slab("ScopeBlock", [(786, 455), (904, 455), (904, 542), (786, 542)], 0.0150, "slide", bevel=0.0020))
for side in SIDES:
    scope_parts.append(rod("BlockDisc", 816, 508, side * 0.0140, side * 0.0158, 0.0140, "slide", 36, cap=0.0134))
scope_parts += wheel("WindageKnob", 890, 455, 0.0120, 0.0250, 0.0138, 28)
scope_parts.append(rod("WindageFace", 890, 455, 0.0240, 0.0256, 0.0110, "slide", 28))
for k in range(8):
    a = 2 * math.pi * k / 8
    c = V(890, 455, 0.0257)
    scope_parts.append(kit.box("WindageMark", (c[0] - 0.0003, c[1] + math.cos(a) * 0.0085 - 0.0005, c[2] + math.sin(a) * 0.0085 - 0.0005), (c[0] + 0.0003, c[1] + math.cos(a) * 0.0085 + 0.0005, c[2] + math.sin(a) * 0.0085 + 0.0005), "white"))
scope_parts.append(kit.cylinder("ElevationBase", V(894, 462), V(894, 440), 0.0125, "slide", segments=32))
scope_parts.append(kit.cylinder("ElevationCap", V(894, 441), V(894, 418), 0.0134, "slide", segments=36, cap_radius=0.0126))
for k in range(24):
    a = 2 * math.pi * k / 24
    c0, c1 = V(894, 432), V(894, 420)
    dx, dy = math.cos(a) * 0.0130, math.sin(a) * 0.0130
    scope_parts.append(kit.cylinder("ElevationRib", (c0[0] + dx, c0[1] + dy, c0[2]), (c1[0] + dx, c1[1] + dy, c1[2]), 0.0008, "steel", segments=4))
for x0, x1, post0, post1 in ((716, 792, 752, 788), (900, 976, 904, 936)):
    scope_parts.append(slab("MountBar", [(x0, 500), (x1, 500), (x1, 516), (x0 + 4, 520), (x0, 514)], 0.0120, "slide", bevel=0.0010))
    scope_parts.append(slab("MountPost", [(post0, 486), (post1, 486), (post1, 547), (post0, 547)], 0.0110, "slide", bevel=0.0010))
    scope_parts.append(tube("MountRing", min(post0, post1) - 2, max(post0, post1) + 2, SCOPE_Y, 26 * PX, "slide", 32))
    middle = x0 + 24 if x0 < 800 else x1 - 24
    for side in SIDES:
        scope_parts.append(rod("MountScrew", middle, 512, side * 0.0110, side * 0.0150, 0.0052, "steel", 6))
scope_parts.append(slab("MountFoot", [(744, 536), (944, 536), (944, 549), (744, 549)], 0.0130, "slide", bevel=0.0010))
scope = kit.join("Scope", *scope_parts)

# ---------------------------------------------------------------- moving parts
# Cocking lever on the left of the tube (kept at the station the hand pose uses).
LEVER_X = (0.385 - Y0) / PX
charging = slab("Charging_Handle", [(LEVER_X - 16, 552), (LEVER_X + 16, 552), (LEVER_X + 16, 565), (LEVER_X - 16, 565)], 0.0050, "steel", bevel=0.0009, x=-0.0110)
arm = kit.cylinder("LeverArm", V(LEVER_X, 558, -0.0130), V(LEVER_X - 8, 556, -0.0400), 0.0045, "slide", segments=16, cap_radius=0.0055)
tip_knob = kit.cylinder("LeverTip", V(LEVER_X - 8, 556, -0.0400), V(LEVER_X - 10, 555, -0.0520), 0.0078, "rubber", segments=20, cap_radius=0.0066)
charging = kit.join("Charging_Handle", charging, arm, tip_knob)
kit.set_origin(charging, V(LEVER_X, 558, -0.0110))

# Bolt behind the ejection port (moves back 75 mm), with its spring along the top.
bolt_parts = [slab("Bolt", [(964, 557), (1103, 557), (1103, 585), (964, 585)], 0.0095, "steel", bevel=0.0016, x=0.0035),
              slab("Extractor", [(1070, 570), (1102, 570), (1102, 577), (1070, 577)], 0.0007, "aluminium", bevel=0.0003, x=0.0132),
              rod("BoltPin", 1052, 573, 0.0110, 0.0134, 0.0030, "slide", 16)]
bolt_parts += [kit.cylinder("Spring", V(970 + k * 6, 567, 0.0130), V(972.5 + k * 6, 560, 0.0130), 0.0007, "aluminium", segments=6) for k in range(14)]
bolt = kit.join("Bolt", *bolt_parts)
kit.set_origin(bolt, V(1103, 571, 0.0))

blade = [(846, 722), (866, 722), (860, 742), (866, 758)] + curve((872, 770), (868, 780), (868, 788), 3) + [(858, 788), (850, 768), (848, 744)]
trigger = kit.join("Trigger", slab("Trigger", blade, 0.0036, "slide", bevel=0.0007),
                   slab("TriggerShoe", [(834, 758), (846, 762), (866, 756), (872, 764), (869, 786), (862, 786), (858, 772), (830, 770)], 0.0075, "slide", bevel=0.0010))
kit.set_origin(trigger, V(854, 724))

selector = [rod("SelectorDisc", 827, 680, side * (LOWER - 0.001), side * (LOWER + 0.0020), 0.0052, "steel", 24) for side in SIDES]
selector += [slab("SelectorSlot", [(820, 678), (834, 678), (834, 682), (820, 682)], 0.0004, "white", bevel=0.0001, x=side * (LOWER + 0.0020)) for side in SIDES]
selector = kit.join("Selector", *selector)
kit.set_origin(selector, V(827, 680))

mag = [(990, 650), (1128, 648), (1134, 700), (1142, 886), (1004, 906), (992, 730)]
magazine = slab("Magazine", mag, 0.0118, "slide", bevel=0.0012)
mag_parts = []
for side in SIDES:
    mag_parts.append(slab("MagRibA", [(1004, 748), (1018, 746), (1030, 888), (1016, 890)], 0.0008, "slide", bevel=0.0004, x=side * 0.0118))
    mag_parts.append(slab("MagRibB", [(1082, 712), (1088, 711), (1098, 884), (1091, 885)], 0.0010, "steel", bevel=0.0004, x=side * 0.0118))
    mag_parts.append(slab("MagRibC", [(1052, 740), (1057, 740), (1068, 880), (1062, 881)], 0.0007, "slide", bevel=0.0003, x=side * 0.0118))
    mag_parts.append(slab("MagRibD", [(1106, 738), (1124, 736), (1132, 870), (1114, 872)], 0.0007, "slide", bevel=0.0004, x=side * 0.0118))
    for x0 in (1004, 1042, 1080):
        y0 = 722 - (x0 - 1000) * 0.30
        mag_parts.append(slab("MagStud", [(x0, y0), (x0 + 30, y0 - 9), (x0 + 16, y0 + 18)], 0.0010, "slide", bevel=0.0005, x=side * 0.0118))
mag_parts.append(slab("MagBase", [(1000, 896), (1144, 878), (1146, 892), (1004, 914), (1000, 912)], 0.0130, "slide", bevel=0.0010))
magazine = kit.join("Magazine", magazine, *mag_parts)
kit.set_origin(magazine, V(1060, 668))

for part in (receiver, stock, handguard, barrel, scope, charging, bolt, trigger, selector, magazine):
    kit.parent(part, root)
kit.empty("Muzzle", V(2378, BORE_Y), root)
kit.empty("SlideGrab", V(LEVER_X - 8, 556, -0.0450), root)
kit.empty("MagWell", V(1074, 902), root)
kit.empty("Support", V((0.330 - Y0) / PX, 662), root)
kit.empty("ScopeEye", V(462, SCOPE_Y), root)

kit.finish("vr_gun_psg1", out_dir, previews=[
    ("left", dict(target=(0, 0.16, 0.0), distance=1.75, azimuth=180, elevation=4)),
    ("right", dict(target=(0, 0.16, 0.0), distance=1.75, azimuth=-12, elevation=10)),
    ("scope", dict(target=V(800, 560), distance=0.55, azimuth=-40, elevation=18)),
])
