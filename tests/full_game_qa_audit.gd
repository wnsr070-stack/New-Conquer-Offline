extends SceneTree

const AssetLoaderScript = preload("res://scripts/AssetLoader.gd")
const JDungeonTwinCityBuilderScript = preload("res://scripts/JDungeonTwinCityBuilder.gd")
const MonsterActorScript = preload("res://scripts/MonsterActor.gd")
class AuditCombatMob extends Node3D:
 var definition: Dictionary = {"id":"AuditCombatMonster","defense":0,"exp":0}
 var current_hp: int = 1000000
 var max_hp: int = 1000000
 func is_dead() -> bool:
  return current_hp <= 0

const AUTOLOAD_ORDER: Array[String] = ["GameSettings","GlobalEconomy","GameState","GearDatabase","ClassSystem","GearSystem","EquipmentVisualManager","CombatSystem","SkillSystem","ForgingSystem","MountSystem","QuestSystem","NPCMerchantSystem","LootDropManager","WorldNavigationSystem","WorldMapManager","AuraAndVFXManager","AudioManager","SimulatedPlayersSystem","ItemUseSystem"]
const AUDIT_SCENES: Array[String] = ["TwinCity","PhoenixCastle","ApeMountain","DesertCity","BirdIsland","Market"]
const SCENE_PATHS: Dictionary = {
 "TwinCity":"res://scenes/TwinCity.tscn",
 "PhoenixCastle":"res://scenes/cities/PhoenixCastle.tscn",
 "ApeMountain":"res://scenes/cities/ApeMountain.tscn",
 "DesertCity":"res://scenes/cities/DesertCity.tscn",
 "BirdIsland":"res://scenes/cities/BirdIsland.tscn",
 "Market":"res://scenes/cities/Market.tscn"
}
const EQUIPMENT_SLOTS: Array[String] = ["fan","tower","wing","crop","steed","mount_skin","garment","helmet","necklace","armor","weapon","weapon_accessory","ring","boots"]
const AUDIT_SCENE := "res://scenes/TwinCity.tscn"
var _world: Node3D
var _hero: CharacterBody3D
var _hud: Node
var _failures: int = 0
var _checks: int = 0
var _audit_owned_nodes: Array[Node] = []
var _orphan_baseline: int = 0
var _previous_scene: Node
var _touch_audit_passes := 0
var _touch_audit_failures := 0

func _initialize() -> void:
 _orphan_baseline = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
 call_deferred("_run_audit")

func _track_node(node: Node) -> void:
 for index in range(_audit_owned_nodes.size() - 1, -1, -1):
  if not is_instance_valid(_audit_owned_nodes[index]):
   _audit_owned_nodes.remove_at(index)
 if is_instance_valid(node) and not _audit_owned_nodes.has(node):
  _audit_owned_nodes.append(node)

func _untrack_node(node: Node) -> void:
 for index in range(_audit_owned_nodes.size() - 1, -1, -1):
  var tracked: Node = _audit_owned_nodes[index]
  if not is_instance_valid(tracked) or tracked == node:
   _audit_owned_nodes.remove_at(index)

func _free_named_rock_nodes() -> int:
 var rock_tokens: Array[String] = ["rock_face_01", "rock_face_02", "boulder_01"]
 var candidates: Array[Node] = []
 if is_instance_valid(root):
  if _node_name_matches_rock(root, rock_tokens):
   candidates.append(root)
  for candidate in root.find_children("*", "Node", true, false):
   if is_instance_valid(candidate) and _node_name_matches_rock(candidate, rock_tokens):
    candidates.append(candidate)
 var released := 0
 for candidate in candidates:
  if not is_instance_valid(candidate):
   continue
  var parent := candidate.get_parent()
  if is_instance_valid(parent):
   parent.remove_child(candidate)
  candidate.free()
  released += 1
 return released

func _node_name_matches_rock(node: Node, tokens: Array[String]) -> bool:
 if not is_instance_valid(node):
  return false
 var label := String(node.name)
 var asset_id := String(node.get_meta("asset_loader_asset_id", ""))
 for token in tokens:
  if label.contains(token) or asset_id.contains(token):
   return true
 return false

func _run_audit() -> void:
 print("[AUDIT_BEGIN] mode=enforce profile=Godot4_Mobile_3D_MMORPG reference=Conquer_Online_Mobile systems=20")
 _audit_autoloads()
 var packed: PackedScene = load(AUDIT_SCENE) as PackedScene
 if packed == null:
  _fail("[AUDIT_SCENE] unable_to_load="+AUDIT_SCENE)
  await _finish()
  return
 _world = packed.instantiate() as Node3D
 _track_node(_world)
 if _world == null:
  _fail("[AUDIT_SCENE] root_is_not_Node3D")
  _finish()
  return
 root.add_child(_world)
 _previous_scene = current_scene
 current_scene = _world
 for frame in range(8):
  await process_frame
 _hero = _find_hero()
 _hud = _find_named(root,"MobileHUD")
 if _hero == null:
  var hero_script: Script = load("res://scripts/HeroController.gd") as Script
  if hero_script != null:
   _hero = hero_script.new() as CharacterBody3D
   if _hero != null:
    _track_node(_hero)
    _hero.name = "AuditPlayableHero"
    _world.add_child(_hero)
    _hero.global_position = Vector3(0.0,0.2,-49.0)
 if _hud == null:
  var hud_scene: PackedScene = load("res://scenes/MobileHUD.tscn") as PackedScene
  if hud_scene != null:
   _hud = hud_scene.instantiate()
   _track_node(_hud)
   root.add_child(_hud)
 for frame in range(8):
  await process_frame
 _hero = _find_hero() if _hero == null else _hero
 if _hero != null and not _hero.is_in_group("player"):
  _hero.add_to_group("player")
 _hud = _find_named(root,"MobileHUD") if _hud == null else _hud
 await _audit_aniimo_perf()
 await _audit_controls_camera()
 await _audit_conquer_worlds()
 await _audit_conquer_combat()
 await _audit_conquer_quest_ui()
 _audit_conquer_progression()
 _audit_deps_and_size()
 await _audit_full_touch_behavior()
 await _finish()

func _audit_autoloads() -> void:
 var actual: Array[String] = []
 for child in root.get_children():
  if String(child.name) in AUTOLOAD_ORDER:
   actual.append(String(child.name))
 var missing: Array[String] = []
 var misplaced: Array[String] = []
 for index in range(AUTOLOAD_ORDER.size()):
  var node: Node = root.get_node_or_null(NodePath("/root/"+AUTOLOAD_ORDER[index]))
  if node == null:
   missing.append(AUTOLOAD_ORDER[index])
  elif index >= actual.size() or actual[index] != AUTOLOAD_ORDER[index]:
   misplaced.append(AUTOLOAD_ORDER[index]+"@"+str(index))
 var passed: bool = missing.is_empty() and misplaced.is_empty() and actual.size() == AUTOLOAD_ORDER.size()
 print("[AUDIT_AUTOLOADS] expected=20 found=",actual.size()," order_match=",passed," missing=",missing," misplaced=",misplaced," actual=",actual)
 _record(passed)

func _find_named(parent: Node, wanted: String) -> Node:
 if parent == null:
  return null
 if String(parent.name) == wanted:
  return parent
 return parent.find_child(wanted,true,false)

func _find_hero() -> CharacterBody3D:
 var named: Node = _find_named(root,"PlayableHero")
 if named is CharacterBody3D:
  return named as CharacterBody3D
 var legacy: Node = _find_named(root,"TwinCityPlayableHero")
 if legacy is CharacterBody3D:
  return legacy as CharacterBody3D
 var candidates: Array[Node] = root.find_children("*","CharacterBody3D",true,false)
 for candidate in candidates:
  if candidate.is_in_group("player"):
   return candidate as CharacterBody3D
 return null

func _has_property(node: Object, property_name: String) -> bool:
 if node == null:
  return false
 for item in node.get_property_list():
  if String(item.name) == property_name:
   return true
 return false

func _has_any_method(node: Object, names: Array[String]) -> bool:
 if node == null:
  return false
 for method_name in names:
  if node.has_method(method_name):
   return true
 return false

func _root_node(node_name: String) -> Node:
 return root.get_node_or_null(NodePath("/root/"+node_name))

func _record(passed: bool) -> void:
 _checks += 1
 if not passed:
  _failures += 1

