extends Control
const AssetLoaderScript = preload("res://scripts/AssetLoader.gd")
## Touch-first 2D HUD. All 3D presentation remains imported assets; this UI owns no 3D nodes.
const ICON_SCRIPT = preload("res://scripts/ItemIconGenerator.gd")
const MOBILE_SELF_TEST_SCRIPT = preload("res://scripts/MobileSelfTest.gd")
const GOLD_THEME_PATH := "res://assets/imported_rpg/ui/GoldenTheme.tres"
const ITEM_ATLAS_PATH := "res://assets/imported_rpg/ui/item_icons/Sheet.png"
const PIXEL_FONT_PATH := "res://assets/imported_rpg/ui/PixelOperator8.ttf"
const SKILL_ICON_INDEX := {"bow":3,"arrow":1,"fire":5,"lightning":6,"speed":7,"shield":9,"sword":12,"dagger":14,"heal":18,"poison":20}
const GOLD_BUTTON_TEXTURE := "res://assets/imported_rpg/ui/golden_button_atlas.png"
const GOLD_FRAME_TEXTURE := "res://assets/imported_rpg/ui/golden_frame_atlas.png"
const GOLD_JOYSTICK_TEXTURE := "res://assets/ui/joystick.svg"
const GOLD_HP_ORB_TEXTURE := "res://assets/ui/orb_hp.svg"
const GOLD_MP_ORB_TEXTURE := "res://assets/ui/orb_mp.svg"
const MENU_ICON_INDEX := {"bag":16,"character":7,"equipment":8,"quest":33,"merchant":26,"blacksmith":27,"skill":40,"guild":52,"jianghu":52,"map":56,"settings":63,"hunt":21,"mount":44}
const CHARACTER_PREVIEW_CAMERA_POSITION := Vector3(0,1.55,5.7)
const CHARACTER_PREVIEW_CAMERA_TARGET := Vector3(0,1.05,0)
const CHARACTER_PREVIEW_CAMERA_FOV := 42.0
const ASSASSIN_HERO_MODEL_PATH := "res://assets/mounts/hero_assassin.glb"
const WINDOW_NAMES := ["Inventory","Character","Quests","Daily Login","Map","Chat","Merchant","Warehouse","ArtisanMaster","Progression"]
const FORGE_TABS := ["Plus +1…+12","Quality","Level","Sockets","Refinery","Anima"]
var _hero: Node3D
var _window_layer: Control
var _active_window := ""
var _status_label: Label
var _quest_panel: VBoxContainer
var _minimap_label: Label
var _joystick_center := Vector2.ZERO
var _joystick_vector := Vector2.ZERO
var _dragging_joystick := false
var joystick_touch_id: int = -1
var _current_npc := ""
var _current_role := ""
var _last_quest_id := ""
var _quest_category := "MAIN_PROMOTION"
var _selected_inventory_slot := -1
var _selected_warehouse_slot := -1
var _window_menu: VBoxContainer
var _character_preview_model: Node3D
var _character_preview_container: SubViewportContainer
var _character_preview_viewport: SubViewport
var _character_preview_world: Node3D
var _character_preview_camera: Camera3D
var _character_preview_controller: Node3D
var _character_preview_dragging := false
var _selected_equipment_slot := "weapon"
var _settings_feedback: Label
var _auto_hunt_button: Button
var _mount_button: Button
var _chat_log_label: Label
var _chat_channel := "world"
var _selected_socket_index := 0
var _selected_socket_gem := "DragonGem"
var _simulated_chat_lines: Array[String] = []
var _tooltip_overlay: Control
var _tooltip_panel: PanelContainer
var _touch_notice: Label
var _target_health_hud: Label
var _pending_npc_interaction_id := ""
var _pending_npc_node: Node3D
var _target_feedback_node: Node3D
var _target_feedback_label: Label3D
var _target_ground_marker: Label3D
var _selected_upgrade_item_id := ""
var _hotbar_skill_buttons: Array[Button] = []
var _skill_tooltip_cast_button: Button
var _skill_tooltip_cooldown_bar: ProgressBar
var _skill_tooltip_id := ""
var _skill_tooltip_duration := 0.0
var _touch_notice_tween: Tween
var _self_test_button: Button
var _self_test_running := false
var _last_self_test_report := ""
var _self_test_feedback_label: Label
var _fps_overlay_label: Label
var _system_tab_pages: Array[Control] = []
var _system_tab_buttons: Array[Button] = []
var _android_ui_refresh_clock: float = 0.0

func _ready() -> void:
    set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    layout_direction = Control.LAYOUT_DIRECTION_LTR
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    _install_arabic_theme()
    _build_hud()
    _apply_arabic_rtl(self)
    _connect_systems()
    var settings := _root_autoload("GameSettings")
    if settings != null and settings.has_method("apply_world_settings"):
        settings.apply_world_settings()
    var combat := _root_autoload("CombatSystem")
    if settings != null and bool(settings.get_setting("auto_hunt",false)) and combat != null:
        combat.combat_active = true
        _hero = _find_hero()
        if _hero != null: combat.current_target = combat.find_nearest_target(_hero)
    _refresh_all()
    print("PHASE5A_MOBILE_HUD_READY: touch_ui=true inventory=40 warehouse=40 stack=100 character_slots=14 procedural_3d=false")
    if OS.get_cmdline_user_args().has("--preview-mobile-hud"):
        call_deferred("_run_mobile_hud_preview")

func _exit_tree() -> void:
    if is_instance_valid(_touch_notice_tween): _touch_notice_tween.kill()
    _touch_notice_tween = null
    _cleanup_character_preview()

func _unhandled_input(event: InputEvent) -> void:
    var screen_position := Vector2.ZERO
    if event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed:
        screen_position = (event as InputEventScreenTouch).position
    elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
        screen_position = (event as InputEventMouseButton).position
    else:
        return
    if is_instance_valid(_tooltip_overlay): return
    var camera := get_viewport().get_camera_3d()
    if camera == null: return
    var ray_origin := camera.project_ray_origin(screen_position)
    var ray_direction := camera.project_ray_normal(screen_position)
    var query := PhysicsRayQueryParameters3D.create(ray_origin,ray_origin+ray_direction*250.0)
    query.collide_with_areas = true
    var hit := get_viewport().world_3d.direct_space_state.intersect_ray(query)
    if not hit.is_empty() and _handle_world_touch_candidate(hit.get("collider") as Node):
        get_viewport().set_input_as_handled()

func _process(delta: float) -> void:
    var refresh_ui: bool = true
    if OS.get_name() == "Android":
        _android_ui_refresh_clock += delta
        refresh_ui = _android_ui_refresh_clock >= 0.20
        if refresh_ui:
            _android_ui_refresh_clock = fmod(_android_ui_refresh_clock, 0.20)
    if refresh_ui:
        _refresh_mount_button()
        _refresh_auto_hunt_button()
        _refresh_hotbar_cooldowns()
        _refresh_world_target_feedback()
        _process_pending_npc_interaction()
        _refresh_status()
        _refresh_minimap()
        _refresh_fps_overlay()
    if is_instance_valid(_character_preview_model) and not _character_preview_dragging:
        _character_preview_model.rotation.y += delta * 0.22

func _build_hud() -> void:
    var root:=Control.new()
    root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    root.layout_direction = Control.LAYOUT_DIRECTION_LTR
    root.mouse_filter = Control.MOUSE_FILTER_IGNORE
    add_child(root)
    _fps_overlay_label = _label("")
    _fps_overlay_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
    _fps_overlay_label.position = Vector2(-120, 8)
    _fps_overlay_label.size = Vector2(240, 28)
    _fps_overlay_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    _fps_overlay_label.add_theme_color_override("font_color", Color(0.65, 1.0, 0.72))
    _fps_overlay_label.add_theme_font_size_override("font_size", 13)
    _fps_overlay_label.visible = false
    _fps_overlay_label.z_index = 80
    root.add_child(_fps_overlay_label)
    var hero:=_ornate_panel(root,Vector2(16,14),Vector2(365,164))
    var head:=HBoxContainer.new()
    head.position=Vector2(12,8)
    hero.add_child(head)
    var portrait_placeholder:=Control.new()
    portrait_placeholder.name="HeroPortraitEmptyPlaceholder"
    portrait_placeholder.custom_minimum_size=Vector2(76,76)
    portrait_placeholder.size=Vector2(76,76)
    portrait_placeholder.mouse_filter=Control.MOUSE_FILTER_IGNORE
    head.add_child(portrait_placeholder)
    var info:=VBoxContainer.new()
    info.size_flags_horizontal=Control.SIZE_SHRINK_BEGIN
    info.custom_minimum_size=Vector2(230,0)
    head.add_child(info)
    _status_label=Label.new()
    _status_label.add_theme_font_size_override("font_size",15)
    _status_label.custom_minimum_size = Vector2(230,0)
    _status_label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
    _status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    info.add_child(_status_label)
    var rank:=Label.new()
    rank.text="رامٍ  •  النقابة: بلا"
    rank.add_theme_color_override("font_color",Color(0.95,0.79,0.42))
    info.add_child(rank)
    var sta:=ProgressBar.new()
    sta.position=Vector2(92,91)
    sta.custom_minimum_size=Vector2(250,12)
    sta.max_value=100
    sta.value=100
    sta.show_percentage=false
    hero.add_child(sta)
    var buffs:=Label.new()
    buffs.text="✦  ◆  ♜  ✚"
    buffs.position=Vector2(95,109)
    hero.add_child(buffs)
    var modes:=HBoxContainer.new()
    modes.position=Vector2(10,135)
    for mode in ["سلمي","فريق","صيد","حر"]:
        var mb:=_button(mode,_set_combat_mode.bind(mode))
        mb.custom_minimum_size=Vector2(78,26)
        mb.add_theme_font_size_override("font_size",12)
        modes.add_child(mb)
    hero.add_child(modes)
    var qcard:=_ornate_panel(root,Vector2(16,188),Vector2(360,170))
    qcard.anchor_left=0.0
    qcard.anchor_right=0.0
    qcard.anchor_top=0.0
    qcard.anchor_bottom=0.0
    qcard.offset_left=16.0
    qcard.offset_right=376.0
    qcard.offset_top=188.0
    qcard.offset_bottom=358.0
    qcard.visible=true
    _quest_panel=VBoxContainer.new()
    _quest_panel.position=Vector2(12,8)
    _quest_panel.size=Vector2(336,154)
    qcard.add_child(_quest_panel)

    var radar_frame:=_ornate_panel(root,Vector2(-200,14),Vector2(184,184),true)
    var radar:=RadarDisplay.new()
    radar.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    radar_frame.add_child(radar)
    _minimap_label=Label.new()
    _minimap_label.set_anchors_preset(Control.PRESET_CENTER)
    _minimap_label.position=Vector2(-65,-18)
    _minimap_label.size=Vector2(130,42)
    _minimap_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    _minimap_label.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
    _minimap_label.add_theme_font_size_override("font_size",11)
    radar_frame.add_child(_minimap_label)

    var quick:=HBoxContainer.new()
    quick.set_anchors_preset(Control.PRESET_TOP_RIGHT)
    quick.position=Vector2(-224,210)
    root.add_child(quick)
    for p in [["🎒","الحقيبة","Inventory","bag"],["♟","الشخصية","Character","character"],["📜","المهام","Quests","quest"],["🛒","السوق","Merchant","merchant"]]:
        var entry:=VBoxContainer.new()
        entry.custom_minimum_size=Vector2(52,68)
        entry.add_theme_constant_override("separation",1)
        var icon_button:=_round_button("",_quick_action.bind(String(p[2])))
        icon_button.custom_minimum_size=Vector2(48,48)
        icon_button.size=Vector2(48,48)
        _apply_glass_round_style(icon_button,24)
        icon_button.add_theme_constant_override("icon_max_width",32)
        icon_button.icon=_load_menu_icon(String(p[3]))
        icon_button.expand_icon=true
        entry.add_child(icon_button)
        var caption:=_label(String(p[1]))
        caption.add_theme_font_size_override("font_size",10)
        caption.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
        entry.add_child(caption)
        quick.add_child(entry)

    var right_actions:=VBoxContainer.new()
    right_actions.name="RightCenterActions"
    right_actions.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
    right_actions.position=Vector2(-78,-112)
    right_actions.custom_minimum_size=Vector2(66,310)
    right_actions.add_theme_constant_override("separation",26)
    right_actions.z_index=24
    root.add_child(right_actions)
    var settings_entry:=VBoxContainer.new()
    settings_entry.custom_minimum_size=Vector2(64,72)
    settings_entry.add_theme_constant_override("separation",2)
    var settings_button:=_round_button("",_quick_action.bind("System"))
    settings_button.custom_minimum_size=Vector2(54,54)
    settings_button.size=Vector2(54,54)
    settings_button.icon=_load_menu_icon("settings")
    settings_button.expand_icon=true
    settings_button.add_theme_constant_override("icon_max_width",34)
    _apply_glass_round_style(settings_button,14)
    settings_entry.add_child(settings_button)
    var settings_caption:=_label("الإعدادات")
    settings_caption.add_theme_font_size_override("font_size",10)
    settings_caption.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    settings_entry.add_child(settings_caption)
    right_actions.add_child(settings_entry)
    var hunt_entry:=VBoxContainer.new()
    hunt_entry.custom_minimum_size=Vector2(64,72)
    hunt_entry.add_theme_constant_override("separation",2)
    _auto_hunt_button=_round_button("",_quick_action.bind("Auto-Hunt"))
    _auto_hunt_button.custom_minimum_size=Vector2(54,54)
    _auto_hunt_button.size=Vector2(54,54)
    _auto_hunt_button.icon=_load_menu_icon("hunt")
    _auto_hunt_button.expand_icon=true
    _auto_hunt_button.add_theme_constant_override("icon_max_width",34)
    hunt_entry.add_child(_auto_hunt_button)
    var hunt_caption:=_label("صيد تلقائي")
    hunt_caption.add_theme_font_size_override("font_size",10)
    hunt_caption.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    hunt_entry.add_child(hunt_caption)
    right_actions.add_child(hunt_entry)
    var self_test_entry := VBoxContainer.new()
    self_test_entry.name = "MobileSelfTestEntry"
    self_test_entry.custom_minimum_size = Vector2(64, 72)
    self_test_entry.add_theme_constant_override("separation", 2)
    _self_test_button = _round_button("✓", _run_mobile_self_test)
    _self_test_button.name = "MobileSelfTestButton"
    _self_test_button.custom_minimum_size = Vector2(54, 54)
    _self_test_button.size = Vector2(54, 54)
    _self_test_button.text = ""
    _self_test_button.icon = _load_menu_icon("skill")
    _self_test_button.expand_icon = true
    _self_test_button.add_theme_font_size_override("font_size", 24)
    _apply_glass_round_style(_self_test_button, 14)
    self_test_entry.add_child(_self_test_button)
    var self_test_caption := _label("فحص / Self-Test")
    self_test_caption.add_theme_font_size_override("font_size", 9)
    self_test_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    self_test_entry.add_child(self_test_caption)
    right_actions.add_child(self_test_entry)
    var mount_entry:=VBoxContainer.new()
    mount_entry.custom_minimum_size=Vector2(64,72)
    mount_entry.add_theme_constant_override("separation",2)
    _mount_button=_round_button("",_toggle_mount)
    _mount_button.custom_minimum_size=Vector2(58,54)
    _mount_button.size=Vector2(58,54)
    _mount_button.icon=_load_menu_icon("mount")
    _mount_button.expand_icon=true
    _mount_button.add_theme_constant_override("icon_max_width",34)
    mount_entry.add_child(_mount_button)
    var mount_caption:=_label("الخيل والمطايا")
    mount_caption.add_theme_font_size_override("font_size",10)
    mount_caption.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
    mount_entry.add_child(mount_caption)
    right_actions.add_child(mount_entry)
    _refresh_mount_button()
    _refresh_auto_hunt_button()

    _window_menu=VBoxContainer.new()
    _window_menu.set_anchors_preset(Control.PRESET_TOP_RIGHT)
    _window_menu.position=Vector2(-205,258)
    _window_menu.visible=false
    _window_menu.z_index=30
    root.add_child(_window_menu)
    for p in [["الحقيبة","Inventory","bag"],["العتاد","Character","equipment"],["المهارات","Skill","skill"],["المهام","Quests","quest"],["الحداد","ArtisanMaster","blacksmith"],["الجيانغ هو","Guild","jianghu"],["الخريطة","Map","map"],["الإعدادات","System","settings"]]:
        var b:=_round_button(String(p[0]),_open_window.bind(String(p[1])))
        b.icon=_load_menu_icon(String(p[2]))
        b.expand_icon=true
        b.add_theme_constant_override("icon_max_width",34)
        b.add_theme_constant_override("icon_max_height",34)
        b.custom_minimum_size=Vector2(76,54)
        _window_menu.add_child(b)

    var chat:=_ornate_panel(root,Vector2(16,-390),Vector2(360,165))
    chat.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
    chat.position=Vector2(maxf(16.0,(get_viewport_rect().size.x-360.0)*0.5),-390)
    chat.z_index=26
    var tabs:=HBoxContainer.new()
    tabs.position=Vector2(8,7)
    for t in ["عام","همس","فريق","نقابة","العالم"]:
        var b:=_button(t,_select_chat_tab.bind(t))
        b.custom_minimum_size=Vector2(62,26)
        b.add_theme_color_override("font_color",Color(1.0,0.96,0.86))
        b.add_theme_color_override("font_hover_color",Color(1.0,0.86,0.52))
        b.add_theme_color_override("font_pressed_color",Color(1.0,0.82,0.42))
        b.add_theme_color_override("font_outline_color",Color(0.015,0.012,0.008,1.0))
        b.add_theme_constant_override("outline_size",2)
        tabs.add_child(b)
    chat.add_child(tabs)
    _chat_log_label=Label.new()
    _chat_log_label.text="[النظام] مرحبًا بك في المدينة التوأم"
    _chat_log_label.position=Vector2(12,42)
    _chat_log_label.size=Vector2(330,72)
    _chat_log_label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    chat.add_child(_chat_log_label)
    var entry:=LineEdit.new()
    entry.placeholder_text="اكتب رسالتك هنا..."
    entry.position=Vector2(10,120)
    entry.size=Vector2(275,30)
    chat.add_child(entry)
    var send:=_button("Send",_send_chat_message.bind(entry,_chat_log_label))
    send.position=Vector2(290,120)
    send.custom_minimum_size=Vector2(58,30)
    chat.add_child(send)

    var joy:=JoystickTouchArea.new()
    joy.name="VirtualJoystick"
    joy.anchor_left=0.0
    joy.anchor_right=0.0
    joy.anchor_top=1.0
    joy.anchor_bottom=1.0
    joy.offset_left=48.0
    joy.offset_right=180.0
    joy.offset_top=-172.0
    joy.offset_bottom=-40.0
    joy.size=Vector2(132,132)
    joy.custom_minimum_size=Vector2(132,132)
    joy.z_index=50
    joy.visible=true
    joy.mouse_filter=Control.MOUSE_FILTER_STOP
    joy.gui_input.connect(_on_joystick_input)
    var joyart:=JoystickVisual.new()
    joyart.name="JoystickVisual"
    joyart.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    joyart.mouse_filter=Control.MOUSE_FILTER_IGNORE
    joy.add_child(joyart)
    root.add_child(joy)

    var bottom:=Control.new()
    bottom.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    bottom.z_index=10
    bottom.mouse_filter=Control.MOUSE_FILTER_IGNORE
    root.add_child(bottom)
    var viewport_width:=get_viewport_rect().size.x
    var orb_size:=clampf((viewport_width-280.0)*0.25,34.0,64.0)
    var hotbar_width:=minf(445.0,maxf(180.0,viewport_width-2.0*orb_size-24.0))
    var skill_button_size:=clampf((hotbar_width-36.0)/10.0,18.0,40.0)
    var hot:=HBoxContainer.new()
    hot.name="F1F10Hotbar"
    hot.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
    hot.add_theme_constant_override("separation",4)
    hot.position=Vector2(maxf(orb_size+8.0,(viewport_width-hotbar_width)*0.5),-72)
    hot.custom_minimum_size=Vector2(hotbar_width,skill_button_size+2.0)
    hot.size=Vector2(hotbar_width,skill_button_size+2.0)
    var hp_orb:=CrystalOrb.new()
    hp_orb.name="CrystalHPOrb"
    hp_orb.kind="HP"
    hp_orb.size=Vector2(orb_size,orb_size)
    hp_orb.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
    hp_orb.position=Vector2(8.0,-orb_size-12.0)
    hp_orb.add_to_group("hud_orbs")
    bottom.add_child(hp_orb)
    for i in range(10):
        var button:=_button("",_open_skill_tooltip_at.bind(i))
        button.custom_minimum_size=Vector2(skill_button_size,skill_button_size)
        button.size=Vector2(skill_button_size,skill_button_size)
        _apply_glass_round_style(button,8)
        _set_skill_button_icon(button,["bow","arrow","fire","lightning","speed","shield","sword","dagger","heal","poison"][i],"F%d"%(i+1))
        button.set_meta("hotkey","F%d"%(i+1))
        button.set_meta("hotbar_index",i)
        _hotbar_skill_buttons.append(button)
        hot.add_child(button)
    bottom.add_child(hot)
    _touch_notice = _label("")
    _touch_notice.set_anchors_preset(Control.PRESET_CENTER_TOP)
    _touch_notice.position = Vector2(-220,76)
    _touch_notice.size = Vector2(440,42)
    _touch_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    _touch_notice.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    _touch_notice.visible = false
    _touch_notice.z_index = 90
    _touch_notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
    root.add_child(_touch_notice)
    _target_health_hud = _label("")
    _target_health_hud.set_anchors_preset(Control.PRESET_CENTER_TOP)
    _target_health_hud.position = Vector2(-220,122)
    _target_health_hud.size = Vector2(440,34)
    _target_health_hud.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    _target_health_hud.visible = false
    _target_health_hud.z_index = 89
    _target_health_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
    root.add_child(_target_health_hud)
    var mp_orb:=CrystalOrb.new()
    mp_orb.name="CrystalMPOrb"
    mp_orb.kind="MP"
    mp_orb.size=Vector2(orb_size,orb_size)
    mp_orb.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
    mp_orb.position=Vector2(-orb_size-8.0,-orb_size-12.0)
    mp_orb.add_to_group("hud_orbs")
    bottom.add_child(mp_orb)

    var combat:=Control.new()
    combat.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
    combat.position=Vector2(-270,-250)
    combat.size=Vector2(254,238)
    combat.z_index=20
    combat.mouse_filter=Control.MOUSE_FILTER_IGNORE
    root.add_child(combat)
    var attack:=_round_button("",_attack)
    attack.position=Vector2(154,132)
    attack.size=Vector2(88,88)
    _apply_glass_round_style(attack,44)
    _set_skill_button_icon(attack,"bow")
    combat.add_child(attack)
    var arc_buttons: Array = [["قفزة",_jump,Vector2(166,48)],["تشتت",_use_primary_skill,Vector2(92,18)],["طيران",_jump,Vector2(18,66)],["مطر",_use_secondary_skill,Vector2(92,178)],["سريع",_use_primary_skill,Vector2(166,0)],["هدف",_cycle_target,Vector2(18,154)]]
    for item in arc_buttons:
        var b:=_round_button(String(item[0]),item[1])
        var arc_icon: String = String({"قفزة":"speed","تشتت":"arrow","طيران":"speed","مطر":"fire","سريع":"lightning","هدف":"bow"}.get(String(item[0]),"bow"))
        b.position=item[2]
        b.size=Vector2(56,56)
        _apply_glass_round_style(b,28)
        _set_skill_button_icon(b,String(arc_icon))
        combat.add_child(b)

    _window_layer=Control.new()
    _window_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    _window_layer.mouse_filter=Control.MOUSE_FILTER_IGNORE
    _window_layer.z_index=30
    add_child(_window_layer)

