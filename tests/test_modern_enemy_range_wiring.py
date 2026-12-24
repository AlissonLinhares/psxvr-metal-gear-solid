"""Modern VR Experience, "Increase soldiers' and cameras' vision and attack range".

Alisson 2026-12-19: soldiers and cameras only (fixed and gun cameras); the radar stays the
same. Every sight, firing-range and bullet-reach test of those actors goes through
MgsEnemyRange (cameras) or MgsSoldierRange (soldiers; src/mgs_enemy_range.c, on with
MGS_MODERN_ENEMY_RANGE=1), and no radar cone does.

Alisson 2026-12-23: the enemies did not see or attack from afar. Every guard actor is covered
(the s03d, s10a, s14e and s19a ones were not) and shoots from where he sees Snake instead of
running up to his chase distance (MgsSoldierInRange; tests/mgs_modern_guard_think_test.c).
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
VENDOR = ROOT / "vendor" / "mgs" / "source"
PATCHES = [ROOT / "patches" / name for name in ("mgs-modern-enemy-range.patch", "mgs-modern-soldier-range.patch")]
failures = []


def check(ok, message):
    if not ok:
        failures.append(message)


def read(path):
    return path.read_text(encoding="utf-8", errors="replace")


HOOKS = {
    # Common soldiers: sight (far "?" bound and full sight), firing range, bullet reach.
    "enemy/enemy.c": ["MgsSoldierRange( COM_EYE_LENGTH + x ) >= dis",
                      "if ( MgsEnemyRange( x ) >= diff )",
                      "if ( MgsSoldierRange( work->vision.length ) < dis )"],
    "enemy/think.c": ["work->sn_dis < MgsSoldierRange( COM_SHOOTRANGE ) && work->vision.field_B92 == 2 )",
                      "work->sn_dis < MgsSoldierRange( COM_SHOOTRANGE ) && work->vision.field_B92 == 2 && (work->count3 & 1)",
                      "!MgsSoldierInRange( work->sn_dis, COM_SHOOTRANGE, work->vision.field_B92 == 2 ) )",
                      "else if ( MgsSoldierInRange( work->sn_dis, COM_SHOOTRANGE, work->vision.field_B92 == 2 ) )"],
    "enemy/action.c": ["damage, MgsSoldierRange( 0x2710 ), 0x2EE)"],
    # Communication tower / later soldiers (zako11a, zako11e, zako11f).
    "animal/zako11a/zk11aact.c": ["if ( dis > MgsSoldierRange( ZAKO11A_EYE_LENGTH + 2000 ) )",
                                  "if ( height > MgsEnemyRange( 2000 ) )",
                                  "if ( dis > MgsSoldierRange( work->vision.length ) )"],
    "animal/zako11a/put.c": ["work->param.damage, MgsSoldierRange( 10000 ), 750 )"],
    "animal/zako11a/think.c": ["work->sn_dis < 8000 || MgsSoldierInRange( work->sn_dis, 8000, work->vision.pad == 2 )",
                               "!MgsSoldierInRange( work->sn_dis, 8000, work->vision.pad == 2 ) )",
                               "work->sn_dis < work->chase_dis || MgsSoldierInRange( work->sn_dis, 8000, work->vision.pad == 2 )"],
    "animal/zako11e/zk11eenemy.c": ["if ( MgsSoldierRange( ZAKO11E_EYE_LENGTH_800C3904 + 2000 ) >= dis )",
                                    "if ( MgsEnemyRange( 2000 ) >= diff )",
                                    "if ( MgsSoldierRange( work->vision.length ) < dis )"],
    "animal/zako11e/zk11eaction.c": ["work->field_B84, MgsSoldierRange( 0x2710 ), 0x2EE)"],
    "animal/zako11f/zk11fact.c": ["if ( MgsSoldierRange( ZAKO11F_EYE_LENGTH_800C3694 + 2000 ) < dis )",
                                  "if ( height > MgsEnemyRange( 2000 ) )",
                                  "if ( MgsSoldierRange( work->vision.length ) < dis )"],
    "animal/zako11f/override.c": ["work->sn_dis > MgsSoldierRange(ZAKO11F_EYE_LENGTH_800C3694 + 2000))",
                                 "MgsSoldierInRange(work->sn_dis, ZAKO11F_EYE_LENGTH_800C3694 + 500, work->vision.field_B92 == 2)"],
    "animal/zako11f/put.c": ["work->field_B84, MgsSoldierRange(10000), 750)"],
    # Stage guards: s10a, s14e, s19a (escape) and s03d (cell block, sees without a distance).
    "overlays/s10a/animal/zako10/zk10act.c": ["dis > MgsSoldierRange(Z10_EyeLength + 2000)", "height > MgsEnemyRange(2000)",
                                              "dis > MgsSoldierRange(work->vision.length)"],
    "overlays/s10a/animal/zako10/think.c": ["!MgsSoldierInRange(work->sn_dis, Z10_EyeLength + 500, work->vision.pad == 2) &&",
                                            "        MgsSoldierInRange(work->sn_dis, Z10_EyeLength + 500, work->vision.pad == 2))"],
    "okajima/bullet.c": ["work->length = MgsSoldierRange( work->length );"],
    "overlays/s14e/animal/zako14/zk11aact.c": ["dis > MgsSoldierRange(ZAKO14_EYE_LENGTH + 2000)",
                                               "height > MgsEnemyRange(2000)",
                                               "dis > MgsSoldierRange(work->vision.length)"],
    "overlays/s14e/animal/zako14/put.c": ["work->param.damage, MgsSoldierRange(10000), 750)"],
    "overlays/s19a/guard/sensing.c": ["MgsSoldierRange(S19EyeLength + 2000) >= v3", "v5 <= MgsEnemyRange(2000)",
                                      "MgsSoldierRange(work->vision.length) >= v3"],
    "overlays/s19a/guard/think.c": ["sn_dis < MgsSoldierRange(6500) &&", "v7 >= MgsSoldierRange(6500) ||"],
    "overlays/s19a/guard/strategy.c": ["            MgsSoldierInRange(work->sn_dis, 6500, work->vision.pad == 2))",
                                       "work->sn_dis < chase_dis || MgsSoldierInRange(work->sn_dis, 6500, work->vision.pad == 2))"],
    "overlays/s19a/guard/effects.c": ["work->param.damage, MgsSoldierRange(10000), 750)"],
    "overlays/s03d/animal/zako/zako.c": ["work->param.faint, MgsSoldierRange(10000), 750)"],
    # Cameras: surveillance cameras (camera.c, camera2.c) and gun cameras (guncame.c).
    "enemy/camera.c": ["GV_DiffVec3(&ctrl->mov, &GM_PlayerPosition) > MgsEnemyRange(work->field_27E))"],
    "enemy/camera2.c": ["GV_DiffVec3( mov, &GM_PlayerPosition ) > MgsEnemyRange( work->length ) )"],
    "okajima/guncame.c": ["(MgsEnemyRange(work->field_364) >= GV_DiffVec3(",
                          "MgsEnemyRange(work->field_364), 2000)"],
}
INCLUDE = '#include "mgs_enemy_range.h"'
FALLBACKS = {"MgsEnemyRange(": "#define MgsEnemyRange( dis ) ( dis )",
             "MgsSoldierRange(": "#define MgsSoldierRange( dis ) ( dis )",
             "MgsSoldierInRange(": "#define MgsSoldierInRange( dis, range, sees ) ( 0 )"}

check(all(path.exists() for path in PATCHES), "an enemy range patch is missing")
patch = "".join(read(path) for path in PATCHES if path.exists())
for rel, hooks in HOOKS.items():
    path = VENDOR / rel
    if not path.exists():
        check(False, "%s is missing (bootstrap the vendor tree)" % rel)
        continue
    text = read(path)
    check(INCLUDE in text, "%s does not include mgs_enemy_range.h" % rel)
    # okajima/bullet.c uses it only inside MGS_NATIVE.
    for name, fallback in FALLBACKS.items():
        if rel != "okajima/bullet.c" and name in text:
            check(fallback in text, "%s lacks the PSX fallback of %s)" % (rel, name))
    for hook in hooks:
        check(hook in text, "%s is not hooked: %s" % (rel, hook))
        check(hook in patch, "the patch does not record %s: %s" % (rel, hook))
    check("diff --git a/source/%s b/source/%s" % (rel, rel) in patch, "the patch does not touch %s" % rel)

# Every soldier sight bound ("EYE_LENGTH ... + 2000") in the hooked actors is scaled.
for rel in HOOKS:
    path = VENDOR / rel
    if path.exists():
        for line in read(path).splitlines():
            if re.search(r"(EYE_LENGTH\w*|EyeLength) \+ (x|2000)", line):
                check("MgsSoldierRange" in line, "%s: unscaled sight bound: %s" % (rel, line.strip()))
        # The guards' far bullets stay on the original 10 m elsewhere in those files? None may.
        for line in read(path).splitlines():
            if "NewBulletEx" in line and re.search(r",\s*(0x2710|10000)\s*,", line):
                check(False, "%s: unscaled soldier bullet: %s" % (rel, line.strip()))

# The radar stays the same: no radar cone is built from a scaled distance.
radar_files = list(HOOKS) + ["enemy/watcher.c", "animal/zako11e/zako11e.c"]
for rel in radar_files:
    path = VENDOR / rel
    if path.exists():
        for line in read(path).splitlines():
            if ("radar_param" in line or "GM_ConfigControlRadarparam" in line or "r_param->dis" in line):
                check(not re.search(r"Mgs(Enemy|Soldier)Range", line), "%s: the radar cone is scaled: %s" % (rel, line.strip()))
check("MgsEnemyRange" not in read(VENDOR / "menu" / "radar.c") if (VENDOR / "menu" / "radar.c").exists() else True,
      "menu/radar.c uses the scaled range")

# Bosses and vehicles keep their original values (Alisson chose soldiers and cameras only).
for rel in ["okajima/valcan", "chara/hind", "chara/hind2", "takabe/rex", "okajima/dog"]:
    folder = VENDOR / rel
    if folder.exists():
        for source in folder.rglob("*.c"):
            check(not re.search(r"Mgs(Enemy|Soldier)(In)?Range", read(source)), "%s: a boss or vehicle uses MgsEnemyRange" % source.name)

# Nobody sees Snake while the cinema screen is on (Alisson 2026-12-24), tests/mgs_modern_cinema_sight_test.c.
BLIND_PATCH = ROOT / "patches" / "mgs-vr-cinema-blind.patch"
blind = read(BLIND_PATCH) if BLIND_PATCH.exists() else ""
check('"patches/mgs-vr-cinema-blind.patch"' in read(ROOT / "sources.lock.json"), "sources.lock.json does not apply mgs-vr-cinema-blind.patch")
for rel in ["enemy/enemy.c", "animal/zako11a/zk11aact.c", "animal/zako11e/zk11eenemy.c", "animal/zako11f/zk11fact.c",
            "overlays/s10a/animal/zako10/zk10act.c", "overlays/s14e/animal/zako14/zk11aact.c",
            "overlays/s19a/guard/sensing.c", "enemy/camera.c", "enemy/camera2.c", "okajima/guncame.c"]:
    call = "MgsStageCameraBlind( GM_GetArea( 0 ) )" if rel == "enemy/camera2.c" else "MgsEnemyBlind()"
    check(read(VENDOR / rel).count(call) == 1, "%s: sight is not off on the cinema screen" % rel)
    check("diff --git a/source/%s b/source/%s" % (rel, rel) in blind, "the cinema patch does not touch %s" % rel)
camera = read(VENDOR / "game" / "camera.c")
check(re.search(r"FirstPersonUpdate\(shake\);\s*FirstPersonNoteCinema\(\);", camera) and
      re.search(r"MGS_VR_VIEW_CUTSCENE : 0, NULL\);\s*FirstPersonNoteCinema\(\);", camera),
      "game/camera.c does not tell the enemies about the cinema screen after both views are published")
check("diff --git a/source/game/camera.c" in blind, "the cinema patch does not touch game/camera.c")
# Nostalgic: the patch only adds native lines, all behind that one test.
check(not [line for line in blind.splitlines() if line[:1] == "-" and not line.startswith("---")], "the cinema patch removes original lines")
check("return cinema && MgsEnemyRangeEnabled();" in read(ROOT / "src" / "mgs_enemy_range.c"), "the cinema blindness is not gated on the option")

# Build and launcher wiring.
cmake = read(ROOT / "CMakeLists.txt")
check(re.search(r"add_library\(mgs_game STATIC[^)]*src/mgs_enemy_range\.c", cmake), "mgs_game does not build src/mgs_enemy_range.c")
check("add_test(NAME mgs_enemy_range_test" in cmake, "CMake does not register mgs_enemy_range_test")
check("add_test(NAME mgs_modern_guard_think_test" in cmake, "CMake does not register mgs_modern_guard_think_test")
check("add_test(NAME mgs_modern_enemy_range_wiring_test" in cmake, "CMake does not register this test")
for path in PATCHES:
    check('"patches/%s"' % path.name in read(ROOT / "sources.lock.json"), "sources.lock.json does not apply %s" % path.name)
source = read(ROOT / "src" / "mgs_enemy_range.c")
check("MgsModern(MGS_MODERN_ENEMY_RANGE)" in source, "mgs_enemy_range.c is not gated on MGS_MODERN_ENEMY_RANGE")

if failures:
    print("\n".join(failures))
    sys.exit(1)
print("modern enemy range wiring: ok")
