"""Wiring of the Modern VR "Cameras can be destroyed with any firearm" option
(include/mgs_camera_damage.h): every camera actor asks the helper instead of the original
blast-only check, Snake's bullets carry the tag, the option comes from the launcher's flag, and
the vendor edits are recorded in the patch stack and built."""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
VENDOR = ROOT / "vendor" / "mgs" / "source"
PATCH = "patches/mgs-vr-camera-firearms.patch"
CAMERAS = ("enemy/camera.c", "enemy/camera2.c", "okajima/guncame.c")
failures = []


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8", errors="replace")


def check(condition: bool, message: str) -> None:
    if not condition:
        failures.append(message)


# The option is the launcher's flag, read through mgs_vr_experience.h.
helper = read(ROOT / "src" / "mgs_camera_damage.c")
experience = read(ROOT / "include" / "mgs_vr_experience.h")
check("MGS_MODERN_CAMERA_ANY_FIREARM" in experience, "mgs_vr_experience.h lacks MGS_MODERN_CAMERA_ANY_FIREARM")
check(helper.count("MgsModern(MGS_MODERN_CAMERA_ANY_FIREARM)") == 2,
      "mgs_camera_damage.c must gate both the bullet tag and the camera hit on the option")
check("MGS_MODERN_CAMERA_ANY_FIREARM" in read(ROOT / "src" / "mgs_vr_experience.c"),
      "mgs_vr_experience.c does not read MGS_MODERN_CAMERA_ANY_FIREARM")

# Every camera actor: the original blast-only test is gone, the helper decides, and the
# original destruction branch is kept (it is where the camera blows up).
for name in CAMERAS:
    text = read(VENDOR / name)
    compact = re.sub(r"\s+", "", text)
    check('#include"mgs_camera_damage.h"' in compact, f"{name} does not include mgs_camera_damage.h")
    check("a_mode!=2)" not in compact, f"{name} still has the blast-only a_mode != 2 check")
    check(compact.count("!CameraTakesHit(target))") == 1, f"{name} does not ask CameraTakesHit once")
    check("MgsCameraTakesHit((target)->a_mode,(target)->weapon)" in compact,
          f"{name} native CameraTakesHit does not pass a_mode and weapon")
    check("((target)->a_mode==2)" in compact, f"{name} lost the original rule outside the native build")
    hit = compact.find("!CameraTakesHit(target))")
    check(compact.find("AN_Blast_Mini", hit) > hit, f"{name}: the destruction branch must follow the check")

# Snake's bullets (every bullet constructor goes through SetTarget) carry the tag.
bullet = re.sub(r"\s+", "", read(VENDOR / "okajima" / "bullet.c"))
check('#include"mgs_camera_damage.h"' in bullet, "bullet.c does not include mgs_camera_damage.h")
set_target = bullet[bullet.find("staticintSetTarget(Work*work,intside)"):]
set_target = set_target[:set_target.find("return0;")]
check("work->target.weapon=MgsCameraBulletWeapon(side==PLAYER_SIDE,work->target.weapon);" in set_target,
      "bullet.c SetTarget does not tag Snake's bullets")
check(bullet.count("MgsCameraBulletWeapon(") == 1, "bullet.c tags bullets more than once")

# Recorded in the patch stack and built.
lock = json.loads(read(ROOT / "sources.lock.json"))
mgs = next(r for r in lock["repositories"] if r["path"] == "vendor/mgs")
check(PATCH in mgs["patches"], f"{PATCH} is not in sources.lock.json")
patch = read(ROOT / PATCH)
for name in CAMERAS + ("okajima/bullet.c",):
    check(f"+++ b/source/{name}" in patch, f"{PATCH} does not cover {name}")
cmake = read(ROOT / "CMakeLists.txt")
check("src/mgs_camera_damage.c" in cmake, "CMakeLists.txt does not build src/mgs_camera_damage.c")
check("mgs_camera_damage_test" in cmake, "CMakeLists.txt does not register mgs_camera_damage_test")

if failures:
    print("\n".join(failures))
    sys.exit(1)
print("Camera firearm damage is wired through every camera, Snake's bullets and the patch stack.")
