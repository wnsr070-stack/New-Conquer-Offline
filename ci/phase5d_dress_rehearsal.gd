extends SceneTree

const HERO_GROUP := "player"
const WING_ID := "wing_sky_feather_p12"
const STEED_ID := "preview_steed_p0"
const GOLD_RETRY_LIMIT := 16

class Phase5DSentinel extends Node:
    var sentinel_label: String = ""
    var scene_ref: Node

    func _is_world_ready() -> bool:
        return not is_instance_valid(scene_ref) or bool(scene_ref.get("is_world_ready"))

    func _process(_delta: float) -> void:
        if _is_world_ready():
            set_process(false)
            return
        print("PHASE5D_SENTINEL_" + sentinel_label + "_PROCESS: ticks_ms=", Time.get_ticks_msec(), " process_frames=", Engine.get_process_frames(), " physics_frames=", Engine.get_physics_frames())

    func _physics_process(_delta: float) -> void:
        if _is_world_ready():
            set_physics_process(false)
            return
        print("PHASE5D_SENTINEL_" + sentinel_label + "_PHYSICS: ticks_ms=", Time.get_ticks_msec(), " process_frames=", Engine.get_process_frames(), " physics_frames=", Engine.get_physics_frames())

var _scene: Node
var _hero: Node3D
var _gear: Node
var _db: Node
var _mounts: Node
var _loot: Node
var _combat: Node
var _state: Node
var _settings: Node
var _hud: Node
var _original_equipment: Dictionary = {}
var _hero_model: Node3D
var _simulated_actors: Dictionary = {}
var _sim003: Node3D
var _sim004: Node3D
var _sim004_deer: Node3D

func _initialize() -> void:
    call_deferred("_run")

func _connect_phase5d_frame_traces() -> void:
    var process_callback := Callable(self, "_on_phase5d_process_frame_trace")
    var render_callback := Callable(self, "_on_phase5d_render_pre_draw_trace")
    if not process_frame.is_connected(process_callback):
        process_frame.connect(process_callback)
    if not RenderingServer.frame_pre_draw.is_connected(render_callback):
        RenderingServer.frame_pre_draw.connect(render_callback)

func _emit_phase5d_frame_trace(marker: String) -> void:
    if not is_instance_valid(_scene):
        return
    if bool(_scene.get("is_world_ready")):
        var process_callback := Callable(self, "_on_phase5d_process_frame_trace")
        var render_callback := Callable(self, "_on_phase5d_render_pre_draw_trace")
        if process_frame.is_connected(process_callback):
            process_frame.disconnect(process_callback)
        if RenderingServer.frame_pre_draw.is_connected(render_callback):
            RenderingServer.frame_pre_draw.disconnect(render_callback)
        return
    print(marker, ": ticks_ms=", Time.get_ticks_msec(), " process_frames=", Engine.get_process_frames(), " physics_frames=", Engine.get_physics_frames())

func _on_phase5d_process_frame_trace() -> void:
    _emit_phase5d_frame_trace("PHASE5D_SIGNAL_PROCESS_FRAME_FIRED")

func _on_phase5d_render_pre_draw_trace() -> void:
    _emit_phase5d_frame_trace("PHASE5D_RENDER_PRE_DRAW_FIRED")

func _on_phase5d_node_added(node: Node) -> void:
    if not node is Node3D:
        return
    var node_3d := node as Node3D
    if node_3d.name == "OrientalAssassin":
        _hero_model = node_3d
        node_3d.visible = false
        _emit_phase5d_isolation_trace("PHASE5D_ISOLATION_HERO_HIDDEN_BEFORE_DRAW")
        return
    if bool(node_3d.get_meta("simulated_player", false)):
        node_3d.visible = false
        _simulated_actors[node_3d.name] = node_3d
        if node_3d.name.ends_with("sim_003"):
            _sim003 = node_3d
        elif node_3d.name.ends_with("sim_004"):
            _sim004 = node_3d
        _emit_phase5d_isolation_trace("PHASE5D_ISOLATION_SIM_ACTOR_HIDDEN: " + node_3d.name)
        return
    if node_3d.name == "SimulatedMount_deer" and node_3d.get_parent() != null and node_3d.get_parent().name == "SimulatedPlayer_sim_004":
        _sim004_deer = node_3d
        node_3d.visible = false
        _emit_phase5d_isolation_trace("PHASE5D_ISOLATION_DEER_HIDDEN_BEFORE_DRAW")

