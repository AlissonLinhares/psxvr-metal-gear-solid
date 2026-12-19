"""Cross-layer wiring of the VR M60 (include/mgs_vr_m60.h): the native code, flags and sound
agree with the Godot side, the vendor hooks are in place and recorded in the patch stack, and
the escape jeep's models are edited in VR."""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
GODOT = ROOT / "renderers" / "godot" / "project"
VENDOR = ROOT / "vendor" / "mgs" / "source"
failures = []


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8", errors="replace")


def check(condition: bool, message: str) -> None:
    if not condition:
        failures.append(message)


def define(text: str, name: str) -> str:
    match = re.search(r"#define\s+%s\s+(.+)" % name, text)
    return match.group(1).strip() if match else ""


header = read(ROOT / "include" / "mgs_vr_m60.h")
guns = read(GODOT / "vr_guns.gd")
rig = read(GODOT / "vr_rig.gd")

# Code 11 on both sides, outside the game's weapons (0..10).
check(define(header, "MGS_VR_M60") == "11", "mgs_vr_m60.h MGS_VR_M60 is not 11")
check("const M60 := 11" in guns, "vr_guns.gd M60 is not 11")
# View flag bits.
check(define(header, "MGS_VR_VIEW_M60") == "(1u << 20)", "MGS_VR_VIEW_M60 is not bit 20")
check(define(header, "MGS_VR_VIEW_M60_HALF") == "(1u << 21)" and "const VIEW_M60_HALF := 1 << 21" in rig,
      "The half-scale tunnel flag differs between mgs_vr_m60.h and vr_rig.gd")
check(define(header, "MGS_VR_VIEW_M60_GUNNER") == "(1u << 22)" and "const VIEW_M60_GUNNER := 1 << 22" in rig,
      "The jeep gunner flag differs between mgs_vr_m60.h and vr_rig.gd")
check("const VIEW_M60 := 1 << 20" in rig, "vr_rig.gd M60 view bit differs")
other_bits = [int(b) for name, b in re.findall(r"const (VIEW_\w+) := 1 << (\d+)", rig) if "M60" not in name]
check(not {20, 21, 22} & set(other_bits), "Another view flag uses bit 20/21/22")
check("MgsVrM60ViewFlags(GV_Time)" in read(ROOT / "src" / "mgs_godot_vr.c"), "mgs_godot_vr.c does not send the M60 flags")
# The jeep gun's sound, the big flash.
check(define(header, "MGS_VR_M60_SE") == "46", "M60 sound is not the jeep gun's SE 46")
check('"flash": 3.0' in guns and '"endless": true' in guns, "vr_guns.gd M60 not endless with a big flash")

# Vendor hooks.
m60 = read(VENDOR / "chara" / "snake" / "vr_m60.c")
check("MGS_VR_M60_SE" in m60 and "AN_SetFlashScale(MgsVrM60FlashScale(GV_Time));" in m60, "vr_m60.c lacks the sound / the flash sized for the scene")
sna = read(VENDOR / "chara" / "snake" / "sna_init.c")
m60_at = sna.find("MgsVrM60Act(&work->control)")
dual_at = sna.find("MgsVrDualAct(&work->control")
check(0 <= m60_at < dual_at, "sna_init.c: MgsVrM60Act must run before MgsVrDualAct")
# Regression (Alisson 2026-12-14: the M60 held early shot the drums and skipped the scene): no
# M60T1 box, no "all weapons" M60, no lasting unlock. It exists only on the jeep (kept so on
# 2026-12-19: "A M60 fica no peito", the all weapons unlock was reverted).
item = read(VENDOR / "game" / "item.c")
check("M60" not in item and "m60" not in item, "item.c still has the M60T1 box")
m60_source = read(ROOT / "src" / "mgs_vr_m60.c")
check("MgsAllWeaponsEnabled" not in m60_source and "box" not in m60_source.lower(), "mgs_vr_m60.c: the M60 is given outside the jeep")
main_c = read(ROOT / "src" / "main.c")
check("MgsAllWeaponsConfigure(options.all_weapons);" in main_c and 'strcmp(name, "--all-weapons")' in main_c, "main.c does not take --all-weapons")
check('arguments.Add("--all-weapons 1")' in read(ROOT / "launcher" / "GameLaunch.cs"), "Launcher does not pass --all-weapons")
# The MP5 SD beside the FA-MAS with all weapons on any level, in VR (Alisson 2026-12-19).
check("MgsAllWeaponsConfigureVr(options.vr);" in main_c, "main.c does not tell the rifles option it runs in VR")
godot_vr = read(ROOT / "src" / "mgs_godot_vr.c")
check("if (GM_GameLevel < 0 || MgsBothRiflesOffered(GM_GameLevel))" in godot_vr and
      "MgsBothRiflesOffered(GM_GameLevel) ? MGS_VR_VIEW_BOTH_RIFLES : 0" in godot_vr,
      "mgs_godot_vr.c does not offer both rifles with all weapons")
