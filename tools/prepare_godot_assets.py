"""Convert verified local Integral disc resources into an ignored Godot asset cache."""

import argparse
import hashlib
import json
import struct
from pathlib import Path

from godot_assets.actor_declarations import actor_declarations
from godot_assets.cinematic_scenes import prepare_clips
from godot_assets.formats import kmd, pcx, png
from godot_assets.gltf import convert_model, part_owners
from godot_assets.maps import map_lights, map_models
from godot_assets.provenance import stamp_assets
from godot_assets.ui_assets import prepare_ui
from list_assets import list_assets, read_at, stage_table

PROJECT = Path(__file__).resolve().parents[1]
DISC_SERIALS = {"SLPM_862.47": 1, "SLPM_862.48": 2}


def stable_id(stage, identity, disc=1):
    return f"mgs/integral-j/disc{disc}/stage/{stage}/{identity}"


def campaign_stages(source):
    configured = json.loads((PROJECT / "config/stages.json").read_text())["stages"]
    with source.open("rb") as handle:
        available = stage_table(handle, source.stat().st_size)
    requested = set(configured) | {"init", "init_ve", "init_tux"}
    missing = requested - available.keys()
    if missing:
        raise ValueError(f"Configured stages missing from disc: {sorted(missing)}")
    return sorted(requested)


def stage_payloads(stage_dir, stage):
    resources = {}
    with stage_dir.open("rb") as handle:
        for item in list_assets(stage_dir, stage):
            if item.identity[-1] not in "kpglz":
                continue
            payload = read_at(handle, item.offset, item.size, stage_dir.stat().st_size)
            if item.identity in resources and payload != resources[item.identity]:
                raise ValueError(f"Conflicting resource {stage}/{item.identity}")
            resources[item.identity] = payload
    return resources


def packed_models(archive: bytes) -> list[tuple[str, int, bytes]]:
    """Split a .z (DG_ZMD_DEF) archive into standalone KMD images.

    Packed definitions share one data region that the native loader relocates
    against the first pack entry plus vert_offset (DG_LoadInitKmdar); each
    returned image holds one definition followed by that region, rebased the
    way DG_LoadInitKmd expects. The offset is the definition's position in
    the archive, as the native model source declaration reports it.
    """
    if len(archive) < 16:
        raise ValueError("Truncated ZMD archive")
    _, count, region, body = struct.unpack_from("<4I", archive, 0)
    region += 16
    if not 0 < count <= 256 or region + body != len(archive):
        raise ValueError("Invalid ZMD archive header")
    data = archive[region:]
    models, cursor = [], 16
    for _ in range(count):
        if cursor + 36 > region:
            raise ValueError("ZMD pack entry overlaps its data region")
        model, _, extended = struct.unpack_from("<I2i", archive, cursor)
        if not 0 < extended <= 256:
            raise ValueError("Invalid ZMD part count")
        size = 32 + extended * 88
        definition = bytearray(archive[cursor + 4 : cursor + 4 + size])
        if len(definition) != size or cursor + 4 + size > region:
            raise ValueError("Truncated ZMD definition")
        for part in range(extended):
            base = 32 + part * 88
            for field in (14, 15, 17, 18, 19, 20):
                at = base + field * 4
                value = struct.unpack_from("<i", definition, at)[0]
                if field == 14 or value:
                    struct.pack_into("<i", definition, at, value + size)
        models.append((f"{model & 0xFFFF:04x}.k", cursor + 4, bytes(definition) + data))
        cursor += 4 + size
    if cursor != region:
        raise ValueError("ZMD definitions do not end at the data region")
    return models


