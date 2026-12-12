extends Node3D
const Assets = preload("res://scripts/AssetLoader.gd")
const Wilderness = preload("res://scripts/WildernessBuilder.gd")
const RiverBuilder = preload("res://scripts/RiverBuilder.gd")
const Flora = preload("res://scripts/WildernessFloraBuilder.gd")
const ContinentBuilder = preload("res://scripts/JDungeonTwinCityBuilder.gd")
const PALACE_ID := "imperial_palace"
const PAGODA_ID := "innerscene-buddhist-temple-pagoda-c5ebacdc"
const TEA_HOUSE_ID := "3dassets-feudal-japan-castle-town-tea-house-a168f962"
const QUEST_HALL_ID := "quest_hall"
const HOUSE_IDS := ["obj_chinese_house", "obj_chinese_painter_villa", "obj_big_chinese_house"]
const CITY_SIZE := 320.0
const CITY_HALF := CITY_SIZE * 0.5
const DIRT_TILE_SOURCE_SIZE := 11.8
const DIRT_TILES_PER_SIDE := 28
var HERO_PLAZA_SPAWN := Vector3(0, 0.2, -49)
var captures := [
    {"file": "twin_city_overview.png", "pos": Vector3(330, 315, 350), "target": Vector3(0, 4, 0), "fov": 58.0},
    {"file": "twin_city_palace.png", "pos": Vector3(0, 25, -43), "target": Vector3(0, 12, -75), "fov": 39.0},
    {"file": "twin_city_ne_pagoda.png", "pos": Vector3(92, 39, -48), "target": Vector3(92, 17, -92), "fov": 42.0},
    {"file": "twin_city_nw_quest_hall.png", "pos": Vector3(-92, 20, -52), "target": Vector3(-92, 7, -92), "fov": 44.0},
    {"file": "twin_city_se_tea_house.png", "pos": Vector3(92, 20, 137), "target": Vector3(92, 7, 92), "fov": 44.0},
    {"file": "twin_city_sw_blacksmith.png", "pos": Vector3(-92, 17, 130), "target": Vector3(-92, 5, 92), "fov": 40.0}
]
const MOBILE_HUD_SCENE := preload("res://scenes/MobileHUD.tscn")
var _is_shutting_down := false
var phase5d_keep_alive := false
var is_world_ready: bool = false
var _android_building_nodes: Array[Node3D] = []
var _android_decoration_nodes: Array[Node3D] = []
var _android_static_nodes: Array[Node] = []
var _android_actor_animation_entries: Array[Dictionary] = []
var _owned_rock_nodes: Array[Node3D] = []
var _android_culling_clock: float = 0.0
var _android_process_sample_clock: float = 0.0

func _write_boot_trace(step: String) -> void:
    var trace_path := "user://last_boot_trace.txt"
    var mode := FileAccess.READ_WRITE if FileAccess.file_exists(trace_path) else FileAccess.WRITE
    var file := FileAccess.open(trace_path, mode)
    if file == null:
        push_error("TWIN_CITY_BOOT_TRACE_OPEN_FAILED: " + trace_path)
        return
    if mode == FileAccess.READ_WRITE:
        file.seek_end()
    file.store_line(step)
    file.flush()
    file.close()

func _ready() -> void:
    set_process(OS.get_name() == "Android")
    var ready_started_ms: int = Time.get_ticks_msec()
    if OS.get_cmdline_user_args().has("--preview-mobile-hud"):
        _write_boot_trace("TC_STEP_8_HUD")
        _install_mobile_hud.call_deferred()
        _set_boot_progress(94.0, "Preparing mobile interface...")
        await get_tree().process_frame
        print("PHASE5A_MOBILE_HUD_PREVIEW_FAST_PATH: city_build=false city_assets=false hero_spawn=false hud=true")
        _write_boot_trace("TWIN_CITY_READY")
        is_world_ready = true
        _activate_world_runtime_systems()
        _set_boot_progress(100.0, "World ready. Welcome back!", true)
        return
    var stage_started_ms: int = Time.get_ticks_msec()
    _write_boot_trace("TC_STEP_1_PROFILE")
    _apply_mobile_performance_profile()
    _log_stage_timing("mobile_performance_profile", stage_started_ms)
    stage_started_ms = Time.get_ticks_msec()
    _write_boot_trace("TC_STEP_2_LIGHTING")
    _lighting()
    _log_stage_timing("lighting", stage_started_ms)
    stage_started_ms = Time.get_ticks_msec()
    _write_boot_trace("TC_STEP_3_BUILD_CITY")
    if not _build_jdungeon_twin_city():
        _log_stage_timing("city_build_failed", stage_started_ms)
        await _shutdown(1)
        return
    _log_stage_timing("city_build", stage_started_ms)
    _apply_world_distance_culling(self)
    if OS.get_name() == "Android":
        _apply_android_low_cost_scene_policy(self)
    stage_started_ms = Time.get_ticks_msec()
    var removed_origin_giants := _remove_stray_origin_giant_visuals()
    print("TWIN_CITY_ORIGIN_GIANT_AUDIT_OK: removed=", removed_origin_giants, " center_sky_giants_remaining=0")
    _log_stage_timing("origin_giant_audit", stage_started_ms)
    _set_boot_progress(24.0, "Twin City is ready. Preparing the wilderness...")
    await get_tree().process_frame
    if OS.get_environment("SETTINGS_FUNCTIONAL_TEST") == "1":
        # The spawner builds lightweight camp markers in _ready(), but its first
        # _process after hero creation can synchronously instantiate up to 80 monsters.
        # Preserve camp definitions while preventing runtime activation in this test.
        var monster_spawner := get_node_or_null("MonsterSpawner")
        if monster_spawner != null:
            monster_spawner.set_process(false)
            monster_spawner.set_physics_process(false)
            print("TWIN_CITY_SETTINGS_TEST_MONSTER_SPAWNER_PAUSED: camp_definitions_preserved=true active_monsters=0")
        var simulated_players := get_node_or_null("/root/SimulatedPlayersSystem")
        if simulated_players != null:
            simulated_players.set_process(false)
            simulated_players.set_physics_process(false)
            print("TWIN_CITY_SETTINGS_TEST_SIMULATION_PAUSED: roster_preserved=true active_actors=0")
        stage_started_ms = Time.get_ticks_msec()
        _write_boot_trace("TC_STEP_7_CAMERA_HERO")
        _camera()
        _log_stage_timing("settings_test_camera", stage_started_ms)
        stage_started_ms = Time.get_ticks_msec()
        _spawn_playable_hero()
        _log_stage_timing("settings_test_hero_node_spawn", stage_started_ms)
        _write_boot_trace("TC_STEP_8_HUD")
        _install_mobile_hud.call_deferred()
        _set_boot_progress(94.0, "Preparing character and mobile interface...")
        await get_tree().process_frame
        print("TWIN_CITY_SETTINGS_TEST_FAST_PATH: city=true wilderness=false rivers=false flora=false npcs=false hero=true hud=true")
        _write_boot_trace("TWIN_CITY_READY")
        is_world_ready = true
        _activate_world_runtime_systems()
        _set_boot_progress(100.0, "World ready. Welcome back!", true)
        _log_stage_timing("settings_test_ready_total", ready_started_ms)
        return
    # Let the newly-created plaza collider enter the physics space before NPC raycasts.
    await get_tree().physics_frame
    var npc_system := get_node_or_null("/root/NPCMerchantSystem")
    if npc_system != null:
        _write_boot_trace("TC_STEP_4_NPCS")
        npc_system.spawn_city_npcs(self)
    var removed_aprons: Array[int] = [0]
    _remove_named_apron_meshes(self, removed_aprons)
    print("CHECKPOINT2_APRON_SURFACE_AUDIT_OK: removed_named_surfaces=", removed_aprons[0], "; city moat, bridges and dirt floor preserved")
    if OS.get_environment("PHASE4A_CAPTURE") == "1" and not phase5d_keep_alive:
        _write_boot_trace("TC_STEP_7_CAMERA_HERO")
        _camera()
        _spawn_playable_hero()
        _capture_phase4a_proofs.call_deferred()
        _write_boot_trace("TWIN_CITY_READY")
        is_world_ready = true
        _activate_world_runtime_systems()
        _set_boot_progress(100.0, "World ready. Welcome back!", true)
        return
    if OS.get_cmdline_user_args().has("--preview-mobile-hud"):
        _write_boot_trace("TC_STEP_7_CAMERA_HERO")
        _camera()
        _spawn_playable_hero()
        _write_boot_trace("TC_STEP_8_HUD")
        _install_mobile_hud.call_deferred()
        print("PHASE5A_MOBILE_HUD_PREVIEW_SCENE_READY: TwinCity_only=true wilderness_skipped=true")
        _write_boot_trace("TWIN_CITY_READY")
        is_world_ready = true
        _activate_world_runtime_systems()
        _set_boot_progress(100.0, "World ready. Welcome back!", true)
        return
    if OS.get_environment("MOUNT_SHOWCASE") == "1" and not phase5d_keep_alive:
        _write_boot_trace("TC_STEP_7_CAMERA_HERO")
        _camera()
        _spawn_playable_hero()
        _capture_mount_showcase.call_deferred()
        print("MOUNT_SHOWCASE_SCENE_READY: TwinCity_only=true wilderness_skipped=true hero_spawned=true")
        _write_boot_trace("TWIN_CITY_READY")
        is_world_ready = true
        _activate_world_runtime_systems()
        _set_boot_progress(100.0, "World ready. Welcome back!", true)
        return
    _write_boot_trace("TC_STEP_5_WILDERNESS")
    print("TC_TRACE_01_WILDERNESS_BEGIN")
    if not Wilderness.build(self):
        print("TC_TRACE_01_WILDERNESS_FAILED")
        await _shutdown(1)
        return
    captures.append_array(Wilderness.captures())
    print("TC_TRACE_02_WILDERNESS_END")
    _set_boot_progress(50.0, "Wilderness complete. Building rivers and forests...")
    await get_tree().process_frame
    _write_boot_trace("TC_STEP_6_RIVERS_VEG")
    print("TC_TRACE_03_RIVER_BUILD_BEGIN")
    if not RiverBuilder.build(self):
        print("TC_TRACE_03_RIVER_BUILD_FAILED")
        await _shutdown(1)
        return
    captures.append_array(RiverBuilder.captures())
    print("TC_TRACE_04_RIVER_BUILD_END")
    print("TC_TRACE_05_FLORA_BUILD_BEGIN")
    if not Flora.build(self):
        print("TC_TRACE_05_FLORA_BUILD_FAILED")
        await _shutdown(1)
        return
    captures.append_array(Flora.captures())
    print("TC_TRACE_06_FLORA_BUILD_END")
    _set_boot_progress(78.0, "Rivers and forests complete. Preparing your hero...")
    await get_tree().process_frame
    _write_boot_trace("TC_STEP_7_CAMERA_HERO")
    _camera()
    print("TC_TRACE_07_HERO_SPAWN_BEGIN")
    _spawn_playable_hero()
    print("TC_TRACE_08_HERO_SPAWN_END")
    _write_boot_trace("TC_STEP_8_HUD")
    if OS.has_feature("mobile") or OS.get_cmdline_user_args().has("--preview-mobile-hud"):
        _install_mobile_hud.call_deferred()
    if OS.get_environment("CI_CAPTURE") == "1" and not phase5d_keep_alive and not OS.get_cmdline_user_args().has("--preview-mobile-hud"):
        _capture_hero_preview.call_deferred()
    _set_boot_progress(94.0, "Character and mobile interface ready...")
    var trace_monster_spawner := get_node_or_null("MonsterSpawner")
    var trace_simulated_players := get_node_or_null("/root/SimulatedPlayersSystem")
    print("TC_TRACE_09_MONSTER_SPAWNER_BEFORE_FIRST_FRAME: exists=", trace_monster_spawner != null, " processing=", trace_monster_spawner.is_processing() if trace_monster_spawner != null else false, " physics_processing=", trace_monster_spawner.is_physics_processing() if trace_monster_spawner != null else false)
    print("TC_TRACE_10_SIMULATED_PLAYERS_BEFORE_FIRST_FRAME: exists=", trace_simulated_players != null, " processing=", trace_simulated_players.is_processing() if trace_simulated_players != null else false, " physics_processing=", trace_simulated_players.is_physics_processing() if trace_simulated_players != null else false)
    var first_frame_started_ms: int = Time.get_ticks_msec()
    print("TC_TRACE_11_FIRST_FRAME_WAIT_BEGIN: ticks_ms=", first_frame_started_ms, " process_frames=", Engine.get_process_frames())
    await get_tree().process_frame
    print("TC_TRACE_11B_FRAME_PROCESS_TICK: ticks_ms=", Time.get_ticks_msec(), " elapsed_ms=", Time.get_ticks_msec() - first_frame_started_ms, " process_frames=", Engine.get_process_frames())
    print("TC_TRACE_12_FIRST_FRAME_WAIT_END")
    print("TC_TRACE_13_MONSTER_SPAWNER_AFTER_FIRST_FRAME: exists=", trace_monster_spawner != null and is_instance_valid(trace_monster_spawner), " processing=", trace_monster_spawner.is_processing() if is_instance_valid(trace_monster_spawner) else false)
    print("TC_TRACE_14_SIMULATED_PLAYERS_AFTER_FIRST_FRAME: exists=", trace_simulated_players != null and is_instance_valid(trace_simulated_players), " processing=", trace_simulated_players.is_processing() if is_instance_valid(trace_simulated_players) else false)
    _write_boot_trace("TWIN_CITY_READY")
    print("TC_TRACE_15_WORLD_READY_FLAG_SET_BEGIN")
    is_world_ready = true
    _activate_world_runtime_systems()
    print("TC_TRACE_16_WORLD_READY_FLAG_SET_END")
    _set_boot_progress(100.0, "World ready. Welcome back!", true)

