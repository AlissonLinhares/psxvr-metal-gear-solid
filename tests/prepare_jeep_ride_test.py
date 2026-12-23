"""Extract the live escape jeep gunner (tunnel, s19b) for the VR seat regression."""

import argparse
from pathlib import Path

from prepare_mantis_test import definition

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "vendor/mgs/source"


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    gunner = (SOURCE / "overlays/s19b/takabe/jeep_sne/jeep_sne.c").read_text(encoding="utf-8")
    position = (SOURCE / "libdg/pos.c").read_text(encoding="utf-8")
    start = gunner.index("typedef struct _Work")
    end = gunner.index("} Work;", start) + len("} Work;")
    parts = [gunner[start:end], "void s19b_jlamp2_800D5484(Work *, int);\nvoid s19b_jlamp2_800D55E8(Work *, int);"]
    parts += [definition(position, name) for name in ("DG_SetPos2", "DG_RotVector")]
    parts += [
        definition(gunner, name)
        for name in (
            "EscapeVrM60",
            "s19b_jlamp2_800D50F4",
            "s19b_jlamp2_800D519C",
            "EscapeSnakeAxis",
            "EscapeSnakeInput",
            "s19b_jlamp2_800D596C",
        )
    ]
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text("\n\n".join(parts) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
