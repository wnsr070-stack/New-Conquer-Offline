extends SceneTree

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var audio := root.get_node_or_null("AudioManager")
	if audio == null:
		_fail("audio_manager_autoload_missing")
		return
	for bus_name in ["Master", "BGM", "SFX"]:
		if AudioServer.get_bus_index(bus_name) < 0:
			_fail("audio_bus_missing:" + bus_name)
			return
	audio.set_process(false)
	if audio.get_sfx_pool_size() != 8:
		_fail("sfx_pool_size_invalid")
		return
	for zone in ["TwinCity", "PhoenixCastle", "ApeMountain", "DesertCity", "BirdIsland", "Combat", "Boss"]:
		audio.play_bgm(zone)
		await process_frame
		if audio.get_current_bgm_name() != zone:
			_fail("bgm_zone_not_selected:" + zone)
			return
	if not audio.play_sfx("weapon_hit") or audio.get_last_sfx_name() != "weapon_hit":
		_fail("weapon_sfx_failed")
		return
	if not audio.play_sfx("skill_cast") or audio.get_last_sfx_name() != "skill_cast":
		_fail("skill_sfx_failed")
		return
	var settings := root.get_node_or_null("GameSettings")
	if settings == null:
		_fail("game_settings_missing")
		return
	settings.set_setting("music_muted", true)
	settings.set_setting("sfx_muted", true)
	if not AudioServer.is_bus_mute(audio.get_bgm_bus_index()):
		_fail("bgm_mute_not_applied")
		return
	if not AudioServer.is_bus_mute(audio.get_sfx_bus_index()):
		_fail("sfx_mute_not_applied")
		return
	settings.set_setting("music_muted", false)
	settings.set_setting("sfx_muted", false)
	if AudioServer.is_bus_mute(audio.get_bgm_bus_index()) or AudioServer.is_bus_mute(audio.get_sfx_bus_index()):
		_fail("audio_unmute_not_applied")
		return
	audio.set_process(false)
	print("PHASE5C_AUDIO_PASS=true bgm=true sfx=true mute=true pool=8 buses=Master,BGM,SFX")
	_finish_with_cleanup(0)

func _fail(reason: String) -> void:
	push_error("PHASE5C_AUDIO_FAIL: " + reason)
	_finish_with_cleanup(1)

func _finish_with_cleanup(exit_code: int) -> void:
	await _free_root_children()
	quit(exit_code)

func _clear_autoload_runtime_references() -> void:
	var simulated := root.get_node_or_null("SimulatedPlayersSystem")
	if simulated != null:
		simulated.set_process(false)
		simulated.set_physics_process(false)
		var actors: Variant = simulated.get("_active_actors")
		if actors is Dictionary:
			for actor in actors.values():
				if is_instance_valid(actor) and actor is Node:
					var actor_parent: Node = actor.get_parent()
					if is_instance_valid(actor_parent):
						actor_parent.remove_child(actor)
					actor.free()
			actors.clear()
		for property_name in ["_roster", "_chat_history", "_mount_scenes"]:
			var value: Variant = simulated.get(property_name)
			if value is Array or value is Dictionary:
				value.clear()
		simulated.set("_hero_scene", null)
		simulated.set("_scene_root", null)
	var audio := root.get_node_or_null("AudioManager")
	if audio != null:
		audio.set_process(false)
		audio.set_physics_process(false)
		var tween: Variant = audio.get("_bgm_tween")
		if tween is Tween and tween.is_valid():
			tween.kill()
		for property_name in ["_bgm_players", "_sfx_pool"]:
			var players: Variant = audio.get(property_name)
			if players is Array:
				for player in players:
					if is_instance_valid(player) and player is AudioStreamPlayer:
						player.stop()
				players.clear()
		for property_name in ["_bgm_streams", "_bound_button_ids"]:
			var value: Variant = audio.get(property_name)
			if value is Dictionary:
				value.clear()
		audio.set("_bgm_tween", null)
	var loot := root.get_node_or_null("LootDropManager")
	if loot != null and loot.has_method("clear_cache"):
		loot.call("clear_cache")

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
		root_node.remove_child(child)
		child.free()
	await process_frame
	await process_frame