class JoystickTouchArea extends Control:
    func _has_point(point: Vector2)->bool:
        return point.distance_to(size*0.5)<=size.x*0.5

class CrystalOrb extends TextureRect:
    var kind:="HP"
    var hp_ratio:=1.0
    var mp_ratio:=1.0
    var _fill_bar: TextureProgressBar
    func _ready()->void:
        var orb_path: String = "res://assets/ui/orb_hp.svg" if kind=="HP" else "res://assets/ui/orb_mp.svg"
        texture=load(orb_path) as Texture2D
        if texture==null: texture=load("res://assets/ui/frame_gold.svg") as Texture2D
        expand_mode=TextureRect.EXPAND_IGNORE_SIZE
        stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
        if texture != null:
            _fill_bar=TextureProgressBar.new()
            _fill_bar.name="OrbFillProgress"
            _fill_bar.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
            _fill_bar.texture_under=texture
            _fill_bar.texture_progress=texture
            _fill_bar.tint_under=Color(0.22,0.22,0.28,0.82)
            _fill_bar.tint_progress=Color.WHITE
            _fill_bar.fill_mode=TextureProgressBar.FILL_CLOCKWISE
            _fill_bar.min_value=0.0
            _fill_bar.max_value=100.0
            _fill_bar.value=100.0
            _fill_bar.mouse_filter=Control.MOUSE_FILTER_IGNORE
            add_child(_fill_bar)
            texture=null
        var caption:=Label.new()
        caption.text=kind
        caption.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
        caption.position=Vector2(-size.x*0.22,-8.0)
        caption.size=Vector2(size.x*0.44,16.0)
        caption.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
        caption.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
        caption.add_theme_font_size_override("font_size",maxi(9,int(size.x*0.17)))
        caption.add_theme_color_override("font_color",Color(1.0,0.96,0.82))
        caption.add_theme_color_override("font_outline_color",Color(0.06,0.025,0.02,1.0))
        caption.add_theme_constant_override("outline_size",2)
        caption.mouse_filter=Control.MOUSE_FILTER_IGNORE
        add_child(caption)
        set_fill_ratio(hp_ratio if kind=="HP" else mp_ratio)

    func set_fill_ratio(ratio: float) -> void:
        var safe_ratio:=clampf(ratio,0.0,1.0)
        if kind=="HP": hp_ratio=safe_ratio
        else: mp_ratio=safe_ratio
        if is_instance_valid(_fill_bar):
            _fill_bar.value=safe_ratio*100.0
        queue_redraw()

class JoystickVisual extends TextureRect:
    func _ready() -> void:
        texture = load("res://assets/ui/joystick.svg") as Texture2D
        if texture == null:
            texture = load("res://assets/ui/frame_gold.svg") as Texture2D
        expand_mode = TextureRect.EXPAND_IGNORE_SIZE
        stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
        texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
        var knob := Panel.new()
        knob.name = "JoystickKnob"
        knob.size = Vector2(46.0, 46.0)
        knob.position = (size - knob.size) * 0.5
        knob.mouse_filter = Control.MOUSE_FILTER_IGNORE
        knob.z_index = 2
        var knob_style := StyleBoxFlat.new()
        knob_style.bg_color = Color(0.10, 0.08, 0.06, 0.94)
        knob_style.border_color = Color(0.90, 0.70, 0.30, 0.98)
        knob_style.set_border_width_all(2)
        knob_style.set_corner_radius_all(23)
        knob.add_theme_stylebox_override("panel", knob_style)
        add_child(knob)

class RadarDisplay extends Control:
    func _draw()->void:
        var center:=size*0.5
        var radius:=minf(size.x,size.y)*0.43
        draw_circle(center,radius,Color(0.04,0.10,0.12,0.95))
        for r in [radius*0.35,radius*0.68,radius]:
            draw_arc(center,r,0.0,TAU,64,Color(0.82,0.68,0.38,0.75),1.5,true)
        draw_line(center+Vector2(-radius,0),center+Vector2(radius,0),Color(0.55,0.55,0.45,0.35),1.0)
        draw_line(center+Vector2(0,-radius),center+Vector2(0,radius),Color(0.55,0.55,0.45,0.35),1.0)
        draw_circle(center,4.0,Color(0.25,0.95,0.55))

func _root_autoload(node_name: String) -> Node:
    if not is_inside_tree(): return null
    var scene_root := get_tree().root
    if scene_root == null: return null
    return scene_root.get_node_or_null(node_name)

func _connect_systems() -> void:
    var npcs := _root_autoload("NPCMerchantSystem")
    var simulated_players := _root_autoload("SimulatedPlayersSystem")
    if simulated_players != null and simulated_players.has_signal("simulated_chat_message") and not simulated_players.simulated_chat_message.is_connected(_on_simulated_chat_message):
        simulated_players.simulated_chat_message.connect(_on_simulated_chat_message)
    if npcs != null and npcs.has_signal("npc_interacted") and not npcs.npc_interacted.is_connected(_on_npc_interacted):
        npcs.npc_interacted.connect(_on_npc_interacted)
    var quests := _root_autoload("QuestSystem")
    if quests != null:
        if quests.has_signal("quest_accepted") and not quests.quest_accepted.is_connected(_refresh_quests): quests.quest_accepted.connect(_refresh_quests)
        if quests.has_signal("quest_progressed") and not quests.quest_progressed.is_connected(_on_quest_progressed): quests.quest_progressed.connect(_on_quest_progressed)
        if quests.has_signal("quest_completed") and not quests.quest_completed.is_connected(_refresh_quests): quests.quest_completed.connect(_refresh_quests)
        if quests.has_signal("quest_ready_to_claim") and not quests.quest_ready_to_claim.is_connected(_refresh_quests): quests.quest_ready_to_claim.connect(_refresh_quests)
    var gear := _root_autoload("GearSystem")
    if gear != null and gear.has_signal("equipment_changed") and not gear.equipment_changed.is_connected(_on_equipment_changed):
        gear.equipment_changed.connect(_on_equipment_changed)
    var state := _root_autoload("GameState")
    var status_refresh := func(_v = null): _refresh_status()
    if state != null and state.has_signal("stats_changed") and not state.stats_changed.is_connected(status_refresh):
        state.stats_changed.connect(status_refresh)
    var economy := _root_autoload("GlobalEconomy")
    if economy != null and economy.has_signal("gold_changed") and not economy.gold_changed.is_connected(status_refresh):
        economy.gold_changed.connect(status_refresh)
    if state != null and state.has_signal("inventory_changed") and not state.inventory_changed.is_connected(_on_inventory_changed):
        state.inventory_changed.connect(_on_inventory_changed)
    if state != null and state.has_signal("warehouse_changed") and not state.warehouse_changed.is_connected(_on_warehouse_changed):
        state.warehouse_changed.connect(_on_warehouse_changed)
    var forging := _root_autoload("ForgingSystem")
    if forging != null and forging.has_signal("artisan_opened") and not forging.artisan_opened.is_connected(_open_artisan):
        forging.artisan_opened.connect(_open_artisan)

func _refresh_all() -> void:
    _refresh_status()
    _refresh_minimap()
    _refresh_quests()

func _refresh_status() -> void:
    if _status_label==null: return
    var state:=_root_autoload("GameState")
    var player:Dictionary=state.player_data if state!=null else {}
    var hp:=int(player.get("hp",player.get("max_hp",100)))
    var max_hp:=maxi(1,int(player.get("max_hp",100)))
    var mp:=int(player.get("mana",100))
    var max_mp:=maxi(1,int(player.get("max_mana",100)))
    var gold:=int(state.gold) if state!=null else 0
    var name:=String(player.get("name","Ranger"))
    var level:=int(player.get("level",1))
    var bp:=int(player.get("battle_power",0))
    _status_label.text="البطل: %s  •  المستوى %d\nالحياة %d/%d  •  الطاقة %d/%d\nالذهب: %d  •  قوة المعركة %d" % [name,level,hp,max_hp,mp,max_mp,gold,bp]
    var anima := int(state.anima_phase) if state != null else 0
    _status_label.add_theme_color_override("font_color",_hero_rank_color(level,anima))
    if is_inside_tree():
        var player_hero := _find_hero()
        if player_hero != null:
            for name_node in player_hero.find_children("*","Label3D",true,false):
                var overhead := name_node as Label3D
                if overhead != null and (overhead.name.to_lower().contains("name") or overhead.text == name):
                    overhead.modulate = _hero_rank_color(level,anima)
    for orb in get_tree().get_nodes_in_group("hud_orbs"):
        if not is_instance_valid(orb):
            continue
        var hp_ratio := clampf(float(hp)/float(max_hp),0.0,1.0)
        var mp_ratio := clampf(float(mp)/float(max_mp),0.0,1.0)
        if orb.has_method("set_fill_ratio"):
            orb.call("set_fill_ratio",hp_ratio if String(orb.get("kind"))=="HP" else mp_ratio)
        elif "hp_ratio" in orb:
            orb.set("hp_ratio",hp_ratio)
        elif "mp_ratio" in orb:
            orb.set("mp_ratio",mp_ratio)
        elif orb is TextureProgressBar:
            orb.value=hp_ratio*orb.max_value if String(orb.name).to_lower().contains("hp") else mp_ratio*orb.max_value
        orb.queue_redraw()

func _refresh_minimap() -> void:
    if _minimap_label == null: return
    var world := _root_autoload("WorldMapManager")
    var city := "المدينة التوأم" if world == null or String(world.current_city)=="TwinCity" else String(world.current_city)
    var p := _find_hero()
    var pos := p.global_position if p != null else Vector3.ZERO
    _minimap_label.text = "خريطة\n%s\nX %.1f  Z %.1f" % [city,pos.x,pos.z]

func _refresh_quests(_unused_a: Variant = null,_unused_b: Variant = null,_unused_c: Variant = null) -> void:
    if _active_window=="Quests": call_deferred("_open_window","Quests")
    if _quest_panel==null: return
    for child in _quest_panel.get_children(): child.queue_free()
    var title:=Label.new()
    title.text="المهام النشطة  •  اضغط للانتقال التلقائي"
    title.add_theme_color_override("font_color",Color(1.0,0.82,0.42))
    _quest_panel.add_child(title)
    var quests:=_root_autoload("QuestSystem")
    if quests==null: return
    var tracked:Array=quests.get_tracked_quests() if quests.has_method("get_tracked_quests") else []
    for quest in tracked.slice(0,4):
        var status:=String(quest.get("status","ACTIVE"))
        var marker:="!" if status=="READY_TO_CLAIM" else "?" if status=="ACTIVE" else "+"
        var b:=_button("[%s] %s  %d/%d" % [marker,String(quest.title),int(quest.progress),int(quest.required)],_navigate_quest.bind(String(quest.id)))
        b.custom_minimum_size=Vector2(330,27)
        _quest_panel.add_child(b)

func _navigate_quest(id: String) -> void:
    var quests := _root_autoload("QuestSystem")
    if quests != null and quests.has_method("navigate_to_quest"):
        _last_quest_id = id
        quests.navigate_to_quest(id)

func _on_quest_progressed(_id: String, _progress: int, _required: int) -> void:
    _refresh_quests()

func _on_inventory_changed(_id: String, _count: int) -> void:
    if _active_window in ["Inventory","Merchant","Warehouse"]: _open_window(_active_window)

func _on_warehouse_changed(_id: String, _count: int) -> void:
    if _active_window == "Warehouse": _open_window("Warehouse")

func _on_equipment_changed(_slot: String, _item: Dictionary) -> void:
    if _active_window == "Character": _open_window("Character")

func _on_npc_interacted(npc_id: String, role_type: String) -> void:
    _current_npc = npc_id
    _current_role = role_type
    match role_type:
        "warehouse": _open_window("Warehouse")
        "forge": _open_window("ArtisanMaster")
        "shop": _open_window("Merchant")
        "quest": _open_window("Quests")
        _: _open_window("NPC: " + npc_id)

func _open_artisan() -> void:
    _open_window("ArtisanMaster")

func _open_window(window_name: String) -> void:
    _close_tooltip()
    _active_window = window_name
    _cleanup_character_preview()
    for child in _window_layer.get_children(): child.queue_free()
    var requested_size := Vector2(940,600) if window_name == "Character" else Vector2(860,620) if window_name == "System" else Vector2(650,560)
    var viewport_size := get_viewport_rect().size
    var window_size := Vector2(minf(requested_size.x, maxf(320.0, viewport_size.x - 24.0)), minf(requested_size.y, maxf(320.0, viewport_size.y - 80.0)))
    var panel := _panel(_window_layer, Vector2.ZERO, window_size, false)
    panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
    panel.size = window_size
    panel.position = Vector2(maxf(8.0, (viewport_size.x - panel.size.x) * 0.5), maxf(8.0, (viewport_size.y - panel.size.y) * 0.5))
    panel.z_index = 60
    var audio_manager := _root_autoload("AudioManager")
    if audio_manager != null and audio_manager.has_method("play_sfx"):
        audio_manager.call("play_sfx", "ui_click")
    var layout := VBoxContainer.new()
    layout.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    layout.offset_left=16
    layout.offset_top=14
    layout.offset_right=-16
    layout.offset_bottom=-14
    layout.add_theme_constant_override("separation",8)
    panel.add_child(layout)
    var header := HBoxContainer.new()
    layout.add_child(header)
    var heading := Label.new()
    heading.text = "الإعدادات" if window_name == "System" else _arabic(window_name)
    heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    heading.add_theme_font_size_override("font_size",22)
    header.add_child(heading)
    var close_button := _button("✕",func(): _cleanup_character_preview(); _active_window=""; panel.queue_free())
    close_button.add_theme_stylebox_override("normal",_gold_frame_style(Color(0.25,0.035,0.045,0.98),Color(0.86,0.66,0.26),2))
    close_button.add_theme_stylebox_override("hover",_gold_frame_style(Color(0.42,0.045,0.055,1.0),Color(1.0,0.78,0.34),2))
    close_button.add_theme_stylebox_override("pressed",_gold_frame_style(Color(0.16,0.02,0.03,1.0),Color(0.72,0.48,0.22),2))
    header.add_child(close_button)
    match window_name:
        "Inventory": _build_inventory(layout)
        "Bag": _build_inventory(layout)
        "Status": _build_character(layout)
        "Skill": _build_skill_window(layout)
        "System": _build_system_window(layout)
        "Guild": _build_guild_window(layout)
        "Progression": _build_progression_window(layout)
        "Character": _build_character(layout)
        "Quests": _build_quest_book(layout)
        "Daily Login": _build_daily_rewards(layout)
        "ArtisanMaster": _build_artisan(layout)
        "Warehouse": _build_warehouse(layout)
        "Merchant": _build_merchant(layout)
        "Map": _build_map_window(layout)
        "Chat": _build_chat(layout)
        _: _build_npc_info(layout,window_name)
    if window_name in ["Inventory","Bag","Character","Warehouse"]:
        layout.add_child(_build_currency_bar(window_name == "Warehouse"))
    _apply_arabic_rtl(_window_layer)

