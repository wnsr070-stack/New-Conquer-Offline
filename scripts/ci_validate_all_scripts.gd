extends SceneTree

var failures: Array[String] = []
var checked: int = 0
const EXCLUDED_GENERATED_DIRS := [".git", ".godot", ".cache", ".venv"]
const ASSET_LOADER_SCRIPT := preload("res://scripts/AssetLoader.gd")

func _initialize() -> void:
	call_deferred("_validate_all_scripts")

func _validate_all_scripts() -> void:
	var scan_ok := _scan_directory("res://")
	if scan_ok and failures.is_empty():
		print("GODOT_GDSCRIPT_SYNTAX_GATE_PASS=true checked=", checked, " scope=res://")
		_finish_with_cleanup(0)
		return
	for failure in failures:
		push_error("GODOT_GDSCRIPT_SYNTAX_GATE_FAIL: " + failure)
	_finish_with_cleanup(1)

func _scan_directory(directory_path: String) -> bool:
	var directory := DirAccess.open(directory_path)
	if directory == null:
		failures.append("Cannot open project directory: " + directory_path)
		return false
	directory.list_dir_begin()
	var entry := directory.get_next()
	while not entry.is_empty():
		if entry == "." or entry == "..":
			entry = directory.get_next()
			continue
		var path := directory_path.path_join(entry)
		if directory.current_is_dir():
			if entry in EXCLUDED_GENERATED_DIRS:
				entry = directory.get_next()
				continue
			if not _scan_directory(path):
				directory.list_dir_end()
				return false
		elif entry.get_extension().to_lower() == "gd":
			checked += 1
			var loaded: Variant = load(path)
			if not (loaded is GDScript):
				failures.append("load(path) did not return GDScript: " + path)
				directory.list_dir_end()
				return false
			var script := loaded as GDScript
			if not script.can_instantiate():
				failures.append("GDScript cannot instantiate: " + path)
				directory.list_dir_end()
				return false
			print("GODOT_GDSCRIPT_SYNTAX_OK: ", path)
			script = null
			loaded = null
		entry = directory.get_next()
	directory.list_dir_end()
	return true

func _finish_with_cleanup(exit_code: int) -> void:
	_clear_autoload_runtime_references()
	ASSET_LOADER_SCRIPT.clear_cached_prototypes()
	await _free_root_children()
	failures.clear()
	checked = 0
	for frame in range(4):
		await process_frame
	print("GODOT_SYNTAX_GATE_AUDIO_SETTLE_OK: process_frames=4")
	quit(exit_code)

func _clear_autoload_runtime_references() -> void:
	var audio_manager: Node = root.get_node_or_null("AudioManager")
	if audio_manager != null and is_instance_valid(audio_manager) and audio_manager.has_method("shutdown_audio"):
		audio_manager.call("shutdown_audio")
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

func _free_root_children() -> void:
	var children: Array[Node] = root.get_children()
	children.reverse()
	for child in children:
		if not is_instance_valid(child) or ProjectSettings.has_setting("autoload/" + child.name):
			continue
		child.queue_free()
	children.clear()
