"""FA-MAS (FAMAS F1 style bullpup), original geometry traced to the side silhouette of the real
rifle (the user's reference photo, scaled to the real 757 mm length).

Real reference: overall length 757 mm, 25-round 5.56 mm magazine behind the pistol grip, long
carry handle from the front pillar to the receiver, cocking lever inside the handle window,
scalloped handguard, small trigger guard, rubber cheek
rest, ribbed butt pad. The bolt does not hold open on an empty magazine.

Run: blender -b --factory-startup --python famas_f1.py -- <output dir> [--preview]

Outlines are written in reference-photo pixels (P(x, y)): 1 px = 0.665 mm, muzzle at x 22,
bore at y 258. The rifle is placed so grip, trigger and magazine sit where the hand poses are.
Parts: Body, Handguard, Barrel, CarryHandle, Charging_Handle (moves back), Magazine,
Trigger, Selector. Markers: Muzzle, SlideGrab, MagWell, Support, SightEye.
"""
import math
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import vr_model_kit as kit  # noqa: E402

out_dir = kit.out_dir_from_args(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "build"))
kit.reset()
root = kit.empty("FAMAS", size=0.1)

PX = 0.757 / (1160 - 22)       # metres per reference pixel
X0 = 0.3305                    # forward position of pixel x 0: grip front strap / trigger under the hand
BORE = 0.020
BORE_Y = 258


def P(x, y):
    return (X0 - x * PX, BORE + (BORE_Y - y) * PX)


def PS(points):
    return [P(x, y) for x, y in points]


def V(x, y, side=0.0):
    py, pz = P(x, y)
    return (side, py, pz)


def slab(name, points, half, color="polymer", bevel=0.0015, x=0.0, holes=(), resolution=2):
    """prism() (pixel outline) whose finished outline is exactly `points`."""
    return kit.prism(name, kit.inset(PS(points), bevel), half, color, bevel=bevel, x=x, resolution=resolution,
                     holes=[kit.inset(PS(hole), -bevel) for hole in holes])


def rod(name, x, y, side0, side1, radius, color="steel", segments=20, cap=None):
    """Cylinder across the rifle (along X)."""
    return kit.cylinder(name, V(x, y, side0), V(x, y, side1), radius, color, segments=segments, cap_radius=cap)


def tube(name, x0, x1, y, radius, color="steel", segments=24, side=0.0, cap=None, y1=None):
    """Cylinder along the rifle."""
    return kit.cylinder(name, V(x0, y, side), V(x1, y if y1 is None else y1, side), radius, color, segments=segments, cap_radius=cap)


curve = kit.curve
SIDES = (-1, 1)
RECEIVER, STOCK, HANDLE = 0.0215, 0.0235, 0.0125

# ---------------------------------------------------------------- receiver + stock
body_parts = []


def well_cut(obj):
    """Open the magazine well in one closed part (before the parts are joined)."""
    kit.cut(obj, kit.box("Well", V(908, 400, -0.0118), V(812, 272, 0.0118), "polymer"))
    return obj


receiver = [(244, 246), (756, 246), (775, 262), (800, 262), (800, 345), (796, 368), (790, 381), (778, 383), (784, 368), (781, 347)]
receiver += curve((768, 312), (745, 300), (715, 301)) + [(690, 305), (672, 318), (520, 318), (520, 284), (262, 284), (244, 264)]
body_parts.append(slab("Body", receiver, RECEIVER, bevel=0.0030))
# Bolt housing under the carry handle.
body_parts.append(slab("Housing", [(276, 216), (703, 216), (703, 250), (276, 250)], 0.0180, bevel=0.0035))
# Stock: cheek line, raised butt, bottom rising towards the magazine.
stock = [(757, 209), (950, 212), (958, 221), (1002, 221), (1020, 195), (1140, 191), (1148, 198), (1148, 378), (1112, 379), (1078, 362), (960, 327), (922, 312), (800, 312), (770, 300), (757, 284)]
stock_slab = well_cut(slab("Stock", stock, STOCK, bevel=0.0040, resolution=3))
kit.cut(stock_slab, kit.box("PortCut", V(901, 292, -0.0045), V(823, 270, 0.0300), "polymer"))
body_parts.append(stock_slab)
body_parts.append(slab("CheekRest", [(773, 209), (778, 203), (942, 203), (949, 212), (949, 216), (773, 216)], STOCK - 0.0010, "rubber", bevel=0.0015))
body_parts.append(slab("ButtPad", [(1146, 196), (1156, 204), (1161, 250), (1150, 376), (1146, 378)], STOCK - 0.0005, "rubber", bevel=0.0015))
for k in range(9):
    y = 215 + k * 17
    edge = 1157.5 + (3.0 if y < 250 else 3.0 - (y - 250) * 0.085)
    body_parts.append(kit.box("PadRib", V(edge, y + 4, -0.019), V(edge - 6, y, 0.019), "rubber", bevel=0.0004))