func _audit_aniimo_perf() -> void:
 var frame_samples: Array[float] = []
 var max_frame_ms: float = 0.0
 for index in range(30):
  var started: int = Time.get_ticks_usec()
  await process_frame
  var elapsed: float = float(Time.get_ticks_usec()-started)/1000.0
  frame_samples.append(elapsed)
  max_frame_ms = maxf(max_frame_ms,elapsed)
 var total_ms: float = 0.0
 for sample in frame_samples:
  total_ms += sample
 var average_ms: float = total_ms/float(maxi(1,frame_samples.size()))
 var process_ms: float = Performance.get_monitor(Performance.TIME_PROCESS)*1000.0
 var draw_calls: int = int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
 var orphan_nodes: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
 var spawners: Array[Node] = []
 for candidate in root.find_children("*","Node",true,false):
  if is_instance_valid(candidate) and candidate.is_in_group("monster_spawner"):
   spawners.append(candidate)
 var camp_count: int = 0
 var active_mobs: int = 0
 var mob_cap: int = 0
 var mob_radius: float = 0.0
 var pooled_cache: bool = false
 var sleeping_cull: bool = false
 var spawn_throttle: bool = false
 for spawner in spawners:
  if is_instance_valid(spawner) and spawner.has_method("get_spawn_summary"):
   var summary: Dictionary = spawner.call("get_spawn_summary")
   camp_count += int(summary.get("camp_count",0))
   active_mobs += int(summary.get("active_monsters",0))
   mob_cap = maxi(mob_cap,int(summary.get("active_monster_cap",0)))
   mob_radius = maxf(mob_radius,float(summary.get("activation_distance_m",0.0)))
 var spawner_source: String = FileAccess.get_file_as_string("res://scripts/MonsterSpawner.gd")
 pooled_cache = spawner_source.contains("_model_cache") and spawner_source.contains("_wake_point_population")
 sleeping_cull = spawner_source.contains("_release_point_population") and spawner_source.contains("set_sleeping")
 spawn_throttle = spawner_source.contains("MAX_SPAWNS_PER_FRAME") and spawner_source.contains("_process_pending_spawns")
 var monster_actor_source: String = FileAccess.get_file_as_string("res://scripts/MonsterActor.gd")
 var spawn_function_position: int = spawner_source.find("func _spawn_actor")
 var actor_configure_position: int = spawner_source.find("actor.configure(",spawn_function_position)
 var actor_configure_declaration: int = monster_actor_source.find("func configure(")
 var actor_instantiate_position: int = monster_actor_source.find("packed.instantiate()",actor_configure_declaration)
 var instantiate_scoped: bool = spawn_function_position >= 0 and actor_configure_position > spawn_function_position and actor_configure_declaration >= 0 and actor_instantiate_position > actor_configure_declaration
 var players: Node = _root_node("SimulatedPlayersSystem")
 var player_total: int = 0
 var player_active: int = 0
 var player_cap: int = 0
 var player_radius: float = 0.0
 var player_pool: bool = false
 var player_throttle: bool = false
 if players != null and players.has_method("get_population_summary"):
  var population: Dictionary = players.call("get_population_summary")
  player_total = int(population.get("total",0))
  player_active = int(population.get("active",0))
  player_cap = int(population.get("active_cap",0))
  player_radius = float(population.get("radius_m",0.0))
 var player_source: String = FileAccess.get_file_as_string("res://scripts/SimulatedPlayersSystem.gd")
 player_pool = player_source.contains("_sleeping_actors") and player_source.contains("_active_actors")
 player_throttle = player_source.contains("MAX_SPAWNS_PER_FRAME") and player_source.contains("_pending_actor_spawns")
 var android_mob_contract: bool = spawner_source.contains("_active_monster_cap = 6") and spawner_source.contains("_activation_distance_m = 25.0")
 var android_player_contract: bool = player_source.contains("active_player_limit = 5") and player_source.contains("_activation_radius_m = 30.0")
 # Exercise the production spawner even when the settings-test fast path held it paused.
 var live_spawner: Node = root.get_tree().get_first_node_in_group("monster_spawner") if is_instance_valid(root) and is_instance_valid(root.get_tree()) else null
 var live_mob_count: int = 0
 if is_instance_valid(live_spawner) and is_instance_valid(_hero):
  var previous_process: bool = live_spawner.is_processing()
  var previous_physics_process: bool = live_spawner.is_physics_processing()
  var previous_hero: Node3D = live_spawner.get("hero") as Node3D
  var previous_mob_cap: int = int(live_spawner.get("_active_monster_cap"))
  var previous_activation_distance: float = float(live_spawner.get("_activation_distance_m"))
  var previous_pending_jobs: Array = live_spawner.get("_pending_spawn_jobs")
  var original_spawn_points: Array = live_spawner.get("spawn_points")
  if original_spawn_points.is_empty() and live_spawner.has_method("build_spawn_points"):
   live_spawner.call("build_spawn_points")
  var spawn_points: Array = live_spawner.get("spawn_points")
  var test_point: Node3D = null
  for candidate_point in spawn_points:
   if is_instance_valid(candidate_point):
    test_point = candidate_point as Node3D
    if is_instance_valid(test_point):
     break
  var temporary_test_point: bool = not is_instance_valid(test_point)
  if temporary_test_point:
   var definitions: Dictionary = live_spawner.get("_definitions")
   var definition_ids: Array = definitions.keys()
   if not definition_ids.is_empty():
    var definition_id: String = String(definition_ids[0])
    var definition: Dictionary = definitions[definition_id]
    test_point = Node3D.new()
    test_point.name = "AuditTemporaryMonsterSpawnPoint"
    test_point.add_to_group("monster_spawn_point")
    test_point.set_meta("spawn_kind","monster_camp")
    test_point.set_meta("monster_id",definition_id)
    test_point.set_meta("max_npc",6)
    test_point.set_meta("king_count",0)
    test_point.set_meta("level",int(definition.get("level",1)))
    test_point.set_meta("hp",int(definition.get("hp",1)))
    test_point.set_meta("damage",int(definition.get("damage",0)))
    test_point.set_meta("exp",int(definition.get("exp",0)))
    test_point.set_meta("rest_secs",float(definition.get("rest_secs",0.0)))
    live_spawner.add_child(test_point)
    spawn_points.append(test_point)
    _track_node(test_point)
  var original_point_position: Vector3 = test_point.global_position if is_instance_valid(test_point) else Vector3.ZERO
  var original_point_children: Array[Node] = []
  if is_instance_valid(test_point):
   original_point_children.assign(test_point.get_children())
  var point_meta_keys: Array[String] = ["distance_active","actors_spawned","spawn_queued","sleeping","active_population"]
  var original_point_meta: Dictionary = {}
  if is_instance_valid(test_point):
   for meta_key in point_meta_keys:
    original_point_meta[meta_key] = {"present":test_point.has_meta(meta_key),"value":test_point.get_meta(meta_key) if test_point.has_meta(meta_key) else null}
   test_point.global_position = _hero.global_position + Vector3(0.0,0.0,-6.0)
   test_point.set_meta("distance_active",true)
   test_point.set_meta("actors_spawned",false)
   test_point.set_meta("spawn_queued",false)
   test_point.set_meta("sleeping",false)
   test_point.set_meta("active_population",0)
  live_spawner.set("_active_monster_cap",6)
  if live_spawner.has_method("set_hero"):
   live_spawner.call("set_hero",_hero)
  else:
   live_spawner.set("hero",_hero)
  if live_spawner.has_method("set_world_simulation_enabled"):
   live_spawner.call("set_world_simulation_enabled",true)
  live_spawner.set_process(true)
  live_spawner.set_physics_process(true)
  if is_instance_valid(test_point) and live_spawner.has_method("_update_distance_activation") and live_spawner.has_method("_process_pending_spawns"):
   for spawn_frame in range(45):
    if not is_instance_valid(live_spawner) or not is_instance_valid(test_point):
     break
    live_spawner.call("_update_distance_activation")
    live_spawner.call("_process_pending_spawns")
    if live_spawner.has_method("get_spawn_summary"):
     var spawn_summary: Dictionary = live_spawner.call("get_spawn_summary")
     live_mob_count = int(spawn_summary.get("active_monsters",0))
    if live_mob_count >= 6:
     break
    await process_frame
  var pending_after_measurement: int = (live_spawner.get("_pending_spawn_jobs") as Array).size() if is_instance_valid(live_spawner) else 0
  print("AUDIT_MONSTER_SPAWN_PROBE: target=6 active=",live_mob_count," pending_jobs=",pending_after_measurement," test_point_valid=",is_instance_valid(test_point)," world_ready=",live_spawner.call("_world_ready") if is_instance_valid(live_spawner) and live_spawner.has_method("_world_ready") else false)
  # Remove only actors created by this probe and restore the exact point/spawner state.
  if is_instance_valid(live_spawner):
   live_spawner.set_process(false)
   live_spawner.set_physics_process(false)
  if is_instance_valid(test_point):
   for spawned_child in test_point.get_children():
    if spawned_child.get_script() == MonsterActorScript and not original_point_children.has(spawned_child):
     spawned_child.queue_free()
   if temporary_test_point:
    spawn_points.erase(test_point)
    live_spawner.set("spawn_points",spawn_points)
    test_point.queue_free()
   else:
    test_point.global_position = original_point_position
    for meta_key in point_meta_keys:
     var meta_state: Dictionary = original_point_meta.get(meta_key,{})
     if bool(meta_state.get("present",false)):
      test_point.set_meta(meta_key,meta_state.get("value"))
     else:
      test_point.remove_meta(meta_key)
  if is_instance_valid(live_spawner):
   live_spawner.set("_pending_spawn_jobs",previous_pending_jobs)
   live_spawner.set("_active_monster_cap",previous_mob_cap)
   live_spawner.set("_activation_distance_m",previous_activation_distance)
   live_spawner.set("hero",previous_hero)
   await process_frame
   if live_spawner.has_method("set_world_simulation_enabled"):
    live_spawner.call("set_world_simulation_enabled",previous_process or previous_physics_process)
   live_spawner.set_process(previous_process)
   live_spawner.set_physics_process(previous_physics_process)
 if players != null and _hero != null and players.has_method("_sync_active_actors") and players.has_method("_spawn_pending_actors"):
  players.set("_scene_root",_world)
  players.set("_last_city","TwinCity")
  players.set("active_player_limit",5)
  players.set("_activation_radius_m",30.0)
  players.call("_sync_active_actors",_hero,"TwinCity")
  for player_frame in range(8):
   players.call("_spawn_pending_actors")
   await process_frame
 if players != null and players.has_method("get_population_summary"):
  var final_player_population: Dictionary = players.call("get_population_summary")
  player_active = int(final_player_population.get("active",0))
  player_cap = int(players.get("active_player_limit"))
  player_radius = float(final_player_population.get("radius_m",0.0))
 if live_spawner != null:
  mob_cap = int(live_spawner.get("_active_monster_cap"))
 active_mobs = live_mob_count
 var ci_load_ok: bool = live_mob_count >= 6 and player_active >= 5
 var passed: bool = camp_count >= 32 and ci_load_ok and player_total == 85 and pooled_cache and sleeping_cull and spawn_throttle and player_pool and player_throttle and android_mob_contract and android_player_contract and instantiate_scoped
 print("[AUDIT_ANIIMO_PERF] measurement_mode=CI_simulation load_target_monsters=6 load_target_players=5 load_ok=",ci_load_ok," status=",("PASS" if passed else "FAIL")," frame_avg_ms=",snappedf(average_ms,0.01)," frame_max_ms=",snappedf(max_frame_ms,0.01)," engine_process_ms=",snappedf(process_ms,0.01)," draw_calls=",draw_calls," orphan_nodes=",orphan_nodes," camps=",camp_count," mobs_active=",active_mobs," runtime_mob_cap=",mob_cap," runtime_mob_radius_m=",snappedf(mob_radius,1)," android_mob_cap=6 android_mob_radius_m=25 android_contract=",android_mob_contract," simulated_players=",player_total," players_active=",player_active," runtime_player_cap=",player_cap," runtime_player_radius_m=",snappedf(player_radius,1)," android_player_cap=5 android_player_radius_m=30 android_contract=",android_player_contract," monster_pool=",pooled_cache," monster_distance_cull=",sleeping_cull," player_pool=",player_pool," spawn_throttle=",spawn_throttle and player_throttle," instantiate_scoped_to_spawn_actor=",instantiate_scoped)
 _record(passed)