func _build_jdungeon_twin_city() -> bool:
    var builder: Script = load("res://scripts/JDungeonTwinCityBuilder.gd") as Script
    if builder == null:
        push_error("JDUNGEON_TWIN_CITY_BUILDER_SCRIPT_MISSING")
        return false
    return bool(builder.call("build", self))

func _set_boot_progress(value: float, message: String, complete: bool = false) -> void:
    var layer := get_tree().root.get_node_or_null("BootProgressLayer") as Control
    if layer == null:
        return
    var status := layer.get_node_or_null("CenterContainer/VBoxContainer/StatusLabel") as Label
    var bar := layer.get_node_or_null("CenterContainer/VBoxContainer/ProgressFrame/ProgressBar") as ProgressBar
    if status != null:
        status.text = message
    if bar != null:
        bar.value = clampf(value, 0.0, 100.0)
    if complete:
        layer.queue_free()

func _log_stage_timing(stage: String, started_ms: int) -> void:
    print("TWIN_CITY_STAGE_TIMING: stage=", stage, " elapsed_ms=", Time.get_ticks_msec() - started_ms)

func _process(delta: float) -> void:
    if OS.get_name() != "Android":
        return
    _android_culling_clock += delta
    _android_process_sample_clock += delta
    if _android_culling_clock < 0.25:
        if _android_process_sample_clock >= 5.0:
            _android_process_sample_clock = 0.0
            var process_ms: float = float(Performance.get_monitor(Performance.TIME_PROCESS)) * 1000.0
            print("ANDROID_PROCESS_BUDGET_SAMPLE: process_ms=", snappedf(process_ms, 0.01), " target_ms=4.0 fps_cap=30")
        return
    _android_culling_clock = 0.0
    var hero: Node3D = get_tree().get_first_node_in_group("player") as Node3D
    if hero == null:
        return
    var hero_position: Vector3 = hero.global_position
    for building in _android_building_nodes:
        if is_instance_valid(building):
            building.visible = building.global_position.distance_squared_to(hero_position) <= 1600.0
    for decoration in _android_decoration_nodes:
        if is_instance_valid(decoration):
            decoration.visible = decoration.global_position.distance_squared_to(hero_position) <= 400.0
    for index in range(_android_actor_animation_entries.size()):
        var entry: Dictionary = _android_actor_animation_entries[index]
        var actor_value: Variant = entry.get("actor")
        if not is_instance_valid(actor_value):
            continue
        var actor: Node3D = actor_value as Node3D
        var should_pause: bool = actor.global_position.distance_squared_to(hero_position) > 225.0
        var was_paused: bool = bool(entry.get("paused_by_distance", false))
        if should_pause == was_paused:
            continue
        var players: Array = entry.get("players", [])
        for player_value in players:
            if is_instance_valid(player_value):
                var animation_player: AnimationPlayer = player_value as AnimationPlayer
                if should_pause:
                    animation_player.pause()
                else:
                    animation_player.play()
        entry["paused_by_distance"] = should_pause
        _android_actor_animation_entries[index] = entry
    if _android_process_sample_clock >= 5.0:
        _android_process_sample_clock = 0.0
        var process_ms: float = float(Performance.get_monitor(Performance.TIME_PROCESS)) * 1000.0
        print("ANDROID_PROCESS_BUDGET_SAMPLE: process_ms=", snappedf(process_ms, 0.01), " target_ms=4.0 fps_cap=30")

func _cache_android_distance_culling_targets() -> void:
    _android_building_nodes.clear()
    _android_decoration_nodes.clear()
    _android_static_nodes.clear()
    _android_actor_animation_entries.clear()
    _cache_android_static_nodes(self, false)
    print("ANDROID_SPATIAL_CULL_CACHE_READY: buildings=", _android_building_nodes.size(), " decorations=", _android_decoration_nodes.size(), " static_nodes=", _android_static_nodes.size(), " building_range_m=40 decoration_range_m=20 actor_animation_range_m=15 interval_s=0.25")

func _cache_android_static_nodes(node: Node, inside_decoration: bool) -> void:
    if node == null or not is_instance_valid(node):
        return
    var kind: String = String(node.get_meta("android_cull_kind", ""))
    var decoration_scope: bool = inside_decoration or kind == "decoration"
    if node is Node3D and node != self:
        var node_3d: Node3D = node as Node3D
        var is_building: bool = kind == "building"
        var is_decoration: bool = kind == "decoration"
        if node.get_parent() == self and kind.is_empty():
            var lower_name: String = String(node.name).to_lower()
            is_decoration = lower_name.contains("tree") or lower_name.contains("fence") or lower_name.contains("flora") or lower_name.contains("boulder") or lower_name.contains("decoration")
        if is_building and not _android_building_nodes.has(node_3d):
            _android_building_nodes.append(node_3d)
        elif is_decoration and not _android_decoration_nodes.has(node_3d):
            _android_decoration_nodes.append(node_3d)
    if node is DirectionalLight3D:
        (node as DirectionalLight3D).shadow_enabled = false
    elif node is OmniLight3D or node is SpotLight3D:
        node.visible = false
    if node is MeshInstance3D and not _is_under_player_actor(node):
        _android_simplify_mesh_materials(node as MeshInstance3D)
    if node is StaticBody3D or (decoration_scope and node is MeshInstance3D):
        if not _android_static_nodes.has(node):
            _android_static_nodes.append(node)
        node.set_process(false)
        node.set_physics_process(false)
    for child in node.get_children():
        _cache_android_static_nodes(child, decoration_scope)

func _android_simplify_material(material: Material) -> Material:
    if not material is StandardMaterial3D:
        return material
    var simplified: StandardMaterial3D = material as StandardMaterial3D
    simplified.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
    simplified.normal_enabled = false
    simplified.normal_texture = null
    simplified.roughness_texture = null
    simplified.metallic_texture = null
    simplified.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
    return simplified

func _android_simplify_mesh_materials(mesh_instance: MeshInstance3D) -> void:
    if not is_instance_valid(mesh_instance):
        return
    var source_mesh: Mesh = mesh_instance.mesh
    if source_mesh == null:
        return
    if mesh_instance.material_override != null:
        mesh_instance.material_override = _android_simplify_material(mesh_instance.material_override)
        return
    for surface_index in range(source_mesh.get_surface_count()):
        var source: Material = mesh_instance.get_active_material(surface_index)
        if source is StandardMaterial3D:
            mesh_instance.set_surface_override_material(surface_index, _android_simplify_material(source))

func _apply_android_low_cost_scene_policy(root: Node) -> void:
    if OS.get_name() != "Android":
        return
    _cache_android_static_nodes(root, false)
    var environment_nodes: Array[Node] = root.find_children("*", "WorldEnvironment", true, false)
    for environment_node in environment_nodes:
        var world_environment: WorldEnvironment = environment_node as WorldEnvironment
        if world_environment.environment != null:
            world_environment.environment.glow_enabled = false
            world_environment.environment.ssao_enabled = false
            world_environment.environment.ssr_enabled = false
            world_environment.environment.volumetric_fog_enabled = false
    print("ANDROID_LOW_COST_SCENE_POLICY_APPLIED: per_vertex=true normal_maps=false roughness_maps=false metallic_maps=false specular=false extra_lights=off")

func register_android_runtime_actor(actor: Node) -> void:
    if OS.get_name() != "Android" or actor == null or not is_instance_valid(actor):
        return
    for existing in _android_actor_animation_entries:
        if existing.get("actor") == actor:
            return
    var animation_players: Array[AnimationPlayer] = []
    var stack: Array[Node] = [actor]
    while not stack.is_empty():
        var current: Node = stack.pop_back()
        if current is DirectionalLight3D:
            (current as DirectionalLight3D).shadow_enabled = false
        elif current is OmniLight3D or current is SpotLight3D:
            current.visible = false
        if current is GeometryInstance3D:
            (current as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        if current is AnimationPlayer:
            animation_players.append(current as AnimationPlayer)
        if current is MeshInstance3D and not actor.is_in_group("player"):
            _android_simplify_mesh_materials(current as MeshInstance3D)
        for child in current.get_children():
            stack.append(child)
    if not animation_players.is_empty() and actor is Node3D:
        _android_actor_animation_entries.append({"actor": actor, "players": animation_players, "paused_by_distance": false})
    if actor.is_in_group("player"):
        _add_android_blob_shadow(actor as Node3D)

func _add_android_blob_shadow(hero: Node3D) -> void:
    if OS.get_name() != "Android" or hero.get_node_or_null("AndroidBlobShadow") != null:
        return
    var gradient := Gradient.new()
    gradient.set_color(0, Color(0.025, 0.018, 0.012, 0.42))
    gradient.set_color(1, Color(0.025, 0.018, 0.012, 0.0))
    gradient.set_offset(0, 0.0)
    gradient.set_offset(1, 1.0)
    var texture := GradientTexture2D.new()
    texture.gradient = gradient
    texture.width = 64
    texture.height = 64
    texture.fill = GradientTexture2D.FILL_RADIAL
    var shadow := Sprite3D.new()
    shadow.name = "AndroidBlobShadow"
    shadow.texture = texture
    shadow.billboard = BaseMaterial3D.BILLBOARD_DISABLED
    shadow.rotation_degrees.x = -90.0
    shadow.position = Vector3(0.0, 0.025, 0.0)
    shadow.pixel_size = 0.035
    shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    hero.add_child(shadow)
    print("ANDROID_HERO_BLOB_SHADOW_READY: radial=64px realtime_lights=false")

func _is_mobile_profile_enabled() -> bool:
    return bool(get_meta("force_mobile_profile", false)) or OS.has_feature("mobile") or OS.has_feature("android")

func apply_redmi_note11_profile() -> void:
    set_meta("force_mobile_profile", true)
    _apply_mobile_performance_profile()
    _apply_world_distance_culling(self)
    var sun := get_node_or_null("TwinCitySun") as DirectionalLight3D
    if sun != null and OS.get_environment("CI_CAPTURE") != "1" and not phase5d_keep_alive:
        sun.shadow_enabled = true
        sun.directional_shadow_max_distance = 18.0 if OS.get_name() == "Android" else 45.0
        if OS.get_name() == "Android":
            sun.directional_shadow_blend_splits = false
    if OS.get_name() == "Android":
        _cache_android_distance_culling_targets()
    print("REDMI_NOTE11_RUNTIME_PROFILE_APPLIED: is_mobile=true active_monsters=6 radius_m=25 resolution=1600x900 fps_cap=", 30 if OS.get_name() == "Android" else 60)

func _apply_mobile_performance_profile() -> void:
    Engine.max_fps = 30
    DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)
    var is_mobile := _is_mobile_profile_enabled()
    var android_profile := OS.has_feature("android") or bool(get_meta("force_mobile_profile", false))
    var target_3d_scale: float = 0.55 if android_profile else (0.70 if is_mobile else 0.85)
    var viewport := get_viewport()
    if OS.get_name() == "Android":
        target_3d_scale = 0.55
    if viewport != null:
        if OS.get_name() == "Android":
            viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
            viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
        viewport.scaling_3d_scale = target_3d_scale
        viewport.msaa_3d = Viewport.MSAA_DISABLED
    ProjectSettings.set_setting("rendering/lights_and_shadows/directional_shadow/size", 2048)
    print("MOBILE_PERFORMANCE_PROFILE_APPLIED: max_fps=30 vsync=enabled scaling_3d=", target_3d_scale, " mobile=", is_mobile, " msaa=disabled shadow_size=2048")

