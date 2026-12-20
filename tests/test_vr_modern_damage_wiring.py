"""Modern VR "No damage cooldown (enemies only)": checks that every Genome soldier family is
wired to mgs_modern_damage and that the patch is part of the reproducible vendor stack."""
import json
import pathlib
import re
import sys
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
SOURCE = ROOT / "vendor" / "mgs" / "source"
PATCH = "patches/mgs-vr-modern-damage.patch"

# family: CheckDamage file, action file, knock-back, floor, getting up, death, set-mode call,
# target expression. The first four are vendor code; the last three are the mod's reconstructions.
FAMILIES = {
    "enemy": ("enemy/check.c", "enemy/action.c", "s00a_command_800C78E0",
              "s00a_command_800C7498", "s00a_command_800C76C4", "s00a_command_800C8054", "SetMode"),
    "zako11a": ("animal/zako11a/action.c", "animal/zako11a/action.c", "s11a_800CC70C",
                "s11a_800CC2AC", "s11a_800CC4EC", "s11a_800CCE1C", "SetMode"),
    "zako11e": ("animal/zako11e/zk11echeck.c", "animal/zako11e/zk11eaction.c", "s11e_zk11ecom_800D649C",
                "s11e_zk11ecom_800D603C", "s11e_zk11ecom_800D627C", "s11e_zk11ecom_800D6BD8", "SetZakoMode"),
    "zako11f": ("animal/zako11f/action.c", "animal/zako11f/action.c", "s11i_asiato_800CBACC",
                "s11i_asiato_800CB678", "s11i_asiato_800CB8B8", "s11i_asiato_800CC218", "SetZako11FMode"),
    "zako14 (s14e)": ("overlays/s14e/animal/zako14/action.c", "overlays/s14e/animal/zako14/damage.c",
                      "s14e_800C8CF8", "s14e_800C8898", "s14e_800C8AD8", "s14e_800C94A8", "SetMode"),
    "guard (s19a)": ("overlays/s19a/guard/damage.c", "overlays/s19a/guard/reaction.c", "s19a_800D0048",
                     "s19a_800CFBF0", "s19a_800CFE30", "s19a_800D073C", "ModernSetDead"),
    "zako (s03d)": ("overlays/s03d/animal/zako/zako.c", "overlays/s03d/animal/zako/zako.c", "s03d_800CFB04",
                    "s03d_800CF68C", "s03d_800CF90C", "s03d_800D01C4", "S03dSetAction"),
}
TARGETS = {"zako (s03d)": "work->field_8FC"}



def reaction(target):
    return f"{target}->class = MgsModernReactionClass( {target}->class, {target}->vital );"


def read(rel):
    return (SOURCE / rel).read_text(encoding="utf-8", errors="replace").replace("\r\n", "\n")


def body(text, name):
    """Returns the body of the function definition `name` (not a prototype)."""
    match = re.search(r"^void\s+" + re.escape(name) + r"\s*\([^;{]*\)\s*\n\{", text, re.M)
    if not match:
        raise AssertionError(f"definition of {name} not found")
    depth, start = 0, match.end() - 1
    for index in range(start, len(text)):
        if text[index] == "{":
            depth += 1
        elif text[index] == "}":
            depth -= 1
            if depth == 0:
                return text[start:index + 1]
    raise AssertionError(f"unterminated {name}")


def native_blocks(text):
    return "\n".join(re.findall(r"#ifdef MGS_NATIVE\n(.*?)#endif", text, re.S))


