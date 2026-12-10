extends SceneTree

const MonsterActorScript = preload("res://scripts/MonsterActor.gd")
const AssetLoaderScript = preload("res://scripts/AssetLoader.gd")
var MOBILE_HUD_SCRIPT: Script
var GAME_SETTINGS_SCRIPT: Script
var HERO_CONTROLLER_SCRIPT: Script
var MONSTER_ACTOR_SCRIPT: Script
var COMBAT_SYSTEM_SCRIPT: Script
var LOOT_DROP_MANAGER_SCRIPT: Script
var MOBILE_SELF_TEST_SCRIPT: Script

var failures: Array[String] = []

func _initialize() -> void:
    call_deferred("_run_functional_tests")

func _check(condition: bool, label: String) -> void:
    if condition:
        print("SETTINGS_TEST_OK: ", label)
    else:
        failures.append(label)
        push_error("SETTINGS_TEST_FAILED: " + label)

func _timed_load_script(path: String, label: String) -> Script:
    var started_ms: int = Time.get_ticks_msec()
    print("SETTINGS_TIMED_LOAD_BEGIN: ", label, " path=", path, " ticks_ms=", started_ms)
    var loaded := load(path) as Script
    print("SETTINGS_TIMED_LOAD_END: ", label, " elapsed_ms=", Time.get_ticks_msec() - started_ms, " success=", loaded != null)
    return loaded

func _await_process_frame(label: String) -> void:
    var started_ms: int = Time.get_ticks_msec()
    print("SETTINGS_AWAIT_BEGIN: ", label, " signal=process_frame ticks_ms=", started_ms)
    await process_frame
    print("SETTINGS_AWAIT_END: ", label, " elapsed_ms=", Time.get_ticks_msec() - started_ms)

func _await_physics_frame(label: String) -> void:
    var started_ms: int = Time.get_ticks_msec()
    print("SETTINGS_AWAIT_BEGIN: ", label, " signal=physics_frame ticks_ms=", started_ms)
    await physics_frame
    print("SETTINGS_AWAIT_END: ", label, " elapsed_ms=", Time.get_ticks_msec() - started_ms)