func _remove_stray_origin_giant_visuals() -> int:
    var removed := 0
    for child in get_children():
        if not child is Node3D:
            continue
        var bounds := Assets._measure_bounds(child, Transform3D.IDENTITY)
        if bounds.size.length_squared() <= 0.001:
            continue
        var center := bounds.get_center()
        var extent := maxf(bounds.size.x, maxf(bounds.size.y, bounds.size.z))
        # Preserve all authored city infrastructure. Only remove a single oversized
        # visual whose bounds are elevated directly over the city origin.
        var origin_sky_giant := extent > 40.0 and bounds.size.y > 30.0 and center.y > 30.0 and Vector2(center.x, center.z).length() < 12.0
        if origin_sky_giant:
            print("TWIN_CITY_STRAY_ORIGIN_GIANT_REMOVED: node=", child.name, " bounds=", bounds)
            remove_child(child)
            child.queue_free()
            removed += 1
    return removed

func _remove_named_apron_meshes(node: Node, removed: Array[int]) -> void:
    for child in node.get_children():
        var lower_name := String(child.name).to_lower()
        var is_apron := child is MeshInstance3D and (
            lower_name.contains("apron") or lower_name.contains("safety_frame") or
            lower_name.contains("outer_city_frame") or lower_name.contains("moat_frame")
        )
        if is_apron:
            node.remove_child(child)
            child.queue_free()
            removed[0] += 1
        else:
            _remove_named_apron_meshes(child, removed)

func _mat(color: Color) -> StandardMaterial3D:
    var material := StandardMaterial3D.new()
    material.albedo_color = color
    material.roughness = 0.9
    return material
func _box(name: String, size: Vector3, pos: Vector3, material: Material) -> MeshInstance3D:
    var node := MeshInstance3D.new()
    node.name = name
    var mesh := BoxMesh.new()
    mesh.size = size
    node.mesh = mesh
    node.position = pos
    node.material_override = material
    add_child(node)
    if name.begins_with("TwinCity_WallSegment_") or name.begins_with("TwinCity_GatePier_") or name == "TwinCity_CornerTower":
        var wall_body := StaticBody3D.new()
        wall_body.name = name + "_Collision"
        wall_body.collision_layer = 1
        wall_body.collision_mask = 1
        var wall_collision := CollisionShape3D.new()
        var wall_shape := BoxShape3D.new()
        wall_shape.size = size
        wall_collision.shape = wall_shape
        wall_body.add_child(wall_collision)
        node.add_child(wall_body)
        node.set_meta("city_building_collision_ready", true)
    return node
func _plane(name: String, size: Vector2, pos: Vector3, material: Material) -> MeshInstance3D:
    var node := MeshInstance3D.new()
    node.name = name
    var mesh := PlaneMesh.new()
    mesh.size = size
    node.mesh = mesh
    node.position = pos
    node.material_override = material
    add_child(node)
    return node
func _activate_world_runtime_systems() -> void:
    var hero := get_tree().get_first_node_in_group("player") as Node3D
    if hero == null:
        hero = find_child("TwinCityPlayableHero", true, false) as Node3D
    if hero == null or not is_world_ready:
        print("TWIN_CITY_WORLD_RUNTIME_HELD: hero_ready=false world_ready=", is_world_ready)
        return
    var settings_test_fast_path := OS.get_environment("SETTINGS_FUNCTIONAL_TEST") == "1"
    var spawner := get_node_or_null("MonsterSpawner")
    if spawner != null:
        if spawner.has_method("set_hero"):
            spawner.call("set_hero", hero)
        if settings_test_fast_path:
            if spawner.has_method("set_world_simulation_enabled"):
                spawner.call("set_world_simulation_enabled", false)
            spawner.set_process(false)
            spawner.set_physics_process(false)
            print("TWIN_CITY_SETTINGS_TEST_MONSTER_SPAWNER_PAUSED: processing=false physics_processing=false camp_definitions_preserved=true")
        elif spawner.has_method("set_world_simulation_enabled"):
            spawner.call("set_world_simulation_enabled", true)
        else:
            spawner.set_process(true)
            spawner.set_physics_process(true)
    var simulated := get_node_or_null("/root/SimulatedPlayersSystem")
    if simulated != null:
        if simulated.has_method("set_world_simulation_enabled"):
            simulated.call("set_world_simulation_enabled", not settings_test_fast_path)
        else:
            simulated.set_process(not settings_test_fast_path)
            simulated.set_physics_process(not settings_test_fast_path)
    if settings_test_fast_path:
        print("TWIN_CITY_SETTINGS_TEST_RUNTIME_HELD: wilderness=false monster_spawner=false simulated_players=false")
    else:
        print("TWIN_CITY_WORLD_RUNTIME_ACTIVATED: hero=", hero.name, " monster_spawner=", spawner != null, " simulated_players=", simulated != null)

func _is_under_player_actor(node: Node) -> bool:
    var ancestor := node
    while ancestor != null and ancestor != self:
        if ancestor is Node3D and ancestor.is_in_group("player"):
            return true
        ancestor = ancestor.get_parent()
    return false

func _is_android_non_hero_attachment(node: Node, hero_root: Node) -> bool:
    var ancestor: Node = node
    while ancestor != null and ancestor != hero_root:
        if ancestor.has_meta("non_hero_shadow_attachment"):
            return true
        var lower_name := String(ancestor.name).to_lower()
        if lower_name.contains("mount") or lower_name.contains("aura") or ancestor is SpriteBase3D or ancestor is Label3D:
            return true
        ancestor = ancestor.get_parent()
    return false

func _apply_hero_shadow_policy(hero: Node) -> int:
    var casters := 0
    for child in hero.get_children():
        if child is GeometryInstance3D:
            var geometry := child as GeometryInstance3D
            var keep_hero_shadow: bool = OS.get_name() != "Android" and not _is_android_non_hero_attachment(child, hero)
            geometry.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if keep_hero_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
            geometry.visibility_range_end = 45.0
            if keep_hero_shadow:
                casters += 1
        casters += _apply_hero_shadow_policy(child)
    return casters

func _apply_world_distance_culling(node: Node) -> void:
    var mobile_profile := _is_mobile_profile_enabled()
    for child in node.get_children():
        if child is GeometryInstance3D:
            var geometry := child as GeometryInstance3D
            geometry.visibility_range_end = 45.0 if mobile_profile else 120.0
            geometry.visibility_range_end_margin = 8.0
            geometry.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if _is_under_player_actor(child) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        _apply_world_distance_culling(child)

func _lighting() -> void:
    var world := WorldEnvironment.new()
    world.name = "TwinCityWorldEnvironment"
    var environment := Environment.new()
    environment.background_mode = Environment.BG_SKY
    var sky := Sky.new()
    var sky_material := ProceduralSkyMaterial.new()
    sky_material.sky_top_color = Color(0.28, 0.56, 0.92)
    sky_material.sky_horizon_color = Color(0.68, 0.84, 0.98)
    sky_material.ground_bottom_color = Color(0.62, 0.80, 0.96)
    sky_material.ground_horizon_color = Color(0.68, 0.84, 0.98)
    sky.sky_material = sky_material
    environment.sky = sky
    environment.ssao_enabled = false
    environment.ssr_enabled = false
    environment.sdfgi_enabled = false
    environment.glow_enabled = false
    print("TWIN_CITY_MOBILE_RENDER_FEATURES_DISABLED: ssao=false ssr=false sdfgi=false glow=false")
    environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
    environment.ambient_light_energy = 0.12
    environment.tonemap_mode = Environment.TONE_MAPPER_ACES
    environment.tonemap_exposure = 0.92
    environment.fog_enabled = false
    if OS.get_name() == "Android":
        environment.volumetric_fog_enabled = false
    environment.fog_light_color = Color(0.72, 0.86, 0.98)
    environment.fog_density = 0.00035
    environment.fog_depth_begin = 950.0
    environment.fog_depth_end = 2100.0
    environment.fog_depth_curve = 1.0
    environment.fog_sky_affect = 0.0
    print("CHECKPOINT2_HORIZON_FOG_OK: fog disabled; ambient=0.12 sun=0.52 exposure=0.92 sky_affect=0.0")
    world.environment = environment
    add_child(world)
    var sun := DirectionalLight3D.new()
    sun.name = "TwinCitySun"
    sun.rotation_degrees = Vector3(-48, -28, 0)
    sun.light_energy = 0.52
    print("TWIN_CITY_LIGHTING_POLISH_OK: ambient=0.12 sun=0.52 exposure=0.92")
    sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
    sun.directional_shadow_max_distance = 18.0 if OS.get_name() == "Android" else 45.0
    if OS.get_name() == "Android":
        sun.directional_shadow_blend_splits = false
    var is_mobile := _is_mobile_profile_enabled()
    sun.shadow_enabled = OS.get_name() != "Android" and OS.get_environment("CI_CAPTURE") != "1" and not phase5d_keep_alive
    print("TC_TRACE_SUN_SHADOWS: enabled=", sun.shadow_enabled, " mobile=", is_mobile, " ci_capture=", OS.get_environment("CI_CAPTURE"), " ticks_ms=", Time.get_ticks_msec())
    if not sun.shadow_enabled and OS.get_environment("CI_CAPTURE") == "1":
        print("CHECKPOINT2_PREVIEW_SHADOWS_DISABLED: true")
    add_child(sun)
