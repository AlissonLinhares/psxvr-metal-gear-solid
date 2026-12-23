"""One spent case per shot in VR (Alisson 2026-12-22: the pistol threw one to each side). The
gun in the hand throws its own; every place that puts a shot's original effects at that gun
switches the original casing sprite off around them, and nobody else does. A new weapon, or a
new use of those effects, fails here until it is looked at."""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
GODOT = ROOT / "renderers" / "godot" / "project"
VENDOR = ROOT / "vendor" / "mgs" / "source"
PATCH = "patches/mgs-vr-shot-casing.patch"
# The player's weapons: the casing goes when the effects sit at the gun in the VR hand.
PLAYER = {"weapon/socom.c": 2, "weapon/famas.c": 1, "chara/snake/vr_dual.c": 2, "chara/snake/vr_m60.c": 1}
# Enemies, Meryl, the bosses and the cutscenes: the original casing, always.
OTHERS = {
    "animal/liquid/liquid_action.c", "animal/meryl72/put.c", "animal/zako11a/put.c",
    "animal/zako11e/zk11eaction.c", "animal/zako11f/put.c", "chara/meryl07b/desert.c",
    "enemy/action.c", "enemy/merylaction.c", "okajima/bullet.c",
    "overlays/s03d/animal/meryl3/ml3act.c", "overlays/s03d/animal/zako/zako.c",
    "overlays/s07b/chara/meryl07b/meryl07b.c", "overlays/s08b/animal/ninja/ninja_native_combat.h",
    "overlays/s10a/animal/zako10/put.c", "overlays/s14e/animal/zako14/put.c",
    "overlays/s19a/guard/effects.c",
}
# The effects themselves.
EFFECTS = {"anime/effect/bullet.c", "anime/animconv/anime.h"}
EFFECT_CALL = re.compile(r"\bAN_(?:BulletSmoke|SocomFlash)\s*\(")
SWITCH = re.compile(r"\bAN_SetCasing\s*\(([^;]*)\)\s*;")
failures = []


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8", errors="replace")


def check(condition: bool, message: str) -> None:
    if not condition:
        failures.append(message)


def code(text: str) -> str:
    """Without comments, #else branches (the original build) and prototypes."""
    text = re.sub(r"/\*.*?\*/|//[^\n]*", "", text, flags=re.S)
    text = re.sub(r"^#else\b.*?^#endif", "#endif", text, flags=re.S | re.M)
    return re.sub(r"^(?:extern\s+)?void\s+\*?AN_\w+\s*\([^;{]*\)\s*;", "", text, flags=re.M)


callers = {}
for path in sorted(VENDOR.rglob("*.[ch]")):
    text = read(path)
    if "AN_BulletSmoke" in text or "AN_SocomFlash" in text or "AN_SetCasing" in text:
        callers[path.relative_to(VENDOR).as_posix()] = code(text)

for name, text in callers.items():
    if name in EFFECTS:
        continue
    check(name in PLAYER or name in OTHERS, f"{name} is a new user of the shot effects: does it need AN_SetCasing?")
    if name in OTHERS:
        check(not SWITCH.search(text), f"{name}: not the player's gun, must keep the original casing")
for name, count in PLAYER.items():
    text = callers.get(name, "")
    calls = [match.start() for match in EFFECT_CALL.finditer(text)]
    check(len(calls) == count, f"{name}: {len(calls)} shot effects, expected {count}")
    for call in calls:
        before = [m.group(1).strip() for m in SWITCH.finditer(text[:call])]
        after = [m.group(1).strip() for m in SWITCH.finditer(text[call:])]
        check(bool(before) and before[-1] != "1", f"{name}: the original casing is not switched off for a VR shot")
        check(bool(after) and after[0] == "1", f"{name}: the original casing is not switched on again after a VR shot")
effects = callers["anime/effect/bullet.c"]
check(effects.count("NEW_CASING_ANIME(") + effects.count("NEW_CASING_ANIME (") == 3,
      "anime/effect/bullet.c: both casing sprites must go through NEW_CASING_ANIME")

# The guns with cartridges agree with the tests' tables, and both tests are registered.
native = read(ROOT / "tests" / "mgs_vr_shot_casing_test.c")
rows = re.findall(r'\{ "([^"]+)", New\w+, ([01]), \w+ \}', native)
guns = read(GODOT / "vr_guns.gd")
models = guns[guns.index("const MODELS := {"):guns.index("const VERY_EASY_MODELS := {")]
blocks = re.split(r"^\t(\d+): \{", models, flags=re.M)
cartridges = {int(blocks[i]) for i in range(1, len(blocks), 2) if '"calibre"' in blocks[i + 1]}
check(len(rows) == 10 and {i for i, row in enumerate(rows) if row[1] == "1"} == cartridges,
      f"vr_guns.gd calibres {sorted(cartridges)} differ from mgs_vr_shot_casing_test.c")
check("vr_shot_casing_test" in read(ROOT / "tools" / "test-godot.ps1"), "vr_shot_casing_test not registered")
check("add_test(NAME mgs_vr_shot_casing_test" in read(ROOT / "CMakeLists.txt"), "mgs_vr_shot_casing_test not registered")

# Recorded in the patch stack.
lock = json.loads(read(ROOT / "sources.lock.json"))
check(any(PATCH in entry.get("patches", []) for entry in lock["repositories"]), f"{PATCH} is not in sources.lock.json")
patch = read(ROOT / PATCH) if (ROOT / PATCH).exists() else ""
for name in ["anime/animconv/anime.h", "anime/effect/bullet.c", *PLAYER]:
    check(f"+++ b/source/{name}" in patch, f"{PATCH} does not record source/{name}")

for failure in failures:
    print("FAIL:", failure)
print(f"test_vr_shot_casing_wiring: {len(callers)} files, failed={len(failures)}")
sys.exit(1 if failures else 0)