func _run_functional_tests() -> void:
    var functional_test_started_ms: int = Time.get_ticks_msec()
    const FUNCTIONAL_TEST_BUDGET_MS: int = 240000
    MOBILE_HUD_SCRIPT = _timed_load_script("res://scripts/MobileHUD.gd", "MobileHUD")
    GAME_SETTINGS_SCRIPT = _timed_load_script("res://scripts/GameSettings.gd", "GameSettings")
    HERO_CONTROLLER_SCRIPT = _timed_load_script("res://scripts/HeroController.gd", "HeroController")
    MONSTER_ACTOR_SCRIPT = MonsterActorScript
    COMBAT_SYSTEM_SCRIPT = _timed_load_script("res://scripts/CombatSystem.gd", "CombatSystem")
    LOOT_DROP_MANAGER_SCRIPT = _timed_load_script("res://autoloads/LootDropManager.gd", "LootDropManager")
    MOBILE_SELF_TEST_SCRIPT = _timed_load_script("res://scripts/MobileSelfTest.gd", "MobileSelfTest")
    print("SETTINGS_FUNCTIONAL_TEST_STARTED: budget_ms=", FUNCTIONAL_TEST_BUDGET_MS, " ticks_ms=", functional_test_started_ms)
    var scripts := [MOBILE_HUD_SCRIPT, GAME_SETTINGS_SCRIPT, HERO_CONTROLLER_SCRIPT, MONSTER_ACTOR_SCRIPT, COMBAT_SYSTEM_SCRIPT, LOOT_DROP_MANAGER_SCRIPT, MOBILE_SELF_TEST_SCRIPT]
    for script in scripts:
        _check(script != null, "required script preload")
    if not failures.is_empty():
        _finish_with_cleanup(1)
        return
    print("PHASE5A_MOBILE_HUD_PARSE_OK")

    var scene_load_started_ms: int = Time.get_ticks_msec()
    print("SETTINGS_SCENE_LOAD_BEGIN: res://scenes/TwinCity.tscn ticks_ms=", scene_load_started_ms)
    var scene_error := change_scene_to_file("res://scenes/TwinCity.tscn")
    print("SETTINGS_SCENE_LOAD_END: elapsed_ms=", Time.get_ticks_msec() - scene_load_started_ms, " error=", scene_error)
    _check(scene_error == OK, "load TwinCity test scene")
    var initial_scene_settle_started_ms: int = Time.get_ticks_msec()
    # The live HeroController readiness loop below owns asynchronous model loading;
    # avoid two redundant software-rendered settle frames before that real readiness check.
    for frame in range(2):
        await _await_process_frame("initial_scene_settle_frame_" + str(frame + 1))
    print("SETTINGS_INITIAL_SCENE_SETTLE_TIMING: elapsed_ms=", Time.get_ticks_msec() - initial_scene_settle_started_ms,
        " budget_ms=", FUNCTIONAL_TEST_BUDGET_MS)

    var settings = root.get_node_or_null("GameSettings")
    var state = root.get_node_or_null("GameState")
    var world_map = root.get_node_or_null("WorldMapManager")
    var loot = root.get_node_or_null("LootDropManager")
    _check(settings != null and state != null and world_map != null and loot != null, "required autoloads available")
    if settings == null or state == null or world_map == null or loot == null:
        _finish_with_cleanup(1)
        return

    var test_monster_spawner: Node = current_scene.get_node_or_null("MonsterSpawner") if current_scene != null else null
    if test_monster_spawner != null:
        test_monster_spawner.set_process(false)
        test_monster_spawner.set_physics_process(false)
        await process_frame
        await process_frame
    var preserved_camp_count: int = test_monster_spawner.get("spawn_points").size() if test_monster_spawner != null else 0
    _check(test_monster_spawner != null and not test_monster_spawner.is_processing()
        and not test_monster_spawner.is_physics_processing() and preserved_camp_count > 0,
        "settings test pauses monster camp activation while preserving authored spawn points")
    print("SETTINGS_MONSTER_SPAWNER_CHECK: present=", test_monster_spawner != null,
        " processing=", test_monster_spawner.is_processing() if test_monster_spawner != null else false,
        " physics_processing=", test_monster_spawner.is_physics_processing() if test_monster_spawner != null else false,
        " preserved_spawn_points=", preserved_camp_count)

    # Wait for the actual scene HeroController; the loot test must not use a fake player.
    var gameplay_hero: Node3D = null
    for frame in range(600):
        var candidate: Node = root.find_child("PlayableHero", true, false)
        if candidate == null:
            candidate = root.find_child("HeroController", true, false)
        if candidate is Node3D and candidate.get_script() == HERO_CONTROLLER_SCRIPT:
            gameplay_hero = candidate as Node3D
            if gameplay_hero.get("camera_pivot") is Node3D:
                break
        await _await_process_frame("process_frame_2")
    _check(gameplay_hero != null and gameplay_hero.get("camera_pivot") is Node3D, "live TwinCity HeroController initialized")
    if gameplay_hero == null:
        _finish_with_cleanup(1)
        return

    # The fast TwinCity test path still loads the real city scene, gameplay hero and MobileHUD.
    var mobile_hud: Node = null
    for frame in range(120):
        mobile_hud = current_scene.find_child("MobileHUD", true, false) if current_scene != null else null
        if mobile_hud != null:
            break
        await _await_process_frame("process_frame_3")
    _check(mobile_hud != null, "live TwinCity MobileHUD initialized for System window test")
    if mobile_hud != null:
        mobile_hud.call("_open_window", "System")
        await _await_process_frame("process_frame_4")
        await _await_process_frame("process_frame_5")
        var window_layer := mobile_hud.get("_window_layer") as Control
        var settings_window_open: bool = String(mobile_hud.get("_active_window")) == "System" and window_layer != null
        var checkboxes: Array[Node] = window_layer.find_children("*", "CheckBox", true, false) if window_layer != null else []
        var sliders: Array[Node] = window_layer.find_children("*", "HSlider", true, false) if window_layer != null else []
        var quality_pickers: Array[Node] = window_layer.find_children("*", "OptionButton", true, false) if window_layer != null else []
        var unstuck_button: Button = null
        if window_layer != null:
            for candidate in window_layer.find_children("*", "Button", true, false):
                var candidate_button := candidate as Button
                if candidate_button.text.contains("فك التعليق"):
                    unstuck_button = candidate_button
                    break
        var unstuck_wired: bool = is_instance_valid(unstuck_button) and unstuck_button.pressed.is_connected(Callable(mobile_hud, "_return_to_twin_city"))
        var checkbox_wired := false
        var checkbox_keys: Array[String] = []
        var required_checkbox_keys := ["music_muted", "sfx_muted", "show_shadows", "show_fps", "auto_loot", "auto_potion", "auto_cast"]
        for checkbox_node in checkboxes:
            var checkbox := checkbox_node as CheckBox
            var setting_key := String(checkbox.get_meta("settings_key", ""))
            if not setting_key.is_empty(): checkbox_keys.append(setting_key)
        var required_keys_present := true
        for required_key in required_checkbox_keys:
            if required_key not in checkbox_keys: required_keys_present = false
        if not checkboxes.is_empty():
            var first_checkbox := checkboxes[0] as CheckBox
            var first_key := String(first_checkbox.get_meta("settings_key", ""))
            if not first_key.is_empty():
                var before_value := bool(settings.get_setting(first_key, false))
                var next_value := not before_value
                first_checkbox.set_pressed_no_signal(next_value)
                first_checkbox.toggled.emit(next_value)
                checkbox_wired = bool(settings.get_setting(first_key, false)) == next_value
                first_checkbox.set_pressed_no_signal(before_value)
                first_checkbox.toggled.emit(before_value)
        checkbox_wired = checkbox_wired and required_keys_present
        _check(settings_window_open and checkboxes.size() >= 6 and sliders.size() >= 3 and quality_pickers.size() >= 1, "System window exposes audio, graphics, gameplay toggles and sliders")
        _check(checkbox_wired, "System window CheckBox is connected to GameSettings")
        var self_test_button := mobile_hud.find_child("MobileSelfTestButton", true, false) as Button
        var self_test_wired := is_instance_valid(self_test_button) and self_test_button.pressed.is_connected(Callable(mobile_hud, "_run_mobile_self_test"))
        _check(self_test_wired, "HUD Self-Test button is visible and wired")
        _check(is_instance_valid(unstuck_button) and unstuck_wired, "System window Unstuck button is present and wired to unified handler")
        print("SETTINGS_SYSTEM_WINDOW_CHECK: open=", settings_window_open, " checkboxes=", checkboxes.size(), " checkbox_keys=", checkbox_keys, " sliders=", sliders.size(), " quality_pickers=", quality_pickers.size(), " checkbox_wired=", checkbox_wired, " self_test_button=", self_test_wired, " unstuck_button=", is_instance_valid(unstuck_button), " unstuck_wired=", unstuck_wired)

    settings.set_process(false)
    var original_settings: Dictionary = settings._values.duplicate(true)
    var original_player_data: Dictionary = state.player_data.duplicate(true)
    var original_inventory_slots: Array = state.inventory_slots.duplicate(true)
    var original_inventory: Dictionary = state.inventory.duplicate(true)
    # Isolate inventory probes so a full player inventory cannot make the test flaky.
    state.inventory_slots.clear()
    state.inventory.clear()
    state.player_data["inventory_slots"] = []
    state.player_data["inventory"] = {}
    # AudioServer: assert both bus dB and mute state after real setting changes.
    settings.set_setting("music_volume", 30.0)
    settings.set_setting("music_muted", true)
    settings.set_setting("sfx_volume", 60.0)
    settings.set_setting("sfx_muted", true)
    var music_bus := AudioServer.get_bus_index("BGM")
    var sfx_bus := AudioServer.get_bus_index("SFX")
    _check(music_bus >= 0 and AudioServer.is_bus_mute(music_bus) and absf(AudioServer.get_bus_volume_db(music_bus) - linear_to_db(0.3)) < 0.2, "BGM AudioServer volume and mute")
    _check(sfx_bus >= 0 and AudioServer.is_bus_mute(sfx_bus) and absf(AudioServer.get_bus_volume_db(sfx_bus) - linear_to_db(0.6)) < 0.2, "SFX AudioServer volume and mute")

    # Add real Godot nodes so the settings system applies to their live properties.
    var test_root := current_scene
    var world_environment := WorldEnvironment.new()
    world_environment.name = "SettingsFunctionalWorldEnvironment"
    world_environment.environment = Environment.new()
    test_root.add_child(world_environment)
    var light := DirectionalLight3D.new()
    light.name = "SettingsFunctionalDirectionalLight"
    test_root.add_child(light)
    settings.set_setting("graphics_quality", 0)
    _check(not world_environment.environment.glow_enabled and not light.shadow_enabled, "low graphics disables glow and shadows")
    settings.set_setting("graphics_quality", 1)
    _check(not world_environment.environment.glow_enabled and light.shadow_enabled, "medium graphics enables shadows only")
    settings.set_setting("graphics_quality", 2)
    _check(world_environment.environment.glow_enabled and light.shadow_enabled, "ultra graphics enables glow and shadows")

    var name_label := Label3D.new()
    name_label.name = "NPCName"
    test_root.add_child(name_label)
    var damage_label := Label3D.new()
    damage_label.name = "FloatingDamageFunctional"
    test_root.add_child(damage_label)
    var hp_bar := MeshInstance3D.new()
    hp_bar.name = "HPBarFunctional"
    hp_bar.mesh = BoxMesh.new()
    test_root.add_child(hp_bar)
    var simulated := Node3D.new()
    simulated.name = "FunctionalSimulatedPlayer"
    simulated.add_to_group("simulated_players")
    var simulated_mesh := MeshInstance3D.new()
    simulated_mesh.mesh = BoxMesh.new()
    simulated.add_child(simulated_mesh)
    test_root.add_child(simulated)
    settings.set_setting("show_names", false)
    settings.set_setting("show_damage_numbers", false)
    settings.set_setting("show_hp_bars", false)
    settings.set_setting("hide_simulated_players", true)
    _check(not name_label.visible, "name labels hidden")
    _check(not damage_label.visible, "damage numbers hidden")
    _check(not hp_bar.visible, "HP bars hidden")
    _check(simulated.process_mode == Node.PROCESS_MODE_DISABLED and not simulated_mesh.visible, "simulated players hidden and processing disabled")

    # Auto-loot uses the actual spawned HeroController and an actual drop at the exact same world position.
    var drop_node := Node3D.new()
    drop_node.name = "SettingsFunctionalGroundDrop"
    test_root.add_child(drop_node)
    drop_node.global_position = gameplay_hero.global_position
    var before_probe := int(state.get_item_count("HPPotion"))
    loot._drops["settings_functional_probe"] = {
        "node": drop_node,
        "data": {"item_id": "HPPotion", "item_type": "Potions", "amount": 1},
        "remaining": 30.0
    }
    settings.set_setting("auto_loot", false)
    loot._process(0.01)
    _check(int(state.get_item_count("HPPotion")) == before_probe and loot._drops.has("settings_functional_probe"), "auto-loot disabled prevents pickup")
    settings.set_setting("auto_loot", true)
    for frame in range(8):
        await _await_physics_frame("physics_frame_2")
    # Run the same manager process path once after the physics-frame settling window.
    loot._process(0.01)
    var probe_collected: bool = bool(int(state.get_item_count("HPPotion")) == before_probe + 1 and not loot._drops.has("settings_functional_probe"))
    _check(probe_collected, "auto-loot enabled collects exact-position ground drop after physics frames")
    if probe_collected:
        state.remove_item("HPPotion", 1)
    # Consume actual inventory items through GameState, verify HP and MP changes, then restore save data.
    var original_hero_hp := int(gameplay_hero.get("current_hp"))
    var original_hero_max_hp := int(gameplay_hero.get("max_hp"))
    var original_hero_mana := int(gameplay_hero.get("current_mana"))
    var original_hero_max_mana := int(gameplay_hero.get("max_mana"))
    state.player_data["max_hp"] = 100
    state.player_data["hp"] = 40
    state.player_data["max_mana"] = 100
    state.player_data["mana"] = 35
    gameplay_hero.set("max_hp", 100)
    gameplay_hero.set("current_hp", 40)
    gameplay_hero.set("max_mana", 100)
    gameplay_hero.set("current_mana", 35)
    var hp_added: bool = bool(state.add_item("HPPotion", 1))
    var hp_before := int(state.get_item_count("HPPotion"))
    settings._try_auto_potion()
    _check(hp_added and int(state.player_data.get("hp", 0)) == 100 and int(gameplay_hero.get("current_hp")) == 100 and int(state.get_item_count("HPPotion")) == hp_before - 1, "auto-potion consumes HP potion and synchronizes GameState plus live HeroController HP")
    var mp_added: bool = bool(state.add_item("MPPotion", 1))
    var mp_before := int(state.get_item_count("MPPotion"))
    settings._try_auto_potion()
    _check(mp_added and int(state.player_data.get("mana", 0)) == 100 and int(gameplay_hero.get("current_mana")) == 100 and int(state.get_item_count("MPPotion")) == mp_before - 1, "auto-potion consumes MP potion and synchronizes GameState plus live HeroController mana")

    # Save, reload into a fresh script instance, and compare persisted values.
    settings.set_setting("camera_sensitivity", 1.7)
    settings.set_setting("music_volume", 42.0)
    _check(settings.save_settings(), "settings config saved")
    var reloaded = GAME_SETTINGS_SCRIPT.new()
    reloaded._load_settings()
    _check(absf(float(reloaded.get_setting("camera_sensitivity")) - 1.7) < 0.001 and absf(float(reloaded.get_setting("music_volume")) - 42.0) < 0.001, "settings config reload preserves values")
    var reloaded_object: Object = reloaded
    if is_instance_valid(reloaded_object) and reloaded_object is Object and not (reloaded_object is RefCounted):
        (reloaded_object as Node).queue_free()

    # Restore the user's save/settings and clean up temporary test nodes before the scene reload.
    state.player_data = original_player_data
    gameplay_hero.set("current_hp", original_hero_hp)
    gameplay_hero.set("max_hp", original_hero_max_hp)
    gameplay_hero.set("current_mana", original_hero_mana)
    gameplay_hero.set("max_mana", original_hero_max_mana)
    state.inventory_slots = original_inventory_slots
    state.inventory = original_inventory
    state.save_game()
    for key in original_settings:
        settings._values[key] = original_settings[key]
    settings.save_settings()
    settings.apply_audio_settings()
    settings.apply_world_settings()
    loot._drops.erase("settings_functional_probe")
    await _await_process_frame("process_frame_6")
    for node in [drop_node, world_environment, light, name_label, damage_label, hp_bar, simulated]:
        if is_instance_valid(node) and not node.is_queued_for_deletion():
            node.queue_free()
    await _await_process_frame("process_frame_7")
    drop_node = null
    world_environment = null
    light = null
    name_label = null
    damage_label = null
    hp_bar = null
    simulated = null
    test_root = null

    # Validate the fully initialized camera on the already-loaded Twin City hero BEFORE scene transition.
    # This avoids waiting for the assassin model and animation import a second time after unstuck.
    settings.set_setting("camera_sensitivity", 2.0)
    var original_hero_id: int = gameplay_hero.get_instance_id()
    var camera_hero: Node = null
    var camera_pivot: Node3D = null
    var hero_camera: Camera3D = null
    var active_camera: Camera3D = null
    var player_group := get_nodes_in_group("player")
    for candidate in player_group:
        if candidate != null and candidate.get_script() == HERO_CONTROLLER_SCRIPT and candidate.get_instance_id() == original_hero_id:
            camera_hero = candidate
            break
    if is_instance_valid(camera_hero):
        camera_pivot = camera_hero.get("camera_pivot") as Node3D
        hero_camera = camera_hero.get("camera") as Camera3D
        var hero_viewport := camera_hero.get_viewport()
        active_camera = hero_viewport.get_camera_3d() if hero_viewport != null else null
    var camera_ready: bool = bool(
        is_instance_valid(camera_hero)
        and is_instance_valid(camera_pivot)
        and is_instance_valid(hero_camera)
        and is_instance_valid(active_camera)
        and active_camera == hero_camera
        and hero_camera.current
    )
    print("SETTINGS_CAMERA_PRE_TRANSITION_CHECK: elapsed_ms=", Time.get_ticks_msec() - functional_test_started_ms,
        " remaining_ms=", maxi(0, FUNCTIONAL_TEST_BUDGET_MS - (Time.get_ticks_msec() - functional_test_started_ms)),
        " player_group_count=", player_group.size(),
        " hero_found=", is_instance_valid(camera_hero),
        " hero_name=", String(camera_hero.name) if is_instance_valid(camera_hero) else "none",
        " pivot_ready=", is_instance_valid(camera_pivot),
        " hero_camera_ready=", is_instance_valid(hero_camera),
        " viewport_camera_ready=", is_instance_valid(active_camera),
        " viewport_camera_matches_hero=", is_instance_valid(active_camera) and is_instance_valid(hero_camera) and active_camera == hero_camera,
        " hero_camera_current=", is_instance_valid(hero_camera) and hero_camera.current)
    _check(camera_ready, "pre-transition active Viewport Camera3D belongs to initialized TwinCity HeroController")
    if camera_ready and camera_hero.has_method("_rotate_camera"):
        var original_yaw := camera_pivot.rotation_degrees.y
        camera_hero.call("_rotate_camera", Vector2(10.0, 0.0))
        var yaw_delta: float = camera_pivot.rotation_degrees.y - original_yaw
        _check(absf(yaw_delta + 3.2) < 0.05, "pre-transition HeroController camera rotation uses configured sensitivity (-3.2 degrees)")
        camera_pivot.rotation_degrees.y = original_yaw
        print("SETTINGS_CAMERA_PRE_TRANSITION_PASS: yaw_delta=", yaw_delta, " expected=-3.2")
    else:
        _check(false, "pre-transition HeroController camera sensitivity method and active camera are available")
        print("SETTINGS_CAMERA_PRE_TRANSITION_FAIL: rotation_test_skipped=true")

    # Exercise the documented level-40 Path of Shadow promotion. The new scene's
    # HeroController must preserve this selected class instead of hard-resetting to Archer.
    var class_system: Node = root.get_node_or_null("/root/ClassSystem")
    var original_active_class := String(class_system.get("active_class")) if class_system != null else "archer"
    var original_class_level := int(class_system.get("player_level")) if class_system != null else 1
    var assassin_class_fixture_ready := false
    if class_system != null:
        assassin_class_fixture_ready = bool(class_system.call("select_class", "oriental_assassin", 40))
    state.player_data["class"] = "oriental_assassin"
    state.player_data["level"] = 40
    _check(assassin_class_fixture_ready, "functional transition fixture selects Oriental Assassin through Path of Shadow at level 40")
    print("SETTINGS_ASSASSIN_CLASS_FIXTURE: selected=", assassin_class_fixture_ready, " class=oriental_assassin level=40")

    # Complete the real unstuck transition, then verify the replacement HeroController exists.
    var transition_started_ms: int = Time.get_ticks_msec()
    print("SETTINGS_UNSTUCK_AWAIT_BEGIN: ticks_ms=", transition_started_ms)
    var unstuck_ok: bool = await settings.unstuck_to_twin_city()
    print("SETTINGS_UNSTUCK_AWAIT_END: elapsed_ms=", Time.get_ticks_msec() - transition_started_ms,
        " total_test_elapsed_ms=", Time.get_ticks_msec() - functional_test_started_ms,
        " success=", unstuck_ok)
    var final_scene := current_scene
    var transition_scene_ok: bool = bool(
        unstuck_ok
        and String(world_map.current_city) == "TwinCity"
        and not bool(world_map.transition_in_progress)
        and final_scene != null
        and String(final_scene.scene_file_path) == "res://scenes/TwinCity.tscn"
    )
    _check(transition_scene_ok, "unstuck completes actual transition to res://scenes/TwinCity.tscn")
    print("SETTINGS_UNSTUCK_TRANSITION_CHECK: elapsed_ms=", Time.get_ticks_msec() - transition_started_ms,
        " remaining_ms=", maxi(0, FUNCTIONAL_TEST_BUDGET_MS - (Time.get_ticks_msec() - functional_test_started_ms)),
        " scene=", String(final_scene.scene_file_path) if final_scene != null else "null",
        " city=", String(world_map.current_city),
        " transition_in_progress=", bool(world_map.transition_in_progress),
        " success=", transition_scene_ok)

    var replacement_hero: Node = null
    var replacement_wait_started_ms: int = Time.get_ticks_msec()
    var replacement_wait_limit_ms: int = 10000
    while transition_scene_ok and Time.get_ticks_msec() - replacement_wait_started_ms < replacement_wait_limit_ms:
        var replacement_players := get_nodes_in_group("player")
        for candidate in replacement_players:
            if candidate != null and candidate.get_script() == HERO_CONTROLLER_SCRIPT and candidate.name == "PlayableHero":
                replacement_hero = candidate
                break
        if is_instance_valid(replacement_hero):
            break
        await _await_process_frame("process_frame_8")
    var replacement_ready: bool = bool(
        transition_scene_ok
        and is_instance_valid(replacement_hero)
        and replacement_hero.name == "PlayableHero"
        and replacement_hero.is_in_group("player")
        and String(replacement_hero.get("active_class")) == "oriental_assassin"
    )
    _check(replacement_ready, "post-transition active PlayableHero (same or recreated node) is Oriental Assassin in player group")

    # Unstuck may retain the existing PlayableHero (scene_reload=false); class signal
    # requests an asynchronous model swap on that same node.
    const REPLACEMENT_ANIMATION_WAIT_LIMIT_MS: int = 60000
    var replacement_animation_wait_started_ms: int = Time.get_ticks_msec()
    var replacement_model: Node3D = null
    var replacement_assassin_model_ready := false
    var replacement_animation_player: AnimationPlayer = null
    var replacement_native_animation_ready := false
    while replacement_ready and Time.get_ticks_msec() - replacement_animation_wait_started_ms < REPLACEMENT_ANIMATION_WAIT_LIMIT_MS:
        replacement_model = replacement_hero.get("hero_model") as Node3D
        replacement_assassin_model_ready = bool(
            is_instance_valid(replacement_model)
            and String(replacement_model.name) == "OrientalAssassin"
            and bool(replacement_model.get_meta("hero_assassin_rig", false))
        )
        replacement_animation_player = replacement_hero.get("animation_player") as AnimationPlayer
        if replacement_assassin_model_ready and is_instance_valid(replacement_animation_player):
            var native_clips := replacement_animation_player.get_animation_list()
            var native_walk_ready := false
            var native_run_ready := false
            for clip_value in native_clips:
                var normalized_clip := String(clip_value).to_lower().replace("_", "").replace("-", "").replace(" ", "")
                native_walk_ready = native_walk_ready or normalized_clip.contains("walk") or normalized_clip.contains("locomotion")
                native_run_ready = native_run_ready or normalized_clip.contains("run") or normalized_clip.contains("sprint")
            replacement_native_animation_ready = bool(
                not native_clips.is_empty()
                and native_walk_ready
                and native_run_ready
                and not replacement_animation_player.has_animation_library("conquer")
            )
            if replacement_native_animation_ready:
                break
        await _await_process_frame("replacement_assassin_animation_ready")
    _check(replacement_assassin_model_ready, "active gameplay hero uses hero_assassin.glb Oriental Assassin rig")
    _check(replacement_native_animation_ready, "active assassin hero uses embedded native Walk/Run clips without the legacy Ranger retarget library")
    print("SETTINGS_REPLACEMENT_HERO_CHECK: elapsed_ms=", Time.get_ticks_msec() - replacement_wait_started_ms,
        " wait_limit_ms=", replacement_wait_limit_ms,
        " animation_wait_ms=", Time.get_ticks_msec() - replacement_animation_wait_started_ms,
        " animation_wait_limit_ms=", REPLACEMENT_ANIMATION_WAIT_LIMIT_MS,
        " remaining_ms=", maxi(0, FUNCTIONAL_TEST_BUDGET_MS - (Time.get_ticks_msec() - functional_test_started_ms)),
        " player_group_count=", get_nodes_in_group("player").size(),
        " hero_found=", is_instance_valid(replacement_hero),
        " hero_name=", String(replacement_hero.name) if is_instance_valid(replacement_hero) else "none",
        " assassin_model_ready=", replacement_assassin_model_ready,
        " animation_player_ready=", is_instance_valid(replacement_animation_player),
        " native_animation_ready=", replacement_native_animation_ready,
        " success=", replacement_ready and replacement_assassin_model_ready and replacement_native_animation_ready)
    # Restore both progression sources and re-apply the original model before Stage 2B.
    state.player_data = original_player_data.duplicate(true)
    if class_system != null:
        class_system.set("active_class", original_active_class)
        class_system.set("player_level", original_class_level)
        class_system.class_changed.emit(original_active_class)
    if is_instance_valid(replacement_hero) and replacement_hero.has_method("sync_active_class_from_progression"):
        replacement_hero.call("sync_active_class_from_progression")
    state.save_game()
    if is_instance_valid(replacement_hero):
        for restore_frame in range(600):
            var restored_model := replacement_hero.get("hero_model") as Node3D
            var restored_class_model_ready := bool(
                String(replacement_hero.get("active_class")) == original_active_class
                and is_instance_valid(restored_model)
                and (
                    (original_active_class == "oriental_assassin" and bool(restored_model.get_meta("hero_assassin_rig", false)))
                    or String(restored_model.get_meta("hero_class_model", "")) == original_active_class
                )
            )
            if restored_class_model_ready:
                break
            await process_frame
    settings.set_setting("camera_sensitivity", float(original_settings.get("camera_sensitivity", 1.0)))
    camera_hero = null
    camera_pivot = null
    hero_camera = null
    active_camera = null
    replacement_hero = null
    gameplay_hero = null
    final_scene = null
    player_group.clear()
    settings = null
    state = null
    world_map = null
    loot = null
    reloaded = null
    reloaded_object = null
    original_player_data = {}
    original_inventory_slots = []
    original_inventory = {}

    if mobile_hud != null:
        var self_test_runner = MOBILE_SELF_TEST_SCRIPT.new()
        var self_test_result: Dictionary = await self_test_runner.run(mobile_hud)
        var self_test_report := String(self_test_result.get("report", ""))
        var self_test_ready := self_test_report.begins_with("NCO_REPORT_V1:")
        _check(self_test_ready, "on-device self-test creates compressed report")
        if self_test_ready:
            print("NCO_CI_REPORT_V1:" + self_test_report.trim_prefix("NCO_REPORT_V1:"))
        print("MOBILE_SELF_TEST_CI_SIMULATION: linked=", self_test_result.get("systems_linked", 0), " passed=", self_test_result.get("passed", 0), " failed=", self_test_result.get("failed", 0))

    var functional_test_elapsed_ms: int = Time.get_ticks_msec() - functional_test_started_ms
    print("SETTINGS_FUNCTIONAL_TEST_TIMING: elapsed_ms=", functional_test_elapsed_ms, " budget_ms=", FUNCTIONAL_TEST_BUDGET_MS)
    _check(functional_test_elapsed_ms < FUNCTIONAL_TEST_BUDGET_MS, "functional settings, live potion and full unstuck transition complete within 240 seconds of xvfb software rendering")
    if failures.is_empty():
        print("SETTINGS_FUNCTIONAL_TEST_PASS=true")
        _finish_with_cleanup(0)
    else:
        print("SETTINGS_FUNCTIONAL_TEST_PASS=false failures=", failures.size(), " details=", failures)
        _finish_with_cleanup(1)