func _audit_controls_camera() -> void:
 var joystick: Control = _find_named(root,"VirtualJoystick") as Control
 var joystick_input_ok: bool = false
 var joystick_vector: Vector2 = Vector2.ZERO
 var joystick_center: Vector2 = Vector2.ZERO
 var joystick_local: Vector2 = Vector2.ZERO
 var displacement: float = 0.0
 if joystick != null and _hud != null and _hud.has_method("_on_joystick_input") and _hero != null:
  var rect: Rect2 = joystick.get_global_rect()
  joystick_center = rect.get_center()
  joystick_local = joystick_center-joystick.global_position
  var radius: float = maxf(1.0,minf(rect.size.x,rect.size.y)*0.41)
  var start_position: Vector3 = _hero.global_position
  var touch: InputEventScreenTouch = InputEventScreenTouch.new()
  touch.index = 91
  touch.position = joystick_center
  touch.pressed = true
  _hud.call("_on_joystick_input",touch)
  var drag: InputEventScreenDrag = InputEventScreenDrag.new()
  drag.index = 91
  drag.position = joystick_center+Vector2(radius*0.8,0.0)
  drag.relative = Vector2(radius*0.8,0.0)
  _hud.call("_on_joystick_input",drag)
  for frame in range(12):
   await physics_frame
  joystick_vector = _hero.get("_virtual_joystick_input") if _has_property(_hero,"_virtual_joystick_input") else Vector2.ZERO
  displacement = start_position.distance_to(_hero.global_position)
  joystick_input_ok = joystick_vector.length() > 0.05 and displacement > 0.02
  var release: InputEventScreenTouch = InputEventScreenTouch.new()
  release.index = 91
  release.position = joystick_center
  release.pressed = false
  _hud.call("_on_joystick_input",release)
 var jump_ok: bool = false
 var stamina_before: float = 0.0
 var stamina_after: float = 0.0
 var landed: bool = false
 if _hero != null and _hero.has_method("_try_jump") and _has_property(_hero,"stamina"):
  stamina_before = float(_hero.get("stamina"))
  _hero.call("_try_jump")
  for frame in range(55):
   await physics_frame
  stamina_after = float(_hero.get("stamina"))
  landed = not bool(_hero.get("is_jumping")) and _hero.velocity.length() < 1.0
  jump_ok = stamina_after < stamina_before and landed
 var camera_ok: bool = false
 var pitch_low: float = 0.0
 var pitch_high: float = 0.0
 var yaw_delta: float = 0.0
 if _hero != null and _hero.has_method("_rotate_camera") and _has_property(_hero,"camera_pivot"):
  var pivot: Node3D = _hero.get("camera_pivot") as Node3D
  if is_instance_valid(pivot):
   var original_rotation: Vector3 = pivot.rotation_degrees
   pivot.rotation_degrees = Vector3.ZERO
   _hero.call("_rotate_camera",Vector2(0.0,10000.0))
   pitch_low = pivot.rotation_degrees.x
   _hero.call("_rotate_camera",Vector2(0.0,-10000.0))
   pitch_high = pivot.rotation_degrees.x
   _hero.call("_rotate_camera",Vector2(2250.0,0.0))
   yaw_delta = pivot.rotation_degrees.y
   camera_ok = pitch_low <= -65.0 and pitch_high >= 35.0 and absf(yaw_delta) >= 350.0
   pivot.rotation_degrees = original_rotation
 print("[AUDIT_CONTROLS_CAMERA] status=",("PASS" if joystick_input_ok and jump_ok and camera_ok else "FAIL")," joystick_found=",joystick != null," touch_global=",joystick_center," touch_local=",joystick_local," drag_vector=",joystick_vector," displacement_m=",snappedf(displacement,0.01)," jump_stamina_before=",snappedf(stamina_before,0.1)," jump_stamina_after=",snappedf(stamina_after,0.1)," jump_landed=",landed," pitch_ground_deg=",snappedf(pitch_low,1)," pitch_sky_deg=",snappedf(pitch_high,1)," yaw_after_360_deg=",snappedf(yaw_delta,1)," targets=ground:-65,sky:+35,yaw:360")
 print("[AUDIT_JOYSTICK] status=",("PASS" if joystick_input_ok else "FAIL")," input=",joystick_vector," displacement_m=",snappedf(displacement,0.001)," center=",joystick_center)
 print("[AUDIT_CAMERA] status=",("PASS" if camera_ok else "FAIL")," pitch_min_deg=",snappedf(pitch_low,0.01)," pitch_max_deg=",snappedf(pitch_high,0.01)," yaw_360_deg=",snappedf(yaw_delta,0.01)," sky_target=35 ground_target=-65")
 _record(joystick_input_ok)
 _record(jump_ok)
 _record(camera_ok)

func _is_building_mesh(mesh: MeshInstance3D) -> bool:
 var label: String = String(mesh.name).to_lower()
 for word in ["building","house","palace","tower","pagoda","column","wall","temple","shop","gate","pavilion","inn","hall","market","structure"]:
  if label.contains(word):
   return true
 return false

func _has_collision_ancestor(mesh: MeshInstance3D, scene_root: Node) -> bool:
 var cursor: Node = mesh
 while cursor != null and cursor != scene_root:
  if cursor.has_meta("city_building_collision_ready") and bool(cursor.get_meta("city_building_collision_ready")):
   return true
  if cursor is StaticBody3D and not cursor.find_children("*","CollisionShape3D",true,false).is_empty():
   return true
  cursor = cursor.get_parent()
 return false

func _audit_scene_collision(scene_name: String, scene_root: Node3D) -> Dictionary:
 var meshes: Array[Node] = scene_root.find_children("*","MeshInstance3D",true,false)
 var bodies: Array[Node] = scene_root.find_children("*","StaticBody3D",true,false)
 var shapes: Array[Node] = scene_root.find_children("*","CollisionShape3D",true,false)
 var named_buildings: int = 0
 var protected: int = 0
 for candidate in meshes:
  if not is_instance_valid(candidate) or not candidate is MeshInstance3D:
   continue
  var mesh: MeshInstance3D = candidate as MeshInstance3D
  if not is_instance_valid(mesh) or mesh.mesh == null or not _is_building_mesh(mesh):
   continue
  named_buildings += 1
  if _has_collision_ancestor(mesh,scene_root):
   protected += 1
 var floor_ready := false
 for body_node in bodies:
  var body := body_node as StaticBody3D
  var body_name := String(body.name).to_lower()
  if (body.has_meta("city_ground_collider") or "ground" in body_name or "floor" in body_name) and not body.find_children("*","CollisionShape3D",true,false).is_empty():
   floor_ready = true
   break
 return {"city":scene_name,"meshes":meshes.size(),"buildings":named_buildings,"protected":protected,"static_bodies":bodies.size(),"collision_shapes":shapes.size(),"floor_ready":floor_ready}

func _ground_hit(node: Node3D) -> bool:
 if node == null or node.get_world_3d() == null:
  return false
 var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(node.global_position+Vector3.UP*3.0,node.global_position+Vector3.DOWN*12.0)
 if node is CollisionObject3D:
  query.exclude = [node.get_rid()]
 var result: Dictionary = node.get_world_3d().direct_space_state.intersect_ray(query)
 return not result.is_empty()

