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

block = kit.box("Block", (-0.0255, -0.1395, -0.019), (0.0255, 0.1395, 0.019), "olive", bevel=0.003)
label = kit.box("Label", (-0.020, -0.060, 0.0188), (0.020, 0.060, 0.0196), "explosive")
tape = [kit.box("Tape", (-0.0262, y, -0.0196), (0.0262, y + 0.012, 0.0196), "rubber") for y in (-0.110, 0.098)]
receiver = kit.box("Receiver", (-0.020, -0.030, 0.019), (0.020, 0.030, 0.040), "polymer", bevel=0.003)
led = kit.box("Led", (-0.004, 0.020, 0.040), (0.004, 0.026, 0.042), "lens")
cap = kit.cylinder("BlastingCap", (0, -0.040, 0.010), (0, -0.090, 0.010), 0.0035, "aluminium", segments=10)
wire = kit.cylinder("Wire", (0, -0.030, 0.030), (0, -0.040, 0.012), 0.0012, "warning", segments=6)
charge = kit.join("Charge", block, label, *tape, receiver, led, cap, wire)

antenna = kit.cylinder("Antenna", (0.015, 0.025, 0.040), (0.015, 0.025, 0.110), 0.0018, "steel", segments=8)
kit.set_origin(antenna, (0.015, 0.025, 0.040))

# Remote, modelled beside the charge (moved into the hand by the game).
RX = 0.10
remote = kit.box("RemoteBody", (RX - 0.022, -0.045, -0.012), (RX + 0.022, 0.045, 0.012), "polymer", bevel=0.004)
r_ant = kit.cylinder("RemoteAntenna", (RX + 0.012, 0.045, 0.004), (RX + 0.012, 0.110, 0.004), 0.002, "steel", segments=8)
remote = kit.join("Remote", remote, r_ant)
button = kit.cylinder("RemoteButton", (RX, 0.010, 0.012), (RX, 0.010, 0.017), 0.008, "lens", segments=14)
cover = kit.box("RemoteCover", (RX - 0.012, -0.002, 0.012), (RX + 0.012, 0.022, 0.024), "warning", bevel=0.001)
kit.set_origin(cover, (RX, -0.002, 0.012))
kit.set_origin(remote, (RX, 0.0, 0.0))

for part in (charge, antenna, remote, button, cover):
    kit.parent(part, root)
kit.empty("StickFace", (0, 0, -0.019), root)

kit.finish("vr_c4", out_dir, previews=[("view", dict(target=(0.04, 0, 0.0), distance=0.50, azimuth=-60, elevation=35))])