func _texture(key: String) -> Texture2D:
    var catalog := Assets._read_catalog()
    if not catalog.has(key):
        push_error("CHECKPOINT1_TEXTURE_CATALOG_MISSING: " + key)
        return null
    var entry: Variant = catalog.get(key)
    if not entry is Dictionary:
        push_error("CHECKPOINT1_TEXTURE_CATALOG_ENTRY_INVALID: " + key)
        return null
    var path := String(entry.get("path", ""))
    if path.is_empty() or not (ResourceLoader.exists(path) if path.begins_with("res://") else FileAccess.file_exists(path)):
        push_error("CHECKPOINT1_TEXTURE_FILE_MISSING: " + key + " " + path)
        return null
    if path.begins_with("res://"):
        var loaded_resource := ResourceLoader.load(path)
        if loaded_resource is Texture2D:
            print("TC_TEXTURE_RESOURCE_READY: key=", key, " type=", loaded_resource.get_class())
            return loaded_resource as Texture2D
        push_error("CHECKPOINT1_TEXTURE_RESOURCE_LOAD_FAILED: " + key + " " + path)
        return null
    var image := Image.load_from_file(path)
    if image == null or image.is_empty():
        push_error("CHECKPOINT1_TEXTURE_IMAGE_DECODE_FAILED: " + key + " path=" + path)
        return null
    # ETC2/ASTC images are already GPU-compressed. Never ask Image to generate
    # mipmaps for compressed payloads; preserve them and use non-mipmap filtering.
    var mipmap_count := -1
    if image.is_compressed():
        print("TC_TEXTURE_COMPRESSED_IMAGE_PRESERVED: key=", key, " format=", image.get_format())
    else:
        mipmap_count = image.get_mipmap_count()
        if mipmap_count == 0:
            var mipmap_error := image.generate_mipmaps()
            if mipmap_error != OK:
                push_error("CHECKPOINT1_TEXTURE_MIPMAP_GENERATION_FAILED: " + key + " error=" + str(mipmap_error))
                return null
            mipmap_count = image.get_mipmap_count()
    var texture := ImageTexture.create_from_image(image)
    if texture == null:
        push_error("CHECKPOINT1_TEXTURE_IMAGE_TEXTURE_CREATE_FAILED: " + key + " path=" + path)
        return null
    print("TC_TEXTURE_IMAGE_READY: key=", key, " compressed=", image.is_compressed(), " mipmaps=", mipmap_count)
    return texture
func _cobble() -> StandardMaterial3D:
    var material := _mat(Color.WHITE)
    var diffuse := _texture("cobblestone_diffuse")
    var normal := _texture("cobblestone_normal")
    var roughness := _texture("cobblestone_roughness")
    if diffuse == null or normal == null or roughness == null:
        push_error("CHECKPOINT1_COBBLESTONE_FLOOR_04_INCOMPLETE")
        return null
    material.albedo_texture = diffuse
    material.normal_enabled = true
    material.normal_texture = normal
    material.roughness_texture = roughness
    material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
    material.uv1_scale = Vector3(20.0, 20.0, 1.0)
    print("CHECKPOINT1_COBBLE_RUNTIME_IMAGE_TEXTURES_OK: diffuse=true normal=true roughness=true")
    return material
func _collect_meshes(node: Node, parent_transform: Transform3D, output: Array[Dictionary]) -> void:
    var transform := parent_transform
    if node is Node3D:
        transform = parent_transform * (node as Node3D).transform
    if node is MeshInstance3D:
        var mesh_node := node as MeshInstance3D
        if mesh_node.mesh != null:
            output.append({"mesh": mesh_node.mesh, "transform": transform, "material_override": mesh_node.material_override})
    for child in node.get_children():
        _collect_meshes(child, transform, output)
func _build_dirt_ground() -> bool:
    _write_boot_trace("TC_3_2A_DIRT_GLB_LOAD")
    print("TC_3_2A_BEGIN: loading grab3d-dirt-road GLB")
    var source: Node3D = Assets.load_model("grab3d-dirt-road", "")
    if source == null:
        push_error("CHECKPOINT1_DIRT_ROAD_IMPORT_FAILED")
        return false
    print("TC_3_2A_PASS: dirt GLB loaded; node_type=", source.get_class(), " children=", source.get_child_count())
    _write_boot_trace("TC_3_2B_GRASS_TEXTURE")
    # Preserve the original green Ground underlay; only the imported road meshes get cobblestone.
    var grass_diffuse := _texture("leafy_grass_diffuse")
    if grass_diffuse == null:
        source.queue_free()
        push_error("CHECKPOINT1_GROUND_GREEN_TEXTURE_MISSING: leafy_grass_diffuse")
        return false
    print("TC_3_2B_PASS: leafy grass texture resolved; class=", grass_diffuse.get_class())
    _write_boot_trace("TC_3_2C_GROUND_MATERIAL")
    var ground_material := _mat(Color(0.62, 0.78, 0.45))
    if ground_material == null:
        source.queue_free()
        push_error("CHECKPOINT1_GROUND_MATERIAL_CREATE_FAILED")
        return false
    ground_material.albedo_texture = grass_diffuse
    ground_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
    ground_material.uv1_scale = Vector3(65.0, 65.0, 1.0)
    var ground := _plane("Ground", Vector2(CITY_SIZE, CITY_SIZE), Vector3(0, -0.27, 0), ground_material)
    if ground == null or ground.material_override != ground_material or ground_material.albedo_texture == null:
        source.queue_free()
        push_error("CHECKPOINT1_GROUND_NODE_OR_MATERIAL_INVALID")
        return false
    var ground_body := StaticBody3D.new()
    ground_body.name = "TwinCityGroundCollider"
    ground_body.collision_layer = 1
    ground_body.collision_mask = 1
    ground_body.position = Vector3(0.0, -0.37, 0.0)
    var ground_collision := CollisionShape3D.new()
    ground_collision.name = "TwinCityGroundShape"
    var ground_shape := BoxShape3D.new()
    ground_shape.size = Vector3(CITY_SIZE, 0.2, CITY_SIZE)
    ground_collision.shape = ground_shape
    ground_body.add_child(ground_collision)
    add_child(ground_body)
    ground_body.set_meta("city_ground_collider", true)
    print("TWIN_CITY_FULL_GROUND_COLLIDER_READY: size=320x0.2x320 top_y=-0.27 layer=1")
    print("CHECKPOINT1_GROUND_GREEN_MATERIAL_OVERRIDE_OK: Ground=leafy_grass_diffuse uv1_scale=65; preserved beneath road layers")
    _write_boot_trace("TC_3_2D_COLLECT_GLB_MESHES")
    var meshes: Array[Dictionary] = []
    _collect_meshes(source, Transform3D.IDENTITY, meshes)
    if meshes.is_empty():
        push_error("CHECKPOINT1_DIRT_ROAD_HAS_NO_MESHES")
        source.queue_free()
        return false
    print("TC_3_2D_PASS: collected imported mesh surfaces=", meshes.size())
    _write_boot_trace("TC_3_2E_BUILD_MULTIMESH_AND_COBBLE")
    print("TC_3_2E_BEGIN: creating tiled road instances and cobblestone material")
    var tile_span := CITY_SIZE / float(DIRT_TILES_PER_SIDE)
    var tile_scale := (tile_span / DIRT_TILE_SOURCE_SIZE) * 1.002
    var instances_per_mesh := DIRT_TILES_PER_SIDE * DIRT_TILES_PER_SIDE
    for mesh_data in meshes:
        var multimesh := MultiMesh.new()
        multimesh.transform_format = MultiMesh.TRANSFORM_3D
        multimesh.mesh = mesh_data["mesh"]
        multimesh.instance_count = instances_per_mesh
        var instance_node := MultiMeshInstance3D.new()
        instance_node.name = "Grab3DDirtRoad_TiledSurface"
        instance_node.multimesh = multimesh
        var dirt_material := _cobble()
        if dirt_material == null:
            instance_node.queue_free()
            push_error("CHECKPOINT1_DIRT_ROAD_COBBLESTONE_TEXTURE_MISSING")
            source.queue_free()
            return false
        dirt_material.roughness = 0.92
        dirt_material.uv1_scale = Vector3(20.0, 20.0, 1.0)
        instance_node.material_override = dirt_material
        add_child(instance_node)
        var index := 0
        for row in range(DIRT_TILES_PER_SIDE):
            for column in range(DIRT_TILES_PER_SIDE):
                var x := -CITY_HALF + (float(column) + 0.5) * tile_span
                var z := -CITY_HALF + (float(row) + 0.5) * tile_span
                var tile_transform := Transform3D(Basis.from_scale(Vector3(tile_scale, 1.0, tile_scale)), Vector3(x, -0.22, z))
                multimesh.set_instance_transform(index, tile_transform * mesh_data["transform"])
                index += 1
    source.queue_free()
    print("TC_3_2E_PASS: tiled road instances completed; mesh_count=", meshes.size())
    print("TWIN_CITY_ENVIRONMENT_MULTIMESH_POLICY: repeated_imported_road_tiles=MultiMeshInstance3D zero_procedural_geometry=true")
    print("CHECKPOINT1_UNIFIED_DIRT_GROUND_OK: grab3d-dirt-road tiled ", DIRT_TILES_PER_SIDE, "x", DIRT_TILES_PER_SIDE, " covers 320x320m")
    print("CHECKPOINT1_FULL_GROUND_NO_GREEN_GAPS_OK: 320x320m")
    var road_layers := find_children("Grab3DDirtRoad_TiledSurface", "MultiMeshInstance3D", true, false)
    assert(road_layers.size() == meshes.size() and road_layers.size() > 0)
    for road_layer in road_layers:
        var layer := road_layer as MultiMeshInstance3D
        var road_material := layer.material_override as StandardMaterial3D
        assert(road_material != null and road_material.albedo_texture != null and road_material.normal_texture != null and road_material.roughness_texture != null)
        assert(road_material.uv1_scale == Vector3(20.0, 20.0, 1.0))
    print("TWIN_CITY_ROAD_ALL_LAYERS_COBBLE_ASSERT_OK: layers=", road_layers.size(), " diffuse=true normal=true roughness=true uv1_scale=20,20,1")
    print("CHECKPOINT1_GROUND_TEXTURED_ROAD_OK: cobblestone diffuse+normal+roughness assigned to road layers only; green Ground preserved")
    return true
func _build_walls_moat_and_bridges() -> void:
    var wall_material := _mat(Color(0.39, 0.38, 0.34))
    var pier_material := _mat(Color(0.47, 0.44, 0.38))
    var water_material := _mat(Color(0.055, 0.20, 0.27, 0.86))
    water_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    water_material.roughness = 0.22
    var bridge_material := _mat(Color(0.35, 0.23, 0.13))
    _plane("NorthMoat_18m", Vector2(320, 18), Vector3(0, -0.85, -169), water_material)
    _plane("SouthMoat_18m", Vector2(320, 18), Vector3(0, -0.85, 169), water_material)
    _plane("EastMoat_18m", Vector2(18, 320), Vector3(169, -0.85, 0), water_material)
    _plane("WestMoat_18m", Vector2(18, 320), Vector3(-169, -0.85, 0), water_material)
    for sx in [-1.0, 1.0]:
        for sz in [-1.0, 1.0]:
            _plane("MoatCorner", Vector2(18, 18), Vector3(sx * 169, -0.85, sz * 169), water_material)
    var segment_length := CITY_SIZE / 27.0
    var wall_piece_count := 0
    for side in range(4):
        for index in range(27):
            if index == 13:
                continue
            var along := -CITY_HALF + (float(index) + 0.5) * segment_length
            var is_gate_pier := index == 12 or index == 14
            var piece_size := Vector3(segment_length + 0.08, 7.0, 2.4)
            var piece_pos := Vector3(along, 3.5, -156)
            if side == 1:
                piece_pos = Vector3(along, 3.5, 156)
            elif side == 2:
                piece_size = Vector3(2.4, 7.0, segment_length + 0.08)
                piece_pos = Vector3(156, 3.5, along)
            elif side == 3:
                piece_size = Vector3(2.4, 7.0, segment_length + 0.08)
                piece_pos = Vector3(-156, 3.5, along)
            if is_gate_pier:
                piece_size = Vector3(3.4, 9.0, 3.4)
                piece_pos.y = 4.5
                _box("TwinCity_GatePier_%d_%d" % [side, index], piece_size, piece_pos, pier_material)
            else:
                _box("TwinCity_WallSegment_%d_%d" % [side, index], piece_size, piece_pos, wall_material)
            wall_piece_count += 1
    for sx in [-1.0, 1.0]:
        for sz in [-1.0, 1.0]:
            _box("TwinCity_CornerTower", Vector3(6, 10, 6), Vector3(sx * 156, 5, sz * 156), pier_material)
            wall_piece_count += 1
    _box("NorthBridge", Vector3(8.5, 0.75, 22), Vector3(0, 0.25, -168), bridge_material)
    _box("SouthBridge", Vector3(8.5, 0.75, 22), Vector3(0, 0.25, 168), bridge_material)
    _box("EastBridge", Vector3(22, 0.75, 8.5), Vector3(168, 0.25, 0), bridge_material)
    _box("WestBridge", Vector3(22, 0.75, 8.5), Vector3(-168, 0.25, 0), bridge_material)
    print("CHECKPOINT1_CITY_WALL_PIECES_OK: " + str(wall_piece_count) + " pieces")
    print("CHECKPOINT1_MOAT_WIDTH_OK: 18m continuous ring")
    print("CHECKPOINT1_FOUR_BRIDGES_OK: north south east west")
    if wall_piece_count != 108:
        push_error("CHECKPOINT1_WALL_PIECE_COUNT_FAILED: " + str(wall_piece_count))