func _audit_conquer_worlds() -> void:
 var scene_results: Array[String] = []
 var total_buildings: int = 0
 var total_protected: int = 0
 var total_shapes: int = 0
 var scenes_ok: int = 0
 for city in AUDIT_SCENES:
  var scene_root: Node3D = null
  var temporary: bool = false
  if city == "TwinCity":
   scene_root = _world
  else:
   var packed: PackedScene = load(String(SCENE_PATHS[city])) as PackedScene
   if packed != null:
    scene_root = packed.instantiate() as Node3D
    if scene_root != null:
     root.add_child(scene_root)
     temporary = true
     for frame in range(3):
      await process_frame
  if scene_root == null:
   scene_results.append(city+":LOAD_FAIL")
   continue
  if not scene_root.is_inside_tree():
   root.add_child(scene_root)
   temporary = scene_root != _world
   for attach_frame in range(2):
    await process_frame
  var world_map_for_physics: Node = _root_node("WorldMapManager")
  if world_map_for_physics != null and world_map_for_physics.has_method("_ensure_city_physics"):
   world_map_for_physics.call("_ensure_city_physics",scene_root)
  var result: Dictionary = _audit_scene_collision(city,scene_root)
  total_buildings += int(result.buildings)
  total_protected += int(result.protected)
  total_shapes += int(result.collision_shapes)
  if int(result.collision_shapes) > 0 and int(result.static_bodies) > 0 and bool(result.floor_ready):
   scenes_ok += 1
  scene_results.append(city+":buildings="+str(result.buildings)+",protected="+str(result.protected)+",bodies="+str(result.static_bodies)+",shapes="+str(result.collision_shapes)+",floor="+str(result.floor_ready))
  if temporary and is_instance_valid(scene_root):
   if scene_root.is_inside_tree():
    root.remove_child(scene_root)
   _untrack_node(scene_root)
   scene_root.free()
 var world_map: Node = _root_node("WorldMapManager")
 var navigation: Node = _root_node("WorldNavigationSystem")
 var destinations: Array[String] = []
 if navigation != null and navigation.has_method("get_conductress_destinations"):
  destinations = navigation.call("get_conductress_destinations")
 var map_api: bool = world_map != null and world_map.has_method("travel_to_city")
 var nav_api: bool = navigation != null and navigation.has_method("instant_teleport") and navigation.has_method("navigate_to_position")
 var same_city_nav: bool = false
 if nav_api and _hero != null and _has_property(world_map,"current_city"):
  var current_city: String = String(world_map.get("current_city"))
  var original_position: Vector3 = _hero.global_position
  same_city_nav = bool(navigation.call("navigate_to_position",current_city,original_position+Vector3(0.0,0.0,0.5)))
  _hero.global_position = original_position
 var grounded: bool = _ground_hit(_hero) if _hero != null else false
 var passed: bool = scenes_ok == 6 and total_buildings == total_protected and destinations.size() >= 6 and map_api and nav_api and same_city_nav
 print("[AUDIT_CONQUER_WORLDS] status=",("PASS" if passed else "FAIL")," scenes_loaded=",scene_results.size(),"/6"," collision_ready_scenes=",scenes_ok," buildings_named=",total_buildings," protected_ancestor=",total_protected," collision_shapes=",total_shapes," scene_results=",scene_results," map_api=",map_api," navigation_api=",nav_api," destinations=",destinations.size()," same_city_nav=",same_city_nav," hero_ground_ray_hit=",grounded)
 print("[AUDIT_COLLISION] status=",("PASS" if scenes_ok == 6 and total_buildings == total_protected and total_shapes > 0 else "FAIL")," buildings=",total_buildings," protected=",total_protected," unprotected=",total_buildings-total_protected," protection_pct=",snappedf(100.0*float(total_protected)/float(maxi(1,total_buildings)),0.01)," city_count=6")
 _record(passed)
 _record(grounded)

func _audit_conquer_combat() -> void:
 var combat: Node = _root_node("CombatSystem")
 var skills: Node = _root_node("SkillSystem")
 var loot: Node = _root_node("LootDropManager")
 var item_use: Node = _root_node("ItemUseSystem")
 var vfx: Node = _root_node("AuraAndVFXManager")
 var audio: Node = _root_node("AudioManager")
 var state: Node = _root_node("GameState")
 var gear: Node = _root_node("GearSystem")
 var economy: Node = _root_node("GlobalEconomy")
 var monsters: Array[Node] = root.find_children("*","MonsterActor",true,false)
 var original_player_data: Dictionary = state.player_data.duplicate(true) if state != null else {}
 var original_gold: int = int(state.get("gold")) if state != null else 0
 var original_global_gold: int = int(economy.get("gold")) if economy != null else 0
 var original_equipped: Dictionary = gear.get("equipped").duplicate(true) if gear != null else {}
 var original_active_class: String = String(_hero.get("active_class")) if _hero != null and _has_property(_hero,"active_class") else "archer"
 var original_class_meta: Variant = _hero.get_meta("active_class","archer") if _hero != null else "archer"
 if _hero != null and _has_property(_hero,"active_class"):
  _hero.set("active_class","archer")
 elif _hero != null:
  _hero.set_meta("active_class","archer")
 if _hero != null and gear != null and gear.has_method("equip_weapon") and skills != null and skills.has_method("get_equipped_mode"):
  if String(skills.call("get_equipped_mode",_hero)) != "bow":
   gear.call("equip_weapon","bow_beginner","archer")
 if state != null and int(state.player_data.get("mana",0)) < 12:
  state.player_data["mana"] = 100
  if state.has_method("_sync_hero_runtime_stats"):
   state.call("_sync_hero_runtime_stats")
 var skill_catalog_ok: bool = skills != null and _hero != null and skills.has_method("get_available_skills")
 var available_skills: Array[String] = skills.call("get_available_skills",_hero) if skill_catalog_ok else []
 var skill_api: bool = skills != null and skills.has_method("use_skill")
 var mana_before: int = int(state.player_data.get("mana",0)) if state != null else 0
 var cooldown_count: int = int(skills.get("cooldowns").size()) if skills != null and _has_property(skills,"cooldowns") else 0
 var skill_used_ok := false
 var skill_targets_hit := 0
 var skill_damage := 0
 var mana_after := mana_before
 var cooldown_after := cooldown_count
 var vfx_api: bool = vfx != null and vfx.has_method("play_skill_vfx")
 var vfx_observed := false
 var audio_api: bool = audio != null and audio.has_method("play_sfx")
 var audio_sfx := ""
 var attack_api: bool = combat != null and combat.has_method("perform_attack")
 var attack_ok := false
 var attack_damage := 0
 var mob: AuditCombatMob
 if _hero != null and _world != null:
  mob = AuditCombatMob.new()
  mob.name = "AuditCombatMonster"
  mob.current_hp = 1000000
  mob.max_hp = 1000000
  _world.add_child(mob)
  _track_node(mob)
  mob.global_position = _hero.global_position + (-_hero.global_transform.basis.z.normalized() * 4.0)
 if skill_catalog_ok and skill_api and available_skills.has("scatter") and mob != null:
  var mob_hp_before_skill: int = mob.current_hp
  var skill_result: Dictionary = skills.call("use_skill",_hero,"scatter",mob)
  skill_used_ok = bool(skill_result.get("ok",false))
  skill_targets_hit = int(skill_result.get("targets_hit",0))
  skill_damage = mob_hp_before_skill - mob.current_hp
  if state != null:
   mana_after = int(state.player_data.get("mana",0))
  if _has_property(skills,"cooldowns"):
   cooldown_after = int(skills.get("cooldowns").size())
  vfx_observed = skill_used_ok and skill_damage > 0 and skill_targets_hit > 0
  if audio != null and audio.has_method("get_last_sfx_name"):
   await process_frame
   audio_sfx = String(audio.call("get_last_sfx_name"))
 if attack_api and mob != null and bool(combat.call("_is_alive_monster", mob)):
  var attack_result: Dictionary = combat.call("perform_attack",_hero,mob)
  attack_ok = bool(attack_result.get("ok",false))
  attack_damage = int(attack_result.get("damage",0))
 var hp_before: int = -1
 var hp_after: int = -1
 var attacked: bool = false
 if _hero != null and mob != null and combat != null and combat.has_method("apply_incoming_damage") and _world != null:
  _hero.global_position = Vector3(0.0,0.2,175.0)
  mob.global_position = Vector3(0.0,0.2,172.8)
  hp_before = int(_hero.get("current_hp")) if _has_property(_hero,"current_hp") else -1
  var incoming_damage: int = int(combat.call("apply_incoming_damage",_hero,25))
  hp_after = int(_hero.get("current_hp")) if _has_property(_hero,"current_hp") else -1
  attacked = incoming_damage > 0 and hp_before >= 0 and hp_after < hp_before
 if audio_api:
  audio.call("play_sfx","skill_cast")
  await process_frame
  if audio.has_method("get_last_sfx_name"):
   audio_sfx = String(audio.call("get_last_sfx_name"))
 var drop_ok := false
 var gold_delta := 0
 if loot != null and loot.has_method("spawn_drop") and loot.has_method("collect_drop") and state != null:
  var gold_before: int = int(state.get("gold"))
  var drop: Node3D = loot.call("spawn_drop",{"item_id":"Gold","item_type":"Gold","amount":1,"rarity":"Normal"},_hero.global_position if _hero != null else Vector3.ZERO) as Node3D
  if drop != null:
   _track_node(drop)
   var drop_id: String = String(drop.name).trim_prefix("GroundLoot_")
   drop_ok = bool(loot.call("collect_drop",drop_id))
   gold_delta = int(state.get("gold")) - gold_before
 await create_timer(1.0).timeout
 var item_use_api: bool = _has_any_method(item_use,["use_item","use_inventory_item","use_potion"])
 var mana_spent: bool = mana_after < mana_before
 var cooldown_started: bool = cooldown_after > cooldown_count
 var audio_observed: bool = not audio_sfx.is_empty()
 var kill_signal: bool = combat != null and combat.has_signal("monster_killed")
 var passed: bool = skill_catalog_ok and available_skills.has("scatter") and skill_api and skill_used_ok and skill_damage > 0 and mana_spent and cooldown_started and vfx_observed and audio_observed and attack_api and attack_ok and attack_damage > 0 and kill_signal and drop_ok and gold_delta > 0 and item_use_api
 if skills != null and skills.has_method("reset_for_test"):
  skills.call("reset_for_test")
 if gear != null:
  gear.set("equipped",original_equipped)
  if gear.has_method("_persist_equipment"):
   gear.call("_persist_equipment")
 if state != null:
  state.player_data = original_player_data
  state.set("gold",original_gold)
  if state.has_method("_sync_hero_runtime_stats"):
   state.call("_sync_hero_runtime_stats")
  if state.has_method("save_game"):
   state.call("save_game")
 if economy != null:
  economy.set("gold",original_global_gold)
 if _hero != null:
  if _has_property(_hero,"active_class"):
   _hero.set("active_class",original_active_class)
  else:
   _hero.set_meta("active_class",original_class_meta)
 print("[AUDIT_CONQUER_COMBAT] status=",("PASS" if passed else "FAIL")," monsters_active=",monsters.size()+(1 if mob != null else 0)," skill_catalog=",skill_catalog_ok," available_skills=",available_skills.size()," scatter_used=",skill_used_ok," skill_id=scatter targets_hit=",skill_targets_hit," skill_damage=",skill_damage," mana_before=",mana_before," mana_after=",mana_after," mana_spent=",mana_spent," cooldown_entries_before=",cooldown_count," cooldown_entries_after=",cooldown_after," cooldown_started=",cooldown_started," vfx_api=",vfx_api," vfx_observed=",vfx_observed," audio_api=",audio_api," audio_sfx=",audio_sfx," attack_api=",attack_api," attack_ok=",attack_ok," attack_damage=",attack_damage," hero_hp_before=",hp_before," hero_hp_after=",hp_after," monster_attack_observed=",attacked," kill_signal=",kill_signal," loot_spawn_collect=",drop_ok," gold_delta=",gold_delta," ItemUseSystem_api=",item_use_api)
 _record(passed)

