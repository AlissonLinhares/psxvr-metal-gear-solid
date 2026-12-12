"""VR: the trigger of the hand holding the PAL key puts it in the terminal (s16d).

The three terminals under the Metal Gear hangar (script s16d ea54.g) are bound by
``ntrap <terminal> snake -m enter -d <dir> -s 0 -e { if (flag != 1) proc ... }``: no action
button, the enter bind runs once when Snake stands in the trap facing the screen, and the
proc checks ``GM_Item == IT_PalKey`` and the key's shape (GM_ShapeKeyState). In the headset the
key is taken out in front of the terminal, after that one run went by with nothing equipped,
so nothing happened. Now the key is equipped while held (vr_inventory.gd HELD_ON), its hand's
trigger is the "use" button (MGS_VR_USE, as an empty hand's at the elevators), and that press
runs the enter bind of the one terminal trap Snake is in or next to again (libhzd).
"""
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GODOT = ROOT / "renderers" / "godot" / "project"
PATCH = ROOT / "patches" / "mgs-vr-reach-grab.patch"


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8").replace("\r\n", "\n")


def added(section: str) -> str:
    """The new side of one file's hunks in the patch."""
    return "\n".join(line[1:] for line in section.splitlines() if line.startswith(("+", " ")) and not line.startswith("+++"))


def patch_file(name: str) -> str:
    text = read(PATCH)
    parts = re.split(r"(?m)^(?=diff --git )", text)
    match = [part for part in parts if part.startswith(f"diff --git a/{name} ")]
    if not match:
        raise AssertionError(f"{name} is not in {PATCH.name}")
    return added(match[0])


class PalTerminalWiring(unittest.TestCase):
    def test_bind_runs_terminal_enter_with_pal_key(self):
        bind = patch_file("source/libhzd/bind.c")
        body = bind[bind.index("int HZD_ExecVrPal(HZD_HDL *hzd, HZD_EVT *event, int inside, int run)"):]
        body = body[:body.index("\n}\n")]
        # Only with the PAL key equipped, Snake playable.
        self.assertIn("GM_Item != IT_PalKey || (GM_PlayerStatus & PLAYER_NOT_PLAYABLE)", body)
        # Conditional binds (facing / stance), never button binds (those are the elevator's).
        self.assertIn("!(pBind->field_B_param_e & 0x3) || (pBind->field_B_param_e & 0x4)", body)
        # A named trap only, the enter event, Snake's own binds.
        self.assertIn("pBind->field_4 == 0 || pBind->field_4 != event->object", body)
        self.assertIn("HashMatch(pBind->field_2_param_m, HASH_ENTER)", body)
        self.assertIn("HZD_ExecBind(pBind, event, HASH_ENTER, 0);", body)
        # Inside the trap it is marked as run, so HZD_ExecEvent does not run it again this frame.
        self.assertIn("if (inside && !(pBind->field_B_param_e & 0x40))", body)
        self.assertIn("pBind->field_8_param_i_c_flags |= 0x80;", body)

    def test_trap_picks_one_terminal_before_the_enter_check(self):
        trap = patch_file("source/libhzd/trap.c")
        self.assertIn("int HZD_ExecVrPal( HZD_HDL *hzd, HZD_EVT *ev, int inside, int run );", trap)
        event = trap[trap.index("static void ExecVrPalEvent( HZD_HDL *hzd, HZD_EVT *ev )"):]
        event = event[:event.index("\n}\n")]
        self.assertIn("if ( !HZD_VrUse || GM_Item != IT_PalKey ) return;", event)
        self.assertIn("if ( !inside && !NearTrap() ) continue;", event)
        self.assertIn("gap = inside ? -1 : TrapGap();", event)
        self.assertIn("HZD_ExecVrPal( hzd, ev, best_inside, 1 );", event)
        self.assertEqual(event.count("HZD_ExecVrPal( hzd, ev, best_inside, 1 )"), 1)
        enter = trap[trap.index("HZD_VrUse = MgsVrTakeUse();"):]
        self.assertLess(enter.index("ExecVrPalEvent( hzd, ev );"), enter.index("ExecEnterEvent( hzd, ev );"))
        self.assertLess(enter.index("ExecEnterEvent( hzd, ev );"), enter.index("HZD_VrUse = 0;"))

    def test_vendor_tree_matches_patch(self):
        for name in ("bind.c", "trap.c"):
            source = ROOT / "vendor" / "mgs" / "source" / "libhzd" / name
            if not source.exists():
                self.skipTest("vendor tree not prepared")
            self.assertIn("HZD_ExecVrPal", read(source))

    def test_godot_pal_hand_is_the_use_button(self):
        inventory = read(GODOT / "vr_inventory.gd")
        self.assertIn("const HELD_ON := [MINE_DETECTOR, ROPE, VrItems.PAL_KEY]", inventory)
        self.assertIn("const USED_BY_TRIGGER := [VrItems.PAL_KEY]", inventory)
        self.assertIn("func hand_uses(side: String) -> bool:", inventory)
        rig = read(GODOT / "vr_rig.gd")
        self.assertIn("inventory.hand_uses(pair[1]) and not inventory.grabbing()", rig)
        self.assertNotIn("inventory.hand_empty(pair[1]) and not inventory.grabbing() and not weapon_handler", rig)


if __name__ == "__main__":
    unittest.main()
