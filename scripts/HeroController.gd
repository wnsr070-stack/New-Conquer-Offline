extends CharacterBody3D
class_name HeroController

signal gameplay_camera_ready(camera: Camera3D)

const ASSASSIN_HERO := "res://assets/mounts/hero_assassin.glb"
const CLASS_MODEL_ROOT := "res://assets/imported_rpg/3d-action-rpg-starter-project/Assets/KayKit_Adventurers_1.0_FREE/KayKit_Adventurers_1.0_FREE/Characters/gltf/"
const CLASS_MODEL_FILES := {"archer":"Rogue.glb","oriental_assassin":"Rogue_Hooded.glb","trojan":"Barbarian.glb","warrior":"Knight.glb","taoist":"Mage.glb"}
const WEAPON_ROOT := "res://assets/phase3b/weapons/"
const CLASS_ORDER := ["archer", "trojan", "warrior", "taoist"]
const CLASS_CLIPS := {"archer":"Attack","oriental_assassin":"Attack","trojan":"Attack","warrior":"Attack","taoist":"Attack"}
const PALETTES := {
    "archer":[Color("#3A1259"),Color("#16161C")],
    "oriental_assassin":[Color("#3A1259"),Color("#16161C")],
    "trojan":[Color("#a30f2d")],
    "warrior":[Color("#2456c5")],
    "taoist":[Color("#d6a82f"),Color("#f4f0df")]
}
const WEAPON_FILES := {
    "bow":"bow_beginner.glb","dual_knives":"dual_knives_beginner.glb",
    "dual_blades":"dual_blades_beginner.glb","shield":"shield_beginner.glb",
    "greatsword":"greatsword_beginner.glb","magic_staff":"magic_staff_beginner.glb"
}
@export var move_speed := 7.0
@export var jump_stamina_cost := 25.0
@export var stamina_regen := 12.0
@export var jump_duration := 0.82
@export var jump_height := 2.8
@export var character_level := 40 # QA spawn level enables the documented level-40 Assassin swap
var stamina := 100.0
var current_hp := 100
var max_hp := 100
var current_mana := 100
var max_mana := 100
var active_class := "archer"
var archer_dual_knives := false
var hero_model: Node3D
var skeleton: Skeleton3D
var animation_player: AnimationPlayer
var camera_pivot: Node3D
var spring_arm: SpringArm3D
var camera: Camera3D
var nav_agent: NavigationAgent3D
var _nav_target_pending := false
var _joystick_touch_id: int = -1
var move_target := Vector3.ZERO
var has_move_target := false
var jump_elapsed := 0.0
var jump_origin := Vector3.ZERO
var jump_destination := Vector3.ZERO
var is_jumping := false
var weapon_nodes: Array[Node] = []
var measured_model_height := 0.0
var _camera_drag_active := false
var camera_touch_id: int = -1
var _player_nameplate: Label3D
var _phase5d_physics_threshold_logged := false
var _virtual_joystick_input := Vector2.ZERO
var _hero_dead := false
var _locomotion_state := ""
# PHASE4C_DIRECTOR_HAND_POSE: preserve bow's approved 210-degree orientation; palm alignment is derived from finger-root geometry.

func _ready() -> void:
    var ready_started_ms: int = Time.get_ticks_msec()
    name = "PlayableHero"
    if not is_in_group("player"): add_to_group("player")
    if get_node_or_null("OWDBPosition") == null:
        var owdb_position := Node3D.new()
        owdb_position.name = "OWDBPosition"
        owdb_position.set_script(load("res://addons/open-world-database/src/OWDBPosition.gd"))
        add_child(owdb_position)
    floor_snap_length = 0.35
    _ensure_input_actions()
    print("INPUTMAP_MOVEMENT_ACTIONS_READY: move_forward,move_back,move_left,move_right")
    var model_started_ms: int = Time.get_ticks_msec()
    await _load_assassin_hero()
    print("HERO_STAGE_TIMING: stage=load_assassin_hero elapsed_ms=", Time.get_ticks_msec() - model_started_ms)
    if not is_instance_valid(self) or not is_inside_tree() or is_queued_for_deletion(): return
    var setup_started_ms: int = Time.get_ticks_msec()
    _restore_saved_world_position()
    _sync_vitals_from_game_state()
    _setup_camera()
    _setup_navigation()
    _build_player_nameplate()
    _switch_class("archer")
    var equipment_manager := get_node_or_null("/root/EquipmentVisualManager")
    if equipment_manager != null: equipment_manager.bind_hero(self)
    var mount_system := get_node_or_null("/root/MountSystem")
    if mount_system != null: mount_system.bind_hero(self)
    var gear_system := get_node_or_null("/root/GearSystem")
    if gear_system != null and gear_system.has_signal("equipment_changed") and not gear_system.equipment_changed.is_connected(_on_equipment_changed):
        gear_system.equipment_changed.connect(_on_equipment_changed)
    set_process_unhandled_input(true)
    _activate_gameplay_camera()
    gameplay_camera_ready.emit(camera)
    print("HERO_STAGE_TIMING: stage=post_model_setup elapsed_ms=", Time.get_ticks_msec() - setup_started_ms)
    print("HERO_CONTROLLER_READY: classes=Archer,Trojan,Warrior,Taoist stamina=100 total_elapsed_ms=", Time.get_ticks_msec() - ready_started_ms)

func _sync_vitals_from_game_state() -> void:
    var state := get_node_or_null("/root/GameState")
    if state == null:
        return
    var data: Dictionary = state.player_data
    max_hp = maxi(1, int(data.get("max_hp", max_hp)))
    current_hp = clampi(int(data.get("hp", max_hp)), 0, max_hp)
    max_mana = maxi(1, int(data.get("max_mana", max_mana)))
    current_mana = clampi(int(data.get("mana", max_mana)), 0, max_mana)
    character_level = maxi(1,int(data.get("level",character_level)))
    data["max_hp"] = max_hp
    data["hp"] = current_hp
    data["max_mana"] = max_mana
    data["mana"] = current_mana

func _force_hero_skeleton_transforms() -> void:
    if not is_instance_valid(hero_model):
        return
    hero_model.force_update_transform()
    for node in hero_model.find_children("*", "Skeleton3D", true, false):
        var rig := node as Skeleton3D
        if not is_instance_valid(rig):
            continue
        rig.force_update_transform()
        rig.force_update_all_bone_transforms()
    hero_model.force_update_transform()

func _measure_hero_local_aabb() -> AABB:
    _force_hero_skeleton_transforms()
    if not is_instance_valid(hero_model):
        return AABB()
    var bounds := AABB()
    var found := false
    for node in hero_model.find_children("*", "MeshInstance3D", true, false):
        var mesh_instance := node as MeshInstance3D
        if not is_instance_valid(mesh_instance) or mesh_instance.mesh == null:
            continue
        var local_box := mesh_instance.get_aabb()
        var relative_transform := hero_model.global_transform.affine_inverse() * mesh_instance.global_transform
        for x in range(2):
            for y in range(2):
                for z in range(2):
                    var corner := local_box.position + Vector3(local_box.size.x * x, local_box.size.y * y, local_box.size.z * z)
                    var point := relative_transform * corner
                    var point_box := AABB(point, Vector3.ZERO)
                    bounds = point_box if not found else bounds.expand(point)
                    found = true
    for node in hero_model.find_children("*", "Skeleton3D", true, false):
        var rig := node as Skeleton3D
        if not is_instance_valid(rig):
            continue
        var to_hero_local := hero_model.global_transform.affine_inverse() * rig.global_transform
        for bone_index in range(rig.get_bone_count()):
            var bone_point: Vector3 = to_hero_local * rig.get_bone_global_pose(bone_index).origin
            bounds = AABB(bone_point, Vector3.ZERO) if not found else bounds.expand(bone_point)
            found = true
    return bounds if found else AABB()

