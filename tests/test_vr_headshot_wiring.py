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

# Alisson 2026-12-26: the guards of the escape by jeep need the head shot too. They have their own
# actor, and the gunner's rounds are the stage's own bullet.
JEEP_PATCH = "patches/mgs-vr-headshot-jeep.patch"
JEEP = "overlays/s19b/takabe/"
emy = compact(read(VENDOR / JEEP / "jeep_emy/jeep_emy.c"))
check("life,7,&s19b_dword_800C32F8);#ifdefMGS_NATIVEGM_SetHeadTarget(trg,&work->body.objs->objs[6].world);" in emy,
      "jeep_emy.c: the target that holds the guard's life has no head")
jeep_bullet = compact(read(VENDOR / JEEP / "jeep/jbullet.c"))
check("work->side==PLAYER_SIDE&&GM_HeadshotOnlineCheck(&work->pos,&end,map->index,&pos,struck)" in jeep_bullet and
      re.search(r"GM_SetHeadshotBullet\(work->side==PLAYER_SIDE\?&work->target:NULL,from,to\);\}"
                r"#endif\s*GM_PowerTarget\(&work->target\);#ifdefMGS_NATIVEGM_SetHeadshotBullet\(NULL,NULL,NULL\);",
                jeep_bullet) is not None,
      "jbullet.c: the gunner's rounds do not look for heads")

# Alisson 2026-12-26: a shot at a walking guard's head did not count. The shot is tested against the
# head of the picture he aimed at: numbered as it is sent, kept by the bullet when it is fired.
SEEN_PATCH = "patches/mgs-vr-headshot-seen.patch"
KEEPS = "work->picture=side==PLAYER_SIDE?GM_SeenHeads():0;"
for name, text in {"okajima/bullet.c": bullet, "jbullet.c": jeep_bullet}.items():
    check(text.count(KEEPS) == 2, f"{name}: a bullet does not keep the picture it was aimed at")
    check(re.search(r"GM_SetHeadshotPicture\(work->picture\);end=\w+;struck=GM_OnlineTargetCheck", text) is not None,
          f"{name} does not look for the heads of that picture")
sender = compact(read(ROOT / "src" / "mgs_godot_vr.c"))
check("--pending;GM_SetSeenHeads(MgsHeadshotSeenPicture(pictures,pending));" in sender and
      "++pending;++pictures;" in sender and
      "state.head_count=GM_HeadshotBoxes(state.heads,HEAD_BOXES);GM_RememberHeads(pictures);" in sender,
      "mgs_godot_vr.c does not number the pictures and their answers")

# Alisson 2026-12-26, "show the collider in red": the headset draws the box the test uses, sent with
# the scene of the same frame, and nothing else reads it.
VIEW_PATCH = "patches/mgs-vr-headshot-view.patch"
check("MgsHeadshotCorners(head->world.m,pos,lo,hi,corners[count++])" in target and
      target.count("HeadBox(iter,pos,lo,hi)") == 2 and target.count("HeadCanBeHit(iter,") == 2,
      "game/target.c does not draw and test the same head box")
check(compact(read(ROOT / "src" / "mgs_vr_headshot.c")).count("MgsHeadshotBounds(lo,hi,") == 2,
      "the drawn box and the tested one do not share their bounds")
publish = read(ROOT / "src" / "mgs_godot_vr.c")
check("state.head_count = GM_HeadshotBoxes(state.heads, HEAD_BOXES);" in publish and
      "offsetof(VrState, head_count) == 696" in publish and "#define HEAD_BOXES 16" in publish,
      "mgs_godot_vr.c does not send the head boxes")
godot = ROOT / "renderers" / "godot" / "project"
boxes = read(godot / "vr_head_boxes.gd")
check("const STATE_OFFSET := 696" in boxes and "const LIMIT := 16" in boxes and "const SHOW := " in boxes,
      "vr_head_boxes.gd does not read the boxes where they are sent")
rig = read(godot / "vr_rig.gd")
for line in ["head_boxes.setup(VR_LAYER)", "head_boxes.read_state(payload)", "head_boxes.update(gameplay and not theater)",
             "camera_update_requested.connect(head_boxes.scene_posed)"]:
    check(line in rig, f"vr_rig.gd lacks {line}")

# Recorded in the patch stack, and built into the game.
lock = json.loads(read(ROOT / "sources.lock.json"))
stacks = [entry.get("patches", []) for entry in lock.get("repositories", [])]
check(any(PATCH in stack for stack in stacks), f"{PATCH} is not in sources.lock.json")
check(any(BOX_PATCH in stack for stack in stacks), f"{BOX_PATCH} is not in sources.lock.json")
check(any(VIEW_PATCH in stack for stack in stacks), f"{VIEW_PATCH} is not in sources.lock.json")
check(any(JEEP_PATCH in stack for stack in stacks), f"{JEEP_PATCH} is not in sources.lock.json")
check(any(SEEN_PATCH in stack for stack in stacks), f"{SEEN_PATCH} is not in sources.lock.json")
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
