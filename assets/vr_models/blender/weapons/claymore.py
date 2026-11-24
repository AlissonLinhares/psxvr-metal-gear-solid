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
steps = 10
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
wells = [kit.cylinder("Well", (x, BOW - D / 2, H + 0.040), (x, BOW - D / 2, H + 0.052), 0.007, "olive", segments=12) for x in (-0.05, 0.05)]
caps = [kit.cylinder("WellCap", (x, BOW - D / 2, H + 0.052), (x, BOW - D / 2, H + 0.056), 0.0085, "rubber", segments=12) for x in (-0.05, 0.05)]
marking = kit.text("Marking", "FRONT TOWARD ENEMY", (0, BOW + 0.0034, 0.040 + H * 0.62), 0.0105, 0.0006, "explosive",
                   rotation=(math.radians(90), 0, math.radians(180)))
# Bend the lettering onto the curved face (the curve bevel puts the face 3 mm out).
for v in marking.data.vertices:
    v.co.y += BOW * (1 - (v.co.x / (W / 2)) ** 2) - BOW
case = kit.join("Case", case, *wells, *caps, marking)

sight = kit.box("Sight", (-0.008, BOW - D / 2 - 0.006, H + 0.040), (0.008, BOW - D / 2 + 0.006, H + 0.050), "olive", bevel=0.001)
kit.cut(sight, kit.box("Slit", (-0.001, BOW - D, H + 0.043), (0.001, BOW + 0.01, H + 0.051), "olive"))


def leg_pair(name, x):
    a = kit.cylinder("LegA", (x, BOW - D / 2 + 0.002, 0.045), (x - 0.010 * (1 if x > 0 else -1), BOW - D / 2 + 0.018, 0.0), 0.0022, "steel", segments=8)
    b = kit.cylinder("LegB", (x, BOW - D / 2 - 0.002, 0.045), (x - 0.010 * (1 if x > 0 else -1), BOW - D / 2 - 0.040, 0.0), 0.0022, "steel", segments=8)
    pivot = kit.cylinder("LegPivot", (x - 0.004, BOW - D / 2, 0.045), (x + 0.004, BOW - D / 2, 0.045), 0.003, "steel", segments=8)
    leg = kit.join(name, a, b, pivot)
    kit.set_origin(leg, (x, BOW - D / 2, 0.045))
    return leg


left = leg_pair("LegLeft", -0.085)
right = leg_pair("LegRight", 0.085)
for part in (case, sight, left, right):
    kit.parent(part, root)
kit.empty("Front", (0, BOW + 0.02, 0.080), root)
kit.empty("Ground", (0, BOW - D / 2, 0.0), root)

kit.finish("vr_claymore", out_dir, previews=[("view", dict(target=(0, 0, 0.06), distance=0.55, azimuth=70, elevation=20))])
