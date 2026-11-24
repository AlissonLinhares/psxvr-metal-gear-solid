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


def fuze(top, spoon_path):
    """Fuze head, spoon along +Y side (path from the hinge down the body), pin through the fuze
    along X with its ring on +X."""
    head = [kit.lathe("FuzeHead", [(0.0, top - 0.001), (0.0118, top - 0.001), (0.0118, top + 0.003), (0.0104, top + 0.004), (0.0104, top + 0.009), (0.0096, top + 0.010), (0.0096, top + 0.014),
                                   (0.0104, top + 0.015), (0.0104, top + 0.020), (0.0084, top + 0.022), (0.0084, top + 0.025), (0.0074, top + 0.026), (0.0, top + 0.026)], "steel", segments=32)]
    for k in range(20):         # wrench flutes at the base of the fuze
        a = 2 * math.pi * k / 20
        head.append(kit.cylinder("Flute", (math.cos(a) * 0.0116, math.sin(a) * 0.0116, top), (math.cos(a) * 0.0116, math.sin(a) * 0.0116, top + 0.003), 0.0008, "steel", segments=4))
    for side in (-1, 1):        # ears that carry the pin, and the hinge of the spoon
        head.append(kit.box("PinEar", (side * 0.0085 - 0.0015, 0.002, top + 0.005), (side * 0.0085 + 0.0015, 0.0145, top + 0.019), "steel", bevel=0.0008))
    head.append(kit.cylinder("HingeBar", (-0.0090, -0.0060, top + 0.0245), (0.0090, -0.0060, top + 0.0245), 0.0018, "aluminium", segments=14))
    head = kit.join("Fuze", *head)
    spoon = [kit.strap("SpoonBlade", spoon_path, 0.0125, 0.0012, "aluminium", across=(1, 0, 0))]
    for side in (-1, 1):        # folded edges stiffen the lever
        spoon.append(kit.tube("SpoonEdge", [(side * 0.0060, y, z) for _, y, z in spoon_path], 0.0009, "aluminium"))
    spoon.append(kit.box("SpoonHook", (-0.0062, -0.0080, top + 0.0255), (0.0062, 0.0020, top + 0.0285), "aluminium", bevel=0.0008))
    spoon = kit.join("Spoon", *spoon)
    kit.set_origin(spoon, (0, 0.010, top + 0.025))
    px, py, pz = 0.0, 0.010, top + 0.012
    pin = [kit.cylinder("PinShaft", (-0.0135, py, pz), (0.0170, py, pz), 0.0012, "steel", segments=12),
           kit.cylinder("PinLegA", (-0.0130, py, pz), (-0.0160, py + 0.0030, pz + 0.0010), 0.0008, "steel", segments=8),
           kit.cylinder("PinLegB", (-0.0130, py, pz), (-0.0160, py - 0.0030, pz - 0.0010), 0.0008, "steel", segments=8),
           kit.torus("PinEye", (0.0178, py, pz), (0, 0, 1), 0.0022, 0.0009, "steel", segments=18, ring=6),
           kit.torus("Ring", (0.0305, py, pz), (0, 1, 0), 0.0125, 0.0012, "steel", segments=40, ring=8),
           kit.torus("RingInner", (0.0305, py + 0.0016, pz), (0, 1, 0), 0.0122, 0.0011, "steel", segments=40, ring=8)]
    pin = kit.join("Pin", *pin)
    kit.set_origin(pin, (px, py, pz))
    return head, spoon, pin, (0.040, py, pz)


def spoon_start(top):
    return [(0, -0.004, top + 0.0275), (0, 0.008, top + 0.0272), (0, 0.0145, top + 0.0245), (0, 0.0180, top + 0.018), (0, 0.0190, top + 0.008)]


def frag():
    kit.reset()
    root = kit.empty("GRENADE", size=0.05)
    body = [kit.sphere("Body", (0, 0, 0.0), 0.032, "olive", segments=40, rings=24, scale=(1, 1, 1.05)),
            kit.torus("Seam", (0, 0, 0.0), (0, 0, 1), 0.0319, 0.0005, "olive", segments=48, ring=6),
            kit.lathe("Neck", [(0.0, 0.026), (0.0158, 0.026), (0.0158, 0.0295), (0.0140, 0.0310), (0.0140, 0.0360), (0.0, 0.0360)], "olive", segments=32)]
    for k in range(10):         # yellow marks around the shoulder
        a = 2 * math.pi * k / 10
        r, z = 0.0256, 0.0194
        body.append(kit.sphere("Mark", (math.cos(a) * r, math.sin(a) * r, z), 0.0013, "warning", segments=10, rings=6))
    path = spoon_start(0.036)
    for degrees in range(38, -31, -12):     # follows the ball
        a = math.radians(degrees)
        path.append((0, math.cos(a) * 0.0338, math.sin(a) * 0.0338 * 1.05))
    path.append((0, 0.0335, -0.0200))
    head, spoon, pin, grab = fuze(0.036, path)
    body = kit.join("Body", *body, head)
    return root, body, spoon, pin, grab