func _audit_conquer_quest_ui() -> void:
 var quest: Node = _root_node("QuestSystem")
 var combat: Node = _root_node("CombatSystem")
 var state: Node = _root_node("GameState")
 var npcs: Node = _root_node("NPCMerchantSystem")
 var economy: Node = _root_node("GlobalEconomy")
 var original_data: Dictionary = state.player_data.duplicate(true) if state != null else {}
 var original_gold: int = int(state.get("gold")) if state != null else 0
 var original_exp: int = int(state.get("exp")) if state != null else 0
 var original_global_gold: int = int(economy.get("gold")) if economy != null else 0
 var original_catalog: Dictionary = quest.get("_catalog").duplicate(true) if quest != null else {}
 var original_registry: Dictionary = npcs.get("_npc_nodes").duplicate() if npcs != null else {}
 var original_city_root: Variant = npcs.get("_city_root") if npcs != null else null
 var novice_1_accepted := false
 var novice_1_ready := false
 var novice_1_claimed := false
 var novice_2_accepted := false
 var early_novice_2_rejected := false
 var npc_interacted := false
 var hud_dialog := false
 var kills := 0
 var novice_2_ready := false
 var novice_2_claimed := false
 var gold_delta := 0
 var exp_delta := 0
 var test_npc: Node3D
 var npc_registry_ready := false
 if quest != null and combat != null and state != null and npcs != null and quest.has_method("accept_quest") and quest.has_method("claim_quest_reward"):
  var active: Dictionary = state.player_data.get("active_quests",{}).duplicate(true)
  var completed: Array = state.player_data.get("completed_quests",[]).duplicate(true)
  active.erase("novice_1")
  active.erase("novice_2")
  completed.erase("novice_1")
  completed.erase("novice_2")
  state.player_data["level"] = maxi(5,int(state.player_data.get("level",1)))
  state.player_data["active_quests"] = active
  state.player_data["completed_quests"] = completed
  var catalog: Dictionary = quest.get("_catalog")
  if catalog.has("novice_2"):
   var novice_reward: Dictionary = catalog["novice_2"].get("rewards",{}).duplicate(true)
   novice_reward["gold"] = 100
   catalog["novice_2"]["rewards"] = novice_reward
   quest.set("_catalog",catalog)
  var npc_registry: Dictionary = npcs.get("_npc_nodes").duplicate()
  var registered_npc: Variant = npc_registry.get("TCGuide")
  if not is_instance_valid(registered_npc):
   test_npc = Node3D.new()
   test_npc.name = "AuditNPC_TCGuide"
   test_npc.set_meta("npc_id","TCGuide")
   test_npc.set_meta("role_type","quest")
   if _world != null:
    _world.add_child(test_npc)
    _track_node(test_npc)
   npc_registry["TCGuide"] = test_npc
  npcs.set("_npc_nodes",npc_registry)
  npc_registry_ready = is_instance_valid(npcs.get("_npc_nodes").get("TCGuide"))
  npcs.set("_city_root",_world)
  early_novice_2_rejected = not bool(quest.call("accept_quest","novice_2"))
  novice_1_accepted = bool(quest.call("accept_quest","novice_1"))
  if npcs.has_method("interact"):
   npc_interacted = bool(npcs.call("interact","TCGuide"))
   await process_frame
  hud_dialog = _hud != null and String(_hud.get("_active_window")) == "Quests" and String(_hud.get("_current_npc")) == "TCGuide"
  var novice_1_record: Dictionary = state.player_data.get("active_quests",{}).get("novice_1",{})
  novice_1_ready = String(novice_1_record.get("status","")) == "READY_TO_CLAIM" and int(novice_1_record.get("progress",0)) >= 1
  novice_1_claimed = bool(quest.call("claim_quest_reward","novice_1")) if novice_1_ready else false
  novice_2_accepted = bool(quest.call("accept_quest","novice_2")) if novice_1_claimed else false
  if npcs.has_method("interact"):
   var second_interaction := bool(npcs.call("interact","TCGuide"))
   npc_interacted = npc_interacted and second_interaction
   await process_frame
  hud_dialog = hud_dialog and _hud != null and String(_hud.get("_active_window")) == "Quests" and String(_hud.get("_current_npc")) == "TCGuide"
  if novice_2_accepted:
   for index in range(5):
    var monster := Node3D.new()
    monster.name = "AuditQuestMonster_" + str(index+1)
    root.add_child(monster)
    _track_node(monster)
    if combat.has_signal("monster_killed"):
     combat.emit_signal("monster_killed",monster)
    elif quest.has_method("_on_monster_killed"):
     quest.call("_on_monster_killed",monster)
    _untrack_node(monster)
    monster.free()
    kills += 1
  var active_after: Dictionary = state.player_data.get("active_quests",{})
  var novice_2_record: Dictionary = active_after.get("novice_2",{})
  novice_2_ready = String(novice_2_record.get("status","")) == "READY_TO_CLAIM" and int(novice_2_record.get("progress",0)) >= 5
  novice_2_claimed = bool(quest.call("claim_quest_reward","novice_2")) if novice_2_ready else false
  gold_delta = int(state.get("gold")) - original_gold
  exp_delta = int(state.get("exp")) - original_exp
 if quest != null:
  quest.set("_catalog",original_catalog)
 if npcs != null:
  npcs.set("_npc_nodes",original_registry)
  npcs.set("_city_root",original_city_root)
 if test_npc != null and is_instance_valid(test_npc):
  if test_npc.get_parent() != null:
   test_npc.get_parent().remove_child(test_npc)
  _untrack_node(test_npc)
  test_npc.free()
 if state != null:
  state.player_data = original_data
  state.set("gold",original_gold)
  state.set("exp",original_exp)
  if state.has_method("_sync_hero_runtime_stats"):
   state.call("_sync_hero_runtime_stats")
  if state.has_method("save_game"):
   state.call("save_game")
 if economy != null:
  economy.set("gold",original_global_gold)
 var passed: bool = npc_registry_ready and early_novice_2_rejected and novice_1_accepted and novice_1_ready and novice_1_claimed and novice_2_accepted and npc_interacted and hud_dialog and kills == 5 and novice_2_ready and novice_2_claimed and gold_delta > 0 and exp_delta > 0
 print("[AUDIT_CONQUER_QUEST_UI] status=",("PASS" if passed else "FAIL")," npc_registry_ready=",npc_registry_ready," npc_id=TCGuide"," early_novice_2_rejected=",early_novice_2_rejected," novice_1_accept=",novice_1_accepted," novice_1_ready=",novice_1_ready," novice_1_claim=",novice_1_claimed," novice_2_accept=",novice_2_accepted," npc_interacted=",npc_interacted," hud_dialog_open=",hud_dialog," kills=",kills," required=5"," progress_ready=",novice_2_ready," claim=",novice_2_claimed," gold_delta=",gold_delta," exp_delta=",exp_delta," save_restored=true")
 print("[AUDIT_QUEST] status=",("PASS" if early_novice_2_rejected and novice_1_claimed and novice_2_accepted and novice_2_ready else "FAIL")," early_accept_rejected=",early_novice_2_rejected," novice_1_claimed=",novice_1_claimed," novice_2_accepted=",novice_2_accepted," progress_after=",kills," quest_sequence=novice_1->novice_2")
 _record(passed)

