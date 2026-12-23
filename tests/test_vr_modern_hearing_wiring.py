"""Wiring of the Modern VR option "Soldiers more sensitive to noise" (MGS_MODERN_HEARING,
include/mgs_modern_hearing.h): every unsuppressed firearm marks its shot, every guard that hears
gunshots by distance accepts a marked shot from anywhere, the quiet guns are left alone, the
module is built into the game, and the vendor edits are recorded in the patch stack."""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
VENDOR = ROOT / "vendor" / "mgs" / "source"
failures = []


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8", errors="replace")


def check(condition: bool, message: str) -> None:
    if not condition:
        failures.append(message)


header = read(ROOT / "include" / "mgs_modern_hearing.h")
source = read(ROOT / "src" / "mgs_modern_hearing.c")
check("MgsModern(MGS_MODERN_HEARING)" in source, "mgs_modern_hearing.c is not gated by MGS_MODERN_HEARING")
check(re.search(r"#define\s+MGS_HEARING_GUNSHOT_POWER\s+200\b", header) is not None,
      "the gunshot power is not the original 200")
check('"MGS_MODERN_HEARING"' in read(ROOT / "src" / "mgs_vr_experience.c"),
      "mgs_vr_experience.c does not read MGS_MODERN_HEARING")

# Unsuppressed firearms: (file, how many marked shots, original noise lines that must stay).
shooters = [
    ("weapon/socom.c", 1, "SE_SOCOM_SHOT );\n#ifdef MGS_NATIVE\n            GM_SetNoise(MGS_GUNSHOT_NOISE(200,"),
    ("weapon/famas.c", 1, "GM_SetNoise(MGS_GUNSHOT_NOISE(200, &ctrl2->mov), 2, &ctrl2->mov);"),
    ("weapon/rifle.c", 1, "GM_SetNoise( MGS_GUNSHOT_NOISE( 100, &work->root_ctrl->mov ), 2,"),
    ("chara/snake/vr_dual.c", 3, "GM_SetNoise(MGS_GUNSHOT_NOISE(100, at), 2, at);"),
    ("chara/snake/vr_m60.c", 1, "GM_SetNoise(MGS_GUNSHOT_NOISE(200, at), 2, at);"),
]
for name, count, snippet in shooters:
    text = read(VENDOR / name)
    check(text.count("MGS_GUNSHOT_NOISE(") == count, "%s: expected %d marked shots, found %d" % (name, count, text.count("MGS_GUNSHOT_NOISE(")))
    check(snippet in text, "%s: the shot is not marked where expected" % name)
    check('#include "mgs_modern_hearing.h"' in text, "%s does not include mgs_modern_hearing.h" % name)
    # The suppressed SOCOM / MP5 SD and the empty click keep their quiet noise (power 5).
    for line in re.findall(r"GM_SetNoise\(\s*MGS_GUNSHOT_NOISE\(\s*5\b", text):
        check(False, "%s marks a quiet (power 5) noise as a gunshot" % name)

# The original game outside MGS_NATIVE (PSX build) keeps the original calls.
for name in ["weapon/socom.c", "weapon/famas.c", "weapon/rifle.c"]:
    text = read(VENDOR / name)
    check(text.count("#else\n") >= 1 and ("GM_SetNoise(200, 2," in text or "GM_SetNoise( 100, 2," in text),
          "%s lost the original noise call for non-native builds" % name)

# Guards that hear gunshots within a distance accept a marked shot from anywhere.
listeners = ["enemy/enemy.c", "animal/zako11a/zk11aact.c", "animal/zako11e/zk11eenemy.c", "animal/zako11f/zk11fact.c"]
for name in listeners:
    text = read(VENDOR / name)
    case = text.find("case 200:")
    check(case >= 0, "%s: no gunshot case" % name)
    window = text[case:case + 400]
    check("MGS_NOISE_HEARD_EVERYWHERE()" in window, "%s: the gunshot case does not accept a level-wide shot" % name)
    check(window.find("MGS_NOISE_HEARD_EVERYWHERE()") < window.find("GV_DiffVec3"),
          "%s: the level-wide test must come before the distance test" % name)
    check('#include "mgs_modern_hearing.h"' in text, "%s does not include mgs_modern_hearing.h" % name)
    # Still only guards that are alive and in the player's map hear anything.
    check("act_status & 0x68" in text and "GM_PlayerMap" in text, "%s lost the alive / map checks" % name)

check(re.search(r"#define\s+MGS_HEARING_ALARM_DISTANCE\s+20000\b", header) is not None,
      "an unsuppressed shot no longer raises the alarm within 20 m")