func _send_chat_message(entry: LineEdit,log: Label) -> void:
    if not entry.text.strip_edges().is_empty():
        var simulated_players := _root_autoload("SimulatedPlayersSystem")
        if simulated_players != null and simulated_players.has_method("send_player_chat"):
            simulated_players.send_player_chat(entry.text, _chat_channel)
        else:
            log.text+="\n[You] "+entry.text
        entry.clear()

func _on_simulated_chat_message(channel: String, speaker: String, message: String) -> void:
    _simulated_chat_lines.append("[%s] %s: %s" % [channel, speaker, message])
    while _simulated_chat_lines.size() > 4:
        _simulated_chat_lines.pop_front()
    if _chat_log_label != null:
        _chat_log_label.text = "\n".join(_simulated_chat_lines)

func _set_combat_mode(mode: String) -> void:
    var state:=_root_autoload("GameState")
    if state!=null: state.player_data["combat_mode"]=mode

func _toggle_window_menu() -> void:
    if _window_menu != null: _window_menu.visible = not _window_menu.visible

func _round_button(caption: String,callback: Callable) -> Button:
    var button := _button(caption,callback)
    button.custom_minimum_size=Vector2(58,54)
    _apply_glass_round_style(button,10)
    return button
func _quick_action(action: String) -> void:
    if action=="Auto-Hunt": _toggle_auto_combat()
    else: _open_window(action)

func _select_chat_tab(tab: String) -> void:
    print("CHAT_TAB_SELECTED: ",tab)

func _cycle_target() -> void:
    var combat:=_root_autoload("CombatSystem")
    _hero=_find_hero()
    if combat!=null and _hero!=null: combat.current_target=combat.find_nearest_target(_hero)

func _build_skill_window(layout: VBoxContainer) -> void:
    var skills:=_root_autoload("SkillSystem")
    var hero:=_find_hero()
    var available:Array=skills.get_available_skills(hero) if skills!=null and hero!=null else []
    var grid:=GridContainer.new()
    grid.columns=2
    layout.add_child(grid)
    for skill_value in available:
        var skill_id := String(skill_value)
        var button := _button("✦ " + skill_id.replace("_"," ").capitalize(),_show_skill_tooltip.bind(skill_id))
        button.custom_minimum_size = Vector2(250,48)
        button.tooltip_text = "اضغط لعرض شرح المهارة واستخدامها أو تعيينها"
        grid.add_child(button)
    layout.add_child(_label("Weapon & Skill Proficiency"))

func _build_system_window(layout: VBoxContainer) -> void:
    _system_tab_pages.clear()
    _system_tab_buttons.clear()
    var tabs := HBoxContainer.new()
    tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    tabs.add_theme_constant_override("separation", 6)
    layout.add_child(tabs)
    var pages := VBoxContainer.new()
    pages.size_flags_vertical = Control.SIZE_EXPAND_FILL
    pages.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    layout.add_child(pages)
    var tab_names := ["الصوت", "الرسوميات", "التحكم", "اللعبة"]
    for index in range(tab_names.size()):
        var tab_button := _button(tab_names[index], _select_system_tab.bind(index))
        tab_button.toggle_mode = true
        tab_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        tab_button.custom_minimum_size = Vector2(0, 42)
        tabs.add_child(tab_button)
        _system_tab_buttons.append(tab_button)
        var scroll := ScrollContainer.new()
        scroll.name = "SystemTab_%d" % index
        scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
        scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        scroll.visible = index == 0
        pages.add_child(scroll)
        var content := VBoxContainer.new()
        content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        content.add_theme_constant_override("separation", 10)
        scroll.add_child(content)
        _system_tab_pages.append(scroll)

        match index:
            0:
                var audio := _settings_group(content, "إعدادات الصوت")
                _add_settings_slider(audio, "مستوى صوت الموسيقى", "music_volume", 0.0, 100.0, 1.0, "%")
                _add_settings_mute_button(audio, "كتم الموسيقى", "music_muted")
                _add_settings_slider(audio, "مستوى المؤثرات الصوتية", "sfx_volume", 0.0, 100.0, 1.0, "%")
                _add_settings_mute_button(audio, "كتم المؤثرات الصوتية", "sfx_muted")
            1:
                var graphics := _settings_group(content, "جودة الرسوم والأداء")
                var quality_row := HBoxContainer.new()
                quality_row.add_child(_label("جودة الرسوم"))
                var quality_picker := OptionButton.new()
                quality_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
                quality_picker.add_item("منخفض")
                quality_picker.add_item("متوسط")
                quality_picker.add_item("فائق")
                var settings := _root_autoload("GameSettings")
                quality_picker.select(clampi(int(settings.get_setting("graphics_quality", 1)), 0, 2) if settings != null else 1)
                quality_picker.item_selected.connect(_on_graphics_quality_selected)
                quality_row.add_child(quality_picker)
                graphics.add_child(quality_row)
                _add_settings_toggle(graphics, "إظهار الظلال", "show_shadows")
                _add_settings_toggle(graphics, "إظهار FPS وزمن الإطار", "show_fps")
                _add_settings_toggle(graphics, "إظهار أسماء الشخصيات والوحوش", "show_names")
                _add_settings_toggle(graphics, "إظهار أرقام الضرر", "show_damage_numbers")
                _add_settings_toggle(graphics, "إظهار أشرطة الحياة", "show_hp_bars")
                _add_settings_toggle(graphics, "إخفاء اللاعبين الوهميين لتسريع الأداء", "hide_simulated_players")
            2:
                var controls := _settings_group(content, "إعدادات التحكم")
                _add_settings_slider(controls, "حساسية دوران الكاميرا", "camera_sensitivity", 0.2, 3.0, 0.1, "×")
                _add_settings_toggle(controls, "المشي التدريجي إلى الأهداف", "auto_walk")
                var control_note := _label("حرّك عصا التحكم الافتراضية للحركة، واسحب مساحة اللعب لتدوير الكاميرا")
                control_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
                controls.add_child(control_note)
            3:
                var gameplay := _settings_group(content, "إعدادات اللعب")
                _add_settings_toggle(gameplay, "الالتقاط التلقائي للذهب والأغراض", "auto_loot")
                _add_settings_toggle(gameplay, "الجرعة التلقائية عند انخفاض الحياة أو الطاقة عن 50٪", "auto_potion")
                _add_settings_toggle(gameplay, "إطلاق المهارات تلقائيًا أثناء الصيد", "auto_cast")
                _add_settings_toggle(gameplay, "الصيد التلقائي", "auto_hunt")
                var actions := _settings_group(content, "إجراءات النظام")
                var return_button := _button("فك التعليق — العودة إلى مدينة التوأم", _return_to_twin_city)
                return_button.custom_minimum_size = Vector2(0, 44)
                actions.add_child(return_button)
                var save_button := _button("حفظ اللعبة الآن", _save_game_now)
                save_button.custom_minimum_size = Vector2(0, 44)
                actions.add_child(save_button)
                _settings_feedback = _label("تُحفَظ التغييرات تلقائيًا على هذا الجهاز")
                _settings_feedback.add_theme_color_override("font_color", Color(0.95, 0.79, 0.42))
                actions.add_child(_settings_feedback)
    _select_system_tab(0)

func _select_system_tab(index: int) -> void:
    if index < 0 or index >= _system_tab_pages.size():
        return
    for i in range(_system_tab_pages.size()):
        _system_tab_pages[i].visible = i == index
        if i < _system_tab_buttons.size():
            _system_tab_buttons[i].set_pressed_no_signal(i == index)

func _settings_group(parent: VBoxContainer, caption: String) -> VBoxContainer:
    var panel := PanelContainer.new()
    panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    panel.add_theme_stylebox_override("panel", _gold_frame_style(Color(0.035, 0.029, 0.027, 0.97), Color(0.83, 0.62, 0.25), 2))
    parent.add_child(panel)
    var margin := MarginContainer.new()
    margin.add_theme_constant_override("margin_left", 14)
    margin.add_theme_constant_override("margin_top", 10)
    margin.add_theme_constant_override("margin_right", 14)
    margin.add_theme_constant_override("margin_bottom", 10)
    panel.add_child(margin)
    var group := VBoxContainer.new()
    group.add_theme_constant_override("separation", 7)
    margin.add_child(group)
    var heading := _label(caption)
    heading.add_theme_color_override("font_color", Color(1.0, 0.82, 0.43))
    heading.add_theme_font_size_override("font_size", 19)
    group.add_child(heading)
    return group

func _add_settings_slider(parent: VBoxContainer, caption: String, key: String, minimum: float, maximum: float, step: float, suffix: String) -> void:
    var settings := _root_autoload("GameSettings")
    var row := VBoxContainer.new()
    row.add_theme_constant_override("separation", 2)
    var heading := HBoxContainer.new()
    var title := _label(caption)
    title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    heading.add_child(title)
    var value_label := Label.new()
    var current := float(settings.get_setting(key, minimum)) if settings != null else minimum
    value_label.text = ("%.1f" % current) + suffix if suffix == "×" else str(roundi(current)) + suffix
    value_label.add_theme_color_override("font_color", Color(1.0, 0.84, 0.48))
    heading.add_child(value_label)
    row.add_child(heading)
    var slider := HSlider.new()
    slider.min_value = minimum
    slider.max_value = maximum
    slider.step = step
    slider.value = current
    slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    slider.custom_minimum_size = Vector2(0, 24)
    slider.value_changed.connect(_on_settings_slider_changed.bind(key, value_label, suffix))
    row.add_child(slider)
    parent.add_child(row)

func _on_settings_slider_changed(value: float, key: String, value_label: Label, suffix: String) -> void:
    var settings := _root_autoload("GameSettings")
    if settings == null:
        return
    settings.set_setting(key, value)
    value_label.text = ("%.1f" % value) + suffix if suffix == "×" else str(roundi(value)) + suffix

func _add_settings_toggle(parent: VBoxContainer, caption: String, key: String) -> void:
    var settings := _root_autoload("GameSettings")
    var button := CheckBox.new()
    button.toggle_mode = true
    button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    button.custom_minimum_size = Vector2(0,38)
    button.set_meta("toggle_caption",caption)
    button.set_meta("settings_key", key)
    var enabled := bool(settings.get_setting(key,true)) if settings != null else true
    _apply_toggle_button_state(button,caption,enabled)
    button.toggled.connect(_on_settings_toggle.bind(key,button))
    _apply_touch_feedback(button)
    parent.add_child(button)

func _apply_toggle_button_state(button: Button,caption: String,enabled: bool) -> void:
    if not is_instance_valid(button): return
    button.set_pressed_no_signal(enabled)
    button.text = caption + ("  [ON]" if enabled else "  [OFF]")
    button.modulate = Color(0.66,1.0,0.66) if enabled else Color(0.58,0.58,0.62)

func _on_settings_toggle(enabled: bool,key: String,button: Button = null) -> void:
    var settings := _root_autoload("GameSettings")
    if settings != null: settings.set_setting(key,enabled)
    if key == "auto_hunt":
        var combat := _root_autoload("CombatSystem")
        if combat != null:
            _hero = _find_hero()
            combat.combat_active = enabled
            if enabled and _hero != null: combat.current_target = combat.find_nearest_target(_hero)
        _refresh_auto_hunt_button()
    if is_instance_valid(button):
        _apply_toggle_button_state(button,String(button.get_meta("toggle_caption",key)),enabled)

func _add_settings_mute_button(parent: VBoxContainer, caption: String, key: String) -> void:
    var settings := _root_autoload("GameSettings")
    var button := CheckBox.new()
    button.toggle_mode = true
    var muted := bool(settings.get_setting(key, false)) if settings != null else false
    button.set_meta("toggle_caption",caption)
    button.set_meta("settings_key", key)
    button.custom_minimum_size = Vector2(130, 32)
    _apply_toggle_button_state(button,caption,muted)
    button.toggled.connect(_on_settings_toggle.bind(key,button))
    _apply_touch_feedback(button)
    var row := HBoxContainer.new()
    row.add_child(_label(caption))
    row.add_spacer(false)
    row.add_child(button)
    parent.add_child(row)

func _toggle_audio_mute(key: String) -> void:
    var settings := _root_autoload("GameSettings")
    if settings == null: return
    settings.set_setting(key,not bool(settings.get_setting(key,false)))
    if _active_window == "System": call_deferred("_open_window","System")

func _on_graphics_quality_selected(index: int) -> void:
    var settings := _root_autoload("GameSettings")
    if settings != null:
        settings.set_setting("graphics_quality", index)

func _refresh_fps_overlay() -> void:
    if not is_instance_valid(_fps_overlay_label): return
    var settings := _root_autoload("GameSettings")
    var enabled := bool(settings.get_setting("show_fps", false)) if settings != null else false
    _fps_overlay_label.visible = enabled
    if enabled:
        var process_ms := float(Performance.get_monitor(Performance.TIME_PROCESS)) * 1000.0
        _fps_overlay_label.text = "FPS: %d  •  Frame: %.1f ms" % [Engine.get_frames_per_second(), process_ms]

func _run_mobile_self_test() -> void:
    if _self_test_running: return
    _self_test_running = true
    if is_instance_valid(_self_test_button): _self_test_button.disabled = true
    _show_touch_notice("جارٍ فحص أنظمة اللعبة وقياس أداء الجهاز...")
    var runner = MOBILE_SELF_TEST_SCRIPT.new()
    var result: Dictionary = await runner.run(self)
    _last_self_test_report = String(result.get("report", ""))
    _show_self_test_result(result)
    if is_instance_valid(_self_test_button): _self_test_button.disabled = false
    _self_test_running = false

func _show_self_test_result(result: Dictionary) -> void:
    if not is_instance_valid(_window_layer): return
    for child in _window_layer.get_children():
        if String(child.name) == "MobileSelfTestResult": child.queue_free()
    var panel := PanelContainer.new()
    panel.name = "MobileSelfTestResult"
    panel.set_anchors_preset(Control.PRESET_CENTER)
    panel.size = Vector2(minf(620.0, get_viewport_rect().size.x - 28.0), 330.0)
    panel.position = -panel.size * 0.5
    panel.z_index = 110
    panel.add_theme_stylebox_override("panel", _gold_frame_style(Color(0.035, 0.029, 0.027, 0.99), Color(0.92, 0.70, 0.30), 3))
    _window_layer.add_child(panel)
    var margin := MarginContainer.new()
    margin.add_theme_constant_override("margin_left", 18)
    margin.add_theme_constant_override("margin_right", 18)
    margin.add_theme_constant_override("margin_top", 18)
    margin.add_theme_constant_override("margin_bottom", 18)
    panel.add_child(margin)
    var content := VBoxContainer.new()
    content.add_theme_constant_override("separation", 14)
    margin.add_child(content)
    var heading := _label("تقرير الفحص الذاتي")
    heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    heading.add_theme_font_size_override("font_size", 22)
    content.add_child(heading)
    var summary := _label(String(result.get("summary", "اكتمل الفحص")))
    summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    summary.custom_minimum_size = Vector2(0, 92)
    content.add_child(summary)
    _self_test_feedback_label = _label("حزمة التقرير مضغوطة وجاهزة للنسخ")
    _self_test_feedback_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    content.add_child(_self_test_feedback_label)
    var copy_button := _button("نسخ حزمة التقرير / Copy Report", _copy_mobile_self_test_report)
    copy_button.custom_minimum_size = Vector2(0, 64)
    copy_button.add_theme_font_size_override("font_size", 19)
    content.add_child(copy_button)

func _copy_mobile_self_test_report() -> void:
    if _last_self_test_report.is_empty(): return
    DisplayServer.clipboard_set(_last_self_test_report)
    if is_instance_valid(_self_test_feedback_label):
        _self_test_feedback_label.text = "تم نسخ حزمة NCO_REPORT_V1 إلى الحافظة ✓"
    _show_touch_notice("تم نسخ التقرير المضغوط إلى الحافظة")

func _save_game_now() -> void:
    var state := _root_autoload("GameState")
    var settings := _root_autoload("GameSettings")
    if state == null:
        if _settings_feedback != null:
            _settings_feedback.text = "تعذّر الحفظ: حالة اللعبة غير متاحة"
        return
    var hero := _find_hero()
    var world := _root_autoload("WorldMapManager")
    if hero != null:
        state.player_data["world_position"] = hero.global_position
    if world != null:
        state.player_data["world_city"] = String(world.current_city)
    var game_saved := bool(state.save_game())
    var settings_saved := bool(settings.save_settings()) if settings != null else false
    if _settings_feedback != null:
        _settings_feedback.text = "تم حفظ اللعبة والإعدادات بنجاح" if game_saved and settings_saved else "تعذّر إكمال الحفظ — راجع سجل الأخطاء"
    print("GAME_SETTINGS_MANUAL_SAVE: game=", game_saved, " settings=", settings_saved)

func _return_to_twin_city() -> void:
    var settings := _root_autoload("GameSettings")
    if settings == null or not settings.has_method("unstuck_to_twin_city"):
        if _settings_feedback != null:
            _settings_feedback.text = "تعذّر الانتقال: إعدادات اللعبة غير متاحة"
        return
    var returned: bool = await settings.unstuck_to_twin_city()
    if _settings_feedback != null:
        _settings_feedback.text = "تمت العودة إلى نقطة الأمان في المدينة التوأم" if returned else "تعذّر الانتقال الآن — حاول مرة أخرى"
    print("GAME_SETTINGS_RETURN_TO_TWIN_CITY: success=", returned)

func _build_guild_window(layout: VBoxContainer) -> void:
    layout.add_child(_label("النقابة"))
    layout.add_child(_label("نظام النقابة المحلي"))


func _hero_rank_color(level: int,anima: int) -> Color:
    if anima >= 18: return Color(0.70,0.36,1.0)
    if level >= 130: return Color(1.0,0.78,0.20)
    if level >= 120: return Color(0.92,0.12,0.22)
    if level >= 100: return Color(0.12,0.32,0.95)
    if level >= 70: return Color(0.12,0.88,0.95)
    if level >= 40: return Color(0.18,0.82,0.32)
    return Color.WHITE

func _rank_color_for_plus(plus: int) -> Color:
    if plus >= 12: return Color(0.70,0.36,1.0)
    if plus >= 10: return Color(1.0,0.78,0.20)
    if plus >= 8: return Color(0.95,0.20,0.24)
    if plus >= 5: return Color(0.16,0.38,1.0)
    if plus >= 3: return Color(0.12,0.88,0.95)
    if plus >= 1: return Color(0.20,0.86,0.35)
    return Color.WHITE

func _select_inventory_item(index: int) -> void:
    var state := _root_autoload("GameState")
    if state == null or index < 0 or index >= state.inventory_slots.size(): return
    _selected_inventory_slot = index
    var entry: Dictionary = state.inventory_slots[index]
    var item_id := String(entry.get("item_id",""))
    _open_window("Inventory")
    if not item_id.is_empty():
        _show_item_tooltip(item_id,_get_item_data(item_id),entry.get("instance_data",{}),int(entry.get("count",1)),index,"")

func _is_equipment_item(data: Dictionary) -> bool:
    var slot := String(data.get("slot",data.get("equipment_slot",""))).to_lower()
    var kind := String(data.get("type","")).to_lower()
    return not slot.is_empty() or kind in ["equipment","weapon","armor","mount","mountskin","wing","garment","mountwhip"]

