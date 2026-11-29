#!/usr/bin/env python3
"""Fetch and validate the approved Phase 3B monster GLBs from the project HF dataset."""

from __future__ import annotations

import argparse
import json
import os
import shutil
import struct
from pathlib import Path

REPO_ID = "ZzwahwahzZ/clash-of-legends-terrain-assets"
CACHE_ROOT = Path(".cache/hf-assets/phase3b-monsters")
ASSET_ROOT = Path("assets/phase3b")
NORMAL_FILES = (
    "alien.glb",
    "armabee.glb",
    "birb.glb",
    "blob.glb",
    "bunny.glb",
    "cactoro.glb",
    "chicken.glb",
    "demon.glb",
    "dino.glb",
    "dog.glb",
    "frog.glb",
    "ghost.glb",
    "orc.glb",
    "pigeon.glb",
    "yeti.glb",
)
BOSS_FILES = (
    "alpaking_evolved.glb",
    "blue_demon.glb",
    "dragon_evolved.glb",
    "mushroom_king.glb",
    "orc_skull.glb",
)


def validate_glb(path: Path) -> int:
    data = path.read_bytes()
    if len(data) <= 1024:
        raise RuntimeError(f"GLB is empty or implausibly small: {path} ({len(data)} bytes)")
    if len(data) < 20 or data[:4] != b"glTF":
        raise RuntimeError(f"Invalid GLB magic/header: {path}")
    magic, version, declared_length = struct.unpack_from("<4sII", data, 0)
    if magic != b"glTF" or version != 2 or declared_length != len(data):
        raise RuntimeError(
            f"Invalid GLB v2 container: {path} version={version} "
            f"declared={declared_length} actual={len(data)}"
        )
    json_length, json_type = struct.unpack_from("<II", data, 12)
    if json_type != 0x4E4F534A or json_length < 2 or 20 + json_length > len(data):
        raise RuntimeError(f"Missing or invalid glTF JSON chunk: {path}")
    document = json.loads(data[20 : 20 + json_length].decode("utf-8").rstrip(" "))
    if not isinstance(document, dict) or not document.get("scenes") or not document.get("nodes"):
        raise RuntimeError(f"glTF document has no scene/nodes: {path}")
    if not document.get("meshes"):
        raise RuntimeError(f"glTF document has no meshes: {path}")
    return len(data)


def main() -> None:
    parser = argparse.ArgumentParser()
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--download", action="store_true")
    mode.add_argument("--from-cache", action="store_true")
    args = parser.parse_args()

    files = [("normal", name) for name in NORMAL_FILES] + [
        ("bosses", name) for name in BOSS_FILES
    ]
    if args.download:
        token = os.environ.get("HF_TOKEN", "").strip()
        if not token:
            raise SystemExit("HF_TOKEN secret is required to download Phase 3B monster assets")
        from huggingface_hub import hf_hub_download

        for category, name in files:
            source = f"phase3b/monsters/{category}/{name}"
            hf_hub_download(
                repo_id=REPO_ID,
                repo_type="dataset",
                filename=source,
                token=token,
                local_dir=str(CACHE_ROOT),
            )

    validated = 0
    for category, name in files:
        relative = Path("monsters") / category / name
        cached = CACHE_ROOT / "phase3b" / relative
        size = validate_glb(cached)
        target = ASSET_ROOT / relative
        if args.from_cache:
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(cached, target)
            target_size = validate_glb(target)
            if target_size != size:
                raise RuntimeError(f"Copied GLB size mismatch: {target}")
        validated += 1
        print(f"PHASE3B_MONSTER_GLB_OK: {relative.as_posix()} bytes={size}")

    print(
        "PHASE3B_MONSTER_ASSETS_READY: "
        f"normal={len(NORMAL_FILES)} bosses={len(BOSS_FILES)} unique={validated}"
    )


if __name__ == "__main__":
    main()
