"""Wiring of the VR guard return zone (include/mgs_vr_guard_return.h): the original search runs
first and its answer is handed to the helper, in the native build only; nothing else about the
return changes; the stages with their own guards are untouched; the edit is in the patch stack."""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
VENDOR = ROOT / "vendor" / "mgs" / "source"
PATCH = "patches/mgs-vr-guard-return.patch"
failures = []


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8", errors="replace")


def check(condition: bool, message: str) -> None:
    if not condition:
        failures.append(message)


text = re.sub(r"/\*.*?\*/", "", re.sub(r"\s+", "", read(VENDOR / "enemy" / "check.c")))
zones = ("EnemyCommand.map->hzd,(char)COM_PlayerAddressOne[work->field_B78],"
         "EnemyCommand.field_0x58[EnemyCommand.c_reset_pos],")
original = f"warp=HZD_BoundOutZone({zones}200);"
helper = f"#ifdefMGS_NATIVEwarp=MgsVrGuardReturnZone({zones}&GM_PlayerPosition,warp);#endif"
check(original + helper in text, "check.c does not refine the original return zone right after finding it")
check(text.count("MgsVrGuardReturnZone(") == 1, "check.c must call MgsVrGuardReturnZone exactly once")
check('#include"mgs_vr_guard_return.h"' in text, "check.c does not include mgs_vr_guard_return.h")

source = read(ROOT / "src" / "mgs_vr_guard_return.c")
check("if (!MgsVrEnabled() || !MgsVrHeadDirection(&head_yaw, NULL))\n        return original;" in source,
      "the helper does not keep the original zone without VR or a headset pose")
route = re.search(r"#define MGS_VR_RETURN_ROUTE (\d+)", read(ROOT / "include" / "mgs_vr_guard_return.h"))
check(route is not None and route.group(1) == "200", "MGS_VR_RETURN_ROUTE is not check.c's 200")

lock = json.loads(read(ROOT / "sources.lock.json"))
mgs = next(r for r in lock["repositories"] if r["path"] == "vendor/mgs")
check(PATCH in mgs["patches"], f"{PATCH} is not in sources.lock.json")
patch = read(ROOT / PATCH)
check(re.findall(r"^\+\+\+ b/(\S+)", patch, re.M) == ["source/enemy/check.c"], f"{PATCH} must touch only check.c")
cmake = read(ROOT / "CMakeLists.txt")
for name in ("src/mgs_vr_guard_return.c", "mgs_vr_guard_return_test", "test_vr_guard_return_wiring.py"):
    check(name in cmake, f"CMakeLists.txt does not register {name}")

if failures:
    print("\n".join(failures))
    sys.exit(1)
print("VR refines the guards' original return zone, and nothing else.")