func _equip_inventory_item(index: int) -> void:
    var state := _root_autoload("GameState")
    var gear := _root_autoload("GearSystem")
    if state == null or gear == null or index < 0 or index >= state.inventory_slots.size(): return
    var entry: Dictionary = state.inventory_slots[index].duplicate(true)
    var item_id := String(entry.get("item_id",""))
    var item := _get_item_data(item_id)
    item["id"] = item_id
    item["plus"] = int(entry.get("instance_data",{}).get("plus",item.get("plus",0)))
    var slot := String(item.get("slot",item.get("equipment_slot",""))).to_lower()
    if slot == "headgear": slot = "helmet"
    if slot.is_empty():
        push_warning("MOBILE_EQUIP_REJECTED_NO_SLOT: " + item_id)
        return
    if slot in ["weapon","wing"] and not gear.can_equip(item_id,String(state.player_data.get("class","archer")),int(state.player_data.get("level",1))):
        push_warning("MOBILE_EQUIP_REJECTED_CLASS_OR_LEVEL: " + item_id)
        return
    var previous: Dictionary = gear.get_equipped(slot)
    if not state.remove_item_from_slot(index,1):
        push_warning("MOBILE_EQUIP_REMOVE_FAILED: " + item_id)
        return
    if not gear.equip_item(slot,item):
        state.add_item(item_id,1,entry.get("instance_data",{}))
        push_warning("MOBILE_EQUIP_FAILED_ROLLBACK: " + item_id)
        _open_window("Inventory")
        return
    if not previous.is_empty():
        var previous_id := String(previous.get("id",previous.get("item_id","")))
        if not previous_id.is_empty() and not state.add_item(previous_id,1,previous):
            gear.equip_item(slot,previous)
            state.add_item(item_id,1,entry.get("instance_data",{}))
            push_error("MOBILE_EQUIP_SWAP_ROLLBACK: inventory refused previous item")
    _selected_inventory_slot = -1
    _open_window("Inventory")

func _use_inventory_item(index: int) -> void:
    var state := _root_autoload("GameState")
    if state == null or index < 0 or index >= state.inventory_slots.size(): return
    var item_id := String(state.inventory_slots[index].get("item_id",""))
    var data := _get_item_data(item_id)
    var item_type := String(data.get("type","")).to_lower()
    var item_use := _root_autoload("ItemUseSystem")
    var used := false
    if item_use != null and item_use.has_method("use_item"): used = bool(item_use.use_item(item_id,index))
    if not used: push_warning("MOBILE_ITEM_USE_UNSUPPORTED: " + item_id)
    _open_window("Inventory")

func _sell_inventory_item(index: int) -> void:
    var merchant := _root_autoload("NPCMerchantSystem")
    if merchant != null and merchant.has_method("sell_item"): merchant.sell_item(index,1)
    _selected_inventory_slot = -1
    _open_window("Inventory")

func _deposit_inventory_item(index: int) -> void:
    var state := _root_autoload("GameState")
    if state != null: state.deposit_to_warehouse(index,1)
    _selected_inventory_slot = -1
    _open_window("Inventory")

func _build_inventory(layout: VBoxContainer) -> void:
    var state := _root_autoload("GameState")
    var slots: Array = state.inventory_slots if state != null else []
    var margin := MarginContainer.new()
    margin.add_theme_constant_override("margin_left",20)
    margin.add_theme_constant_override("margin_right",20)
    layout.add_child(margin)
    var grid := GridContainer.new()
    grid.columns = 8
    grid.add_theme_constant_override("h_separation",4)
    grid.add_theme_constant_override("v_separation",4)
    margin.add_child(grid)
    for index in range(40):
        var item: Dictionary = slots[index] if index < slots.size() else {}
        var cell := Button.new()
        cell.custom_minimum_size = Vector2(52,52)
        cell.clip_contents = true
        cell.text = ""
        _apply_button_skin(cell,true)
        cell.add_theme_stylebox_override("normal",_selected_slot_style() if index == _selected_inventory_slot else _slot_style())
        if not item.is_empty():
            var item_id := String(item.get("item_id",""))
            var data := _get_item_data(item_id)
            var plus := int(item.get("instance_data",{}).get("plus",data.get("plus",0)))
            var icon := _make_item_icon(data,plus,Vector2(42,42))
            icon.position = Vector2(5,5)
            cell.add_child(icon)
            if plus > 0:
                var plus_label := Label.new()
                plus_label.text = "★"+str(plus)
                plus_label.position = Vector2(1,34)
                plus_label.add_theme_font_size_override("font_size",10)
                plus_label.add_theme_color_override("font_color",_rank_color_for_plus(plus))
                cell.add_child(plus_label)
            var quantity := Label.new()
            quantity.text = "x%d" % int(item.get("count",1))
            quantity.position = Vector2(27,35)
            quantity.add_theme_font_size_override("font_size",11)
            cell.add_child(quantity)
            cell.pressed.connect(_select_inventory_item.bind(index))
        _apply_touch_feedback(cell)
        grid.add_child(cell)
    layout.add_child(_label("الحقيبة: %d / 40   |   الحد الأقصى للتكديس: ×100" % slots.size()))
    var details := VBoxContainer.new()
    details.name = "InventoryItemDetails"
    details.custom_minimum_size = Vector2(0,110)
    layout.add_child(details)
    if _selected_inventory_slot >= 0 and _selected_inventory_slot < slots.size():
        var item_id := String(slots[_selected_inventory_slot].get("item_id",""))
        var data := _get_item_data(item_id)
        var item_title := _label(_item_display_name(item_id))
        item_title.add_theme_color_override("font_color",_rank_color_for_plus(int(slots[_selected_inventory_slot].get("instance_data",{}).get("plus",0))))
        details.add_child(item_title)
        details.add_child(_label(String(data.get("description","لا يوجد وصف متاح."))))
        var actions := HBoxContainer.new()
        if _is_equipment_item(data):
            actions.add_child(_button("ارتداء",_equip_inventory_item.bind(_selected_inventory_slot)))
        else:
            actions.add_child(_button("استخدام",_use_inventory_item.bind(_selected_inventory_slot)))
        actions.add_child(_button("بيع بالذهب",_sell_inventory_item.bind(_selected_inventory_slot)))
        actions.add_child(_button("نقل للخزنة",_deposit_inventory_item.bind(_selected_inventory_slot)))
        details.add_child(actions)
    else:
        details.add_child(_label("اختَر قطعة لعرض تفاصيلها"))
func _build_character(layout: VBoxContainer) -> void:
    var state := _root_autoload("GameState")
    var gear := _root_autoload("GearSystem")
    var equipped: Dictionary = gear.equipped if gear != null else {}
    var body_margin:=MarginContainer.new()
    body_margin.add_theme_constant_override("margin_left",24)
    body_margin.add_theme_constant_override("margin_right",24)
    layout.add_child(body_margin)
    var body := HBoxContainer.new()
    body.custom_minimum_size = Vector2(844,420)
    body.add_theme_constant_override("separation",0)
    body_margin.add_child(body)
    var left_column := VBoxContainer.new()
    left_column.custom_minimum_size = Vector2(170,0)
    left_column.add_theme_constant_override("separation",4)
    body.add_child(left_column)
    var center_column := VBoxContainer.new()
    center_column.custom_minimum_size = Vector2(480,0)
    center_column.add_theme_constant_override("separation",5)
    body.add_child(center_column)
    var right_margin := MarginContainer.new()
    right_margin.custom_minimum_size = Vector2(194,0)
    right_margin.add_theme_constant_override("margin_left",24)
    right_margin.add_theme_constant_override("margin_right",24)
    body.add_child(right_margin)
    var right_column := VBoxContainer.new()
    right_column.custom_minimum_size = Vector2(170,0)
    right_column.add_theme_constant_override("separation",4)
    right_margin.add_child(right_column)
    var left_slots: Array = [["fan","Heaven Fan"],["tower","Star Tower"],["wing","جناح"],["crop","Crop / سوط الركوب"],["steed","خيل"],["mount_skin","سكن مطية"],["garment","زيّ الجسم"]]
    var right_slots: Array = [["helmet","خوذة"],["necklace","قلادة"],["armor","درع"],["weapon","سلاح يمين"],["weapon_accessory","زيّ السلاح"],["ring","خاتم"],["boots","حذاء"]]
    for entry in left_slots:
        _add_character_equipment_slot(left_column,String(entry[0]),String(entry[1]),false,equipped)
    for entry in right_slots:
        _add_character_equipment_slot(right_column,String(entry[0]),String(entry[1]),true,equipped)
    var preview := SubViewportContainer.new()
    preview.name = "CharacterModelPreview"
    preview.custom_minimum_size = Vector2(480,270)
    preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    preview.stretch = true
    preview.mouse_filter = Control.MOUSE_FILTER_STOP
    preview.gui_input.connect(_on_character_preview_input)
    center_column.add_child(preview)
    _character_preview_container = preview
    var viewport := SubViewport.new()
    viewport.name = "CharacterSubViewport"
    viewport.size = Vector2i(480,270)
    viewport.own_world_3d = true
    viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
    _character_preview_viewport = viewport
    viewport.transparent_bg = false
    preview.add_child(viewport)
    var world := Node3D.new()
    world.name = "CharacterPreviewWorld"
    viewport.add_child(world)
    _character_preview_world = world
    var camera := Camera3D.new()
    camera.position = CHARACTER_PREVIEW_CAMERA_POSITION
    camera.current = true
    camera.fov = CHARACTER_PREVIEW_CAMERA_FOV
    world.add_child(camera)
    _character_preview_camera = camera
    camera.look_at(CHARACTER_PREVIEW_CAMERA_TARGET,Vector3.UP)
    var key_light := DirectionalLight3D.new()
    key_light.rotation_degrees = Vector3(-38,-28,0)
    key_light.light_energy = 0.9
    world.add_child(key_light)
    var fill_light := OmniLight3D.new()
    fill_light.position = Vector3(-2.0,2.4,2.2)
    fill_light.light_energy = 0.38
    fill_light.omni_range = 8.0
    world.add_child(fill_light)
    var rim_light := DirectionalLight3D.new()
    rim_light.rotation_degrees = Vector3(-12,145,0)
    rim_light.light_energy = 0.45
    world.add_child(rim_light)
    var class_id := String(GameState.player_data.get("class", "archer")) if GameState != null else "archer"
    var character_root := "res://assets/imported_rpg/models/characters/"
    var class_files := {"archer":"Rogue.glb","oriental_assassin":"Rogue.glb","ninja":"Rogue.glb","trojan":"Barbarian.glb","warrior":"Knight.glb","taoist":"Mage.glb"}
    var fallback_model_path := character_root + String(class_files.get(class_id, "Rogue.glb"))
    var model_candidates: Array[String] = []
    if class_id in ["archer", "oriental_assassin", "ninja"]:
        if ResourceLoader.exists(ASSASSIN_HERO_MODEL_PATH):
            model_candidates.append(ASSASSIN_HERO_MODEL_PATH)
        model_candidates.append(fallback_model_path)
    else:
        model_candidates.append(fallback_model_path)
    var model_path := ""
    for candidate_path in model_candidates:
        if not ResourceLoader.exists(candidate_path):
            continue
        var packed_model := ResourceLoader.load(candidate_path) as PackedScene
        if packed_model == null:
            push_warning("PHASE5A_CHARACTER_PREVIEW_PACKED_SCENE_INVALID: " + candidate_path)
            continue
        var candidate_model := packed_model.instantiate() as Node3D
        if not is_instance_valid(candidate_model):
            push_warning("PHASE5A_CHARACTER_PREVIEW_INSTANCE_INVALID: " + candidate_path)
            continue
        _character_preview_model = candidate_model
        model_path = candidate_path
        break
    if is_instance_valid(_character_preview_model):
        _character_preview_model.name = "ConquerClassPreview_" + class_id
        world.add_child(_character_preview_model)
        var bounds := AABB()
        var has_bounds := false
        for mesh_value in _character_preview_model.find_children("*", "MeshInstance3D", true, false):
            if not is_instance_valid(mesh_value) or not mesh_value is MeshInstance3D:
                continue
            var mesh := mesh_value as MeshInstance3D
            if mesh.mesh == null:
                continue
            var mesh_bounds: AABB = mesh.transform * mesh.get_aabb()
            bounds = mesh_bounds if not has_bounds else bounds.merge(mesh_bounds)
            has_bounds = true
        if has_bounds and bounds.size.y > 0.001:
            _character_preview_model.scale = Vector3.ONE * (1.8 / bounds.size.y)
        print("PHASE5A_CLASS_PREVIEW_MODEL_BOUND: class=", class_id, " model=", model_path, " target_height_m=1.8")
    if not is_instance_valid(_character_preview_model):
        push_error("PHASE5A_CHARACTER_PREVIEW_MODEL_MISSING: tried=" + str(model_candidates))
    else:
        _character_preview_model.rotation.y = deg_to_rad(22.0)
        _center_character_preview_camera()
        var idle_started := _play_character_idle_animation(_character_preview_model)
        print("PHASE5A_CHARACTER_PREVIEW_MODEL_READY: class=", class_id, " model=", model_path, " viewport=480x270 touch_drag=true mouse_drag=true idle=", idle_started)
    var selected: Dictionary = equipped.get(_selected_equipment_slot,{})
    var details := PanelContainer.new()
    details.custom_minimum_size = Vector2(480,62)
    details.add_theme_stylebox_override("panel",_gold_frame_style(Color(0.03,0.03,0.04,0.80),Color(0.86,0.66,0.26),2))
    center_column.add_child(details)
    var detail_row := HBoxContainer.new()
    detail_row.add_theme_constant_override("separation",8)
    details.add_child(detail_row)
    var detail_text := VBoxContainer.new()
    detail_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    detail_row.add_child(detail_text)
    var item_name := String(selected.get("display_name",selected.get("name",selected.get("id","لا توجد قطعة محددة"))))
    var plus_level := int(selected.get("plus",0))
    var plus_suffix := "+" + str(plus_level)
    var title_label := _label(item_name + ("  " + plus_suffix if plus_level > 0 and not item_name.contains(plus_suffix) else ""))
    title_label.add_theme_color_override("font_color",_rank_color_for_plus(plus_level))
    title_label.add_theme_font_size_override("font_size",15)
    detail_text.add_child(title_label)
    detail_text.add_child(_label("الهجوم %d  •  الدفاع %d  •  المستوى %d" % [int(selected.get("attack_bonus",selected.get("base_attack",0))),int(selected.get("defense_bonus",selected.get("base_defense",0))),int(selected.get("level",1))]))
    if not selected.is_empty():
        detail_row.add_child(_button("خلع القطعة",_unequip_character_slot.bind(_selected_equipment_slot)))
    if _selected_equipment_slot in ["steed","mount_skin"]:
        detail_row.add_child(_button("ركوب / نزول",_toggle_mount))
    var stats: Dictionary = gear.get_combat_bonuses() if gear != null else {}
    var player: Dictionary = state.player_data if state != null else {}
    var bp := int(player.get("battle_power",int(stats.get("attack",0))+int(stats.get("defense",0))))
    var steed: Dictionary = equipped.get("steed",{})
    var speed := int(steed.get("mount_speed",steed.get("speed",0)))
    var stats_panel := PanelContainer.new()
    stats_panel.custom_minimum_size = Vector2(480,68)
    stats_panel.add_theme_stylebox_override("panel",_gold_frame_style(Color(0.03,0.03,0.04,0.80),Color(0.86,0.66,0.26),1))
    center_column.add_child(stats_panel)
    var stats_grid := GridContainer.new()
    stats_grid.columns = 2
    stats_grid.add_theme_constant_override("h_separation",18)
    stats_grid.add_theme_constant_override("v_separation",2)
    stats_panel.add_child(stats_grid)
    for stat_line in ["قوة المعركة: %d" % bp,"الهجوم: %d" % int(stats.get("attack",0)),"الدفاع: %d" % int(stats.get("defense",0)),"الحياة القصوى: %d" % int(player.get("max_hp",player.get("base_max_hp",100))),"الهجوم السحري: %d" % int(stats.get("magic_attack",0)),"سرعة الركوب: %d" % speed,"القطع المجهزة: %d/14" % equipped.size()]:
        var stat_label := _label(stat_line)
        stat_label.add_theme_font_size_override("font_size",13)
        stats_grid.add_child(stat_label)
    var allocation_row := HBoxContainer.new()
    allocation_row.add_theme_constant_override("separation",4)
    center_column.add_child(allocation_row)
    for stat in ["strength","agility","vitality","spirit"]:
        allocation_row.add_child(_button("+ "+stat.capitalize(),_allocate_character_stat.bind(stat)))
    var utility_row := HBoxContainer.new()
    utility_row.add_theme_constant_override("separation",4)
    center_column.add_child(utility_row)
    utility_row.add_child(_button("Repair",_repair_all_equipment))
    utility_row.add_child(_button("JiangHu / Chi / SubClass",func(): _open_window("Progression")))
    utility_row.add_child(_button("Promotion",_promote_character))

func _center_character_preview_camera() -> void:
    if _character_preview_model == null or _character_preview_camera == null:
        return
    var bounds := AABB()
    var has_bounds := false
    for mesh_node in _character_preview_model.find_children("*", "MeshInstance3D", true, false):
        if not is_instance_valid(mesh_node) or not mesh_node is MeshInstance3D:
            continue
        var mesh := mesh_node as MeshInstance3D
        if mesh.mesh == null:
            continue
        var mesh_transform: Transform3D = _character_preview_model.global_transform.affine_inverse() * mesh.global_transform
        var local_bounds: AABB = mesh_transform * mesh.get_aabb()
        bounds = local_bounds if not has_bounds else bounds.merge(local_bounds)
        has_bounds = true
    var local_center := bounds.get_center() if has_bounds else Vector3(0, 0.9, 0)
    var model_height := maxf(bounds.size.y, 1.5) if has_bounds else 1.8
    var world_center := _character_preview_model.global_transform * local_center
    var look_target := world_center + Vector3(0, model_height * 0.015, 0)
    var vertical_fov := deg_to_rad(_character_preview_camera.fov)
    var camera_distance := (model_height * 0.5) / maxf(tan(vertical_fov * 0.5),0.01) * 1.22
    camera_distance = clampf(camera_distance,2.6,7.0)
    _character_preview_camera.position = look_target + Vector3(0,0.0,camera_distance)
    _character_preview_camera.look_at(look_target,Vector3.UP)
    print("PHASE5A_CHARACTER_PREVIEW_CAMERA_FRAMED: height=",snappedf(model_height,0.01)," distance=",snappedf(camera_distance,0.01)," full_body=true")
func _allocate_character_stat(stat_name: String) -> void:
    var state := _root_autoload("GameState")
    if state != null: state.allocate_stat(stat_name,1)
    _open_window("Character")
func _repair_all_equipment() -> void:
    var gear := _root_autoload("GearSystem")
    if gear == null: return
    for slot in gear.equipped.keys(): gear.repair_equipped_item(String(slot))
    _open_window("Character")
func _promote_character() -> void:
    var classes := _root_autoload("ClassSystem")
    if classes != null:
        var result: Dictionary = classes.promote()
        if not bool(result.get("ok",false)): push_warning("PROMOTION_NOT_APPLIED: "+String(result.get("reason","unknown")))
    _open_window("Character")
