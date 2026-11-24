"""Claymore directional mine (M18A1-style), original geometry from public dimensions.

Real reference: curved case 216 x 83 x 35 mm, olive, two pairs of folding scissor legs,
two detonator wells on top, a slit sight, the factual front marking.
Parts: Case, LegLeft, LegRight (fold down to plant), Sight.
Markers: Front (the side that faces the enemy), Ground (plant point between the legs).

Run: blender -b --factory-startup --python claymore.py -- <output dir> [--preview]
"""
import math
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import vr_model_kit as kit  # noqa: E402

out_dir = kit.out_dir_from_args(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "build"))
kit.reset()
root = kit.empty("CLAYMORE", size=0.05)

# Curved case: a top-view arc (x across, y towards the enemy) extruded 83 mm tall.
W, D, H, BOW = 0.216, 0.035, 0.083, 0.018
outline = []
steps = 24
for i in range(steps + 1):
    t = -1 + 2 * i / steps
    outline.append((t * W / 2, BOW * (1 - t * t)))
for i in range(steps, -1, -1):
    t = -1 + 2 * i / steps
    outline.append((t * W / 2, BOW * (1 - t * t) - D))
case = kit.prism("Case", outline, H / 2, "olive", bevel=0.003)
# prism extrudes along X with the profile in Y/Z: turn it so the profile is in X/Y, height in Z.
import bpy  # noqa: E402
from mathutils import Matrix  # noqa: E402
case.data.transform(Matrix(((0, 1, 0, 0), (0, 0, 1, 0), (1, 0, 0, 0), (0, 0, 0, 1))))
case.data.transform(Matrix.Translation((0, 0, H / 2 + 0.040)))
TOP, MID = H + 0.040, BOW - D / 2


def bow(x):
    return BOW * (1 - (x / (W / 2)) ** 2)


def plate(name, x0, x1, z0, z1, out, thick, color, back=False, n=24):
    """Thin panel that follows the curved front (or back) face."""
    face = [bow(x0 + (x1 - x0) * i / n) + (-D - out if back else out) for i in range(n + 1)]
    xs = [x0 + (x1 - x0) * i / n for i in range(n + 1)]
    step = thick if back else -thick
    points = [(x, y) for x, y in zip(xs, face)] + [(x, y + step) for x, y in reversed(list(zip(xs, face)))]
    obj = kit.prism(name, points, (z1 - z0) / 2, color, bevel=0.0)
    obj.data.transform(Matrix(((0, 1, 0, 0), (0, 0, 1, 0), (1, 0, 0, 0), (0, 0, 0, 1))))
    obj.data.transform(Matrix.Translation((0, 0, (z0 + z1) / 2)))
    return obj


extra = []
# Raised frame on the front, stiffening ribs on the back (the curve bevel is 3 mm proud).
F = 0.0030
for z0, z1 in ((0.0440, 0.0466), (TOP - 0.0066, TOP - 0.0040)):
    extra += [plate("FrameBar", -W / 2 + 0.006, W / 2 - 0.006, z0, z1, F + 0.0008, 0.0020, "olive"), plate("BackBar", -W / 2 + 0.006, W / 2 - 0.006, z0, z1, F + 0.0008, 0.0020, "olive", back=True)]
for s in (-1, 1):
    lo, hi = sorted((s * (W / 2 - 0.0060), s * (W / 2 - 0.0084)))
    extra.append(plate("FrameEnd", lo, hi, 0.0440, TOP - 0.0040, F + 0.0008, 0.0020, "olive", n=2))
for x in (-0.072, -0.036, 0.0, 0.036, 0.072):
    extra.append(plate("BackRib", x - 0.0016, x + 0.0016, 0.0480, TOP - 0.0080, F + 0.0010, 0.0024, "olive", back=True, n=2))
extra.append(plate("BackLabel", -0.030, 0.030, 0.0640, 0.0980, F + 0.0005, 0.0010, "cloth", back=True, n=10))
for k in range(4):
    extra.append(plate("BackText", -0.024, 0.024 - 0.006 * (k % 2), 0.0900 - k * 0.0070, 0.0918 - k * 0.0070, F + 0.0008, 0.0010, "polymer", back=True, n=8))