# Far shots are investigated ("?") instead of rushed to (enemy/think.c): every place
# that picks the reaction from the noise power asks for the reaction power instead.
think = read(VENDOR / "enemy" / "think.c")
check('#include "mgs_modern_hearing.h"' in think, "think.c does not include mgs_modern_hearing.h")
check("#define HeardNoisePower() MGS_NOISE_REACT_POWER()" in think, "think.c does not use the reaction power")
check("#define HeardNoisePower() GM_NoisePower" in think, "think.c: non-native builds lost the original reaction")
check("switch( HeardNoisePower() )" in think, "think.c: the first reaction to a noise ignores the option")
check("GM_NoisePower" not in think.replace("#define HeardNoisePower() GM_NoisePower", ""),
      "think.c still reacts to GM_NoisePower directly somewhere")
investigate = read(ROOT / "patches" / "mgs-vr-modern-hearing-investigate.patch")
check("source/enemy/think.c" in investigate, "mgs-vr-modern-hearing-investigate.patch does not cover think.c")

# The stage guards that have a calm state: s10a and s19a. Those of s03d and s14e are always on
# alert and their brains never read the noise they hear, not even in the original.
stages = read(ROOT / "patches" / "mgs-vr-modern-hearing-stages.patch")
check('"patches/mgs-vr-modern-hearing-stages.patch"' in read(ROOT / "sources.lock.json"),
      "sources.lock.json does not list mgs-vr-modern-hearing-stages.patch")
for name, hook in [("overlays/s10a/animal/zako10/zk10act.c", "if (MGS_NOISE_HEARD_EVERYWHERE() || GV_DiffVec3("),
                   ("overlays/s10a/animal/zako10/think.c", "HeardNoisePower() == 200 || HeardNoisePower() == 255"),
                   ("overlays/s19a/guard/sensing.c", "if (!MGS_NOISE_HEARD_EVERYWHERE() && GV_DiffVec3("),
                   ("overlays/s19a/guard/navigation.c", "HeardNoisePower() != 200 && HeardNoisePower() != 255"),
                   ("overlays/s19a/guard/think.c", "HeardNoisePower() == 200 || HeardNoisePower() == 255")]:
    check(hook in read(VENDOR / name), "%s does not follow the hearing option" % name)
    check("+++ b/source/" + name in stages, "mgs-vr-modern-hearing-stages.patch does not cover %s" % name)
check(not re.search(r"modetime\[6\] *& *0?x?1\b", read(VENDOR / "overlays/s14e/animal/zako14/think_native.c")),
      "the s14e guards now react to noises: hook them too")
check("field_B32" not in read(VENDOR / "overlays/s03d/animal/zako/think.c"),
      "the s03d guards now react to noises: hook them too")

# Explosions keep the original noise, heard at any distance, and its alarm.
for name in ["bullet/blast.c", "okajima/stngrnd.c"]:
    check("GM_SetNoise(255, 32," in read(VENDOR / name), "%s lost the explosion noise" % name)
check("MGS_HEARING_EXPLOSION_POWER" not in source, "mgs_modern_hearing.c changes the reaction to explosions")
for name in listeners:
    check(re.search(r"case 255:\s*(work->modetime\[ 6 \] \|= 0x1;\s*)?break;", read(VENDOR / name)) is not None,
          "%s: explosions are not heard at any distance" % name)

# Built into the game and tested.
cmake = read(ROOT / "CMakeLists.txt")
game = re.search(r"add_library\(mgs_game STATIC [^)]*\)", cmake)
check(game is not None and "src/mgs_modern_hearing.c" in game.group(0), "mgs_game does not build mgs_modern_hearing.c")
check("add_test(NAME mgs_modern_hearing_test" in cmake, "mgs_modern_hearing_test is not registered")
check("test_vr_modern_hearing_wiring.py" in cmake, "this wiring test is not registered")

# Patch stack.
patch = read(ROOT / "patches" / "mgs-vr-modern-hearing.patch")
for name, _, _ in shooters:
    check("source/" + name in patch, "mgs-vr-modern-hearing.patch does not cover %s" % name)
for name in listeners:
    check("source/" + name in patch, "mgs-vr-modern-hearing.patch does not cover %s" % name)
lock = read(ROOT / "sources.lock.json")
check('"patches/mgs-vr-modern-hearing.patch"' in lock, "sources.lock.json does not list mgs-vr-modern-hearing.patch")
check(lock.find("patches/mgs-vr-m60.patch") < lock.find("patches/mgs-vr-modern-hearing.patch"),
      "mgs-vr-modern-hearing.patch must come after the M60 patch")
check(lock.find("patches/mgs-vr-dual-wield.patch") < lock.find("patches/mgs-vr-modern-hearing.patch"),
      "mgs-vr-modern-hearing.patch must come after the dual wield patch")

check('"patches/mgs-vr-modern-hearing-investigate.patch"' in lock, "sources.lock.json does not list mgs-vr-modern-hearing-investigate.patch")
check(lock.find("patches/mgs-modern-enemy-range.patch") < lock.find("patches/mgs-vr-modern-hearing-investigate.patch"),
      "mgs-vr-modern-hearing-investigate.patch must come after the enemy range patch (think.c)")

for failure in failures:
    print("FAIL:", failure)
print("MGS_VR_MODERN_HEARING_WIRING checks failed=%d" % len(failures))
sys.exit(1 if failures else 0)
