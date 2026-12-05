#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(git rev-parse --show-toplevel)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

cd "$ROOT"
BRANCH="${GITHUB_REF_NAME:-$(git branch --show-current)}"
if [[ "$BRANCH" != "test/phase5-mobile-ui-audio-apk" ]]; then
  echo "::error::External asset import is restricted to test/phase5-mobile-ui-audio-apk (got: $BRANCH)"
  exit 2
fi

clone() {
  local url="$1" dir="$2"
  git clone --depth 1 --filter=blob:none "$url" "$dir"
}

copy_named_asset_dirs() {
  local source="$1" destination="$2"
  shift 2
  local -a names=("$@")
  while IFS= read -r -d '' dir; do
    local base rel target
    base="$(basename "$dir")"
    rel="${dir#"$source"/}"
    target="$destination/$rel"
    mkdir -p "$(dirname "$target")"
    cp -a "$dir" "$target"
    echo "EXTERNAL_ASSET_DIRECTORY_IMPORTED: $base -> $target"
  done < <(find "$source" -type d \( $(printf -- '-iname %q -o ' "${names[@]}" | sed 's/ -o $//') \) -print0)
}

copy_world_assets() {
  local source="$1" destination="$2"
  mkdir -p "$destination"
  while IFS= read -r -d '' file; do
    local rel target
    rel="${file#"$source"/}"
    target="$destination/$rel"
    mkdir -p "$(dirname "$target")"
    cp -p "$file" "$target"
  done < <(find "$source" -type f \(
    -iname '*.tscn' -o -iname '*.scn' -o -iname '*.glb' -o -iname '*.gltf' -o -iname '*.bin' \
    -o -iname '*.tres' -o -iname '*.res' -o -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' \
    -o -iname '*.webp' -o -iname '*.obj' -o -iname '*.mtl' -o -iname '*.material' \
    -o -iname '*.fbx' -o -iname '*.dae' -o -iname '*.blend' -o -iname '*.wav' -o -iname '*.ogg' \
  \) -print0)
}

echo "EXTERNAL_ASSET_IMPORT_START: branch=$BRANCH"
clone "https://github.com/CodingQuests/3D-Action-RPG-Starter-Project" "$TMP/action-rpg"
clone "https://github.com/jonathaneeckhout/jdungeon3d" "$TMP/jdungeon3d"
clone "https://github.com/DigitallyTailored/Godot-Open-World-Database" "$TMP/open-world-database"

# Complete Open World Database addon, retaining its upstream directory structure.
mkdir -p addons
if [[ -d "$TMP/open-world-database/addons/open-world-database" ]]; then
  rm -rf addons/open-world-database
  cp -a "$TMP/open-world-database/addons/open-world-database" addons/open-world-database
elif [[ -d "$TMP/open-world-database/addons/open_world_database" ]]; then
  rm -rf addons/open-world-database
  cp -a "$TMP/open-world-database/addons/open_world_database" addons/open-world-database
else
  echo "::error::Open World Database addon directory not found in cloned repository"
  find "$TMP/open-world-database" -maxdepth 4 -type d -iname '*open*world*' -print
  exit 3
fi

# Character, skeleton, NPC, monster, weapon, armor, treasure and consumable source folders.
copy_named_asset_dirs "$TMP/action-rpg" "assets/imported_rpg/3d-action-rpg-starter-project" \
  Adventurers Skeletons NPC NPCs Monsters Monster Weapons Weapon Armor Armors Treasures Treasure \
  Consumables Consumable Materials Material Icons Icon UI
# Also include loose scene/model files under likely source asset roots, without importing project code.
for root in "$TMP/action-rpg/Assets" "$TMP/action-rpg/assets" "$TMP/action-rpg/Scenes" "$TMP/action-rpg/Scenes3D"; do
  [[ -d "$root" ]] || continue
  copy_world_assets "$root" "assets/imported_rpg/3d-action-rpg-starter-project/$(basename "$root")"
done

# JDungeon scene, building, environment, castle and dependent resource files.
copy_world_assets "$TMP/jdungeon3d" "assets/imported_world/jdungeon3d"

# Provenance and reproducibility record.
mkdir -p assets/imported_rpg assets/imported_world
cat > assets/imported_rpg/EXTERNAL_ASSET_SOURCES.txt <<'EOF'
Imported by scripts/ci/fetch_external_assets.sh
- https://github.com/CodingQuests/3D-Action-RPG-Starter-Project
- https://github.com/jonathaneeckhout/jdungeon3d
- https://github.com/DigitallyTailored/Godot-Open-World-Database
Source revisions are the shallow-clone HEAD revisions recorded in this workflow run log.
EOF

echo "EXTERNAL_ASSET_IMPORT_COUNTS:"
find assets/imported_rpg/3d-action-rpg-starter-project -type f 2>/dev/null | wc -l
find assets/imported_world/jdungeon3d -type f 2>/dev/null | wc -l
find addons/open-world-database -type f | wc -l
echo "EXTERNAL_ASSET_IMPORT_COMPLETE"
