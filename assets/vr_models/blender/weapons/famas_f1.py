"""FA-MAS (FAMAS F1 style bullpup), original geometry traced to the side silhouette of the real
rifle (the user's reference photo of the real weapon, scaled to the real 757 mm length).

Real reference: overall length 757 mm, 25-round 5.56 mm magazine behind the pistol grip, long
carry handle from the front sight post to the receiver, cocking lever inside the handle
window, scalloped handguard, full-hand trigger guard, raised cheek rest, squared butt.
The bolt does not hold open on an empty magazine.

Run: blender -b --factory-startup --python famas_f1.py -- <output dir> [--preview]

Outlines are written in reference-image pixels (P(x, y)): 1 px = 1.732 mm, muzzle at x 188,
bore at y 316. The whole rifle is shifted so its trigger sits where the nxr M4A1 trigger was
(the rifle hand poses fit).
Parts: Body, Handguard, Barrel, CarryHandle, Charging_Handle (moves back), Magazine,
Trigger, Selector. Markers: Muzzle, SlideGrab, MagWell, Support.
"""
import math
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import vr_model_kit as kit  # noqa: E402

out_dir = kit.out_dir_from_args(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "build"))
kit.reset()
root = kit.empty("FAMAS", size=0.1)

PX = 0.757 / (625 - 188)       # metres per reference pixel
SHIFT = -0.095                  # trigger onto the M4A1 trigger position
BORE = 0.020


def P(x, y):
    return (0.427 - (x - 188) * PX + SHIFT, BORE - (y - 316) * PX)


def PS(points):
    return [P(x, y) for x, y in points]


def V(x, y, side=0.0):
    py, pz = P(x, y)
    return (side, py, pz)


HALF = 0.026

# ---------------------------------------------------------------- receiver + stock
body = kit.prism("Body", PS([(398, 300), (470, 300), (482, 292), (555, 290), (560, 284), (612, 284), (622, 290),
                             (624, 358), (612, 362), (535, 357), (492, 353), (466, 350), (458, 343), (420, 340),
                             (398, 339)]), HALF, "polymer", bevel=0.006, resolution=3)
kit.cut(body, kit.box("Well", (-0.0115, P(497, 0)[0], -0.20), (0.0115, P(531, 0)[0], P(0, 346)[1]), "polymer"))
for side in (-1, 1):
    # Moulded side panels and the receiver groove.
    kit.cut(body, kit.box("Panel", (side * HALF - 0.003, P(600, 0)[0], P(0, 352)[1]), (side * HALF + 0.01, P(545, 0)[0], P(0, 300)[1]), "polymer"))
    kit.cut(body, kit.box("Groove", (side * HALF - 0.0015, P(470, 0)[0], P(0, 322)[1]), (side * HALF + 0.01, P(400, 0)[0], P(0, 319)[1]), "polymer"))
butt = kit.box("ButtPad", (-HALF + 0.002, P(628, 0)[0], P(0, 360)[1]), (HALF - 0.002, P(622, 0)[0], P(0, 288)[1]), "rubber", bevel=0.003)
ports = [kit.box("Port", (s * HALF - 0.0012, P(535, 0)[0], P(0, 312)[1]), (s * HALF + 0.0012, P(500, 0)[0], P(0, 298)[1]), "polymer", bevel=0.001) for s in (-1, 1)]
pins = [kit.cylinder("Pin", V(x, y, -HALF - 0.001), V(x, y, HALF + 0.001), 0.0035, "steel", segments=10) for x, y in ((478, 300), (570, 300), (458, 346))]
# Pistol grip: raked back, finger ridges on the front strap, palm swell at the back, flared
# base; a thinner core with rounded side panels makes the palm swell.
# Front strap set back so the grip is about 5 cm front to back where the hand closes (like the
# MP5's), not 8 cm.
grip_outline = PS([(414, 339), (452, 340), (459, 346), (462, 356), (464, 370), (463, 384), (458, 394), (450, 398),
                   (441, 398), (437, 392), (438, 386), (436, 381), (436, 375), (434, 370), (433, 364), (430, 359),
                   (426, 352), (420, 346)])