func _emit_phase5d_isolation_trace(marker: String) -> void:
    print(marker, ": ticks_ms=", Time.get_ticks_msec(), " process_frames=", Engine.get_process_frames(), " physics_frames=", Engine.get_physics_frames())

func _run_render_isolation() -> bool:
    _emit_phase5d_isolation_trace("PHASE5D_ISOLATION_STEP_1_CITY_ONLY_BEGIN")
    # The first process_frame signal starts a frame; the following signal proves
    # that the city-only frame has passed through rendering and the main loop.
    await process_frame
    await process_frame
    _emit_phase5d_isolation_trace("PHASE5D_ISOLATION_STEP_1_CITY_ONLY_END")

    var waited_frames := 0
    while (not is_instance_valid(_hero_model) or not is_instance_valid(_sim003) or not is_instance_valid(_sim004) or not is_instance_valid(_sim004_deer)) and waited_frames < 180:
        await process_frame
        waited_frames += 1
    if not is_instance_valid(_hero_model) or not is_instance_valid(_sim003) or not is_instance_valid(_sim004) or not is_instance_valid(_sim004_deer):
        _emit_phase5d_isolation_trace("PHASE5D_ISOLATION_ACTOR_DISCOVERY_TIMEOUT: waited_frames=" + str(waited_frames) + " hero=" + str(is_instance_valid(_hero_model)) + " sim003=" + str(is_instance_valid(_sim003)) + " sim004=" + str(is_instance_valid(_sim004)) + " deer=" + str(is_instance_valid(_sim004_deer)))
        return false
    _emit_phase5d_isolation_trace("PHASE5D_ISOLATION_ACTORS_READY: waited_frames=" + str(waited_frames))

    _hero_model.visible = true
    _emit_phase5d_isolation_trace("PHASE5D_ISOLATION_STEP_2_HERO_ONLY_BEGIN")
    await process_frame
    _emit_phase5d_isolation_trace("PHASE5D_ISOLATION_STEP_2_HERO_ONLY_END")

    _sim003.visible = true
    _emit_phase5d_isolation_trace("PHASE5D_ISOLATION_STEP_3_SIM003_BEGIN")
    await process_frame
    _emit_phase5d_isolation_trace("PHASE5D_ISOLATION_STEP_3_SIM003_END")

    _sim004.visible = true
    _sim004_deer.visible = false
    _emit_phase5d_isolation_trace("PHASE5D_ISOLATION_STEP_4_SIM004_NO_MOUNT_BEGIN")
    await process_frame
    _emit_phase5d_isolation_trace("PHASE5D_ISOLATION_STEP_4_SIM004_NO_MOUNT_END")

    _sim004_deer.visible = true
    _emit_phase5d_isolation_trace("PHASE5D_ISOLATION_STEP_5_DEER_MOUNT_BEGIN")
    await process_frame
    _emit_phase5d_isolation_trace("PHASE5D_ISOLATION_STEP_5_DEER_MOUNT_END")

    for actor_name in _simulated_actors.keys():
        var actor_value: Variant = _simulated_actors.get(actor_name)
        if is_instance_valid(actor_value) and actor_value is Node3D:
            (actor_value as Node3D).visible = true
    _emit_phase5d_isolation_trace("PHASE5D_ISOLATION_NORMAL_SCENE_RESTORED_BEGIN")
    await process_frame
    _emit_phase5d_isolation_trace("PHASE5D_ISOLATION_NORMAL_SCENE_RESTORED_END")
    return true

