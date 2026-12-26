"""Copy the Godot project and its tools to an empty folder for isolated editor tests."""

import shutil
import sys
from pathlib import Path

PROJECT = Path(__file__).resolve().parents[1]
GODOT = Path("renderers/godot/project")
CODE = {".gd", ".uid", ".tscn", ".tres", ".gdshader", ".gdshaderinc"}
SCRIPTS = (
    "sdk.ps1",
    "sdk-paths.ps1",
    "prepare-python.ps1",
    "sdk-bootstrap.ps1",
    "download-tool.ps1",
    "run.ps1",
    "run-godot.ps1",
    "run-godot-editor.ps1",
    "prepare-godot.ps1",
    "prepare-godot-content.ps1",
    "input-session.ps1",
    "resume-input.ps1",
    "prepare-input-resume.py",
    "import_content.py",
    "prepare_godot_assets.py",
    "prepare_loading_animation.py",
    "list_assets.py",
    "language_script.py",
    "import_godot_mod.py",
    "validate_godot_mod.py",
    "fork_godot_mod.py",
)


class Staging:
    def __init__(self, output):
        self.root = output
        output.mkdir(parents=True, exist_ok=False)

    def copy(self, source, relative):
        relative = Path(relative)
        if relative.is_absolute() or ".." in relative.parts or source.is_symlink():
            raise ValueError(f"Unsafe staging input: {source} -> {relative}")
        destination = self.root / relative
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, destination)

    def tree(self, source, destination, suffixes=None):
        if not source.is_dir():
            raise FileNotFoundError(source)
        for path in sorted(source.rglob("*")):
            relative = path.relative_to(source)
            if any(
                part.startswith(".") or part == "__pycache__" for part in relative.parts
            ):
                continue
            if path.is_file() and (suffixes is None or path.suffix in suffixes):
                self.copy(path, Path(destination) / relative)


def copy_project(staging):
    for path in sorted((PROJECT / GODOT).iterdir()):
        source = path.with_suffix("") if path.suffix == ".uid" else path
        if path.is_file() and source.suffix in {".gd", ".gdshader", ".gdshaderinc"}:
            staging.copy(path, GODOT / path.name)
    staging.copy(PROJECT / GODOT / "main.tscn", GODOT / "main.tscn")
    staging.copy(
        PROJECT / GODOT / "map_environment.tres", GODOT / "map_environment.tres"
    )
    staging.copy(PROJECT / GODOT / "project.godot", GODOT / "project.godot")
    staging.copy(
        PROJECT / GODOT / "re-integral-logo.png", GODOT / "re-integral-logo.png"
    )
    for name in (
        "loading-snake.png",
        "interface-font.png",
        "interface-font.json",
        "texgyreheros-regular.otf",
    ):
        staging.copy(PROJECT / GODOT / name, GODOT / name)
    copy_authoring(staging)
    staging.tree(PROJECT / GODOT / "addons/mgs_water", GODOT / "addons/mgs_water", CODE)
    staging.tree(PROJECT / GODOT / "addons/mgs_snow", GODOT / "addons/mgs_snow", CODE)
    for shader in (
        "psx.vert.glsl",
        "psx.frag.glsl",
        "legacy-debug-font.bin",
        "SDL_render_debug_font.h",
    ):
        relative = GODOT / ".generated" / shader
        staging.copy(PROJECT / relative, relative)
    for script in SCRIPTS:
        staging.copy(PROJECT / "tools" / script, Path("tools") / script)
    staging.tree(PROJECT / "tools/godot_assets", "tools/godot_assets", {".py"})
    staging.copy(PROJECT / "config/stages.json", "config/stages.json")
    staging.copy(PROJECT / "sources.lock.json", "sources.lock.json")


def copy_authoring(staging):
    staging.tree(
        PROJECT / GODOT / "addons/mgs_editor",
        GODOT / "addons/mgs_editor",
        CODE | {".cfg", ".json"},
    )
    for example in (
        "lighting",
        "native_elevator",
        "presentation_camera",
        "named_resources",
        "layered_maps",
        "water_frost",
        "snow",
    ):
        staging.tree(
            PROJECT / GODOT / "examples" / example,
            GODOT / "examples" / example,
            CODE | {".json", ".md"},
        )
    staging.copy(
        PROJECT / GODOT / "examples/make_map_demo.gd",
        GODOT / "examples/make_map_demo.gd",
    )
    staging.tree(
        PROJECT / "renderers/godot/sdk",
        "renderers/godot/sdk",
        {".cpp", ".h", ".json", ".txt", ".tscn", ".gdextension"},
    )


if __name__ == "__main__":
    copy_project(Staging(Path(sys.argv[1])))
