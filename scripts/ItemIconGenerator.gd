extends Control
## Texture-backed inventory icon. All icon pixels come from the licensed 16x16 RPG Item Pack atlas.
const ITEM_ICON_ROOT := "res://assets/imported_rpg/3d-action-rpg-starter-project/Assets/16x16 RPG Item Pack/"
const GOLD_THEME_PATH := "res://assets/imported_rpg/ui/GoldenTheme.tres"

var item_data: Dictionary = {}
var enhancement_level: int = 0
var _aura_color: Color = Color.TRANSPARENT
var _aura_intensity: float = 0.0
var _frame: Panel
var _icon: TextureRect
var _plus_label: Label

func _ready() -> void:
    custom_minimum_size = Vector2(40, 40)
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    _build_icon_view()
    _refresh_aura()
    _refresh_icon()

func _build_icon_view() -> void:
    var frame := Panel.new()
    frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
    var golden_theme := load(GOLD_THEME_PATH) as Theme
    if golden_theme != null:
        var style := golden_theme.get_stylebox("panel", "Panel") as StyleBoxTexture
        if style != null:
            frame.add_theme_stylebox_override("panel", style.duplicate() as StyleBoxTexture)
    add_child(frame)
    _frame = frame
    var icon := TextureRect.new()
    icon.name = "ItemAtlasTexture"
    icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    icon.offset_left = 4
    icon.offset_top = 4
    icon.offset_right = -4
    icon.offset_bottom = -4
    icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
    add_child(icon)
    _icon = icon
    var plus := Label.new()
    plus.name = "EnhancementLabel"
    plus.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
    plus.position = Vector2(-28, -16)
    plus.size = Vector2(27, 16)
    plus.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
    plus.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    plus.add_theme_font_size_override("font_size", 10)
    plus.add_theme_color_override("font_color", Color(1.0, 0.86, 0.36))
    plus.add_theme_color_override("font_outline_color", Color(0, 0, 0, 1))
    plus.add_theme_constant_override("outline_size", 2)
    plus.mouse_filter = Control.MOUSE_FILTER_IGNORE
    add_child(plus)
    _plus_label = plus

func _refresh_aura() -> void:
    if not is_inside_tree():
        return
    var scene_root: Window = get_tree().root
    if scene_root == null:
        return
    var aura: Node = scene_root.get_node_or_null("AuraAndVFXManager")
    if aura != null and aura.has_method("get_slot_enhancement_aura"):
        var presentation: Dictionary = aura.get_slot_enhancement_aura(enhancement_level)
        _aura_color = presentation.get("color", Color.TRANSPARENT)
        _aura_intensity = float(presentation.get("intensity", 0.0))
    if is_instance_valid(_frame) and enhancement_level > 0 and _aura_color.a > 0.0:
        _frame.modulate = _aura_color.lerp(Color.WHITE, 0.35)

func configure(data: Dictionary, plus_level: int = -1) -> void:
    item_data = data.duplicate(true)
    enhancement_level = int(data.get("plus", 0)) if plus_level < 0 else clampi(plus_level, 0, 12)
    _refresh_aura()
    _refresh_icon()

func _refresh_icon() -> void:
    if not is_instance_valid(_icon):
        return
    var item_id := String(item_data.get("item_id", item_data.get("id", item_data.get("name", ""))))
    var index := clampi(int(item_data.get("icon_index", _default_icon_index(item_id, _item_kind(item_data)))), 0, 71)
    var icon_path := ITEM_ICON_ROOT + "Item__%02d.png" % index
    var texture := load(icon_path) as Texture2D
    if texture == null:
        push_error("PHASE1_INDIVIDUAL_ITEM_ICON_MISSING: " + icon_path)
        return
    _icon.texture = texture
    if is_instance_valid(_plus_label):
        _plus_label.text = "+" + str(enhancement_level) if enhancement_level > 0 else ""
        _plus_label.visible = enhancement_level > 0

func _default_icon_index(item_id: String, kind: String) -> int:
    if item_id.is_empty(): item_id = kind
    var mapping := {
        "blade": 14, "armor": 15, "orb": 16, "gem": 17, "scroll": 18,
        "bow": 19, "dagger": 20, "sword": 21, "helmet": 22, "boots": 23,
        "ring": 24, "necklace": 25, "fan": 26, "tower": 27, "wing": 28,
        "mount_whip": 29, "steed": 30, "mount_skin": 31, "garment": 32,
        "weapon_accessory": 33, "potion": 34, "skill": 37
    }
    return int(mapping.get(kind, abs(hash(item_id)) % 72))

func _rank_color(plus: int) -> Color:
    if plus >= 10: return Color(1.0, 0.78, 0.20)
    if plus >= 8: return Color(0.95, 0.20, 0.24)
    if plus >= 5: return Color(0.16, 0.38, 1.0)
    if plus >= 3: return Color(0.12, 0.88, 0.95)
    if plus >= 1: return Color(0.20, 0.86, 0.35)
    return Color.WHITE

func _item_kind(data: Dictionary) -> String:
    var text_value: String = " ".join([String(data.get("type","")), String(data.get("slot","")), String(data.get("equipment_slot","")), String(data.get("family","")), String(data.get("id","")), String(data.get("name",""))]).to_lower()
    var slot := String(data.get("slot", data.get("equipment_slot", ""))).to_lower()
    match slot:
        "helmet", "headgear": return "helmet"
        "necklace": return "necklace"
        "armor": return "armor"
        "ring": return "ring"
        "boots": return "boots"
        "fan": return "fan"
        "tower": return "tower"
        "wing": return "wing"
        "mount_whip": return "mount_whip"
        "steed": return "steed"
        "mount_skin": return "mount_skin"
        "garment": return "garment"
        "weapon_accessory": return "weapon_accessory"
        "weapon":
            if text_value.contains("dagger"): return "dagger"
            if text_value.contains("sword") or text_value.contains("blade"): return "sword"
            return "bow"
    if text_value.contains("bow"): return "bow"
    if text_value.contains("steed") or text_value.contains("horse") or text_value.contains("mount"): return "steed"
    if text_value.contains("fan"): return "fan"
    if text_value.contains("tower"): return "tower"
    if text_value.contains("wing"): return "wing"
    if text_value.contains("whip"): return "mount_whip"
    if text_value.contains("garment") or text_value.contains("robe") or text_value.contains("clothing"): return "garment"
    if text_value.contains("accessory") and text_value.contains("weapon"): return "weapon_accessory"
    if text_value.contains("dagger") or text_value.contains("knife"): return "dagger"
    if text_value.contains("sword") or text_value.contains("blade"): return "sword"
    if text_value.contains("armor") or text_value.contains("shield") or text_value.contains("body"): return "armor"
    if text_value.contains("helmet") or text_value.contains("headgear") or text_value.contains("hood"): return "helmet"
    if text_value.contains("ring"): return "ring"
    if text_value.contains("necklace") or text_value.contains("amulet"): return "necklace"
    if text_value.contains("boot") or text_value.contains("shoe"): return "boots"
    if text_value.contains("potion") or text_value.contains("vial") or text_value.contains("flask"): return "potion"
    if text_value.contains("meteor") or text_value.contains("dragonball") or text_value.contains("dragon_ball") or text_value.contains("anima"): return "gem"
    if text_value.contains("gem") or text_value.contains("jewel") or text_value.contains("stone"): return "gem"
    if text_value.contains("quest") or text_value.contains("scroll"): return "skill"
    return "gem"
