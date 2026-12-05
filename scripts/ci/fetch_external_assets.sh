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
  local pattern dir rel target existing
  local -a copied_dirs=()
  mkdir -p "$destination"

  for pattern in "$@"; do
    while IFS= read -r -d '' dir; do
      # A parent directory already copied contains this match; avoid copying it twice.
      existing=0
      for rel in "${copied_dirs[@]}"; do
        if [[ "$dir" == "$rel/"* ]]; then existing=1; break; fi
      done
      [[ "$existing" -eq 1 ]] && continue

      rel="${dir#"$source"/}"
      target="$destination/$rel"
      mkdir -p "$(dirname "$target")"
      cp -a "$dir" "$target"
      copied_dirs+=("$dir")
      echo "EXTERNAL_ASSET_DIRECTORY_IMPORTED: $(basename "$dir") -> $target"
    done < <(find "$source" -type d -iname "$pattern" -print0)
  done
}

copy_world_assets() {
  local source="$1" destination="$2"
  local pattern file rel target
  local -a patterns=(
    '*.tscn' '*.scn' '*.glb' '*.gltf' '*.bin' '*.tres' '*.res'
    '*.png' '*.jpg' '*.jpeg' '*.webp' '*.obj' '*.mtl' '*.material'
    '*.fbx' '*.dae' '*.blend' '*.wav' '*.ogg' '*.gdshader'
  )
  mkdir -p "$destination"
  for pattern in "${patterns[@]}"; do
    while IFS= read -r -d '' file; do
      rel="${file#"$source"/}"
      target="$destination/$rel"
      mkdir -p "$(dirname "$target")"
      cp -p "$file" "$target"
    done < <(find "$source" -type f -not -path '*/Assets/Assets/*' -iname "$pattern" -print0)
  done
}

echo "EXTERNAL_ASSET_IMPORT_START: branch=$BRANCH"
clone "https://github.com/CodingQuests/3D-Action-RPG-Starter-Project" "$TMP/action-rpg"
clone "https://github.com/jonathaneeckhout/jdungeon3d" "$TMP/jdungeon3d"
clone "https://github.com/DigitallyTailored/Godot-Open-World-Database" "$TMP/open-world-database"

mkdir -p addons
if [[ -d "$TMP/open-world-database/addons/open-world-database" ]]; then
  rm -rf addons/open-world-database
  cp -a "$TMP/open-world-database/addons/open-world-database" addons/open-world-database
elif [[ -d "$TMP/open-world-database/addons/open_world_database" ]]; then
  rm -rf addons/open-world-database
  cp -a "$TMP/open-world-database/addons/open_world_database" addons/open-world-database
else
  echo "::error::Open World Database addon directory not found"
  exit 3
fi

# Strip upstream demo/development content that is not part of the runtime addon.
rm -rf addons/open-world-database/demo addons/open-world-database/dev

# Import real character, skeleton, NPC, monster, weapon, armor and item source directories.
copy_named_asset_dirs "$TMP/action-rpg" "assets/imported_rpg/3d-action-rpg-starter-project" \
  '*adventurer*' '*skeleton*' '*npc*' '*monster*' '*weapon*' '*armor*' \
  '*treasure*' '*consumable*' '*material*' '*icon*' '*character*' '*enemy*' '*creature*' \
  '*item*' '*environment*' '*prop*'
for root in "$TMP/action-rpg/Assets" "$TMP/action-rpg/assets" "$TMP/action-rpg/Scenes" "$TMP/action-rpg/Scenes3D"; do
  [[ -d "$root" ]] || continue
  copy_world_assets "$root" "assets/imported_rpg/3d-action-rpg-starter-project/$(basename "$root")"
done

# Import all supported Godot scenes, models, textures, materials and audio dependencies.
copy_world_assets "$TMP/jdungeon3d" "assets/imported_world/jdungeon3d"

RPG_COUNT="$(find assets/imported_rpg/3d-action-rpg-starter-project -type f -print 2>/dev/null | wc -l | tr -d ' ')"
WORLD_COUNT="$(find assets/imported_world/jdungeon3d -type f -print 2>/dev/null | wc -l | tr -d ' ')"
OWDB_COUNT="$(find addons/open-world-database -type f -print 2>/dev/null | wc -l | tr -d ' ')"

echo "EXTERNAL_ASSET_IMPORT_COUNTS:"
echo "3D_ACTION_RPG_FILES=$RPG_COUNT"
echo "JDUNGEON3D_FILES=$WORLD_COUNT"
echo "OWDB_FILES=$OWDB_COUNT"

if [[ "$RPG_COUNT" -eq 0 ]]; then
  echo "::error::No files were imported from 3D-Action-RPG-Starter-Project"
  exit 1
fi
if [[ "$WORLD_COUNT" -eq 0 ]]; then
  echo "::error::No files were imported from jdungeon3d"
  exit 1
fi
if [[ "$OWDB_COUNT" -eq 0 ]]; then
  echo "::error::Open World Database import is empty"
  exit 1
fi

mkdir -p assets/imported_rpg assets/imported_world
cat > assets/imported_rpg/EXTERNAL_ASSET_SOURCES.txt <<'EOF'
Imported by scripts/ci/fetch_external_assets.sh
- https://github.com/CodingQuests/3D-Action-RPG-Starter-Project
- https://github.com/jonathaneeckhout/jdungeon3d
- https://github.com/DigitallyTailored/Godot-Open-World-Database
Source revisions are the shallow-clone HEAD revisions recorded in this workflow run log.
EOF

# A deterministic inventory of every imported file (excluding the inventory itself).
{
  find addons/open-world-database -type f -print
  find assets/imported_rpg -type f -print
  find assets/imported_world -type f -print
} | LC_ALL=C sort > assets/IMPORTED_TREE.txt

TREE_COUNT="$(wc -l < assets/IMPORTED_TREE.txt | tr -d ' ')"
echo "IMPORTED_TREE_ENTRIES=$TREE_COUNT"
echo "EXTERNAL_ASSET_IMPORT_COMPLETE"
