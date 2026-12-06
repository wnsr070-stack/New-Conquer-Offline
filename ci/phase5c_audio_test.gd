extends SceneTree

const AssetLoaderScript = preload("res://scripts/AssetLoader.gd")
var _audio_manager: Node = null
var _game_settings: Node = null

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	_audio_manager = root.get_node_or_null("AudioManager")
	var audio := _audio_manager
	if audio == null:
		await _fail("audio_manager_autoload_missing")
		return
	for bus_name in ["Master", "BGM", "SFX"]:
		if AudioServer.get_bus_index(bus_name) < 0:
			await _fail("audio_bus_missing:" + bus_name)
			return
	audio.set_process(false)
	if audio.get_sfx_pool_size() != 8:
		await _fail("sfx_pool_size_invalid")
		return
	for zone in ["TwinCity", "PhoenixCastle", "ApeMountain", "DesertCity", "BirdIsland", "Combat", "Boss"]:
		audio.play_bgm(zone)
		await process_frame
		if audio.get_current_bgm_name() != zone:
			await _fail("bgm_zone_not_selected:" + zone)
			return
	if not audio.play_sfx("weapon_hit") or audio.get_last_sfx_name() != "weapon_hit":
		await _fail("weapon_sfx_failed")
		return
	if not audio.play_sfx("skill_cast") or audio.get_last_sfx_name() != "skill_cast":
		await _fail("skill_sfx_failed")
		return
	_game_settings = root.get_node_or_null("GameSettings")
	var settings := _game_settings
	if settings == null:
		await _fail("game_settings_missing")
		return
	settings.set_setting("music_muted", true)
	settings.set_setting("sfx_muted", true)
	if not AudioServer.is_bus_mute(audio.get_bgm_bus_index()):
		await _fail("bgm_mute_not_applied")
		return
	if not AudioServer.is_bus_mute(audio.get_sfx_bus_index()):
		await _fail("sfx_mute_not_applied")
		return
	settings.set_setting("music_muted", false)
	settings.set_setting("sfx_muted", false)
	if AudioServer.is_bus_mute(audio.get_bgm_bus_index()) or AudioServer.is_bus_mute(audio.get_sfx_bus_index()):
		await _fail("audio_unmute_not_applied")
		return
	audio.set_process(false)
	print("PHASE5C_AUDIO_PASS=true bgm=true sfx=true mute=true pool=8 buses=Master,BGM,SFX")
	await _finish_with_cleanup(0)

func _fail(reason: String) -> void:
	push_error("PHASE5C_AUDIO_FAIL: " + reason)
	await _finish_with_cleanup(1)

func _finish_with_cleanup(exit_code: int) -> void:
	var manager_to_shutdown: Node = _audio_manager
	_audio_manager = null
	_game_settings = null
	if manager_to_shutdown == null:
		manager_to_shutdown = root.get_node_or_null("AudioManager")
	if manager_to_shutdown != null and manager_to_shutdown.has_method("shutdown_audio"):
		manager_to_shutdown.call("shutdown_audio")
	manager_to_shutdown = null
	AssetLoaderScript.clear_cached_prototypes()
	await _free_root_children()
	for frame in range(3):
		await process_frame
	print("PHASE5C_AUDIO_EXIT_SETTLE_OK: process_frames=3")
	quit(exit_code)

func _clear_autoload_runtime_references() -> void:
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
		if is_instance_valid(node):
			node.set_process(false)
			node.set_physics_process(false)
			if node is Timer:
				(node as Timer).stop()
			elif node is AudioStreamPlayer:
				(node as AudioStreamPlayer).stop()

func _free_root_children() -> void:
	current_scene = null
	_clear_autoload_runtime_references()
	_stop_all_root_processing()
	var root_node := root
	for i in range(root_node.get_child_count() - 1, -1, -1):
		var child := root_node.get_child(i)
		if ProjectSettings.has_setting("autoload/" + child.name):
			continue
		child.queue_free()
	await process_frame
	await process_frame
	await process_frame