func _finish_with_cleanup(exit_code: int) -> void:
    var cleanup_started_ms: int = Time.get_ticks_msec()
    print("SETTINGS_ROOT_CLEANUP_BEGIN: ticks_ms=", cleanup_started_ms)
    await _free_root_children()
    print("SETTINGS_ROOT_CLEANUP_END: elapsed_ms=", Time.get_ticks_msec() - cleanup_started_ms)
    AssetLoaderScript.clear_cached_prototypes()
    for frame in range(2):
        await _await_process_frame("process_frame_9")
    print("PHASE5A_SETTINGS_TEST_RESOURCE_RELEASE_SETTLED: cached_prototypes=cleared post_scene_frames=2")
    failures.clear()
    quit(exit_code)

func _free_root_children() -> void:
    current_scene = null
    _clear_autoload_runtime_references()
    _stop_all_root_processing()
    var root_node := root
    var queued_scene_roots := 0
    for i in range(root_node.get_child_count() - 1, -1, -1):
        var child := root_node.get_child(i)
        if ProjectSettings.has_setting("autoload/" + child.name):
            continue
        if not child.is_queued_for_deletion():
            child.queue_free()
            queued_scene_roots += 1
    for frame in range(6):
        await _await_process_frame("process_frame_10")
    print("PHASE5A_SETTINGS_TEST_ROOT_CLEANUP_OK: queued_scene_roots=", queued_scene_roots, " autoloads_preserved=true process_frames=6")

func _clear_autoload_runtime_references() -> void:
    for hero in root.find_children("*", "Node", true, false):
        if not is_instance_valid(hero):
            continue
        if hero.has_method("clear_weapon_resources"):
            hero.call("clear_weapon_resources")
    var evm: Node = root.get_node_or_null("EquipmentVisualManager")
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
        var manager: Node = root.get_node_or_null(String(autoload_name))
        if manager == null:
            continue
        manager.set_process(false)
        manager.set_physics_process(false)
        if autoload_name == "AudioManager" and manager.has_method("shutdown_audio"):
            manager.call("shutdown_audio")
        elif manager.has_method("clear_cache"):
            manager.call("clear_cache")

func _stop_all_root_processing() -> void:
    var nodes: Array[Node] = []
    for root_child in root.get_children():
        nodes.append(root_child)
        nodes.append_array(root_child.find_children("*", "Node", true, false))
    for node in nodes:
        if not is_instance_valid(node):
            continue
        node.set_process(false)
        node.set_physics_process(false)
        if node is Timer:
            (node as Timer).stop()
        elif node is AudioStreamPlayer:
            (node as AudioStreamPlayer).stop()
