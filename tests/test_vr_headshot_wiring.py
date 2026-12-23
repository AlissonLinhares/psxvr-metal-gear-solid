"""Wiring of the Modern VR "Head shot (enemies only)" option (include/mgs_vr_headshot.h):
every guard actor registers its head part, Snake's bullets are marked while the target code
resolves them, the option comes from the launcher's flag, and the vendor edits are recorded in
the patch stack and built."""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
VENDOR = ROOT / "vendor" / "mgs" / "source"
PATCH = "patches/mgs-vr-headshot.patch"
BOX_PATCH = "patches/mgs-vr-headshot-box.patch"
# Genome soldiers and the stage-specific guard actors; Meryl and the bosses are left out.
GUARDS = {
    "enemy/check.c": 1,
    "enemy/watcher.c": 1,
    "animal/zako11a/think.c": 1,
    "animal/zako11a/zako11a.c": 1,
    "animal/zako11e/zako11e.c": 1,
    "animal/zako11f/zako11f.c": 1,
    "overlays/s03d/animal/zako/zako.c": 2,
    "overlays/s10a/animal/zako10/zako10.c": 1,
    "overlays/s14e/animal/zako14/core.c": 1,
    "overlays/s19a/guard/core.c": 1,
    "overlays/s19a/guard/damage.c": 1,
}
NOT_ENEMIES = ("animal/meryl72/meryl72.c", "enemy/meryl7.c", "enemy/merylaction.c")
failures = []


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8", errors="replace")


def check(condition: bool, message: str) -> None:
    if not condition:
        failures.append(message)


compact = lambda text: re.sub(r"\s+", "", text)

# The option is the launcher's flag, read in one place.
experience = read(ROOT / "include" / "mgs_vr_experience.h")
check("MGS_MODERN_HEADSHOT" in experience, "mgs_vr_experience.h lacks MGS_MODERN_HEADSHOT")
target = compact(read(VENDOR / "game" / "target.c"))
check("HeadshotTarget(iter,target,MgsModern(MGS_MODERN_HEADSHOT))" in target and
      "if(!MgsModern(MGS_MODERN_HEADSHOT))return0;" in target,
      "game/target.c must gate the kill and the search outside the body box on MGS_MODERN_HEADSHOT")
# The collider is the head model's own box (2026-12-23: the old sphere took in neck and air).
check("lo[0]=model->lx;lo[1]=model->ly;lo[2]=model->lz;hi[0]=model->ux;hi[1]=model->uy;hi[2]=model->uz;" in target,
      "game/target.c does not measure the head from its model")
check("RADIUS" not in read(ROOT / "include" / "mgs_vr_headshot.h"), "the head is a sphere again")
check("iter->vital=0;" in target, "GM_PowerTarget does not take the whole life on a head shot")
check("GM_SetHeadTarget(target,NULL);" in target, "GM_FreeTarget does not forget the head part")

# Snake's bullets are marked only while GM_PowerTarget resolves them.
bullet = compact(read(VENDOR / "okajima" / "bullet.c"))
check("work->side==PLAYER_SIDE&&GM_HeadshotOnlineCheck(&work->pos,&end,map->index,&vec,struck)" in bullet,
      "okajima/bullet.c does not look for heads outside the body box")
check("to[0]=work->hit?work->hitpos.vx:" in bullet, "okajima/bullet.c does not stop the head shot at the wall")
check(re.search(r"GM_SetHeadshotBullet\(work->side==PLAYER_SIDE\?&work->target:NULL,from,to\);\}"
                r"#endif\s*GM_PowerTarget\(&work->target\);#ifdefMGS_NATIVEGM_SetHeadshotBullet\(NULL,NULL,NULL\);",
                bullet) is not None,
      "okajima/bullet.c does not mark the player's bullet around GM_PowerTarget")

# Every guard registers the head part (objs[6]) next to its C4 body.
for name, count in GUARDS.items():
    text = compact(read(VENDOR / name))
    found = len(re.findall(r"GM_SetHeadTarget\(\w+,&work->body\.objs->objs\[6\]\.world\);", text))
    check(found == count, f"{name}: {found} head registrations, expected {count}")
for name in NOT_ENEMIES:
    check("GM_SetHeadTarget" not in read(VENDOR / name), f"{name} must not register a head (not an enemy)")

# Recorded in the patch stack, and built into the game.
lock = json.loads(read(ROOT / "sources.lock.json"))
stacks = [entry.get("patches", []) for entry in lock.get("repositories", [])]
check(any(PATCH in stack for stack in stacks), f"{PATCH} is not in sources.lock.json")
check(any(BOX_PATCH in stack for stack in stacks), f"{BOX_PATCH} is not in sources.lock.json")
box = read(ROOT / BOX_PATCH) if (ROOT / BOX_PATCH).exists() else ""
for name in ["game/target.c", "game/g_extern.h", "okajima/bullet.c"]:
    check(f"+++ b/source/{name}" in box, f"{BOX_PATCH} does not record source/{name}")
patch = read(ROOT / PATCH) if (ROOT / PATCH).exists() else ""
for name in ["game/target.c", "game/g_extern.h", "okajima/bullet.c", *GUARDS]:
    check(f"+++ b/source/{name}" in patch, f"{PATCH} does not record source/{name}")
cmake = read(ROOT / "CMakeLists.txt")
check(re.search(r"add_library\(mgs_game STATIC[^)]*src/mgs_vr_headshot\.c", cmake) is not None,
      "src/mgs_vr_headshot.c is not built into mgs_game")

if failures:
    print("\n".join(failures))
    sys.exit(1)
print("test_vr_headshot_wiring: ok")