for side in SIDES:
    # Moulded stock panels: lower step, upper step, seam in front of the butt pad.
    body_parts.append(slab("StockStep", [(990, 329), (1135, 348), (1135, 372), (1113, 374), (1079, 357)], 0.0012, bevel=0.0007, x=side * (STOCK + 0.0002)))
    body_parts.append(slab("StockRaise", [(1012, 226), (1028, 203), (1132, 199), (1132, 222), (1060, 226)], 0.0010, bevel=0.0006, x=side * (STOCK + 0.0002)))
    body_parts.append(slab("StockPanel", [(795, 224), (948, 226), (952, 238), (940, 252), (918, 262), (795, 262)], 0.0010, bevel=0.0006, x=side * (STOCK + 0.0002)))
    body_parts.append(slab("SlitFrame", [(1114, 258), (1136, 254), (1132, 322), (1110, 326)], 0.0010, bevel=0.0005, x=side * (STOCK + 0.0002)))
    body_parts.append(slab("Slit", [(1120, 266), (1130, 264), (1126, 312), (1116, 314)], 0.0012, "bore", bevel=0.0002, x=side * (STOCK + 0.0003)))
    # Ejection port cover over the magazine.
    if side < 0:
        body_parts.append(slab("PortCover", [(822, 268), (902, 268), (902, 296), (822, 296)], 0.0010, bevel=0.0005, x=side * (STOCK + 0.0002)))
    else:       # open ejection port: a raised frame around the cut
        for x0, x1, y0, y1 in ((819, 905, 266, 270), (819, 905, 292, 296), (819, 823, 266, 296), (901, 905, 266, 296)):
            body_parts.append(slab("PortFrame", [(x0, y0), (x1, y0), (x1, y1), (x0, y1)], 0.0010, bevel=0.0003, x=STOCK + 0.0002))
    # Take-down pins with collars: handle pin, big rear pin, stock pin.
    for x, y, r, s in ((720, 213, 0.0085, 0.0155), (798, 299, 0.0115, STOCK), (1026, 214, 0.0035, STOCK)):
        body_parts.append(rod("PinCollar", x, y, side * (s - 0.004), side * (s + 0.0018), r, "polymer", 28, cap=r * 0.93))
        body_parts.append(rod("PinHead", x, y, side * s, side * (s + 0.0024), r * 0.62, "steel", 24))
        if r > 0.004: body_parts.append(rod("PinHole", x, y, side * s, side * (s + 0.0026), r * 0.28, "bore", 6))
    # Receiver seams and the step along the handguard.
    body_parts.append(slab("SeamBar", [(250, 250), (735, 252), (735, 257), (250, 256)], 0.0006, bevel=0.0003, x=side * (RECEIVER + 0.0002)))
    body_parts.append(slab("SidePlate", [(586, 266), (722, 268), (738, 288), (700, 292), (676, 308), (586, 308)], 0.0008, bevel=0.0005, x=side * (RECEIVER + 0.0002)))