grip = kit.prism("Grip", grip_outline, 0.0135, "polymer", bevel=0.005, resolution=3)
swell = kit.prism("PalmSwell", PS([(445, 348), (458, 348), (462, 362), (461, 384), (452, 392), (445, 388), (442, 370)]),
                  0.0158, "polymer", bevel=0.006, resolution=3)
grip = kit.join("Grip", grip, swell)
for k in range(6):
    y = 354 + k * 6
    for s in (-1, 1):
        grip = kit.join("Grip", grip, kit.box("Texture", (s * 0.0159 - 0.0006, P(458, 0)[0], P(0, y + 2)[1]), (s * 0.0159 + 0.0006, P(446, 0)[0], P(0, y)[1]), "rubber"))
guard_pts = [V(352, 336), V(362, 358), V(378, 385), V(395, 394), V(440, 395), V(452, 391)]
guard = kit.tube("TriggerGuard", guard_pts, 0.0048, "polymer")
selector_base = kit.box("SelectorBase", (-0.012, P(548, 0)[0], P(0, 364)[1]), (0.012, P(535, 0)[0], P(0, 356)[1]), "polymer", bevel=0.002)
swivel = kit.torus("Swivel", V(610, 365), (1, 0, 0), 0.008, 0.0016, "steel", segments=14, ring=4)
mark = kit.text("Marking", "F1", (HALF + 0.0004, P(520, 0)[0], P(0, 330)[1]), 0.012, 0.0003, "aluminium",
                rotation=(math.radians(90), 0, math.radians(90)))
body = kit.join("Body", body, butt, *ports, *pins, grip, guard, selector_base, swivel, mark)

# ---------------------------------------------------------------- handguard with finger scallops
handguard = kit.prism("Handguard", PS([(272, 300), (400, 300), (400, 339), (276, 338), (270, 330)]), 0.024, "polymer", bevel=0.007, resolution=3)
for x in (292, 312, 332, 352, 372):
    kit.cut(handguard, kit.cylinder("Scallop", V(x, 344, -0.03), V(x, 344, 0.03), 0.0085, "polymer", segments=16))
for i in range(6):
    x = 285 + i * 18
    for s in (-1, 1):
        kit.cut(handguard, kit.box("Vent", (s * 0.024 - 0.004, P(x + 8, 0)[0], P(0, 318)[1]), (s * 0.024 + 0.004, P(x, 0)[0], P(0, 306)[1]), "polymer"))

# ---------------------------------------------------------------- barrel and flash hider
MUZ = P(188, 316)
barrel = kit.cylinder("Barrel", V(275, 316), V(220, 316), 0.0090, "steel", segments=18)
hider = kit.cylinder("FlashHider", V(222, 316), V(188, 316), 0.0110, "steel", segments=18)
rings = [kit.cylinder("GrenadeRing", V(x, 316), V(x - 2, 316), 0.0118, "steel", segments=18) for x in (218, 212, 206)]
kit.cut(hider, kit.cylinder("Bore", V(205, 316), V(180, 316), 0.0050, "bore"))
for i in range(6):
    a = i * math.pi / 3
    c = kit.box("Slot", (math.cos(a) * 0.012 - 0.002, MUZ[0] + 0.004, BORE + math.sin(a) * 0.012 - 0.002),
                (math.cos(a) * 0.012 + 0.002, MUZ[0] + 0.024, BORE + math.sin(a) * 0.012 + 0.002), "steel")
    kit.cut(hider, c)
barrel = kit.join("Barrel", barrel, hider, *rings,
                  kit.cylinder("BoreDark", V(197, 316), V(196, 316), 0.0049, "bore"))

# ---------------------------------------------------------------- carry handle
carry = kit.prism("CarryHandle", PS([(268, 300), (268, 268), (276, 262), (470, 262), (477, 268), (478, 302), (467, 302),
                                     (465, 275), (284, 275), (282, 300)]), 0.011, "polymer", bevel=0.003)
