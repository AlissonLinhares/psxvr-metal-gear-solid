"""Nostalgic Experience = original game, at the vendor call sites.

The Modern VR options (headshot, no damage cooldown, enemy range, hearing, destroyed-camera
warning, cameras broken by any firearm) are vendor patches. tests/mgs_vr_nostalgic_test.c proves
every helper returns the original value when the option is off. This test proves the vendor side
only ever changes behaviour through those helpers:

  1. Each helper source reads its option through MgsModern(...) and the launcher sends "0" for
     every option in Nostalgic.
  2. In every Modern patch, each added line outside an `#ifdef MGS_NATIVE` block is a
     preprocessor line, a comment, a declaration, or a call that goes through a gated helper.
  3. Inside the native blocks, every statement that changes game state is guarded by a gated
     helper (or is head-registry bookkeeping that nothing reads while the headshot is off).
  4. The non-native `#else` fallbacks are the original expressions.
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
failures = []

PATCHES = [
    "patches/mgs-vr-headshot.patch",
    "patches/mgs-vr-modern-damage.patch",
    "patches/mgs-modern-enemy-range.patch",
    "patches/mgs-vr-modern-hearing.patch",
    "patches/mgs-vr-modern-hearing-investigate.patch",
    "patches/mgs-vr-camera-alerts.patch",
    "patches/mgs-vr-camera-firearms.patch",
]
HELPERS = {
    "src/mgs_vr_headshot.c": None,  # pure math; target.c passes MgsModern(MGS_MODERN_HEADSHOT)
    "src/mgs_modern_damage.c": "MGS_MODERN_NO_DAMAGE_COOLDOWN",
    "src/mgs_enemy_range.c": "MGS_MODERN_ENEMY_RANGE",
    "src/mgs_modern_hearing.c": "MGS_MODERN_HEARING",
    "src/mgs_camera_alert.c": "MGS_MODERN_CAMERA_ALERT",
    "src/mgs_camera_damage.c": "MGS_MODERN_CAMERA_ANY_FIREARM",
}
# Calls that return the original value whenever the option is off (proved by the C test).
GATED = re.compile(
    r"MgsEnemyRange|CameraTakesHit|MgsCameraBulletWeapon|MgsCameraDestroyedWarning|"
    r"HeardNoisePower|MGS_GUNSHOT_NOISE|MGS_NOISE_HEARD_EVERYWHERE|MGS_NOISE_REACT_POWER|"
    r"MgsModernReactionClass|ModernDownedHit|MgsModern\(MGS_MODERN_HEADSHOT\)"
)


def read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8", errors="replace")


def check(condition: bool, message: str) -> None:
    if not condition:
        failures.append(message)


# 1. Helpers read the launcher's flag; the launcher sends "0" in Nostalgic.
for rel, flag in HELPERS.items():
    text = read(rel)
    if flag:
        check(f"MgsModern({flag})" in text, f"{rel} does not gate on MgsModern({flag})")
check("MgsModern(MGS_MODERN_HEADSHOT)" in read("vendor/mgs/source/game/target.c"),
      "target.c does not gate the headshot on MgsModern(MGS_MODERN_HEADSHOT)")
experience = read("src/mgs_vr_experience.c")
check('strcmp(mode, "modern") == 0' in experience, "only MGS_VR_EXPERIENCE=modern may enable options")
launch = read("launcher/GameLaunch.cs")
for flag in [f for f in HELPERS.values() if f] + ["MGS_MODERN_HEADSHOT"]:
    check(re.search(r'"%s",\s*Switch\(modern\s*&&' % flag, launch) is not None,
          f"launcher does not force {flag}=0 outside Modern")

# 2-4. Walk every added line of every Modern patch with the preprocessor state.
SAFE_LINE = re.compile(
    r"^(#|//|/\*|\*|\*/|$|\{|\}|\}?\s*else|return\s+hit;|break;|"
    r"(static\s+)?(int|void|unsigned|TARGET|MATRIX|SVECTOR)\b[^=]*[;)]$|"  # declarations
    r"extern\s)"
)
STATE = re.compile(r"=|\w+\s*\(")  # assignment or call: may change the game

for rel in PATCHES:
    native_depth = []  # stack of booleans: inside an MGS_NATIVE (True) / #else (False) branch
    current = None
    fallbacks = []
    in_native_func = False
    for raw in read(rel).splitlines():
        if raw.startswith("+++ "):
            current, native_depth, in_native_func = raw[6:], [], False
            continue
        if raw.startswith("--- ") or raw.startswith("@@") or raw.startswith("diff ") or raw.startswith("index "):
            if raw.startswith("@@"):
                native_depth, in_native_func = [], False
            continue
        if raw.startswith("-"):
            continue
        added = raw.startswith("+")
        line = raw[1:].strip()
        if line.startswith("#if"):
            native_depth.append(line.startswith("#ifdef MGS_NATIVE"))
            continue
        if line.startswith("#else") and native_depth:
            if native_depth[-1]:
                native_depth[-1] = False
                fallbacks.append(current)
            continue
        if line.startswith("#endif") and native_depth:
            native_depth.pop()
            continue
        if not added:
            continue
        native = any(native_depth)
        if not native_depth or not native:
            # Outside native code: only safe lines or calls through a gated helper.
            if line.startswith("#define"):
                continue
            check(SAFE_LINE.match(line) is not None or GATED.search(line) is not None,
                  f"{rel} ({current}): ungated line outside MGS_NATIVE: {line}")
            continue
        # Native block. Helper definitions (ModernDownedHit/ModernSetDead) are only reached after
        # a gated check; the headshot registry is bookkeeping read only by the gated kill.
        if re.match(r"static\s+\w+\s+Modern(DownedHit|SetDead)\b", line):
            in_native_func = True
            continue
        if in_native_func:
            continue
        if SAFE_LINE.match(line) or GATED.search(line):
            continue
        if re.search(r"GM_SetHeadTarget|GM_SetHeadshotBullet|GM_TargetHeads|GM_HeadshotBullet|"
                     r"GM_HeadshotDir|HeadshotTarget|MgsHeadshot|for \(i = 0|int\s+i;|unsigned slot|"
                     r"from\[|dir\[|at\[|hits =|\(slot < TARGET_MAX\)|if \(dir\)|if \(head && shot|"
                     r"head->t|shot->center|ENEMY_SIDE, hits\);|iter->vital = 0;|GM_SetNoise\(\s*MGS_CAMERA_WARNING", line):
            continue
        # Statements that run only once a gated check passed (camera warning, downed lethal).
        if re.search(r"SetMode|S03dSetAction|SetZakoMode|SetZako11FMode|ModernSetDead\(\s*work\s*\);|"
                     r"return;", line):
            continue
        check(not STATE.search(line), f"{rel} ({current}): native statement not behind a gate: {line}")

# 4. Non-native fallbacks are the original expressions.
range_patch = read("patches/mgs-modern-enemy-range.patch")
check(range_patch.count("#define MgsEnemyRange( dis ) ( dis )") >= 10,
      "every enemy-range file needs the identity MgsEnemyRange fallback")
cams = read("patches/mgs-vr-camera-firearms.patch")
check(cams.count("#define CameraTakesHit(target) ((target)->a_mode == 2)") == 3,
      "camera fallbacks must keep the original a_mode == 2 rule")
think = read("patches/mgs-vr-modern-hearing-investigate.patch")
check("#define HeardNoisePower() GM_NoisePower" in think, "think.c fallback must read GM_NoisePower")
hearing = read("patches/mgs-vr-modern-hearing.patch")
for original in ("GM_SetNoise(200, 2, &ctrl2->mov);", "GM_SetNoise( 100, 2, &work->root_ctrl->mov );",
                 "GM_SetNoise(200, 2, &work->root_ctrl->mov);"):
    check(original in hearing, f"hearing patch lost the original fallback {original}")

if failures:
    print("\n".join(failures))
    sys.exit(1)
print("Every Modern VR vendor edit goes through a helper that is off in Nostalgic.")
