"""Bundle the first-run disc converter (prepare_player_content.py) with its interpreter."""

import argparse
import shutil
from pathlib import Path

from build_language_importer import build

PROJECT = Path(__file__).resolve().parents[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--build-directory", type=Path, required=True)
    directory = parser.parse_args().build_directory.resolve()
    bundle = build(directory, "content-converter", "prepare_player_content.py")
    # prepare_godot_assets.py reads it from the folder above its own.
    (bundle / "config").mkdir()
    shutil.copyfile(PROJECT / "config/stages.json", bundle / "config/stages.json")


if __name__ == "__main__":
    main()