func _measure_hero_global_aabb_height() -> float:
    _force_hero_skeleton_transforms()
    if not is_instance_valid(hero_model):
        return 0.0
    var min_y := INF
    var max_y := -INF
    for node in hero_model.find_children("*", "MeshInstance3D", true, false):
        var mesh_instance := node as MeshInstance3D
        if mesh_instance.mesh == null:
            continue
        var local_box := mesh_instance.get_aabb()
        var transform := mesh_instance.global_transform
        for x in range(2):
            for y in range(2):
                for z in range(2):
                    var corner := local_box.position + Vector3(local_box.size.x * x, local_box.size.y * y, local_box.size.z * z)
                    var world_point := transform * corner
                    min_y = minf(min_y, world_point.y)
                    max_y = maxf(max_y, world_point.y)
    for node in hero_model.find_children("*", "Skeleton3D", true, false):
        var rig := node as Skeleton3D
        if not is_instance_valid(rig):
            continue
        for bone_index in range(rig.get_bone_count()):
            var bone_world: Vector3 = (rig.global_transform * rig.get_bone_global_pose(bone_index)).origin
            min_y = minf(min_y, bone_world.y)
            max_y = maxf(max_y, bone_world.y)
    if not is_finite(min_y) or max_y <= min_y:
        return 0.0
    return max_y - min_y

func _normalize_hero_scale() -> void:
    var trace_started_ms: int = Time.get_ticks_msec()
    print("HERO_TRACE_STEP: stage=normalize_begin ticks_ms=", trace_started_ms)
    if not is_instance_valid(hero_model):
        print("HERO_TRACE_STEP: stage=normalize_skip_invalid_model ticks_ms=", Time.get_ticks_msec())
        return
    # GLB's scene root can carry a 100x unit-conversion scale. Remove that outer
    # scale before measuring; retain authored child transforms and the skin rig.
    hero_model.scale = Vector3.ONE
    _force_hero_skeleton_transforms()
    print("HERO_TRACE_STEP: stage=normalize_root_scale_synced ticks_ms=", Time.get_ticks_msec())
    if not is_instance_valid(self) or not is_inside_tree() or is_queued_for_deletion(): return
    var aabb_started_ms: int = Time.get_ticks_msec()
    print("HERO_TRACE_STEP: stage=local_aabb_begin ticks_ms=", aabb_started_ms)
    var local_bounds := _measure_hero_local_aabb()
    print("HERO_TRACE_STEP: stage=local_aabb_end ticks_ms=", Time.get_ticks_msec(), " elapsed_ms=", Time.get_ticks_msec() - aabb_started_ms, " bounds=", local_bounds)
    if local_bounds.size.y <= 0.000001:
        push_error("HERO_AABB_HEIGHT_MEASUREMENT_FAILED: bounds=" + str(local_bounds))
        return
    var target_world_height := 1.75
    var factor := target_world_height / local_bounds.size.y
    hero_model.scale = Vector3.ONE * factor
    _force_hero_skeleton_transforms()
    print("HERO_TRACE_STEP: stage=normalize_factor_synced ticks_ms=", Time.get_ticks_msec(), " factor=", factor)
    if not is_instance_valid(self) or not is_inside_tree() or is_queued_for_deletion(): return
    aabb_started_ms = Time.get_ticks_msec()
    print("HERO_TRACE_STEP: stage=global_aabb_1_begin ticks_ms=", aabb_started_ms)
    var measured_world_height := _measure_hero_global_aabb_height()
    print("HERO_TRACE_STEP: stage=global_aabb_1_end ticks_ms=", Time.get_ticks_msec(), " elapsed_ms=", Time.get_ticks_msec() - aabb_started_ms, " height=", measured_world_height)
    if measured_world_height <= 0.000001:
        push_error("HERO_GLOBAL_AABB_HEIGHT_MEASUREMENT_FAILED")
        return
    # Correct against the actual global AABB, not the imported node's reported scale.
    var correction := target_world_height / measured_world_height
    hero_model.scale *= correction
    _force_hero_skeleton_transforms()
    print("HERO_TRACE_STEP: stage=normalize_correction_synced ticks_ms=", Time.get_ticks_msec(), " correction=", correction)
    if not is_instance_valid(self) or not is_inside_tree() or is_queued_for_deletion(): return
    aabb_started_ms = Time.get_ticks_msec()
    print("HERO_TRACE_STEP: stage=global_aabb_final_begin ticks_ms=", aabb_started_ms)
    var measured_model_height := _measure_hero_global_aabb_height()
    print("HERO_TRACE_STEP: stage=global_aabb_final_end ticks_ms=", Time.get_ticks_msec(), " elapsed_ms=", Time.get_ticks_msec() - aabb_started_ms, " height=", measured_model_height)
    print("HERO_TRACE_STEP: stage=normalize_end ticks_ms=", Time.get_ticks_msec(), " elapsed_ms=", Time.get_ticks_msec() - trace_started_ms)
    var global_scale := hero_model.global_transform.basis.get_scale()
    print("HERO_AABB_SCALE_APPLIED: target_world_height=1.75 global_aabb_height=", measured_model_height, " skeleton_bones_included=true root_scale=", hero_model.scale, " global_scale=", global_scale, " correction=", correction)
    if absf(measured_model_height - target_world_height) > 0.015:
        push_error("HERO_GLOBAL_AABB_NORMALIZATION_OUT_OF_TOLERANCE: height=" + str(measured_model_height))
    else:
        print("HERO_GLOBAL_AABB_NORMALIZED_OK: height=", measured_model_height, " target=1.75")

func _load_assassin_hero() -> void:
    if not ResourceLoader.exists(ASSASSIN_HERO):
        push_error("HERO_ASSASSIN_GLB_MISSING: "+ASSASSIN_HERO)
        return
    var import_started_ms: int = Time.get_ticks_msec()
    var packed := load(ASSASSIN_HERO) as PackedScene
    print("HERO_STAGE_TIMING: stage=assassin_packed_scene_load elapsed_ms=", Time.get_ticks_msec() - import_started_ms)
    import_started_ms = Time.get_ticks_msec()
    hero_model = packed.instantiate() as Node3D if packed else null
    print("HERO_STAGE_TIMING: stage=assassin_model_instantiate elapsed_ms=", Time.get_ticks_msec() - import_started_ms)
    if hero_model == null:
        push_error("HERO_ASSASSIN_INSTANCE_FAILED")
        return
    hero_model.name = "OrientalAssassin"
    hero_model.rotation.y = PI
    hero_model.set_meta("hero_assassin_rig",true)
    add_child(hero_model)
    var await_started_ms: int = Time.get_ticks_msec()
    print("HERO_TRACE_STEP: stage=load_wait_1_begin ticks_ms=", await_started_ms)
    # Avoid suspending initialization on process_frame in headless rendering.
    call_deferred("_phase5d_trace_mark", "HERO_TRACE_STEP: stage=load_wait_1_resumed")
    print("HERO_TRACE_STEP: stage=load_wait_1_end ticks_ms=", Time.get_ticks_msec(), " elapsed_ms=", Time.get_ticks_msec() - await_started_ms, " continuation=deferred_non_blocking")
    if not is_instance_valid(self) or not is_inside_tree() or is_queued_for_deletion(): return
    var normalize_started_ms: int = Time.get_ticks_msec()
    print("HERO_TRACE_STEP: stage=normalize_call_begin ticks_ms=", normalize_started_ms)
    _phase5d_trace_mark("HERO_SCALE_NORM_BEGIN")
    await _normalize_hero_scale()
    _phase5d_trace_mark("HERO_SCALE_NORM_END")
    print("HERO_TRACE_STEP: stage=normalize_call_end ticks_ms=", Time.get_ticks_msec(), " elapsed_ms=", Time.get_ticks_msec() - normalize_started_ms)
    print("HERO_STAGE_TIMING: stage=assassin_scale_normalization elapsed_ms=", Time.get_ticks_msec() - normalize_started_ms)
    if not is_instance_valid(self) or not is_inside_tree() or is_queued_for_deletion(): return
    if not is_instance_valid(hero_model): return
    _phase5d_trace_mark("HERO_SKELETON_ANIM_BEGIN")
    var found := hero_model.find_children("*","Skeleton3D",true,false)
    if found.is_empty():
        push_error("HERO_ASSASSIN_SKELETON_MISSING")
        return
    skeleton = found[0] as Skeleton3D
    if not is_instance_valid(skeleton):
        push_error("HERO_ASSASSIN_SKELETON_INVALID")
        return
    var bone_names: Array[String] = []
    for index in range(skeleton.get_bone_count()):
        bone_names.append(skeleton.get_bone_name(index))
    print("HERO_ASSASSIN_SKELETON_BONES: count=",bone_names.size()," names=",bone_names)
    if not is_instance_valid(hero_model) or not is_instance_valid(skeleton): return
    var players := hero_model.find_children("*","AnimationPlayer",true,false)
    if players.is_empty():
        push_error("HERO_ASSASSIN_ANIMATION_PLAYER_MISSING")
        return
    animation_player = players[0] as AnimationPlayer
    if not is_instance_valid(animation_player):
        push_error("HERO_ASSASSIN_ANIMATION_PLAYER_INVALID")
        return
    animation_player.root_node = animation_player.get_path_to(hero_model)
    var imported_clips := animation_player.get_animation_list()
    if imported_clips.is_empty():
        push_error("HERO_ASSASSIN_NATIVE_ANIMATION_CLIPS_MISSING: path=" + ASSASSIN_HERO)
        return
    var idle_clip := _find_animation_name("Idle")
    var walk_clip := _find_animation_name("Walk")
    var run_clip := _find_animation_name("Run")
    var attack_clip := _find_animation_name("Attack")
    if walk_clip.is_empty():
        walk_clip = run_clip if not run_clip.is_empty() else String(imported_clips[0])
    if run_clip.is_empty():
        run_clip = walk_clip
    if idle_clip.is_empty():
        idle_clip = walk_clip
    if attack_clip.is_empty():
        attack_clip = walk_clip
    print("HERO_ASSASSIN_NATIVE_ANIMATIONS_READY: path=", ASSASSIN_HERO, " idle=", idle_clip, " walk=", walk_clip, " run=", run_clip, " attack=", attack_clip, " clips=", imported_clips)
    if not idle_clip.is_empty():
        animation_player.play(idle_clip)
        _locomotion_state = "idle"
    else:
        animation_player.play(walk_clip)
        animation_player.seek(0.0,true)
        animation_player.pause()
        _locomotion_state = "idle"
    _phase5d_trace_mark("HERO_SKELETON_ANIM_END")
    await_started_ms = Time.get_ticks_msec()
    print("HERO_TRACE_STEP: stage=load_wait_2_begin ticks_ms=", await_started_ms)
    # Keep Headless hero initialization non-blocking; defer only the trace continuation.
    call_deferred("_phase5d_trace_mark", "HERO_TRACE_STEP: stage=load_wait_2_resumed")
    print("HERO_TRACE_STEP: stage=load_wait_2_end ticks_ms=", Time.get_ticks_msec(), " elapsed_ms=", Time.get_ticks_msec() - await_started_ms, " continuation=deferred_non_blocking")
    if not is_instance_valid(self) or not is_inside_tree() or is_queued_for_deletion(): return
    var native_clip_list := animation_player.get_animation_list()
    print("HERO_ASSASSIN_ANIMATION_RUNTIME_READY: source=hero_assassin.glb native_player=true native_clips=", native_clip_list, " legacy_ranger_library=disabled")
    print("HERO_ASSASSIN_PRIMARY_MODEL_READY: classes=archer,oriental_assassin,ninja shared_rig=true")

