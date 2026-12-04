extends SceneTree

class AuditDamageProbe extends Node3D:
	var current_hp: int = 1000

const REQUIRED_SYSTEMS: Array[String] = [
	"GameSettings", "GlobalEconomy", "GameState", "GearDatabase", "ClassSystem",
	"GearSystem", "EquipmentVisualManager", "CombatSystem", "SkillSystem",
	"ForgingSystem", "MountSystem", "QuestSystem", "NPCMerchantSystem",
	"LootDropManager", "WorldNavigationSystem", "WorldMapManager",
	"AuraAndVFXManager", "AudioManager", "SimulatedPlayersSystem", "ItemUseSystem"
]
const REQUIRED_RESOURCES: Array[String] = [
	"res://scenes/BootScene.tscn",
	"res://scenes/TwinCity.tscn",
	"res://scenes/MobileHUD.tscn"
]
var _failures: Array[String] = []
var _missing_resources: Array[String] = []
var _boot_ok: bool = false
var _city_ok: bool = false
var _systems_linked: int = 0
var _pros: Array[String] = []
var _cons: Array[String] = []

func _initialize() -> void:
	call_deferred("_run_verification")

func _run_verification() -> void:
	print("[APK_VERIFY_BEGIN] mode=actual_exported_apk")
	_check_packed_resources()
	await _boot_and_check_city()
	_check_systems_and_data_flow()
	var missing_count := _missing_resources.size()
	var pass_all := _failures.is_empty() and missing_count == 0 and _systems_linked == 20 and _boot_ok and _city_ok
	print("[APK_VERIFY_PACK] systems_linked=", _systems_linked, "/20 main_scene_boot=", _boot_ok, " twin_city_boot=", _city_ok, " missing_packed_resources=", missing_count)
	if pass_all:
		_pros = ["20_autoloads_loaded", "cross_system_data_exchange", "boot_scene_loaded", "twin_city_loaded", "hero_camera_mobile_hud", "monster_spawner", "npc_registry"]
	else:
		_cons.append_array(_failures)
		if missing_count > 0:
			_cons.append("missing_resources=" + str(_missing_resources))
		if _systems_linked != 20:
			_cons.append("systems_linked=" + str(_systems_linked) + "/20")
		if not _boot_ok:
			_cons.append("main_scene_boot_failed")
		if not _city_ok:
			_cons.append("twin_city_runtime_incomplete")
	print("[APK_PROS_CONS] pros=", _pros, " cons=", _cons, " status=", ("PASS" if pass_all else "FAIL"))
	_cleanup_and_quit(0 if pass_all else 1)

func _check_packed_resources() -> void:
	for path in REQUIRED_RESOURCES:
		if not ResourceLoader.exists(path):
			_missing_resources.append(path + " (not indexed)")
			continue
		var resource: Resource = load(path)
		if resource == null:
			_missing_resources.append(path + " (load returned null)")
	for path in REQUIRED_RESOURCES:
		var packed: PackedScene = load(path) as PackedScene
		if packed == null and not _missing_resources.has(path):
			_missing_resources.append(path + " (not a PackedScene)")
	if _missing_resources.is_empty():
		_pros.append("required_packed_scenes_resolve")

func _root_system(system_name: String) -> Node:
	return root.get_node_or_null(NodePath("/root/" + system_name))