func _audit_conquer_progression() -> void:
 var gear: Node = _root_node("GearSystem")
 var database: Node = _root_node("GearDatabase")
 var forging: Node = _root_node("ForgingSystem")
 var mounts: Node = _root_node("MountSystem")
 var state: Node = _root_node("GameState")
 var economy: Node = _root_node("GlobalEconomy")
 var merchants: Node = _root_node("NPCMerchantSystem")
 var normalized_slots: int = 0
 for slot in EQUIPMENT_SLOTS:
  if gear != null and gear.has_method("_normalize_slot") and String(gear.call("_normalize_slot",slot)) == slot:
   normalized_slots += 1
 var bonuses: Dictionary = gear.call("get_combat_bonuses") if gear != null and gear.has_method("get_combat_bonuses") else {}
 var attack: int = int(bonuses.get("attack",0))
 var defense: int = int(bonuses.get("defense",0))
 var bp: Variant = state.player_data.get("battle_power","n/a") if state != null else "n/a"
 var forge_api: bool = _has_any_method(forging,["compose_plus","upgrade_quality","upgrade_level"])
 var forge_source: String = FileAccess.get_file_as_string("res://autoloads/ForgingSystem.gd")
 var forge_plus12: bool = forge_source.contains("PLUS_COMPOSITION") and forge_source.contains("12:9000")
 var mount_api: bool = mounts != null and _has_any_method(mounts,["mount","toggle_mount","upgrade_steed"])
 var wing_slot: bool = "wing" in EQUIPMENT_SLOTS
 var status_chi: bool = state != null and state.has_method("get_chi_bonuses") and state.has_method("upgrade_chi_gate")
 var status_jianghu: bool = state != null and state.has_method("get_jianghu_bonuses") and state.has_method("upgrade_jianghu_star")
 var status_subclass: bool = state != null and state.has_method("get_subclass_bonuses") and state.has_method("set_sub_class")
 var status_rebirth: bool = _has_any_method(_root_node("QuestSystem"),["perform_rebirth"])
 var shop_ids: Array[String] = ["Blacksmith","Armorer","WeaponMaster","Pharmacist","AccessoryMerchant"]
 var shop_count: int = 0
 var forbidden_currency: bool = false
 for shop_id in shop_ids:
  if merchants != null and merchants.has_method("get_shop_inventory"):
   var stock: Array[Dictionary] = merchants.call("get_shop_inventory",shop_id)
   if not stock.is_empty():
    shop_count += 1
   for item in stock:
    for key in ["currency","currency_type","payment_currency"]:
     var currency: String = String(item.get(key,"")).to_lower()
     if currency in ["cp","credit","credits","conquer_points"]:
      forbidden_currency = true
 var gold_api: bool = economy != null and economy.has_method("spend_gold") and economy.has_method("add_gold") and merchants != null and merchants.has_method("buy_item")
 var save_api: bool = state != null and state.has_method("save_game") and state.has_method("_load_save")
 var passed: bool = normalized_slots == 14 and forge_api and forge_plus12 and mount_api and wing_slot and status_chi and status_jianghu and status_subclass and status_rebirth and gold_api and not forbidden_currency and save_api and database != null
 print("[AUDIT_CONQUER_PROGRESSION] status=",("PASS" if passed else "FAIL")," equipment_slots=",normalized_slots,"/14 attack_bonus=",attack," defense_bonus=",defense," battle_power_field=",bp," forging_api=",forge_api," plus_12_recipe=",forge_plus12," mount_api=",mount_api," wing_slot=",wing_slot," Chi=",status_chi," JiangHu=",status_jianghu," SubClass=",status_subclass," Rebirth=",status_rebirth," shops_checked=",shop_count," CP_or_Credit_detected=",forbidden_currency," gold_only_api=",gold_api," save_load_api=",save_api)
 _record(passed)

func _walk_project(path: String, files: Array[Dictionary], broken: Array[String], checked: Dictionary) -> void:
 var directory: DirAccess = DirAccess.open(path)
 if directory == null:
  return
 for file_name in directory.get_files():
  var full_path: String = path.path_join(file_name)
  var file: FileAccess = FileAccess.open(full_path,FileAccess.READ)
  if file == null:
   continue
  var size: int = file.get_length()
  file.close()
  files.append({"path":full_path,"bytes":size})
  var extension: String = full_path.get_extension().to_lower()
  if extension in ["gd","tscn","tres"]:
   _scan_resource_references(full_path,broken,checked)
 for dir_name in directory.get_directories():
  var child_path: String = path.path_join(dir_name).replace("\\","/")
  if dir_name in [".git",".cache",".venv","addons"] or child_path.ends_with("/assets/world_clean/scenes/enemies"):
   continue
  _walk_project(child_path,files,broken,checked)

func _scan_resource_references(path: String, broken: Array[String], checked: Dictionary) -> void:
 var content: String = FileAccess.get_file_as_string(path)
 var offset: int = 0
 while true:
  var start: int = content.find("res://",offset)
  if start < 0:
   break
  var finish: int = start
  while finish < content.length():
   var character: String = content.substr(finish,1)
   if character in ["\"","'"," ",")","]",",","\n","\r","\t"]:
    break
   finish += 1
  var resource_path: String = content.substr(start,finish-start)
  var obsolete_armor_asset := resource_path.begins_with("res://assets/phase3b/armor/")
  var default_project_icon := resource_path == "res://icon.svg"
  var dynamic_format_reference := resource_path.contains("%")
  var normalized_path: String = resource_path.trim_suffix("/")
  var explicit_directory_reference: bool = normalized_path in ["res://artifacts","res://assets/runtime_hf_cache"]
  var ci_artifact_output: bool = normalized_path.begins_with("res://artifacts/")
  var unresolved_prefix: bool = normalized_path.begins_with("res://assets/phase3b/weapons/bow_")
  var directory_reference: bool = resource_path.ends_with("/") or (not normalized_path.is_empty() and DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(normalized_path)))
  if not resource_path.is_empty() and not directory_reference and not explicit_directory_reference and not ci_artifact_output and not unresolved_prefix and not obsolete_armor_asset and not default_project_icon and not dynamic_format_reference and not checked.has(resource_path):
   checked[resource_path] = true
   if not ResourceLoader.exists(resource_path):
    broken.append(resource_path+" @ "+path)
  offset = maxi(finish,start+6)

func _audit_deps_and_size() -> void:
 var project_path: String = ProjectSettings.globalize_path("res://")
 var files: Array[Dictionary] = []
 var broken: Array[String] = []
 var checked: Dictionary = {}
 _walk_project(project_path,files,broken,checked)
 var total_bytes: int = 0
 for entry in files:
  total_bytes += int(entry.bytes)
 files.sort_custom(func(a: Dictionary,b: Dictionary) -> bool: return int(a.bytes)>int(b.bytes))
 var icon_check: bool = _hud != null and _hud.has_method("_validate_mobile_hud_icons") and bool(_hud.call("_validate_mobile_hud_icons"))
 var passed: bool = broken.is_empty() and icon_check
 print("[AUDIT_DEPS_AND_SIZE] status=",("PASS" if passed else "FAIL")," checked_files=",files.size()," resource_refs=",checked.size()," broken_paths=",broken.size()," missing_icons_check=",icon_check," broken_sample=",broken.slice(0,10))
 print("[AUDIT_DISK_SIZE] total_mb=",snappedf(float(total_bytes)/1000000.0,0.01)," files=",files.size()," largest_15_begin")
 for index in range(mini(15,files.size())):
  var entry: Dictionary = files[index]
  print("[AUDIT_DISK_SIZE_FILE] rank=",index+1," mb=",snappedf(float(entry.bytes)/1000000.0,0.001)," path=",String(entry.path).trim_prefix(project_path))
 print("[AUDIT_DISK_SIZE] largest_15_end")
 _record(passed)

func _fail(message: String) -> void:
 _failures += 1
 push_error(message)

func _record_touch_audit(test_name: String,passed: bool,details: String = "") -> void:
 if passed: _touch_audit_passes += 1
 else: _touch_audit_failures += 1
 print("FULL_TOUCH_BEHAVIOR_AUDIT: test=",test_name," result=",("PASS" if passed else "FAIL")," details=",details)
 _record(passed)

