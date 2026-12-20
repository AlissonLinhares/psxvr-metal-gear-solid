"""Wiring of the Modern VR destroyed-camera option (include/mgs_camera_alert.h): each surveillance
camera, once, at the start of its destruction branch, makes the warning noise (a gunshot's, 200)
at its own position; no alarm is raised; gun cameras stay as in the original; the option comes
from the launcher's flag; the vendor edits are recorded in the patch stack and built."""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
VENDOR = ROOT / "vendor" / "mgs" / "source"
PATCH = "patches/mgs-vr-camera-alerts.patch"
failures = []


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8", errors="replace")


def check(condition: bool, message: str) -> None:
    if not condition:
        failures.append(message)


def compact(text: str) -> str:
    return re.sub(r"/\*.*?\*/", "", re.sub(r"\s+", "", text))


def body(text: str, signature: str) -> str:
    """The compacted body of the function whose compacted signature is given."""
    start = text.find(signature)
    if start < 0:
        return ""
    depth, i = 0, text.find("{", start)
    for j in range(i, len(text)):
        depth += {"{": 1, "}": -1}.get(text[j], 0)
        if depth == 0:
            return text[i:j + 1]
    return ""


def define(text: str, name: str) -> str:
    match = re.search(r"#define\s+%s\s+(\S+)" % name, text)
    return match.group(1) if match else ""


# A warning, not an alert: the noise of an unsuppressed gunshot.
header = read(ROOT / "include" / "mgs_camera_alert.h")
check(define(header, "MGS_CAMERA_WARNING_NOISE") == "200", "the warning noise is not a gunshot's 200")
check(define(header, "MGS_CAMERA_WARNING_LENGTH") == "2", "the warning noise length is not a gunshot's 2")
socom = compact(read(VENDOR / "weapon" / "socom.c"))
check("GM_SetNoise(200,2," in socom, "socom.c no longer makes the 200/2 gunshot noise the warning copies")

# The option is the launcher's MGS_MODERN_CAMERA_ALERT, read through mgs_vr_experience.h.
helper = compact(read(ROOT / "src" / "mgs_camera_alert.c"))
check("returnMgsModern(MGS_MODERN_CAMERA_ALERT);" in helper, "mgs_camera_alert.c is not gated on MGS_MODERN_CAMERA_ALERT")
check("MGS_MODERN_CAMERA_ANY_FIREARM" not in helper, "mgs_camera_alert.c must not depend on the any-firearm option")
check('"MGS_MODERN_CAMERA_ALERT"' in read(ROOT / "src" / "mgs_vr_experience.c"),
      "mgs_vr_experience.c does not read MGS_MODERN_CAMERA_ALERT")

# Each camera: (file, its Act function, its position).
CAMERAS = (
    ("enemy/camera.c", "voidCameraAct_800D5F64(Work*work)", "&ctrl->mov"),
    ("enemy/camera2.c", "staticvoidAct(Work*work)", "&work->control.mov"),
)
warning = "#ifdefMGS_NATIVEif(MgsCameraDestroyedWarning()){GM_SetNoise(MGS_CAMERA_WARNING_NOISE,MGS_CAMERA_WARNING_LENGTH,%s);}#endif"
for name, act, position in CAMERAS:
    text = compact(read(VENDOR / name))
    check('#ifdefMGS_NATIVE#include"mgs_camera_alert.h"#endif' in text, f"{name} does not include mgs_camera_alert.h (native only)")
    check(text.count("MgsCameraDestroyedWarning()") == 1, f"{name} does not ask MgsCameraDestroyedWarning exactly once")
    # No alarm from the destruction (the earlier alert version is gone).
    check("MgsCameraDestroyed(" not in text and "CameraAlarm" not in text, f"{name} still raises the alarm on destruction")
    act_body = body(text, act)
    call = warning % position
    at = act_body.find(call)
    check(at > 0, f"{name}: Act does not make the warning noise at the camera in the native build")
    check(act_body[:at].endswith("}else{"), f"{name}: the warning is not at the start of the destruction branch")
    check(0 < act_body.find("AN_Blast_Mini(", at) - at - len(call) < 200,
          f"{name}: the warning is not in the branch that blows the camera up")
    branch = act_body[at:act_body.find("AN_Blast_Mini(", at)]
    check("ENE_SetTopCommAL" not in branch and "GM_AlertMode" not in branch and "GM_AlertLevel" not in branch,
          f"{name}: the destruction branch raises the alarm")

# Gun cameras are left as in the original.
check("mgs_camera_alert" not in read(VENDOR / "okajima" / "guncame.c"), "guncame.c must stay as in the original")

# Recorded in the patch stack and built.
lock = json.loads(read(ROOT / "sources.lock.json"))
mgs = next(r for r in lock["repositories"] if r["path"] == "vendor/mgs")
check(PATCH in mgs["patches"], f"{PATCH} is not in sources.lock.json")
patch = read(ROOT / PATCH)
for name, *_ in CAMERAS:
    check(f"+++ b/source/{name}" in patch, f"{PATCH} does not cover {name}")
check("guncame.c" not in patch, f"{PATCH} must not touch guncame.c")
cmake = read(ROOT / "CMakeLists.txt")
check("src/mgs_camera_alert.c" in cmake, "CMakeLists.txt does not build src/mgs_camera_alert.c")
check("mgs_camera_alert_test" in cmake, "CMakeLists.txt does not register mgs_camera_alert_test")
check("test_vr_camera_alerts_wiring.py" in cmake, "CMakeLists.txt does not register this wiring test")

if failures:
    print("\n".join(failures))
    sys.exit(1)
print("Destroyed cameras raise the warning noise (no alarm) in both surveillance cameras and the patch stack.")
