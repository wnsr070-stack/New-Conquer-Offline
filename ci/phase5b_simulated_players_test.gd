extends SceneTree

const SimulatedPlayers = preload("res://scripts/SimulatedPlayersSystem.gd")

var chat_events: Array[Dictionary] = []
var _created_system: Variant = null

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var system: Node = root.get_node_or_null("SimulatedPlayersSystem")
	if system == null:
		var created_instance: Variant = SimulatedPlayers.new()
		if created_instance is Object and not (created_instance is RefCounted):
			_created_system = created_instance
			system = created_instance as Node
			root.add_child(system)
		await process_frame
	if system == null:
		_fail("simulated_players_autoload_missing")
		return
	var source := FileAccess.get_file_as_string("res://scripts/SimulatedPlayersSystem.gd")
	for forbidden in ["/root/CombatSystem", "/root/SkillSystem", "/root/LootDropManager", "apply_skill_damage(", "perform_attack(", ".add_exp(", ".add_gold(", ".add_item("]:
		if source.contains(String(forbidden)):
			_fail("simulated_combat_must_remain_visual_only: " + String(forbidden))
			return
	var report: Dictionary = system.validate_phase5b_contract()
	if not bool(report.get("ok", false)):
		_fail("contract_validation: " + str(report))
		return
	var summary: Dictionary = system.get_population_summary()
	var selected: Array = system.select_active_entries("TwinCity", Vector3(0.0, 0.0, -49.0))
	if selected.size() > 30:
		_fail("active_player_cap_exceeded")
		return
	var visible_hunters := 0
	for selected_entry in selected:
		if bool(selected_entry.get("hunter", false)):
			visible_hunters += 1
	if visible_hunters != 4:
		_fail("nearby_hunter_visibility_not_guaranteed")
		return
	var counts: Dictionary = summary.get("counts", {})
	if int(summary.get("total", 0)) != 85:
		_fail("expected_85_total_players")
		return
	if int(counts.get("TwinCity", 0)) != 30:
		_fail("twin_city_population_not_30")
		return
	var hub_mounts := 0
	var hub_high_plus := 0
	for roster_entry in system._roster:
		if String(roster_entry.get("city", "")) == "TwinCity" and String(roster_entry.get("role", "")) == "hub":
			if bool(roster_entry.get("mounted", false)):
				hub_mounts += 1
			if int(roster_entry.get("plus_level", 0)) >= 9:
				hub_high_plus += 1
	if hub_mounts < 4 or hub_high_plus != 15:
		_fail("twin_city_hub_aura_mount_showcase_invalid")
		return
	for city in ["PhoenixCastle", "ApeMountain", "DesertCity", "BirdIsland"]:
		if int(counts.get(city, 0)) != 10:
			_fail("subcity_population_not_10: " + city)
			return
	if int(counts.get("Wilderness", 0)) != 15:
		_fail("wilderness_hunters_not_15")
		return
	if int(summary.get("active_cap", 0)) != 30 or float(summary.get("radius_m", 0.0)) != 55.0:
		_fail("proximity_or_active_cap_invalid")
		return
	if not system.simulated_chat_message.is_connected(_on_chat_message):
		system.simulated_chat_message.connect(_on_chat_message)
	var chat_record: Dictionary = system.post_simulated_chat_message("trade")
	if String(chat_record.get("channel", "")) != "trade" or String(chat_record.get("message", "")).is_empty():
		_fail("trade_chat_feed_not_updated")
		return
	if chat_events.size() != 1:
		_fail("chat_signal_not_emitted")
		return
	var target: Vector3 = system.make_wander_target(Vector3.ZERO, 5.0)
	if target.length() <= 0.01:
		_fail("city_movement_target_not_generated")
		return
	var moved: Vector3 = system.step_towards(Vector3.ZERO, Vector3(5.0, 0.0, 0.0), 2.0, 1.0)
	if moved.x <= 0.0 or moved.x > 2.01:
		_fail("movement_step_not_applied")
		return
	var recent: String = system.get_recent_chat_text(4)
	if recent.is_empty() or not recent.contains("trade"):
		_fail("chat_history_not_updated")
		return
	print("PHASE5B_SIMULATED_PLAYERS_PASS=true total=85 twin_city=30 subcities=40 wilderness=15 active_cap=30 activation=55m hunters_visible=4 movement=true chat=true visual_only_combat=true")
	_finish_with_cleanup(0)

func _on_chat_message(channel: String, speaker: String, message: String) -> void:
	chat_events.append({"channel": channel, "speaker": speaker, "message": message})

func _fail(reason: String) -> void:
	push_error("PHASE5B_SIMULATED_PLAYERS_FAIL: " + reason)
	_finish_with_cleanup(1)

func _finish_with_cleanup(exit_code: int) -> void:
	_clear_autoload_runtime_references()
	if is_instance_valid(_created_system) and _created_system is Object and not (_created_system is RefCounted):
		var created_node := _created_system as Node
		if created_node.get_parent() == root:
			root.remove_child(created_node)
		created_node.free()
	_created_system = null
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