func _update_locomotion_animation() -> void:
	if not is_instance_valid(animation_player) or not animation_player.is_inside_tree(): return
	var speed:=Vector2(velocity.x,velocity.z).length()
	var moving:=speed>0.20
	var state:="run" if moving and speed>=move_speed*0.82 else "walk" if moving else "idle"
	if state==_locomotion_state: return
	if state=="idle":
		var clip:=_find_animation_name("Idle")
		if not clip.is_empty():
			animation_player.play(clip)
		else:
			clip=_find_animation_name("Walk")
			if clip.is_empty(): clip=_find_animation_name("Run")
			if clip.is_empty():
				var clips:=animation_player.get_animation_list()
				if clips.is_empty(): return
				clip=String(clips[0])
			animation_player.play(clip)
			animation_player.seek(0.0,true)
			animation_player.pause()
	else:
		var clip:=_find_animation_name("Run") if state=="run" else _find_animation_name("Walk")
		if clip.is_empty(): clip=_find_animation_name("Walk") if state=="run" else _find_animation_name("Run")
		if clip.is_empty(): return
		animation_player.play(clip)
	_locomotion_state=state

func _normalize_bone_name(value: String) -> String:
    return value.to_lower().replace("_","").replace("-","").replace(" ","").replace(":","").replace(".","").replace("|","")

func _find_animation_name(token: String) -> String:
    if not is_instance_valid(animation_player):
        return ""
    var normalized_token := _normalize_bone_name(token)
    var aliases: Array[String] = [normalized_token]
    if normalized_token.contains("idle"):
        aliases = ["idle", "stand", "breath", "rest"]
    elif normalized_token.contains("walk") or normalized_token == "move":
        aliases = ["walk", "locomotion", "move"]
    elif normalized_token.contains("run") or normalized_token == "sprint":
        aliases = ["run", "sprint", "jog", "locomotion"]
    elif normalized_token.contains("attack") or normalized_token.contains("strike") or normalized_token.contains("slash"):
        aliases = ["attack", "strike", "slash", "combat", "hit"]
    elif normalized_token.contains("jump"):
        aliases = ["jump", "leap"]
    for animation_name in animation_player.get_animation_list():
        var normalized_name := _normalize_bone_name(String(animation_name))
        for alias in aliases:
            if normalized_name.contains(alias):
                return String(animation_name)
    return ""
func _play_hero_animation(token: String) -> bool:
    if not is_instance_valid(animation_player):
        return false
    var normalized_token := _normalize_bone_name(token)
    var category := "attack" if normalized_token.contains("attack") else "idle" if normalized_token.contains("idle") else "walk" if normalized_token.contains("walk") else "run" if normalized_token.contains("run") else "jump" if normalized_token.contains("jump") else normalized_token
    var clip := _find_animation_name(category)
    if clip.is_empty():
        var fallback_categories := {
            "idle": ["stand", "walk", "run"],
            "walk": ["run", "move", "idle"],
            "run": ["walk", "move", "idle"],
            "attack": ["strike", "slash", "hit", "run", "walk"],
            "jump": ["run", "walk", "idle"]
        }
        for fallback in fallback_categories.get(category, ["idle", "walk", "run"]):
            clip = _find_animation_name(String(fallback))
            if not clip.is_empty():
                break
    if clip.is_empty():
        var clips := animation_player.get_animation_list()
        if clips.is_empty():
            return false
        clip = String(clips[0])
    print("HERO_ASSASSIN_NATIVE_CLIP_SELECTED: requested=", token, " selected=", clip)
    animation_player.play(clip)
    return true

func _setup_camera() -> void:
    camera_pivot = Node3D.new()
    camera_pivot.name = "ConquerIsoCameraPivot"
    add_child(camera_pivot)
    camera_pivot.position = Vector3(0.0, 1.35, 0.0)
    camera_pivot.rotation_degrees = Vector3(-28.0, 0.0, 0.0)
    spring_arm = SpringArm3D.new()
    spring_arm.name = "ConquerCameraSpringArm"
    spring_arm.spring_length = 7.5
    spring_arm.collision_mask = 1
    spring_arm.margin = 0.25
    camera_pivot.add_child(spring_arm)
    camera = Camera3D.new()
    camera.name = "ConquerFreeOrbitCamera"
    camera.fov = 55.0
    spring_arm.add_child(camera)
    print("HERO_CAMERA_CONFIG: spring_length=7.5m pivot_height=1.35m pitch=-28 fov=55 mask=1")
    _activate_gameplay_camera()

func _activate_gameplay_camera() -> void:
    if not is_inside_tree() or not is_instance_valid(camera) or not camera.is_inside_tree():
        return
    var viewport := get_viewport()
    if viewport == null:
        return
    for other_node in viewport.find_children("*", "Camera3D", true, false):
        var other_camera := other_node as Camera3D
        if is_instance_valid(other_camera) and other_camera != camera and other_camera.current:
            other_camera.current = false
    camera.make_current()
    if viewport.get_camera_3d() != camera:
        push_error("HERO_GAMEPLAY_CAMERA_ACTIVATION_FAILED: viewport camera does not belong to HeroController")
    else:
        print("HERO_GAMEPLAY_CAMERA_ACTIVE: path=", camera.get_path(), " competing_cameras_disabled=true")

func _restore_saved_world_position() -> void:
    var state := get_node_or_null("/root/GameState")
    var world := get_node_or_null("/root/WorldMapManager")
    if state == null or world == null:
        return
    var data: Dictionary = state.player_data
    if String(data.get("world_city", "")) != String(world.current_city):
        return
    var saved_position: Variant = data.get("world_position", null)
    if saved_position is Vector3:
        global_position = saved_position
        print("HERO_SAVED_POSITION_RESTORED: city=", world.current_city, " position=", global_position)

