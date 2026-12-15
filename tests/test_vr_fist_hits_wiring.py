"""VR fists: the renderer flags closed fists, the native side hits what they touch.

In play a closed empty hand (trigger + grip) is a fist. vr_rig.gd sets FIST_LEFT / FIST_RIGHT in
the reply word at byte 128 (beside HEAD_VALID); the fist points are the hands' touch points
(lob_from / lob_step). game/camera.c hits the enemy a fist touches with the punch's power
target (a_mode 3), the third quick hit in a row as the kick (a_mode 4), and no punch animation
takes the pad: Snake keeps walking. Circle stays for the cinema screen and the torture only.
Liquid's blows take 15% less of Snake's life in VR.
"""
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RIG = ROOT / "renderers" / "godot" / "project" / "vr_rig.gd"
SOURCE = ROOT / "vendor" / "mgs" / "source"


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8")


def constant(text: str, name: str) -> int:
    match = re.search(rf"^const {name} := (\d+)", text, re.M)
    if match is None:
        match = re.search(rf"#define {name} (\d+)u", text)
    assert match is not None, name
    return int(match.group(1))


class FistHitsWiring(unittest.TestCase):
    def test_fist_bits_match(self):
        rig = read(RIG)
        header = read(ROOT / "include" / "mgs_vr.h")
        for name, native in (("FIST_LEFT", "MGS_VR_FIST_LEFT"), ("FIST_RIGHT", "MGS_VR_FIST_RIGHT")):
            self.assertEqual(constant(rig, name), constant(header, native))
        self.assertEqual(constant(rig, "HEAD_VALID"), constant(header, "MGS_VR_HEAD_VALID"))
        self.assertIn("reply.encode_u32(128, head_flags)", rig)
        self.assertIn("var head_flags := fist_bits", rig)

    def test_gameplay_swing_does_not_press_circle(self):
        rig = read(RIG)
        self.assertIn("if cinema_punch or torture_active:\n\t\t\t\tpunch_queue", rig.replace("\r\n", "\n"))
        self.assertNotIn("punch_face", rig)

    def test_native_hits(self):
        camera = read(SOURCE / "game" / "camera.c")
        self.assertIn("GM_SetPowerTarget(&hit, POWER_CONST, kick ? 4 : 3, 0, kick ? 3 : 1, &force);", camera)
        self.assertIn("kick = fist_combo >= 3;", camera)
        self.assertIn("FirstPersonFistHits(1);", camera)
        self.assertIn("int GM_NativeFistTouches(SVECTOR *centre, SVECTOR *size)", read(SOURCE / "game" / "target.c"))

    def test_liquid_blows_reduced(self):
        action = read(SOURCE / "animal" / "liquid" / "liquid_action.c")
        self.assertIn("((int)(d) * 85 + 50) / 100", action)
        strike = action.split("int liquid_800C80B8", 1)[0]
        calls = re.findall(r"GM_SetPowerTarget\(&work->strike, [^;]*;", strike)
        self.assertEqual(len(calls), 10)
        for call in calls:
            self.assertIn("VR_LIQUID_HIT(", call)

    def test_combo_window_is_a_quarter_second(self):
        # His ask 2026-12-13: slow punches (a pause between them) must not chain into the kick.
        # The game runs 60 frames a second: 15 frames = 0.25 s between hits.
        camera = read(SOURCE / "game" / "camera.c")
        self.assertEqual(int(re.search(r"#define VR_FIST_COMBO (\d+)", camera).group(1)), 15)
        self.assertIn("GV_Time - fist_last_hit <= VR_FIST_COMBO ? fist_combo + 1 : 1", camera)

    def test_fists_strike_on_snakes_map(self):
        # The camera acts with GM_CurrentMap = 0 (libgv/actor.c clears it after each actor):
        # without Snake's map no target ever overlaps the fist.
        camera = read(SOURCE / "game" / "camera.c")
        body = camera[camera.index("static void FirstPersonFistHits("):]
        body = body[:body.index("\n}\n")]
        self.assertIn("GM_CurrentMap = GM_PlayerControl->map->index;", body)
        self.assertIn("GM_CurrentMap = saved_map;", body)

    def test_bosses_are_thrown_not_choked(self):
        header = read(ROOT / "include" / "mgs_vr.h")
        rig = read(RIG)
        self.assertEqual(constant(rig, "VIEW_BOSS"), int(re.search(r"MGS_VR_VIEW_BOSS = (\d+)u", header).group(1)))
        self.assertIn("inventory.boss = (native_flags & VIEW_BOSS) != 0", rig)
        self.assertIn("flags |= MGS_VR_VIEW_BOSS;", read(ROOT / "src" / "mgs_godot_vr.c"))
        for path in (SOURCE / "animal" / "liquid" / "liquid_core.c", SOURCE / "overlays" / "s08b" / "animal" / "ninja" / "ninja.c"):
            text = read(path)
            self.assertIn("MgsVrSetBoss(1);", text)
            self.assertIn("MgsVrSetBoss(0);", text)
        self.assertIn("if boss: hand[\"judo\"] = true", read(RIG.parent / "vr_inventory.gd"))


if __name__ == "__main__":
    unittest.main()