body_parts.append(slab("SelectorBase", [(968, 322), (1018, 334), (1018, 351), (968, 347)], 0.0120, bevel=0.0010))
# Magazine catch / collar behind and in front of the well.
body_parts.append(well_cut(slab("MagCatch", [(845, 305), (876, 305), (876, 317), (845, 317)], STOCK + 0.0012, "steel", bevel=0.0006)))
body_parts.append(slab("WellLip", [(806, 308), (812, 318), (812, 324), (800, 324), (800, 308)], 0.0150, bevel=0.0008))
# Pistol grip: raked back, finger grooves in front, palm swell, flared base.
grip = [(612, 318), (678, 312), (692, 340), (710, 378), (718, 410), (716, 432), (706, 449), (690, 462), (664, 464), (655, 455)]
grip += curve((652, 447), (662, 440), (652, 431), 3) + curve((645, 424), (655, 416), (643, 407), 3) + curve((637, 399), (648, 391), (636, 382), 3) + [(630, 366), (622, 345), (611, 330)]
body_parts.append(slab("Grip", grip, 0.0140, bevel=0.0045, resolution=3))
body_parts.append(slab("PalmSwell", [(664, 345), (688, 345), (706, 385), (711, 415), (704, 436), (684, 446), (672, 430), (666, 390)], 0.0160, bevel=0.0060, resolution=3))
for k in range(8):
    y = 358 + k * 10
    shift = (y - 358) * 0.22
    for side in SIDES:
        body_parts.append(kit.box("GripRib", V(686 + shift * 0.9, y + 3.5, side * 0.0160 - 0.0005), V(676 + shift, y, side * 0.0160 + 0.0005), "rubber", bevel=0.0003))
# Trigger housing and the small steel guard loop.
body_parts.append(slab("TriggerHousing", [(524, 312), (620, 312), (612, 324), (532, 324)], 0.0130, bevel=0.0010))
guard = [(518, 320), (514, 336), (520, 354), (534, 365), (560, 369), (586, 367), (600, 356), (607, 338), (614, 324)]
body_parts.append(kit.tube("TriggerGuard", [V(x, y) for x, y in guard], 0.0026, "steel"))
# No safety blade inside the guard: in front of the trigger it read as a second trigger.
# Side of the bolt housing: long moulded panel and its seam (no bipod, the player asked for the bare rifle).
for side in SIDES:
    body_parts.append(slab("HousingPanel", [(286, 223), (690, 223), (690, 240), (286, 240)], 0.0010, bevel=0.0006, x=side * 0.0182))
# Black rail the cocking lever slides on, along the handle window (the real one has a spring
# there; a plain rail is enough). Narrower than the lever block, which rides over it.
body_parts.append(slab("LeverRail", [(286, 211.5), (696, 211.5), (696, 217), (286, 217)], 0.0045, "bore", bevel=0.0006))
body = kit.join("Body", *body_parts)

# ---------------------------------------------------------------- handguard
# A narrower core carries the rail; the outer shell has the scalloped lower edge.
shell = [(243, 279), (520, 266), (580, 264), (580, 270), (528, 288), (512, 316), (500, 318)]
for x in (458, 412, 366, 320, 276):
    shell += [(x + 26, 316)] + curve((x + 14, 300), (x + 8, 291), (x + 2, 300), 3) + [(x - 8, 316)]
shell += [(258, 310), (243, 291)]
handguard = slab("Handguard", shell, 0.0228, bevel=0.0022)
parts = [slab("HandguardCore", [(248, 270), (520, 262), (520, 316), (270, 316), (250, 294)], 0.0192, bevel=0.0025)]
parts.append(slab("Rail", [(313, 314), (445, 314), (441, 321), (317, 321)], 0.0080, "steel", bevel=0.0006))
for k in range(9):
    x = 319 + k * 14
    parts.append(kit.box("RailTooth", V(x + 8, 327, -0.0105), V(x, 320, 0.0105), "steel", bevel=0.0006))
for side in SIDES:
    parts.append(rod("HandguardPin", 418, 294, side * 0.0190, side * 0.0246, 0.0076, "steel", 28, cap=0.0066))
    parts.append(slab("ShellLine", [(256, 284), (500, 273), (500, 276), (256, 287)], 0.0005, bevel=0.0002, x=side * 0.0229))
handguard = kit.join("Handguard", handguard, *parts)

