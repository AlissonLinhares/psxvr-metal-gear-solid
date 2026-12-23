"""Cross-layer wiring of the VR seat on the escape jeep (include/mgs_vr_ride.h, vr_ride.gd): the
game's gunners feed it, the wire layout agrees on both sides, the hooks are in the patch stack."""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
GODOT = ROOT / "renderers" / "godot" / "project"
VENDOR = ROOT / "vendor" / "mgs" / "source"
failures = []


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8", errors="replace")


def check(condition: bool, message: str) -> None:
    if not condition:
        failures.append(message)


def define(text: str, name: str) -> int:
    match = re.search(r"#define\s+%s\s+\(?(-?\d+)\)?" % name, text)
    return int(match.group(1)) if match else -99999


def vector(text: str, name: str) -> list[int]:
    match = re.search(r"SVECTOR\s+%s\s*=\s*\{([^}]*)\}" % name, text)
    return [int(value) for value in match.group(1).split(",")][:3] if match else []


header = read(ROOT / "include" / "mgs_vr_ride.h")
tunnel = read(VENDOR / "overlays" / "s19b" / "takabe" / "jeep_sne" / "jeep_sne.c")
garage = read(VENDOR / "overlays" / "s19a" / "props_snake.c")
native = read(ROOT / "src" / "mgs_godot_vr.c")
rig = read(GODOT / "vr_rig.gd")
view = read(GODOT / "scene_view.gd")
effects = read(GODOT / "world_effects.gd")
shader = read(GODOT / "world_effect_geometry.gdshaderinc")

# The seat is where both stages stand Snake.
pivot = [0, define(header, "MGS_VR_RIDE_PIVOT_Y"), define(header, "MGS_VR_RIDE_PIVOT_Z")]
snake = [define(header, "MGS_VR_RIDE_SNAKE_" + axis) for axis in "XYZ"]
data = read(VENDOR / "overlays" / "s19b" / "overlay2.c")
check(vector(data, "s19b_dword_800C3A48") == pivot and vector(data, "s19b_dword_800C3A50") == snake, "The tunnel's gunner stands elsewhere")
data = read(VENDOR / "overlays" / "s19a" / "props_data.c")
check(vector(data, "GarageGunOffset") == pivot and vector(data, "GarageSnakeOffset") == snake, "The garage's gunner stands elsewhere")

# Fed by the VR gunner hook only (after its VR check): the original game never runs it.
for name, text, hook in [("s19b", tunnel, "EscapeVrM60"), ("s19a", garage, "GarageVrM60")]:
    body = text[text.find("static int %s(" % hook):]
    body = body[:body.find("\n}\n")]
    check(0 <= body.find("if (!MgsVrEnabled())\n        return 0;") < body.find("MgsVrRideUpdate(GV_Time"), name + ": the seat is not behind the VR check")
    check(body.find("MgsVrRideUpdate(") < body.find("return 1;"), name + ": the seat is lost when Snake dies")
    check(text.count("MgsVrRideUpdate(") == 1 and text.count("MgsVrRideReset();") == 1, name + ": seat hooks missing")
check("Takabe_JeepSystem.pos.vz" in tunnel, "s19b: the road's step is not sent")
check("{0, 0, 0}; /* the jeep drives" in garage, "s19a: a standing garage sends a road step")

# The wire: seat of the captured frame, at bytes 656..671 on both sides.
check("MgsVrRideSeat(GV_Time, eye, &facing, scroll)" in native, "mgs_godot_vr.c does not send the seat")
check("offsetof(VrState, ride) == 656 && offsetof(VrState, ride_scroll) == 660" in native, "The ride's place in VrState is not checked")
check("payload.size() >= 672 and payload.decode_s32(656) != 0 and native_flags & VIEW_M60_GUNNER" in rig, "vr_rig.gd does not read the seat")
check("payload.decode_s32(660), payload.decode_s32(664), payload.decode_s32(668)" in rig, "vr_rig.gd does not read the road's step")
check(rig.count("ride.stop()") == 2, "vr_rig.gd does not end the ride on foot and in cinema")
check("anchor = ride.position if ride.active else _smoothed_eye(now)" in rig, "The view is not on the seat")
advance, anchor, held = rig.find("ride.advance("), rig.find("anchor = ride.position"), rig.find("_place_held(gameplay")
check(0 <= advance < anchor < held, "The ride must be played out before the view and the hidden held model")
check("var yaw := ride.yaw if ride.active" in rig, "The view does not turn with the played out jeep")

# Models and sprites of the same game frame.
check(0 <= view.find("ride.scene_received(instances") < view.find("effects.update_effects("), "The scene is not given to the ride before its sprites")
check("entry.root = camera.transform * matrix(payload, offset)" in view, "scene_view.gd does not give the models' places")
check("ride.near_rider(transform * position)" in effects and "RIDER_SHIFT = 11" in effects, "Sprites are not told what they ride with")
check(">> 11) & 3" in shader and "global uniform mat4 mgs_ride_shift;" in shader, "The sprite shader does not read it")
check("mgs_ride_shift={" in read(GODOT / "project.godot"), "project.godot does not declare mgs_ride_shift")

# Built, recorded, registered.
cmake = read(ROOT / "CMakeLists.txt")
check("src/mgs_vr_m60.c src/mgs_vr_ride.c src/mgs_invulnerability.c" in cmake, "mgs_vr_ride.c is not in the game")
patches = [p for r in json.loads(read(ROOT / "sources.lock.json"))["repositories"] for p in r["patches"]]
name = "patches/mgs-vr-jeep-ride.patch"
check(name in patches and patches.index(name) > patches.index("patches/mgs-vr-m60.patch"), "The jeep ride patch is not in the stack after the M60's")
patch = read(ROOT / name) if (ROOT / name).exists() else ""
for path in ["source/overlays/s19a/props_snake.c", "source/overlays/s19b/takabe/jeep_sne/jeep_sne.c"]:
    check(path in patch, "%s does not cover %s" % (name, path))
check("vr_jeep_ride_test" in read(ROOT / "tools" / "test-godot.ps1"), "vr_jeep_ride_test is not registered")

for failure in failures:
    print("FAIL:", failure)
print("MGS_VR_JEEP_RIDE_WIRING checks failed=%d" % len(failures))
sys.exit(1 if failures else 0)
