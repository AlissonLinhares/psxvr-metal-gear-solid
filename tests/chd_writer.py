"""Write CHD v5 CD images like MAME's chdman createcd, to test the native reader without it.

Hunks use the codecs that chdman picks for CDs (LZMA, Deflate, FLAC), plain storage and
references to equal hunks. FLAC frames are stored verbatim.
"""

import binascii
import lzma
import struct
import zlib
from collections.abc import Iterable
from pathlib import Path

SECTOR_BYTES, SUBCODE_BYTES, FRAMES = 2352, 96, 8
HUNK_BYTES = FRAMES * (SECTOR_BYTES + SUBCODE_BYTES)
CDLZ, CDZL, CDFL, PLAIN, SAME = 0, 1, 2, 4, 5
LZMA_FILTER = [
    {"id": lzma.FILTER_LZMA1, "dict_size": 1 << 16, "lc": 3, "lp": 0, "pb": 2}
]


def deflate(data: bytes) -> bytes:
    encoder = zlib.compressobj(6, zlib.DEFLATED, -15)
    return encoder.compress(data) + encoder.flush()


def ecc_tables() -> tuple[bytes, bytes]:
    forward, backward = bytearray(256), bytearray(256)
    for value in range(256):
        product = value << 1 ^ (0x11D if value & 0x80 else 0)
        forward[value] = product
        backward[value ^ product] = value
    return bytes(forward), bytes(backward)


FORWARD, BACKWARD = ecc_tables()


def with_ecc(sector: bytes) -> bytes:
    """The sector with its Mode 2 parity (P and Q), computed with a zero address."""
    data = bytearray(sector)
    data[12:16] = bytes(4)
    for majors, minors, step, increment, target in (
        (86, 24, 2, 86, 0x81C),
        (52, 43, 86, 88, 0x8C8),
    ):
        size = majors * minors
        for major in range(majors):
            index = (major >> 1) * step + (major & 1)
            first = second = 0
            for _ in range(minors):
                value = data[12 + index]
                index += increment
                if index >= size:
                    index -= size
                first = FORWARD[first ^ value]
                second ^= value
            first = BACKWARD[FORWARD[first] ^ second]
            data[target + major] = first
            data[target + major + majors] = first ^ second
    data[12:16] = sector[12:16]
    return bytes(data)


def flac_crc(data: bytes, polynomial: int, bits: int) -> int:
    value, top, mask = 0, 1 << bits - 1, (1 << bits) - 1
    for byte in data:
        value ^= byte << bits - 8
        for _ in range(8):
            value = (value << 1 ^ (polynomial if value & top else 0)) & mask
    return value


