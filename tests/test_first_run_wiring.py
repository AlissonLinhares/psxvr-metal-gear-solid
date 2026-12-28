"""What the launcher and the renderer have to agree on for the first start."""

import re
import sys
import tempfile
import unittest
from pathlib import Path

PROJECT = Path(__file__).resolve().parents[1]
RENDERER = PROJECT / "renderers/godot/project"
sys.path.insert(0, str(PROJECT / "tools"))

import prepare_player_content as content  # noqa: E402


def read(path):
    return path.read_text(encoding="utf-8")


class FirstRunTest(unittest.TestCase):
    def setUp(self):
        self.runtime = read(RENDERER / "runtime.gd")

    def test_missing_headset_is_reported_before_the_content_is_read(self):
        token = re.search(r'NotReadyLine = "(\w+)"', read(PROJECT / "launcher/VrRuntime.cs")).group(1)
        start = self.runtime.index("func _ready()")
        report = self.runtime.index(f'print("{token}")', start)
        self.assertLess(report, self.runtime.index("load_responsive", start))
        self.assertLess(report, self.runtime.index("StartupScreen.new()", start))

    def test_player_files_stay_where_they_are(self):
        """Godot names the folder of user:// (holsters, grips) after the project."""
        project = read(RENDERER / "project.godot")
        self.assertIn('config/name="MGS Integral — Godot renderer prototype"\n', project)
        self.assertNotIn("custom_user_dir", project)
        self.assertNotIn("application", read(PROJECT / "launcher/GodotSession.cs").lower())

    def test_window_name(self):
        self.assertIn('WINDOW_TITLE := "PSX VR: Metal Gear Solid"', self.runtime)
        self.assertIn("get_window().title = WINDOW_TITLE", self.runtime)
        # Deferred: the engine puts "(DEBUG)" back once the scene is ready.
        self.assertIn("DisplayServer.window_set_title.call_deferred(WINDOW_TITLE)", self.runtime)

    def test_converter_writes_the_note_the_game_reads(self):
        source = read(RENDERER / "prepared_stamp.gd")
        self.assertIn(f"const CHECK := {content.STAMP_CHECK}\n", source)
        with tempfile.TemporaryDirectory() as folder:
            prepared = Path(folder) / "godot-content"
            prepared.mkdir()
            (prepared / "catalog.json").write_bytes(b"{}")
            content.write_stamp(prepared)
            suffix = re.search(r'trim_suffix\("/"\) \+ "([^"]+)"', source).group(1)
            self.assertEqual(
                read(Path(folder) / f"godot-content{suffix}"),
                '{"catalog": "44136fa355b3678a1146ad16f7e8649e94fb4fc21fe77e8310c060f61caaff8a", "check": 1}',
            )


if __name__ == "__main__":
    unittest.main()
