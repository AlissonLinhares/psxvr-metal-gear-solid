"""Build psxvr_mgs.exe, the launcher and everything it runs, as one portable file.

A ZIP with the runtime files is appended to the compiled launcher, followed by a footer that
launcher/PortableRuntime.cs reads. The player's discs, and anything made from them, never go in:
every file is checked against the known hashes of the original game data.
"""

import argparse
import hashlib
import json
import os
import struct
import zipfile
from pathlib import Path

from sdk_package_audit import known_original_hashes

PROJECT = Path(__file__).resolve().parents[1]
MAGIC = b"PSXVRPK1"
ENGINE = "Godot_v4.8-beta2_win64"
GODOT = PROJECT / ".tools/godot-4.8-beta2"
GODOT_PROJECT = PROJECT / "renderers/godot/project"
GENERATED = (
    "psx.vert.glsl",
    "psx.frag.glsl",
    "legacy-debug-font.bin",
    "SDL_render_debug_font.h",
)
PSYZ = PROJECT / "vendor/psyz"
NOTICES = {
    "psyz-scopes.txt": PSYZ / "LICENSE",
    "psyz-decomp-MIT.txt": PSYZ / "decomp/LICENSE",
    "MPL-2.0.txt": PSYZ / "psyz/src/psyz/LICENSE",
    "psxe-MIT.txt": PSYZ / "psyz/LICENSE-psxe.txt",
    "SDL-zlib.txt": PSYZ / "external/SDL/LICENSE.txt",
    "HIDAPI-BSD.txt": PSYZ / "external/SDL/src/hidapi/LICENSE-bsd.txt",
    "yuv2rgb-BSD.txt": PSYZ / "external/SDL/src/video/yuv2rgb/LICENSE",
    "Apache-2.0.txt": PROJECT / "licenses/Apache-2.0.txt",
    "libchdr.txt": PROJECT / "licenses/libchdr.txt",
    "THIRD_PARTY.md": PROJECT / "docs/THIRD_PARTY.md",
    "PROJECT-LICENSE.txt": PROJECT / "LICENSE",
}
FORBIDDEN_SUFFIXES = {".cue", ".chd", ".img", ".iso", ".mdf", ".pdb", ".ilk", ".bak", ".dir"}
FORBIDDEN_FOLDERS = {".local", ".godot", "mods", "tests", "__pycache__"}
BUILD_FOLDERS = tuple(dict.fromkeys((str(Path.home()), str(PROJECT))))
DISC_STARTS = (b"\0" + b"\xff" * 10 + b"\0", b"MComprHD")
READABLE = """psxvr_mgs {version}

An unofficial VR mod launcher. It contains no game data: it needs your own two discs.
Built on RE:INTEGRAL (https://github.com/Drommedhar/mgs-reintegral) and Godot Engine.
The licences of every component are in this folder; THIRD_PARTY.md explains their scopes.
Modified MPL-covered source is in ../source under MPL 2.0; see MPL-2.0.txt.
"""


def content_revision():
    """Changes with the converter, so an update converts the discs again when it has to."""
    tools = PROJECT / "tools"
    names = ("prepare_godot_assets.py", "import_content.py", "list_assets.py", "language_script.py")
    sources = [tools / name for name in names] + sorted((tools / "godot_assets").glob("*.py"))
    digest = hashlib.sha256()
    for path in [*sources, PROJECT / "config/stages.json"]:
        digest.update(path.name.encode() + b"\0" + path.read_bytes().replace(b"\r\n", b"\n"))
    return digest.hexdigest()[:12]


def tree(source, destination, suffixes=None):
    found = {}
    for path in sorted(source.rglob("*")):
        relative = path.relative_to(source)
        if path.is_file() and "__pycache__" not in relative.parts:
            if suffixes is None or path.suffix in suffixes:
                found[f"{destination}/{relative.as_posix()}"] = path
    if not found:
        raise FileNotFoundError(source)
    return found


def godot_project():
    """What GodotProject.RuntimeFiles copies, without editor backups."""
    files = {
        f"godot-project/{path.name}": path
        for path in sorted(GODOT_PROJECT.iterdir())
        if path.is_file() and path.suffix != ".bak"
    }
    models = tree(GODOT_PROJECT / "vr_models", "godot-project/vr_models")
    files.update((name, path) for name, path in models.items() if path.suffix != ".import")
    for name in GENERATED:
        files[f"godot-project/.generated/{name}"] = GODOT_PROJECT / ".generated" / name
    return files


def notices(version):
    files = {f"licenses/{name}": path for name, path in NOTICES.items()}
    files.update(tree(PROJECT / ".tools/sdk-prerequisites/godot-notices", "licenses/godot"))
    files.update(tree(PROJECT / "licenses/fonts", "licenses/fonts"))
    files.update(tree(PROJECT / "licenses/loading-animation", "licenses/loading-animation"))
    for name in ("vr_guns_LICENSE.md", "vr_hands_LICENSE.md", "vr_body_LICENSE.md"):
        files[f"licenses/{name}"] = GODOT_PROJECT / name
    for part in ("platform", "psyz"):
        files.update(tree(PSYZ / "psyz/src" / part, f"source/psyz/{part}"))
    native = PROJECT / "renderers/godot/native"
    files.update(tree(native, "source/godot-native", {".c", ".h", ".txt"}))
    stb = (PSYZ / "psyz/src/dbgserver/stb_image_write.h").read_text(encoding="utf-8")
    files["licenses/stb_image_write.txt"] = stb[stb.index("This software is available under 2") :]
    files["licenses/Vulkan-copyright.txt"] = (
        "Vulkan headers: Copyright 2015-2024 The Khronos Group Inc. Licensed under Apache-2.0.\n"
    )
    files["licenses/README.txt"] = READABLE.format(version=version)
    return files