def flac(data: bytes) -> bytes:
    output, block = b"", 2352
    for number in range(len(data) // (block * 4)):
        samples = data[number * block * 4 : (number + 1) * block * 4]
        header = b"\xff\xf8\x79\x18" + bytes([number]) + struct.pack(">H", block - 1)
        frame = header + bytes([flac_crc(header, 0x07, 8)])
        for channel in (0, 2):
            plane = bytearray(block * 2)
            plane[0::2], plane[1::2] = samples[channel::4], samples[channel + 1 :: 4]
            frame += b"\x02" + plane
        output += frame + struct.pack(">H", flac_crc(frame, 0x8005, 16))
    return output


def compress(hunk: bytes, codec: int, ecc: bool) -> bytes:
    frames = [
        hunk[start : start + SECTOR_BYTES + SUBCODE_BYTES]
        for start in range(0, HUNK_BYTES, SECTOR_BYTES + SUBCODE_BYTES)
    ]
    sectors = [frame[:SECTOR_BYTES] for frame in frames]
    subcode = deflate(b"".join(frame[SECTOR_BYTES:] for frame in frames))
    if codec == CDFL:
        return flac(b"".join(sectors)) + subcode
    flags = 0
    for index, sector in enumerate(sectors):
        if (
            ecc
            and sector[:12] == b"\0" + b"\xff" * 10 + b"\0"
            and with_ecc(sector) == sector
        ):
            flags |= 1 << index
            sectors[index] = bytes(12) + sector[12:0x81C] + bytes(276)
    base = b"".join(sectors)
    base = (
        deflate(base)
        if codec == CDZL
        else lzma.compress(base, lzma.FORMAT_RAW, filters=LZMA_FILTER)
    )
    return bytes([flags]) + struct.pack(">H", len(base)) + base + subcode


def write_chd(
    path: Path,
    sectors: Iterable[bytes],
    codecs: tuple[int, ...] = (CDLZ, CDZL, CDFL, PLAIN),
    track: str = "MODE2_RAW",
    tracks: int = 1,
    parent: bytes = bytes(20),
    ecc: bool = True,
) -> None:
    """Hunks take turns with the given codecs; a hunk seen before is only referenced."""
    entries: list[tuple[int, int, int, int]] = []
    seen: dict[bytes, int] = {}
    frames = 0
    with path.open("wb") as output:
        output.write(bytes(124))

        def add(hunk: bytes) -> None:
            number = len(entries)
            hunk = hunk.ljust(HUNK_BYTES, b"\0")
            if hunk in seen:
                entries.append((SAME, 0, seen[hunk], 0))
                return
            if len(seen) < 64:
                seen[hunk] = number
            codec = codecs[number % len(codecs)]
            data = hunk if codec == PLAIN else compress(hunk, codec, ecc)
            if len(data) >= HUNK_BYTES:
                codec, data = PLAIN, hunk
            entries.append(
                (codec, len(data), output.tell(), binascii.crc_hqx(hunk, 0xFFFF))
            )
            output.write(data)

        hunk = b""
        for sector in sectors:
            hunk += bytes(sector) + bytes(SUBCODE_BYTES)
            frames += 1
            if len(hunk) == HUNK_BYTES:
                add(hunk)
                hunk = b""
        if hunk:
            add(hunk)

        metadata = output.tell()
        for number in range(1, tracks + 1):
            text = (
                f"TRACK:{number} TYPE:{track} SUBTYPE:NONE FRAMES:{frames} PREGAP:0 "
                "PGTYPE:MODE1 PGSUB:NONE POSTGAP:0\0"
            ).encode()
            following = output.tell() + 16 + len(text) if number < tracks else 0
            output.write(
                b"CHT2" + struct.pack(">IQ", 1 << 24 | len(text), following) + text
            )

        raw_map, bits = b"", []
        bits += [(4, 4)] * 16  # Huffman tree: sixteen codes of four bits
        bits += [(entry[0], 4) for entry in entries]
        for codec, length, offset, crc in entries:
            raw_map += (
                bytes([codec])
                + length.to_bytes(3, "big")
                + offset.to_bytes(6, "big")
                + struct.pack(">H", crc)
            )
            if codec == SAME:
                bits.append((offset, 32))
            elif codec == PLAIN:
                bits.append((crc, 16))
            else:
                bits += [(length, 24), (crc, 16)]
        text = "".join(f"{value:0{width}b}" for value, width in bits)
        text += "0" * (-len(text) % 8)
        packed = int(text, 2).to_bytes(len(text) // 8, "big")
        map_offset = output.tell()
        output.write(
            struct.pack(">I", len(packed))
            + (124).to_bytes(6, "big")
            + struct.pack(">H", binascii.crc_hqx(raw_map, 0xFFFF))
            + bytes([24, 32, 0, 0])
            + packed
        )
        output.seek(0)
        output.write(
            b"MComprHD"
            + struct.pack(">II", 124, 5)
            + b"cdlzcdzlcdfl\0\0\0\0"
            + struct.pack(">QQQ", len(entries) * HUNK_BYTES, map_offset, metadata)
            + struct.pack(">II", HUNK_BYTES, SECTOR_BYTES + SUBCODE_BYTES)
            + bytes(40)
            + parent
        )