# ---------------------------------------------------------------- barrel and flash hider
barrel_parts = [tube("Barrel", 260, 140, BORE_Y, 0.0064)]
for k in range(13):
    x = 152 + k * 7
    barrel_parts.append(kit.torus("BarrelRib", V(x, BORE_Y), (0, 1, 0), 0.0064, 0.0013, "steel", segments=20, ring=6))
barrel_parts += [tube("Collar", 150, 124, BORE_Y, 0.0118, segments=28), tube("CollarRing", 144, 136, BORE_Y, 0.0136, segments=28),
                 rod("CollarLug", 137, 240, -0.0030, 0.0030, 0.0024, segments=12)]
barrel_parts += [tube("Sleeve", 126, 72, BORE_Y, 0.0092), tube("SleeveRingA", 116, 108, BORE_Y, 0.0108), tube("SleeveRingB", 102, 94, BORE_Y, 0.0108), tube("SleeveRingC", 88, 80, BORE_Y, 0.0108)]
hider = tube("FlashHider", 76, 22, BORE_Y, 0.0104, segments=24)
bore_cut = kit.cylinder("Bore", V(60, BORE_Y), V(10, BORE_Y), 0.0062, "bore", segments=20)
slots = []
for i in range(6):
    a = i * math.pi / 3 + math.pi / 6
    y, z = math.cos(a), math.sin(a)
    c0, c1 = V(64, BORE_Y), V(34, BORE_Y)
    slots.append(kit.cylinder("Slot", (y * 0.0105, c0[1], c0[2] + z * 0.0105), (y * 0.0105, c1[1], c1[2] + z * 0.0105), 0.0027, "bore", segments=10))
kit.cut(hider, bore_cut, *slots)
barrel = kit.join("Barrel", *barrel_parts, hider, kit.cylinder("BoreDark", V(59, BORE_Y), V(58, BORE_Y), 0.0061, "bore", segments=20))

# ---------------------------------------------------------------- carry handle (a channel with the sights inside)
FLOOR = 143                    # channel floor
SIGHT_Y = 136                  # sight line, parallel to the bore
outer = [(229, 168), (231, 152), (240, FLOOR), (754, FLOOR), (757, 160), (757, 250), (262, 250), (246, 266), (236, 258), (229, 246)]
window = curve((279, 178), (280, 158), (300, 157), 4) + curve((672, 152), (690, 151), (694, 168), 4) + [(702, 212), (702, 222), (279, 222)]
carry = slab("CarryHandle", outer, HANDLE, bevel=0.0012, holes=[window])
wall = [(229, 168)] + curve((229, 150), (231, 131), (258, 131), 5) + [(720, 116)] + curve((742, 115), (753, 120), (755, 140), 4) + [(755, 160), (700, 152), (300, 157), (280, 168)]
carry_parts = [slab("HandleWall", wall, 0.0034, bevel=0.0009, x=side * (HANDLE - 0.0034)) for side in SIDES]
for side in SIDES:
    for x, y, r in ((240, 173, 0.0058), (603, 131, 0.0030)):
        carry_parts.append(rod("HandlePin", x, y, side * (HANDLE - 0.0010), side * (HANDLE + 0.0012), r, "steel", 20, cap=r * 0.9))
    carry_parts.append(slab("PillarPad", [(234, 190), (270, 190), (270, 238), (250, 246), (234, 240)], 0.0030, bevel=0.0010, x=side * (HANDLE + 0.0012)))
    carry_parts.append(slab("RearPad", [(704, 176), (751, 170), (751, 244), (704, 244)], 0.0024, bevel=0.0010, x=side * (HANDLE + 0.0006)))
# Front post and rear aperture, inside the channel.
carry_parts.append(kit.box("FrontPost", V(272, FLOOR + 1, -0.0009), V(266, SIGHT_Y, 0.0009), "steel"))
carry_parts.append(kit.box("FrontDot", V(272.6, SIGHT_Y + 2.6, -0.0006), V(272, SIGHT_Y + 0.4, 0.0006), "dot"))
aperture_centre = V(700, SIGHT_Y)
carry_parts.append(kit.torus("RearAperture", aperture_centre, (0, 1, 0), 0.0034, 0.0010, "steel", segments=20, ring=6))
carry_parts.append(kit.box("RearBase", V(704, FLOOR + 1, -0.0040), V(696, FLOOR - 1.0, 0.0040), "steel"))
carry = kit.join("CarryHandle", carry, *carry_parts)

