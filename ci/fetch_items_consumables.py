#!/usr/bin/env python3
"""Materialize pinned loot assets from the approved Hugging Face dataset."""
from __future__ import annotations
import argparse, hashlib, json, os, pathlib, shutil, struct, subprocess
REPO_ID="ZzwahwahzZ/clash-of-legends-terrain-assets"
SOURCE_ROOT="project-assets/items_and_resources"
RUNTIME_ROOT=pathlib.Path("assets/items_and_consumables")
CACHE_ROOT=pathlib.Path(".cache/hf-assets/items_and_consumables")
SOURCE_MANIFEST=CACHE_ROOT/"source_asset_manifest.json"
REQUIRED_MODELS={"gold_coin_single.glb","gold_stack.glb","gold_chest.glb","meteor.glb","upgrade_crystal.glb","dragon_gem_crystal.glb","potion_green_bottle.glb","treasure_chest.glb"}
EXPECTED_ASSET_COUNT,EXPECTED_MODEL_COUNT,EXPECTED_ICON_COUNT=145,12,131
REQUIRED_LICENSE_ASSETS={
    "assets/items_and_consumables/licenses/kenney/LICENSE.txt",
    "assets/items_and_consumables/licenses/kaykit-dungeon-remastered/LICENSE.txt",
}
FORBIDDEN_GLTF_EXTENSIONS={"KHR_mesh_quantization","EXT_meshopt_compression","KHR_draco_mesh_compression","EXT_texture_webp"}

def verify_glb(path:pathlib.Path, require_compatible:bool=False)->set[str]:
    data=path.read_bytes()
    if len(data)<=1024 or data[:4]!=b"glTF": raise RuntimeError(f"invalid or undersized GLB: {path}")
    magic,version,total=struct.unpack_from("<4sII",data,0)
    if magic!=b"glTF" or version!=2 or total!=len(data): raise RuntimeError(f"invalid GLB header/version/length: {path}")
    chunk_len,chunk_type=struct.unpack_from("<II",data,12)
    if chunk_type!=0x4E4F534A or chunk_len<2 or 20+chunk_len>len(data): raise RuntimeError(f"invalid GLB JSON chunk: {path}")
    doc=json.loads(data[20:20+chunk_len].decode("utf-8").rstrip(" \0"))
    if doc.get("asset",{}).get("version")!="2.0" or not doc.get("meshes"): raise RuntimeError(f"GLB has no glTF 2.0 mesh payload: {path}")
    extensions=sorted(set(doc.get("extensionsUsed",[]))|set(doc.get("extensionsRequired",[])))
    print(f"LOOT_GLB_EXTENSIONS_AUDITED: {path.name} extensions={extensions}")
    forbidden=set(extensions)&FORBIDDEN_GLTF_EXTENSIONS
    if require_compatible and forbidden: raise RuntimeError(f"unsupported GLB extensions remain after gltfpack -noq: {path}: {sorted(forbidden)}")
    return set(extensions)

def verify_asset(path:pathlib.Path,record:dict)->None:
    data=path.read_bytes()
    if not data or len(data)!=int(record["bytes"]): raise RuntimeError(f"asset byte count mismatch: {path}")
    if hashlib.sha256(data).hexdigest()!=str(record["sha256"]): raise RuntimeError(f"asset SHA-256 mismatch: {path}")
    if path.suffix.lower()==".glb": verify_glb(path)
    elif path.suffix.lower()==".png" and (len(data)<=100 or data[:8]!=bytes.fromhex("89504e470d0a1a0a")): raise RuntimeError(f"invalid PNG asset: {path}")

def load_source_manifest()->dict:
    if not SOURCE_MANIFEST.is_file(): raise RuntimeError(f"cached HF source manifest missing: {SOURCE_MANIFEST}")
    manifest=json.loads(SOURCE_MANIFEST.read_text(encoding="utf-8"))
    assets=manifest.get("assets")
    if not isinstance(assets,list) or len(assets)!=EXPECTED_ASSET_COUNT: raise RuntimeError("HF manifest asset count mismatch")
    paths={str(item.get("path","")) for item in assets if isinstance(item,dict)}
    if len(paths)!=EXPECTED_ASSET_COUNT: raise RuntimeError("HF manifest contains duplicate or invalid asset paths")
    missing_licenses=REQUIRED_LICENSE_ASSETS-paths
    if missing_licenses: raise RuntimeError("HF manifest is missing required source licenses: "+", ".join(sorted(missing_licenses)))
    models={pathlib.PurePosixPath(p).name for p in paths if p.endswith(".glb")}
    icons=[p for p in paths if p.lower().endswith(".png")]
    if len(models)!=EXPECTED_MODEL_COUNT or len(icons)!=EXPECTED_ICON_COUNT: raise RuntimeError(f"HF manifest counts invalid: models={len(models)} icons={len(icons)}")
    missing=REQUIRED_MODELS-models
    if missing: raise RuntimeError("HF dataset missing required loot models: "+", ".join(sorted(missing)))
    return manifest