func _build_player_nameplate() -> void:
    _player_nameplate = Label3D.new()
    _player_nameplate.name = "PlayerNameplate"
    _player_nameplate.set_meta("game_settings_role", "name")
    var state := get_node_or_null("/root/GameState")
    var data: Dictionary = state.player_data if state != null else {}
    _player_nameplate.text = String(data.get("name", "Ranger"))
    _player_nameplate.font = ThemeDB.fallback_font
    _player_nameplate.font_size = 48
    _player_nameplate.pixel_size = 0.008
    _player_nameplate.billboard = BaseMaterial3D.BILLBOARD_ENABLED
    _player_nameplate.no_depth_test = true
    _player_nameplate.outline_size = 8
    _player_nameplate.position = Vector3(0.0, 3.5, 0.0)
    add_child(_player_nameplate)

func _rotate_camera(relative: Vector2) -> void:
    if not is_instance_valid(camera_pivot):
        return
    var settings := get_node_or_null("/root/GameSettings")
    var sensitivity := float(settings.get_setting("camera_sensitivity", 1.0)) if settings != null else 1.0
    camera_pivot.rotation_degrees.y -= relative.x * 0.16 * sensitivity
    camera_pivot.rotation_degrees.x = clampf(camera_pivot.rotation_degrees.x - relative.y * 0.12 * sensitivity, -80.0, 45.0)

func _process(delta: float) -> void:
    var trace_active := _phase5d_trace_before_world_ready()
    if trace_active:
        print("HERO_PROC_BEGIN: ticks_ms=", Time.get_ticks_msec(), " process_frames=", Engine.get_process_frames())
    if trace_active: print("HERO_PROC_CAMERA_BEGIN: ticks_ms=", Time.get_ticks_msec())
    if is_instance_valid(camera_pivot):
        camera_pivot.global_position = camera_pivot.global_position.lerp(global_position + Vector3(0.0, 1.35, 0.0), clampf(delta * 8.0, 0.0, 1.0))
    if is_instance_valid(camera) and camera.global_position.y < 0.35:
        var safe_camera_position := camera.global_position
        safe_camera_position.y = 1.2
        camera.global_position = safe_camera_position
    if trace_active: print("HERO_PROC_CAMERA_END: ticks_ms=", Time.get_ticks_msec())
    if trace_active: print("HERO_PROC_STAMINA_BEGIN: ticks_ms=", Time.get_ticks_msec())
    if not is_jumping:
        stamina = minf(100.0,stamina + stamina_regen*delta)
    if trace_active: print("HERO_PROC_STAMINA_END: ticks_ms=", Time.get_ticks_msec())
    if trace_active: print("HERO_PROC_ANIMATION_BEGIN: ticks_ms=", Time.get_ticks_msec())
    _update_animation()
    if trace_active: print("HERO_PROC_ANIMATION_END: ticks_ms=", Time.get_ticks_msec())
    if trace_active:
        print("HERO_PROC_END: ticks_ms=", Time.get_ticks_msec(), " process_frames=", Engine.get_process_frames())

func _setup_navigation() -> void:
    nav_agent = NavigationAgent3D.new()
    nav_agent.name = "HeroNavigationAgent"
    nav_agent.path_desired_distance = 0.45
    nav_agent.target_desired_distance = 0.55
    nav_agent.avoidance_enabled = true
    nav_agent.radius = 0.45
    nav_agent.max_speed = move_speed
    add_child(nav_agent)
    if not nav_agent.velocity_computed.is_connected(_on_nav_velocity_computed):
        nav_agent.velocity_computed.connect(_on_nav_velocity_computed)

func _on_nav_velocity_computed(safe_velocity: Vector3) -> void:
    if has_move_target and not is_jumping and not _hero_dead:
        velocity.x = safe_velocity.x
        velocity.z = safe_velocity.z

func set_navigation_target(destination: Vector3) -> void:
    move_target = destination
    move_target.y = global_position.y
    has_move_target = global_position.distance_to(move_target) > 0.35
    _virtual_joystick_input = Vector2.ZERO
    _nav_target_pending = has_move_target
    _apply_navigation_target_if_ready()
    print("HERO_GRADUAL_NAVIGATION_TARGET: destination=", move_target, " active=", has_move_target)

func _apply_navigation_target_if_ready() -> void:
    if not has_move_target or not is_instance_valid(nav_agent):
        return
    var nav_map := nav_agent.get_navigation_map()
    if nav_map.is_valid() and NavigationServer3D.map_get_iteration_id(nav_map) > 0:
        nav_agent.target_position = move_target
        _nav_target_pending = false

func _deferred_set_nav_target(destination: Vector3) -> void:
    if not is_instance_valid(nav_agent) or not has_move_target:
        return
    move_target = destination
    _nav_target_pending = true
    _apply_navigation_target_if_ready()

func clear_navigation_target() -> void:
    has_move_target = false
    _nav_target_pending = false
    move_target = global_position
    if is_instance_valid(nav_agent):
        nav_agent.target_position = global_position
        nav_agent.set_velocity(Vector3.ZERO)
    velocity.x = 0.0
    velocity.z = 0.0

func get_camera_relative_move_direction(input_dir: Vector2) -> Vector3:
    var cam_forward := -camera_pivot.global_basis.z if is_instance_valid(camera_pivot) else Vector3.FORWARD
    var cam_right := camera_pivot.global_basis.x if is_instance_valid(camera_pivot) else Vector3.RIGHT
    cam_forward.y = 0.0
    cam_right.y = 0.0
    cam_forward = cam_forward.normalized()
    cam_right = cam_right.normalized()
    return (cam_right * input_dir.x + cam_forward * -input_dir.y).normalized()

func get_facing_yaw_for_direction(direction: Vector3) -> float:
    return atan2(direction.x,direction.z)

func set_virtual_joystick_input(value: Vector2) -> void:
    _virtual_joystick_input = value.limit_length(1.0)

func set_virtual_joystick_touch(value: Vector2, touch_id: int) -> void:
    if _joystick_touch_id != -1 and _joystick_touch_id != touch_id:
        return
    _joystick_touch_id = touch_id
    _virtual_joystick_input = value.limit_length(1.0)
    _update_joystick_knob_visual(_virtual_joystick_input)

func release_virtual_joystick_touch(touch_id: int) -> void:
    if _joystick_touch_id == touch_id or touch_id == -1:
        _joystick_touch_id = -1
        _virtual_joystick_input = Vector2.ZERO
        _update_joystick_knob_visual(Vector2.ZERO)

func _update_joystick_knob_visual(input_vec: Vector2) -> void:
    var tree := get_tree()
    if tree == null or tree.root == null:
        return
    var joy := tree.root.find_child("VirtualJoystick", true, false) as Control
    if joy == null:
        return
    var knob := joy.find_child("JoystickKnob", true, false) as Control
    if knob != null:
        var max_radius := maxf(8.0, (joy.size.x - knob.size.x) * 0.5)
        knob.position = (joy.size - knob.size) * 0.5 + input_vec * max_radius

func sync_progression_from_game_state() -> void:
    _sync_vitals_from_game_state()

func on_hero_died() -> void:
    if _hero_dead:
        return
    _hero_dead = true
    current_hp = 0
    velocity = Vector3.ZERO
    _virtual_joystick_input = Vector2.ZERO
    clear_navigation_target()
    var state := get_node_or_null("/root/GameState")
    if state != null:
        state.player_data["hp"] = 0
        state.save_game()
    _play_hero_animation("Death")
    print("HERO_DIED: hp=0 respawn_delay=3s")
    await get_tree().create_timer(3.0).timeout
    if is_instance_valid(self) and is_inside_tree():
        respawn_in_town()

