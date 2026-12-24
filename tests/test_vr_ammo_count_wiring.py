"""The rounds on the VR watch: the game must report, and accept, a gun's full load.

GM_MagazineMax loses the chambered round after a shot and in a gun drawn after an empty one, and
GM_Magazine is the old gun's until Snake draws the new one. MgsVrMainMagazine (vr_dual.c) gives
the headset the full load and the rounds the gun will really have; the counting itself is tested
in renderers/godot/project/tests/vr_ammo_count_test.gd.
"""
import json
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PATCH = "patches/mgs-vr-ammo-count.patch"


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8").replace("\r\n", "\n")


class AmmoCountWiring(unittest.TestCase):
    def test_patch_is_in_the_stack(self):
        lock = json.loads(read(ROOT / "sources.lock.json"))
        patches = next(item["patches"] for item in lock["repositories"] if item["path"] == "vendor/mgs")
        self.assertIn(PATCH, patches)
        patch = read(ROOT / PATCH)
        self.assertIn("+int MgsVrMainMagazine(int *ammo, int *loaded)", patch)
        self.assertIn("GM_MagazineMax = full;", patch)

    def test_state_reports_the_full_load(self):
        native = read(ROOT / "src" / "mgs_godot_vr.c")
        self.assertIn("full = MgsVrMainMagazine(&ammo, &loaded)", native)
        self.assertIn("state.magazine_max = full;", native)

    def test_watch_shows_the_guns(self):
        rig = read(ROOT / "renderers" / "godot" / "project" / "vr_rig.gd")
        self.assertIn("watch.set_guns(_guns_in_hands())", rig)
        self.assertIn("vr_ammo_count_test", read(ROOT / "tools" / "test-godot.ps1"))


if __name__ == "__main__":
    unittest.main()
