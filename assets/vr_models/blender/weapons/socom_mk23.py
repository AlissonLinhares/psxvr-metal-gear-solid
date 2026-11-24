"""SOCOM pistol (H&K Mk23 Mod 0 style), modelled from scratch from public real-world dimensions.

Run:  blender -b --factory-startup --python socom_mk23.py -- <output dir>

Real reference dimensions (manufacturer data): overall length ~245 mm, barrel 149 mm,
height ~150 mm, width ~39 mm, 12-round .45 ACP double-stack magazine; KAC suppressor
~35 mm diameter; LAM under the dust cover, as wide as the gun and ~72 mm tall. Geometry here is original (simple bevelled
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

# Reference frames: w = metres up from the slide's underside. "grip": u = metres forward, with
# GRIP_R / S0 putting the grip on the Glock grip of the old stand-in model (the hand poses).
# "slide": u = metres forward from the slide's rear face, SLIDE_BACK further back so the
# slide, trigger and grip sit as on the real Mk23 (measured on a side photo).
GRIP_R, S0 = -0.084, 0.022
SLIDE_BACK = 0.017
R = GRIP_R
GRIP_ANGLE = 17.0
SLIDE_LEN, SLIDE_H, SLIDE_HALF = 0.212, 0.030, 0.0150
FRAME_HALF = 0.0145
GRIP_HALF = 0.0145
BORE_W = 0.017             # bore axis above slide underside
BARREL_TIP = 0.2235        # barrel protrudes ~11 mm (threaded Mk23 barrel)


def P(u, w):
    return (R + u, S0 + w)


def PS(points):
    return [P(u, w) for u, w in points]


def V(u, w, x=0.0):
    return (x, R + u, S0 + w)


root = kit.empty("SOCOM", (0, 0, 0), size=0.05)

def frame_of(name):
    """Pick the reference frame P / PS / V use: 'grip' (hand side) or 'slide' (u from the slide's rear)."""
    global R
    R = GRIP_R if name == "grip" else GRIP_R - SLIDE_BACK


def inset(points, d):
    """Polygon offset inwards by d: prism() bevels grow the outline by their size."""
    n = len(points)
    area = sum(points[i][0] * points[(i + 1) % n][1] - points[(i + 1) % n][0] * points[i][1] for i in range(n))
    turn = 1.0 if area > 0 else -1.0
    result = []
    for i in range(n):
        p0, p1, p2 = points[i - 1], points[i], points[(i + 1) % n]
        normals = []
        for q0, q1 in ((p0, p1), (p1, p2)):
            dx, dy = q1[0] - q0[0], q1[1] - q0[1]
            length = math.hypot(dx, dy)
            normals.append((-dy / length * turn, dx / length * turn))
        bx, by = normals[0][0] + normals[1][0], normals[0][1] + normals[1][1]
        scale = 2.0 * d / (bx * bx + by * by)
        result.append((p1[0] + bx * scale, p1[1] + by * scale))
    return result


def slab(name, points, half, color, bevel=0.0010, x=0.0, holes=(), resolution=2):
    """prism() whose finished outline is exactly `points` (holes: exactly those openings)."""
    return kit.prism(name, PS(inset(points, bevel)), half, color, bevel=bevel, x=x, resolution=resolution,
                     holes=[PS(inset(hole, -bevel)) for hole in holes])


def curve(p0, p1, p2, steps=5):
    """Points of a quadratic curve from p0 to p2 (p0 and p2 included)."""
    out = []
    for i in range(steps + 1):
        t = i / steps
        out.append(tuple((1 - t) ** 2 * a + 2 * t * (1 - t) * b + t * t * c for a, b, c in zip(p0, p1, p2)))
    return out


def inside_polygon(point, polygon):
    u, w = point
    result = False
    for (u0, w0), (u1, w1) in zip(polygon, polygon[1:] + polygon[:1]):
        if (w0 > w) != (w1 > w) and u < (u1 - u0) * (w - w0) / (w1 - w0) + u0:
            result = not result
    return result


# ---------------------------------------------------------------- frame (polymer)
frame_of("grip")
frame_outline = [(0.1930, 0.0015), (-0.0175, 0.0015)]
frame_outline += curve((-0.0200, -0.0060), (-0.0235, -0.0150), (-0.0150, -0.0172))    # beavertail
frame_outline += curve((-0.0090, -0.0185), (-0.0030, -0.0210), (-0.0036, -0.0310))    # web of the hand
frame_outline += [(-0.0042, -0.0420)]
frame_outline += curve((-0.0055, -0.0500), (-0.0130, -0.0640), (-0.0180, -0.0810))    # back strap swell
frame_outline += [(-0.0218, -0.0930), (-0.0258, -0.1080), (-0.0285, -0.1140), (-0.0200, -0.1140), (-0.0160, -0.1105), (0.0250, -0.1105)]
frame_outline += curve((0.0290, -0.1105), (0.0318, -0.1100), (0.0322, -0.1060), 3)
frame_outline += [(0.0345, -0.0920), (0.0375, -0.0766), (0.0405, -0.0660)]
frame_outline += curve((0.0435, -0.0590), (0.0470, -0.0525), (0.0560, -0.0525))       # under the guard
frame_outline += curve((0.1000, -0.0525), (0.1135, -0.0525), (0.1130, -0.0400))       # rounded guard front
frame_outline += [(0.1125, -0.0260), (0.1150, -0.0185), (0.1200, -0.0165), (0.1900, -0.0165)]
frame_outline += curve((0.1905, -0.0165), (0.1930, -0.0165), (0.1930, -0.0130), 3)
guard_hole = curve((0.0600, -0.0250), (0.0590, -0.0185), (0.0660, -0.0185), 4)
guard_hole += curve((0.1010, -0.0185), (0.1080, -0.0185), (0.1080, -0.0250), 4)
guard_hole += curve((0.1080, -0.0390), (0.1080, -0.0475), (0.0990, -0.0475), 5)
guard_hole += curve((0.0700, -0.0475), (0.0560, -0.0475), (0.0590, -0.0380), 5)
frame = slab("Frame", frame_outline, FRAME_HALF, "polymer", bevel=0.0020, holes=[guard_hole])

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

# Grip side panels: a thin pad covered in small pyramids (checkering), and a plain medallion.
pad_outline = [(0.0020, -0.0215)] + curve((0.0400, -0.0215), (0.0480, -0.0215), (0.0455, -0.0400), 4)
pad_outline += [(0.0430, -0.0530), (0.0365, -0.0660), (0.0340, -0.0766), (0.0310, -0.0920), (0.0285, -0.1050), (-0.0215, -0.1080), (-0.0178, -0.0930), (-0.0135, -0.0790), (-0.0050, -0.0600), (0.0005, -0.0440), (0.0012, -0.0310)]
medallion = [(-0.0150, -0.0990), (0.0230, -0.0970), (0.0240, -0.1030), (-0.0165, -0.1050)]
parts = []
PITCH = 0.0034
for side in (-1, 1):
    parts.append(slab("GripPad", pad_outline, 0.0009, "rubber", bevel=0.0004, x=side * (GRIP_HALF - 0.0002), resolution=1))
    parts.append(slab("Medallion", medallion, 0.0011, "polymer", bevel=0.0004, x=side * (GRIP_HALF + 0.0004), resolution=1))
    core = inset(pad_outline, 0.0022)
    border = inset(medallion, -0.0020)
    for row in range(int(0.09 / PITCH * 2) + 1):
        w = -0.0225 - row * PITCH * 0.5
        for col in range(-12, 18):
            u = (col + (0.5 if row % 2 else 0.0)) * PITCH
            if inside_polygon((u, w), core) and not inside_polygon((u, w), border):
                x = side * (GRIP_HALF + 0.0005)
                parts.append(kit.cylinder("Check", V(u, w, x), V(u, w, x + side * 0.0004), 0.0015, "rubber", segments=4, cap_radius=0.0004))
# Ridges on the front and back straps.
for i in range(9):
    w = -0.0680 - i * 0.0040
    front_u = 0.0400 - 0.23 * (-0.0660 - w)
    parts.append(kit.box("FrontRidge", V(front_u - 0.0030, w - 0.0007, -0.0095), V(front_u + 0.0006, w + 0.0007, 0.0095), "rubber", bevel=0.0003))
for i in range(10):
    w = -0.0580 - i * 0.0040
    back_u = -0.0094 - 0.355 * (-0.0580 - w)
    parts.append(kit.box("BackRidge", V(back_u - 0.0006, w - 0.0007, -0.0095), V(back_u + 0.0030, w + 0.0007, 0.0095), "rubber", bevel=0.0003))
frame = kit.join("Frame", frame, *parts)

# Steel inserts: barrel with its exposed thread, barrel hood (seen through the port), pins.
frame_of("slide")
barrel = kit.cylinder("BarrelTube", V(0.150, BORE_W), V(BARREL_TIP, BORE_W), 0.0070, "steel", segments=24)
threads = [kit.torus("Thread", V(BARREL_TIP - 0.0012 - i * 0.0016, BORE_W), (0, 1, 0), 0.0070, 0.0007, "steel", segments=24, ring=6) for i in range(5)]
oring = kit.cylinder("ORing", V(0.2122, BORE_W), V(0.2142, BORE_W), 0.0079, "rubber", segments=24)
hood = kit.box("BarrelHood", V(0.0915, 0.010, -0.0078), V(0.1275, 0.0265, 0.0095), "steel", bevel=0.0012)
bore = kit.cylinder("BoreCut", V(BARREL_TIP - 0.030, BORE_W), V(BARREL_TIP + 0.002, BORE_W), 0.0057, "bore")
kit.cut(barrel, bore)
bore_disc = kit.cylinder("BoreDark", V(BARREL_TIP - 0.020, BORE_W), V(BARREL_TIP - 0.019, BORE_W), 0.0056, "bore")
barrel = kit.join("Barrel", barrel, oring, hood, bore_disc, *threads)
frame_of("grip")
pins = []
for u, w in ((0.072, -0.012), (0.010, -0.0155)):
    pins.append(kit.cylinder("Pin", V(u, w, -FRAME_HALF - 0.0006), V(u, w, FRAME_HALF + 0.0006), 0.0018, "steel", segments=12))
frame = kit.join("Frame", frame, *pins)

# ---------------------------------------------------------------- slide
# A wide lower band and rear block, with a narrower upper part in front of the ejection port
# (the step ramps down at u ~0.09); the rear face slopes forwards.
frame_of("slide")
slide_top = slab("SlideTop", [(0.0022, 0.0060), (0.0102, SLIDE_H), (0.2030, SLIDE_H), (0.2085, 0.0275), (SLIDE_LEN, 0.0200), (SLIDE_LEN, 0.0020), (0.0022, 0.0020)],
                 SLIDE_HALF - 0.0022, "slide", bevel=0.0022)
slide = slab("Slide", [(0.0, 0.0), (0.0029, 0.0115), (0.0095, 0.0270), (0.0865, 0.0270), (0.0985, 0.0110), (SLIDE_LEN, 0.0110), (SLIDE_LEN, 0.0)],
             SLIDE_HALF, "slide", bevel=0.0011)
cutters = [
    # Ejection port: right side and top.
    (kit.box("Port", V(0.0910, 0.012, 0.0), V(0.1280, SLIDE_H + 0.01, SLIDE_HALF + 0.01), "slide"),
     kit.box("PortTop", V(0.0910, 0.0235, -0.0060), V(0.1280, SLIDE_H + 0.01, 0.002), "slide"),
     kit.cylinder("SlideBore", V(SLIDE_LEN - 0.02, BORE_W), V(SLIDE_LEN + 0.01, BORE_W), 0.0082, "slide")),
    (kit.box("Port", V(0.0910, 0.012, 0.0), V(0.1280, SLIDE_H + 0.01, SLIDE_HALF + 0.01), "slide"),
     kit.cylinder("SlideBore", V(SLIDE_LEN - 0.02, BORE_W), V(SLIDE_LEN + 0.01, BORE_W), 0.0082, "slide")),
]
kit.cut(slide_top, *cutters[0])
kit.cut(slide, *cutters[1])
# Slanted serrations: nine at the rear, ten along the front band.
serrations = []
for side in (-1, 1):
    for i in range(9):
        u = 0.0065 + i * 0.0052
        serrations.append(slab("Serr", [(u, 0.0025), (u + 0.0020, 0.0025), (u + 0.0075, 0.0225), (u + 0.0055, 0.0225)], 0.0009, "slide", bevel=0.0003, x=side * (SLIDE_HALF - 0.0004), resolution=1))
    for i in range(10):
        u = 0.1430 + i * 0.0058
        serrations.append(slab("Serr", [(u, 0.0015), (u + 0.0018, 0.0015), (u + 0.0048, 0.0095), (u + 0.0030, 0.0095)], 0.0009, "slide", bevel=0.0003, x=side * (SLIDE_HALF - 0.0004), resolution=1))
# Sights: ramped rear notch sight with two dots, front blade with one dot (3-dot).
rear = slab("RearSight", [(0.0120, SLIDE_H - 0.001), (0.0135, SLIDE_H + 0.0055), (0.0200, SLIDE_H + 0.0055), (0.0370, SLIDE_H + 0.0012), (0.0370, SLIDE_H - 0.001)], 0.0105, "steel", bevel=0.0006)
kit.cut(rear, kit.box("Notch", V(0.010, SLIDE_H + 0.0015, -0.0018), V(0.040, SLIDE_H + 0.010, 0.0018), "steel"))
front = slab("FrontSight", [(0.1930, SLIDE_H - 0.001), (0.1960, SLIDE_H + 0.0055), (0.2030, SLIDE_H + 0.0050), (0.2060, SLIDE_H - 0.003), (0.1930, SLIDE_H - 0.003)], 0.0018, "steel", bevel=0.0004)
dots = [kit.box("Dot", V(0.0122, SLIDE_H + 0.0026, x - 0.0011), V(0.0136, SLIDE_H + 0.0046, x + 0.0011), "dot") for x in (-0.0060, 0.0060)]
dots.append(kit.box("Dot", V(0.1944, SLIDE_H + 0.0026, -0.0011), V(0.1962, SLIDE_H + 0.0046, 0.0011), "dot"))
extractor = kit.box("Extractor", V(0.0700, 0.0155, SLIDE_HALF - 0.0004), V(0.0900, 0.0195, SLIDE_HALF + 0.0005), "steel", bevel=0.0002)
slide = kit.join("Slide", slide, slide_top, rear, front, extractor, *dots, *serrations)
kit.set_origin(slide, V(0.0, 0.0))

# ---------------------------------------------------------------- small moving parts
frame_of("grip")
trigger_outline = [(0.0690, -0.0120), (0.0800, -0.0130)] + curve((0.0815, -0.0180), (0.0770, -0.0330), (0.0850, -0.0430), 6)
trigger_outline += [(0.0835, -0.0460)] + curve((0.0800, -0.0455), (0.0715, -0.0360), (0.0725, -0.0220), 6)
trigger = slab("Trigger", trigger_outline, 0.0038, "steel", bevel=0.0007)
kit.set_origin(trigger, V(0.072, -0.012))

frame_of("slide")
hammer = slab("Hammer", [(0.0020, -0.0040), (0.0090, -0.0040), (0.0090, 0.0060)] + curve((0.0080, 0.0180), (0.0065, 0.0250), (0.0010, 0.0250), 4) +
              curve((-0.0015, 0.0245), (-0.0030, 0.0215), (-0.0005, 0.0185), 4) + [(0.0020, 0.0080)], 0.0038, "steel", bevel=0.0007)
kit.set_origin(hammer, V(0.006, -0.002))

# Long slide stop lever: wide rounded front, tapering to the thumb shelf at the rear.
stop_outline = [(0.0590, -0.0015), (0.0585, -0.0085), (0.0640, -0.0095), (0.0900, -0.0105)]
stop_outline += curve((0.1080, -0.0112), (0.1165, -0.0110), (0.1165, -0.0055), 5) + curve((0.1160, -0.0030), (0.1140, 0.0000), (0.1050, -0.0005), 4) + [(0.0800, -0.0018), (0.0700, -0.0048), (0.0640, -0.0048)]
slide_stop = slab("SlideStop", stop_outline, 0.0013, "steel", bevel=0.0005, x=-(FRAME_HALF + 0.0010))
slide_stop = kit.join("SlideStop", slide_stop,
                      slab("StopShelf", [(0.0590, -0.0015), (0.0585, -0.0085), (0.0640, -0.0090), (0.0650, -0.0048)], 0.0014, "steel", bevel=0.0005, x=-(FRAME_HALF + 0.0026)),
                      kit.cylinder("StopPin", V(0.108, -0.0057, -FRAME_HALF - 0.0028), V(0.108, -0.0057, FRAME_HALF + 0.0008), 0.0028, "steel", segments=16))
kit.set_origin(slide_stop, V(0.108, -0.0057))

safety = []
for side in (-1, 1):
    safety.append(slab("SafetyLever", [(0.0080, -0.0098), (0.0095, -0.0115), (0.0310, -0.0105), (0.0335, -0.0075), (0.0335, -0.0020), (0.0310, 0.0015), (0.0280, 0.0015), (0.0270, 0.0000), (0.0085, -0.0005), (0.0080, -0.0015)],
                       0.0015, "steel", bevel=0.0007, x=side * (GRIP_HALF + 0.0012)))
    for i in range(5):
        u = 0.0120 + i * 0.0030
        safety.append(kit.box("SafetyRib", V(u, -0.0092, side * (GRIP_HALF + 0.0026) - 0.0005), V(u + 0.0012, -0.0022, side * (GRIP_HALF + 0.0026) + 0.0005), "steel"))
safety = kit.join("Safety", *safety)
kit.set_origin(safety, V(0.030, -0.005))

decocker = slab("Decocker", [(0.0400, -0.0125), (0.0410, -0.0065), (0.0520, -0.0070), (0.0530, -0.0105), (0.0480, -0.0130)],
                0.0012, "steel", bevel=0.0005, x=-(FRAME_HALF + 0.0010))
kit.set_origin(decocker, V(0.051, -0.009))

frame_of("grip")
# Paddle behind the trigger guard, both sides.
mag_release = slab("MagRelease", [(0.0510, -0.0500), (0.0540, -0.0465), (0.0640, -0.0500), (0.0665, -0.0545), (0.0620, -0.0560), (0.0530, -0.0550)],
                   FRAME_HALF + 0.0006, "polymer", bevel=0.0007)
kit.set_origin(mag_release, V(0.058, -0.051))

# ---------------------------------------------------------------- magazine
mag_body = kit.prism("MagBody", PS([mag_point(0.0, -MAG_DEPTH / 2), mag_point(0.0, MAG_DEPTH / 2 - 0.006),
                                     mag_point(0.004, MAG_DEPTH / 2), mag_point(MAG_LEN, MAG_DEPTH / 2),
                                     mag_point(MAG_LEN, -MAG_DEPTH / 2)]), MAG_HALF, "steel", bevel=0.0010)
mag_base = slab("MagBase", [(-0.0195, -0.1100), (0.0285, -0.1100), (0.0290, -0.1150), (0.0270, -0.1180), (-0.0195, -0.1190)],
                MAG_HALF + 0.0030, "polymer", bevel=0.0015)
# Top round (.45 ACP, 11.5 mm case, ~32 mm long) lying in the feed lips.
top_a = P(*mag_point(-0.004, -MAG_DEPTH / 2 + 0.003))
top_b = P(*mag_point(-0.004, MAG_DEPTH / 2 - 0.008))
case = kit.cylinder("Round", (0, *top_a), (0, *top_b), 0.0057, "brass", segments=14)
bullet = kit.cylinder("Bullet", (0, *top_b), (0, top_b[0] + 0.008, top_b[1]), 0.0057, "steel", segments=14, cap_radius=0.0035)
magazine = kit.join("Magazine", mag_body, mag_base, case, bullet)
kit.set_origin(magazine, (0, *P(*mag_point(0.0, 0.0))))

# ---------------------------------------------------------------- attachments
frame_of("slide")
SUP_LEN, SUP_R = 0.170, 0.0175
suppressor = kit.cylinder("Suppressor", V(BARREL_TIP - 0.008, BORE_W), V(BARREL_TIP - 0.008 + SUP_LEN, BORE_W), SUP_R, "suppressor", segments=24)
sup_cap = kit.cylinder("SupCap", V(BARREL_TIP - 0.008 + SUP_LEN, BORE_W), V(BARREL_TIP - 0.004 + SUP_LEN, BORE_W), SUP_R - 0.0015, "suppressor", segments=24)
sup_hole = kit.cylinder("SupHole", V(BARREL_TIP + SUP_LEN - 0.03, BORE_W), V(BARREL_TIP + SUP_LEN + 0.01, BORE_W), 0.0062, "bore")
suppressor = kit.join("Suppressor", suppressor, sup_cap)
kit.cut(suppressor, sup_hole)
sup_dark = kit.cylinder("SupDark", V(BARREL_TIP + SUP_LEN - 0.02, BORE_W), V(BARREL_TIP + SUP_LEN - 0.019, BORE_W), 0.0061, "bore")
suppressor = kit.join("Suppressor", suppressor, sup_dark)
kit.set_origin(suppressor, V(BARREL_TIP - 0.008, BORE_W))

# Laser aiming module: as wide as the gun, tall and slab sided (about 72 mm from the clamp
# to the battery box). Heights and lengths were measured on a side photo scaled by the slide.
LAM_HALF = FRAME_HALF
LAM_FRONT = 0.2080
LASER = (LAM_FRONT + 0.0006, -0.0238, 0.0062)    # u, w, x of the visible laser's aperture
LAMP_W = -0.0400
lam_parts = []


def lam_prism(name, points, half, bevel=0.0010, x=0.0, color="lam"):
    return slab(name, points, half, color, bevel=bevel, x=x, resolution=1)


def knurled(name, start, end, radius, teeth=24, color="lam"):
    """Cylinder along one model axis (start, end as u, w, x) with ribs around it."""
    lam_parts.append(kit.cylinder(name, V(*start), V(*end), radius, color, segments=24))
    axis = max(range(3), key=lambda i: abs(end[i] - start[i]))
    others = [i for i in range(3) if i != axis]
    for k in range(teeth):
        angle = 2 * math.pi * k / teeth
        p, q = list(start), list(end)
        for point in (p, q):
            point[others[0]] += math.cos(angle) * radius
            point[others[1]] += math.sin(angle) * radius
        lam_parts.append(kit.cylinder(name + "Rib", V(*p), V(*q), radius * 0.075, color, segments=4))


# Clamp under / around the dust cover.
lam_parts.append(lam_prism("LamClamp", [(0.1355, -0.0235), (0.1355, -0.0156), (0.1440, -0.0058), (0.2055, -0.0058), (0.2085, -0.0090), (0.2085, -0.0190), (0.1800, -0.0190), (0.1720, -0.0235)],
                           LAM_HALF + 0.0010, bevel=0.0008))
# Core: the front edge steps back around the lamp.
lam_parts.append(lam_prism("LamCore", [(0.1330, -0.0190), (LAM_FRONT, -0.0190), (LAM_FRONT, -0.0280), (0.2040, -0.0300), (0.2040, -0.0500), (LAM_FRONT, -0.0525), (LAM_FRONT, -0.0600), (0.1330, -0.0600)],
                           LAM_HALF - 0.0016, bevel=0.0008))
# Raised round housing that carries the battery dial, tapering up to the clamp.
dial = (0.1650, -0.0371)
bowl = [(0.1400, -0.0500), (0.1400, -0.0240), (0.1445, -0.0190), (0.1690, -0.0190), (0.1735, -0.0215)]
bowl += [(dial[0] + 0.0152 * math.cos(math.radians(t)), dial[1] + 0.0152 * math.sin(math.radians(t))) for t in range(40, -91, -13)]
bowl += [(0.1500, -0.0523)]
lam_parts.append(lam_prism("LamBowl", bowl, LAM_HALF, bevel=0.0008))
for side in (-1, 1):
    x = side * LAM_HALF
    lam_parts.append(kit.torus("LamDial", V(*dial, x + side * 0.0004), (1, 0, 0), 0.0100, 0.0014, "lam", segments=36, ring=8))
    lam_parts.append(kit.cylinder("DialFace", V(*dial, x), V(*dial, x + side * 0.0004), 0.0082, "lam", segments=36))
# Zeroing wheels: one flat under the clamp, one upright behind the dial.
knurled("LamWheelTop", (0.1570, -0.0252, 0.0), (0.1570, -0.0226, 0.0), LAM_HALF + 0.0003, teeth=40)
for side in (-1, 1):
    knurled("LamWheelRear", (0.1395, -0.0330, side * 0.0075), (0.1420, -0.0330, side * 0.0075), 0.0078, teeth=24)
# Switch housing just in front of the trigger guard.
lam_parts.append(lam_prism("LamRear", [(0.1305, -0.0475), (0.1305, -0.0265), (0.1345, -0.0240), (0.1395, -0.0240), (0.1395, -0.0475)], LAM_HALF - 0.0030, bevel=0.0006))
# Battery box along the bottom, with slanted grip ribs on both sides.
box_outline = [(0.1520, -0.0587), (0.2045, -0.0587), (0.2085, -0.0600), (0.2085, -0.0765), (0.2070, -0.0778), (0.1520, -0.0778)]
lam_parts.append(lam_prism("LamBattery", box_outline, LAM_HALF - 0.0006, bevel=0.0010))
for i in range(7):
    u = 0.1600 + i * 0.0058
    for side in (-1, 1):
        # Raised ribs, leaning forwards at the top.
        lam_parts.append(lam_prism("LamGrip", [(u, -0.0745), (u + 0.0032, -0.0745), (u + 0.0066, -0.0630), (u + 0.0034, -0.0630)], 0.0008, bevel=0.0003, x=side * (LAM_HALF - 0.0004)))
# Lower rear box, its rib, the short tail under the guard and the bottom wheels.
lam_parts.append(lam_prism("LamLower", [(0.1310, -0.0760), (0.1310, -0.0475), (0.1480, -0.0475), (0.1540, -0.0520), (0.1540, -0.0760)], LAM_HALF - 0.0008, bevel=0.0009))
lam_parts.append(lam_prism("LamLowerRib", [(0.1500, -0.0775), (0.1500, -0.0475), (0.1522, -0.0475), (0.1522, -0.0775)], LAM_HALF + 0.0004, bevel=0.0005))
lam_parts.append(lam_prism("LamTail", [(0.1170, -0.0765), (0.1170, -0.0585), (0.1190, -0.0565), (0.1330, -0.0565), (0.1330, -0.0765)], LAM_HALF - 0.0022, bevel=0.0008))
knurled("LamWheelBottom", (0.1420, -0.0775, 0.0), (0.1420, -0.0750, 0.0), 0.0080, teeth=24)
# Lamp: knurled bezel in front of the core, lens inside.
knurled("LamBezel", (0.2030, LAMP_W, 0.0), (0.2105, LAMP_W, 0.0), 0.0105, teeth=32)
lam_parts.append(kit.torus("LamRim", V(0.2109, LAMP_W), (0, 1, 0), 0.0096, 0.0012, "lam", segments=32, ring=8))
lam_parts.append(kit.cylinder("LamLight", V(0.2100, LAMP_W), V(0.2110, LAMP_W), 0.0090, "dot", segments=32))
# Visible and infrared lasers above the lamp.
for name, x, color in (("LamLens", LASER[2], "lens"), ("LamInfrared", -LASER[2], "glass")):
    lam_parts.append(kit.cylinder(name + "Rim", V(LAM_FRONT - 0.002, LASER[1], x), V(LAM_FRONT + 0.0003, LASER[1], x), 0.0036, "steel", segments=20))
    lam_parts.append(kit.cylinder(name, V(LAM_FRONT - 0.001, LASER[1], x), V(LASER[0], LASER[1], x), 0.0028, color, segments=20))
lam = kit.join("LAM", *lam_parts)
kit.set_origin(lam, V(0.128, -0.016))

# ---------------------------------------------------------------- hierarchy + markers
for part in (frame, barrel, slide, trigger, hammer, slide_stop, safety, decocker, mag_release, magazine, suppressor, lam):
    kit.parent(part, root)
kit.empty("Muzzle", V(BARREL_TIP, BORE_W), root)
kit.empty("MuzzleSuppressed", V(BARREL_TIP - 0.004 + SUP_LEN, BORE_W), root)
frame_of("grip")
kit.empty("SlideGrab", V(0.024, 0.020), root)
kit.empty("MagWell", (0, *P(*mag_point(MAG_LEN, 0.0))), root)
frame_of("slide")
kit.empty("EjectionPort", V(0.110, 0.024, SLIDE_HALF), root)
kit.empty("LaserOrigin", V(*LASER), root)

images = kit.palette_images("vr_gun_socom", out_dir)
kit.assign_material(kit.palette_material("socom_palette", images))
kit.report()

import bpy  # noqa: E402
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(out_dir, "vr_gun_socom.blend"))
kit.export_glb(os.path.join(out_dir, "vr_gun_socom.glb"))

if "--preview" in sys.argv:
    kit.render_preview(os.path.join(out_dir, "vr_gun_socom_preview_left.png"), target=(0, 0.0, -0.01), distance=0.62, azimuth=180, elevation=8)
    kit.render_preview(os.path.join(out_dir, "vr_gun_socom_preview_right.png"), target=(0, 0.02, -0.01), distance=0.62, azimuth=-25, elevation=18)
    kit.render_preview(os.path.join(out_dir, "vr_gun_socom_preview_lam.png"), target=(0, 0.085, -0.005), distance=0.30, azimuth=118, elevation=8)
print("SOCOM_DONE")