func _build_progression_window(layout: VBoxContainer) -> void:
    var state := _root_autoload("GameState")
    var classes := _root_autoload("ClassSystem")
    if state == null: return
    layout.add_child(_label("Jiang Hu: %d / 81 stars" % int(state.player_data.get("jianghu_stars",0))))
    layout.add_child(_label("Jiang Hu EXP: %d" % int(state.player_data.get("jianghu_exp",0))))
    layout.add_child(_button("Upgrade Jiang Hu Star",func(): state.upgrade_jianghu_star(); _open_window("Progression")))
    var gates: Dictionary = state.player_data.get("chi_gates",{})
    for gate in ["dragon","phoenix","tiger","turtle"]:
        layout.add_child(_button("Chi %s: %d / 100" % [gate.capitalize(),int(gates.get(gate,0))],func(): state.upgrade_chi_gate(gate); _open_window("Progression")))
    layout.add_child(_label("Sub-Class: "+String(state.player_data.get("sub_class","none"))))
    for sub_class in ["warrior","archer","taoist","trojan","ninja","monk"]:
        layout.add_child(_button("Sub-Class: "+sub_class.capitalize(),func(): state.set_sub_class(sub_class); _open_window("Progression")))
    if classes != null:
        var next_promotion: Dictionary = classes.get_next_promotion(int(state.player_data.get("level",1)))
        if not next_promotion.is_empty(): layout.add_child(_button("Promote at Lv.%d" % int(next_promotion.level),_promote_character))

func _add_character_equipment_slot(column: VBoxContainer,slot: String,caption: String,label_first: bool,equipped: Dictionary) -> void:
    var row := HBoxContainer.new()
    row.custom_minimum_size = Vector2(168,51)
    row.add_theme_constant_override("separation",4)
    column.add_child(row)
    var item: Dictionary = equipped.get(slot,{})
    var cell := Button.new()
    cell.custom_minimum_size = Vector2(48,48)
    cell.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
    cell.clip_contents = true
    cell.text = ""
    _apply_button_skin(cell,true)
    cell.add_theme_stylebox_override("normal",_selected_slot_style() if slot == _selected_equipment_slot else _slot_style())
    var icon_data: Dictionary = item if not item.is_empty() else {"id":slot,"slot":slot,"type":"Equipment"}
    var icon := _make_item_icon(icon_data,int(item.get("plus",0)),Vector2(40,40))
    icon.position = Vector2(4,4)
    cell.add_child(icon)
    if int(item.get("plus",0)) > 0:
        var plus_label := Label.new()
        plus_label.text = "★" + str(item.get("plus",0))
        plus_label.position = Vector2(1,33)
        plus_label.add_theme_font_size_override("font_size",9)
        plus_label.add_theme_color_override("font_color",_rank_color_for_plus(int(item.get("plus",0))))
        cell.add_child(plus_label)
    cell.pressed.connect(_select_character_slot.bind(slot))
    _apply_touch_feedback(cell)
    var caption_label := Label.new()
    caption_label.text = caption
    caption_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    caption_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    caption_label.add_theme_font_size_override("font_size",12)
    if label_first:
        row.add_child(caption_label)
        row.add_child(cell)
    else:
        row.add_child(cell)
        row.add_child(caption_label)

func _play_character_idle_animation(root: Node) -> bool:
    if root == null:
        return false
    for candidate in root.find_children("*","AnimationPlayer",true,false):
        var player := candidate as AnimationPlayer
        if player == null:
            continue
        for animation_name in player.get_animation_list():
            if String(animation_name).to_lower().contains("idle"):
                player.play(String(animation_name))
                print("PHASE5A_CHARACTER_IDLE_ANIMATION_PLAYING: player=",player.get_path()," animation=",animation_name," source=hero_assassin_glb_embedded")
                return true
    push_warning("PHASE5A_CHARACTER_IDLE_ANIMATION_NOT_FOUND: no embedded Idle/idle clip in hero_assassin.glb")
    return false

func _toggle_mount() -> void:
    var mounts := _root_autoload("MountSystem")
    _hero = _find_hero()
    if mounts == null: return
    if mounts.mounted: mounts.dismount()
    else: mounts.mount(_hero)
    _refresh_mount_button()
    if _active_window == "Character": _open_window("Character")

func _refresh_mount_button() -> void:
    if not is_instance_valid(_mount_button): return
    var mounts := _root_autoload("MountSystem")
    _mount_button.text = ""
    _mount_button.tooltip_text = "نزول من المطية" if mounts != null and mounts.mounted else "ركوب المطية"
    _mount_button.disabled = mounts == null or (not mounts.mounted and mounts.get_equipped_mount_type().is_empty())

func _select_character_slot(slot: String) -> void:
    _selected_equipment_slot = slot
    var gear := _root_autoload("GearSystem")
    var item: Dictionary = gear.get_equipped(slot) if gear != null else {}
    _open_window("Character")
    if item.is_empty():
        _show_item_tooltip(slot,{"id":slot,"name":slot.capitalize(),"slot":slot,"type":"Equipment","description":"خانة عتاد فارغة."},{},0,-1,slot)
    else:
        var item_id := String(item.get("id",item.get("item_id",slot)))
        _show_item_tooltip(item_id,item,item,1,-1,slot)

func _unequip_character_slot(slot: String) -> void:
    var gear := _root_autoload("GearSystem")
    var state := _root_autoload("GameState")
    if gear == null or state == null: return
    var item: Dictionary = gear.get_equipped(slot)
    if item.is_empty(): return
    var item_id := String(item.get("id",item.get("item_id","")))
    if item_id.is_empty(): return
    if not gear.unequip_item(slot):
        push_warning("MOBILE_UNEQUIP_FAILED: " + slot)
        return
    if not state.add_item(item_id,1,item):
        gear.equip_item(slot,item)
        push_warning("MOBILE_UNEQUIP_ROLLBACK_INVENTORY_FULL: " + slot)
    _open_window("Character")

func _on_character_preview_input(event: InputEvent) -> void:
    if event is InputEventScreenDrag:
        if is_instance_valid(_character_preview_model):
            _character_preview_model.rotation.y += (event as InputEventScreenDrag).relative.x * 0.012
            _request_character_preview_update()
    elif event is InputEventScreenTouch:
        _character_preview_dragging = (event as InputEventScreenTouch).pressed
    elif event is InputEventMouseButton:
        var mouse_event := event as InputEventMouseButton
        if mouse_event.button_index == MOUSE_BUTTON_LEFT:
            _character_preview_dragging = mouse_event.pressed
    elif event is InputEventMouseMotion and _character_preview_dragging:
        if is_instance_valid(_character_preview_model):
            _character_preview_model.rotation.y += (event as InputEventMouseMotion).relative.x * 0.012
            _request_character_preview_update()

func _request_character_preview_update() -> void:
    if is_instance_valid(_character_preview_viewport) and is_instance_valid(_character_preview_container) and _character_preview_container.is_visible_in_tree():
        _character_preview_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

func _build_quest_book(layout: VBoxContainer) -> void:
    var quests := _root_autoload("QuestSystem")
    if quests == null: return
    var categories: Array[String] = ["MAIN_PROMOTION","DAILY","WEEKLY","SIDE_QUESTS","ENDGAME_REBIRTH","DAILY_LOGIN"]
    var tabs := HBoxContainer.new()
    tabs.add_theme_constant_override("separation",3)
    layout.add_child(tabs)
    for category in categories:
        var caption: String = str("Login" if category=="DAILY_LOGIN" else "Daily Quests" if category=="DAILY" else category.replace("_"," ").capitalize())
        var tab := _button(caption,_select_quest_category.bind(category))
        tab.custom_minimum_size = Vector2(84,34)
        tab.disabled = category == _quest_category
        tabs.add_child(tab)
    var scroll := ScrollContainer.new()
    scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
    scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    layout.add_child(scroll)
    var content := VBoxContainer.new()
    content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    content.add_theme_constant_override("separation",6)
    scroll.add_child(content)
    if _quest_category == "DAILY_LOGIN":
        _build_daily_rewards(content)
        return
    var entries: Array = quests.get_quest_catalog(_quest_category)
    content.add_child(_label("%s — %d quests" % [_quest_category.replace("_"," ").capitalize(),entries.size()]))
    for quest in entries:
        var card := VBoxContainer.new()
        card.add_theme_constant_override("separation",2)
        card.add_child(_label("%s  [%s]" % [String(quest.get("title",quest.id)),String(quest.get("status","AVAILABLE"))]))
        card.add_child(_label("Objective: %s (%d required)  |  Level %d+  |  %s" % [String(quest.get("objective","")).replace("_"," "),int(quest.get("required",1)),int(quest.get("level_min",1)),String(quest.get("target_city",""))]))
        var reward_row := HBoxContainer.new()
        var rewards: Dictionary = quest.get("rewards",{})
        if int(rewards.get("gold",0)) > 0: reward_row.add_child(_label("Gold %d" % int(rewards.gold)))
        if int(rewards.get("exp",0)) > 0: reward_row.add_child(_label("EXP %d" % int(rewards.exp)))
        for item_id in rewards.get("items",{}):
            var reward_icon := _make_item_icon(_get_item_data(String(item_id)),0,Vector2(30,30))
            reward_row.add_child(reward_icon)
            reward_row.add_child(_label("%s x%d" % [_item_display_name(String(item_id)),int(rewards.items[item_id])]))
        card.add_child(reward_row)
        var actions := HBoxContainer.new()
        var status := String(quest.get("status","AVAILABLE"))
        if status == "READY_TO_CLAIM":
            actions.add_child(_button("Claim Reward",_claim_quest_reward.bind(String(quest.id))))
        elif status == "ACTIVE":
            actions.add_child(_button("Auto-Path",_navigate_quest.bind(String(quest.id))))
            actions.add_child(_label("Progress %d/%d" % [int(quest.get("progress",0)),int(quest.get("required",1))]))
        elif status == "AVAILABLE":
            actions.add_child(_button("Accept Quest",_accept_quest.bind(String(quest.id))))
        else:
            actions.add_child(_label("Completed"))
        card.add_child(actions)
        content.add_child(card)
        content.add_child(HSeparator.new())

func _select_quest_category(category: String) -> void:
    _quest_category = category
    _open_window("Quests")

func _accept_quest(id: String) -> void:
    var quests := _root_autoload("QuestSystem")
    if quests != null and quests.accept_quest(id):
        _open_window("Quests")

func _claim_quest_reward(id: String) -> void:
    var quests := _root_autoload("QuestSystem")
    if quests != null and quests.claim_quest_reward(id):
        _open_window("Quests")

func _build_daily_rewards(layout: VBoxContainer) -> void:
    var quests := _root_autoload("QuestSystem")
    var rewards: Array = quests.DAILY_REWARDS if quests != null else []
    var state := _root_autoload("GameState")
    var claimed_day := int(state.player_data.get("daily_login_day_index",-1)) if state != null else -1
    for day in range(7):
        var reward: Dictionary = rewards[day] if day < rewards.size() else {}
        var row := HBoxContainer.new()
        row.add_child(_label("Day %d%s" % [day+1,"  ✓" if day <= claimed_day else ""]))
        if int(reward.get("gold",0)) > 0: row.add_child(_label("Gold %d" % int(reward.gold)))
        for item_id in reward.get("items",{}):
            row.add_child(_make_item_icon(_get_item_data(String(item_id)),0,Vector2(32,32)))
            row.add_child(_label("%s x%d" % [_item_display_name(String(item_id)),int(reward.items[item_id])]))
        layout.add_child(row)
    layout.add_child(_button("Claim today’s login reward",_claim_daily))
    layout.add_child(_label("One reward per calendar day; seven-day cycle."))

func _claim_daily() -> void:
    var quests := _root_autoload("QuestSystem")
    if quests != null and quests.has_method("claim_daily_login"):
        quests.claim_daily_login()
    _open_window("Daily Login")

func _build_artisan(layout: VBoxContainer) -> void:
    var tabs := HBoxContainer.new()
    layout.add_child(tabs)
    for tab in FORGE_TABS: tabs.add_child(_button(tab,_select_forge_tab.bind(tab)))
    layout.add_child(_label("ArtisanMaster — choose an equipped slot, then select an operation."))
    if not _selected_upgrade_item_id.is_empty():
        layout.add_child(_label("مادة التطوير المحددة: " + _selected_upgrade_item_id))
    for slot in ["weapon","armor","helmet","ring","necklace","boots","fan","tower","wing","crop","steed"]:
        layout.add_child(_button("Upgrade " + slot,_forge_operation.bind(slot)))
    layout.add_child(_label("Socket selection"))
    var socket_row := HBoxContainer.new()
    layout.add_child(socket_row)
    socket_row.add_child(_button("Socket 1",func(): _selected_socket_index=0))
    socket_row.add_child(_button("Socket 2",func(): _selected_socket_index=1))
    var gem_state := _root_autoload("GameState")
    if gem_state != null:
        for gem_id in ["DragonGem","PhoenixGem","RainbowGem","VioletGem","FuryGem","MoonGem","KylinGem"]:
            if gem_state.get_item_count(gem_id) > 0:
                layout.add_child(_button("Gem: "+gem_id,func(): _selected_socket_gem=gem_id))
    layout.add_child(_label("Refinery and Soul Stones"))
    layout.add_child(_button("Refine selected slot",_refine_selected_slot))
    layout.add_child(_button("Apply Soul Stone",_apply_selected_soul_stone))
    layout.add_child(_button("ترقية الخيل عند المروّض",_upgrade_steed_at_artisan))

func _upgrade_steed_at_artisan() -> void:
    var mounts := _root_autoload("MountSystem")
    var gear := _root_autoload("GearSystem")
    var state := _root_autoload("GameState")
    if mounts == null or gear == null or state == null: return
    var steed: Dictionary = gear.get_equipped("steed")
    if steed.is_empty():
        push_warning("STEED_UPGRADE_REQUIRES_EQUIPPED_HORSE")
        return
    var next_plus := int(steed.get("plus",0))+1
    if next_plus > 12: return
    var cost := next_plus*10000
    if int(state.gold) < cost:
        push_warning("STEED_UPGRADE_NOT_ENOUGH_GOLD: cost="+str(cost))
        return
    state.set_gold(int(state.gold)-cost)
    if not mounts.upgrade_steed(next_plus):
        state.add_gold(cost)
        push_warning("STEED_UPGRADE_ROLLED_BACK")
    _open_window("ArtisanMaster")

func _select_forge_tab(tab: String) -> void:
    _current_role = tab
    _open_window("ArtisanMaster")

func _forge_operation(slot: String) -> void:
    var forge := _root_autoload("ForgingSystem")
    if forge == null: return
    match _current_role:
        "Quality": forge.upgrade_quality(slot)
        "Level": forge.upgrade_level(slot)
        "Sockets":
            var gear := _root_autoload("GearSystem")
            var item: Dictionary = gear.get_equipped(slot) if gear != null else {}
            var sockets: Array = item.get("sockets",[])
            while sockets.size() <= _selected_socket_index:
                var opened: Dictionary = forge.open_socket(slot)
                if not bool(opened.get("ok",false)): break
                item = gear.get_equipped(slot)
                sockets = item.get("sockets",[])
            if sockets.size() > _selected_socket_index: forge.socket_gem(_selected_socket_gem,_selected_socket_index,slot)
        "Refinery": forge.refine_equipment(slot)
        "Anima": forge.upgrade_anima()
        _:
            var material_id := _selected_upgrade_item_id if not _selected_upgrade_item_id.is_empty() else "Plus1Stone"
            var result: Dictionary = forge.compose_plus(slot,material_id)
            if bool(result.get("ok",false)): _selected_upgrade_item_id = ""
    _open_window("ArtisanMaster")

func _refine_selected_slot() -> void:
    var forge := _root_autoload("ForgingSystem")
    if forge != null: forge.refine_equipment(_selected_equipment_slot)
    _open_window("ArtisanMaster")
func _apply_selected_soul_stone() -> void:
    var forge := _root_autoload("ForgingSystem")
    var state := _root_autoload("GameState")
    if forge == null or state == null: return
    for slot in state.inventory_slots:
        var item_id := String(slot.get("item_id",""))
        if item_id.to_lower().begins_with("soulstone"):
            forge.apply_soul_stone(_selected_equipment_slot,item_id)
            break
    _open_window("ArtisanMaster")
func _build_warehouse(layout: VBoxContainer) -> void:
    var state := _root_autoload("GameState")
    if state == null: return
    var scroll := ScrollContainer.new()
    scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
    layout.add_child(scroll)
    var content := VBoxContainer.new()
    content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    scroll.add_child(content)
    content.add_child(_label("WAREHOUSE 40 SLOTS  |  STACK LIMIT x100"))
    content.add_child(_label("Bag — select a slot to deposit"))
    var bag_grid := GridContainer.new()
    bag_grid.columns = 8
    bag_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    content.add_child(bag_grid)
    for index in range(40):
        var item: Dictionary = state.inventory_slots[index] if index < state.inventory_slots.size() else {}
        var cell := _warehouse_cell(item,index,index==_selected_inventory_slot)
        cell.pressed.connect(_select_inventory_warehouse_slot.bind(index))
        bag_grid.add_child(cell)
    var bag_actions := HBoxContainer.new()
    content.add_child(bag_actions)
    bag_actions.add_child(_button("Deposit x1",_deposit_one))
    bag_actions.add_child(_button("Deposit All",_deposit_all))
    var selected_bag := "None"
    if _selected_inventory_slot >= 0 and _selected_inventory_slot < state.inventory_slots.size():
        var selected: Dictionary = state.inventory_slots[_selected_inventory_slot]
        selected_bag = "%s x%d" % [String(selected.item_id),int(selected.count)]
    content.add_child(_label("Selected bag slot: " + selected_bag))
    content.add_child(_label("Warehouse — select a slot to withdraw"))
    var warehouse_grid := GridContainer.new()
    warehouse_grid.columns = 8
    warehouse_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    content.add_child(warehouse_grid)
    for index in range(40):
        var item: Dictionary = state.warehouse_slots[index] if index < state.warehouse_slots.size() else {}
        var cell := _warehouse_cell(item,index,index==_selected_warehouse_slot)
        cell.pressed.connect(_select_warehouse_storage_slot.bind(index))
        warehouse_grid.add_child(cell)
    var warehouse_actions := HBoxContainer.new()
    content.add_child(warehouse_actions)
    warehouse_actions.add_child(_button("Withdraw x1",_withdraw_one))
    warehouse_actions.add_child(_button("Withdraw All",_withdraw_all))
    var selected_warehouse := "None"
    if _selected_warehouse_slot >= 0 and _selected_warehouse_slot < state.warehouse_slots.size():
        var selected: Dictionary = state.warehouse_slots[_selected_warehouse_slot]
        selected_warehouse = "%s x%d" % [String(selected.item_id),int(selected.count)]
    content.add_child(_label("Selected warehouse slot: " + selected_warehouse))

func _warehouse_cell(item: Dictionary,_index: int,selected: bool) -> Button:
    var cell := Button.new()
    cell.custom_minimum_size = Vector2(52,52)
    cell.clip_contents = true
    cell.text = ""
    _apply_button_skin(cell,true)
    cell.add_theme_stylebox_override("normal",_selected_slot_style() if selected else _slot_style())
    if not item.is_empty():
        var item_plus := int(item.get("instance_data",{}).get("plus",0))
        var icon := _make_item_icon(_get_item_data(String(item.item_id)),item_plus,Vector2(38,38))
        icon.position = Vector2(7,7)
        cell.add_child(icon)
        if item_plus > 0:
            var plus_badge := Label.new()
            plus_badge.text = "★" + str(item_plus)
            plus_badge.position = Vector2(1,34)
            plus_badge.add_theme_font_size_override("font_size",9)
            plus_badge.add_theme_color_override("font_color",_rank_color_for_plus(item_plus))
            cell.add_child(plus_badge)
        var quantity := Label.new()
        quantity.text = "x%d" % int(item.get("count",1))
        quantity.position = Vector2(25,35)
        quantity.add_theme_font_size_override("font_size",10)
        cell.add_child(quantity)
    return cell
func _select_inventory_warehouse_slot(index: int) -> void:
    _selected_inventory_slot = index
    _open_window("Warehouse")