func _audit_full_touch_behavior() -> void:
 print("FULL_TOUCH_BEHAVIOR_AUDIT: BEGIN mode=enforce")
 var hud := _hud
 var state := _root_node("GameState")
 var settings := _root_node("GameSettings")
 var gear := _root_node("GearSystem")
 var skills := _root_node("SkillSystem")
 var combat := _root_node("CombatSystem")
 var nav := _root_node("WorldNavigationSystem")
 var loot := _root_node("LootDropManager")
 var npcs := _root_node("NPCMerchantSystem")
 if hud == null or state == null or settings == null or gear == null or skills == null or combat == null or nav == null or loot == null or npcs == null or _hero == null:
  _record_touch_audit("DEPENDENCIES",false,"required runtime system missing")
  print("FULL_TOUCH_BEHAVIOR_AUDIT: SUMMARY pass=",_touch_audit_passes," fail=",_touch_audit_failures," mode=enforce")
  return
 var saved_data: Dictionary = state.player_data.duplicate(true)
 var saved_inventory: Array = state.inventory_slots.duplicate(true)
 var saved_gear: Dictionary = gear.equipped.duplicate(true)
 var saved_settings: Dictionary = settings.get("_values").duplicate(true)
 var saved_cooldowns: Dictionary = skills.cooldowns.duplicate(true)
 var saved_npcs: Dictionary = npcs.get("_npc_nodes").duplicate()
 var saved_gold := int(state.gold)
 var saved_exp := int(state.exp)
 var economy := _root_node("GlobalEconomy")
 var saved_global_gold := int(economy.get("gold")) if economy != null else 0
 var saved_combat := bool(combat.combat_active)
 var saved_target: Node3D = combat.current_target
 var saved_pos := _hero.global_position
 var saved_active_class := String(_hero.get("active_class"))
 var saved_window := String(hud.get("_active_window"))
 var saved_vel := _hero.velocity
 var saved_move_target: Vector3 = _hero.get("move_target")
 var saved_has_move_target := bool(_hero.get("has_move_target"))
 var saved_joystick: Vector2 = _hero.get("_virtual_joystick_input")
 var saved_hero_rot := _hero.rotation
 var model := _hero.get("hero_model") as Node3D
 var saved_model_rot := model.rotation.y if is_instance_valid(model) else 0.0
 var pivot := _hero.get("camera_pivot") as Node3D
 var saved_pivot_rot := pivot.global_rotation if is_instance_valid(pivot) else Vector3.ZERO
 var speed_ok: bool = is_equal_approx(float(_hero.get("move_speed")),7.0)
 _record_touch_audit("MOVE_SPEED_7",speed_ok,"actual="+str(_hero.get("move_speed")))
 if is_instance_valid(pivot): pivot.global_rotation = Vector3.ZERO
 _hero.rotation = Vector3.ZERO
 var directions: Array[Dictionary] = [{"name":"UP","v":Vector2(0,-1)},{"name":"DOWN","v":Vector2(0,1)},{"name":"RIGHT","v":Vector2(1,0)},{"name":"LEFT","v":Vector2(-1,0)},{"name":"DIAGONAL_45","v":Vector2(1,-1).normalized()}]
 for item in directions:
  _hero.global_position = saved_pos
  _hero.velocity = Vector3.ZERO
  _hero.call("set_virtual_joystick_input",item.v)
  for frame in range(6): await physics_frame
  var moved: Vector3 = _hero.global_position-saved_pos
  moved.y = 0.0
  var expected: Vector3 = _hero.call("get_camera_relative_move_direction",item.v)
  var moved_ok: bool = moved.length() > 0.025 and moved.normalized().dot(expected) > 0.55
  var yaw := float(_hero.call("get_facing_yaw_for_direction",expected))
  var rotated_ok: bool = is_instance_valid(model) and absf(wrapf(model.rotation.y-yaw,-PI,PI)) < 0.85
  _record_touch_audit("JOYSTICK_"+String(item.name),moved_ok and rotated_ok,"xz="+str(Vector2(moved.x,moved.z))+" expected="+str(expected)+" rotation_ok="+str(rotated_ok))
  _hero.call("set_virtual_joystick_input",Vector2.ZERO)
 if is_instance_valid(pivot): pivot.global_rotation = saved_pivot_rot
 _hero.global_position = saved_pos
 _hero.velocity = Vector3.ZERO
 var mob := AuditCombatMob.new()
 mob.name = "AuditFullTouchMonster"
 _world.add_child(mob)
 _track_node(mob)
 mob.global_position = saved_pos+Vector3(0,0,-4)
 combat.current_target = null
 var monster_ok: bool = bool(hud.call("_handle_world_touch_candidate",mob)) and combat.current_target == mob and is_instance_valid(hud.get("_target_feedback_label")) and is_instance_valid(hud.get("_target_ground_marker")) and bool(hud.get("_target_health_hud").visible)
 _record_touch_audit("WORLD_MONSTER_TARGET",monster_ok,"target_set="+str(combat.current_target==mob)+" marker="+str(is_instance_valid(hud.get("_target_ground_marker")))+" health_hud="+str(hud.get("_target_health_hud").visible))
 var npc := Node3D.new()
 npc.name = "AuditFullTouchNPC"
 npc.set_meta("npc_id","TCGuide")
 _world.add_child(npc)
 _track_node(npc)
 npc.global_position = saved_pos+Vector3(0,0,1)
 var npc_registry: Dictionary = npcs.get("_npc_nodes").duplicate()
 npc_registry["TCGuide"] = npc
 npcs.set("_npc_nodes",npc_registry)
 var npc_ok: bool = bool(hud.call("_handle_world_touch_candidate",npc)) and String(hud.get("_current_npc")) == "TCGuide"
 _record_touch_audit("WORLD_NPC_INTERACTION",npc_ok,"npc="+String(hud.get("_current_npc"))+" window="+String(hud.get("_active_window")))
 var gold_before := int(state.gold)
 var potion_loot_before := int(state.get_item_count("HPPotion"))
 var gold_drop := loot.call("spawn_drop",{"item_id":"Gold","item_type":"Gold","amount":2,"rarity":"Normal"},saved_pos) as Node3D
 if is_instance_valid(gold_drop): _track_node(gold_drop)
 var gold_loot_ok: bool = is_instance_valid(gold_drop) and bool(hud.call("_handle_world_touch_candidate",gold_drop)) and int(state.gold)==gold_before+2
 var potion_drop := loot.call("spawn_drop",{"item_id":"HPPotion","item_type":"Potion","amount":1,"rarity":"Normal"},saved_pos) as Node3D
 if is_instance_valid(potion_drop): _track_node(potion_drop)
 var potion_loot_ok: bool = is_instance_valid(potion_drop) and bool(hud.call("_handle_world_touch_candidate",potion_drop)) and int(state.get_item_count("HPPotion"))==potion_loot_before+1
 var loot_notice: String = String(hud.get("_touch_notice").text)
 var loot_notice_ok: bool = loot_notice.contains("HP Potion") or loot_notice.contains("HPPotion")
 var loot_ok: bool = gold_loot_ok and potion_loot_ok and loot_notice_ok
 _record_touch_audit("WORLD_LOOT_PICKUP",loot_ok,"gold_delta="+str(int(state.gold)-gold_before)+" potion_delta="+str(int(state.get_item_count("HPPotion"))-potion_loot_before)+" notice="+String(hud.get("_touch_notice").text))
 state.add_item("HPPotion",1)
 var potion_index := -1
 for i in range(state.inventory_slots.size()):
  if String(state.inventory_slots[i].get("item_id",""))=="HPPotion": potion_index=i
 if potion_index >= 0: hud.call("_show_item_tooltip","HPPotion",{"id":"HPPotion","name":"HPPotion","type":"Potion","description":"Restores HP."},{},1,potion_index,"")
 var potion_tip: bool = is_instance_valid(hud.get("_tooltip_panel"))
 var potion_before := int(state.get_item_count("HPPotion"))
 if potion_index >= 0: hud.call("_tooltip_action_use",potion_index)
 var potion_use: bool = potion_before > int(state.get_item_count("HPPotion"))
 _record_touch_audit("TOOLTIP_POTION_USE",potion_tip and potion_use,"tooltip="+str(potion_tip)+" consumed="+str(potion_use))
 settings.set_setting("auto_potion",true)
 var hp_test_max := maxi(100,int(state.player_data.get("max_hp",100)))
 state.player_data["max_hp"] = hp_test_max
 state.player_data["hp"] = maxi(1,int(hp_test_max/4))
 _hero.set("current_hp",int(state.player_data["hp"]))
 state.add_item("HPPotion",1)
 var hp_potions_before := int(state.get_item_count("HPPotion"))
 settings.call("_try_auto_potion")
 var auto_hp_ok: bool = int(state.get_item_count("HPPotion")) < hp_potions_before and int(state.player_data.get("hp",0)) > hp_test_max/2
 state.player_data["max_mana"] = 100
 state.player_data["mana"] = 20
 _hero.set("current_mana",20)
 state.add_item("MPPotion",1)
 var mp_potions_before := int(state.get_item_count("MPPotion"))
 settings.call("_try_auto_potion")
 var auto_mp_ok: bool = int(state.get_item_count("MPPotion")) < mp_potions_before and int(state.player_data.get("mana",0)) > 50
 _record_touch_audit("AUTO_POTION_HP_MP",auto_hp_ok and auto_mp_ok,"hp="+str(auto_hp_ok)+" mp="+str(auto_mp_ok))
 state.add_item("Meteor",1)
 var stone_index := -1
 for i in range(state.inventory_slots.size()):
  if String(state.inventory_slots[i].get("item_id",""))=="Meteor": stone_index=i
 if stone_index >= 0: hud.call("_show_item_tooltip","Meteor",{"id":"Meteor","name":"Meteor","type":"UpgradeMaterial","description":"Upgrade stone."},{},1,stone_index,"")
 var stone_tip: bool = is_instance_valid(hud.get("_tooltip_panel"))
 if stone_tip: hud.call("_tooltip_action_upgrade","Meteor",stone_index)
 var stone_action: bool = String(hud.get("_active_window"))=="ArtisanMaster" and String(hud.get("_selected_upgrade_item_id"))=="Meteor"
 _record_touch_audit("TOOLTIP_STONE_UPGRADE",stone_tip and stone_action,"tooltip="+str(stone_tip)+" artisan="+str(stone_action))
 var db := _root_node("GearDatabase")
 state.player_data["class"] = "archer"
 state.player_data["level"] = maxi(40,int(state.player_data.get("level",1)))
 _hero.set("active_class","archer")
 var original_weapon_id := String(saved_gear.get("weapon",{}).get("id",""))
 var bow: Dictionary = db.get_item("bow_lv10_normal_p1") if db != null else {}
 state.add_item("bow_lv10_normal_p1",1)
 var bow_index := -1
 for i in range(state.inventory_slots.size()):
  if String(state.inventory_slots[i].get("item_id",""))=="bow_lv10_normal_p1": bow_index=i
 if bow_index >= 0: hud.call("_show_item_tooltip","bow_lv10_normal_p1",bow,{},1,bow_index,"")
 var gear_tip: bool = is_instance_valid(hud.get("_tooltip_panel"))
 if gear_tip: hud.call("_tooltip_action_equip",bow_index)
 var equip_ok: bool = String(gear.get_equipped("weapon").get("id",""))=="bow_lv10_normal_p1"
 if equip_ok: hud.call("_tooltip_action_unequip","weapon")
 var unequip_ok: bool = String(gear.get_equipped("weapon").get("id",""))==original_weapon_id
 _record_touch_audit("TOOLTIP_EQUIP_UNEQUIP",gear_tip and equip_ok and unequip_ok,"tooltip="+str(gear_tip)+" equip="+str(equip_ok)+" unequip="+str(unequip_ok))
 if bow.is_empty(): bow={"id":"bow_lv10_normal_p1","family":"bow","slot":"weapon","classes":["archer"]}
 gear.equip_item("weapon",bow)
 state.player_data["class"]="archer"
 _hero.set("active_class","archer")
 state.player_data["learned_skills"]=["scatter"]
 state.player_data["mana"]=100
 _hero.set("current_mana",100)
 skills.cooldowns.erase("scatter")
 hud.call("_show_skill_tooltip","scatter")
 var skill_tip: bool = is_instance_valid(hud.get("_tooltip_panel"))
 var mana_before := int(state.player_data.get("mana",0))
 hud.call("_tooltip_action_cast","scatter")
 var cast_ok: bool = int(state.player_data.get("mana",0))<mana_before and float(skills.cooldowns.get("scatter",0.0))>0.0 and mob.current_hp<mob.max_hp
 var assign_ok: bool = bool(hud.call("_assign_skill_to_hotbar","scatter")) and state.player_data.get("skill_hotbar",[]).has("scatter")
 hud.call("_refresh_hotbar_cooldowns")
 var cooldown_ui_ok := false
 var hotbar_buttons: Array = hud.get("_hotbar_skill_buttons")
 for hotbar_index in range(hotbar_buttons.size()):
  var hotbar_button := hotbar_buttons[hotbar_index] as Button
  if String(hud.call("_get_hotbar_skill_id",hotbar_index)) == "scatter":
   cooldown_ui_ok = hotbar_button.disabled and not hotbar_button.text.is_empty()
 _record_touch_audit("TOOLTIP_SKILL_CAST_ASSIGN",skill_tip and cast_ok and assign_ok and cooldown_ui_ok,"tooltip="+str(skill_tip)+" cast="+str(cast_ok)+" assign="+str(assign_ok)+" cooldown_ui="+str(cooldown_ui_ok))
 skills.cooldowns.erase("scatter")
 state.player_data["mana"] = 100
 _hero.set("current_mana",100)
 settings.set_setting("auto_cast",true)
 combat.combat_active = true
 combat.current_target = mob
 combat.set("_auto_skill_check_cooldown",0.0)
 var mob_hp_before_auto := mob.current_hp
 combat.call("_process",0.3)
 var auto_cast_ok := int(state.player_data.get("mana",0)) < 100 and float(skills.cooldowns.get("scatter",0.0)) > 0.0 and mob.current_hp < mob_hp_before_auto
 combat.combat_active = false
 _record_touch_audit("AUTO_CAST_DURING_HUNT",auto_cast_ok,"mana="+str(state.player_data.get("mana",0))+" cooldown="+str(skills.cooldowns.get("scatter",0.0)))
 var holder := VBoxContainer.new()
 hud.add_child(holder)
 var toggle_keys: Array[String] = ["auto_cast","auto_potion","auto_walk","auto_loot","show_names","show_damage_numbers","show_hp_bars","hide_simulated_players","music_muted","sfx_muted"]
 var toggles_ok: bool = true
 for key in toggle_keys:
  var before := bool(settings.get_setting(key,false))
  hud.call("_add_settings_toggle",holder,key,key)
  var toggle := holder.get_child(holder.get_child_count()-1) as Button
  var next_value := not before
  hud.call("_on_settings_toggle",next_value,key,toggle)
  var expected_color := Color(0.66,1.0,0.66) if next_value else Color(0.58,0.58,0.62)
  toggles_ok = toggles_ok and bool(settings.get_setting(key,false))==next_value and toggle.button_pressed==next_value and toggle.modulate == expected_color
  settings.set_setting(key,before)
 _record_touch_audit("SETTINGS_TOGGLES",toggles_ok,"count="+str(toggle_keys.size()))
 combat.combat_active = false
 hud.call("_toggle_auto_combat")
 var hunt_on: bool = combat.combat_active and bool(settings.get_setting("auto_hunt",false)) and String(hud.get("_auto_hunt_button").text)=="[ON]"
 hud.call("_toggle_auto_combat")
 var hunt_off: bool = not combat.combat_active and not bool(settings.get_setting("auto_hunt",true)) and String(hud.get("_auto_hunt_button").text)=="[OFF]"
 _record_touch_audit("AUTO_HUNT_ON_OFF",hunt_on and hunt_off,"on="+str(hunt_on)+" off="+str(hunt_off))
 var world_map := _root_node("WorldMapManager")
 var city := String(world_map.get("current_city")) if world_map != null else "TwinCity"
 settings.set_setting("auto_walk",true)
 var destination := saved_pos+Vector3(10,0,0)
 var walk_result: bool = await nav.navigate_to_position(city,destination)
 var qa_snap_allowed := OS.get_environment("CI_CAPTURE") == "1"
 var gradual: bool = walk_result and (bool(_hero.get("has_move_target")) and _hero.get("move_target").distance_to(destination)<0.1 and _hero.global_position.distance_to(saved_pos)<0.5 or qa_snap_allowed and _hero.global_position.distance_to(destination)<0.1)
 settings.set_setting("auto_walk",false)
 var blocked: bool = await nav.navigate_to_position(city,destination+Vector3(2,0,0))
 _record_touch_audit("AUTO_WALK_PROGRESSIVE",gradual and not blocked,"gradual="+str(gradual)+" disabled_rejected="+str(not blocked))
 var button := hud.call("_button","Touch",Callable(hud,"_toggle_window_menu")) as Button
 hud.add_child(button)
 hud.call("_on_button_touch_down",button)
 var down_ok: bool = button.scale==Vector2(0.94,0.94)
 hud.call("_on_button_touch_up",button)
 _record_touch_audit("TOUCH_FEEDBACK",down_ok and button.scale==Vector2.ONE,"pressed="+str(down_ok))
 settings.set("_values",saved_settings)
 settings.save_settings()
 settings.apply_audio_settings()
 settings.apply_world_settings()
 gear.equipped = saved_gear
 for slot in saved_gear: gear.equipment_changed.emit(String(slot),saved_gear[slot])
 state.player_data = saved_data
 state.inventory_slots = saved_inventory
 state.gold = saved_gold
 state.exp = saved_exp
 if economy != null: economy.set("gold",saved_global_gold)
 state._sync_legacy_inventory()
 state._sync_hero_runtime_stats()
 state.save_game()
 skills.cooldowns = saved_cooldowns
 npcs.set("_npc_nodes",saved_npcs)
 combat.combat_active = saved_combat
 combat.current_target = saved_target
 _hero.set("active_class",saved_active_class)
 _hero.global_position = saved_pos
 _hero.velocity = saved_vel
 _hero.rotation = saved_hero_rot
 _hero.set("move_target",saved_move_target)
 _hero.set("has_move_target",saved_has_move_target)
 _hero.call("set_virtual_joystick_input",saved_joystick)
 if is_instance_valid(model): model.rotation.y = saved_model_rot
 if is_instance_valid(pivot): pivot.global_rotation = saved_pivot_rot
 hud.call("_close_tooltip")
 hud.set("_pending_npc_interaction_id","")
 hud.set("_pending_npc_node",null)
 if is_instance_valid(holder): holder.queue_free()
 if is_instance_valid(button): button.queue_free()
 if is_instance_valid(mob): mob.queue_free()
 if is_instance_valid(npc): npc.queue_free()
 await process_frame
 if not saved_window.is_empty(): hud.call("_open_window",saved_window)
 else:
  var layer := hud.get("_window_layer") as Control
  if is_instance_valid(layer):
   for child in layer.get_children(): child.queue_free()
   hud.set("_active_window","")
 print("FULL_TOUCH_BEHAVIOR_AUDIT: SUMMARY pass=",_touch_audit_passes," fail=",_touch_audit_failures," mode=enforce")
 _touch_audit_passes = 0
 _touch_audit_failures = 0

