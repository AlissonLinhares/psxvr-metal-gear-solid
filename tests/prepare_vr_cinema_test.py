"""Extract the first-person / cinema-screen decision from camera.c for an isolated test."""

import argparse
from pathlib import Path

from prepare_mantis_test import definition

ROOT = Path(__file__).resolve().parent.parent


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    source = (ROOT / "vendor/mgs/source/game/camera.c").read_text(encoding="utf-8")
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(definition(source, "HidingPlaceCamera") + "\n" + definition(source, "FollowingCutInCamera") + "\n" + definition(source, "FirstPersonGameplayActive") + "\n" + definition(source, "FirstPersonNoteCinema") + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
