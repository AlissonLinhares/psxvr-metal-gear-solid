"""VR snowfield fog: the native side, the wire and the Godot shader must agree.

In VR on the snowfield (s12a Sniper Wolf, s12b, s12c) the game's own fog is switched off (takabe/fog.c)
and the headset draws a light black fog instead, the same for every camera: the eyes and the
PSG1 scope see the far field. The game sends "fog on" at byte 588 of the VR state; vr_rig.gd
turns it into the global shader parameter mgs_native_fog read by reference.gdshader.
"""
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GODOT = ROOT / "renderers" / "godot" / "project"
TAKABE = ROOT / "vendor" / "mgs" / "source" / "takabe"


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8")


def rig_constant(name: str) -> float:
    match = re.search(rf"^const {name} := ([0-9.]+)$", read(GODOT / "vr_rig.gd"), re.M)
    assert match, name
    return float(match.group(1))


def smoothstep(edge0: float, edge1: float, x: float) -> float:
    t = min(max((x - edge0) / (edge1 - edge0), 0.0), 1.0)
    return t * t * (3.0 - 2.0 * t)


def shader_fog(fog: tuple, depth: float) -> float:
    """reference.gdshader native_fog(), in Python."""
    start, end, on, strength = fog
    if on < 0.5:
        return 0.0
    return smoothstep(start, max(end, start + 0.001), depth) * strength


def snow() -> tuple:
    return (rig_constant("SNOW_FOG_START"), rig_constant("SNOW_FOG_END"), 1.0, rig_constant("SNOW_FOG_STRENGTH"))


class WiringTest(unittest.TestCase):
    def test_wire_offset(self):
        source = read(ROOT / "src" / "mgs_godot_vr.c")
        self.assertIn("offsetof(VrState, fog) == 588", source)
        self.assertIn("sizeof(VrState) == 2236", source)
        self.assertIn("state.fog = MgsVrGetFog();", source)
        rig = read(GODOT / "vr_rig.gd")
        self.assertIn("payload.decode_u32(588) if payload.size() >= 592", rig)
        self.assertIn('global_shader_parameter_set(&"mgs_native_fog"', rig)
        self.assertIn("1.0 if fog & 0x10000 else 0.0", rig)

    def test_global_declared(self):
        project = read(GODOT / "project.godot")
        self.assertRegex(project, r'\[shader_globals\]\s*\n\s*mgs_native_fog=\{\s*"type": "vec4",\s*"value": Vector4\(0, 0, 0, 0\)')
        shader = read(GODOT / "reference.gdshader")
        self.assertIn("global uniform vec4 mgs_native_fog;", shader)
        self.assertIn("shade *= 1.0 - native_fog(-VERTEX.z);", shader)
        self.assertIn("if (mgs_native_fog.z < 0.5) return 0.0;", shader)

    def test_same_fog_for_every_camera(self):
        # No zoom or projection: aiming with the scope does not change the fog.
        shader = read(GODOT / "reference.gdshader")
        body = shader[shader.index("float native_fog"):shader.index("void vertex()")]
        self.assertNotIn("PROJECTION", body)
        self.assertNotIn("zoom", body)

    def test_snowfield_only_original_fog_off(self):
        fog = read(TAKABE / "fog.c")
        for area in ("s12a", "s12b", "s12c"):
            self.assertIn(f'strcmp(area, "{area}") == 0', fog)
        self.assertIn("MgsVrSnowFog = MgsVrEnabled() && MgsVrSnowfield();", fog)
        self.assertIn("s12c_800DAA4C = s12c_800DAA40;", fog)
        # The fog renderer's VR pass (stable floor tiles) follows the same snowfield switch.
        libdg2 = read(TAKABE / "libdg2.c")
        self.assertIn("return MgsVrSnowFog && MgsGodotRetainObjects(objs);", libdg2)
        self.assertNotIn("MgsVrEnabled", libdg2)
        patch = read(ROOT / "patches" / "mgs-vr-fog-view.patch")
        self.assertIn("source/takabe/fog.c", patch)
        self.assertIn("source/takabe/libdg2.c", patch)

    def test_light_fog_far_field_visible(self):
        fog = snow()
        self.assertLessEqual(fog[3], 0.75, "light: the far field keeps at least 25% of its light")
        self.assertGreaterEqual(fog[3], 0.3, "still visible as fog")
        for depth in (0.0, 1.0, 2.0, fog[0]):
            self.assertEqual(shader_fog(fog, depth), 0.0, f"clear up close ({depth})")
        for depth in (20.0, 40.0, 80.0, 200.0, 1000.0):
            self.assertGreaterEqual(1.0 - shader_fog(fog, depth), 0.25, f"visible far away ({depth})")
        last = 0.0
        for step in range(2000):
            amount = shader_fog(fog, step * 0.1)
            self.assertGreaterEqual(amount + 1e-9, last, "grows with distance, never jumps back")
            last = amount
        # Seen at Sniper Wolf's range (about 25 000 native units) it is clearly there.
        self.assertGreater(shader_fog(fog, 25.0), 0.3)

    def test_wolf_glint_hidden_in_vr(self):
        wolf = read(ROOT / "vendor" / "mgs" / "source" / "okajima" / "wolf" / "unknown.c")
        self.assertRegex(wolf, r"if \(MgsVrEnabled\(\)\)\s+DG_InvisiblePrim\(work->f7E0\);\s+else\s+#endif\s+DG_VisiblePrim\(work->f7E0\);")
        self.assertIn("patches/mgs-vr-wolf-glint.patch", read(ROOT / "sources.lock.json"))

    def test_no_fog_sent_changes_nothing(self):
        start, end, _, strength = snow()
        for depth in (0.0, 5.0, 60.0, 500.0):
            self.assertEqual(shader_fog((start, end, 0.0, strength), depth), 0.0)


if __name__ == "__main__":
    unittest.main()
