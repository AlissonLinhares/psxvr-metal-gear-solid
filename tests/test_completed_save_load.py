"""Load a real completed-mission save through the original menus using SDL input."""

import argparse
import hashlib
import json
import os
import re
import secrets
import shutil
import socket
import struct
import subprocess
import time
import zlib
from contextlib import contextmanager
from pathlib import Path


def inspect_save(path: Path, ending: str) -> dict:
    data = path.read_bytes()
    if len(data) != 8192 or data[:4] != b"SC\x11\x01":
        raise ValueError("Expected an original one-block game save")
    size, checksum = struct.unpack_from("<II", data, 256)
    payload = data[264 : 256 + size]
    if size != 0xA40 or zlib.crc32(payload) != checksum:
        raise ValueError("Save size or CRC is invalid")
    if struct.unpack_from("<II", payload) != (0x60, 0x800):
        raise ValueError("Expected the recovered Integral save version")
    words = struct.unpack_from("<96h", payload, 56)
    story = struct.unpack_from("<h", payload, 248 + 10)[0]
    stage = payload[24:40].split(b"\0", 1)[0].decode("ascii")
    expected = (1, 1, -1) if ending == "meryl" else (2, -1, 1)
    if (words[3], words[48], words[47]) != expected:
        raise ValueError("Save does not contain the requested ending's earned item")
    if (words[0], words[1], words[6], story, stage) != (1, 1, 0, 0, "rank"):
        raise ValueError("Expected a fresh Normal completed-game save from ranking")
    return {
        "source": str(path),
        "sha256": hashlib.sha256(data).hexdigest(),
        "ending": ending,
        "completions": words[0],
        "difficulty": words[1],
        "clear": words[3],
        "bandana": words[48],
        "stealth": words[47],
        "stage": stage,
        "story": story,
        "crc_valid": True,
    }


def build_command(args: argparse.Namespace, output: Path, identity: str) -> list[str]:
    command = [
        str(args.exe),
        "--disc",
        str(args.disc),
        "--probe",
        "completed-load",
        "--frames",
        "4000",
        "--capture",
        str(output / "loaded.bmp"),
        "--record-input",
        str(output / "load.mgsinput"),
        "--input-identity",
        identity,
    ]
    if args.debugger:
        script = output / "fast-render.cdb"
        script.write_text(
            "bu /1 mgs_integral_native!mgs_main "
            '"ed mgs_integral_native!vsync_mode 3; gc"\n'
            'sxe -c "r;kv;q" av\nsxe -c "r;kv;q" dz\ng\nq\n',
            encoding="ascii",
        )
        command = [str(args.debugger), "-o", "-G", "-cf", str(script), *command]
    return command


@contextmanager
def godot_session(args: argparse.Namespace, output: Path):
    """The renderer the Godot build needs; without --godot the executable draws by itself."""
    if args.godot is None:
        yield None
        return
    with socket.socket() as probe:
        probe.bind(("127.0.0.1", 0))
        port = probe.getsockname()[1]
    ready = output / "ready"
    # Its own profile folders: the renderer never sees the player's saves or settings.
    environment = {k: v for k, v in os.environ.items() if not k.startswith("MGS_")}
    for key in ("APPDATA", "LOCALAPPDATA"):
        environment[key] = str(output / "profile" / key.lower())
        Path(environment[key]).mkdir(parents=True)
    environment |= {
        "MGS_GODOT_PORT": str(port),
        "MGS_GODOT_SESSION_TOKEN": secrets.token_hex(16),
        "MGS_GODOT_READY_FILE": str(ready),
        "MGS_GODOT_SCENE_VIEW": "1" if args.assets else "0",
        "MGS_GODOT_ASSETS": str(args.assets or ""),
        "MGS_PRESENTATION_MINOR": "35",
    }
    project = Path(__file__).resolve().parents[1] / "renderers/godot/project"
    hidden = subprocess.STARTUPINFO(
        dwFlags=subprocess.STARTF_USESHOWWINDOW, wShowWindow=subprocess.SW_HIDE
    )
    with (output / "godot.log").open("w", encoding="utf-8") as log:
        renderer = subprocess.Popen(
            [
                str(args.godot),
                "--path",
                str(project),
                "--script",
                "res://tests/completed_load_player.gd",
            ],
            env=environment,
            stdout=log,
            stderr=subprocess.STDOUT,
            startupinfo=hidden,
        )
        try:
            deadline = time.monotonic() + 60
            while not ready.exists():
                if renderer.poll() is not None or time.monotonic() > deadline:
                    raise AssertionError("Godot renderer did not start; see godot.log")
                time.sleep(0.1)
            yield environment
            if renderer.wait(timeout=10) != 0:
                raise AssertionError("Godot renderer did not exit normally")
        finally:
            if renderer.poll() is None:
                subprocess.run(
                    ["taskkill", "/T", "/F", "/PID", str(renderer.pid)],
                    capture_output=True,
                )
    text = (output / "godot.log").read_text(encoding="utf-8", errors="replace")
    errors = re.findall(r"^(?:SCRIPT ERROR:|ERROR:|WARNING:.*leaked).*", text, re.M)
    if errors:
        raise AssertionError(f"Godot renderer reported errors: {errors[:3]}")