def renderer(version):
    return json.dumps(
        {
            "schema": 1,
            "launchApi": 1,
            "id": "godot",
            "name": "Godot",
            "version": version,
            "backend": "godot",
            "nativeArchitecture": "x86",
            "rendererArchitecture": "x64",
            "executable": "mgs-integral-native.exe",
            "nativeGraphicsOptions": False,
            "godotExecutable": f"godot/{ENGINE}_console.exe",
            "godotProject": "godot-project",
            # Made from the player's discs, beside the runtime folders so that updates keep it.
            "godotAssets": f"../../content/{content_revision()}/godot-content",
        },
        indent=2,
    )


def collect(build, version):
    manifest = json.loads((build / "renderer.json").read_text(encoding="utf-8"))
    if manifest["backend"] != "godot":
        raise ValueError("The portable launcher needs the Godot build")
    files = {
        name: build / name
        for name in ("mgs-integral-native.exe", "mgs-vr-encoder.exe", "mgs-chd-reader.exe")
    }
    for suffix in (".exe", "_console.exe"):
        files[f"godot/{ENGINE}{suffix}"] = GODOT / f"{ENGINE}{suffix}"
    files.update(tree(build / "content-converter", "content-converter"))
    files.update(godot_project())
    files.update(notices(version))
    files["renderer.json"] = renderer(version)
    return files


def local_paths(folders):
    """The folders as programs may hold them: either slash, escaped, in UTF-8 or UTF-16."""
    texts = set()
    for folder in folders:
        plain = folder.replace("\\", "/").rstrip("/").lower()
        texts |= {plain.replace("/", slash) for slash in ("/", "\\", "\\\\")}
    return sorted(text.encode(encoding) for text in texts for encoding in ("utf-8", "utf-16-le"))


LOCAL_PATHS = local_paths(BUILD_FOLDERS)


def check(name, data, originals, local=LOCAL_PATHS):
    """Refuse discs, data made from them, debug symbols, caches and paths of this PC."""
    parts = Path(name).parts
    if Path(name).suffix.lower() in FORBIDDEN_SUFFIXES or FORBIDDEN_FOLDERS & set(parts[:-1]):
        raise ValueError(f"This file must not be packed: {name}")
    if data.startswith(DISC_STARTS):
        raise ValueError(f"A disc image must not be packed: {name}")
    if hashlib.sha256(data).hexdigest() in originals:
        raise ValueError(f"Original game data must not be packed: {name}")
    lowered = data.lower()
    if any(path in lowered for path in local):
        raise ValueError(f"This file names a folder of the PC it was built on: {name}")


def write_payload(files, output, originals):
    """Write the ZIP. The same files always make the same ZIP, so the launcher unpacks it once."""
    sizes = {}
    with zipfile.ZipFile(output, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as archive:

        def add(name, data):
            entry = zipfile.ZipInfo(name, (2026, 1, 1, 0, 0, 0))
            entry.compress_type = zipfile.ZIP_DEFLATED
            entry.external_attr = 0o644 << 16
            archive.writestr(entry, data)

        for name in sorted(files):
            source = files[name]
            data = source.encode() if isinstance(source, str) else source.read_bytes()
            check(name, data, originals)
            add(name, data)
            sizes[name] = len(data)
        listing = "".join(f"{size} {name}\n" for name, size in sizes.items())
        add("payload.list", listing.encode())
    return sizes


def append_payload(launcher, payload, output):
    """Launcher + ZIP + footer, replacing the output in one step."""
    data = launcher.read_bytes()
    if MAGIC == data[-56:-48]:
        raise ValueError(f"This launcher already has a payload: {launcher}")
    packed = payload.read_bytes()
    footer = MAGIC + struct.pack("<qq", len(data), len(packed)) + hashlib.sha256(packed).digest()
    unfinished = output.with_name(output.name + ".tmp")
    unfinished.write_bytes(data + packed + footer)
    os.replace(unfinished, output)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--build-directory", type=Path, required=True)
    parser.add_argument("--version", required=True)
    parser.add_argument("--output", type=Path, required=True)
    options = parser.parse_args()
    build, output = options.build_directory.resolve(), options.output.resolve()
    local = PROJECT / ".local"
    prepared = (local / "godot-content/catalog.json").is_file()
    originals = known_original_hashes(local if prepared else None)
    work = build / "portable"
    work.mkdir(exist_ok=True)
    payload = work / "payload.zip"
    sizes = write_payload(collect(build, options.version), payload, originals)
    append_payload(build / "psxvr_mgs.exe", payload, output)
    payload.unlink()
    (work / "contents.json").write_text(json.dumps(sizes, indent=2) + "\n", encoding="utf-8")
    megabytes = output.stat().st_size / 1024**2
    print(f"{output}: {megabytes:.1f} MB, {len(sizes)} files, {sum(sizes.values()) / 1024**2:.1f} MB unpacked")
    print(f"Checked against {len(originals)} hashes of original game data: none packed.")


if __name__ == "__main__":
    main()
