"""The C4 remote leaves the hand when no charge is set: the game must say whether one still is.

bakudan.c counts the charges set; mgs_godot_vr.c sends it as MGS_VR_VIEW_C4_SET in the view flags
and vr_rig.gd hands it to vr_ordnance.gd. The behaviour is in
renderers/godot/project/tests/vr_ordnance_test.gd.
"""
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GODOT = ROOT / "renderers" / "godot" / "project"


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8").replace("\r\n", "\n")


class C4RemoteWiring(unittest.TestCase):
    def test_flag_is_the_same_on_both_sides(self):
        header = read(ROOT / "include" / "mgs_vr.h")
        native = re.search(r"MGS_VR_VIEW_C4_SET = (\d+)u", header)
        godot = re.search(r"const VIEW_C4_SET := (\d+)", read(GODOT / "vr_rig.gd"))
        self.assertIsNotNone(native)
        self.assertIsNotNone(godot)
        self.assertEqual(native.group(1), godot.group(1))
        others = re.findall(r"MGS_VR_VIEW_(?!C4_SET)\w+ = (\d+)u", header)
        self.assertNotIn(native.group(1), others)

    def test_game_reports_the_charges(self):
        native = read(ROOT / "src" / "mgs_godot_vr.c")
        self.assertRegex(native, r"if \(bakudan_count_8009F42C > 0\)\s+flags \|= MGS_VR_VIEW_C4_SET;")

    def test_remote_hears_it(self):
        rig = read(GODOT / "vr_rig.gd")
        self.assertIn("ordnance.charges_set = (native_flags & VIEW_C4_SET) != 0", rig)
        self.assertIn("ordnance.c4_owned = inventory.c4_owned()", rig)

    def test_regressions_run_with_the_others(self):
        runner = read(ROOT / "tools" / "test-godot.ps1")
        self.assertIn("vr_ordnance_test", runner)
        self.assertIn("vr_last_item_test", runner)
        self.assertIn("vr_c4_remote_test", runner)
        self.assertIn("vr_c4_remote_left_test", runner)

    def test_backpack_reaches_the_remote(self):
        rig = read(GODOT / "vr_rig.gd")
        for line in ("remote_side = ordnance.remote_side", "remote_put_away = ordnance.put_remote_away",
                     "remote_waits = ordnance.remote_waits", "remote_take = ordnance.take_remote"):
            self.assertIn(f"inventory.{line}", rig)

    def test_one_press_sets_off_one_charge(self):
        """What the emulated game of the Godot tests does; if this changes, so must they."""
        source = ROOT / "vendor" / "mgs" / "source" / "bullet" / "bakudan.c"
        if not source.exists():
            self.skipTest("vendor tree not prepared")
        text = read(source)
        self.assertIn("(time_last_press_8009F430 != GV_Time)", text)
        self.assertIn("time_last_press_8009F430 = GV_Time;", text)


if __name__ == "__main__":
    unittest.main()