func _run() -> void:
    var packed := load("res://scenes/TwinCity.tscn") as PackedScene
    if packed == null:
        _fail("TwinCity.tscn failed to load")
        return
    OS.set_environment("CI_CAPTURE", "0")
    OS.set_environment("PHASE4A_CAPTURE", "0")
    OS.set_environment("MOUNT_SHOWCASE", "0")
    _scene = packed.instantiate()
    _connect_phase5d_frame_traces()
    _scene.set("phase5d_keep_alive", true)
    _scene.set_meta("phase5d_keep_alive", true)
    print("PHASE5D_TWIN_CITY_AUTOCAPTURE_DISABLED: keep_alive=true ci_capture=0 phase4a_capture=0 mount_showcase=0")

    # Bracket the scene's frame callbacks with always-processing sentinels.
    var first_sentinel := Phase5DSentinel.new()
    first_sentinel.name = "Phase5DSentinelFirst"
    first_sentinel.sentinel_label = "FIRST"
    first_sentinel.scene_ref = _scene
    first_sentinel.process_mode = Node.PROCESS_MODE_ALWAYS
    first_sentinel.process_priority = -2147483647
    first_sentinel.set_process(true)
    first_sentinel.set_physics_process(true)
    root.add_child(first_sentinel)

    var node_added_callback := Callable(self, "_on_phase5d_node_added")
    if not node_added.is_connected(node_added_callback):
        node_added.connect(node_added_callback)

    root.add_child(_scene)

    var last_sentinel := Phase5DSentinel.new()
    last_sentinel.name = "Phase5DSentinelLast"
    last_sentinel.sentinel_label = "LAST"
    last_sentinel.scene_ref = _scene
    last_sentinel.process_mode = Node.PROCESS_MODE_ALWAYS
    last_sentinel.process_priority = 2147483647
    last_sentinel.set_process(true)
    last_sentinel.set_physics_process(true)
    root.add_child(last_sentinel)

    current_scene = _scene

    print("PHASE5D_TREE_PROCESS_DIAGNOSTICS_BEGIN: tree_paused=", paused, " root_process_mode=", root.process_mode, " scene_process_mode=", _scene.process_mode, " root_paused=", paused, " scene_paused=", paused)
    var diagnostic_nodes: Array[Node] = [root]
    diagnostic_nodes.append_array(root.find_children("*", "Node", true, false))
    for diagnostic_node in diagnostic_nodes:
        if not diagnostic_node.is_processing() and not diagnostic_node.is_physics_processing():
            continue
        var diagnostic_script: Script = diagnostic_node.get_script() as Script
        var diagnostic_script_path := diagnostic_script.resource_path if diagnostic_script != null else "<none>"
        print("PHASE5D_TREE_PROCESS_NODE: path=", diagnostic_node.get_path(), " type=", diagnostic_node.get_class(), " script=", diagnostic_script_path, " processing=", diagnostic_node.is_processing(), " physics_processing=", diagnostic_node.is_physics_processing(), " process_mode=", diagnostic_node.process_mode)
    print("PHASE5D_TREE_PROCESS_DIAGNOSTICS_END: node_count=", diagnostic_nodes.size())

    if not await _run_render_isolation():
        _fail("Phase 5D progressive render isolation could not discover OrientalAssassin, sim_003, sim_004, and its Deer mount")
        return

    var readiness_gate_passed := false
    for frame in range(240):
        var wait_started_ms: int = Time.get_ticks_msec()
        print("PHASE5D_WAIT_TRACE_BEGIN: frame=", frame, " ticks_ms=", wait_started_ms, " current_scene_nonnull=", current_scene != null, " node_ready=", _scene.is_node_ready() if is_instance_valid(_scene) else false, " world_ready=", _scene.get("is_world_ready") if is_instance_valid(_scene) else false, " process_frames=", Engine.get_process_frames())
        await process_frame
        print("PHASE5D_WAIT_TRACE_END: frame=", frame, " ticks_ms=", Time.get_ticks_msec(), " elapsed_ms=", Time.get_ticks_msec() - wait_started_ms, " current_scene_nonnull=", current_scene != null, " node_ready=", _scene.is_node_ready() if is_instance_valid(_scene) else false, " world_ready=", _scene.get("is_world_ready") if is_instance_valid(_scene) else false, " process_frames=", Engine.get_process_frames())
        if not is_instance_valid(_scene):
            _fail("TwinCity scene freed unexpectedly")
            return
        _hero = get_first_node_in_group(HERO_GROUP) as Node3D
        if frame % 10 == 0:
            print("PHASE5D_WAIT_FRAME=", frame, " hero=", is_instance_valid(_hero), " ready=", _scene.is_node_ready(), " world_ready=", _scene.get("is_world_ready"))
        if is_instance_valid(_hero) and bool(_scene.get("is_world_ready")):
            print("PHASE5D_TWIN_CITY_READY_GATE_OK: frame=", frame)
            readiness_gate_passed = true
            break
    if not readiness_gate_passed:
        _fail("TwinCity readiness gate timed out after 240 frames")
        return
    if not is_instance_valid(_hero):
        _fail("actual player-group TwinCityPlayableHero did not spawn")
        return
    _gear = root.get_node_or_null("GearSystem")
    _db = root.get_node_or_null("GearDatabase")
    _mounts = root.get_node_or_null("MountSystem")
    _loot = root.get_node_or_null("LootDropManager")
    _combat = root.get_node_or_null("CombatSystem")
    _state = root.get_node_or_null("GameState")
    _settings = root.get_node_or_null("GameSettings")
    if _gear == null or _db == null or _mounts == null or _loot == null or _combat == null or _state == null or _settings == null:
        _fail("required autoload unavailable")
        return
    if _scene.find_child("MobileHUD", true, false) == null and _scene.has_method("_install_mobile_hud"):
        _scene.call("_install_mobile_hud")
        await process_frame
    _hud = _scene.find_child("MobileHUD", true, false)
    _original_equipment = _gear.equipped.duplicate(true)
    if _get_live_spawner() == null:
        return
    var original_equipment: Dictionary = _original_equipment.duplicate(true)
    var wing: Dictionary = _db.get_item(WING_ID)
    if wing.is_empty() or not _gear.equip_item("wing", wing):
        _fail("could not equip actual catalog wing " + WING_ID, original_equipment)
        return
    var before_stats: Dictionary = _gear.get_combat_bonuses()
    var equipped_wing: Dictionary = _gear.get_equipped("wing")
    var wing_stats_ok := String(equipped_wing.get("id", "")) == WING_ID and int(equipped_wing.get("plus", -1)) == 12 and int(before_stats.get("attack", 0)) >= int(wing.get("attack_bonus", 0)) and int(before_stats.get("defense", 0)) >= int(wing.get("defense_bonus", 0)) and int(before_stats.get("max_hp", 0)) >= int(wing.get("max_hp_bonus", 0))
    if not wing_stats_ok:
        _fail("wing +12 equipment/stat application assertion failed", original_equipment)
        return
    print("PHASE5D_WING_EQUIP_STATS_OK: id=" + WING_ID + " plus=12 attack=" + str(wing.get("attack_bonus", 0)) + " defense=" + str(wing.get("defense_bonus", 0)) + " max_hp=" + str(wing.get("max_hp_bonus", 0)) + " visual_attachment_not_required=true")
    var steed: Dictionary = _db.get_item(STEED_ID)
    if steed.is_empty() or not _gear.equip_item("steed", steed):
        _fail("could not equip actual preview steed fixture", original_equipment)
        return
    if not _mounts.upgrade_steed(12):
        _fail("MountSystem.upgrade_steed(12) failed", original_equipment)
        return
    var upgraded_steed: Dictionary = _gear.get_equipped("steed")
    if int(upgraded_steed.get("plus", -1)) != 12:
        _fail("steed +12 was not persisted in GearSystem", original_equipment)
        return
    if not _mounts.mount(_hero):
        _fail("MountSystem.mount() failed to attach actual mount model", original_equipment)
        return
    if not bool(_mounts.mounted) or _mounts.mount_visual == null:
        _fail("mounted state or real mount visual missing", original_equipment)
        return
    print("PHASE5D_MOUNT_PLUS12_OK: fixture=" + STEED_ID + " upgrade=12 mounted=true visual=true")

    # Reposition only the rehearsal hero; authored world camp coordinates remain unchanged.
    var positioning_spawner := _scene.get_node_or_null("MonsterSpawner") as MonsterSpawner
    if positioning_spawner == null and is_instance_valid(_scene):
        positioning_spawner = _scene.find_child("MonsterSpawner", true, false) as MonsterSpawner
    if positioning_spawner == null or not is_instance_valid(positioning_spawner):
        _fail("MonsterSpawner missing or freed before rehearsal positioning", original_equipment)
        return

    var nearest_point: Node3D = null
    var nearest_distance := INF
    # Prefer an ordinary monster camp; do not move the hero to a quest-boss marker.
    for point in positioning_spawner.spawn_points:
        if not is_instance_valid(point):
            continue
        if String(point.get_meta("spawn_kind", "")) != "monster_camp":
            continue
        var camp_distance := _hero.global_position.distance_to(point.global_position)
        if camp_distance < nearest_distance:
            nearest_distance = camp_distance
            nearest_point = point

    # If no ordinary camp exists, use the nearest valid Node3D spawn point.
    if nearest_point == null:
        for point in positioning_spawner.spawn_points:
            if not is_instance_valid(point):
                continue
            var fallback_distance := _hero.global_position.distance_to(point.global_position)
            if fallback_distance < nearest_distance:
                nearest_distance = fallback_distance
                nearest_point = point

    if nearest_point == null or not is_instance_valid(nearest_point):
        _fail("no valid Node3D monster spawn point found for rehearsal positioning", original_equipment)
        return

    var offset_direction := _hero.global_position - nearest_point.global_position
    offset_direction.y = 0.0
    if offset_direction.length_squared() < 0.0001:
        offset_direction = Vector3.RIGHT
    else:
        offset_direction = offset_direction.normalized()
    var hero_y := _hero.global_position.y
    _hero.global_position = nearest_point.global_position + offset_direction * 15.0
    _hero.global_position.y = hero_y
    positioning_spawner.set_hero(_hero)
    print("PHASE5D_HERO_POSITIONED_FOR_MONSTER_CULLING_OK: spawn_point=" + nearest_point.name + " horizontal_offset_m=15.0 spawn_kind=" + String(nearest_point.get_meta("spawn_kind", "unknown")))

    var active_points := 0
    var active_monsters: Array[Node3D] = []
    for frame in range(15):
        await process_frame
        var live_spawner := _get_live_spawner()
        if live_spawner == null:
            return
        active_points = 0
        active_monsters = _collect_active_monsters(live_spawner)
        for point in live_spawner.spawn_points:
            if not is_instance_valid(point):
                continue
            if bool(point.get_meta("distance_active", false)):
                active_points += 1
        if active_points > 0 and not active_monsters.is_empty():
            break
    if active_points <= 0 or active_monsters.is_empty():
        _fail("no real monster spawn point activated within 45m of the hero", original_equipment)
        return
    print("PHASE5D_MONSTER_CULLING_ACTIVE_OK: radius_m=45 active_spawn_points=" + str(active_points) + " active_monsters=" + str(active_monsters.size()))
    var verified_spawner := _get_live_spawner()
    if verified_spawner == null:
        return
    if verified_spawner.ACTIVATION_DISTANCE_M != 45.0:
        _fail("MonsterSpawner activation radius is not 45m", original_equipment)
        return
    var simulated := root.get_node_or_null("SimulatedPlayersSystem")
    if simulated == null or float(simulated.ACTIVATION_RADIUS_M) != 55.0:
        _fail("SimulatedPlayersSystem activation radius is not 55m", original_equipment)
        return
    var simulated_summary: Dictionary = simulated.get_population_summary()
    if float(simulated_summary.get("radius_m", 0.0)) != 55.0:
        _fail("simulated player culling summary does not confirm 55m", original_equipment)
        return
    print("PHASE5D_SIMULATED_PLAYERS_CULLING_OK: radius_m=55 active=", simulated_summary.get("active", 0))

    var gold_before := int(_state.gold)
    var gold_collected := false
    var kill_count := 0
    for attempt in range(GOLD_RETRY_LIMIT):
        var live_spawner := _get_live_spawner()
        if live_spawner == null:
            return
        active_monsters = _collect_active_monsters(live_spawner)
        var target: Node3D = null
        for candidate in active_monsters:
            if is_instance_valid(candidate) and int(candidate.get("current_hp")) > 0:
                target = candidate
                break
        if target == null:
            for wait_frame in range(90):
                await process_frame
                live_spawner = _get_live_spawner()
                if live_spawner == null:
                    return
                active_monsters = _collect_active_monsters(live_spawner)
                for candidate in active_monsters:
                    if is_instance_valid(candidate) and int(candidate.get("current_hp")) > 0:
                        target = candidate
                        break
                if target != null:
                    break
        if target == null:
            _fail("no living MonsterActor available for deterministic gold retry " + str(attempt + 1), original_equipment)
            return
        _hero.global_position = target.global_position + Vector3(0.0, 0.0, 1.0)
        var hp_before := int(target.get("current_hp"))
        var attack_result: Dictionary = _combat.perform_attack(_hero, target, false)
        if not bool(attack_result.get("ok", false)) or int(target.get("current_hp")) >= hp_before:
            _fail("real CombatSystem.perform_attack did not reduce monster HP", original_equipment)
            return
        if int(target.get("current_hp")) > 0:
            var safety_hits := 0
            while int(target.get("current_hp")) > 0 and safety_hits < 40:
                var hit: Dictionary = _combat.perform_attack(_hero, target, false)
                if not bool(hit.get("ok", false)):
                    break
                safety_hits += 1
                await process_frame
        if int(target.get("current_hp")) <= 0:
            kill_count += 1
        var drops: Dictionary = _loot._drops
        var gold_id := ""
        for drop_key in drops.keys():
            var drop_record: Dictionary = drops[drop_key]
            var drop_data: Dictionary = drop_record.get("data", {})
            if String(drop_data.get("item_id", "")) == "Gold":
                gold_id = String(drop_key)
                break
        if not gold_id.is_empty():
            var collected := bool(_loot.collect_drop(gold_id))
            if collected and int(_state.gold) > gold_before:
                gold_collected = true
                print("PHASE5D_GOLD_DROP_COLLECTED_OK: drop_id=" + gold_id + " gold_before=" + str(gold_before) + " gold_after=" + str(_state.gold) + " retries=" + str(attempt))
                break
        else:
            print("PHASE5D_GOLD_RETRY: attempt=" + str(attempt + 1) + " reason=12_percent_no_gold_drop")
        await process_frame
    if not gold_collected:
        _fail("actual monster kills did not yield a collectible gold drop after deterministic retries=" + str(GOLD_RETRY_LIMIT), original_equipment)
        return
    if kill_count <= 0:
        _fail("no actual monster kill was confirmed", original_equipment)
        return
    print("PHASE5D_REAL_COMBAT_LOOT_PASS: kills=" + str(kill_count) + " gold_increased=true")

    if _hud != null:
        if _hud.has_method("_open_window"):
            _hud.call("_open_window", "Inventory")
            await process_frame
            if String(_hud.get("_active_window")) != "Inventory":
                _fail("MobileHUD inventory window did not open", original_equipment)
                return
            _hud.call("_open_window", "Character")
            await process_frame
            if String(_hud.get("_active_window")) != "Character":
                _fail("MobileHUD character window did not open", original_equipment)
                return
            var window_layer: Control = _hud.get("_window_layer") as Control
            if window_layer != null:
                for window_child in window_layer.get_children():
                    window_child.queue_free()
            _hud.set("_active_window", "")
            print("PHASE5D_MOBILE_HUD_WINDOWS_OK: inventory=true character=true")
        else:
            _fail("MobileHUD exists but its window open API is unavailable", original_equipment)
            return
    else:
        _fail("MobileHUD node missing from Twin City", original_equipment)
        return
    var quality_before := int(_settings.get_setting("graphics_quality", 1))
    _settings.set_setting("graphics_quality", (quality_before + 1) % 3)
    var settings_toggled := int(_settings.get_setting("graphics_quality", -1)) == (quality_before + 1) % 3
    _settings.set_setting("graphics_quality", quality_before)
    if not settings_toggled:
        _fail("GameSettings graphics quality toggle did not persist", original_equipment)
        return
    print("PHASE5D_GAME_SETTINGS_TOGGLE_OK: graphics_quality_restored=true")

    _settings.notification(NOTIFICATION_APPLICATION_PAUSED)
    var paused_ok := Engine.max_fps == 10
    _settings.notification(NOTIFICATION_APPLICATION_RESUMED)
    var resumed_ok := Engine.max_fps == 60
    if not paused_ok or not resumed_ok:
        _fail("application pause/resume lifecycle assertions failed", original_equipment)
        return
    print("PHASE5D_LIFECYCLE_SIMULATION_OK: paused_fps=10 resumed_fps=60")

    _gear.equipped = original_equipment.duplicate(true)
    _gear._persist_equipment()
    await _cleanup_rehearsal_runtime()
    print("PHASE5D_DRESS_REHEARSAL_PASS=true")
    quit(0)

