"""VR poison gas (s16d, after the last PAL key): game actor, wire and headset must agree.

takabe/gas_efct.c draws the gas as a ring on the flat picture, which the headset never shows
during gameplay. The actor also reports its colours (MgsVrNoteGas), mgs_godot_vr.c sends them at
bytes 688..695 of the VR state and vr_overlays.gd lays them over the eyes. The behaviour is in
mgs_vr_gas_test.c (native) and tests/vr_gas_test.gd (Godot).
"""
import json
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GODOT = ROOT / "renderers" / "godot" / "project"
PATCH = "patches/mgs-vr-gas.patch"


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8").replace("\r\n", "\n")


class GasWiring(unittest.TestCase):
    def test_actor_reports_gas(self):
        call = "MgsVrNoteGas(LLOAD(&ring->r0) & 0xffffff, LLOAD(&ring->r2) & 0xffffff, GV_Time);"
        self.assertIn(f"+    {call}", read(ROOT / PATCH))
        source = ROOT / "vendor" / "mgs" / "source" / "takabe" / "gas_efct.c"
        if not source.exists():
            self.skipTest("vendor tree not prepared")
        self.assertIn(call, read(source))

    def test_patch_is_in_the_stack(self):
        lock = json.loads(read(ROOT / "sources.lock.json"))
        patches = next(item["patches"] for item in lock["repositories"] if item["path"] == "vendor/mgs")
        self.assertIn(PATCH, patches)

    def test_wire_offset_matches(self):
        native = read(ROOT / "src" / "mgs_godot_vr.c")
        self.assertIn("offsetof(VrState, gas) == 688", native)
        self.assertIn("MgsVrGetGas(state.gas, GV_Time)", native)
        self.assertIn("const GAS_OFFSET := 688", read(GODOT / "vr_overlays.gd"))
        self.assertIn("overlays.read_state(payload, 404)", read(GODOT / "vr_rig.gd"))

    def test_gas_mask_rim_stays_black(self):
        # The gas mask is what the player wears here: its rim is drawn after the gas.
        self.assertIn("gas_material.render_priority = 80", read(GODOT / "vr_overlays.gd"))
        self.assertIn("rim_material.render_priority = 90", read(GODOT / "vr_vision.gd"))


if __name__ == "__main__":
    unittest.main()
