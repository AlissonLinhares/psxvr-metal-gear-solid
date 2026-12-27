"""VR scrolling wall textures: the native side, the wire and the Godot shader must agree.

The cargo elevator fight (s14e, script ea54.g) keeps the platform still and rotates the shaft
wall textures in VRAM (takabe/tex_scrl.c), so the walls rise past Snake. The headset draws
prepared textures, so without this the walls stood still and the ride seemed to stop until
the fight ended. The game sends 8 slots (id | offset << 16 | rows << 24) at bytes 592..623 of
the VR state; vr_rig.gd turns them into four ivec4 shader globals and
reference_packet.gdshaderinc rotates the texture rows of the materials with that id.
"""
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GODOT = ROOT / "renderers" / "godot" / "project"
GLOBALS = ["mgs_tex_scroll_ids0", "mgs_tex_scroll_ids1", "mgs_tex_scroll_rows0", "mgs_tex_scroll_rows1"]


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8")


def shader_row(uv_y: float, rows: int, offset: int) -> float:
    """reference_packet.gdshaderinc scrolled_uv(), in Python, as a texture row."""
    y = uv_y * (rows + 1)
    if offset and y < rows:
        y = (y + offset) % rows
    return y


class TexScrollWiring(unittest.TestCase):
    def test_wire_offsets_match(self):
        native = read(ROOT / "src" / "mgs_godot_vr.c")
        self.assertIn("sizeof(VrState) == 2236", native)
        self.assertIn("offsetof(VrState, tex_scroll) == 592", native)
        self.assertIn("MgsVrGetTexScroll(state.tex_scroll);", native)
        rig = read(GODOT / "vr_rig.gd")
        self.assertIn("payload.size() >= 624", rig)
        self.assertIn("payload.decode_u32(592 + slot * 4)", rig)
        for name in GLOBALS:
            self.assertIn(f'&"{name}"', rig)

    def test_globals_declared_and_read(self):
        project = read(GODOT / "project.godot")
        shader = read(GODOT / "reference_packet.gdshaderinc")
        for name in GLOBALS:
            self.assertRegex(project, rf'{name}=\{{\s*"type": "ivec4"')
            self.assertIn(f"global uniform ivec4 {name};", shader)
        self.assertIn("textureGrad(albedo_texture, scrolled_uv(uv, scroll), dFdx(uv), dFdy(uv))", shader)
        self.assertIn("texture(mask, scrolled_uv(uv, tex_scroll()))", shader)

    def test_materials_carry_texture_id(self):
        materials = read(GODOT / "reference_materials.gd")
        self.assertIn('set_shader_parameter("texture_code", identity.get_file().get_basename().hex_to_int())', materials)

    def test_actor_reports_its_moves(self):
        actor = read(ROOT / "vendor" / "mgs" / "source" / "takabe" / "tex_scrl.c")
        for call in ["MgsVrTexScrollAdd(work, tex->id, work->rects[i].h)",
                     "MgsVrTexScrollMove(work, work->speed, work->f2C.h)",
                     "MgsVrTexScrollRemove(work)"]:
            self.assertIn(call, actor)
        patch = read(ROOT / "patches" / "mgs-vr-tex-scroll.patch")
        self.assertIn("MgsVrTexScrollMove", patch)
        self.assertIn('"patches/mgs-vr-tex-scroll.patch"', read(ROOT / "sources.lock.json"))

    def test_shader_rotation_matches_vram(self):
        # After the actor's moves VRAM row r holds original row (r + offset) mod rows; the
        # last row never moves. Native packet UVs are (v + 0.5) / (h + 1) (mgs_godot_scene.c).
        for rows in (31, 63, 127):
            for offset in (0, 1, 17, rows - 1):
                for row in range(rows + 1):
                    expected = (row + offset) % rows if row < rows else row
                    sampled = int(shader_row((row + 0.5) / (rows + 1), rows, offset))
                    self.assertEqual(sampled, expected, (rows, offset, row))

    def test_packing_fits_shader(self):
        rig = read(GODOT / "vr_rig.gd")
        self.assertIn("(scroll[slot] >> 16) & 0xffff", rig)
        shader = read(GODOT / "reference_packet.gdshaderinc")
        self.assertIn("float rows = float(packed >> 8);", shader)
        self.assertIn("float offset = float(packed & 255);", shader)
        header = read(ROOT / "include" / "mgs_vr.h")
        self.assertTrue(re.search(r"#define MGS_VR_TEX_SCROLLS 8\b", header))


if __name__ == "__main__":
    unittest.main()