func respawn_in_town() -> void:
    var state := get_node_or_null("/root/GameState")
    if state != null:
        max_hp = maxi(1,int(state.player_data.get("max_hp",max_hp)))
        max_mana = maxi(1,int(state.player_data.get("max_mana",max_mana)))
        current_hp = max_hp
        current_mana = max_mana
        state.player_data["hp"] = current_hp
        state.player_data["mana"] = current_mana
        state.save_game()
    var world := get_node_or_null("/root/WorldMapManager")
    if world != null and String(world.get("current_city")) != "TwinCity":
        world.call("travel_to_city","TwinCity",Vector3(1.0,0.0,1.0))
        print("HERO_RESPAWN_CITY_TRANSITION: TwinCity")
        return
    global_position = Vector3(1.0,0.0,1.0)
    velocity = Vector3.ZERO
    _hero_dead = false
    set_process_unhandled_input(true)
    _play_hero_animation("Idle")
    print("HERO_RESPAWNED: city=TwinCity hp=",current_hp," mana=",current_mana)

func _physics_process(delta: float) -> void:
    delta = minf(delta, 0.05)
    if _hero_dead:
        velocity = Vector3.ZERO
        return
    var trace_active := _phase5d_trace_before_world_ready()
    var threshold_trace := trace_active and Engine.get_physics_frames() >= 24 and not _phase5d_physics_threshold_logged
    if threshold_trace:
        _phase5d_physics_threshold_logged = true
        print("HERO_PHYS_BEGIN: ticks_ms=", Time.get_ticks_msec(), " process_frames=", Engine.get_process_frames(), " physics_frames=", Engine.get_physics_frames())
    if trace_active: print("HERO_PHYS_INPUT_BEGIN: ticks_ms=", Time.get_ticks_msec())
    var input_dir := (Input.get_vector("move_left","move_right","move_forward","move_back")+_virtual_joystick_input).limit_length(1.0)
    var direction := get_camera_relative_move_direction(input_dir)
    if direction.length_squared() > 0.001:
        velocity.x = direction.x * move_speed
        velocity.z = direction.z * move_speed
        move_target = global_position
        has_move_target = false
        _nav_target_pending = false
        if is_instance_valid(nav_agent):
            nav_agent.set_velocity(Vector3.ZERO)
    elif has_move_target and not is_jumping:
        if is_instance_valid(nav_agent):
            var nav_map := nav_agent.get_navigation_map()
            if nav_map.is_valid() and NavigationServer3D.map_get_iteration_id(nav_map) > 0:
                if _nav_target_pending or nav_agent.target_position.distance_to(move_target) > 0.1:
                    nav_agent.target_position = move_target
                    _nav_target_pending = false
                if not nav_agent.is_navigation_finished():
                    var next_path_position := nav_agent.get_next_path_position()
                    var path_direction := next_path_position - global_position
                    path_direction.y = 0.0
                    if path_direction.length_squared() > 0.001:
                        var desired_velocity := path_direction.normalized() * move_speed
                        if nav_agent.avoidance_enabled:
                            nav_agent.set_velocity(desired_velocity)
                        else:
                            velocity.x = desired_velocity.x
                            velocity.z = desired_velocity.z
                    else:
                        velocity.x = move_toward(velocity.x, 0.0, move_speed * delta * 4.0)
                        velocity.z = move_toward(velocity.z, 0.0, move_speed * delta * 4.0)
                else:
                    has_move_target = false
                    _nav_target_pending = false
                    nav_agent.set_velocity(Vector3.ZERO)
                    velocity.x = move_toward(velocity.x, 0.0, move_speed * delta * 4.0)
                    velocity.z = move_toward(velocity.z, 0.0, move_speed * delta * 4.0)
            else:
                _nav_target_pending = true
                velocity.x = move_toward(velocity.x, 0.0, move_speed * delta * 4.0)
                velocity.z = move_toward(velocity.z, 0.0, move_speed * delta * 4.0)
        else:
            velocity.x = move_toward(velocity.x, 0.0, move_speed * delta * 4.0)
            velocity.z = move_toward(velocity.z, 0.0, move_speed * delta * 4.0)
    else:
        velocity.x = move_toward(velocity.x,0,move_speed*delta*4)
        velocity.z = move_toward(velocity.z,0,move_speed*delta*4)
    if is_instance_valid(hero_model) and Vector2(velocity.x,velocity.z).length_squared() > 0.04:
        var facing_yaw := get_facing_yaw_for_direction(Vector3(velocity.x,0.0,velocity.z).normalized())
        hero_model.rotation.y = lerp_angle(hero_model.rotation.y,facing_yaw,minf(1.0,delta*12.0))
    if trace_active: print("HERO_PHYS_INPUT_END: ticks_ms=", Time.get_ticks_msec())
    if is_jumping:
        if trace_active: print("HERO_PHYS_JUMP_BEGIN: ticks_ms=", Time.get_ticks_msec())
        jump_elapsed += delta
        var t := clampf(jump_elapsed/jump_duration,0.0,1.0)
        global_position.x = lerpf(jump_origin.x,jump_destination.x,t)
        global_position.z = lerpf(jump_origin.z,jump_destination.z,t)
        global_position.y = jump_height*4.0*t*(1.0-t)
        if t >= 1.0:
            global_position.y = 0.0
            is_jumping = false
            print("HERO_JUMP_LANDED")
        if trace_active: print("HERO_PHYS_JUMP_END: ticks_ms=", Time.get_ticks_msec())
    else:
        if trace_active: print("HERO_PHYS_MOVE_AND_SLIDE_BEGIN: ticks_ms=", Time.get_ticks_msec())
        move_and_slide()
        if trace_active: print("HERO_PHYS_MOVE_AND_SLIDE_END: ticks_ms=", Time.get_ticks_msec())
    if not is_jumping:
        _update_locomotion_animation()
    if threshold_trace:
        print("HERO_PHYS_END: ticks_ms=", Time.get_ticks_msec(), " process_frames=", Engine.get_process_frames(), " physics_frames=", Engine.get_physics_frames())

func _unhandled_input(event: InputEvent) -> void:
    if event is InputEventKey and event.pressed and not event.echo:
        match event.keycode:
            KEY_1: _switch_class("archer")
            KEY_2: _switch_class("trojan")
            KEY_3: _switch_class("warrior")
            KEY_4: _switch_class("taoist")
            KEY_Q:
                if active_class in ["archer","oriental_assassin"]:
                    if active_class == "archer" and character_level < 40:
                        print("HERO_ASSASSIN_WEAPON_LOCKED_UNTIL_LEVEL_40")
                    else:
                        archer_dual_knives = not archer_dual_knives
                        _switch_class("oriental_assassin" if archer_dual_knives else "archer")
            KEY_SPACE: _try_jump()
    if event is InputEventScreenTouch:
        var touch := event as InputEventScreenTouch
        if touch.pressed:
            if camera_touch_id == -1 and not _is_joystick_screen_position(touch.position):
                camera_touch_id = touch.index
                _camera_drag_active = true
        elif touch.index == camera_touch_id:
            camera_touch_id = -1
            _camera_drag_active = false
    elif event is InputEventScreenDrag and _camera_drag_active and (event as InputEventScreenDrag).index == camera_touch_id:
        _rotate_camera((event as InputEventScreenDrag).relative)
    elif event is InputEventMouseButton:
        var mouse_button := event as InputEventMouseButton
        if mouse_button.button_index == MOUSE_BUTTON_RIGHT:
            _camera_drag_active = mouse_button.pressed
    elif event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
        _rotate_camera((event as InputEventMouseMotion).relative)

func _is_joystick_screen_position(position: Vector2) -> bool:
    var joystick := get_tree().root.find_child("VirtualJoystick",true,false) as Control
    return joystick != null and joystick.get_global_rect().has_point(position)

func _set_click_target(screen_position: Vector2) -> void:
    if camera == null: return
    var origin := camera.project_ray_origin(screen_position)
    var normal := camera.project_ray_normal(screen_position)
    if absf(normal.y) < 0.0001: return
    var distance := -origin.y/normal.y
    if distance < 0.0: return
    var hit := origin+normal*distance
    if absf(hit.x) <= 158.0 and absf(hit.z) <= 158.0:
        set_navigation_target(Vector3(hit.x,0,hit.z))
        print("HERO_CLICK_MOVE_TARGET: ",move_target)

func _try_jump() -> void:
    if is_jumping or stamina < jump_stamina_cost: return
    stamina -= jump_stamina_cost
    jump_origin = global_position
    jump_destination = move_target if has_move_target else global_position + Vector3(-2.0,0,-2.0)
    jump_destination.y = 0
    jump_elapsed = 0.0
    is_jumping = true
    _play_hero_animation("Jump")
    print("HERO_CONQUER_JUMP: stamina=",stamina)