func _get_live_spawner() -> MonsterSpawner:
    if not is_instance_valid(_scene):
        _fail("TwinCity scene freed unexpectedly", _original_equipment)
        return null
    var spawner := _scene.get_node_or_null("MonsterSpawner") as MonsterSpawner
    if spawner == null:
        spawner = _scene.find_child("MonsterSpawner", true, false) as MonsterSpawner
    if spawner == null or not is_instance_valid(spawner):
        _fail("MonsterSpawner missing or freed", _original_equipment)
        return null
    return spawner

func _collect_active_monsters(spawner: MonsterSpawner) -> Array[Node3D]:
    var result: Array[Node3D] = []
    if not is_instance_valid(_scene):
        _fail("TwinCity scene freed unexpectedly", _original_equipment)
        return result
    if spawner == null or not is_instance_valid(spawner):
        _fail("MonsterSpawner missing or freed", _original_equipment)
        return result
    for point in spawner.spawn_points:
        if not is_instance_valid(point) or not bool(point.get_meta("distance_active", false)):
            continue
        for child in point.get_children():
            if child is MonsterActor and int(child.get("current_hp")) > 0:
                result.append(child as Node3D)
    return result

func _fail(reason: String, original_equipment: Dictionary = {}) -> void:
    push_error("PHASE5D_DRESS_REHEARSAL_FAIL: " + reason)
    if original_equipment.is_empty():
        original_equipment = _original_equipment
    if _gear != null and not original_equipment.is_empty():
        _gear.equipped = original_equipment.duplicate(true)
        _gear._persist_equipment()
    if _mounts != null and bool(_mounts.mounted):
        _mounts.dismount()
    if _loot != null and _loot.has_method("clear_cache"):
        _loot.clear_cache()
    if _scene != null and is_instance_valid(_scene):
        current_scene = null
        root.remove_child(_scene)
        _scene.queue_free()
    var audio := root.get_node_or_null("AudioManager")
    if audio != null and audio.has_method("shutdown_audio"):
        audio.call("shutdown_audio")
    call_deferred("_finish_failure")