def convert_stage(stage_dir, stage, output, shared_textures, disc=1):
    resources = stage_payloads(stage_dir, stage)
    destination = output / stage
    (destination / "textures").mkdir(parents=True, exist_ok=True)
    assets, textures = {}, dict(shared_textures)
    for identity, payload in sorted(resources.items()):
        if not identity.endswith(".p"):
            continue
        width, height, rgba, mask, metadata = pcx(payload)
        texture_id = identity[:4]
        (destination / "textures" / f"{texture_id}.png").write_bytes(
            png(width, height, rgba)
        )
        (destination / "textures" / f"{texture_id}.stp.png").write_bytes(
            png(width, height, mask)
        )
        textures[texture_id] = {
            "size": [width, height],
            "uri": f"textures/{texture_id}.png",
            **metadata,
        }
        assets[stable_id(stage, identity, disc)] = {
            "kind": "texture",
            "path": f"{stage}/textures/{texture_id}.png",
            "sha256": hashlib.sha256(payload).hexdigest(),
            **textures[texture_id],
        }
    for identity, payload in sorted(resources.items()):
        if not identity.endswith(".k"):
            continue
        count, parts = kmd(payload)
        details = convert_model(
            stable_id(stage, identity, disc),
            count,
            parts,
            textures,
            destination / f"{identity}.gltf",
        )
        assets[stable_id(stage, identity, disc)] = {
            "kind": "model",
            "path": f"{stage}/{identity}.gltf",
            "sha256": hashlib.sha256(payload).hexdigest(),
            **details,
        }
    assets.update(convert_packed_models(stage, resources, destination, textures, disc, assets))
    print(f"{stage}: {len(assets)} converted assets", flush=True)
    script = resources.get("ea54.g")
    models = map_models(script) if script is not None else []
    for identity in models:
        if stable_id(stage, identity, disc) not in assets:
            raise ValueError(
                f"Map declaration references missing model {stage}/{identity}"
            )
    layout = {
        "models": [stable_id(stage, identity, disc) for identity in models],
        "lights": map_lights(script, resources) if script is not None else [],
        "scope": "startup-map-definitions",
        "script_sha256": hashlib.sha256(script).hexdigest() if script else "",
    }
    return assets, textures, layout


def convert_packed_models(stage, resources, destination, textures, disc, existing):
    assets = {}
    for archive, payload in sorted(resources.items()):
        if not archive.endswith(".z"):
            continue
        source = hashlib.sha256(payload).hexdigest()
        for identity, offset, image in packed_models(payload):
            key = stable_id(stage, identity, disc)
            if key in existing or key in assets:
                raise ValueError(f"Packed model duplicates {stage}/{identity}")
            count, parts = kmd(image)
            details = convert_model(key, count, parts, textures, destination / f"{identity}.gltf")
            assets[key] = {
                "kind": "model",
                "path": f"{stage}/{identity}.gltf",
                "sha256": source,
                "archive": archive,
                "archiveOffset": offset,
                **details,
            }
    return assets