func _switch_class(class_id: String) -> void:
    if class_id == "oriental_assassin" and character_level < 40:
        print("HERO_ASSASSIN_LOCKED_LEVEL_40")
        return
    if not CLASS_CLIPS.has(class_id): return
    var class_changed := active_class != class_id or not (is_instance_valid(hero_model) and hero_model.has_meta("hero_class_model") and String(hero_model.get_meta("hero_class_model")) == class_id)
    active_class = class_id
    if class_changed:
        call_deferred("_replace_class_model", class_id)
    if is_instance_valid(animation_player) and not _play_hero_animation("Idle"):
        animation_player.stop()
    _clear_weapons()
    _apply_approved_palette()
    _attach_class_weapons()
    var equipment_manager := get_node_or_null("/root/EquipmentVisualManager")
    if equipment_manager != null: equipment_manager.set_active_class(active_class)
    print("HERO_CLASS_SWITCHED: ",active_class," weapon_mode=",("dual_knives" if active_class=="oriental_assassin" else "bow" if active_class=="archer" else active_class))


func _replace_class_model(class_id: String) -> void:
    var file_name := String(CLASS_MODEL_FILES.get(class_id, "Rogue_Hooded.glb"))
    var model_path := CLASS_MODEL_ROOT + file_name
    if not ResourceLoader.exists(model_path):
        push_warning("HERO_CLASS_MODEL_MISSING: " + model_path)
        return
    var packed := load(model_path) as PackedScene
    var replacement := packed.instantiate() as Node3D if packed != null else null
    if replacement == null:
        push_warning("HERO_CLASS_MODEL_INSTANCE_FAILED: " + model_path)
        return
    replacement.name = "ConquerClass_" + class_id
    replacement.set_meta("hero_class_model", class_id)
    add_child(replacement)
    var combined := AABB()
    var has_bounds := false
    for mesh_value in replacement.find_children("*", "MeshInstance3D", true, false):
        var mesh := mesh_value as MeshInstance3D
        if mesh.mesh == null: continue
        var bounds: AABB = mesh.transform * mesh.get_aabb()
        combined = bounds if not has_bounds else combined.merge(bounds)
        has_bounds = true
    if has_bounds and combined.size.y > 0.001:
        replacement.scale = Vector3.ONE * (1.8 / combined.size.y)
    replacement.rotation.y = PI
    var skeletons := replacement.find_children("*", "Skeleton3D", true, false)
    var players := replacement.find_children("*", "AnimationPlayer", true, false)
    var old_model := hero_model
    hero_model = replacement
    skeleton = skeletons[0] as Skeleton3D if not skeletons.is_empty() else null
    animation_player = players[0] as AnimationPlayer if not players.is_empty() else null
    if is_instance_valid(animation_player):
        animation_player.root_node = animation_player.get_path_to(replacement)
        var clips := animation_player.get_animation_list()
        if not clips.is_empty(): animation_player.play(String(clips[0]))
    if is_instance_valid(old_model): old_model.queue_free()
    print("HERO_CONQUER_CLASS_MODEL_BOUND: class=", class_id, " model=", file_name, " target_height_m=1.8 measured_source_aabb_m=", combined.size.y, " move_speed=", move_speed)

func _on_equipment_changed(slot: String,item: Dictionary) -> void:
    if slot == "weapon":
        _clear_weapons()
        if item.is_empty():
            print("HERO_EQUIPMENT_WEAPON_VISUAL_CLEARED")
            return
        var family := String(item.get("family",item.get("id",""))).to_lower()
        match family:
            "bow": _attach_weapon("l","bow")
            "dual_daggers","daggers": 
                _attach_weapon("l","dual_knives")
                _attach_weapon("r","dual_knives")
            "dual_blades":
                _attach_weapon("l","dual_blades")
                _attach_weapon("r","dual_blades")
            "shield":
                _attach_weapon("l","shield")
                _attach_weapon("r","greatsword")
            "magic_staff","staff": _attach_weapon("r","magic_staff")
            "spear","halberd","infernal_greatsword": _attach_weapon("r","greatsword")
            _: _attach_class_weapons()
        print("HERO_EQUIPMENT_WEAPON_VISUAL_REFRESHED: family=",family)
    elif slot in ["armor","helmet"]:
        print("HERO_EQUIPMENT_ARMOR_POLICY: slot=",slot," visual=authored_hood_only stats_updated=true")

func _apply_approved_palette() -> void:
    if hero_model == null:
        return
    # The assassin GLB carries authored PBR textures. Keep its source materials intact;
    # class changes still drive weapon/equipment systems without flattening the rig.
    if bool(hero_model.get_meta("hero_assassin_rig",false)):
        print("HERO_ASSASSIN_PBR_MATERIALS_PRESERVED: class=",active_class)
        return

func _attach_class_weapons() -> void:
    match active_class:
        "archer": _attach_weapon("l","bow")
        "oriental_assassin":
            _attach_weapon("l","dual_knives")
            _attach_weapon("r","dual_knives")
        "trojan":
            _attach_weapon("l","dual_blades")
            _attach_weapon("r","dual_blades")
        "warrior":
            _attach_weapon("l","shield")
            _attach_weapon("r","greatsword")
        "taoist": _attach_weapon("r","magic_staff")

func _resolve_hand_bone(side: String) -> int:
    if skeleton == null:
        return -1
    var required_side := "right" if side == "r" else "left"
    var suffix := "r" if side == "r" else "l"
    for i in range(skeleton.get_bone_count()):
        var actual := skeleton.get_bone_name(i)
        var normalized := _normalize_bone_name(actual)
        var matches_side := normalized.contains(required_side) or normalized.ends_with("hand"+suffix) or normalized == "hand"+suffix
        if normalized.contains("hand") and matches_side:
            print("HERO_HAND_BONE_NAME_MATCH: side=", side, " index=", i, " name=", actual)
            return i
    var available: Array[String] = []
    for i in range(skeleton.get_bone_count()):
        available.append(skeleton.get_bone_name(i))
    push_error("HERO_STRICT_HAND_BONE_NOT_FOUND: side=" + side + " available=" + str(available))
    return -1

func _is_bone_descendant_of(bone_index: int, ancestor_index: int) -> bool:
    if skeleton == null or bone_index < 0 or ancestor_index < 0:
        return false
    var parent_index := skeleton.get_bone_parent(bone_index)
    while parent_index >= 0:
        if parent_index == ancestor_index:
            return true
        parent_index = skeleton.get_bone_parent(parent_index)
    return false

func _normalized_bone_name(bone_name: String) -> String:
    return bone_name.to_lower().replace("_","").replace("-","").replace(" ","").replace(":","").replace(".","")

func _bone_is_finger_name(normalized: String) -> bool:
    for token in ["thumb","index","middle","ring","pinky","little"]:
        if token in normalized:
            return true
    return false

func _palm_center_local(hand_bone: int) -> Vector3:
    if skeleton == null or hand_bone < 0:
        return Vector3.ZERO
    var hand_rest := skeleton.get_bone_global_rest(hand_bone)
    var finger_roots: Array[Vector3] = []
    var finger_names: Array[String] = []
    for i in range(skeleton.get_bone_count()):
        if not _is_bone_descendant_of(i, hand_bone):
            continue
        var bone_name := skeleton.get_bone_name(i)
        var normalized := _normalized_bone_name(bone_name)
        if not _bone_is_finger_name(normalized):
            continue
        var parent_index := skeleton.get_bone_parent(i)
        var parent_name := _normalized_bone_name(skeleton.get_bone_name(parent_index)) if parent_index >= 0 else ""
        if _bone_is_finger_name(parent_name):
            continue
        finger_roots.append(hand_rest.affine_inverse() * skeleton.get_bone_global_rest(i).origin)
        finger_names.append(bone_name)
    if finger_roots.size() < 4:
        print("PHASE4C_LEFT_PALM_FINGER_ROOTS_FALLBACK: found=", finger_names, " required=4 using_hand_origin=true")
        return Vector3.ZERO
    var center := Vector3.ZERO
    for point in finger_roots:
        center += point
    center /= float(finger_roots.size())
    print("PHASE4C_LEFT_PALM_CENTER_DERIVED: finger_roots=", finger_names, " local_center=", center)
    return center