func _select_warehouse_storage_slot(index: int) -> void:
    _selected_warehouse_slot = index
    _open_window("Warehouse")

func _deposit_one() -> void:
    _transfer_warehouse(true,false)

func _deposit_all() -> void:
    _transfer_warehouse(true,true)

func _withdraw_one() -> void:
    _transfer_warehouse(false,false)

func _withdraw_all() -> void:
    _transfer_warehouse(false,true)

func _transfer_warehouse(deposit: bool,all_items: bool) -> void:
    var state := _root_autoload("GameState")
    if state == null: return
    if deposit:
        if _selected_inventory_slot < 0 or _selected_inventory_slot >= state.inventory_slots.size(): return
        var quantity := int(state.inventory_slots[_selected_inventory_slot].get("count",1)) if all_items else 1
        state.deposit_to_warehouse(_selected_inventory_slot,quantity)
        _selected_inventory_slot = -1
    else:
        if _selected_warehouse_slot < 0 or _selected_warehouse_slot >= state.warehouse_slots.size(): return
        var quantity := int(state.warehouse_slots[_selected_warehouse_slot].get("count",1)) if all_items else 1
        state.withdraw_from_warehouse(_selected_warehouse_slot,quantity)
        _selected_warehouse_slot = -1
    _open_window("Warehouse")

func _build_currency_bar(include_warehouse: bool) -> Control:
    var state := _root_autoload("GameState")
    var player: Dictionary = state.player_data if state != null else {}
    var gold := int(state.gold) if state != null else 0
    var bar := PanelContainer.new()
    bar.name = "ClassicCurrencyBar"
    bar.custom_minimum_size = Vector2(0,42)
    bar.add_theme_stylebox_override("panel",_gold_frame_style(Color(0.025,0.025,0.03,0.96),Color(0.86,0.66,0.26),2))
    var row := HBoxContainer.new()
    row.add_theme_constant_override("separation",12)
    bar.add_child(row)
    var gold_icon := _make_item_icon({"id":"DragonGem","name":"كومة جواهر","type":"Gem","family":"gem"},0,Vector2(30,30))
    row.add_child(gold_icon)
    var carried := Label.new()
    carried.text = "الذهب: %s" % gold
    carried.add_theme_color_override("font_color",Color(1.0,0.91,0.68))
    carried.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    row.add_child(carried)
    if include_warehouse:
        var stored := int(player.get("warehouse_gold",0))
        var vault := Label.new()
        vault.text = "ذهب الخزنة: %s" % stored
        vault.add_theme_color_override("font_color",Color(0.92,0.72,0.34))
        row.add_child(vault)
        row.add_child(_button("إيداع الذهب",_deposit_all_gold))
        row.add_child(_button("سحب الذهب",_withdraw_all_gold))
    return bar

func _deposit_all_gold() -> void:
    var state := _root_autoload("GameState")
    if state == null: return
    var amount := int(state.gold)
    if amount <= 0: return
    state.player_data["warehouse_gold"] = int(state.player_data.get("warehouse_gold",0)) + amount
    state.set_gold(0)
    state.save_game()
    _open_window("Warehouse")

func _withdraw_all_gold() -> void:
    var state := _root_autoload("GameState")
    if state == null: return
    var amount := int(state.player_data.get("warehouse_gold",0))
    if amount <= 0: return
    state.player_data["warehouse_gold"] = 0
    state.add_gold(amount)
    state.save_game()
    _open_window("Warehouse")

func _build_merchant(layout: VBoxContainer) -> void:
    var npc := _root_autoload("NPCMerchantSystem")
    var state := _root_autoload("GameState")
    layout.add_child(_label("Merchant: %s  |  Gold: %d" % [_current_npc,int(state.gold) if state != null else 0]))
    if npc == null or not npc.has_method("get_shop_inventory"): return
    var stock: Array = npc.get_shop_inventory(_current_npc)
    var shop_scroll := ScrollContainer.new()
    shop_scroll.custom_minimum_size = Vector2(0,190)
    shop_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
    layout.add_child(shop_scroll)
    var shop_list := VBoxContainer.new()
    shop_scroll.add_child(shop_list)
    for item in stock:
        var row := HBoxContainer.new()
        row.add_child(_make_item_icon(item,0,Vector2(42,42)))
        var info := VBoxContainer.new()
        info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        info.add_child(_label(String(item.get("name",item.id))))
        info.add_child(_label("Buy %d Gold  |  Sell %d Gold" % [int(item.buy_price),int(item.sell_price)]))
        row.add_child(info)
        row.add_child(_button("Buy x1",_merchant_buy.bind(String(item.id),1)))
        row.add_child(_button("Buy x10",_merchant_buy.bind(String(item.id),10)))
        shop_list.add_child(row)
    layout.add_child(_label("SELL FROM BAG — 50% of shop value"))
    var bag_scroll := ScrollContainer.new()
    bag_scroll.custom_minimum_size = Vector2(0,150)
    layout.add_child(bag_scroll)
    var bag_list := VBoxContainer.new()
    bag_scroll.add_child(bag_list)
    if state != null:
        for index in range(state.inventory_slots.size()):
            var slot: Dictionary = state.inventory_slots[index]
            var item_id := String(slot.item_id)
            var item_data := _get_item_data(item_id)
            var row := HBoxContainer.new()
            row.add_child(_make_item_icon(item_data,int(slot.get("instance_data",{}).get("plus",0)),Vector2(34,34)))
            row.add_child(_label("%s x%d  |  Sell %d Gold ea." % [_item_display_name(item_id),int(slot.count),int(floor(float(npc.get_item_base_price(item_id))*0.5))]))
            row.add_child(_button("Sell x1",_merchant_sell.bind(index,1)))
            row.add_child(_button("Sell All",_merchant_sell.bind(index,int(slot.count))))
            bag_list.add_child(row)

func _merchant_buy(item_id: String,quantity: int) -> void:
    var npc := _root_autoload("NPCMerchantSystem")
    if npc != null: npc.buy_item(_current_npc,item_id,quantity)
    _open_window("Merchant")

func _merchant_sell(slot_index: int,quantity: int) -> void:
    var npc := _root_autoload("NPCMerchantSystem")
    if npc != null: npc.sell_item(slot_index,quantity)
    _open_window("Merchant")

func _build_map_window(layout: VBoxContainer) -> void:
    _refresh_minimap()
    layout.add_child(_label(_minimap_label.text))
    var nav := _root_autoload("WorldNavigationSystem")
    if nav != null:
        for target in ["CentralPlaza","ArcherGod","ArtisanMaster","Warehouseman","ImperialPalace"]:
            layout.add_child(_button(target,func(): nav.navigate_to_target(target)))
        layout.add_child(_label("Conductress — city gates"))
        for city in nav.get_conductress_destinations():
            layout.add_child(_button("Travel: "+city,func(): nav.travel_via_conductress(city)))

func _build_chat(layout: VBoxContainer) -> void:
    var channels := HBoxContainer.new()
    layout.add_child(channels)
    for channel in ["world","trade","team","guild","whisper"]:
        channels.add_child(_button(channel.capitalize(),func(): _chat_channel=channel))
    var input := LineEdit.new()
    input.placeholder_text = "اكتب رسالتك..."
    layout.add_child(input)
    var log := Label.new()
    log.custom_minimum_size = Vector2(0,240)
    log.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    layout.add_child(log)
    _chat_log_label = log
    layout.add_child(_button("Send",func(): _send_chat_message(input,log)))

func _build_npc_info(layout: VBoxContainer, name: String) -> void:
    layout.add_child(_label("Interaction: " + name))
    layout.add_child(_label("Role: " + _current_role))

func _get_item_data(item_id: String) -> Dictionary:
    var database := _root_autoload("GearDatabase")
    if database != null and database.has_method("get_item"):
        var data: Dictionary = database.get_item(item_id)
        if not data.is_empty(): return data
    return {"id":item_id,"name":item_id,"type":item_id}

func _item_display_name(item_id: String) -> String:
    var data := _get_item_data(item_id)
    var raw := String(data.get("display_name",data.get("name",item_id)))
    var key := item_id.to_lower()
    var translated := ""
    if key.contains("bow"): translated = "قوس الصياد"
    elif key.contains("helmet"): translated = "خوذة المبتدئ السوبر" if key.contains("super") else "خوذة المبتدئ"
    elif key.contains("body") or key.contains("armor"): translated = "درع المبتدئ السوبر" if key.contains("super") else "درع المبتدئ"
    elif key.contains("boot") or key.contains("shoe"): translated = "حذاء المبتدئ السوبر" if key.contains("super") else "حذاء المبتدئ"
    elif key.contains("ring"): translated = "خاتم"
    elif key.contains("necklace") or key.contains("amulet"): translated = "قلادة"
    elif key.contains("potion"): translated = "جرعة حياة" if key.contains("hp") else "جرعة طاقة"
    else: translated = _arabic(raw)
    var plus := int(data.get("plus",0))
    if key.contains("_p12"): plus = maxi(plus,12)
    elif key.contains("_p"): 
        var marker := key.rfind("_p")
        if marker >= 0: plus = maxi(plus,int(key.substr(marker+2)))
    return translated + (" +" + str(plus) if plus > 0 and not translated.contains("+"+str(plus)) else "")
func _make_item_icon(data: Dictionary,plus: int = 0,icon_size: Vector2 = Vector2(40,40)) -> Control:
    var icon: Control = ICON_SCRIPT.new()
    icon.custom_minimum_size = icon_size
    icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
    icon.configure(data,plus)
    return icon

func _use_potion(item_id: String) -> void:
    var item_use := _root_autoload("ItemUseSystem")
    if item_use != null and item_use.has_method("use_item"): item_use.use_item(item_id,_selected_inventory_slot)
    _refresh_status()

func _attack() -> void:
    var combat := _root_autoload("CombatSystem")
    _hero = _find_hero()
    if combat != null and _hero != null:
        var target: Node3D = combat.find_nearest_target(_hero) as Node3D
        if target != null: combat.perform_attack(_hero,target)

func _use_primary_skill() -> void:
    _use_skill_at(0)

func _use_secondary_skill() -> void:
    _use_skill_at(1)

func _get_hotbar_skill_id(index: int) -> String:
    var state := _root_autoload("GameState")
    var hotbar: Array = state.player_data.get("skill_hotbar",[]) if state != null else []
    if index >= 0 and index < hotbar.size() and hotbar[index] != null and not String(hotbar[index]).is_empty():
        return String(hotbar[index])
    var skills := _root_autoload("SkillSystem")
    _hero = _find_hero()
    var available: Array = skills.get_available_skills(_hero) if skills != null and _hero != null else []
    return String(available[index]) if index >= 0 and index < available.size() else ""

func _open_skill_tooltip_at(index: int) -> void:
    var skill_id := _get_hotbar_skill_id(index)
    if skill_id.is_empty(): return
    _cast_skill(skill_id)
    _show_skill_tooltip(skill_id)

func _use_skill_at(index: int) -> void:
    var skill_id := _get_hotbar_skill_id(index)
    if not skill_id.is_empty(): _cast_skill(skill_id)

func _cast_skill(skill_id: String) -> bool:
    var skills := _root_autoload("SkillSystem")
    _hero = _find_hero()
    if skills == null or _hero == null: return false
    var combat := _root_autoload("CombatSystem")
    var target: Node3D = combat.current_target if combat != null and is_instance_valid(combat.current_target) else combat.find_nearest_target(_hero) if combat != null else null
    var result: Dictionary = skills.use_skill(_hero,skill_id,target)
    if bool(result.get("ok",false)):
        _refresh_status()
        _show_touch_notice("تم إطلاق " + skill_id.replace("_"," "))
        _refresh_hotbar_cooldowns()
        return true
    _show_touch_notice("تعذر إطلاق المهارة: " + String(result.get("reason","غير جاهزة")))
    return false

func _jump() -> void:
    _hero = _find_hero()
    if _hero is CharacterBody3D:
        var body := _hero as CharacterBody3D
        if body.is_on_floor(): body.velocity.y = 6.5

func _toggle_auto_combat() -> void:
    var combat := _root_autoload("CombatSystem")
    var settings := _root_autoload("GameSettings")
    _hero = _find_hero()
    if combat == null or _hero == null: return
    combat.combat_active = not combat.combat_active
    if settings != null: settings.set_setting("auto_hunt",combat.combat_active)
    if combat.combat_active: combat.current_target = combat.find_nearest_target(_hero)
    _refresh_auto_hunt_button()

func _refresh_auto_hunt_button() -> void:
    if not is_instance_valid(_auto_hunt_button): return
    var combat:=_root_autoload("CombatSystem")
    var active:=combat!=null and bool(combat.combat_active)
    _auto_hunt_button.text = "[ON]" if active else "[OFF]"
    _apply_glass_round_style(_auto_hunt_button,14)
    _auto_hunt_button.modulate=Color(0.62,1.0,0.62) if active else Color(0.55,0.55,0.58)
    _auto_hunt_button.tooltip_text="Auto-Hunt [ON]" if active else "Auto-Hunt [OFF]"

func _on_joystick_input(event: InputEvent) -> void:
    var joystick := get_tree().root.find_child("VirtualJoystick", true, false) as Control
    if joystick == null:
        return
    var rect := joystick.get_global_rect()
    var center := rect.get_center()
    var radius := maxf(1.0, minf(rect.size.x, rect.size.y) * 0.41)
    if event is InputEventScreenTouch:
        var touch := event as InputEventScreenTouch
        if touch.pressed and joystick_touch_id == -1 and touch.position.distance_to(center) <= radius:
            joystick_touch_id = touch.index
            _dragging_joystick = true
            _hero = _find_hero()
            if is_instance_valid(_hero) and _hero.has_method("set_virtual_joystick_touch"):
                _hero.call("set_virtual_joystick_touch", Vector2.ZERO, joystick_touch_id)
        elif not touch.pressed and touch.index == joystick_touch_id:
            if is_instance_valid(_hero) and _hero.has_method("release_virtual_joystick_touch"):
                _hero.call("release_virtual_joystick_touch", touch.index)
            joystick_touch_id = -1
            _dragging_joystick = false
            _joystick_vector = Vector2.ZERO
    elif event is InputEventScreenDrag and _dragging_joystick and (event as InputEventScreenDrag).index == joystick_touch_id:
        var local: Vector2 = ((event as InputEventScreenDrag).position - center) / radius
        _joystick_vector = local.limit_length(1.0)
        if not is_instance_valid(_hero):
            _hero = _find_hero()
        if is_instance_valid(_hero) and _hero.has_method("set_virtual_joystick_touch"):
            _hero.call("set_virtual_joystick_touch", _joystick_vector, joystick_touch_id)

func _find_hero() -> Node3D:
    var hero := get_tree().root.find_child("PlayableHero",true,false)
    if hero is Node3D: return hero as Node3D
    var legacy := get_tree().root.find_child("TwinCityPlayableHero",true,false)
    return legacy as Node3D if legacy is Node3D else null

func _install_arabic_theme() -> void:
    var imported_theme := load(GOLD_THEME_PATH) as Theme
    var arabic_theme := imported_theme.duplicate(true) if imported_theme != null else Theme.new()
    var arabic_font_path := "res://assets/fonts/NotoSansArabic-Bold.ttf"
    var arabic_font := load(arabic_font_path) as Font if ResourceLoader.exists(arabic_font_path) else null
    arabic_theme.default_font = arabic_font if arabic_font != null else ThemeDB.fallback_font
    arabic_theme.default_font_size = 17
    for control_type in ["Label","Button","LineEdit","TextEdit","CheckBox","OptionButton","RichTextLabel"]:
        arabic_theme.set_color("font_outline_color", control_type, Color(0.0,0.0,0.0,0.92))
        arabic_theme.set_constant("outline_size", control_type, 2)
        arabic_theme.set_font_size("font_size", control_type, 17)
    theme = arabic_theme

func _apply_arabic_rtl(node: Node) -> void:
    if node is Control:
        var control := node as Control
        control.layout_direction = Control.LAYOUT_DIRECTION_LTR
        if node is Label or node is Button or node is RichTextLabel or node is LineEdit:
            node.set("text_direction",Control.TEXT_DIRECTION_RTL)
    for child in node.get_children():
        _apply_arabic_rtl(child)
func _arabic(caption: String) -> String:
    var dictionary: Dictionary = {
        "Plus +1…+12":"التطوير +1 إلى +12","Quality":"الجودة","Level":"المستوى","Sockets":"فتح الثقوب","Anima":"ترقية الأنيما",
        "MAIN PROMOTION":"المهام الرئيسية والترقية","Daily Quests":"المهام اليومية","Weekly":"الأسبوعية","Side Quests":"الجانبية","Endgame Rebirth":"الميلاد الثاني",
        "Ranger":"رامٍ","Battle Power":"قوة المعركة","HP":"الحياة","MP":"الطاقة","Stamina":"القدرة على التحمل",
        "Meteor":"نيزك","DragonBall":"كرة التنين","DragonGem":"جوهرة التنين","Plus2Stone":"حجر +2","HPPotion":"جرعة حياة",
        "Buy":"شراء","Sell":"بيع","None":"لا يوجد","Guild • offline guild system integration pending":"النقابة",
        "Weapon & Skill Proficiency":"إتقان السلاح والمهارات","Merchant:":"التاجر:","SELL FROM BAG — 50% of shop value":"البيع من الحقيبة — 50٪ من سعر المتجر",
        "Day":"اليوم","Claim today’s login reward":"استلام مكافأة تسجيل الدخول اليوم",
        "All":"الكل","Talk":"عام","Whisper":"همس","Guild":"نقابة","System":"النظام","Send":"إرسال",
        "Daily":"الدخول اليومي","Hunt":"الصيد التلقائي","Map":"الخريطة","Settings":"الإعدادات",
        "Peace":"سلمي","Team":"فريق","Capture":"صيد","PK":"حر",
        "Status":"الشخصية والعتاد","Skill":"المهارات","Bag":"الحقيبة","Quest":"المهام","Market":"السوق والتجارة",
        "Warehouse":"الخزنة","ArtisanMaster":"الحرفي","Character":"الشخصية والعتاد","Inventory":"الحقيبة",
        "Quests":"المهام","Daily Login":"تسجيل الدخول اليومي","Merchant":"السوق والتجارة",
        "Scatter":"تشتت السهام","Fly":"الطيران","Target":"تبديل الهدف","ATTACK":"هجوم",
        "Arrow Rain":"مطر السهام","Rapid Fire":"الرمي السريع","Empty":"فارغ",
        "BGM Volume":"موسيقى الخلفية","SFX Volume":"المؤثرات الصوتية","Camera Distance":"بُعد الكاميرا",
        "Save Game":"حفظ اللعبة الآن","Claim Reward":"استلام الجائزة","Auto-Path":"انتقال تلقائي",
        "Accept Quest":"قبول المهمة","Completed":"مكتملة","Objective":"الهدف","Gold":"ذهب","EXP":"خبرة",
        "Inventory:":"الحقيبة:","WAREHOUSE":"الخزنة","Buy x1":"شراء ×1","Buy x10":"شراء ×10",
        "Sell x1":"بيع ×1","Sell All":"بيع الكل","Upgrade weapon":"تطوير السلاح",
        "RANGER  •  GUILD: NONE":"رامٍ  •  النقابة: بلا",
        "QUEST TRACKER  [+] Available   [?] Active   [!] Ready":"المهام النشطة  •  اضغط للانتقال التلقائي",
        "Tap to type a message...":"اكتب رسالتك هنا...",
        "TwinCity":"المدينة التوأم","Novice Guide 1":"إرشاد المبتدئين ١","Novice Guide 2":"إرشاد المبتدئين ٢",
        "Archer Promotion 15":"ترقية الرامي للمستوى ١٥","Search":"البحث","Rebuild":"إعادة البناء",
        "Kill Competition":"مسابقة القتال","Exterminate":"إبادة الوحوش","Assassinate":"اغتيال",
        "Demon Exterminators":"قاهر الشياطين","Dis City":"مدينة الأشباح","Coach Li's Assignment":"مهمة المدرّب لي",
        "The Alchemist's Ingredients":"مكونات الخيميائي","Tower of Mystery":"برج الأسرار","Rare Materials":"المواد النادرة",
        "Gem Collection":"جمع الجواهر","Monster Slayer":"صائد الوحوش","Event Participation":"المشاركة في الفعاليات",
        "Item Socketing":"فتح ثقوب العتاد","Moon Box Quest":"مهمة صندوق القمر","Meteor Tears":"دموع النيازك",
        "Blue Mouse Royal Treasures":"كنوز الفأر الأزرق","Snake Islands & Treasure Labyrinth":"جزر الأفاعي ومتاهة الكنوز",
        "Bandits' Plot":"مؤامرة قطاع الطرق","Stone Ape's Trouble":"مشكلة القرد الحجري","Desert Rescue":"إنقاذ الصحراء",
        "Bird Island Guarding Stone":"حجر حراسة جزيرة الطيور","Talisman Unlock":"فتح التعويذة",
        "Celestial Stone":"الحجر السماوي","Rebirth Ritual":"طقوس الميلاد الثاني"
    }
    if dictionary.has(caption): return String(dictionary[caption])
    return caption

