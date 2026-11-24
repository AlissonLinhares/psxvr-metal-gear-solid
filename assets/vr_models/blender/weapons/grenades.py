"""Hand grenades: fragmentation (M67-style), stun (M84-style) and chaff (original design),
original geometry from public real-world dimensions.

Real reference: M67 body 64 mm across, ~89 mm tall with the fuze; M84 ~44 mm x 133 mm.
Each grenade is its own glTF with the same part names so one throw script handles all:
  Body, Spoon (safety lever, flies off when the hand opens), Pin (with Ring, pulled by the
  other hand). Markers: RingGrab (where the other hand pulls), SpoonPivot.

Run: blender -b --factory-startup --python grenades.py -- <output dir> [--preview]
Writes vr_grenade_frag.glb, vr_grenade_stun.glb, vr_grenade_chaff.glb (one palette each).
"""
import math
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import vr_model_kit as kit  # noqa: E402

out_dir = kit.out_dir_from_args(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "build"))


def fuze(top):
    """Fuze head, spoon along +Y side, pin through the fuze along X with its ring on +X."""
    head = kit.cylinder("FuzeHead", (0, 0, top), (0, 0, top + 0.020), 0.0105, "steel", segments=14)
    cap = kit.cylinder("FuzeCap", (0, 0, top + 0.020), (0, 0, top + 0.026), 0.0085, "steel", segments=14)
    spoon_pts = [(0.000, top + 0.028), (0.016, top + 0.026), (0.020, top + 0.010), (0.024, top - 0.050),
                 (0.020, top - 0.052), (0.016, top + 0.006), (0.012, top + 0.022), (0.000, top + 0.023)]
    spoon = kit.prism("Spoon", spoon_pts, 0.0055, "steel", bevel=0.0006)
    kit.set_origin(spoon, (0, 0.010, top + 0.025))
    pin = kit.cylinder("PinShaft", (-0.012, 0.010, top + 0.012), (0.016, 0.010, top + 0.012), 0.0012, "steel", segments=8)
    ring = kit.torus("Ring", (0.030, 0.010, top + 0.012), (0, 1, 0), 0.0125, 0.0016, "steel")
    pin = kit.join("Pin", pin, ring)
    kit.set_origin(pin, (0.0, 0.010, top + 0.012))
    head = kit.join("Fuze", head, cap)
    return head, spoon, pin, (0.040, 0.010, top + 0.012)


def frag():
    kit.reset()
    root = kit.empty("GRENADE", size=0.05)
    body = kit.sphere("Body", (0, 0, 0.0), 0.032, "olive", segments=20, rings=12, scale=(1, 1, 1.05))
    neck = kit.cylinder("Neck", (0, 0, 0.028), (0, 0, 0.036), 0.012, "olive", segments=14)
    head, spoon, pin, grab = fuze(0.036)
    body = kit.join("Body", body, neck, head)
    return root, body, spoon, pin, grab


def stun():
    kit.reset()
    root = kit.empty("STUN", size=0.05)
    body = kit.cylinder("Body", (0, 0, -0.060), (0, 0, 0.034), 0.022, "steel", segments=20)
    for row in range(3):
        for i in range(8):
            a = i * math.pi / 4 + row * math.pi / 8
            z = -0.045 + row * 0.03
            dot = kit.cylinder("Hole", (math.cos(a) * 0.0215, math.sin(a) * 0.0215, z),
                               (math.cos(a) * 0.0225, math.sin(a) * 0.0225, z), 0.004, "bore", segments=8)
            body = kit.join("Body", body, dot)
    band = kit.cylinder("Band", (0, 0, 0.020), (0, 0, 0.026), 0.0225, "dot", segments=20)
    head, spoon, pin, grab = fuze(0.034)
    body = kit.join("Body", body, band, head)
    return root, body, spoon, pin, grab


def chaff():
    kit.reset()
    root = kit.empty("CHAFF", size=0.05)
    body = kit.cylinder("Body", (0, 0, -0.055), (0, 0, 0.034), 0.030, "aluminium", segments=20)
    bands = [kit.cylinder("Band", (0, 0, z), (0, 0, z + 0.012), 0.0305, "warning", segments=20) for z in (-0.040, 0.005)]
    top = kit.cylinder("Top", (0, 0, 0.034), (0, 0, 0.040), 0.024, "aluminium", segments=20, cap_radius=0.014)
    head, spoon, pin, grab = fuze(0.040)
    body = kit.join("Body", body, *bands, top, head)
    return root, body, spoon, pin, grab


for name, build in (("vr_grenade_frag", frag), ("vr_grenade_stun", stun), ("vr_grenade_chaff", chaff)):
    root, body, spoon, pin, grab = build()
    for part in (body, spoon, pin):
        kit.parent(part, root)
    kit.empty("RingGrab", grab, root)
    kit.finish(name, out_dir, previews=[("view", dict(target=(0, 0, 0.0), distance=0.30, azimuth=-50, elevation=20))])
