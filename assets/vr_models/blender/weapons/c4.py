"""C4 demolition charge (M112-style block) with a radio detonator and its hand-held remote,
original geometry from public dimensions.

Real reference: M112 block ~279 x 51 x 38 mm in an olive wrapper with an adhesive face.
Parts: Charge (block + blasting cap + receiver), Antenna (folds), Remote (separate object
held in the hand), RemoteButton (pressed to detonate), RemoteCover (flip guard).
Markers: StickFace (the adhesive side that sticks to walls/floors).

Run: blender -b --factory-startup --python c4.py -- <output dir> [--preview]
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import vr_model_kit as kit  # noqa: E402

out_dir = kit.out_dir_from_args(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "build"))
kit.reset()
root = kit.empty("C4", size=0.05)

parts = [kit.box("Block", (-0.0255, -0.1395, -0.019), (0.0255, 0.1395, 0.019), "olive", bevel=0.003)]
# Folded wrapper ends, seams along the sides, adhesive face underneath.
for s in (-1, 1):
    parts.append(kit.box("EndFold", (-0.0215, s * 0.1400 - 0.0007, -0.0140), (0.0215, s * 0.1400 + 0.0007, 0.0140), "olive", bevel=0.0005))
    for x0, x1 in ((-0.0215, 0.0), (0.0215, 0.0)):
        parts.append(kit.cylinder("FoldLine", (x0, s * 0.1406, 0.0140), (x1, s * 0.1406, 0.0), 0.0007, "polymer", segments=6))
    parts.append(kit.box("Seam", (s * 0.0256 - 0.0005, -0.1330, -0.0008), (s * 0.0256 + 0.0005, 0.1330, 0.0008), "polymer"))
parts.append(kit.box("Adhesive", (-0.0215, -0.1330, -0.0197), (0.0215, 0.1330, -0.0188), "cloth"))
parts.append(kit.box("Label", (-0.0205, -0.0790, 0.0186), (0.0205, 0.0790, 0.0195), "explosive"))
for y0, y1 in ((-0.0750, -0.0735), (0.0735, 0.0750)):
    parts.append(kit.box("LabelLine", (-0.0190, y0, 0.0193), (0.0190, y1, 0.0198), "polymer"))
for k in range(4):
    parts.append(kit.box("LabelText", (-0.0160, 0.0430 + k * 0.0070, 0.0193), (0.0160 - 0.0050 * (k % 2), 0.0455 + k * 0.0070, 0.0198), "polymer"))
for k in range(5):
    parts.append(kit.box("Hazard", (-0.0190 + k * 0.0080, -0.0700, 0.0193), (-0.0150 + k * 0.0080, -0.0640, 0.0198), "warning"))
# Straps with stitched edges and a friction buckle.
for y in (-0.104, 0.104):
    parts.append(kit.box("Strap", (-0.0263, y - 0.0075, -0.0198), (0.0263, y + 0.0075, 0.0198), "rubber", bevel=0.0006))
    for e in (-0.0060, 0.0060):
        parts.append(kit.box("Stitch", (-0.0266, y + e - 0.0005, -0.0201), (0.0266, y + e + 0.0005, 0.0201), "polymer"))
    parts.append(kit.box("Buckle", (-0.0110, y - 0.0095, 0.0192), (0.0110, y + 0.0095, 0.0218), "steel", bevel=0.0010))
    parts.append(kit.box("BuckleSlot", (-0.0075, y - 0.0060, 0.0212), (0.0075, y + 0.0060, 0.0221), "bore"))
# Receiver on the block: base plate, case, lit window, key switch, lamp, ribs, screws.
parts += [kit.box("ReceiverBase", (-0.0225, -0.0330, 0.0190), (0.0225, 0.0330, 0.0215), "slide", bevel=0.0008),
          kit.box("Receiver", (-0.0200, -0.0300, 0.0205), (0.0200, 0.0300, 0.0395), "polymer", bevel=0.0030),
          kit.box("WindowFrame", (-0.0130, -0.0170, 0.0388), (0.0130, -0.0030, 0.0403), "slide", bevel=0.0005), kit.box("Window", (-0.0110, -0.0150, 0.0400), (0.0110, -0.0050, 0.0406), "screen"),
          kit.cylinder("LedRim", (0, 0.0220, 0.0390), (0, 0.0220, 0.0405), 0.0042, "steel", segments=24), kit.sphere("Led", (0, 0.0220, 0.0403), 0.0030, "lens", segments=18, rings=10),
          kit.cylinder("KeySwitch", (-0.0110, 0.0100, 0.0390), (-0.0110, 0.0100, 0.0408), 0.0048, "steel", segments=24), kit.box("KeySlot", (-0.0116, 0.0070, 0.0406), (-0.0104, 0.0130, 0.0411), "bore"),
          kit.cylinder("AntennaBase", (0.0150, 0.0250, 0.0385), (0.0150, 0.0250, 0.0420), 0.0044, "slide", segments=20)]
for s in (-1, 1):
    parts += [kit.box("ReceiverRib", (s * 0.0202 - 0.0006, -0.0220 + k * 0.0080, 0.0240), (s * 0.0202 + 0.0006, -0.0190 + k * 0.0080, 0.0345), "rubber") for k in range(6)]
    parts += [kit.cylinder("Screw", (s * 0.0205, y, 0.0212), (s * 0.0205, y, 0.0222), 0.0016, "steel", segments=12) for y in (-0.0312, 0.0312)]
# Cap in its well with looped wires from the receiver.
parts += [kit.cylinder("CapWell", (0, -0.0640, 0.0180), (0, -0.0640, 0.0215), 0.0065, "slide", segments=24), kit.cylinder("BlastingCap", (0, -0.0640, 0.0205), (0, -0.0640, 0.0285), 0.0035, "aluminium", segments=20),
          kit.cylinder("CapTop", (0, -0.0640, 0.0280), (0, -0.0640, 0.0300), 0.0026, "rubber", segments=16)]
for x, color in ((-0.0045, "red"), (0.0045, "warning")):
    parts.append(kit.tube("Wire", kit.curve((x, -0.0295, 0.0290), (x * 1.6, -0.0520, 0.0430), (x * 0.25, -0.0640, 0.0295), 8), 0.0010, color))
    parts.append(kit.cylinder("Terminal", (x, -0.0288, 0.0290), (x, -0.0315, 0.0290), 0.0019, "brass", segments=14))
charge = kit.join("Charge", *parts)

antenna = kit.join("Antenna", kit.cylinder("AntennaLow", (0.015, 0.025, 0.040), (0.015, 0.025, 0.066), 0.0020, "slide", segments=14), kit.cylinder("AntennaMid", (0.015, 0.025, 0.066), (0.015, 0.025, 0.090), 0.0015, "steel", segments=12),
                   kit.cylinder("AntennaTop", (0.015, 0.025, 0.090), (0.015, 0.025, 0.108), 0.0010, "steel", segments=10), kit.sphere("AntennaTip", (0.015, 0.025, 0.1085), 0.0020, "rubber", segments=12, rings=8))
kit.set_origin(antenna, (0.015, 0.025, 0.040))

# Remote, modelled beside the charge (moved into the hand by the game).
RX = 0.10
remote = [kit.box("RemoteBody", (RX - 0.0215, -0.045, -0.0115), (RX + 0.0215, 0.045, 0.0115), "polymer", bevel=0.004),
          kit.box("RemoteFace", (RX - 0.0175, -0.0400, 0.0108), (RX + 0.0175, 0.0405, 0.0122), "slide", bevel=0.0006),
          kit.box("RemoteBack", (RX - 0.0165, -0.0360, -0.0122), (RX + 0.0165, 0.0300, -0.0110), "slide", bevel=0.0005),
          kit.cylinder("ButtonWell", (RX, 0.010, 0.0118), (RX, 0.010, 0.0130), 0.0105, "steel", segments=32),
          kit.box("HingeBlock", (RX - 0.0130, -0.0055, 0.0118), (RX + 0.0130, -0.0025, 0.0145), "steel", bevel=0.0006),
          kit.cylinder("AntennaFoot", (RX + 0.012, 0.0430, 0.004), (RX + 0.012, 0.0490, 0.004), 0.0042, "slide", segments=20),
          kit.cylinder("AntennaLow", (RX + 0.012, 0.0480, 0.004), (RX + 0.012, 0.0800, 0.004), 0.0020, "slide", segments=14), kit.cylinder("AntennaTop", (RX + 0.012, 0.0800, 0.004), (RX + 0.012, 0.1080, 0.004), 0.0013, "steel", segments=12),
          kit.sphere("AntennaTip", (RX + 0.012, 0.1085, 0.004), 0.0022, "rubber", segments=12, rings=8)]
for k, color in enumerate(("green", "red")):
    remote.append(kit.sphere("Lamp", (RX - 0.0100 + k * 0.0200, 0.0330, 0.0122), 0.0022, color, segments=14, rings=8))
for k in range(5):          # thumb ribs, side grips
    remote.append(kit.box("ThumbRib", (RX - 0.0130, -0.0350 + k * 0.0050, 0.0120), (RX + 0.0130, -0.0328 + k * 0.0050, 0.0130), "rubber", bevel=0.0004))
    for s in (-1, 1):
        remote.append(kit.box("SideRib", (RX + s * 0.0216 - 0.0006, -0.0300 + k * 0.0100, -0.0060), (RX + s * 0.0216 + 0.0006, -0.0250 + k * 0.0100, 0.0060), "rubber", bevel=0.0003))
for s in (-1, 1):
    for y in (-0.0370, 0.0375):
        remote.append(kit.cylinder("Screw", (RX + s * 0.0150, y, 0.0118), (RX + s * 0.0150, y, 0.0126), 0.0015, "steel", segments=12))
remote = kit.join("Remote", *remote)
button = kit.join("RemoteButton", kit.cylinder("ButtonBody", (RX, 0.010, 0.012), (RX, 0.010, 0.0160), 0.008, "lens", segments=32), kit.cylinder("ButtonTop", (RX, 0.010, 0.0160), (RX, 0.010, 0.0170), 0.008, "lens", segments=32, cap_radius=0.0068))
# Flip guard: an open frame of thin walls over the button, hinged at the back.
cx0, cx1, cy0, cy1 = RX - 0.012, RX + 0.012, -0.002, 0.022
cover = [kit.box("CoverTop", (cx0, cy0, 0.0222), (cx1, cy1, 0.0240), "warning", bevel=0.0005), kit.box("CoverL", (cx0, cy0, 0.0130), (cx0 + 0.0015, cy1, 0.0235), "warning"), kit.box("CoverR", (cx1 - 0.0015, cy0, 0.0130), (cx1, cy1, 0.0235), "warning"),
         kit.box("CoverFront", (cx0, cy1 - 0.0015, 0.0130), (cx1, cy1, 0.0235), "warning"), kit.box("CoverLip", (RX - 0.0070, cy1 - 0.0005, 0.0150), (RX + 0.0070, cy1 + 0.0020, 0.0175), "warning", bevel=0.0005),
         kit.cylinder("CoverHinge", (cx0, cy0, 0.0140), (cx1, cy0, 0.0140), 0.0016, "steel", segments=16)]
cover += [kit.box("CoverStripe", (RX - 0.0095 + k * 0.0070, cy0 + 0.003, 0.0238), (RX - 0.0060 + k * 0.0070, cy1 - 0.003, 0.0243), "polymer") for k in range(3)]
cover = kit.join("RemoteCover", *cover)
kit.set_origin(cover, (RX, -0.002, 0.012))
kit.set_origin(remote, (RX, 0.0, 0.0))

for part in (charge, antenna, remote, button, cover):
    kit.parent(part, root)
kit.empty("StickFace", (0, 0, -0.019), root)

kit.finish("vr_c4", out_dir, previews=[("view", dict(target=(0.04, 0, 0.0), distance=0.50, azimuth=-60, elevation=35))])