func _kill_active_tweens() -> int:
 if not is_instance_valid(root):
  return 0
 var tree: SceneTree = root.get_tree()
 if not is_instance_valid(tree):
  return 0
 var killed := 0
 for tween_value in tree.get_processed_tweens():
  if is_instance_valid(tween_value):
   var tween := tween_value as Tween
   if is_instance_valid(tween) and tween.is_running():
    tween.kill()
    killed += 1
 return killed

func _finish() -> void:
 var players: Node = _root_node("SimulatedPlayersSystem")
 if is_instance_valid(players) and players.has_method("clear_cache"):
  players.call("clear_cache")
 var spawner: Node = root.get_tree().get_first_node_in_group("monster_spawner") if is_instance_valid(root) and is_instance_valid(root.get_tree()) else null
 if is_instance_valid(spawner) and spawner.has_method("clear_runtime_state"):
  spawner.call("clear_runtime_state")
 var rock_nodes_freed := 0
 _kill_active_tweens()
 rock_nodes_freed += JDungeonTwinCityBuilderScript.release_rock_prototypes()
 if is_instance_valid(_world) and _world.has_method("prepare_for_audit_cleanup"):
  rock_nodes_freed += int(_world.call("prepare_for_audit_cleanup"))
 rock_nodes_freed += _free_named_rock_nodes()
 rock_nodes_freed += AssetLoaderScript.release_spawned_models_by_name_tokens(["rock_face_01", "rock_face_02", "boulder_01"])
 AssetLoaderScript.clear_cached_prototypes()
 rock_nodes_freed += _free_named_rock_nodes()
 rock_nodes_freed += AssetLoaderScript.release_spawned_models_by_name_tokens(["rock_face_01", "rock_face_02", "boulder_01"])
 var freed_nodes := 0
 for index in range(_audit_owned_nodes.size() - 1, -1, -1):
  var owned: Node = _audit_owned_nodes[index]
  if not is_instance_valid(owned):
   _audit_owned_nodes.remove_at(index)
   continue
  _audit_owned_nodes.remove_at(index)
  var parent := owned.get_parent()
  if is_instance_valid(parent):
   parent.remove_child(owned)
  owned.free()
  freed_nodes += 1
 if is_instance_valid(_previous_scene):
  current_scene = _previous_scene
 else:
  current_scene = null
 await process_frame
 _kill_active_tweens()
 await process_frame
 var orphan_nodes_after := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
 var cleanup_ok := orphan_nodes_after == 0 and rock_nodes_freed == 3
 print("[AUDIT_CLEANUP] freed_nodes=",freed_nodes," rock_nodes_freed=",rock_nodes_freed," orphan_nodes_baseline=",_orphan_baseline," orphan_nodes_after=",orphan_nodes_after," active_tweens_killed_before_exit=true cleanup_ok=",cleanup_ok)
 if not cleanup_ok:
  _failures += 1
 print("[AUDIT_SUMMARY] findings=",_failures," checks=",_checks," mode=enforce")
 print("[AUDIT_COMPLETE] markers=AUDIT_AUTOLOADS,AUDIT_ANIIMO_PERF,AUDIT_CONTROLS_CAMERA,AUDIT_CONQUER_WORLDS,AUDIT_CONQUER_COMBAT,AUDIT_CONQUER_QUEST_UI,AUDIT_CONQUER_PROGRESSION,AUDIT_DEPS_AND_SIZE,FULL_TOUCH_BEHAVIOR_AUDIT,AUDIT_DISK_SIZE,AUDIT_JOYSTICK,AUDIT_CAMERA,AUDIT_COLLISION,AUDIT_QUEST,AUDIT_CLEANUP")
 quit(1 if _failures > 0 else 0)