def verify_transcript(transcript: str, info: dict) -> None:
    stages = [
        line.split("stage=", 1)[1]
        for line in transcript.splitlines()
        if line.startswith("[native] stage=")
    ]
    if stages != ["init", "title", "abst", "d00a", "s00a"]:
        raise AssertionError(f"Unexpected original stage sequence: {stages}")
    expected = (
        "[completed-load] PASS loaded=1 valid=1 stages=4/4 movement=1 "
        f"preserved=1 completions=1 clear={info['clear']} "
        f"bandana={info['bandana']} stealth={info['stealth']}."
    )
    if expected not in transcript:
        raise AssertionError(
            "Completed-save acceptance, inventory or movement was not verified"
        )


def run(args: argparse.Namespace) -> None:
    info = inspect_save(args.save, args.ending)
    output = args.output.resolve()
    output.mkdir(parents=True, exist_ok=False)
    runtime = output / "runtime"
    (runtime / "bu00").mkdir(parents=True)
    (runtime / "bu10").mkdir()
    copied = runtime / "bu00" / args.save.name
    shutil.copyfile(args.save, copied)
    identity = hashlib.sha256(json.dumps(info, sort_keys=True).encode()).hexdigest()
    info["input_identity"] = identity
    info["executable"] = str(args.exe)
    info["executable_sha256"] = hashlib.sha256(args.exe.read_bytes()).hexdigest()
    command = build_command(args, output, identity)
    (output / "manifest.json").write_text(
        json.dumps(info, indent=2) + "\n", encoding="utf-8"
    )
    try:
        with (
            godot_session(args, output) as environment,
            (output / "load.log").open("w", encoding="utf-8") as log,
        ):
            subprocess.run(
                command,
                cwd=runtime,
                env=environment,
                stdout=log,
                stderr=subprocess.STDOUT,
                check=True,
                timeout=150,
            )
        transcript = (output / "load.log").read_text(encoding="utf-8")
        verify_transcript(transcript, info)
    finally:
        for candidate in (args.save, copied):
            if hashlib.sha256(candidate.read_bytes()).hexdigest() != info["sha256"]:
                raise AssertionError(
                    f"Load-only scenario changed save bytes: {candidate}"
                )
    print(
        f"{args.ending}: original completed save loaded; earned item, new round and movement PASS"
    )


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--exe", type=Path, required=True)
    parser.add_argument("--disc", type=Path, required=True)
    parser.add_argument("--save", type=Path, required=True)
    parser.add_argument("--ending", choices=("meryl", "otacon"), required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument(
        "--debugger",
        type=Path,
        help="Optional x86 CDB: uncap rendering; no game-state writes",
    )
    parser.add_argument(
        "--godot", type=Path, help="Godot executable; needed by the Godot build"
    )
    parser.add_argument(
        "--assets", type=Path, help="Prepared Godot content: also draw the 3D scene"
    )
    args = parser.parse_args()
    for key in ("exe", "disc", "save", "debugger", "godot", "assets"):
        value = getattr(args, key)
        if value is not None:
            setattr(args, key, value.resolve(strict=True))
    run(args)


if __name__ == "__main__":
    main()