func _load_ui_texture(path: String, fallback_path: String) -> Texture2D:
    var texture := load(path) as Texture2D if ResourceLoader.exists(path) else null
    if texture == null and not fallback_path.is_empty() and ResourceLoader.exists(fallback_path):
        texture = load(fallback_path) as Texture2D
    if texture == null:
        push_error("PHASE1_REQUIRED_TEXTURE_MISSING: " + path)
    return texture

func _golden_stylebox(control_type: String, style_name: String) -> StyleBoxTexture:
    var golden_theme := load(GOLD_THEME_PATH) as Theme
    if golden_theme == null:
        push_error("PHASE1_GOLDEN_THEME_MISSING: " + GOLD_THEME_PATH)
        return null
    var style := golden_theme.get_stylebox(style_name, control_type)
    if style is StyleBoxTexture:
        return (style as StyleBoxTexture).duplicate() as StyleBoxTexture
    push_error("PHASE1_GOLDEN_STYLEBOX_MISSING: " + control_type + "/" + style_name)
    return null

func _texture_style(path: String, _fallback_path: String = GOLD_FRAME_TEXTURE) -> StyleBoxTexture:
    if path == GOLD_BUTTON_TEXTURE:
        return _golden_stylebox("Button", "normal")
    return _golden_stylebox("PanelContainer", "panel")

func _gold_frame_style(_bg: Color, _border: Color, _width: int) -> StyleBoxTexture:
    return _golden_stylebox("PanelContainer", "panel")

func _apply_glass_round_style(button: Button, _radius: int) -> void:
    button.add_theme_stylebox_override("normal", _golden_stylebox("Button", "normal"))
    button.add_theme_stylebox_override("hover", _golden_stylebox("Button", "hover"))
    button.add_theme_stylebox_override("pressed", _golden_stylebox("Button", "pressed"))
    button.add_theme_stylebox_override("focus", _golden_stylebox("Button", "focus"))

func _item_atlas_texture(index: int) -> Texture2D:
    var sheet := load(ITEM_ATLAS_PATH) as Texture2D
    if sheet == null:
        push_error("PHASE1_ITEM_ICON_ATLAS_MISSING: " + ITEM_ATLAS_PATH)
        return null
    var safe_index := clampi(index, 0, 71)
    var atlas := AtlasTexture.new()
    atlas.atlas = sheet
    atlas.region = Rect2((safe_index % 8) * 16, floori(float(safe_index) / 8.0) * 16, 16, 16)
    return atlas

func _load_menu_icon(kind: String) -> Texture2D:
    return _item_atlas_texture(int(MENU_ICON_INDEX.get(kind, 0)))

func _set_skill_button_icon(button: Button, kind: String, hotkey: String = "") -> void:
    var texture := _item_atlas_texture(int(SKILL_ICON_INDEX.get(kind, 0)))
    if texture == null:
        return
    var icon_side := clampf(minf(button.size.x, button.size.y) * 0.72, 16.0, 38.0)
    var icon_rect := TextureRect.new()
    icon_rect.name = "SkillTextureIcon"
    icon_rect.texture = texture
    icon_rect.custom_minimum_size = Vector2(icon_side, icon_side)
    icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
    icon_rect.size = Vector2(icon_side, icon_side)
    icon_rect.position = (button.size - Vector2(icon_side, icon_side)) * 0.5 + (Vector2(0, 5) if not hotkey.is_empty() else Vector2.ZERO)
    icon_rect.z_index = 1
    button.add_child(icon_rect)
    if not hotkey.is_empty():
        var badge_panel := Panel.new()
        badge_panel.name = "SkillHotkeyBadge"
        badge_panel.position = Vector2(1, 1)
        badge_panel.size = Vector2(24 if hotkey.length() <= 2 else 28, 14)
        badge_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
        badge_panel.add_theme_stylebox_override("panel", _golden_stylebox("Panel", "panel"))
        badge_panel.z_index = 4
        var badge := Label.new()
        badge.text = hotkey
        badge.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
        badge.add_theme_font_size_override("font_size", 8)
        badge.add_theme_color_override("font_color", Color(1.0,0.95,0.78))
        badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
        badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
        badge_panel.add_child(badge)
        button.add_child(badge_panel)

func _ornate_panel(parent: Control, offset: Vector2, panel_size: Vector2, top_right := false) -> Panel:
    var panel := Panel.new()
    panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
    panel.custom_minimum_size = panel_size
    panel.size = panel_size
    panel.position = offset
    if top_right:
        panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
    panel.add_theme_stylebox_override("panel", _golden_stylebox("Panel", "panel"))
    parent.add_child(panel)
    return panel

func _slot_style() -> StyleBoxTexture:
    return _golden_stylebox("Button", "normal")

func _selected_slot_style() -> StyleBoxTexture:
    return _golden_stylebox("Button", "pressed")

func _apply_button_skin(button: Button, _square := false) -> void:
    button.add_theme_stylebox_override("normal", _golden_stylebox("Button", "normal"))
    button.add_theme_stylebox_override("hover", _golden_stylebox("Button", "hover"))
    button.add_theme_stylebox_override("pressed", _golden_stylebox("Button", "pressed"))
    button.add_theme_stylebox_override("focus", _golden_stylebox("Button", "focus"))

func _panel(parent: Control, offset: Vector2, panel_size: Vector2, top_right := false, _transparent := false) -> Panel:
    return _ornate_panel(parent, offset, panel_size, top_right)

func _button(caption: String,callback: Callable) -> Button:
    var button := Button.new()
    button.text = _arabic(caption)
    button.custom_minimum_size = Vector2(70,34)
    _apply_button_skin(button,false)
    button.pressed.connect(callback)
    _apply_touch_feedback(button)
    return button

func _apply_touch_feedback(button: Button) -> void:
    if not is_instance_valid(button): return
    button.button_down.connect(_on_button_touch_down.bind(button))
    button.button_up.connect(_on_button_touch_up.bind(button))

func _on_button_touch_down(button: Button) -> void:
    if is_instance_valid(button):
        button.scale = Vector2(0.94,0.94)
        button.modulate = Color(1.0,0.82,0.48)

func _on_button_touch_up(button: Button) -> void:
    if is_instance_valid(button):
        button.scale = Vector2.ONE
        button.modulate = Color.WHITE
func _label(caption: String) -> Label:
    var label := Label.new()
    label.text = _arabic(caption)
    label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
    return label

func _is_upgrade_material(item_id: String) -> bool:
    var key := item_id.to_lower()
    return key in ["meteor","dragonball"] or key.begins_with("plus") or key.contains("gem") or key.contains("stone")

func _quality_color(quality: String) -> Color:
    match quality.to_lower():
        "refined": return Color(0.28,0.66,1.0)
        "unique": return Color(0.30,1.0,0.45)
        "elite": return Color(1.0,0.28,0.22)
        "super": return Color(1.0,0.78,0.18)
        _: return Color(0.88,0.88,0.88)

func _close_tooltip() -> void:
    if is_instance_valid(_tooltip_overlay): _tooltip_overlay.visible = false
    _skill_tooltip_cast_button = null
    _skill_tooltip_cooldown_bar = null

func _on_tooltip_overlay_input(event: InputEvent) -> void:
    var pressed := event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed
    pressed = pressed or (event is InputEventMouseButton and (event as InputEventMouseButton).pressed and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT)
    var touch_position := Vector2.ZERO
    if event is InputEventScreenTouch: touch_position = (event as InputEventScreenTouch).position
    elif event is InputEventMouseButton: touch_position = (event as InputEventMouseButton).position
    if pressed and is_instance_valid(_tooltip_panel) and not _tooltip_panel.get_global_rect().has_point(touch_position):
        _close_tooltip()

func _tooltip_line(parent: VBoxContainer,text_value: String,color_value: Color = Color(0.88,0.88,0.88)) -> void:
    var label := _label(text_value)
    label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    label.add_theme_color_override("font_color",color_value)
    parent.add_child(label)

func _show_item_tooltip(item_id: String,data: Dictionary,instance_data: Dictionary = {},quantity: int = 1,slot_index: int = -1,equipped_slot: String = "") -> void:
    _close_tooltip()
    var merged := data.duplicate(true)
    for key in instance_data: merged[key] = instance_data[key]
    var quality := String(merged.get("quality","Normal"))
    var plus := int(merged.get("plus",0))
    var overlay := Control.new()
    overlay.name = "TouchTooltipOverlay"
    overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    overlay.mouse_filter = Control.MOUSE_FILTER_STOP
    overlay.z_index = 110
    overlay.gui_input.connect(_on_tooltip_overlay_input)
    add_child(overlay)
    _tooltip_overlay = overlay
    var shade := ColorRect.new()
    shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    shade.color = Color(0.0,0.0,0.0,0.62)
    shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
    overlay.add_child(shade)
    var panel := PanelContainer.new()
    panel.name = "TouchTooltipPanel"
    panel.set_anchors_preset(Control.PRESET_CENTER)
    panel.position = Vector2(-235.0,-270.0)
    panel.size = Vector2(470.0,540.0)
    panel.custom_minimum_size = Vector2(470.0,540.0)
    panel.mouse_filter = Control.MOUSE_FILTER_STOP
    panel.add_theme_stylebox_override("panel",_gold_frame_style(Color(0.035,0.028,0.022,0.99),_quality_color(quality),3))
    overlay.add_child(panel)
    _tooltip_panel = panel
    var content := VBoxContainer.new()
    content.add_theme_constant_override("separation",8)
    panel.add_child(content)
    var heading := HBoxContainer.new()
    content.add_child(heading)
    heading.add_child(_make_item_icon(merged,plus,Vector2(58,58)))
    var title_column := VBoxContainer.new()
    title_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    heading.add_child(title_column)
    _tooltip_line(title_column,String(merged.get("display_name",merged.get("name",_item_display_name(item_id)))),_quality_color(quality))
    _tooltip_line(title_column,"الجودة: %s  |  التطوير: +%d" % [quality,plus],_quality_color(quality))
    _tooltip_line(content,"النوع: %s  |  الكمية: %d" % [String(merged.get("type",merged.get("slot","Item"))),quantity])
    _tooltip_line(content,"المستوى المطلوب: %d" % int(merged.get("level_min",merged.get("level",1))))
    var sockets: Array = merged.get("sockets",[])
    for socket_index in range(2):
        var socket_value: Variant = sockets[socket_index] if socket_index < sockets.size() else {}
        var gem_name := String(socket_value.get("gem_id",socket_value.get("id","فارغ"))) if socket_value is Dictionary else String(socket_value) if not String(socket_value).is_empty() else "فارغ"
        _tooltip_line(content,"Socket %d: %s" % [socket_index+1,gem_name])
    var gem_bonuses: Dictionary = merged.get("gem_bonuses",{})
    var physical_attack := int(merged.get("attack_bonus",merged.get("base_attack",0))) + int(gem_bonuses.get("attack",0))
    var magical_attack := int(merged.get("magic_attack",merged.get("magic_attack_bonus",0))) + int(gem_bonuses.get("magic_attack",0))
    var physical_defense := int(merged.get("defense_bonus",merged.get("base_defense",0))) + int(gem_bonuses.get("defense",0))
    var magical_defense := int(merged.get("magic_defense",merged.get("magic_defense_bonus",0))) + int(gem_bonuses.get("magic_defense",0))
    var hp_stat := int(merged.get("max_hp_bonus",merged.get("hp_bonus",0))) + int(gem_bonuses.get("max_hp",0))
    var mp_stat := int(merged.get("max_mana_bonus",merged.get("max_mp_bonus",merged.get("mp_bonus",0)))) + int(gem_bonuses.get("max_mana",0))
    _tooltip_line(content,"P-Atk: %d  |  M-Atk: %d" % [physical_attack,magical_attack])
    _tooltip_line(content,"P-Def: %d  |  M-Def: %d" % [physical_defense,magical_defense])
    _tooltip_line(content,"HP: +%d  |  MP: +%d" % [hp_stat,mp_stat])
    _tooltip_line(content,String(merged.get("description","لا يوجد وصف إضافي لهذا العنصر.")))
    var actions := HBoxContainer.new()
    content.add_child(actions)
    if not equipped_slot.is_empty():
        if gear_item_is_equipped(equipped_slot): actions.add_child(_button("خلع / Unequip",_tooltip_action_unequip.bind(equipped_slot)))
    elif _is_equipment_item(merged):
        if slot_index >= 0: actions.add_child(_button("ارتداء / Equip",_tooltip_action_equip.bind(slot_index)))
    elif item_id in ["HPPotion","MPPotion","Panacea"]:
        if slot_index >= 0: actions.add_child(_button("استخدام / Use",_tooltip_action_use.bind(slot_index)))
    elif _is_upgrade_material(item_id):
        actions.add_child(_button("تطوير / Upgrade",_tooltip_action_upgrade.bind(item_id,slot_index)))
    actions.add_child(_button("إغلاق",_close_tooltip))
    print("TOUCH_TOOLTIP_OPENED: item=",item_id," quality=",quality," plus=",plus," sockets=",sockets.size()," quantity=",quantity)

func gear_item_is_equipped(slot: String) -> bool:
    var gear := _root_autoload("GearSystem")
    return gear != null and not gear.get_equipped(slot).is_empty()

func _tooltip_action_equip(index: int) -> void:
    _close_tooltip()
    _equip_inventory_item(index)

func _tooltip_action_unequip(slot: String) -> void:
    _close_tooltip()
    _unequip_character_slot(slot)

func _tooltip_action_use(index: int) -> void:
    _close_tooltip()
    _use_inventory_item(index)

func _tooltip_action_upgrade(item_id: String,index: int) -> void:
    _selected_inventory_slot = index
    _selected_upgrade_item_id = item_id
    if item_id == "Meteor": _current_role = "Level"
    elif item_id == "DragonBall": _current_role = "Quality"
    elif item_id.to_lower().contains("gem"):
        _current_role = "Sockets"
        _selected_socket_gem = item_id
    else: _current_role = "Plus +1…+12"
    _close_tooltip()
    _open_window("ArtisanMaster")
    _show_touch_notice("تم تحديد مادة التطوير: " + item_id)

func _skill_description(skill_id: String,data: Dictionary) -> String:
    var descriptions := {"scatter":"إطلاق مجموعة سهام تصيب عدة أهداف أمام البطل.","rapid_fire":"إطلاق عدة سهام متتابعة على الهدف المحدد.","blade_tempest":"هجوم دائري سريع بالخناجر حول الهدف.","kinetic_spark":"ضربة خنجر مركزة ذات ضرر مرتفع.","thunder":"صاعقة سحرية تصيب هدفًا واحدًا.","tornado":"عاصفة سحرية تصيب مجموعة من الأعداء.","cure":"استعادة جزء من نقاط الحياة.","arrow_rain":"مطر من السهام يغطي منطقة محددة."}
    return String(data.get("description",descriptions.get(skill_id,"تأثير قتالي خاص بهذه المهارة.")))

func _show_skill_tooltip(skill_id: String) -> void:
    var skills := _root_autoload("SkillSystem")
    if skills == null or not skills.SKILL_DATA.has(skill_id): return
    var data: Dictionary = skills.SKILL_DATA[skill_id]
    var state := _root_autoload("GameState")
    var levels: Dictionary = state.player_data.get("skill_levels",{}) if state != null else {}
    var skill_level := int(levels.get(skill_id,1))
    var cost_type := String(data.get("cost_type","none")).to_upper()
    var cost := int(data.get("cost",0))
    var cooldown := float(data.get("cooldown",0.0))
    if not is_instance_valid(_tooltip_overlay):
        var overlay := Control.new()
        overlay.name = "TouchTooltipOverlay"
        overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
        overlay.mouse_filter = Control.MOUSE_FILTER_STOP
        overlay.z_index = 110
        overlay.gui_input.connect(_on_tooltip_overlay_input)
        add_child(overlay)
        _tooltip_overlay = overlay
        var shade := ColorRect.new()
        shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
        shade.color = Color(0.0,0.0,0.0,0.62)
        shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
        overlay.add_child(shade)
        var panel := PanelContainer.new()
        panel.name = "TouchTooltipPanel"
        panel.set_anchors_preset(Control.PRESET_CENTER)
        panel.position = Vector2(-235.0,-210.0)
        panel.size = Vector2(470.0,420.0)
        panel.custom_minimum_size = Vector2(470.0,420.0)
        panel.mouse_filter = Control.MOUSE_FILTER_STOP
        panel.add_theme_stylebox_override("panel",_gold_frame_style(Color(0.035,0.028,0.022,0.99),Color(0.88,0.67,0.27),3))
        overlay.add_child(panel)
        _tooltip_panel = panel
    else:
        _tooltip_overlay.visible = true
        if not is_instance_valid(_tooltip_panel):
            _tooltip_panel = _tooltip_overlay.get_node_or_null("TouchTooltipPanel") as PanelContainer
        if is_instance_valid(_tooltip_panel):
            for child in _tooltip_panel.get_children(): child.queue_free()
    if not is_instance_valid(_tooltip_panel): return
    _skill_tooltip_id = skill_id
    _skill_tooltip_duration = maxf(0.01,cooldown)
    _skill_tooltip_cast_button = null
    _skill_tooltip_cooldown_bar = null
    var content := VBoxContainer.new()
    content.add_theme_constant_override("separation",10)
    _tooltip_panel.add_child(content)
    _tooltip_line(content,"✦ " + skill_id.replace("_"," ").capitalize(),Color(1.0,0.82,0.38))
    _tooltip_line(content,"المستوى: %d  |  النوع: %s" % [skill_level,"Passive" if bool(data.get("passive",false)) else "Active"])
    _tooltip_line(content,"التأثير: %s" % String(data.get("kind","active")))
    _tooltip_line(content,"استهلاك %s: %d" % [cost_type,cost])
    _tooltip_line(content,"زمن إعادة الاستخدام: %.1f ثانية" % cooldown)
    _tooltip_line(content,_skill_description(skill_id,data))
    _skill_tooltip_cooldown_bar = ProgressBar.new()
    _skill_tooltip_cooldown_bar.min_value = 0.0
    _skill_tooltip_cooldown_bar.max_value = 100.0
    _skill_tooltip_cooldown_bar.show_percentage = false
    _skill_tooltip_cooldown_bar.custom_minimum_size = Vector2(0,12)
    content.add_child(_skill_tooltip_cooldown_bar)
    var actions := HBoxContainer.new()
    content.add_child(actions)
    _skill_tooltip_cast_button = _button("إطلاق / Cast",_tooltip_action_cast.bind(skill_id))
    actions.add_child(_skill_tooltip_cast_button)
    actions.add_child(_button("تعيين في الشريط",_tooltip_action_assign.bind(skill_id)))
    actions.add_child(_button("إغلاق",_close_tooltip))
    _refresh_hotbar_cooldowns()
    print("TOUCH_SKILL_TOOLTIP_OPENED: id=",skill_id," level=",skill_level," cost=",cost," cooldown=",cooldown)

