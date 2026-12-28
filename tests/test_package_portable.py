"""The portable launcher must never carry the player's discs or anything made from them."""

import hashlib
import struct
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path

PROJECT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(PROJECT / "tools"))

import package_portable  # noqa: E402


class PackageTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)

    def write(self, files, originals=()):
        return package_portable.write_payload(files, self.root / "a.zip", set(originals))

    def test_refuses_original_data(self):
        texture = b"a texture from the disc"
        source = self.root / "plain.png"
        source.write_bytes(texture)
        with self.assertRaisesRegex(ValueError, "Original game data"):
            self.write({"godot-project/plain.png": source}, [hashlib.sha256(texture).hexdigest()])

    def test_refuses_discs_symbols_and_caches(self):
        disc = b"\0" + b"\xff" * 10 + b"\0" + b"\1" * 2340
        for name, data in {
            "data.bin": disc,
            "renamed.txt": b"MComprHD....",
            "game.cue": b"x",
            "game.PDB": b"x",
            ".local/godot-content/catalog.json": b"{}",
            "godot-project/mods/a/mod.json": b"{}",
        }.items():
            with self.subTest(name), self.assertRaises(ValueError):
                package_portable.check(name, data, set())

    def test_refuses_paths_of_this_pc(self):
        local = package_portable.local_paths([r"C:\Users\Someone", r"D:\work\mgs"])
        for text in (
            r"C:\Users\Someone\mgs\game.pdb",
            "c:/users/someone/mgs/file.h",
            r'"C:\\Users\\Someone"',
            "D:/Work/MGS/build",
        ):
            for encoding in ("utf-8", "utf-16-le"):
                with self.subTest(text, encoding=encoding):
                    with self.assertRaisesRegex(ValueError, "PC it was built on: game.exe"):
                        package_portable.check(
                            "game.exe", b"\x01MZ" + text.encode(encoding) + b"\0", set(), local
                        )
        package_portable.check("game.exe", b"vendor/psyz/file.h C:\\Users\\Public", set(), local)
        self.assertIn(str(PROJECT).lower().encode("utf-16-le"), package_portable.LOCAL_PATHS)

    def test_same_files_make_the_same_package(self):
        files = {"b.txt": "two", "a/é.txt": "one"}
        sizes = self.write(files)
        first = (self.root / "a.zip").read_bytes()
        self.write(dict(reversed(files.items())))
        self.assertEqual(first, (self.root / "a.zip").read_bytes())
        self.assertEqual(sizes, {"a/é.txt": 3, "b.txt": 3})
        with zipfile.ZipFile(self.root / "a.zip") as archive:
            self.assertEqual(archive.read("payload.list").decode(), "3 a/é.txt\n3 b.txt\n")

    def test_footer_describes_the_package(self):
        launcher, payload, output = (self.root / name for name in ("l.exe", "p.zip", "o.exe"))
        launcher.write_bytes(b"MZ" + b"\0" * 100)
        payload.write_bytes(b"a zip")
        package_portable.append_payload(launcher, payload, output)
        data = output.read_bytes()
        self.assertEqual(data[-56:-48], b"PSXVRPK1")
        offset, length = struct.unpack("<qq", data[-48:-32])
        self.assertEqual(data[offset : offset + length], b"a zip")
        self.assertEqual(data[-32:], hashlib.sha256(b"a zip").digest())
        with self.assertRaises(ValueError):
            package_portable.append_payload(output, payload, self.root / "twice.exe")

    def test_project_files_match_the_launcher(self):
        """GodotProject.RuntimeFiles copies the same folders and generated files."""
        source = (PROJECT / "launcher/GodotProject.cs").read_text(encoding="utf-8")
        for name in package_portable.GENERATED:
            self.assertIn(f'"{name}"', source)
        self.assertIn('RuntimeFolders = { "vr_models" }', source)


if __name__ == "__main__":
    unittest.main()
