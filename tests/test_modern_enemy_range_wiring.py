"""Modern VR Experience, "Increase soldiers' and cameras' vision and attack range".

Alisson 2026-12-19: soldiers and cameras only (fixed and gun cameras); the radar stays the
same. Every sight, firing-range and bullet-reach test of those actors goes through
MgsEnemyRange (src/mgs_enemy_range.c, on with MGS_MODERN_ENEMY_RANGE=1), and no radar cone
does.
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
VENDOR = ROOT / "vendor" / "mgs" / "source"
PATCH = ROOT / "patches" / "mgs-modern-enemy-range.patch"
failures = []


def check(ok, message):
    if not ok:
        failures.append(message)


def read(path):
    return path.read_text(encoding="utf-8", errors="replace")


HOOKS = {
    # Common soldiers: sight (far "?" bound and full sight), firing range, bullet reach.
    "enemy/enemy.c": ["MgsEnemyRange( COM_EYE_LENGTH + x ) >= dis",
                      "if ( MgsEnemyRange( work->vision.length ) < dis )"],
    "enemy/think.c": ["work->sn_dis < MgsEnemyRange( COM_SHOOTRANGE ) && work->vision.field_B92 == 2 )",
                      "work->sn_dis < MgsEnemyRange( COM_SHOOTRANGE ) && work->vision.field_B92 == 2 && (work->count3 & 1)"],
    "enemy/action.c": ["damage, MgsEnemyRange( 0x2710 ), 0x2EE)"],
    # Communication tower / later soldiers (zako11a, zako11e, zako11f).
    "animal/zako11a/zk11aact.c": ["if ( dis > MgsEnemyRange( ZAKO11A_EYE_LENGTH + 2000 ) )",
                                  "if ( dis > MgsEnemyRange( work->vision.length ) )"],
    "animal/zako11a/put.c": ["work->param.damage, MgsEnemyRange( 10000 ), 750 )"],
    "animal/zako11e/zk11eenemy.c": ["if ( MgsEnemyRange( ZAKO11E_EYE_LENGTH_800C3904 + 2000 ) >= dis )",
                                    "if ( MgsEnemyRange( work->vision.length ) < dis )"],
    "animal/zako11e/zk11eaction.c": ["work->field_B84, MgsEnemyRange( 0x2710 ), 0x2EE)"],
    "animal/zako11f/zk11fact.c": ["if ( MgsEnemyRange( ZAKO11F_EYE_LENGTH_800C3694 + 2000 ) < dis )",
                                  "if ( MgsEnemyRange( work->vision.length ) < dis )"],
    "animal/zako11f/override.c": ["work->sn_dis > MgsEnemyRange(ZAKO11F_EYE_LENGTH_800C3694 + 2000))"],
    "animal/zako11f/put.c": ["work->field_B84, MgsEnemyRange(10000), 750)"],
    # Cameras: surveillance cameras (camera.c, camera2.c) and gun cameras (guncame.c).
    "enemy/camera.c": ["GV_DiffVec3(&ctrl->mov, &GM_PlayerPosition) > MgsEnemyRange(work->field_27E))"],
    "enemy/camera2.c": ["GV_DiffVec3( mov, &GM_PlayerPosition ) > MgsEnemyRange( work->length ) )"],
    "okajima/guncame.c": ["(MgsEnemyRange(work->field_364) >= GV_DiffVec3(",
                          "MgsEnemyRange(work->field_364), 2000)"],
}
INCLUDE = '#include "mgs_enemy_range.h"'
FALLBACK = "#define MgsEnemyRange( dis ) ( dis )"

patch = read(PATCH) if PATCH.exists() else ""
check(patch, "patches/mgs-modern-enemy-range.patch is missing")
for rel, hooks in HOOKS.items():
    path = VENDOR / rel
    if not path.exists():
        check(False, "%s is missing (bootstrap the vendor tree)" % rel)
        continue
    text = read(path)
    check(INCLUDE in text and FALLBACK in text, "%s does not include mgs_enemy_range.h with the PSX fallback" % rel)
    for hook in hooks:
        check(hook in text, "%s is not hooked: %s" % (rel, hook))
        check(hook in patch, "the patch does not record %s: %s" % (rel, hook))
    check("diff --git a/source/%s b/source/%s" % (rel, rel) in patch, "the patch does not touch %s" % rel)

# Every soldier sight bound ("EYE_LENGTH ... + 2000") in the hooked actors is scaled.
for rel in HOOKS:
    path = VENDOR / rel
    if path.exists():
        for line in read(path).splitlines():
            if re.search(r"EYE_LENGTH\w* \+ (x|2000)", line):
                check("MgsEnemyRange" in line, "%s: unscaled sight bound: %s" % (rel, line.strip()))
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
                check("MgsEnemyRange" not in line, "%s: the radar cone is scaled: %s" % (rel, line.strip()))
check("MgsEnemyRange" not in read(VENDOR / "menu" / "radar.c") if (VENDOR / "menu" / "radar.c").exists() else True,
      "menu/radar.c uses the scaled range")

# Bosses and vehicles keep their original values (Alisson chose soldiers and cameras only).
for rel in ["okajima/valcan", "chara/hind", "chara/hind2", "takabe/rex", "okajima/dog"]:
    folder = VENDOR / rel
    if folder.exists():
        for source in folder.rglob("*.c"):
            check("MgsEnemyRange" not in read(source), "%s: a boss or vehicle uses MgsEnemyRange" % source.name)

# Build and launcher wiring.
cmake = read(ROOT / "CMakeLists.txt")
check(re.search(r"add_library\(mgs_game STATIC[^)]*src/mgs_enemy_range\.c", cmake), "mgs_game does not build src/mgs_enemy_range.c")
check("add_test(NAME mgs_enemy_range_test" in cmake, "CMake does not register mgs_enemy_range_test")
check("add_test(NAME mgs_modern_enemy_range_wiring_test" in cmake, "CMake does not register this test")
check('"patches/mgs-modern-enemy-range.patch"' in read(ROOT / "sources.lock.json"), "sources.lock.json does not apply the patch")
source = read(ROOT / "src" / "mgs_enemy_range.c")
check("MgsModern(MGS_MODERN_ENEMY_RANGE)" in source, "mgs_enemy_range.c is not gated on MGS_MODERN_ENEMY_RANGE")

if failures:
    print("\n".join(failures))
    sys.exit(1)
print("modern enemy range wiring: ok")