# Detonator wells with knurled shipping plugs, on a top ledge.
wells = [kit.box("TopLedge", (-0.064, MID - 0.0100, TOP - 0.002), (0.064, MID + 0.0100, TOP + 0.0025), "olive", bevel=0.0010)]
caps = []
for x in (-0.05, 0.05):
    wells.append(kit.lathe("Well", [(0.0, 0.0), (0.0090, 0.0), (0.0090, 0.0020), (0.0070, 0.0030), (0.0070, 0.0110), (0.0, 0.0110)], "olive", segments=28, axis_point=(x, MID, TOP + 0.0015)))
    caps.append(kit.lathe("WellCap", [(0.0, 0.0), (0.0085, 0.0), (0.0088, 0.0006), (0.0088, 0.0045), (0.0078, 0.0055), (0.0, 0.0055)], "rubber", segments=28, axis_point=(x, MID, TOP + 0.0115)))
    for k in range(20):
        a = 2 * math.pi * k / 20
        c, t = math.cos(a) * 0.0088, math.sin(a) * 0.0088
        caps.append(kit.cylinder("CapRib", (x + c, MID + t, TOP + 0.0122), (x + c, MID + t, TOP + 0.0158), 0.0007, "rubber", segments=4))
    caps.append(kit.cylinder("CapEye", (x, MID, TOP + 0.0165), (x, MID, TOP + 0.0174), 0.0032, "bore", segments=20))
marking = kit.text("Marking", "FRONT TOWARD ENEMY", (0, BOW + 0.0034, 0.040 + H * 0.62), 0.0105, 0.0006, "explosive",
                   rotation=(math.radians(90), 0, math.radians(180)))
# Bend the lettering onto the curved face (the curve bevel puts the face 3 mm out).
for v in marking.data.vertices:
    v.co.y += BOW * (1 - (v.co.x / (W / 2)) ** 2) - BOW
case = kit.join("Case", case, *wells, *caps, *extra, marking)

# Slit sight: two walls with a gap, small front and rear posts.
sight = [kit.box("SightBase", (-0.0095, MID - 0.0075, TOP), (0.0095, MID + 0.0075, TOP + 0.0045), "olive", bevel=0.0008)]
for s in (-1, 1):
    lo, hi = sorted((s * 0.0014, s * 0.0070))
    sight.append(kit.box("SightWall", (lo, MID - 0.0065, TOP + 0.0030), (hi, MID + 0.0065, TOP + 0.0100), "olive", bevel=0.0008))
sight = kit.join("Sight", *sight)


def leg_pair(name, x):
    inward = -0.010 if x > 0 else 0.010
    feet = ((x + inward, MID + 0.035, 0.0), (x + inward, MID - 0.040, 0.0))
    parts = [kit.cylinder("LegPivot", (x - 0.0055, MID, 0.045), (x + 0.0055, MID, 0.045), 0.0034, "steel", segments=20),
             kit.box("LegBracket", (x - 0.0080, MID - 0.0060, 0.0400), (x + 0.0080, MID + 0.0060, 0.0470), "olive", bevel=0.0010)]
    for i, (fx, fy, fz) in enumerate(feet):     # flat stamped legs with pointed feet
        off = 0.0022 if i else -0.0022
        parts.append(kit.cylinder("Leg", (x + off, MID, 0.045), (fx + off, fy, fz + 0.012), 0.0024, "steel", segments=12))
        parts.append(kit.cylinder("LegPoint", (fx + off, fy, fz + 0.0125), (fx + off, fy + (0.0040 if i == 0 else -0.0040), fz), 0.0024, "steel", segments=12, cap_radius=0.0006))
        parts.append(kit.cylinder("LegStop", (fx + off - 0.0040, fy, fz + 0.0120), (fx + off + 0.0040, fy, fz + 0.0120), 0.0012, "steel", segments=10))
    leg = kit.join(name, *parts)
    kit.set_origin(leg, (x, BOW - D / 2, 0.045))
    return leg


left = leg_pair("LegLeft", -0.085)
right = leg_pair("LegRight", 0.085)
for part in (case, sight, left, right):
    kit.parent(part, root)
kit.empty("Front", (0, BOW + 0.02, 0.080), root)
kit.empty("Ground", (0, BOW - D / 2, 0.0), root)

kit.finish("vr_claymore", out_dir, previews=[("view", dict(target=(0, 0, 0.06), distance=0.55, azimuth=70, elevation=20))])