func _check_systems_and_data_flow() -> void:
	var systems: Dictionary = {}
	for system_name in REQUIRED_SYSTEMS:
		var node: Node = _root_system(system_name)
		if node != null:
			systems[system_name] = node
		else:
			_failures.append("autoload_missing:" + system_name)
	_systems_linked = systems.size()
	if _systems_linked != 20:
		return
	var state: Node = systems["GameState"]
	var gear: Node = systems["GearSystem"]
	var combat: Node = systems["CombatSystem"]
	var skills: Node = systems["SkillSystem"]
	var quests: Node = systems["QuestSystem"]
	var merchants: Node = systems["NPCMerchantSystem"]
	var world_map: Node = systems["WorldMapManager"]
	var item_use: Node = systems["ItemUseSystem"]
	var data_flow_ok := true
	if not gear.has_method("add_item") or not gear.has_method("get_item_count") or not gear.has_method("remove_item"):
		data_flow_ok = false
	else:
		data_flow_ok = bool(gear.call("add_item", "HPPotion", 2)) and int(gear.call("get_item_count", "HPPotion")) == 2
	if not combat.has_method("_gear_bonuses"):
		data_flow_ok = false
	else:
		var bonuses: Variant = combat.call("_gear_bonuses")
		data_flow_ok = data_flow_ok and bonuses is Dictionary and bonuses.has("attack")
	var probe := AuditDamageProbe.new()
	if combat.has_method("apply_incoming_damage"):
		var old_hp: int = int(state.get("player_data").get("hp", 100))
		var applied: int = int(combat.call("apply_incoming_damage", probe, 1))
		state.get("player_data")["hp"] = old_hp
		data_flow_ok = data_flow_ok and applied >= 1 and probe.current_hp < 1000
	else:
		data_flow_ok = false
	probe.free()
	var hero: Node3D = _find_player()
	if skills.has_method("get_available_skills") and hero != null:
		var available: Variant = skills.call("get_available_skills", hero)
		data_flow_ok = data_flow_ok and available is Array
	else:
		data_flow_ok = false
	if quests.has_method("get_quest_catalog"):
		var catalog: Variant = quests.call("get_quest_catalog")
		data_flow_ok = data_flow_ok and catalog is Array and not catalog.is_empty()
	else:
		data_flow_ok = false
	if merchants.has_method("get_shop_inventory"):
		var stock: Variant = merchants.call("get_shop_inventory", "Pharmacist")
		data_flow_ok = data_flow_ok and stock is Array and not stock.is_empty()
	else:
		data_flow_ok = false
	if world_map.has_method("get_city_center"):
		var center: Variant = world_map.call("get_city_center", "TwinCity")
		data_flow_ok = data_flow_ok and center is Vector3
	else:
		data_flow_ok = false
	if item_use.has_method("use_item"):
		var before_hp: int = int(state.get("player_data").get("hp", 100))
		state.get("player_data")["hp"] = 1
		var used: bool = bool(item_use.call("use_item", "HPPotion"))
		var after_hp: int = int(state.get("player_data").get("hp", 0))
		state.get("player_data")["hp"] = before_hp
		data_flow_ok = data_flow_ok and used and after_hp > 1
	else:
		data_flow_ok = false
	if gear.has_method("remove_item"):
		gear.call("remove_item", "HPPotion", int(gear.call("get_item_count", "HPPotion")))
	if data_flow_ok:
		_pros.append("cross_system_data_exchange")
	else:
		_failures.append("system_dependency_data_exchange_failed")

func _find_player() -> Node3D:
	var players: Array[Node] = root.find_children("*", "Node3D", true, false)
	for candidate in players:
		if candidate.is_in_group("player") and candidate is Node3D:
			return candidate as Node3D
	return null

func _find_named(parent: Node, wanted: String) -> Node:
	if parent == null:
		return null
	if String(parent.name) == wanted:
		return parent
	return parent.find_child(wanted, true, false)