func _finish_failure() -> void:
    await _cleanup_rehearsal_runtime()
    quit(1)

func _cleanup_rehearsal_runtime() -> void:
    current_scene = null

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
        if node.has_method("clear_weapon_resources"):
            node.call("clear_weapon_resources")

    AssetLoader.clear_cached_prototypes()

    var visual_manager: Node = root.get_node_or_null("EquipmentVisualManager")
    if visual_manager != null and visual_manager.has_method("clear_cache"):
        visual_manager.call("clear_cache")

    var spawner: Node = null
    if is_instance_valid(_scene):
        spawner = _scene.get_node_or_null("MonsterSpawner")
        if spawner == null:
            spawner = _scene.find_child("MonsterSpawner", true, false)
    if is_instance_valid(spawner) and spawner.has_method("clear_runtime_state"):
        spawner.call("clear_runtime_state")

    for manager_name in ["SimulatedPlayersSystem", "AuraAndVFXManager", "LootDropManager", "NPCMerchantSystem", "MountSystem", "WorldMapManager", "EquipmentVisualManager", "CombatSystem"]:
        var manager: Node = root.get_node_or_null(String(manager_name))
        if manager == null:
            continue
        if manager_name == "AudioManager":
            continue
        if manager.has_method("clear_cache"):
            manager.call("clear_cache")

    var audio := root.get_node_or_null("AudioManager")
    if audio != null and audio.has_method("shutdown_audio"):
        audio.call("shutdown_audio")

    if is_instance_valid(_scene):
        if _scene.get_parent() == root:
            root.remove_child(_scene)
        _scene.queue_free()

    var processed_tweens := get_processed_tweens()
    var killed_tweens := 0
    for tween in processed_tweens:
        if tween != null and tween.is_valid():
            tween.kill()
            killed_tweens += 1
    print("PHASE5D_PROCESSED_TWEENS_KILLED: count=", killed_tweens)

    _hero = null
    _hud = null
    _gear = null
    _db = null
    _mounts = null
    _loot = null
    _combat = null
    _state = null
    _settings = null
    _scene = null

    for frame in range(8):
        await process_frame
    print("PHASE5D_RUNTIME_CLEANUP_SETTLED: scene=null autoload_runtime_refs=cleared asset_prototypes=cleared process_frames=8")