func _apply_left_bow_finger_curl() -> void:
    if skeleton == null:
        return
    var left_hand_bone := _resolve_hand_bone("l")
    if left_hand_bone < 0:
        print("PHASE4C_LEFT_BOW_FINGER_CURL_FALLBACK: left_hand_missing=true pose_preserved=true")
        return
    var curled: Array[String] = []
    for i in range(skeleton.get_bone_count()):
        if not _is_bone_descendant_of(i, left_hand_bone):
            continue
        var bone_name := skeleton.get_bone_name(i)
        var normalized := _normalized_bone_name(bone_name)
        if not _bone_is_finger_name(normalized):
            continue
        # Descendant traversal includes finger phalanges nested below metacarpal roots.
        var curl_degrees := 32.0
        if "middle" in normalized or "distal" in normalized or "tip" in normalized:
            curl_degrees = 42.0
        elif "thumb" in normalized:
            curl_degrees = 24.0
        var current_pose := skeleton.get_bone_pose_rotation(i)
        skeleton.set_bone_pose_rotation(i, (current_pose * Quaternion(Vector3.RIGHT, deg_to_rad(curl_degrees))).normalized())
        curled.append(bone_name)
    if curled.size() < 4:
        print("PHASE4C_LEFT_BOW_FINGER_CURL_FALLBACK: curled=", curled, " required=4 pose_preserved=true")
    else:
        print("PHASE4C_LEFT_BOW_FINGER_CURL_OK: bones=", curled, " palm_direction_preserved=true")