def stun():
    kit.reset()
    root = kit.empty("STUN", size=0.05)
    # Hexagonal end caps, perforated tube (dark holes with pressed rims).
    body = [kit.lathe("Body", [(0.0, -0.0485), (0.0195, -0.0485), (0.0206, -0.0475), (0.0206, 0.0210), (0.0195, 0.0220), (0.0, 0.0220)], "steel", segments=40)]
    for z0, z1 in ((-0.060, -0.049), (0.022, 0.033)):
        cap = kit.cylinder("HexCap", (0, 0, z0), (0, 0, z1), 0.0234, "slide", segments=6)
        for poly in cap.data.polygons:
            poly.use_smooth = False
        kit.rotate_about(cap, (0, 0, 0), (0, 0, 1), 30)      # a flat under the spoon
        body.append(cap)
    body.append(kit.lathe("TopPlate", [(0.0, 0.033), (0.0185, 0.033), (0.0165, 0.0350), (0.0, 0.0350)], "steel", segments=32))
    for row in range(3):
        for i in range(8):
            a = i * math.pi / 4 + row * math.pi / 8
            c, s, z = math.cos(a), math.sin(a), -0.037 + row * 0.0225
            body.append(kit.cylinder("Hole", (c * 0.0195, s * 0.0195, z), (c * 0.0209, s * 0.0209, z), 0.0044, "bore", segments=20))
            body.append(kit.torus("HoleRim", (c * 0.0205, s * 0.0205, z), (c, s, 0), 0.0046, 0.0007, "steel", segments=22, ring=6))
    body.append(kit.lathe("Band", [(0.0205, 0.0165), (0.0212, 0.0165), (0.0212, 0.0208), (0.0205, 0.0208)], "dot", segments=40))
    path = spoon_start(0.034) + [(0, 0.0215, 0.034), (0, 0.0240, 0.028), (0, 0.0242, 0.010), (0, 0.0242, -0.012), (0, 0.0255, -0.018)]
    head, spoon, pin, grab = fuze(0.034, path)
    body = kit.join("Body", *body, head)
    return root, body, spoon, pin, grab


def chaff():
    kit.reset()
    root = kit.empty("CHAFF", size=0.05)
    # Rolled-edge can with pressed beads, a vented dome and label bands.
    can = [(0.0, -0.053), (0.0270, -0.053), (0.0278, -0.055), (0.0296, -0.055), (0.0300, -0.0535), (0.0300, -0.0515), (0.0292, -0.0505), (0.0292, -0.0265), (0.0286, -0.0255), (0.0286, -0.0240), (0.0292, -0.0230),
           (0.0292, 0.0015), (0.0286, 0.0025), (0.0286, 0.0040), (0.0292, 0.0050), (0.0292, 0.0300), (0.0300, 0.0310), (0.0300, 0.0330), (0.0292, 0.0340), (0.0268, 0.0340), (0.0240, 0.0345), (0.0160, 0.0390), (0.0140, 0.0400), (0.0, 0.0400)]
    body = [kit.lathe("Body", can, "aluminium", segments=48)]
    for z0, z1 in ((-0.0460, -0.0320), (0.0090, 0.0210)):
        body.append(kit.lathe("Band", [(0.0285, z0), (0.02955, z0), (0.02955, z1), (0.0285, z1)], "warning", segments=48))
    body.append(kit.lathe("BandThin", [(0.0285, 0.0235), (0.0295, 0.0235), (0.0295, 0.0250), (0.0285, 0.0250)], "polymer", segments=48))
    for k in range(12):         # dispersal slots around the dome
        a = 2 * math.pi * (k + 0.5) / 12
        c, s = math.cos(a), math.sin(a)
        body.append(kit.cylinder("Slot", (c * 0.0232, s * 0.0232, 0.0351), (c * 0.0180, s * 0.0180, 0.0380), 0.0011, "bore", segments=8))
    for k in range(16):         # vent dots in the middle of the can
        a = 2 * math.pi * k / 16
        c, s = math.cos(a), math.sin(a)
        for z in (-0.0165, -0.0065):
            body.append(kit.cylinder("Vent", (c * 0.0285, s * 0.0285, z), (c * 0.0294, s * 0.0294, z), 0.0018, "bore", segments=12))
    path = spoon_start(0.040) + [(0, 0.0235, 0.0440), (0, 0.0300, 0.0395), (0, 0.0322, 0.0330), (0, 0.0322, 0.0100), (0, 0.0322, -0.0100), (0, 0.0335, -0.0170)]
    head, spoon, pin, grab = fuze(0.040, path)
    body = kit.join("Body", *body, head)
    return root, body, spoon, pin, grab


for name, build in (("vr_grenade_frag", frag), ("vr_grenade_stun", stun), ("vr_grenade_chaff", chaff)):
    root, body, spoon, pin, grab = build()
    for part in (body, spoon, pin):
        kit.parent(part, root)
    kit.empty("RingGrab", grab, root)
    kit.finish(name, out_dir, previews=[("view", dict(target=(0, 0, 0.0), distance=0.34, azimuth=40, elevation=16))])
