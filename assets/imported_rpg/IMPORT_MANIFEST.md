# Phase 1 imported RPG assets

Source: CodingQuests/3D-Action-RPG-Starter-Project (main, reviewed 2026-12-05).

## Imported UI resources
- `ui/golden_ui.png`: Golden UI atlas, CC BY-SA 3.0.
- `ui/GoldenTheme.tres`: Godot Theme resource using the unmodified Golden UI atlas and texture-region StyleBoxTexture resources.
- `ui/PixelOperator8.ttf`: CC0 font.
- `ui/item_icons/Sheet.png` and `Preview.png`: 16x16 RPG Item Pack atlas and preview, CC0 per source README. The 128x144 sheet is addressed as an 8x9 AtlasTexture grid.

## Imported KayKit props
- Loot/props: chest, chest_gold, coin, coin_stack_large, bottle_A_green, bottle_B_green, barrel_large_decorated, box_small_decorated.
- Weapons/armor: dagger, axe_1handed, crossbow_1handed, sword_1handed, sword_2handed, staff, wand, shield_round, shield_spikes. The source GLTF files and their adjacent BIN buffers are kept together.

## Not imported in this transfer
- Character and skeleton GLB files: the source files are approximately 3.6–4.9 MB each; the connected GitHub file-transfer action failed on those large binary payloads. No placeholder model or false path is created. Character/monster GLB transfer remains open for a transport method that supports large binary objects.
- VFX: excluded because the source README does not provide a clear redistributable license.
- The full source project scenes/scripts are not copied because they are coupled to the tutorial project's Game/Utils autoloads and are not drop-in New Conquer scenes.

## Runtime integration
- MobileHUD now loads the Golden Theme, atlas-backed menu/skill icons, and four interactive System settings tabs.
- ItemIconGenerator displays AtlasTexture sprites and a texture-backed Golden UI frame; it does not draw primitive icon rectangles.
- The imported KayKit models are staged as source assets; no claim is made that all eight legacy loot model IDs have been semantically rebound in this phase.