class SoldierWiring(unittest.TestCase):
    def test_families(self):
        for family, (check, action, thrown, floor, getup, dead, set_mode) in FAMILIES.items():
            with self.subTest(family=family):
                target = TARGETS.get(family, "work->target")
                REACTION = reaction(target)
                check_text = read(check)
                action_text = read(action)
                for text in {check_text, action_text}:
                    self.assertIn('#include "mgs_modern_damage.h"', native_blocks(text))

                # CheckDamage: the frame the hit is read no longer drops TARGET_POWER.
                self.assertRegex(check_text, r"class = (TARGET_AVAIL|1) ?;\n#ifdef MGS_NATIVE\n.*\n\s*"
                                 + re.escape(REACTION))
                self.assertNotRegex(check_text, r"class = (TARGET_AVAIL|1) ?;\n\s*return 1;",
                                    "every CheckDamage exit must keep the soldier hittable")

                # Thrown: open to hits, lethal ones are handled by the existing landing check.
                thrown_body = body(action_text, thrown)
                self.assertIn(REACTION, native_blocks(thrown_body))
                self.assertIn("ModernDownedHit( work );", native_blocks(thrown_body))
                # (the guard and the s03d zako spell the landing check differently)
                self.assertRegex(thrown_body, r"vital\s*(<=|>)\s*0")

                # Lying and getting up: open to hits, a lethal hit kills where he lies.
                for state in (floor, getup):
                    native = native_blocks(body(action_text, state))
                    self.assertIn(REACTION, native, state)
                    self.assertRegex(native, r"if \( ModernDownedHit\( work \) == MGS_MODERN_DOWN_LETHAL \)\s*\{\s*"
                                     + set_mode + r"\( work(, " + dead + r")? \);\s*return;", state)

                helper = re.search(r"static int ModernDownedHit\( \w+ \*work \)\n\{.*?\n\}", action_text, re.S)
                self.assertIsNotNone(helper)
                helper = helper.group(0)
                self.assertIn("target = " + target + ";", helper)
                self.assertIn("MgsModernDownedHit( target->damaged, target->vital )", helper)
                self.assertIn("target->damaged &= ~TARGET_POWER;", helper)
                self.assertIn("target->damage = 0;", helper)
                self.assertIn("SE_V_ENE_KILLED", helper)

    def test_guard_dead_mode(self):
        helper = re.search(r"static void ModernSetDead\( S19Work \*work \)\n\{.*?\n\}",
                           read("overlays/s19a/guard/reaction.c"), re.S)
        self.assertIsNotNone(helper)
        self.assertIn("work->action = s19a_800D073C;", helper.group(0))
        self.assertIn("work->time = 0;", helper.group(0))

    def test_family_death_hooks(self):
        # Kills while down must report like the original kills of these families.
        self.assertIn("GCL_ExecProc( work->field_C48, 0 );",
                      re.search(r"static int ModernDownedHit.*?\n\}", read("animal/zako11e/zk11eaction.c"), re.S).group(0))
        self.assertIn("s11i_zk11fcom_800D0DB8();",
                      re.search(r"static int ModernDownedHit.*?\n\}", read("animal/zako11f/action.c"), re.S).group(0))

    def test_only_soldiers(self):
        # Snake, Meryl and the bosses keep their original hit reactions.
        for rel in ("chara/snake/sna_init.c", "enemy/merylcheck.c", "enemy/merylaction.c",
                    "okajima/wolf/wolf2.c", "animal/liquid/liquid_action.c"):
            path = SOURCE / rel
            if path.exists():
                self.assertNotIn("MgsModernReactionClass", read(rel), rel)
                self.assertNotIn("MgsModernDownedHit", read(rel), rel)

    def test_patch_stack(self):
        lock = json.loads((ROOT / "sources.lock.json").read_text(encoding="utf-8"))
        mgs = next(repo for repo in lock["repositories"] if repo["path"] == "vendor/mgs")
        self.assertIn(PATCH, mgs["patches"])
        patch = (ROOT / PATCH).read_text(encoding="utf-8")
        for family, (check, action, *_) in FAMILIES.items():
            self.assertIn("+++ b/source/" + check, patch, family)
            self.assertIn("+++ b/source/" + action, patch, family)

    def test_build(self):
        cmake = (ROOT / "CMakeLists.txt").read_text(encoding="utf-8")
        library = re.search(r"add_library\(mgs_game STATIC[^)]*\)", cmake).group(0)
        self.assertIn("src/mgs_modern_damage.c", library)
        self.assertIn("add_test(NAME mgs_modern_damage_test", cmake)
        self.assertIn("test_vr_modern_damage_wiring.py", cmake)


if __name__ == "__main__":
    sys.exit(unittest.main())
