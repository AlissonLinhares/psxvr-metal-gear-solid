"""Compare CHD images of every supported codec with the raw image they hold."""

import random
import subprocess
import sys
import tempfile
from pathlib import Path

from tests.chd_writer import CDFL, CDLZ, CDZL, PLAIN, with_ecc, write_chd
from tests.test_safety import bcd


def image(count: int) -> list[bytes]:
    """Sectors with and without parity, random and repetitive data, and equal hunks."""
    source = random.Random(1998)
    sectors = []
    for index in range(count):
        position = index + 150
        header = [bcd(position // 4500), bcd(position // 75 % 60), bcd(position % 75)]
        sector = b"\0" + b"\xff" * 10 + b"\0" + bytes([*header, 2])
        sector += source.randbytes(8) * 250 + source.randbytes(336)
        sectors.append(with_ecc(sector) if index % 3 else sector)
    return sectors + sectors[:16]


def main(probe: Path, reader: Path) -> None:
    sectors = image(99)
    with tempfile.TemporaryDirectory(prefix="mgs-chd-") as temporary:
        raw = Path(temporary) / "disc.bin"
        raw.write_bytes(b"".join(sectors))
        codecs = [(CDLZ,), (CDZL,), (CDFL,), (PLAIN,), (CDLZ, CDZL, CDFL, PLAIN)]
        for number, choice in enumerate(codecs):
            chd = Path(temporary) / f"{number}.chd"
            write_chd(chd, sectors, choice)
            subprocess.run([str(probe), str(chd), str(raw)], check=True, timeout=20)
            copy = Path(temporary) / f"cópia {number}.bin"
            subprocess.run([str(reader), str(chd), str(copy)], check=True, timeout=20)
            if copy.read_bytes() != raw.read_bytes():
                raise AssertionError(f"The CHD reader changed the image: {choice}")
        # A changed byte must be noticed, not played.
        content = bytearray(chd.read_bytes())
        content[2000] ^= 0x40
        chd.write_bytes(content)
        result = subprocess.run(
            [str(probe), str(chd), str(raw)],
            capture_output=True,
            text=True,
            timeout=20,
            check=False,
        )
        if result.returncode != 1 or "differs" not in result.stderr:
            raise AssertionError(f"A damaged hunk was accepted: {result}")
        copy = Path(temporary) / "damaged.bin"
        result = subprocess.run(
            [str(reader), str(chd), str(copy)],
            capture_output=True,
            timeout=20,
            check=False,
        )
        if result.returncode != 1 or copy.exists():
            raise AssertionError(f"The CHD reader accepted a damaged hunk: {result}")
    print(f"{len(codecs) + 1} CHD cases passed.")


if __name__ == "__main__":
    main(Path(sys.argv[1]).resolve(), Path(sys.argv[2]).resolve())