func _boot_and_check_city() -> void:
	var boot_scene: PackedScene = load("res://scenes/BootScene.tscn") as PackedScene
	if boot_scene == null:
		_failures.append("boot_scene_unavailable")
		return
	var boot: Node = boot_scene.instantiate()
	if boot == null:
		_failures.append("boot_scene_instantiate_failed")
		return
	root.add_child(boot)
	current_scene = boot
	await process_frame
	_boot_ok = _find_named(boot, "StatusLabel") != null and _find_named(boot, "ProgressBar") != null
	for frame_index in range(1200):
		if current_scene != null and String(current_scene.name) == "TwinCity":
			break
		await process_frame
	var city: Node3D = current_scene as Node3D if current_scene != null and String(current_scene.name) == "TwinCity" else null
	if city == null:
		var city_scene: PackedScene = load("res://scenes/TwinCity.tscn") as PackedScene
		if city_scene != null:
			city = city_scene.instantiate() as Node3D
			if city != null:
				root.add_child(city)
				current_scene = city
				_boot_ok = false
	if city == null:
		_failures.append("twin_city_instantiate_failed")
		return
	for frame_index in range(1800):
		var ready_value: Variant = city.get("is_world_ready") if _has_property(city, "is_world_ready") else false
		if bool(ready_value) and _find_player() != null:
			break
		await process_frame
	if _find_named(city, "MobileHUD") == null and city.has_method("_install_mobile_hud"):
		city.call("_install_mobile_hud")
		await process_frame
		await process_frame
	var hero: Node3D = _find_player()
	var cameras: Array[Node] = city.find_children("*", "Camera3D", true, false)
	var active_camera := false
	for camera_node in cameras:
		var camera := camera_node as Camera3D
		if camera != null and camera.current:
			active_camera = true
			break
	var hud: Node = _find_named(city, "MobileHUD")
	var spawner: Node = _find_named(city, "MonsterSpawner")
	var world_ready := bool(city.get("is_world_ready")) if _has_property(city, "is_world_ready") else false
	var active_monsters := 0
	if world_ready and hero != null and spawner != null and spawner.has_method("update_active_monsters"):
		var original_pos := hero.global_position
		var spawn_points: Variant = spawner.get("spawn_points")
		var nearest_spawn: Node3D = null
		var nearest_distance := INF
		if spawn_points is Array:
			for spawn_point in spawn_points:
				if spawn_point is Node3D and is_instance_valid(spawn_point):
					var distance := original_pos.distance_to(spawn_point.global_position)
					if distance < nearest_distance:
						nearest_distance = distance
						nearest_spawn = spawn_point
		if nearest_spawn != null:
			hero.global_position = nearest_spawn.global_position + Vector3(5, 0, 5)
			spawner.call("update_active_monsters", hero.global_position)
			for frame_index in range(15):
				await process_frame
			if spawner.has_method("get_spawn_summary"):
				active_monsters = int(spawner.call("get_spawn_summary").get("active_monsters", 0))
			hero.global_position = original_pos
	var npc_nodes: Array[Node] = city.find_children("*", "Node3D", true, false)
	var npc_count := 0
	for npc in npc_nodes:
		if npc.has_meta("npc_id"):
			npc_count += 1
	_city_ok = hero != null and active_camera and hud != null and active_monsters > 0 and npc_count > 0
	if not _boot_ok:
		_failures.append("main_scene_boot_or_transition_failed")
	if hero == null:
		_failures.append("twin_city_hero_missing")
	if not active_camera:
		_failures.append("twin_city_camera_missing")
	if hud == null:
		_failures.append("mobile_hud_missing")
	if active_monsters <= 0:
		_failures.append("active_monsters_missing")
	if npc_count <= 0:
		_failures.append("npc_registry_empty")
	if _city_ok:
		_pros.append("twin_city_runtime_content_verified")

func _has_property(object: Object, property_name: String) -> bool:
	if object == null:
		return false
	for property_info in object.get_property_list():
		if String(property_info.name) == property_name:
			return true
	return false

func _cleanup_and_quit(exit_code: int) -> void:
	var loot_manager := root.get_node_or_null("LootDropManager")
	if loot_manager != null and loot_manager.has_method("clear_cache"):
		loot_manager.call("clear_cache")
	var city := current_scene
	if city != null and is_instance_valid(city) and not city.is_queued_for_deletion():
		city.queue_free()
	current_scene = null
	for child in root.get_children():
		if child is Node and not REQUIRED_SYSTEMS.has(String(child.name)):
			if is_instance_valid(child) and not child.is_queued_for_deletion():
				child.queue_free()
	await process_frame
	await process_frame
	print("[APK_VERIFY_CLEANUP] scene_nodes_freed=true")
	quit(exit_code)