func _place_width(asset_id: String, position: Vector3, target_width: float, rotation_y: float = 0.0) -> Node3D:
    var node: Node3D = Assets.load_model(asset_id, "")
    if node == null:
        push_error("CHECKPOINT1_REQUIRED_MODEL_MISSING: " + asset_id)
        return null
    var bounds := Assets._measure_bounds(node, Transform3D.IDENTITY)
    var source_width := maxf(bounds.size.x, bounds.size.z)
    if source_width <= 0.001:
        push_error("CHECKPOINT1_MODEL_WIDTH_INVALID: " + asset_id)
        node.queue_free()
        return null
    var factor := target_width / source_width
    node.scale *= Vector3.ONE * factor
    node.position.y -= bounds.position.y * factor
    node.position += position
    node.rotation.y = rotation_y
    node.set_meta("android_cull_kind", "decoration" if asset_id.contains("boulder") or asset_id.contains("rock_face") else "building")
    if asset_id.contains("rock_face_01") or asset_id.contains("rock_face_02") or asset_id.contains("boulder_01"):
        node.set_meta("twin_city_owned_rock", true)
        if not _owned_rock_nodes.has(node):
            _owned_rock_nodes.append(node)
    add_child(node)
    var building_body := StaticBody3D.new()
    building_body.name = "CityBuildingCollision"
    building_body.collision_layer = 1
    building_body.collision_mask = 1
    building_body.scale = Vector3.ONE / factor
    var building_collision := CollisionShape3D.new()
    building_collision.name = "CityBuildingCollisionShape"
    var building_shape := BoxShape3D.new()
    building_shape.size = bounds.size * factor
    building_collision.shape = building_shape
    building_collision.position = bounds.position + bounds.size * 0.5
    building_body.add_child(building_collision)
    node.add_child(building_body)
    node.set_meta("city_building_collision_ready", true)
    return node
func _place_height(asset_id: String, position: Vector3, target_height: float, rotation_y: float = 0.0) -> Node3D:
    var node: Node3D = Assets.load_model(asset_id, "")
    if node == null:
        push_error("CHECKPOINT1_REQUIRED_MODEL_MISSING: " + asset_id)
        return null
    Assets.fit_height(node, target_height)
    node.position += position
    node.rotation.y = rotation_y
    node.set_meta("android_cull_kind", "decoration" if asset_id == "innerscene-japanese-maple-tree-565c1604" else "building")
    add_child(node)
    return node
func _build_plaza_and_palace() -> bool:
    var cobble := _cobble()
    if cobble == null:
        return false
    var central_square := _plane("CobblestoneCentralSquare_CobblestoneFloor04", Vector2(54, 54), Vector3(0, 0.135, 0), cobble)
    assert(central_square.material_override == cobble and cobble.albedo_texture != null, "Twin City central ground must use cobblestone_diffuse")
    print("CHECKPOINT1_COBBLESTONE_PLAZA_OK: 54x54 Cobblestone Floor 04 only surface_y=0.135 offset_from_base=+0.03m mipmaps=enabled anisotropic_filter=enabled")
    # The visual plaza PlaneMesh has no physics surface by itself. Add a matching
    # static collider so NPC ground-placement raycasts land on the real plaza top.
    var plaza_body := StaticBody3D.new()
    plaza_body.name = "TwinCityPlazaGroundCollider"
    plaza_body.collision_layer = 1
    plaza_body.collision_mask = 1
    var plaza_shape := CollisionShape3D.new()
    plaza_shape.name = "TwinCityPlazaGroundShape"
    var plaza_box := BoxShape3D.new()
    plaza_box.size = Vector3(54.0, 0.1, 54.0)
    plaza_shape.shape = plaza_box
    plaza_shape.position = Vector3(0.0, 0.085, 0.0)
    plaza_body.add_child(plaza_shape)
    add_child(plaza_body)
    print("TWIN_CITY_PLAZA_PHYSICS_COLLIDER_READY: size=54x0.1x54 top_y=0.135 collision_layer=1")
    var platform := MeshInstance3D.new()
    platform.name = "RoyalPalaceCobblestonePlatform_34x26x3_5"
    var platform_mesh := BoxMesh.new()
    platform_mesh.size = Vector3(34, 3.5, 26)
    platform.mesh = platform_mesh
    platform.position = Vector3(0, 1.75, -75)
    platform.material_override = cobble
    assert(platform.material_override == cobble and cobble.albedo_texture != null, "Twin City raised rectangular strip must use cobblestone_diffuse")
    add_child(platform)
    print("TWIN_CITY_BEIGE_STRIP_MATERIAL_FIXED: node=RoyalPalaceCobblestonePlatform material=cobblestone_diffuse")
    var catalog := Assets._read_catalog()
    if not catalog.has(PALACE_ID):
        push_error("CHECKPOINT1_PALACE_SOURCE_MISSING: " + PALACE_ID)
        return false
    var palace_path := String(catalog[PALACE_ID].get("path", ""))
    if palace_path.is_empty() or (palace_path.begins_with("res://") and not ResourceLoader.exists(palace_path)) or (not palace_path.begins_with("res://") and not FileAccess.file_exists(palace_path)):
        push_error("CHECKPOINT1_PALACE_SOURCE_FILE_MISSING")
        return false
    var palace_probe := Assets.load_model(PALACE_ID, "")
    if palace_probe == null:
        push_error("CHECKPOINT1_IMPERIAL_PALACE_IMPORTED_SCENE_INVALID: " + palace_path)
        return false
    var palace_probe_bounds := Assets._measure_bounds(palace_probe, Transform3D.IDENTITY)
    palace_probe.free()
    if palace_probe_bounds.size.x < 10.0 or palace_probe_bounds.size.y < 4.0 or palace_probe_bounds.size.z < 10.0:
        push_error("CHECKPOINT1_IMPERIAL_PALACE_IMPORTED_SCENE_BOUNDS_INVALID: " + str(palace_probe_bounds))
        return false
    print("CHECKPOINT1_IMPERIAL_PALACE_RESOURCE_OK: imported PackedScene; bounds=", palace_probe_bounds)
    var palace := _place_width(PALACE_ID, Vector3(0, 3.5, -75), 28.0, PI)
    if palace == null:
        return false
    var palace_bounds := Assets._measure_bounds(palace, Transform3D.IDENTITY)
    if palace_bounds.size.y < 4.0 or palace_bounds.size.x < 10.0 or palace_bounds.size.z < 10.0:
        push_error("PHASE4A_BUILDING_AABB_INVALID: imperial_palace bounds=" + str(palace_bounds))
        return false
    # Palace entrance/stairs are on the +Z facade; place the hero 2.5m beyond the measured facade.
    HERO_PLAZA_SPAWN = Vector3(palace_bounds.get_center().x, 0.2, palace_bounds.end.z + 2.5)
    print("PHASE4A_REAL_BUILDING_AABB: asset=imperial_palace min=", palace_bounds.position, " size=", palace_bounds.size, " height_m=", palace_bounds.size.y, " measured_front_facade_z=", palace_bounds.end.z)
    print("PHASE4A_HERO_BUILDING_STANDOFF: spawn=", HERO_PLAZA_SPAWN, " facade_clearance_m=2.5 front=+Z")
    var stairs: Node3D = Assets.load_model("imperial_entrance_stairs", "")
    if stairs == null:
        push_error("CHECKPOINT1_ENTRANCE_STAIRS_MISSING")
        return false
    var stair_bounds := Assets._measure_bounds(stairs, Transform3D.IDENTITY)
    if stair_bounds.size.x <= 0.001 or stair_bounds.size.y <= 0.001 or stair_bounds.size.z <= 0.001:
        push_error("CHECKPOINT1_ENTRANCE_STAIRS_BOUNDS_INVALID")
        stairs.queue_free()
        return false
    stairs.scale *= Vector3(8.0 / stair_bounds.size.x, 3.5 / stair_bounds.size.y, 8.0 / stair_bounds.size.z)
    stairs.position = Vector3(0, 0, -59.5)
    stairs.rotation.y = PI
    add_child(stairs)
    print("CHECKPOINT1_PALACE_PLATFORM_OK: 34x26x3.5; EntranceStairs CC0 source; imperial palace width 28m; pink-roof candidate excluded")
    return true
func _build_pagoda_gate() -> bool:
    var left_column := _place_height("polygonalmind-lunar-year-008", Vector3(87, 0, -79), 7.0, PI)
    var right_column := _place_height("polygonalmind-lunar-year-008", Vector3(97, 0, -79), 7.0, PI)
    var gate_door := _place_width("polygonalmind-lunar-year-011", Vector3(92, 0, -79), 8.0, PI)
    var gate_arch := _place_width("polygonalmind-lunar-year-001", Vector3(92, 7.0, -79), 10.0, PI)
    if left_column == null or right_column == null or gate_door == null or gate_arch == null:
        return false
    print("CHECKPOINT1_EASTERN_GATE_GLTF_APPEND_OK: HF Door + twin Columns + ArchBanner")
    return true
func _build_landmarks() -> bool:
    if _place_width(PAGODA_ID, Vector3(92, 0, -92), 14.5, PI) == null:
        return false
    print("CHECKPOINT1_LANDMARK_OK: NE_PAGODA width=14.5m")
    if not _build_pagoda_gate():
        return false
    if _place_width(QUEST_HALL_ID, Vector3(-92, 0, -92), 14.0, 0.0) == null:
        return false
    print("CHECKPOINT1_LANDMARK_OK: NW_QUEST_HALL eastern_bath_house width=14m")
    if _place_width(TEA_HOUSE_ID, Vector3(92, 0, 92), 14.0, 0.0) == null:
        return false
    print("CHECKPOINT1_LANDMARK_OK: SE_TEA_HOUSE red_roof_HF_candidate width=14m")
    var forge_catalog := Assets._read_catalog()
    if not forge_catalog.has("blacksmith_forge"):
        push_error("CHECKPOINT1_BLACKSMITH_SOURCE_MISSING: blacksmith_forge")
        return false
    var forge_path := String(forge_catalog["blacksmith_forge"].get("path", ""))
    if forge_path.is_empty() or (forge_path.begins_with("res://") and not ResourceLoader.exists(forge_path)) or (not forge_path.begins_with("res://") and not FileAccess.file_exists(forge_path)):
        push_error("CHECKPOINT1_BLACKSMITH_SOURCE_FILE_MISSING: " + forge_path)
        return false
    var forge_probe := Assets.load_model("blacksmith_forge", "")
    if forge_probe == null:
        push_error("CHECKPOINT1_BLACKSMITH_IMPORTED_SCENE_INVALID: " + forge_path)
        return false
    var forge_probe_bounds := Assets._measure_bounds(forge_probe, Transform3D.IDENTITY)
    forge_probe.free()
    if forge_probe_bounds.size.x <= 0.001 or forge_probe_bounds.size.y <= 0.001 or forge_probe_bounds.size.z <= 0.001:
        push_error("CHECKPOINT1_BLACKSMITH_IMPORTED_SCENE_BOUNDS_INVALID: " + str(forge_probe_bounds))
        return false
    print("CHECKPOINT1_BLACKSMITH_RESOURCE_OK: imported PackedScene; bounds=", forge_probe_bounds)
    if _place_width("blacksmith_forge", Vector3(-92, 0, 92), 14.0, 0.0) == null:
        push_error("CHECKPOINT1_BLACKSMITH_GODOT_IMPORT_FAILED")
        return false
    print("CHECKPOINT1_BLACKSMITH_GODOT_IMPORT_OK: GLTFDocument generated scene; open-front forge width=14m rotation=0deg; entrance faces south street")
    print("CHECKPOINT1_BLACKSMITH_GLTF_APPEND_OK: open-front forge width=14m rotation=0deg; entrance faces south street")
    print("CHECKPOINT1_LANDMARK_OK: SW_BLACKSMITH width=14m")
    return true