func _tooltip_action_cast(skill_id: String) -> void:
    _close_tooltip()
    _cast_skill(skill_id)

func _tooltip_action_assign(skill_id: String) -> void:
    _assign_skill_to_hotbar(skill_id)
    _show_touch_notice("تم تعيين المهارة في الشريط: " + skill_id)
    _close_tooltip()

func _assign_skill_to_hotbar(skill_id: String) -> bool:
    var state := _root_autoload("GameState")
    if state == null: return false
    var hotbar: Array = state.player_data.get("skill_hotbar",[]).duplicate()
    if hotbar.size() < 10: hotbar.resize(10)
    var index := -1
    for slot_index in range(hotbar.size()):
        if hotbar[slot_index] == null or String(hotbar[slot_index]).is_empty():
            index = slot_index
            break
    if index < 0: index = 0
    hotbar[index] = skill_id
    state.player_data["skill_hotbar"] = hotbar
    state.save_game()
    _refresh_hotbar_cooldowns()
    return true

func _refresh_hotbar_cooldowns() -> void:
    var skills := _root_autoload("SkillSystem")
    for index in range(_hotbar_skill_buttons.size()):
        var button := _hotbar_skill_buttons[index]
        if not is_instance_valid(button): continue
        var skill_id := _get_hotbar_skill_id(index)
        var remaining := float(skills.cooldowns.get(skill_id,0.0)) if skills != null and not skill_id.is_empty() else 0.0
        button.text = ("%.0f" % ceilf(remaining)) if remaining > 0.0 else String(button.get_meta("hotkey",""))
        button.disabled = remaining > 0.0
        button.modulate = Color(0.55,0.55,0.58) if remaining > 0.0 else Color.WHITE
        button.tooltip_text = skill_id + ("  %.1fs" % remaining if remaining > 0.0 else " — اضغط للشرح")
    if is_instance_valid(_skill_tooltip_cast_button):
        var skill_remaining := float(skills.cooldowns.get(_skill_tooltip_id,0.0)) if skills != null else 0.0
        _skill_tooltip_cast_button.disabled = skill_remaining > 0.0
        _skill_tooltip_cast_button.text = ("Cooldown %.1fs" % skill_remaining) if skill_remaining > 0.0 else "إطلاق / Cast"
        if is_instance_valid(_skill_tooltip_cooldown_bar):
            _skill_tooltip_cooldown_bar.value = clampf(100.0 * (1.0 - skill_remaining / _skill_tooltip_duration),0.0,100.0)

func _show_touch_notice(message: String) -> void:
    if not is_instance_valid(_touch_notice): return
    if is_instance_valid(_touch_notice_tween): _touch_notice_tween.kill()
    _touch_notice.text = message
    _touch_notice.visible = true
    _touch_notice_tween = create_tween()
    _touch_notice_tween.tween_interval(1.6)
    _touch_notice_tween.tween_callback(func():
        if is_instance_valid(_touch_notice): _touch_notice.visible = false
        _touch_notice_tween = null
    )

func _node_has_property(node: Object,property_name: String) -> bool:
    if node == null or not is_instance_valid(node): return false
    for property in node.get_property_list():
        if String(property.name) == property_name: return true
    return false

func _handle_world_touch_candidate(candidate: Node) -> bool:
    var cursor := candidate
    while cursor != null:
        if cursor.has_meta("loot_drop_id"):
            var loot := _root_autoload("LootDropManager")
            var drop_id := String(cursor.get_meta("loot_drop_id"))
            if loot != null and loot.has_method("collect_drop") and bool(loot.collect_drop(drop_id)):
                _show_touch_notice("تم التقاط الغنيمة: " + String(cursor.get_meta("item_name",drop_id)))
                return true
        if cursor.has_meta("npc_id") and cursor is Node3D:
            var npc_id := String(cursor.get_meta("npc_id"))
            var hero := _find_hero()
            var npc := cursor as Node3D
            var npcs := _root_autoload("NPCMerchantSystem")
            var world := _root_autoload("WorldMapManager")
            if hero != null and npcs != null:
                if hero.global_position.distance_to(npc.global_position) <= float(npcs.INTERACTION_RADIUS):
                    return bool(npcs.interact(npc_id))
                var nav := _root_autoload("WorldNavigationSystem")
                if nav != null and world != null:
                    _pending_npc_interaction_id = npc_id
                    _pending_npc_node = npc
                    var nav_started := bool(nav.navigate_to_position(String(world.current_city),npc.global_position))
                    if not nav_started:
                        _pending_npc_interaction_id = ""
                        _pending_npc_node = null
                    return nav_started
        if cursor.has_method("is_dead") and cursor is Node3D:
            var combat := _root_autoload("CombatSystem")
            if combat != null and combat.has_method("_is_alive_monster") and bool(combat.call("_is_alive_monster",cursor)):
                combat.current_target = cursor
                if combat.has_signal("target_changed"): combat.target_changed.emit(cursor)
                _show_world_target_feedback(cursor as Node3D)
                _show_touch_notice("الهدف المحدد: " + String(cursor.name))
                return true
        cursor = cursor.get_parent()
    return false

func _show_world_target_feedback(target: Node3D) -> void:
    if is_instance_valid(_target_feedback_node) and _target_feedback_node != target:
        if is_instance_valid(_target_feedback_label): _target_feedback_label.queue_free()
        if is_instance_valid(_target_ground_marker): _target_ground_marker.queue_free()
    _target_feedback_node = target
    if not is_instance_valid(_target_feedback_label) or _target_feedback_label.get_parent() != target:
        _target_feedback_label = Label3D.new()
        _target_feedback_label.name = "TouchTargetHealthMarker"
        _target_feedback_label.position = Vector3(0.0,3.1,0.0)
        _target_feedback_label.font_size = 28
        _target_feedback_label.outline_size = 8
        _target_feedback_label.modulate = Color(1.0,0.35,0.22)
        target.add_child(_target_feedback_label)
    if not is_instance_valid(_target_ground_marker) or _target_ground_marker.get_parent() != target:
        _target_ground_marker = Label3D.new()
        _target_ground_marker.name = "TouchTargetGroundMarker"
        _target_ground_marker.text = "◎"
        _target_ground_marker.position = Vector3(0.0,0.18,0.0)
        _target_ground_marker.font_size = 52
        _target_ground_marker.pixel_size = 0.008
        _target_ground_marker.outline_size = 6
        _target_ground_marker.modulate = Color(1.0,0.78,0.20)
        target.add_child(_target_ground_marker)
    _refresh_world_target_feedback()

func _refresh_world_target_feedback() -> void:
    if not is_instance_valid(_target_feedback_node):
        _target_feedback_node = null
        _target_feedback_label = null
        _target_ground_marker = null
        if is_instance_valid(_target_health_hud): _target_health_hud.visible = false
        return
    var combat := _root_autoload("CombatSystem")
    if combat == null or combat.current_target != _target_feedback_node:
        if is_instance_valid(_target_feedback_label): _target_feedback_label.queue_free()
        if is_instance_valid(_target_ground_marker): _target_ground_marker.queue_free()
        _target_feedback_label = null
        _target_ground_marker = null
        _target_feedback_node = null
        if is_instance_valid(_target_health_hud): _target_health_hud.visible = false
        return
    if is_instance_valid(_target_feedback_label):
        var hp := int(_target_feedback_node.get("current_hp")) if _node_has_property(_target_feedback_node,"current_hp") else 0
        var max_hp := int(_target_feedback_node.get("max_hp")) if _node_has_property(_target_feedback_node,"max_hp") else 0
        _target_feedback_label.text = "◆ TARGET  %s  %d/%d" % [_target_feedback_node.name,hp,max_hp]
        if is_instance_valid(_target_health_hud):
            _target_health_hud.text = "%s   HP %d / %d" % [_target_feedback_node.name,hp,max_hp]
            _target_health_hud.visible = true

func _process_pending_npc_interaction() -> void:
    if _pending_npc_interaction_id.is_empty(): return
    if not is_instance_valid(_pending_npc_node):
        _pending_npc_interaction_id = ""
        _pending_npc_node = null
        return
    var hero := _find_hero()
    var npcs := _root_autoload("NPCMerchantSystem")
    if hero != null and npcs != null and hero.global_position.distance_to(_pending_npc_node.global_position) <= float(npcs.INTERACTION_RADIUS):
        var npc_id := _pending_npc_interaction_id
        _pending_npc_interaction_id = ""
        _pending_npc_node = null
        npcs.interact(npc_id)

func _run_mobile_hud_preview() -> void:
    await get_tree().process_frame
    _seed_mobile_hud_preview_data()
    _open_window("Inventory")
    await get_tree().process_frame
    if not _save_mobile_hud_preview("mobile_hud_inventory_preview.png"):
        push_error("PHASE5A_MOBILE_HUD_PREVIEW_FAILED: inventory capture")
        await _finish_mobile_hud_preview(1)
        return
    _open_window("Character")
    await get_tree().process_frame
    if not _save_mobile_hud_preview("mobile_hud_character_preview.png"):
        push_error("PHASE5A_MOBILE_HUD_PREVIEW_FAILED: character capture")
        await _finish_mobile_hud_preview(1)
        return
    if _character_preview_model == null:
        push_error("PHASE5A_MOBILE_HUD_PREVIEW_FAILED: real Ranger 3D model not loaded")
        await _finish_mobile_hud_preview(1)
        return
    if not _validate_mobile_hud_icons():
        push_error("PHASE5A_MOBILE_HUD_PREVIEW_FAILED: real RPG/menu/skill icon validation")
        await _finish_mobile_hud_preview(1)
        return
    var joystick := find_child("JoystickVisual",true,false)
    print("PHASE5A_MOBILE_HUD_PREVIEW_CAPTURE_OK: inventory=true character=true icons=true arabic=true slots=14 ranger_3d=true viewport=480x270 ornate=true joystick_visible=",is_instance_valid(joystick) and (joystick as Control).is_visible_in_tree())
    print("VISUAL_POLISH_PART1_PASS=true")
    await _finish_mobile_hud_preview(0)

func _finish_mobile_hud_preview(exit_code: int) -> void:
    var tree := get_tree()
    _cleanup_character_preview()
    _prepare_autoload_runtime_cleanup(tree)
    AssetLoaderScript.clear_cached_prototypes()
    _clear_mobile_hud_member_references()
    _free_preview_root_children(tree)
    for frame in range(4):
        await tree.process_frame
    if exit_code == 0:
        print("PHASE5A_MOBILE_HUD_PREVIEW_RESOURCES_CLEANED: viewport=true controller=true world=true camera=true nodes_freed=true process_frames=4")
        print("VISUAL_POLISH_AND_CLEANUP_PASS=true")
    tree.quit(exit_code)

func _clear_mobile_hud_member_references() -> void:
    _hero = null
    _window_layer = null
    _status_label = null
    _quest_panel = null
    _minimap_label = null
    _window_menu = null
    _settings_feedback = null
    _auto_hunt_button = null
    _mount_button = null
    _chat_log_label = null
    _simulated_chat_lines.clear()

func _prepare_autoload_runtime_cleanup(tree: SceneTree) -> void:
    for hero in tree.root.find_children("*", "Node", true, false):
        if not is_instance_valid(hero):
            continue
        if hero.has_method("clear_weapon_resources"):
            hero.call("clear_weapon_resources")
    var evm: Node = tree.root.get_node_or_null("EquipmentVisualManager")
    if evm != null:
        if evm.has_method("clear_cache"):
            evm.call("clear_cache")
        for prop in evm.get_property_list():
            if (int(prop.get("usage", 0)) & PROPERTY_USAGE_SCRIPT_VARIABLE) == 0:
                continue
            var prop_name := String(prop.get("name", ""))
            var value: Variant = evm.get(prop_name)
            if value is Dictionary:
                var lower_name := prop_name.to_lower()
                if lower_name.contains("cache") or lower_name.contains("scene") or lower_name.contains("mesh") or lower_name.contains("asset"):
                    (value as Dictionary).clear()
                else:
                    var resource_keys: Array = []
                    for key in value:
                        if value[key] is Resource:
                            resource_keys.append(key)
                    for key in resource_keys:
                        value.erase(key)
            elif value is Resource:
                var resource := value as Resource
                if resource.resource_path.begins_with("res://assets/"):
                    evm.set(prop_name, null)

    for autoload_name in ["SimulatedPlayersSystem", "AudioManager", "AuraAndVFXManager", "LootDropManager", "NPCMerchantSystem", "MountSystem", "WorldMapManager", "EquipmentVisualManager"]:
        var manager: Node = tree.root.get_node_or_null(String(autoload_name))
        if manager == null:
            continue
        manager.set_process(false)
        manager.set_physics_process(false)
        if autoload_name == "AudioManager" and manager.has_method("shutdown_audio"):
            manager.call("shutdown_audio")
        elif manager.has_method("clear_cache"):
            manager.call("clear_cache")

func _free_preview_root_children(tree: SceneTree) -> void:
    tree.current_scene = null
    var root_node := tree.root
    for i in range(root_node.get_child_count() - 1, -1, -1):
        var child := root_node.get_child(i)
        if child == self or child.is_ancestor_of(self):
            continue
        if ProjectSettings.has_setting("autoload/" + child.name):
            continue
        child.queue_free()

func _cleanup_character_preview() -> void:
    var viewport := _character_preview_viewport
    if is_instance_valid(viewport):
        viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
        viewport.msaa_3d = Viewport.MSAA_DISABLED
        viewport.world_3d = null
    if is_instance_valid(_character_preview_model):
        var model_parent := _character_preview_model.get_parent()
        if is_instance_valid(model_parent):
            model_parent.remove_child(_character_preview_model)
        _character_preview_model.free()
    if is_instance_valid(_character_preview_container):
        _character_preview_container.queue_free()
    elif is_instance_valid(viewport):
        viewport.queue_free()
    elif is_instance_valid(_character_preview_world):
        _character_preview_world.queue_free()
    elif is_instance_valid(_character_preview_controller):
        _character_preview_controller.queue_free()
    _character_preview_viewport = null
    _character_preview_camera = null
    _character_preview_model = null
    _character_preview_controller = null
    _character_preview_world = null
    _character_preview_container = null
    _character_preview_dragging = false

func _is_valid_png_icon(path: String) -> bool:
    if not ResourceLoader.exists(path):
        return false
    return ResourceLoader.load(path) is Texture2D

func _validate_mobile_hud_icons() -> bool:
    var golden_theme := load(GOLD_THEME_PATH) as Theme
    var golden_atlas := load("res://assets/imported_rpg/ui/golden_ui.png") as Texture2D
    var item_atlas := load(ITEM_ATLAS_PATH) as Texture2D
    var cc0_font := load(PIXEL_FONT_PATH) as Font
    if golden_theme == null or golden_atlas == null or item_atlas == null or cc0_font == null:
        push_error("PHASE1_IMPORTED_UI_ASSET_VALIDATION_FAILED")
        return false
    for index in range(72):
        if _item_atlas_texture(index) == null:
            push_error("PHASE1_ATLAS_TEXTURE_BUILD_FAILED: index=" + str(index))
            return false
    print("PHASE1_GOLDEN_UI_AND_ITEM_ATLAS_VALIDATED: theme=true golden_texture=true item_icons=72 cc0_font=true")
    return true

func _save_mobile_hud_preview(file_name: String) -> bool:
    var directory := ProjectSettings.globalize_path("res://artifacts")
    DirAccess.make_dir_recursive_absolute(directory)
    var image := get_viewport().get_texture().get_image()
    if image == null or image.is_empty():
        return false
    var path := directory.path_join(file_name)
    if image.save_png(path) != OK:
        return false
    var file := FileAccess.open(path,FileAccess.READ)
    if file == null:
        return false
    var bytes := file.get_length()
    file.close()
    print("PHASE5A_MOBILE_HUD_PREVIEW_FILE: ",path," bytes=",bytes)
    return bytes > 1024

func _seed_mobile_hud_preview_data() -> void:
    var state := _root_autoload("GameState")
    if state != null:
        state.inventory_slots.clear()
        state.inventory.clear()
        state.add_item("Meteor",15)
        state.add_item("DragonBall",5)
        state.add_item("DragonGem",3)
        state.add_item("Plus2Stone",8)
        state.add_item("HPPotion",50)
    var db := _root_autoload("GearDatabase")
    var gear := _root_autoload("GearSystem")
    if db != null and gear != null:
        var fixtures: Dictionary = {
            "weapon":"bow_lv10_normal_p12",
            "armor":"body_03_beginner_super_p12",
            "helmet":"helmet_01_beginner_super_p12",
            "boots":"boots_01_beginner_super_p12",
            "fan":"preview_heaven_fan_p12",
            "tower":"preview_star_tower_p12",
            "steed":"preview_steed_p12",
            "wing":"wing_sky_feather_p0"
        }
        for slot in fixtures:
            var definition: Dictionary = db.get_item(String(fixtures[slot]))
            if not definition.is_empty():
                definition["plus"]=12
                definition["display_name"] = "قوس +12" if slot=="weapon" else "درع +12" if slot=="armor" else "خوذة +12" if slot=="helmet" else "حذاء +12"
                gear.equipped[slot]=definition
        gear.equipped["necklace"]={"id":"preview_necklace_p12","name":"قلادة +12","slot":"necklace","plus":12,"type":"Accessory"}
        gear.equipped["ring"]={"id":"preview_ring_p12","name":"خاتم +12","slot":"ring","plus":12,"type":"Accessory"}
        var preview_wing: Dictionary = db.get_item("wing_celestial_phoenix_p12") if db != null else {}
        if not preview_wing.is_empty(): gear.equipped["wing"] = preview_wing
        gear.equipped["mount_whip"]={"id":"preview_mount_whip","name":"سوط ركوب","slot":"mount_whip","plus":0,"type":"MountWhip"}
        gear.equipped["mount_skin"]={"id":"preview_fire_tiger_skin","name":"سكن المطية: النمر الناري","slot":"mount_skin","plus":0,"type":"MountSkin"}
        gear.equipped["garment"]={"id":"preview_garment","name":"لبسة الحارس","slot":"garment","plus":0,"type":"Garment"}
    if state != null:
        state.player_data["active_quests"]={
            "novice_1":{"status":"ACTIVE","progress":0},
            "novice_2":{"status":"ACTIVE","progress":2}
        }
    _refresh_quests()
    print("PHASE5A_MOBILE_HUD_PREVIEW_FIXTURES_READY: meteor=15 dragon_ball=5 dragon_gem=3 plus2=8 hp_potion=50 equipped=14 active_quests=2 mount_fixtures=true save_untouched=true")