ears = [kit.prism("FrontEar", PS([(268, 262), (284, 262), (282, 252), (272, 252)]), 0.0022, "polymer", bevel=0.0008, x=s * 0.008) for s in (-1, 1)]
post = kit.box("FrontPost", (-0.0012, P(279, 0)[0], P(0, 262)[1]), (0.0012, P(274, 0)[0], P(0, 254)[1]), "steel")
drum = kit.cylinder("RearDrum", V(462, 256, -0.009), V(462, 256, 0.009), 0.0085, "steel", segments=16)
rear_ears = [kit.box("RearEar", (s * 0.009 - 0.002, P(470, 0)[0], P(0, 262)[1]), (s * 0.009 + 0.002, P(454, 0)[0], P(0, 248)[1]), "polymer", bevel=0.001) for s in (-1, 1)]
carry = kit.join("CarryHandle", carry, *ears, post, drum, *rear_ears)

# ---------------------------------------------------------------- moving parts
charging = kit.prism("Charging_Handle", PS([(359, 301), (360, 284), (364, 278), (374, 278), (376, 285), (369, 288), (367, 301)]),
                     0.0045, "steel", bevel=0.0012)
kit.set_origin(charging, V(363, 300))

# Trigger: curved blade hanging from the housing, with a wider grooved face for the finger.
trigger = kit.prism("Trigger", PS([(392, 337), (400, 337), (401, 341), (403, 347), (403, 352), (400, 357), (396, 358),
                                   (398, 353), (398, 348), (396, 343), (393, 341)]), 0.0034, "steel", bevel=0.0012)
for k in range(3):
    trigger = kit.join("Trigger", trigger, kit.box("Groove", (-0.0036, P(403, 0)[0], P(0, 347 + k * 3 + 1)[1]), (0.0036, P(401, 0)[0], P(0, 347 + k * 3)[1]), "rubber"))
kit.set_origin(trigger, V(396, 337))
housing = kit.prism("TriggerHousing", PS([(388, 330), (410, 330), (410, 340), (388, 340)]), 0.0105, "polymer", bevel=0.002)
kit.cut(housing, kit.box("TriggerSlot", (-0.005, P(402, 0)[0], P(0, 345)[1]), (0.005, P(391, 0)[0], P(0, 333)[1]), "polymer"))
safety_tab = kit.box("Safety", (-0.0035, P(388, 0)[0], P(0, 348)[1]), (0.0035, P(384, 0)[0], P(0, 339)[1]), "steel", bevel=0.001)

body = kit.join("Body", body, housing, safety_tab)

selector = kit.prism("Selector", PS([(548, 364), (535, 364), (535, 368), (548, 370)]), 0.009, "steel", bevel=0.001)
kit.set_origin(selector, V(541, 366))

magazine = kit.prism("Magazine", PS([(496, 345), (530, 345), (532, 380), (531, 412), (499, 413), (497, 380)]), 0.0110, "steel", bevel=0.0015)
for k in range(4):
    y = 360 + k * 12
    magazine = kit.join("Magazine", magazine, kit.box("Rib", (-0.0118, P(527, 0)[0], P(0, y + 2)[1]), (0.0118, P(500, 0)[0], P(0, y)[1]), "steel"))
base = kit.prism("MagBase", PS([(494, 411), (534, 410), (534, 417), (494, 418)]), 0.0130, "polymer", bevel=0.002)
rnd = kit.cylinder("Round", V(527, 347), V(508, 347), 0.0048, "brass", segments=12)
tip = kit.cylinder("Tip", V(508, 347), V(500, 347), 0.0048, "brass", segments=12, cap_radius=0.0012)
magazine = kit.join("Magazine", magazine, base, rnd, tip)
kit.set_origin(magazine, V(514, 345))

for part in (body, handguard, barrel, carry, charging, trigger, selector, magazine):
    kit.parent(part, root)
kit.empty("Muzzle", V(188, 316), root)
kit.empty("SlideGrab", V(367, 286), root)
kit.empty("MagWell", V(514, 418), root)
kit.empty("Support", V(332, 339), root)

kit.finish("vr_gun_famas", out_dir, previews=[
    ("left", dict(target=(0, -0.04, 0.0), distance=1.15, azimuth=180, elevation=4)),
    ("right", dict(target=(0, -0.04, 0.0), distance=1.15, azimuth=-30, elevation=18)),
])
