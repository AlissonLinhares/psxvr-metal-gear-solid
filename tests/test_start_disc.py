"""--start-disc chooses the disc a development stage starts from. No game boot."""

import subprocess
import sys
import tempfile
from pathlib import Path

ONE, TWO = "missing one.bin", "missing two.iso"
# Arguments, expected exit code, expected message. Missing images stop the start, and the
# message names the image that was put in the drive.
CASES = [
    (["--disc", ONE, "--disc-two", TWO, "--stage", "s17a"], 1, f"Cannot open disc: {ONE}"),
    (["--disc", ONE, "--disc-two", TWO, "--stage", "s17a", "--start-disc", "1"], 1, f"Cannot open disc: {ONE}"),
    (["--disc", ONE, "--disc-two", TWO, "--stage", "s17a", "--start-disc", "2"], 1, f"Cannot open disc: {TWO}"),
    (["--disc", ONE, "--stage", "s17a", "--start-disc", "2"], 2, "Usage:"),
    (["--disc", ONE, "--disc-two", TWO, "--start-disc", "2"], 2, "Usage:"),
    (["--disc", ONE, "--disc-two", TWO, "--stage", "s17a", "--start-disc", "3"], 2, "Usage:"),
]


def main(executable: Path) -> None:
    with tempfile.TemporaryDirectory() as directory:
        for arguments, code, message in CASES:
            result = subprocess.run(
                [str(executable), *arguments],
                capture_output=True,
                cwd=directory,
                text=True,
                timeout=20,
                check=False,
            )
            output = result.stdout + result.stderr
            if result.returncode != code or message not in output:
                raise AssertionError(
                    f"{arguments}: expected {code} with {message!r}, got {result.returncode}\n{output}"
                )
    print(f"{len(CASES)} start disc cases passed.")


if __name__ == "__main__":
    main(Path(sys.argv[1]).resolve())