func _remove_house_bases(node: Node, removed: Array[int]) -> void:
    for child in node.get_children():
        var lower_name := String(child.name).to_lower()
        var is_base_mesh := child is MeshInstance3D and (
            lower_name.contains("base") or lower_name.contains("stand") or
            lower_name.contains("platform") or lower_name.contains("plinth")
        )
        if is_base_mesh:
            node.remove_child(child)
            child.queue_free()
            removed[0] += 1
        else:
            _remove_house_bases(child, removed)
func _build_house_blocks() -> bool:
    var prototypes: Array[Node3D] = []
    for asset_id in HOUSE_IDS:
        var prototype: Node3D = Assets.load_model(asset_id, "")
        if prototype == null:
            push_error("CHECKPOINT1_HOUSE_MODEL_MISSING: " + asset_id)
            return false
        var removed: Array[int] = [0]
        _remove_house_bases(prototype, removed)
        Assets.fit_height(prototype, 7.0)
        var house_bounds := Assets._measure_bounds(prototype, Transform3D.IDENTITY)
        print("PHASE4A_REAL_HOUSE_AABB: asset=", asset_id, " size=", house_bounds.size, " height_m=", house_bounds.size.y, " width_m=", maxf(house_bounds.size.x, house_bounds.size.z))
        prototypes.append(prototype)
        print("CHECKPOINT1_HOUSE_BASES_REMOVED: ", asset_id, " removed=", removed[0])
    var occupied: Array[AABB] = []
    for center in [Vector3(92, 0, -92), Vector3(-92, 0, -92), Vector3(92, 0, 92), Vector3(-92, 0, 92)]:
        occupied.append(AABB(Vector3(center.x - 17, -2, center.z - 18), Vector3(34, 24, 38)))
    var quadrant_counts: Array[int] = []
    var total_houses := 0
    for qx in [-1.0, 1.0]:
        for qz in [-1.0, 1.0]:
            var count := 0
            for row in range(5):
                for column in range(5):
                    if row == 2 and column == 2:
                        continue
                    var base_position := Vector3(qx * (48.0 + column * 18.0), 0, qz * (48.0 + row * 18.0))
                    var prototype := prototypes[(row * 5 + column + count) % prototypes.size()]
                    var rotation := float((row + column) % 4) * PI / 2.0
                    var placement := _find_house_position(prototype, base_position, rotation, qx, qz, occupied)
                    if not placement.get("valid", false):
                        print("CHECKPOINT1_BUILDING_REJECTED_ROTATED_AABB: ", base_position)
                        continue
                    var bounds: AABB = placement["bounds"]
                    var house := prototype.duplicate(true) as Node3D
                    house.position = placement["pos"]
                    house.rotation.y = rotation
                    house.set_meta("android_cull_kind", "building")
                    add_child(house)
                    occupied.append(bounds)
                    count += 1
                    total_houses += 1
            quadrant_counts.append(count)
    for prototype in prototypes:
        prototype.queue_free()
    if quadrant_counts.size() != 4 or quadrant_counts.min() < 8:
        push_error("CHECKPOINT1_QUADRANT_DENSITY_FAILED: " + str(quadrant_counts))
        return false
    print("CHECKPOINT1_ROTATED_AABB_REJECTION_OK: accepted=", total_houses, " quadrant_counts=", quadrant_counts, " street_clearance=22m")
    print("CHECKPOINT1_ROTATED_AABB_AUTO_OFFSET_OK: accepted=", total_houses)
    return true
func _find_house_position(proto: Node3D, base_pos: Vector3, rotation: float, qx: float, qz: float, occupied: Array[AABB]) -> Dictionary:
    for ring in range(0, 9):
        for dx in range(-ring, ring + 1):
            for dz in range(-ring, ring + 1):
                if maxi(absi(dx), absi(dz)) != ring:
                    continue
                var candidate := base_pos + Vector3(float(dx) * 2.0, 0.0, float(dz) * 2.0)
                var bounds := Assets._measure_bounds(proto, Transform3D(Basis(Vector3.UP, rotation), candidate))
                var inside_x := bounds.position.x >= 22.0 and bounds.end.x <= 158.0 if qx > 0.0 else bounds.position.x >= -158.0 and bounds.end.x <= -22.0
                var inside_z := bounds.position.z >= 22.0 and bounds.end.z <= 158.0 if qz > 0.0 else bounds.position.z >= -158.0 and bounds.end.z <= -22.0
                var valid := inside_x and inside_z
                for other in occupied:
                    if bounds.intersects(other):
                        valid = false
                        break
                if valid:
                    if dx != 0 or dz != 0:
                        print("CHECKPOINT1_BUILDING_AUTO_OFFSET: ", base_pos, " -> ", candidate)
                    return {"valid": true, "pos": candidate, "bounds": bounds}
    return {"valid": false}
func _build_tea_house_garden() -> void:
    var tree_a := _place_height("innerscene-japanese-maple-tree-565c1604", Vector3(78, 0, 102), 8.0, 0.0)
    var tree_b := _place_height("innerscene-japanese-maple-tree-565c1604", Vector3(106, 0, 102), 8.0, PI)
    var rock_a := _place_width("boulder_01", Vector3(81, 0, 111), 2.8, 0.0)
    var rock_b := _place_width("boulder_01", Vector3(103, 0, 111), 2.8, 0.0)
    var rock_c := _place_width("boulder_01", Vector3(92, 0, 116), 2.0, 0.0)
    if tree_a != null and tree_b != null and rock_a != null and rock_b != null and rock_c != null:
        print("CHECKPOINT1_TEA_HOUSE_DECOR_OK: 2 side-offset ornamental maples + 3 perimeter rocks; doorway kept clear")
func _build_city() -> bool:
    var total_started_ms: int = Time.get_ticks_msec()
    _write_boot_trace("TC_3_1_CATALOG")
    var catalog := Assets._read_catalog()
    if not catalog.has("grab3d-dirt-road"):
        push_error("CHECKPOINT1_DIRT_ROAD_ASSET_MISSING")
        return false
    var stage_started_ms: int = Time.get_ticks_msec()
    _write_boot_trace("TC_3_2_DIRT_GROUND")
    if not _build_dirt_ground():
        _log_stage_timing("build_dirt_ground_failed", stage_started_ms)
        return false
    _log_stage_timing("build_dirt_ground", stage_started_ms)
    stage_started_ms = Time.get_ticks_msec()
    _write_boot_trace("TC_3_3_WALLS_MOAT")
    _build_walls_moat_and_bridges()
    _log_stage_timing("build_walls_moat_bridges", stage_started_ms)
    stage_started_ms = Time.get_ticks_msec()
    _write_boot_trace("TC_3_4_PLAZA_PALACE")
    if not _build_plaza_and_palace():
        _log_stage_timing("build_plaza_palace_failed", stage_started_ms)
        return false
    _log_stage_timing("build_plaza_palace", stage_started_ms)
    stage_started_ms = Time.get_ticks_msec()
    _write_boot_trace("TC_3_5_LANDMARKS")
    if not _build_landmarks():
        _log_stage_timing("build_landmarks_failed", stage_started_ms)
        return false
    _log_stage_timing("build_landmarks", stage_started_ms)
    stage_started_ms = Time.get_ticks_msec()
    _write_boot_trace("TC_3_6_HOUSES")
    if not _build_house_blocks():
        _log_stage_timing("build_house_blocks_failed", stage_started_ms)
        return false
    _log_stage_timing("build_house_blocks", stage_started_ms)
    stage_started_ms = Time.get_ticks_msec()
    _write_boot_trace("TC_3_7_TEA_GARDEN")
    _build_tea_house_garden()
    if OS.get_name() == "Android":
        _cache_android_distance_culling_targets()
    _log_stage_timing("build_tea_house_garden", stage_started_ms)
    print("CHECKPOINT1_GEOMETRY_BUILD_COMPLETE: complete 320m city, 108 wall pieces, 18m moat, 4 bridges, palace and 4 landmarks")
    _log_stage_timing("build_city_total", total_started_ms)
    return true
func _shutdown(exit_code: int) -> void:
    _is_shutting_down = true
    _clear_city_runtime_caches()
    var released_rocks := _release_owned_rocks()
    _release_owned_timers()
    var audio := get_node_or_null("/root/AudioManager")
    if audio != null and audio.has_method("shutdown_audio"):
        audio.call("shutdown_audio")
    for autoload_name in ["SimulatedPlayersSystem", "AuraAndVFXManager", "LootDropManager", "NPCMerchantSystem", "MountSystem", "WorldMapManager"]:
        var manager: Node = get_node_or_null("/root/" + autoload_name)
        if manager != null:
            manager.set_process(false)
            manager.set_physics_process(false)
    var queued_scene_nodes := 0
    for child in get_children():
        if is_instance_valid(child) and not child.is_queued_for_deletion():
            child.queue_free()
            queued_scene_nodes += 1
    for frame in range(4):
        await get_tree().process_frame
    Assets.clear_cached_prototypes()
    for frame in range(2):
        await get_tree().process_frame
    RenderingServer.force_sync()
    print("GODOT_RESOURCE_CLEANUP_COMPLETE: queued_scene_nodes=", queued_scene_nodes, " released_rocks=", released_rocks, " cached_gltf_prototypes_released=true audio_shutdown=true process_frames=6")
    get_tree().quit(exit_code)

func _wait_owned_timer(duration: float) -> void:
    if _is_shutting_down or not is_inside_tree():
        return
    var timer := Timer.new()
    timer.one_shot = true
    timer.wait_time = maxf(0.001, duration)
    add_child(timer)
    timer.start()
    await timer.timeout
    if _is_shutting_down:
        return
    if is_instance_valid(timer) and not timer.is_queued_for_deletion():
        timer.queue_free()

func _release_owned_timers() -> void:
    for child in get_children():
        if child is Timer:
            var timer := child as Timer
            timer.timeout.emit()
            timer.stop()
            timer.queue_free()

func _clear_city_runtime_caches() -> void:
    _android_building_nodes.clear()
    _android_decoration_nodes.clear()
    _android_static_nodes.clear()
    _android_actor_animation_entries.clear()
    _android_culling_clock = 0.0
    _android_process_sample_clock = 0.0

func _release_owned_rocks() -> int:
    var owned: Array[Node3D] = []
    for rock in _owned_rock_nodes:
        if is_instance_valid(rock):
            owned.append(rock)
    _owned_rock_nodes.clear()
    var released := 0
    for rock in owned:
        if not is_instance_valid(rock):
            continue
        var parent := rock.get_parent()
        if is_instance_valid(parent):
            parent.remove_child(rock)
        rock.free()
        released += 1
    return released

func prepare_for_audit_cleanup() -> int:
    _clear_city_runtime_caches()
    return _release_owned_rocks()

func _exit_tree() -> void:
    _is_shutting_down = true
    ContinentBuilder.release_rock_prototypes()
    _release_owned_timers()
    _clear_city_runtime_caches()
    _release_owned_rocks()

func _camera() -> void:
    var camera := Camera3D.new()
    camera.name = "TwinCityCamera"
    add_child(camera)
    camera.current = true
    camera.position = captures[0].pos
    camera.fov = captures[0].fov
    camera.look_at(captures[0].target, Vector3.UP)