def materialize()->None:
    manifest=load_source_manifest()
    RUNTIME_ROOT.mkdir(parents=True,exist_ok=True)
    for record in manifest["assets"]:
        rel=pathlib.PurePosixPath(str(record["path"]))
        prefix="assets/items_and_consumables/"
        if not str(rel).startswith(prefix): raise RuntimeError(f"asset path escapes runtime root: {rel}")
        suffix=str(rel)[len(prefix):]
        cached=CACHE_ROOT/suffix
        if not cached.is_file(): raise RuntimeError(f"cached loot asset missing: {cached}")
        verify_asset(cached,record)
        source_for_copy=cached
        if cached.suffix.lower()==".glb":
            source_extensions=verify_glb(cached)
            if source_extensions & FORBIDDEN_GLTF_EXTENSIONS:
                normalized=CACHE_ROOT/"godot43"/suffix
                normalized.parent.mkdir(parents=True,exist_ok=True)
                subprocess.run(["gltfpack","-i",str(cached),"-o",str(normalized),"-noq"],check=True,timeout=180)
                verify_glb(normalized,require_compatible=True)
                source_for_copy=normalized
            else:
                verify_glb(cached,require_compatible=True)
        target=RUNTIME_ROOT/suffix
        target.parent.mkdir(parents=True,exist_ok=True)
        shutil.copy2(source_for_copy,target)
        if str(rel) in REQUIRED_LICENSE_ASSETS:
            if not target.is_file() or target.stat().st_size==0: raise RuntimeError(f"required source license was not materialized: {target}")
            verify_asset(target,record)
            print(f"PHASE4D_LOOT_LICENSE_SOURCE_OK: {suffix} bytes={target.stat().st_size} sha256={hashlib.sha256(target.read_bytes()).hexdigest()}")
    runtime_path=RUNTIME_ROOT/"asset_manifest.json"
    runtime=json.loads(runtime_path.read_text(encoding="utf-8"))
    if runtime.get("schema")!="conquer-offline-loot-v1": raise RuntimeError("runtime loot definitions manifest schema changed")
    runtime["assets"]=manifest["assets"]
    runtime["asset_source"]={"repo_id":REPO_ID,"path":SOURCE_ROOT,"schema":manifest.get("schema",""),"models":EXPECTED_MODEL_COUNT,"icons":EXPECTED_ICON_COUNT}
    runtime_path.write_text(json.dumps(runtime,indent=2)+"\n",encoding="utf-8")
    print(f"PHASE4D_LOOT_ASSETS_READY: assets={EXPECTED_ASSET_COUNT} models={EXPECTED_MODEL_COUNT} icons={EXPECTED_ICON_COUNT} required_models={len(REQUIRED_MODELS)} source=HuggingFace")

def download()->None:
    token=os.environ.get("HF_TOKEN")
    if not token: raise RuntimeError("HF_TOKEN is required to download approved loot assets")
    from huggingface_hub import hf_hub_download
    CACHE_ROOT.mkdir(parents=True,exist_ok=True)
    source_manifest=pathlib.Path(hf_hub_download(repo_id=REPO_ID,repo_type="dataset",filename=f"{SOURCE_ROOT}/asset_manifest.json",token=token))
    shutil.copy2(source_manifest,SOURCE_MANIFEST)
    manifest=load_source_manifest()
    for record in manifest["assets"]:
        rel=pathlib.PurePosixPath(str(record["path"]))
        suffix=str(rel)[len("assets/items_and_consumables/"):]
        downloaded=pathlib.Path(hf_hub_download(repo_id=REPO_ID,repo_type="dataset",filename=f"{SOURCE_ROOT}/{suffix}",token=token))
        cached=CACHE_ROOT/suffix
        cached.parent.mkdir(parents=True,exist_ok=True)
        shutil.copy2(downloaded,cached)
        verify_asset(cached,record)
        print(f"PHASE4D_LOOT_SOURCE_ASSET_OK: {suffix} bytes={cached.stat().st_size}")
    materialize()

def main()->None:
    parser=argparse.ArgumentParser()
    mode=parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--download",action="store_true")
    mode.add_argument("--from-cache",action="store_true")
    args=parser.parse_args()
    if args.download: download()
    else: materialize()
if __name__=="__main__": main()
