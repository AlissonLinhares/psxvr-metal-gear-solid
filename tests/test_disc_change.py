"""Exercise the native disc-change boundary with two complete synthetic images."""

import argparse
import subprocess
import tempfile
from pathlib import Path

from tests.chd_writer import write_chd
from tests.test_safety import CUE, sector_fixture


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("probe", type=Path)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="mgs-disc-change-") as temporary:
        paths, raw, subchannel, chd = [], [], [], []
        for number in (1, 2):
            directory = Path(temporary) / f"disc{number}"
            directory.mkdir()
            content = b"".join(sector_fixture())
            if number == 2:
                content = content.replace(b"SLPM_862.47", b"SLPM_862.48")
            (directory / "disc.bin").write_bytes(content)
            cue = directory / "disc.cue"
            cue.write_text(CUE, encoding="ascii")
            paths.append(str(cue))
            raw.append(str(directory / "raw.iso"))
            Path(raw[-1]).write_bytes(content)
            subchannel.append(str(directory / "subchannel.img"))
            Path(subchannel[-1]).write_bytes(
                b"".join(
                    content[start : start + 2352] + b"\x5a" * 96
                    for start in range(0, len(content), 2352)
                )
            )
            chd.append(str(directory / "disc.chd"))
            write_chd(
                Path(chd[-1]),
                [
                    content[start : start + 2352]
                    for start in range(0, len(content), 2352)
                ],
            )
        for images in (
            paths,
            raw,
            subchannel,
            chd,
            [paths[0], raw[1]],
            [chd[0], raw[1]],
            [raw[0], chd[1]],
        ):
            subprocess.run([str(args.probe.resolve()), *images], check=True, timeout=10)


if __name__ == "__main__":
    main()