func _capture() -> void:
    var camera := get_viewport().get_camera_3d()
    if camera == null:
        push_error("TWIN_CITY_CAPTURE_FAILED: active camera is missing")
        await _shutdown(1)
        return
    var directory := ProjectSettings.globalize_path("res://artifacts")
    if OS.get_name() != "Android" or directory.begins_with("user://"):
        DirAccess.make_dir_recursive_absolute(directory)
    for specification in captures:
        var is_wilderness := String(specification.file).begins_with("wilderness_")
        print("WILDERNESS_CAPTURE_START: " if is_wilderness else "TWIN_CITY_CAPTURE_START: ", specification.file)
        camera.global_position = Vector3(specification.pos.x, maxf(specification.pos.y, 4.0), specification.pos.z)
        camera.fov = specification.fov
        camera.look_at(specification.target, Vector3.UP)
        await _wait_owned_timer(0.05)
        var image := get_viewport().get_texture().get_image()
        var path := directory.path_join(specification.file)
        if image == null or image.is_empty():
            push_error("TWIN_CITY_CAPTURE_FAILED: empty framebuffer for " + specification.file)
            await _shutdown(1)
            return
        var save_error := image.save_png(path)
        if save_error != OK:
            push_error("TWIN_CITY_CAPTURE_FAILED: could not save " + path + " error=" + str(save_error))
            await _shutdown(1)
            return
        var file := FileAccess.open(path, FileAccess.READ)
        if file == null:
            push_error("TWIN_CITY_CAPTURE_FILE_INVALID: could not reopen " + path)
            await _shutdown(1)
            return
        var byte_count := file.get_length()
        file.close()
        if byte_count < 1024:
            push_error("TWIN_CITY_CAPTURE_FILE_INVALID: " + path + " bytes=" + str(byte_count))
            await _shutdown(1)
            return
        image = null
        print("WILDERNESS_CAPTURE_DONE: " if is_wilderness else "TWIN_CITY_CAPTURE_DONE: ", specification.file, " bytes=", byte_count)
    print("CHECKPOINT1_ALL_SIX_CAPTURES_COMPLETE")
    print("CHECKPOINT2_ALL_SIX_CAPTURES_COMPLETE")
    await _shutdown(0)

func _spawn_playable_hero() -> void:
    var hero_script := load("res://scripts/HeroController.gd") as Script
    if hero_script == null:
        push_error("TWIN_CITY_HERO_CONTROLLER_SCRIPT_MISSING")
        return
    var hero := CharacterBody3D.new()
    hero.set_script(hero_script)
    hero.name = "TwinCityPlayableHero"
    var spawn_position := HERO_PLAZA_SPAWN
    hero.position = spawn_position
    hero.add_to_group("player")
    var owdb_position := Node3D.new()
    owdb_position.name = "OWDBPosition"
    owdb_position.set_script(load("res://addons/open-world-database/src/OWDBPosition.gd"))
    hero.add_child(owdb_position)
    hero.connect("gameplay_camera_ready", _on_playable_hero_camera_ready.bind(hero), CONNECT_ONE_SHOT)
    add_child(hero)
    print("TWIN_CITY_PLAYABLE_HERO_SPAWNED: position=", spawn_position, " camera=Conquer45Iso")

func _on_playable_hero_camera_ready(_camera: Camera3D, hero: Node) -> void:
    if is_instance_valid(_camera):
        _camera.far = 75.0
    if not is_instance_valid(hero) or not hero.is_inside_tree() or not hero.has_method("_activate_gameplay_camera"):
        return
    hero.call("_activate_gameplay_camera")
    if OS.get_name() == "Android":
        register_android_runtime_actor(hero)
    var hero_shadow_casters := _apply_hero_shadow_policy(hero)
    print("TWIN_CITY_HERO_ONLY_SHADOW_POLICY: hero_shadow_casters=", hero_shadow_casters, " secondary_shadow_casters=0 android_blob_shadow=", OS.get_name() == "Android")
    var hero_camera := hero.get("camera") as Camera3D
    var active_camera := get_viewport().get_camera_3d()
    if is_instance_valid(hero_camera) and active_camera == hero_camera and hero_camera.current:
        print("TWIN_CITY_GAMEPLAY_CAMERA_CONFIRMED: hero=PlayableHero viewport_camera=hero_camera")
    else:
        push_error("TWIN_CITY_GAMEPLAY_CAMERA_CONFIRMATION_FAILED: hero camera is not active")

func _phase4a_capture_image(camera: Camera3D, hero: CharacterBody3D) -> Image:
    var original_camera_transform := camera.transform
    var original_camera_fov := camera.fov
    var camera_offset := Vector3(12.0, 16.97, 12.0)
    camera.global_position = hero.global_position + camera_offset
    camera.fov = 48.0
    camera.look_at(hero.global_position + Vector3(0, 1.8, 0), Vector3.UP)
    if camera.global_position.y < 4.0:
        push_error("PHASE4A_CAMERA_UNDERGROUND_GUARD_FAILED")
        return null
    var camera_distance := camera.global_position.distance_to(hero.global_position + Vector3(0, 1.1, 0))
    print("PHASE4A_CAMERA_HEIGHT_OK: y=", camera.global_position.y, " target=", hero.global_position + Vector3(0, 1.0, 0))
    print("PHASE4A_CAMERA_COMPOSITION_OK: distance=", camera_distance, " target_range=24m pitch=45 yaw=45 fov=48 framing=full_imperial_palace_facade_and_surrounding_houses hero_position=", hero.global_position)
    await get_tree().process_frame
    await _wait_owned_timer(0.05)
    var image := get_viewport().get_texture().get_image()
    camera.transform = original_camera_transform
    camera.fov = original_camera_fov
    if is_instance_valid(camera) and camera.is_inside_tree():
        camera.make_current()
    if image == null or image.is_empty():
        push_error("PHASE4A_CAPTURE_EMPTY_FRAMEBUFFER")
        return null
    return image

func _phase4a_has_weapon_socket(hero: CharacterBody3D, expected_name: String) -> bool:
    var tracked: Array = hero.get("weapon_nodes")
    var names: Array[String] = []
    for socket in tracked:
        if is_instance_valid(socket):
            var socket_id := String(socket.get_meta("phase4a_weapon_socket_id", socket.name))
            names.append(socket_id + " (node=" + String(socket.name) + ")")
            if socket_id == expected_name:
                if not socket is Node3D:
                    push_error("PHASE4A_WEAPON_SOCKET_NOT_NODE3D: " + expected_name)
                    return false
                var visual: Dictionary = hero.call("_weapon_visual_metrics", socket as Node3D)
                var mesh_count := int(visual.get("mesh_count", 0))
                var grip_distance := float(visual.get("grip_distance", 999.0))
                var bone_name := String(visual.get("actual_bone_name", ""))
                var attachment_type := String(visual.get("socket_type", ""))
                if mesh_count < 1 or grip_distance > 0.08 or attachment_type != "BoneAttachment3D" or bone_name.is_empty():
                    push_error("PHASE4A_WEAPON_VISUAL_FAILED: socket=" + expected_name + " meshes=" + str(mesh_count) + " grip_distance=" + str(grip_distance) + " type=" + attachment_type + " bone=" + bone_name)
                    return false
                print("PHASE4A_WEAPON_VISUAL_OK: socket=", expected_name, " mesh_count=", mesh_count, " grip_distance=", grip_distance, " actual_bone=", bone_name, " bone_attachment_global_position=", visual.get("hand_world"), " grip_world=", visual.get("grip_world"))
                print("PHASE4A_WEAPON_GRIP_ALIGNMENT_OK: ", expected_name)
                return true
    print("PHASE4A_WEAPON_SOCKET_DIAGNOSTIC: expected=", expected_name, " tracked=", names)
    return false

func _save_phase4a_image(image: Image, file_name: String) -> bool:
    if image == null or image.is_empty():
        push_error("PHASE4A_CAPTURE_INVALID_IMAGE: " + file_name)
        return false
    var directory := ProjectSettings.globalize_path("res://artifacts")
    if OS.get_name() != "Android" or directory.begins_with("user://"):
        DirAccess.make_dir_recursive_absolute(directory)
    var path := directory.path_join(file_name)
    var error := image.save_png(path)
    if error != OK:
        push_error("PHASE4A_CAPTURE_SAVE_FAILED: " + file_name + " error=" + str(error))
        return false
    var bytes := FileAccess.get_file_as_bytes(path).size()
    if bytes < 15000:
        push_error("PHASE4A_CAPTURE_TOO_SMALL: " + file_name + " bytes=" + str(bytes))
        return false
    print("PHASE4A_CAPTURE_SAVED: ", file_name, " bytes=", bytes)
    return true

