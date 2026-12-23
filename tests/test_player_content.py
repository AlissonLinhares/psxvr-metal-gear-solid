"""The first-run disc conversion of the portable launcher, with made-up images."""

import os
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path
from unittest import mock

PROJECT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(PROJECT / "tools"))

import prepare_player_content as content  # noqa: E402

# A worker that only notes that it was stopped.
WATCHER = """
import threading, time, prepare_player_content as content
class Worker:
    dead = False
    def poll(self): return 1 if self.dead else None
    def kill(self): self.dead = True; print("killed", flush=True)
worker = Worker()
threading.Thread(target=content.stop_with_input, args=([worker],), daemon=True).start()
while not worker.dead: time.sleep(0.01)
"""


def sectors(count, stride):
    sector = content.SYNC + b"\0\2\0\2" + b"x" * (content.SECTOR_BYTES - 16)
    return (sector + b"\0" * (stride - content.SECTOR_BYTES)) * count


class PlayerContentTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)

    def image(self, data):
        path = self.root / "disc.img"
        path.write_bytes(data)
        return path

    def run_script(self):
        disc = self.image(b"not a disc" * 1000)
        command = [sys.executable, content.__file__, "--disc-one", disc, "--disc-two", disc]
        return subprocess.run(
            [*command, "--output", self.root / "content/rev"],
            stdin=subprocess.DEVNULL,
            capture_output=True,
            encoding="utf-8",
            timeout=60,
            check=False,
        )

    def test_sector_size(self):
        for stride in (content.SECTOR_BYTES, content.SUBCHANNEL_STRIDE):
            path = self.image(sectors(20, stride))
            self.assertEqual(content.sector_stride(path), stride)
            with path.open("rb") as handle:
                disc = content.StridedDisc(handle, path.stat().st_size, stride)
                self.assertEqual(len(disc.raw_sector(3)), content.SECTOR_BYTES)
        for data in (b"not a disc" * 1000, sectors(20, content.SECTOR_BYTES)[:-5]):
            with self.assertRaisesRegex(ValueError, "Not a complete raw disc image"):
                content.sector_stride(self.image(data))

    def test_chd_needs_its_reader(self):
        with self.assertRaisesRegex(ValueError, "CHD"):
            content.raw_image(self.image(b"MComprHD" + b"\0" * 100), None, self.root)

    def test_failure_says_why_and_leaves_nothing(self):
        result = self.run_script()
        self.assertEqual(result.returncode, 1)
        reason = result.stderr.strip().splitlines()[-1]
        self.assertRegex(reason, r"^Disc \d: Not a complete raw disc image")
        self.assertEqual(list((self.root / "content").iterdir()), [])

    def test_finished_content_is_kept(self):
        for name in content.FOLDERS.values():
            (self.root / "content/rev" / name).mkdir(parents=True)
            (self.root / "content/rev" / name / "catalog.json").write_text("{}")
        self.assertEqual(self.run_script().returncode, 0)

    def test_stops_when_the_launcher_ends(self):
        reading, writing = os.pipe()
        process = subprocess.Popen(
            [sys.executable, "-c", WATCHER],
            cwd=PROJECT / "tools",
            stdin=reading,
            stdout=subprocess.PIPE,
            text=True,
        )
        os.close(reading)
        time.sleep(0.5)
        running = process.poll() is None
        os.close(writing)
        output, _ = process.communicate(timeout=20)
        self.assertTrue(running, "Stopped although the launcher is still there")
        self.assertEqual(output.strip(), "killed")

    def test_finishes_while_the_launcher_waits(self):
        """Python aborts at exit if a thread still holds the buffered standard input."""
        code = "\n".join(
            [
                "import threading, time, prepare_player_content as content",
                "threading.Thread(target=content.stop_with_input, args=([],), daemon=True).start()",
                "time.sleep(0.3)",
            ]
        )
        with subprocess.Popen(
            [sys.executable, "-c", code],
            cwd=PROJECT / "tools",
            stdin=subprocess.PIPE,
            stderr=subprocess.PIPE,
        ) as process:
            process.wait(timeout=20)
            self.assertEqual((process.returncode, process.stderr.read()), (0, b""))

    def test_removes_only_abandoned_work(self):
        old, new, other = (self.root / name for name in (".prepare-1", ".prepare-2", "rev"))
        for folder in (old, new, other):
            folder.mkdir()
        os.utime(old, (1, 1))
        os.utime(other, (1, 1))
        content.remove_abandoned(self.root)
        self.assertFalse(old.exists())
        self.assertTrue(new.exists() and other.exists())

    def test_needs_free_space(self):
        options = mock.Mock(output=self.root / "content/rev", stop_with_input=False)
        with mock.patch.object(content.shutil, "disk_usage", return_value=mock.Mock(free=1)):
            with self.assertRaisesRegex(OSError, "MB free"):
                content.prepare_both(options)


if __name__ == "__main__":
    unittest.main()