# ---------------------------------------------------------------- moving parts
# Cocking lever: curved blade on a sliding block (kept where the hand pose hooks it).
lever = curve((451, 165), (462, 158), (470, 160), 3) + curve((479, 166), (484, 186), (482, 206), 4) + [(490, 208), (490, 219), (436, 219), (436, 210), (446, 206), (468, 206)]
lever += curve((472, 192), (470, 178), (460, 172), 4)
charging = slab("Charging_Handle", lever, 0.0042, "steel", bevel=0.0008)
charging = kit.join("Charging_Handle", charging, slab("LeverBlock", [(428, 211), (498, 211), (498, 220), (428, 220)], 0.0060, "steel", bevel=0.0008))
kit.set_origin(charging, V(462, 218))

# Bolt behind the ejection port (moves back 50 mm).
bolt = kit.join("Bolt", slab("Bolt", [(824, 271), (900, 271), (900, 290), (824, 290)], 0.0118, "steel", bevel=0.0012, x=0.0078),
                *[slab("BoltGroove", [(832 + k * 9, 273), (835 + k * 9, 273), (835 + k * 9, 288), (832 + k * 9, 288)], 0.0006, "slide", bevel=0.0002, x=0.0196) for k in range(7)],
                slab("Extractor", [(825, 277), (850, 277), (850, 283), (825, 283)], 0.0008, "aluminium", bevel=0.0003, x=0.0198))
kit.set_origin(bolt, V(824, 280, 0.0))

blade = [(556, 316), (578, 316)] + curve((580, 326), (574, 336), (575, 344), 4) + [(571, 352), (566, 350)] + curve((566, 340), (567, 330), (558, 324), 4)
trigger = slab("Trigger", blade, 0.0034, "steel", bevel=0.0007)
kit.set_origin(trigger, V(564, 317))

selector = kit.join("Selector", slab("Selector", [(974, 344), (1000, 344), (1012, 352), (1012, 362), (980, 366), (974, 358)], 0.0090, "steel", bevel=0.0010),
                    slab("SelectorRib", [(984, 340), (992, 340), (992, 369), (984, 369)], 0.0075, "steel", bevel=0.0006))
kit.set_origin(selector, V(993, 350))

mag = [(815, 290), (903, 290), (903, 350), (899, 506), (812, 488), (814, 340)]
magazine = slab("Magazine", mag, 0.0108, "steel", bevel=0.0012)
mag_parts = [slab("MagCollar", [(812, 322), (916, 317), (914, 334), (904, 350), (813, 350)], 0.0118, "slide", bevel=0.0008)]
for side in SIDES:
    for x0 in (828, 852, 876):
        mag_parts.append(slab("MagRib", [(x0, 356), (x0 + 10, 356), (x0 + 8, 480), (x0 - 2, 478)], 0.0008, "steel", bevel=0.0004, x=side * 0.0110))
mag_parts.append(slab("MagBase", [(810, 483), (901, 502), (900, 512), (810, 493)], 0.0122, "slide", bevel=0.0010))
magazine = kit.join("Magazine", magazine, *mag_parts)
kit.set_origin(magazine, V(858, 312))

for part in (body, handguard, barrel, carry, charging, bolt, trigger, selector, magazine):
    kit.parent(part, root)
kit.empty("Muzzle", V(22, BORE_Y), root)
kit.empty("SlideGrab", V(462, 180), root)
kit.empty("MagWell", V(856, 512), root)
kit.empty("Support", V(372, 318), root)
kit.empty("SightEye", V(760, SIGHT_Y), root)

kit.finish("vr_gun_famas", out_dir, previews=[
    ("left", dict(target=(0, -0.06, 0.0), distance=1.15, azimuth=180, elevation=4)),
    ("right", dict(target=(0, -0.06, 0.0), distance=1.15, azimuth=-30, elevation=18)),
])