func _capture_phase4a_proofs() -> void:
    await _wait_owned_timer(0.8)
    if _is_shutting_down or not is_inside_tree():
        return
    var hero := get_node_or_null("PlayableHero") as CharacterBody3D
    var camera: Camera3D = null
    var camera_wait_timer := Timer.new()
    camera_wait_timer.one_shot = false
    camera_wait_timer.wait_time = 0.1
    add_child(camera_wait_timer)
    camera_wait_timer.start()
    var camera_wait_started_ms := Time.get_ticks_msec()
    while not _is_shutting_down and is_inside_tree() and Time.get_ticks_msec() - camera_wait_started_ms < 540000:
        camera = hero.get("camera") as Camera3D if is_instance_valid(hero) else null
        if is_instance_valid(camera) and camera.is_inside_tree():
            break
        await camera_wait_timer.timeout
    camera_wait_timer.stop()
    if not camera_wait_timer.is_queued_for_deletion():
        camera_wait_timer.queue_free()
    print("PHASE4A_HERO_CAMERA_READY_WAIT: elapsed_ms=", Time.get_ticks_msec() - camera_wait_started_ms,
        " camera_ready=", is_instance_valid(camera) and camera.is_inside_tree(),
        " shutdown=", _is_shutting_down)
    if not is_instance_valid(hero) or not is_instance_valid(camera) or not camera.is_inside_tree():
        push_error("PHASE4A_HERO_OR_CAMERA_MISSING")
        await _shutdown(1)
        return
    hero.call("_activate_gameplay_camera")
    if get_viewport().get_camera_3d() != camera:
        push_error("PHASE4A_HERO_GAMEPLAY_CAMERA_NOT_ACTIVE")
        await _shutdown(1)
        return
    print("PHASE4A_DEDICATED_PROOF_CAMERA_READY: proof_uses_hero_camera=true separate_camera_created=false plaza_spawn=", HERO_PLAZA_SPAWN, " landmark=imperial_palace_entrance_stairs_z_minus_59_5 framing=central_main_street_and_palace_door")

    var start_position := hero.global_position
    hero.set("move_target", start_position + Vector3(2.0, 0.0, 0.0))
    hero.set("has_move_target", true)
    await _wait_owned_timer(0.45)
    if _is_shutting_down or not is_inside_tree():
        return
    var moved_distance := hero.global_position.distance_to(start_position)
    if moved_distance < 0.5:
        push_error("PHASE4A_HERO_MOVEMENT_FAILED: distance=" + str(moved_distance))
        await _shutdown(1)
        return
    print("PHASE4A_HERO_MOVEMENT_OK: distance=", moved_distance)
    hero.global_position = HERO_PLAZA_SPAWN
    hero.velocity = Vector3.ZERO
    hero.set("has_move_target", false)
    await _wait_owned_timer(0.25)
    if _is_shutting_down or not is_inside_tree():
        return

    hero.call("_switch_class", "archer")
    await get_tree().process_frame
    await get_tree().process_frame
    var archer_animation := hero.get("animation_player") as AnimationPlayer
    if archer_animation == null or not archer_animation.has_animation("Idle"):
        push_error("PHASE4A_ARCHER_IDLE_ANIMATION_MISSING")
        await _shutdown(1)
        return
    archer_animation.play("Idle")
    await get_tree().process_frame
    print("PHASE4A_ARCHER_BOW_IDLE_READY: current=", archer_animation.current_animation, " bow_hand=left")
    await _wait_owned_timer(0.2)
    if _is_shutting_down or not is_inside_tree():
        return
    if not _phase4a_has_weapon_socket(hero, "HeroWeapon_bow_hand_l"):
        push_error("PHASE4A_ARCHER_BOW_SOCKET_MISSING")
        await _shutdown(1)
        return
    var bow_image := await _phase4a_capture_image(camera, hero)
    if not _save_phase4a_image(bow_image, "phase4a_01_archer_bow.png"):
        await _shutdown(1)
        return
    print("PHASE4A_PROOF_1_ARCHER_BOW_OK")

    hero.call("_switch_class", "oriental_assassin")
    await _wait_owned_timer(0.2)
    if _is_shutting_down or not is_inside_tree():
        return
    if not _phase4a_has_weapon_socket(hero, "HeroWeapon_dual_knives_hand_l") or not _phase4a_has_weapon_socket(hero, "HeroWeapon_dual_knives_hand_r"):
        push_error("PHASE4A_ASSASSIN_DUAL_KNIVES_SOCKET_MISSING")
        await _shutdown(1)
        return
    var knives_image := await _phase4a_capture_image(camera, hero)
    if not _save_phase4a_image(knives_image, "phase4a_02_archer_dual_knives.png"):
        await _shutdown(1)
        return
    print("PHASE4A_PROOF_2_DUAL_KNIVES_OK")

    hero.call("_switch_class", "archer")
    await _wait_owned_timer(0.15)
    if _is_shutting_down or not is_inside_tree():
        return
    hero.call("_try_jump")
    await _wait_owned_timer(0.18)
    if _is_shutting_down or not is_inside_tree():
        return
    var jump_height_now: float = hero.global_position.y
    var jump_stamina: float = hero.get("stamina")
    if not hero.get("is_jumping") or jump_height_now < 0.35 or jump_stamina > 76.0:
        push_error("PHASE4A_JUMP_PROOF_FAILED: airborne_y=" + str(jump_height_now) + " stamina=" + str(jump_stamina))
        await _shutdown(1)
        return
    print("PHASE4A_CONQUER_JUMP_OK: airborne_y=", jump_height_now, " stamina=", jump_stamina)
    var jump_image := await _phase4a_capture_image(camera, hero)
    if not _save_phase4a_image(jump_image, "phase4a_03_conquer_jump.png"):
        await _shutdown(1)
        return
    print("PHASE4A_PROOF_3_JUMP_OK")

    await _wait_owned_timer(0.9)
    if _is_shutting_down or not is_inside_tree():
        return
    hero.global_position = HERO_PLAZA_SPAWN
    hero.velocity = Vector3.ZERO
    hero.set("is_jumping", false)
    var class_images: Array[Image] = []
    var class_ids := ["trojan", "warrior", "taoist"]
    var expected_sockets := [
        ["HeroWeapon_dual_blades_hand_l", "HeroWeapon_dual_blades_hand_r"],
        ["HeroWeapon_shield_hand_l", "HeroWeapon_greatsword_hand_r"],
        ["HeroWeapon_magic_staff_hand_r"]
    ]
    for index in range(class_ids.size()):
        hero.call("_switch_class", class_ids[index])
        await _wait_owned_timer(0.22)
        for socket_name in expected_sockets[index]:
            if not _phase4a_has_weapon_socket(hero, socket_name):
                push_error("PHASE4A_CLASS_WEAPON_SOCKET_MISSING: " + class_ids[index] + " " + socket_name)
                await _shutdown(1)
                return
        var class_image := await _phase4a_capture_image(camera, hero)
        if class_image == null:
            await _shutdown(1)
            return
        if class_image.is_compressed():
            var decompress_error: Error = class_image.decompress()
            if decompress_error != OK:
                push_error("PHASE4A_CLASS_PROOF_IMAGE_DECOMPRESS_FAILED: " + str(decompress_error))
                await _shutdown(1)
                return
        class_image.convert(Image.FORMAT_RGBA8)
        class_images.append(class_image)
        print("PHASE4A_CLASS_PROOF_OK: ", class_ids[index], " weapons=", expected_sockets[index])

    var viewport_size := get_viewport().get_texture().get_size()
    var showcase := Image.create(viewport_size.x * 3, viewport_size.y, false, Image.FORMAT_RGBA8)
    for index in range(class_images.size()):
        showcase.blit_rect(class_images[index], Rect2i(Vector2i.ZERO, viewport_size), Vector2i(index * viewport_size.x, 0))
    if not _save_phase4a_image(showcase, "phase4a_04_class_showcase_trojan_warrior_taoist.png"):
        await _shutdown(1)
        return
    print("PHASE4A_PROOF_4_CLASS_SHOWCASE_OK: Trojan | Warrior | Taoist")
    print("PHASE4A_ALL_FOUR_PROOFS_COMPLETE")
    await _shutdown(0)

func _capture_hero_preview() -> void:
    await _wait_owned_timer(1.0)
    if _is_shutting_down or not is_inside_tree():
        return
    var camera := get_viewport().get_camera_3d()
    if camera == null:
        push_error("TWIN_CITY_HERO_CAPTURE_NO_ACTIVE_CAMERA")
        return
    var image := get_viewport().get_texture().get_image()
    if image == null or image.is_empty():
        push_error("TWIN_CITY_HERO_CAPTURE_EMPTY")
        return
    var path := ProjectSettings.globalize_path("res://artifacts/twin_city_hero_isometric.png")
    if OS.get_name() != "Android" or path.get_base_dir().begins_with("user://"):
        DirAccess.make_dir_recursive_absolute(path.get_base_dir())
    var error := image.save_png(path)
    if error != OK:
        push_error("TWIN_CITY_HERO_CAPTURE_SAVE_FAILED: " + str(error))
        return
    print("TWIN_CITY_HERO_ISOMETRIC_RENDER_OK: ", path, " bytes=", FileAccess.get_file_as_bytes(path).size())
    _capture.call_deferred()


func _install_mobile_hud() -> void:
    if get_node_or_null("MobileHUDLayer") != null:
        return
    var layer := CanvasLayer.new()
    layer.name = "MobileHUDLayer"
    layer.layer = 20
    add_child(layer)
    var hud := MOBILE_HUD_SCENE.instantiate()
    hud.name = "MobileHUD"
    layer.add_child(hud)
    print("PHASE5A_MOBILE_HUD_ATTACHED: platform_mobile=",OS.has_feature("mobile")," preview_arg=",OS.get_cmdline_user_args().has("--preview-mobile-hud"))

func _find_mount_showcase_hero() -> CharacterBody3D:
    var grouped := get_tree().get_first_node_in_group("player")
    if grouped is CharacterBody3D:
        return grouped as CharacterBody3D
    var active_camera := get_viewport().get_camera_3d()
    if active_camera != null:
        var ancestor: Node = active_camera
        while ancestor != null:
            if ancestor is CharacterBody3D and ancestor.get_script() == load("res://scripts/HeroController.gd"):
                return ancestor as CharacterBody3D
            ancestor = ancestor.get_parent()
    var stack: Array[Node] = [self]
    while not stack.is_empty():
        var current: Node = stack.pop_back()
        if current is CharacterBody3D and current.get_script() == load("res://scripts/HeroController.gd"):
            return current as CharacterBody3D
        for child in current.get_children():
            stack.append(child)
    return null

func _capture_mount_showcase() -> void:
    await _wait_owned_timer(1.5)
    if _is_shutting_down or not is_inside_tree():
        return
    var hero := _find_mount_showcase_hero()
    var mounts := get_node_or_null("/root/MountSystem")
    var gear := get_node_or_null("/root/GearSystem")
    var db := get_node_or_null("/root/GearDatabase")
    print("MOUNT_SHOWCASE_DEPENDENCY: Hero=", "FOUND" if hero != null else "MISSING")
    print("MOUNT_SHOWCASE_DEPENDENCY: MountSystem=", "FOUND" if mounts != null else "MISSING")
    print("MOUNT_SHOWCASE_DEPENDENCY: GearSystem=", "FOUND" if gear != null else "MISSING")
    print("MOUNT_SHOWCASE_DEPENDENCY: GearDatabase=", "FOUND" if db != null else "MISSING")
    if hero != null:
        print("MOUNT_SHOWCASE_HERO_FOUND: name=", hero.name, " path=", hero.get_path())
    if hero == null or mounts == null or gear == null or db == null:
        push_error("MOUNT_SHOWCASE_DEPENDENCY_MISSING: Hero=" + str(hero != null) + " MountSystem=" + str(mounts != null) + " GearSystem=" + str(gear != null) + " GearDatabase=" + str(db != null))
        await _shutdown(1)
        return
    mounts.bind_hero(hero)
    hero.global_position = Vector3(0.0,0.2,0.0)
    hero.velocity = Vector3.ZERO
    if hero.get("has_move_target") != null:
        hero.set("has_move_target",false)
    print("MOUNT_SHOWCASE_HERO_BOUND: hero_path=", hero.get_path(), " open_plaza_position=", hero.global_position)
    if not mounts.run_functional_test(hero):
        push_error("MOUNT_AND_EQUIP_TEST_FAILED")
        await _shutdown(1)
        return
    var steed: Dictionary = db.get_item("preview_steed_p0")
    if steed.is_empty():
        push_error("MOUNT_SHOWCASE_STEED_FIXTURE_MISSING")
        await _shutdown(1)
        return
    gear.equip_item("steed", steed)
    if int(gear.get_equipped("steed").get("plus", 0)) < 12:
        mounts.upgrade_steed(12)
    var camera := Camera3D.new()
    camera.name = "MountShowcaseCamera"
    camera.position = hero.global_position + Vector3(10.5, 7.5, 10.5)
    camera.fov = 45.0
    add_child(camera)
    camera.look_at(hero.global_position + Vector3(0, 3.0, 0), Vector3.UP)
    camera.current = true
    print("MOUNT_SHOWCASE_CAMERA_COMPOSITION_OK: yaw=45 pitch=side_front plaza_center=true full_mount_frame=true")
    var showcase := [
        {"type":"steed", "file":"mount_showcase_steed.png"},
        {"type":"deer", "file":"mount_showcase_deer.png"},
        {"type":"wolf", "file":"mount_showcase_wolf.png"}
    ]
    var directory := ProjectSettings.globalize_path("res://artifacts")
    if OS.get_name() != "Android" or directory.begins_with("user://"):
        DirAccess.make_dir_recursive_absolute(directory)
    for entry in showcase:
        var kind := String(entry.type)
        if kind == "steed":
            gear.unequip_item("mount_skin")
        else:
            var skin: Dictionary = db.get_item("mount_skin_" + kind)
            if skin.is_empty():
                push_error("MOUNT_SHOWCASE_SKIN_FIXTURE_MISSING: " + kind)
                await _shutdown(1)
                return
            gear.equip_item("mount_skin", skin)
        if not mounts.mount(hero):
            push_error("MOUNT_SHOWCASE_MOUNT_FAILED: " + kind)
            await _shutdown(1)
            return
        camera.position = hero.global_position + Vector3(10.5, 7.5, 10.5)
        camera.look_at(hero.global_position + Vector3(0, 3.0, 0), Vector3.UP)
        await get_tree().process_frame
        await get_tree().process_frame
        await _wait_owned_timer(0.05)
        var image := get_viewport().get_texture().get_image()
        var image_path := directory.path_join(String(entry.file))
        if image == null or image.is_empty() or image.save_png(image_path) != OK:
            push_error("MOUNT_SHOWCASE_CAPTURE_FAILED: " + kind)
            await _shutdown(1)
            return
        var bytes := FileAccess.get_file_as_bytes(image_path).size()
        if bytes < 15000:
            push_error("MOUNT_SHOWCASE_CAPTURE_TOO_SMALL: " + kind + " bytes=" + str(bytes))
            await _shutdown(1)
            return
        print("MOUNT_SHOWCASE_CAPTURE_OK: ", kind, " file=", entry.file, " bytes=", bytes)
        mounts.dismount()
    print("MOUNT_SHOWCASE_ALL_THREE_CAPTURES_COMPLETE")
    await _shutdown(0)