check("const VIEW_VERY_EASY := 4" in rig and "const VIEW_BOTH_RIFLES := 16" in rig and "const VIEW_FAMAS := 32" in rig,
      "vr_rig.gd rifle flags differ from mgs_vr.h")
check("(GM_GameLevel < 0 || MgsBothRiflesOffered(GM_GameLevel))" in read(VENDOR / "chara" / "snake" / "vr_dual.c"),
      "vr_dual.c: a second MP5 SD outside VERY EASY counts as an FA-MAS")
famas_c = read(VENDOR / "weapon" / "famas.c")
check("id = GM_GameLevel < 0 ? MP5SD_MODEL : FAMAS_MODEL;" in famas_c,
      "famas.c: the MP5 SD outside VERY EASY asks for a model the stage does not carry")
for name, text in [("mgs-vr-famas.patch", "MP5SD_MODEL : FAMAS_MODEL"), ("mgs-vr-dual-wield.patch", "MgsBothRiflesOffered(GM_GameLevel)")]:
    check(text in read(ROOT / "patches" / name), "%s does not record the all weapons rifles" % name)
check("vr_unlocks" not in rig and "M60_BOX" not in rig, "vr_rig.gd keeps an M60 unlock")
check("M60" not in read(ROOT / "launcher" / "Launcher.cs"), "Launcher still offers the M60")
# The tunnel (s19b) gunner reports its half-size scene, the garage's (s19a) does not.
check("MgsVrM60MarkGunner(GV_Time, 0);" in read(VENDOR / "overlays" / "s19a" / "props_snake.c"), "s19a gunner not full size")
check("MgsVrM60MarkGunner(GV_Time, 1);" in read(VENDOR / "overlays" / "s19b" / "takabe" / "jeep_sne" / "jeep_sne.c"), "s19b gunner not half size")
check("MgsVrM60Gunner(GV_Time)" in read(VENDOR / "game" / "camera.c"), "camera.c: jeep gunner not first person")
check("GarageVrM60(work)" in read(VENDOR / "overlays" / "s19a" / "props_snake.c"), "s19a gunner does not fire the M60")
check("EscapeVrM60(work)" in read(VENDOR / "overlays" / "s19b" / "takabe" / "jeep_sne" / "jeep_sne.c"), "s19b gunner does not fire the M60")
# VR draws the tunnel's road pieces ahead (MgsVrM60RoadShown), the original rule otherwise.
srl = read(VENDOR / "overlays" / "s19b" / "takabe" / "jeep_srl.c")
check("if (!MgsVrM60RoadShown(relative, MgsVrEnabled()))" in srl, "jeep_srl.c does not draw the road ahead in VR")
check("vr_m60.obj" in read(ROOT / "vendor" / "mgs" / "build" / "linker_command_file.txt"), "vr_m60.obj not linked")

# Patch stack.
patch = read(ROOT / "patches" / "mgs-vr-m60.patch")
check("source/game/item.c" not in patch, "mgs-vr-m60.patch still changes item.c")
for path in ["source/chara/snake/vr_m60.c", "source/chara/snake/sna_init.c", "source/game/camera.c",
             "source/overlays/s19a/props_snake.c", "source/overlays/s19b/takabe/jeep_sne/jeep_sne.c", "source/overlays/s19b/takabe/jeep_srl.c", "build/linker_command_file.txt"]:
    check(path in patch, "mgs-vr-m60.patch does not cover %s" % path)
lock = read(ROOT / "sources.lock.json")
check(lock.find("patches/mgs-vr-dual-wield.patch") < lock.find("patches/mgs-vr-m60.patch"), "mgs-vr-m60.patch not after the dual wield patch")

# Godot: jeep models stripped at load, grips entry, test registered, launcher label.
check("VrJeepGun.strip(identity, node)" in read(GODOT / "scene_view.gd"), "scene_view.gd does not strip the jeep gun")
grips = json.loads(read(GODOT / "vr_grips.json"))["grips"]
check("weapon/m60" in grips and grips["weapon/m60"].get("model") == "vr_models/weapons/vr_gun_m60.glb", "vr_grips.json has no M60")
check((GODOT / "vr_models" / "weapons" / "vr_gun_m60.glb").exists(), "M60 model not installed")
check("vr_m60_test" in read(ROOT / "tools" / "test-godot.ps1"), "vr_m60_test not registered")

for failure in failures:
    print("FAIL:", failure)
print("MGS_VR_M60_WIRING checks failed=%d" % len(failures))
sys.exit(1 if failures else 0)
