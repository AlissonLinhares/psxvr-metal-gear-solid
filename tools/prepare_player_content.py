"""Convert a player's own two Integral discs into the content cache psxvr_mgs needs.

The launcher runs this the first time, with the images chosen in its window. It reads only
STAGE.DIR and DEMO.DAT, straight from the images, and never changes them. The finished folder
appears in one step, so an interrupted run leaves nothing that looks complete.
"""

import argparse
import contextlib
import hashlib
import json
import os
import shutil
import subprocess
import sys
import threading
import time
import uuid
from pathlib import Path

import prepare_godot_assets
from import_content import (
    EDITIONS,
    SECTOR_BYTES,
    SYNC,
    Disc,
    catalogue,
    cue_image,
    extract_file,
    file_hash,
    identify,
    write_json,
)

SUBCHANNEL_STRIDE = SECTOR_BYTES + 96
NEEDED = ("MGS/STAGE.DIR", "MGS/DEMO.DAT")
FOLDERS = {1: "godot-content", 2: "godot-content-disc2"}
# renderers/godot/project/prepared_stamp.gd reads and writes the same note.
STAMP_CHECK = 1
REQUIRED_BYTES = 1536 * 1024 * 1024
ABANDONED_SECONDS = 3600


class StridedDisc(Disc):
    """A raw image whose sectors may each be followed by 96 bytes of subchannel data."""

    def __init__(self, handle, size, stride):
        super().__init__(handle, size // stride * SECTOR_BYTES)
        self.stride = stride

    def raw_sector(self, lba):
        self.extent(lba, 1)
        self.handle.seek(lba * self.stride)
        raw = self.handle.read(SECTOR_BYTES)
        if len(raw) != SECTOR_BYTES or raw[:12] != SYNC or raw[15] != 2:
            raise ValueError(f"Invalid MODE2 sector at LBA {lba}")
        return raw


def sector_stride(path):
    with path.open("rb") as handle:
        for stride in (SECTOR_BYTES, SUBCHANNEL_STRIDE):
            handle.seek(stride)
            if handle.read(len(SYNC)) == SYNC:
                if path.stat().st_size % stride:
                    break
                return stride
    raise ValueError(f"Not a complete raw disc image (2352 bytes per sector): {path}")


def raw_image(path, chd_reader, work):
    """The raw image behind a CUE, CHD or raw file."""
    if path.suffix.lower() == ".cue":
        return cue_image(path)
    with path.open("rb") as handle:
        if handle.read(8) != b"MComprHD":
            return path
    if chd_reader is None:
        raise ValueError("This build cannot convert CHD images. Use CUE/BIN.")
    output = work / "disc.bin"
    subprocess.run([str(chd_reader), str(path), str(output)], check=True)
    return output


def report(percent, message):
    print(f"MGS_CONTENT_PROGRESS {percent} {message}", flush=True)


def convert(path, number, output, chd_reader):
    work = output / f"disc{number}"
    content = work / "content"
    content.mkdir(parents=True)
    report(0, "Reading the disc")
    image = raw_image(path, chd_reader, work)
    with image.open("rb") as handle:
        disc = StridedDisc(handle, image.stat().st_size, sector_stride(image))
        files = catalogue(disc)
        serial = identify(disc, files)
        if EDITIONS[serial][0] != f"disc{number}":
            raise ValueError(f"The image chosen as Disc {number} is {serial}: {path}")
        entries = {entry.path: entry for entry in files}
        receipts = [extract_file(disc, entries[name], content) for name in NEEDED]
    write_json(
        content / "manifest.json",
        {
            "serial": serial,
            "image": {"sha256": file_hash(image)},
            "files": receipts,
        },
    )
    if image.parent == work:
        image.unlink()

    def progress(index, total, stage):
        report(5 + index * 80 // total, f"Converting level {index + 1} of {total}")
        if index + 1 == total:
            report(86, "Checking the converted files")

    with contextlib.redirect_stdout(sys.stderr):
        prepare_godot_assets.prepare(
            content,
            output / FOLDERS[number],
            allowed_root=output,
            progress=lambda *step: progress_to(sys.__stdout__, progress, *step),
        )
    write_stamp(output / FOLDERS[number])
    shutil.rmtree(work)
    report(100, "Done")


def write_stamp(folder):
    """Tell the game that these files need no check at its first start.

    The catalog holds the hashes of the files as they were read back from the disk
    (godot_assets/provenance.py), so hashing them all again would compare them with themselves.
    """
    catalog = hashlib.sha256((folder / "catalog.json").read_bytes()).hexdigest()
    note = {"catalog": catalog, "check": STAMP_CHECK}
    folder.with_name(folder.name + ".verified.json").write_text(json.dumps(note), encoding="utf-8")


def progress_to(stream, progress, *step):
    with contextlib.redirect_stdout(stream):
        progress(*step)


def worker_command(options, number, staging):
    own = [sys.executable] if getattr(sys, "frozen", False) else [sys.executable, __file__]
    command = own + ["--worker", str(number), "--output", str(staging)]
    command += ["--disc-one", str(options.disc_one), "--disc-two", str(options.disc_two)]
    if options.chd_reader is not None:
        command += ["--chd-reader", str(options.chd_reader)]
    return command


def prepare_both(options):
    """Both discs at once, in two processes, then one rename."""
    output = options.output.resolve()
    if all((output / name / "catalog.json").is_file() for name in FOLDERS.values()):
        print(f"Already prepared: {output}")
        return
    output.parent.mkdir(parents=True, exist_ok=True)
    if shutil.disk_usage(output.parent).free < REQUIRED_BYTES:
        raise OSError(
            f"Converting the discs needs {REQUIRED_BYTES // 1024 ** 2} MB free on {output.anchor}"
        )
    remove_abandoned(output.parent)
    staging = output.with_name(f".prepare-{uuid.uuid4().hex}")
    staging.mkdir()
    workers = []
    if options.stop_with_input:
        threading.Thread(target=stop_with_input, args=(workers,), daemon=True).start()
    try:
        workers += [
            subprocess.Popen(
                worker_command(options, number, staging),
                stdin=subprocess.PIPE,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                text=True,
                encoding="utf-8",
                errors="replace",
                env={**os.environ, "PYTHONUTF8": "1"},
            )
            for number in FOLDERS
        ]
        follow(workers)
        if output.exists():
            output.rename(output.with_name(f"{output.name}.incomplete-{uuid.uuid4().hex}"))
        staging.rename(output)
    finally:
        for process in workers:
            if process.poll() is None:
                process.kill()
            process.wait()
        shutil.rmtree(staging, ignore_errors=True)
    print(f"Prepared: {output}")


def remove_abandoned(parent):
    """Remove what a run that lost its power or was killed left behind."""
    for folder in parent.glob(".prepare-*"):
        if time.time() - folder.stat().st_mtime > ABANDONED_SECONDS:
            shutil.rmtree(folder, ignore_errors=True)


def stop_with_input(workers):
    """Stop when the launcher closes our input, which also happens if it ends."""
    # Not sys.stdin: Python aborts at exit while a thread is waiting inside it.
    while os.read(0, 4096):
        pass
    while True:
        for process in workers:
            if process.poll() is None:
                process.kill()
        time.sleep(0.1)


def follow(workers):
    lock = threading.Lock()
    percents = [0] * len(workers)
    errors = [[] for _ in workers]

    def read_progress(index, stream):
        for line in stream:
            prefix, _, rest = line.strip().partition(" ")
            if prefix != "MGS_CONTENT_PROGRESS":
                continue
            percent, _, message = rest.partition(" ")
            with lock:
                percents[index] = int(percent)
                report(sum(percents) // len(percents), f"Disc {index + 1}: {message}")

    def read_errors(index, stream):
        for line in stream:
            errors[index].append(line.rstrip())
            print(f"[disc {index + 1}] {line.rstrip()}", file=sys.stderr, flush=True)

    threads = []
    for index, process in enumerate(workers):
        threads.append(threading.Thread(target=read_progress, args=(index, process.stdout)))
        threads.append(threading.Thread(target=read_errors, args=(index, process.stderr)))
    for thread in threads:
        thread.start()
    for index, process in enumerate(workers):
        if process.wait() != 0:
            for other in workers:
                if other.poll() is None:
                    other.kill()
            threads[index * 2 + 1].join()
            reason = errors[index][-1] if errors[index] else f"exit code {process.returncode}"
            raise ValueError(f"Disc {index + 1}: {reason}")
    for thread in threads:
        thread.join()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--disc-one", type=Path, required=True)
    parser.add_argument("--disc-two", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--chd-reader", type=Path)
    parser.add_argument(
        "--stop-with-input", action="store_true", help="stop when standard input closes"
    )
    parser.add_argument("--worker", type=int, choices=sorted(FOLDERS), help=argparse.SUPPRESS)
    options = parser.parse_args()
    for stream in (sys.stdout, sys.stderr):
        stream.reconfigure(encoding="utf-8", errors="replace")
    try:
        if options.worker:
            path = options.disc_one if options.worker == 1 else options.disc_two
            convert(path, options.worker, options.output, options.chd_reader)
        else:
            prepare_both(options)
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        print(error, file=sys.stderr, flush=True)
        sys.exit(1)


if __name__ == "__main__":
    main()