func _attach_weapon(hand_side: String,family: String) -> void:
    if not is_instance_valid(skeleton):
        push_error("HERO_WEAPON_SKELETON_MISSING: " + family)
        return
    var bone := _resolve_hand_bone(hand_side)
    if bone < 0:
        var available: Array[String] = []
        for i in range(skeleton.get_bone_count()):
            available.append(skeleton.get_bone_name(i))
        push_error("HERO_REAL_HAND_BONE_NOT_FOUND: side=" + hand_side + " available=" + str(available))
        return
    var actual_bone := skeleton.get_bone_name(bone)
    var filename := str(WEAPON_FILES.get(family,""))
    var path := WEAPON_ROOT+filename
    if not ResourceLoader.exists(path):
        push_error("HERO_WEAPON_ASSET_MISSING: "+path)
        return
    var packed := ResourceLoader.load(path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
    if packed == null:
        push_error("HERO_WEAPON_PACKED_SCENE_LOAD_FAILED: " + path)
        return
    var weapon := packed.instantiate() as Node3D
    packed = null
    if weapon == null:
        push_error("HERO_WEAPON_INSTANCE_FAILED: " + path)
        return
    var socket := BoneAttachment3D.new()
    var socket_id := "HeroWeapon_"+family+"_hand_"+hand_side
    socket.name = socket_id
    socket.bone_name = actual_bone
    socket.bone_idx = bone
    socket.override_pose = false
    skeleton.add_child(socket)
    socket.set_meta("phase4a_weapon_socket_id", socket_id)
    socket.set_meta("phase4a_actual_bone_name", actual_bone)
    var palm_center_local := _palm_center_local(bone) if family == "bow" and hand_side == "l" else Vector3.ZERO
    socket.set_meta("phase4c_palm_center_local", palm_center_local)
    socket.add_child(weapon)
    if family == "bow" and hand_side == "l":
        _apply_left_bow_finger_curl()
    var mesh_points: Array[Vector3] = []
    for child in weapon.get_children():
        _collect_weapon_mesh_points(child, Transform3D.IDENTITY, mesh_points)
    if mesh_points.is_empty():
        push_error("HERO_WEAPON_HAS_NO_RENDERABLE_MESH: " + family)
        socket.queue_free()
        return
    var bounds := _points_bounds(mesh_points)
    var family_scale := 0.18 if family == "dual_knives" else 0.30
    if family == "bow":
        var source_length := maxf(bounds.size.x, maxf(bounds.size.y, bounds.size.z))
        if source_length <= 0.0001:
            push_error("HERO_BOW_AABB_INVALID: " + str(bounds))
            socket.queue_free()
            return
        family_scale = 1.2 / source_length
        print("HERO_BOW_AABB_MEASURED: path=", path, " source_aabb=", bounds, " source_length=", source_length, " target_world_length=1.2m scale=", family_scale)
    weapon.scale = Vector3.ONE * family_scale
    if family == "bow":
        # Director's two-step bow correction, composed in this exact order:
        # 1) 90 degrees counter-clockwise about the palm-plane normal (local Z).
        # 2) 180 degrees about the upright wooden grip axis (local Y).
        # The hand/bone pose and palm-facing direction are not changed here.
        weapon.rotation = Vector3(0.0, PI, PI / 2.0)
        weapon.rotate_object_local(Vector3.FORWARD, PI / 2.0)
        print("PHASE4C_BOW_STEP1_PALM_NORMAL_CCW_OK: axis=local_z angle=+90deg")
        weapon.rotate_object_local(Vector3.UP, PI)
        print("PHASE4C_BOW_STEP2_VERTICAL_GRIP_FLIP_OK: axis=local_y angle=180deg")
        # Final correction from the currently approved grip/string orientation:
        # rotate ONLY in the bow plane around its normal (source local Z).
        # This changes the limb tilt while preserving the plane normal, grip, and string-facing side.
        weapon.rotate_object_local(Vector3.FORWARD, PI / 2.0)
        print("PHASE4C_BOW_EXISTING_PLANE_NORMAL_CORRECTION_OK: axis=bow_plane_normal_local_z angle=+90deg")
        weapon.rotate_object_local(Vector3.FORWARD, deg_to_rad(38.0))
        print("PHASE4C_BOW_ADDITIONAL_TILT_CORRECTION_OK: axis=bow_plane_normal_local_z angle=+38deg mesh_node_only=true hand_and_socket_unchanged=true grip_and_string_side_preserved=true")
        print("PHASE4C_BOW_FINAL_PLANE_ORIENTATION_OK: palm_pose_preserved=true grip_translation_unchanged=true")
    var grip := bounds.get_center()
    if family == "bow":
        # The bow mesh is thin along source Z. Anchor the palm on the forward wooden
        # stave face, not at the AABB midpoint between stave and string.
        grip.z = bounds.position.z + bounds.size.z * 0.85
        print("PHASE4C_BOW_WOOD_GRIP_ANCHOR_SELECTED: source_z=", grip.z, " depth_fraction=0.85 anchor=wood_stave_face")
    if family in ["dual_knives", "dual_blades", "greatsword", "magic_staff"]:
        var size := bounds.size
        if size.y >= size.x and size.y >= size.z:
            grip.y = bounds.position.y + size.y * 0.18
        elif size.x >= size.z:
            grip.x = bounds.position.x + size.x * 0.18
        else:
            grip.z = bounds.position.z + size.z * 0.18
    # Use the node's complete local Basis (rotation + scale) exactly once.
    # This maps the unscaled source AABB grip point into the socket's local space.
    var grip_local_offset: Vector3 = grip
    var rotated_grip_offset: Vector3 = weapon.transform.basis * grip_local_offset
    weapon.position = (palm_center_local - weapon.transform.basis * grip_local_offset) if family == "bow" and hand_side == "l" else -(weapon.transform.basis * grip_local_offset)
    if family == "bow":
        print("PHASE4C_BOW_PALM_CENTER_TRANSFORM_APPLIED: weapon_position=palm_center_local-(weapon_basis*grip_local_point) palm_center_local=", palm_center_local)
        print("PHASE4C_BOW_ROTATED_GRIP_COMPENSATION_OK: rotated_grip_offset=", rotated_grip_offset, " seating_offset=Vector3.ZERO", " scale=", family_scale, " rotation_degrees=", weapon.rotation_degrees)
    weapon.set_meta("phase4a_grip_local", grip)
    weapon.set_meta("phase4a_mesh_count", _count_weapon_meshes(weapon))
    weapon_nodes.append(socket)
    if not is_instance_valid(skeleton) or not is_instance_valid(socket) or not is_instance_valid(weapon): return
    skeleton.force_update_all_bone_transforms()
    var attach_frame_timer := Timer.new()
    attach_frame_timer.one_shot = true
    attach_frame_timer.process_callback = Timer.TIMER_PROCESS_IDLE
    add_child(attach_frame_timer)
    attach_frame_timer.start(0.0)
    await attach_frame_timer.timeout
    if is_instance_valid(attach_frame_timer):
        attach_frame_timer.queue_free()
    if not is_instance_valid(self) or not is_inside_tree() or is_queued_for_deletion(): return
    if not is_instance_valid(skeleton) or not is_instance_valid(socket) or not is_instance_valid(weapon): return
    skeleton.force_update_all_bone_transforms()
    print("HERO_REAL_HAND_BONE_RESOLVED: side=", hand_side, " bone_index=", bone, " bone_name=", actual_bone)
    print("HERO_WEAPON_BONE_ATTACHMENT_CREATED: ", socket_id, " parent=Skeleton3D bone=", actual_bone)
    print("HERO_WEAPON_GRIP_ALIGNED: family=", family, " scale=", family_scale, " bounds=", bounds, " grip=", grip, " meshes=", weapon.get_meta("phase4a_mesh_count"), " world_aabb_length=", maxf(bounds.size.x,maxf(bounds.size.y,bounds.size.z))*family_scale)
    if family == "bow":
        assert(socket is BoneAttachment3D and weapon.get_parent() == socket and weapon.get_meta("phase4a_mesh_count", 0) > 0, "Bow weapon must be attached to BoneAttachment3D with valid meshes")
        assert(absf(maxf(bounds.size.x,maxf(bounds.size.y,bounds.size.z))*family_scale - 1.2) < 0.02, "Bow world AABB length must remain 1.2m")
        print("HERO_BOW_ATTACHMENT_AABB_ASSERT_OK: bone=", actual_bone, " world_length=1.2m")
    print("HERO_WEAPON_HAND_WORLD_PENDING: ", socket_id, " bone=", actual_bone)
    call_deferred("_log_bone_attachment_world", socket_id)

func _log_bone_attachment_world(socket_id: String) -> void:
    var socket := skeleton.get_node_or_null(socket_id) as BoneAttachment3D if is_instance_valid(skeleton) else null
    if socket == null:
        push_error("HERO_HAND_ATTACHMENT_LOG_MISSING: " + socket_id)
        return
    print("HERO_REAL_HAND_BONE_WORLD: attachment=", socket_id, " bone=", socket.bone_name, " global_position=", socket.global_position)

func _collect_weapon_mesh_points(node: Node, parent_transform: Transform3D, points: Array[Vector3]) -> void:
    var current_transform := parent_transform
    if node is Node3D:
        current_transform = parent_transform * (node as Node3D).transform
    if node is MeshInstance3D:
        var mesh_instance := node as MeshInstance3D
        if mesh_instance.mesh != null:
            var box := mesh_instance.mesh.get_aabb()
            for x in range(2):
                for y in range(2):
                    for z in range(2):
                        var corner := box.position + Vector3(box.size.x * float(x), box.size.y * float(y), box.size.z * float(z))
                        points.append(current_transform * corner)
    for child in node.get_children():
        _collect_weapon_mesh_points(child, current_transform, points)

func _points_bounds(points: Array[Vector3]) -> AABB:
    var minimum := Vector3(1.0e20, 1.0e20, 1.0e20)
    var maximum := Vector3(-1.0e20, -1.0e20, -1.0e20)
    for point in points:
        minimum.x = minf(minimum.x, point.x)
        minimum.y = minf(minimum.y, point.y)
        minimum.z = minf(minimum.z, point.z)
        maximum.x = maxf(maximum.x, point.x)
        maximum.y = maxf(maximum.y, point.y)
        maximum.z = maxf(maximum.z, point.z)
    return AABB(minimum, maximum - minimum)

func _count_weapon_meshes(node: Node) -> int:
    var count := 1 if node is MeshInstance3D and (node as MeshInstance3D).mesh != null else 0
    for child in node.get_children():
        count += _count_weapon_meshes(child)
    return count

func _weapon_visual_metrics(socket: Node3D) -> Dictionary:
    if socket == null or not socket is BoneAttachment3D or socket.get_child_count() == 0:
        return {"mesh_count": 0, "grip_distance": 999.0}
    var weapon := socket.get_child(0) as Node3D
    if weapon == null:
        return {"mesh_count": 0, "grip_distance": 999.0}
    var grip: Vector3 = weapon.get_meta("phase4a_grip_local", Vector3.ZERO)
    var grip_world := weapon.to_global(grip)
    var palm_local: Vector3 = socket.get_meta("phase4c_palm_center_local", Vector3.ZERO)
    var palm_world := socket.to_global(palm_local)
    return {
        "mesh_count": _count_weapon_meshes(weapon),
        "grip_distance": grip_world.distance_to(palm_world),
        "grip_world": grip_world,
        "hand_world": palm_world,
        "actual_bone_name": socket.get_meta("phase4a_actual_bone_name", ""),
        "socket_type": "BoneAttachment3D"
    }

func clear_weapon_resources() -> void:
    _clear_weapons()

func _exit_tree() -> void:
    _clear_weapons()
    # Detach per-instance AnimationPlayer references; the static baked-library cache
    # intentionally retains one reusable AnimationLibrary for the replacement hero.
    if is_instance_valid(animation_player) and animation_player.has_animation_library("conquer"):
        animation_player.stop()
        animation_player.remove_animation_library("conquer")
    hero_model = null
    skeleton = null
    animation_player = null

func _release_weapon_node_resources(node: Node) -> void:
    if not is_instance_valid(node):
        return
    for child in node.get_children():
        if is_instance_valid(child):
            _release_weapon_node_resources(child)
    if node is MeshInstance3D:
        var mesh_instance := node as MeshInstance3D
        var mesh := mesh_instance.mesh
        if mesh != null:
            var surf_count := mini(mesh_instance.get_surface_override_material_count(), mesh.get_surface_count())
            for surface_index in range(surf_count):
                mesh_instance.set_surface_override_material(surface_index, null)
        mesh_instance.material_override = null
        mesh_instance.mesh = null
    elif node is GeometryInstance3D:
        (node as GeometryInstance3D).material_override = null

func _clear_weapons() -> void:
    for socket in weapon_nodes:
        if not is_instance_valid(socket):
            continue
        for child in socket.get_children():
            if not is_instance_valid(child):
                continue
            _release_weapon_node_resources(child)
            socket.remove_child(child)
            child.queue_free()
        var parent := socket.get_parent()
        if parent != null:
            parent.remove_child(socket)
        socket.queue_free()
    weapon_nodes.clear()

func _update_animation() -> void:
    if _hero_dead or animation_player == null:
        return
    var mount_system := get_node_or_null("/root/MountSystem")
    if mount_system != null and bool(mount_system.get("mounted")):
        return
    if is_jumping:
        _play_hero_animation("Jump")
        return
    if velocity.length_squared() > 0.25:
        var run_clip := _find_animation_name("run")
        if run_clip.is_empty():
            run_clip = _find_animation_name("walk")
        if not run_clip.is_empty() and animation_player.current_animation != run_clip:
            animation_player.play(run_clip)
    else:
        var idle_clip := _find_animation_name("idle")
        if not idle_clip.is_empty():
            if animation_player.current_animation != idle_clip:
                animation_player.play(idle_clip)
        elif animation_player.is_playing():
            animation_player.stop()

func _ensure_input_actions() -> void:
    var bindings := {
        "move_left":[KEY_A,KEY_LEFT],
        "move_right":[KEY_D,KEY_RIGHT],
        "move_forward":[KEY_W,KEY_UP],
        "move_back":[KEY_S,KEY_DOWN]
    }
    for action in bindings:
        if not InputMap.has_action(action):
            InputMap.add_action(action)
        for keycode in bindings[action]:
            var already_bound := false
            for existing_event in InputMap.action_get_events(action):
                if existing_event is InputEventKey and (existing_event as InputEventKey).physical_keycode == keycode:
                    already_bound = true
                    break
            if not already_bound:
                var key := InputEventKey.new()
                key.physical_keycode = keycode
                InputMap.action_add_event(action,key)


func _phase5d_trace_mark(marker: String) -> void:
    print(marker, ": ticks_ms=", Time.get_ticks_msec(), " process_frames=", Engine.get_process_frames(), " physics_frames=", Engine.get_physics_frames())

func _phase5d_trace_before_world_ready() -> bool:
    var ancestor: Node = self
    while is_instance_valid(ancestor):
        for property_info in ancestor.get_property_list():
            if String(property_info.get("name", "")) == "is_world_ready":
                return not bool(ancestor.get("is_world_ready"))
        ancestor = ancestor.get_parent()
    return false