def prepare(
    content,
    output=None,
    stages=None,
    cinematics_only=False,
    ui_only=False,
    declarations_only=False,
    packed_only=False,
    allowed_root=None,
    progress=None,
):
    # allowed_root: a player's own content folder instead of this project's .local directory.
    # progress: called with (stages converted, all stages, stage name).
    if sum((cinematics_only, ui_only, declarations_only, packed_only)) > 1:
        raise ValueError("Choose one incremental preparation mode")
    content = content.resolve(strict=True)
    receipt = json.loads((content / "manifest.json").read_text(encoding="utf-8"))
    if receipt["serial"] not in DISC_SERIALS:
        raise ValueError(
            "Asset preparation requires Integral Japan campaign disc 1 or 2"
        )
    disc = DISC_SERIALS[receipt["serial"]]
    cache_name = "godot-content" if disc == 1 else "godot-content-disc2"
    output = (output or PROJECT / ".local" / cache_name).resolve()
    if not output.is_relative_to((allowed_root or PROJECT / ".local").resolve()):
        raise ValueError(
            "Generated retail content must stay inside the project's ignored .local directory"
        )
    source = content / "MGS/STAGE.DIR"
    expected = next(
        item["sha256"] for item in receipt["files"] if item["path"] == "MGS/STAGE.DIR"
    )
    if hashlib.sha256(source.read_bytes()).hexdigest() != expected:
        raise ValueError("STAGE.DIR differs from its disc import receipt")
    output.mkdir(parents=True, exist_ok=True)
    if cinematics_only or ui_only or declarations_only or packed_only:
        manifest = json.loads((output / "catalog.json").read_text(encoding="utf-8"))
        if manifest.get("disc") != disc or manifest.get("stageDirSha256") != expected:
            raise ValueError(
                "Prepare matching map assets before incremental preparation"
            )
        if packed_only:
            added = {}
            for stage in list(manifest["maps"]) if stages is None else stages:
                resources = stage_payloads(source, stage)
                if not any(name.endswith(".z") for name in resources):
                    continue
                textures = {}
                for scope, base in (("init", "../init/"), (stage, "")):
                    prefix = stable_id(scope, "", disc)
                    for key, asset in manifest["assets"].items():
                        if asset["kind"] == "texture" and key.startswith(prefix):
                            texture_id = key[len(prefix) :][:4]
                            texture = dict(asset)
                            texture["uri"] = f"{base}textures/{texture_id}.png"
                            textures[texture_id] = texture
                existing = {k: v for k, v in manifest["assets"].items() if not v.get("archive")}
                added.update(convert_packed_models(stage, resources, output / stage, textures, disc, existing))
            stamp_assets(output, added)
            manifest["assets"].update(added)
            pending = output / "catalog.json.pending"
            pending.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
            pending.replace(output / "catalog.json")
            print(f"Prepared {len(added)} packed models: {output}")
        elif declarations_only:
            stages = list(manifest["maps"]) if stages is None else stages
            for stage in stages:
                if stage not in manifest["maps"]:
                    raise ValueError(f"Prepare map assets before declarations: {stage}")
                resources = stage_payloads(source, stage)
                for identity, payload in resources.items():
                    asset = manifest["assets"].get(stable_id(stage, identity, disc))
                    if asset is not None and identity.endswith(".k"):
                        count, parts = kmd(payload)
                        asset["partOwners"] = part_owners(count, parts)
                script = resources.get("ea54.g")
                manifest["maps"][stage]["actors"] = (
                    actor_declarations(script, stage, disc, manifest["assets"])
                    if script
                    else []
                )
            pending = output / "catalog.json.pending"
            pending.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
            pending.replace(output / "catalog.json")
            print(f"Prepared actor declarations for {len(stages)} maps: {output}")
        elif ui_only:
            assets = prepare_ui(source, output, disc)
            stamp_assets(output, assets)
            manifest["assets"].update(assets)
            (output / "catalog.json").write_text(
                json.dumps(manifest, indent=2) + "\n", encoding="utf-8"
            )
            print(f"Prepared {len(assets)} original UI assets: {output}")
        else:
            prepare_scene_clips(content, source, output, manifest)
        return
    stages = campaign_stages(source) if stages is None else stages
    assets, common, _ = convert_stage(source, "init", output, {}, disc)
    maps = {}
    for texture in common.values():
        texture["uri"] = "../init/" + texture["uri"]
    for index, stage in enumerate(stages):
        if progress is not None:
            progress(index, len(stages), stage)
        if stage != "init":
            converted, _, layout = convert_stage(source, stage, output, common, disc)
            assets.update(converted)
            maps[stage] = layout
    assets.update(prepare_ui(source, output, disc))
    stamp_assets(output, assets)
    manifest = {
        "schema": 1,
        "edition": "integral-j",
        "disc": disc,
        "sourceImageSha256": receipt["image"]["sha256"],
        "stageDirSha256": expected,
        "coordinates": {"unitsPerMetre": 1000, "axes": ["x", "-y", "-z"]},
        "assets": assets,
        "maps": maps,
    }
    prepare_scene_clips(content, source, output, manifest)


def prepare_scene_clips(content, source, output, manifest):
    scripts = {}
    for stage in manifest["maps"]:
        script = stage_payloads(source, stage).get("ea54.g")
        if script is not None:
            scripts[stage] = script
            manifest["maps"][stage]["actors"] = actor_declarations(
                script, stage, manifest["disc"], manifest["assets"]
            )
    count = prepare_clips(content, output, manifest, scripts)
    (output / "catalog.json").write_text(
        json.dumps(manifest, indent=2) + "\n", encoding="utf-8"
    )
    print(f"Catalog: {output / 'catalog.json'} ({count} cinematic clips)")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--content", type=Path, default=PROJECT / ".local/content/disc1"
    )
    parser.add_argument("--output", type=Path)
    incremental = parser.add_mutually_exclusive_group()
    incremental.add_argument(
        "--declarations-only",
        action="store_true",
        help="Refresh actor declarations without reconverting prepared models",
    )
    incremental.add_argument(
        "--cinematics-only",
        action="store_true",
        help="Add local clip previews to an existing matching map cache",
    )
    incremental.add_argument(
        "--packed-models-only",
        action="store_true",
        help="Add models packed in .z archives to an existing matching map cache",
    )
    incremental.add_argument(
        "--ui-only",
        action="store_true",
        help="Add original UI resources to an existing matching map cache",
    )
    parser.add_argument(
        "--stages",
        nargs="+",
        help="Limit preparation to these stages; defaults to the configured campaign",
    )
    options = parser.parse_args()
    prepare(
        options.content,
        options.output,
        options.stages,
        options.cinematics_only,
        options.ui_only,
        options.declarations_only,
        options.packed_models_only,
    )
