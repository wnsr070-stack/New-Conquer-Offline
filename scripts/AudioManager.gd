extends Node
## Offline-first audio router. All fallback streams are synthesized in memory.
const SAMPLE_RATE := 22050
const CROSSFADE_SECONDS := 1.5
const SFX_POOL_SIZE := 8
const STEP_DISTANCE := 2.15

var _bgm_players: Array[AudioStreamPlayer] = []
var _active_bgm_index := -1
var _bgm_tween: Tween
var _bgm_streams: Dictionary = {}
var _sfx_streams: Dictionary = {}
var _headless_audio_enabled := false
var _sfx_pool: Array[AudioStreamPlayer] = []
var _sfx_cursor := 0
var _rng := RandomNumberGenerator.new()
var _current_bgm_name := ""
var _last_sfx_name := ""
var _last_hero_position := Vector3.ZERO
var _step_distance := 0.0
var _hero_position_ready := false
var _bound_button_ids: Dictionary = {}
var _shutdown := false

const CITY_BGM := {
	"TwinCity": "TwinCity",
	"PhoenixCastle": "PhoenixCastle",
	"ApeMountain": "ApeMountain",
	"DesertCity": "DesertCity",
	"BirdIsland": "BirdIsland"
}
const BGM_CHORDS := {
	"TwinCity": [146.83, 174.61, 220.0],
	"PhoenixCastle": [164.81, 196.0, 246.94],
	"ApeMountain": [110.0, 146.83, 174.61],
	"DesertCity": [130.81, 164.81, 196.0],
	"BirdIsland": [196.0, 246.94, 293.66],
	"Market": [174.61, 220.0, 261.63],
	"Combat": [82.41, 123.47, 164.81],
	"Boss": [55.0, 82.41, 110.0]
}
const SFX_TONES := {
	"weapon_hit": [190.0, 92.0],
	"skill_cast": [440.0, 660.0, 880.0],
	"monster_death": [180.0, 120.0, 72.0],
	"boss_death": [110.0, 165.0, 220.0, 330.0],
	"footstep": [95.0],
	"mount_up": [330.0, 440.0, 554.0],
	"mount_down": [277.0, 220.0],
	"ui_equip": [660.0, 880.0],
	"gold_pickup": [880.0, 1174.66, 1396.91],
	"chat": [520.0, 780.0],
	"settings": [440.0, 554.0],
	"ui_click": [740.0]
}

func _ready() -> void:
	_rng.randomize()
	_ensure_audio_bus("Master")
	_ensure_audio_bus("BGM")
	_ensure_audio_bus("SFX")
	for index in range(2):
		var player := AudioStreamPlayer.new()
		player.name = "BGMPlayer" + str(index + 1)
		player.bus = "BGM"
		add_child(player)
		_bgm_players.append(player)
	for index in range(SFX_POOL_SIZE):
		var player := AudioStreamPlayer.new()
		player.name = "SFXPool" + str(index + 1)
		player.bus = "SFX"
		add_child(player)
		if not player.finished.is_connected(_on_sfx_player_finished.bind(player)):
			player.finished.connect(_on_sfx_player_finished.bind(player))
		_sfx_pool.append(player)
	if not _is_headless_runtime():
		for zone in BGM_CHORDS:
			_bgm_streams[String(zone)] = _make_wave(BGM_CHORDS[zone], 5.0, 0.16, true)
	var settings := get_node_or_null("/root/GameSettings")
	if settings != null and settings.has_method("apply_audio_settings"):
		settings.apply_audio_settings()
	var combat := get_node_or_null("/root/CombatSystem")
	if combat != null:
		if combat.has_signal("damage_dealt") and not combat.damage_dealt.is_connected(_on_damage_dealt):
			combat.damage_dealt.connect(_on_damage_dealt)
		if combat.has_signal("monster_killed") and not combat.monster_killed.is_connected(_on_monster_killed):
			combat.monster_killed.connect(_on_monster_killed)
	var skills := get_node_or_null("/root/SkillSystem")
	if skills != null and skills.has_signal("skill_used") and not skills.skill_used.is_connected(_on_skill_used):
		skills.skill_used.connect(_on_skill_used)
	var mounts := get_node_or_null("/root/MountSystem")
	if mounts != null and mounts.has_signal("mount_state_changed") and not mounts.mount_state_changed.is_connected(_on_mount_state_changed):
		mounts.mount_state_changed.connect(_on_mount_state_changed)
	var loot := get_node_or_null("/root/LootDropManager")
	if loot != null and loot.has_signal("loot_collected") and not loot.loot_collected.is_connected(_on_loot_collected):
		loot.loot_collected.connect(_on_loot_collected)
	var gear := get_node_or_null("/root/GearSystem")
	if gear != null and gear.has_signal("equipment_changed") and not gear.equipment_changed.is_connected(_on_equipment_changed):
		gear.equipment_changed.connect(_on_equipment_changed)
	get_tree().node_added.connect(_on_node_added)
	_bind_existing_buttons(get_tree().root)
	set_process(true)
	if not _is_headless_runtime():
		var world := get_node_or_null("/root/WorldMapManager")
		play_bgm(String(world.current_city) if world != null else "TwinCity")
	print("PHASE5C_AUDIO_MANAGER_READY: buses=Master,BGM,SFX bgm_crossfade=1.5s generated_fallback=true")

func _is_headless_runtime() -> bool:
	return DisplayServer.get_name() == "headless" or OS.has_feature("headless")

func _process(_delta: float) -> void:
	if _is_headless_runtime():
		return
	var world := get_node_or_null("/root/WorldMapManager")
	var combat := get_node_or_null("/root/CombatSystem")
	var desired := String(world.current_city) if world != null else "TwinCity"
	if combat != null and bool(combat.combat_active):
		var target := combat.current_target as Node3D
		desired = "Combat"
		if is_instance_valid(target):
			var definition: Dictionary = target.get("definition") if target.get("definition") is Dictionary else {}
			var rank := String(definition.get("rank", definition.get("type", ""))).to_lower()
			if bool(definition.get("is_boss", false)) or rank.contains("boss") or String(target.name).to_lower().contains("boss"):
				desired = "Boss"
	if desired != _current_bgm_name:
		play_bgm(desired)
	_update_footsteps()

func play_bgm(zone_name: String) -> void:
	if _shutdown:
		return
	if _is_headless_runtime():
		_headless_audio_enabled = true
	var key := _resolve_bgm_name(zone_name)
	if key == _current_bgm_name and _active_bgm_index >= 0:
		return
	if not _bgm_streams.has(key):
		_bgm_streams[key] = _make_wave(BGM_CHORDS.TwinCity, 5.0, 0.16, true)
	var next_index := 0 if _active_bgm_index != 0 else 1
	var incoming := _bgm_players[next_index]
	var outgoing: AudioStreamPlayer = _bgm_players[_active_bgm_index] if _active_bgm_index >= 0 else null
	if _bgm_tween != null and _bgm_tween.is_running():
		_bgm_tween.kill()
	incoming.stop()
	incoming.stream = _bgm_streams[key] as AudioStream
	incoming.volume_db = -60.0
	incoming.play()
	_bgm_tween = create_tween().set_parallel(true)
	_bgm_tween.tween_property(incoming, "volume_db", 0.0, CROSSFADE_SECONDS)
	if outgoing != null and outgoing.playing:
		_bgm_tween.tween_property(outgoing, "volume_db", -60.0, CROSSFADE_SECONDS)
		_bgm_tween.finished.connect(_stop_bgm_player.bind(outgoing), CONNECT_ONE_SHOT)
	_active_bgm_index = next_index
	_current_bgm_name = key
	print("PHASE5C_BGM_CHANGED: zone=", key, " crossfade=1.5s")

func play_world_music(city_name: String) -> void:
 play_bgm(city_name)

func play_world_music(city_name: String) -> void:
 play_bgm(city_name)

func play_sfx(sfx_name: String, pitch_variance: float = 0.08) -> bool:
	if _shutdown:
		return false
	if _is_headless_runtime() and not _headless_audio_enabled:
		return false
	var key := _resolve_sfx_name(sfx_name)
	if not _sfx_streams.has(key):
		var tones: Array = SFX_TONES.get(key, SFX_TONES.ui_click)
		var duration := 0.34 if key in ["boss_death", "skill_cast"] else 0.20
		_sfx_streams[key] = _make_wave(tones, duration, 0.28, false)
	var stream := _sfx_streams[key] as AudioStreamWAV
	var player := _sfx_pool[_sfx_cursor]
	_sfx_cursor = (_sfx_cursor + 1) % _sfx_pool.size()
	if player.playing:
		player.stop()
	player.stream = stream
	player.pitch_scale = _rng.randf_range(maxf(0.5, 1.0 - pitch_variance), 1.0 + pitch_variance)
	player.play()
	_last_sfx_name = key
	return true

func _on_sfx_player_finished(player: AudioStreamPlayer) -> void:
	if is_instance_valid(player):
		player.stream = null

func _make_wave(frequencies: Array, duration: float, amplitude: float, looped: bool) -> AudioStreamWAV:
	var frames := maxi(1, int(SAMPLE_RATE * duration))
	var bytes := PackedByteArray()
	bytes.resize(frames * 2)
	for frame in range(frames):
		var time := float(frame) / float(SAMPLE_RATE)
		var sample := 0.0
		for tone in frequencies:
			sample += sin(TAU * float(tone) * time) / maxf(1.0, float(frequencies.size()))
		var envelope := 1.0
		if not looped:
			var fade_in := minf(1.0, time * 45.0)
			var fade_out := minf(1.0, (duration - time) * 10.0)
			envelope = fade_in * fade_out
		else:
			envelope = 0.78 + 0.12 * sin(TAU * time / duration)
		var value := clampf(sample * amplitude * envelope, -0.95, 0.95)
		bytes.encode_s16(frame * 2, int(value * 32767.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = SAMPLE_RATE
	stream.stereo = false
	stream.data = bytes
	if looped:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_begin = 0
		stream.loop_end = frames
	return stream

func _ensure_audio_bus(bus_name: String) -> int:
	var index := AudioServer.get_bus_index(bus_name)
	if index >= 0:
		return index
	AudioServer.add_bus()
	index = AudioServer.bus_count - 1
	AudioServer.set_bus_name(index, bus_name)
	if bus_name != "Master":
		AudioServer.set_bus_send(index, "Master")
	return index

func _resolve_bgm_name(value: String) -> String:
	var normalized := value.strip_edges().to_lower().replace(" ", "").replace("_", "")
	var aliases := {
		"twincity": "TwinCity", "phoenixcastle": "PhoenixCastle",
		"apemountain": "ApeMountain", "desertcity": "DesertCity",
		"birdisland": "BirdIsland", "market": "Market", "combat": "Combat", "battle": "Combat",
		"boss": "Boss", "bossfight": "Boss"
	}
	return String(aliases.get(normalized, "TwinCity"))

func _resolve_sfx_name(value: String) -> String:
	var key := value.strip_edges().to_lower().replace(" ", "_").replace("-", "_")
	var aliases := {
		"hit": "weapon_hit", "attack": "weapon_hit", "weapon": "weapon_hit",
		"skill": "skill_cast", "death": "monster_death", "boss": "boss_death",
		"step": "footstep", "footsteps": "footstep", "mount": "mount_up",
		"equip": "ui_equip", "unequip": "ui_equip", "gold": "gold_pickup",
		"pickup_gold": "gold_pickup", "chat_message": "chat", "setting": "settings"
	}
	key = String(aliases.get(key, key))
	return key if SFX_TONES.has(key) else "ui_click"

func _stop_bgm_player(player: AudioStreamPlayer) -> void:
	if is_instance_valid(player):
		player.stop()
		player.volume_db = 0.0

func _update_footsteps() -> void:
	var hero := _find_hero()
	if hero == null:
		_hero_position_ready = false
		return
	var position := hero.global_position
	if not _hero_position_ready:
		_last_hero_position = position
		_hero_position_ready = true
		return
	var distance := position.distance_to(_last_hero_position)
	_last_hero_position = position
	var mounts := get_node_or_null("/root/MountSystem")
	if mounts != null and bool(mounts.mounted):
		_step_distance = 0.0
		return
	var horizontal_speed := Vector2(float(hero.get("velocity").x), float(hero.get("velocity").z)).length() if hero.get("velocity") is Vector3 else 0.0
	if horizontal_speed < 0.8:
		_step_distance = 0.0
		return
	_step_distance += distance
	if _step_distance >= STEP_DISTANCE:
		_step_distance = 0.0
		play_sfx("footstep", 0.04)

func _find_hero() -> Node3D:
	var hero := get_tree().root.find_child("PlayableHero", true, false)
	if hero is Node3D:
		return hero as Node3D
	var grouped := get_tree().get_first_node_in_group("player")
	return grouped as Node3D if grouped is Node3D else null

func _on_damage_dealt(_target: Node3D, _amount: int, _critical: bool) -> void:
	play_sfx("weapon_hit")

func _on_monster_killed(monster: Node3D) -> void:
	var definition: Dictionary = monster.get("definition") if is_instance_valid(monster) and monster.get("definition") is Dictionary else {}
	var is_boss := bool(definition.get("is_boss", false)) or String(monster.name).to_lower().contains("boss") if is_instance_valid(monster) else false
	play_sfx("boss_death" if is_boss else "monster_death")

func _on_skill_used(_skill_id: String, targets_hit: int) -> void:
	if targets_hit > 0:
		play_sfx("skill_cast")

func _on_mount_state_changed(is_mounted: bool, _mount_type: String) -> void:
	play_sfx("mount_up" if is_mounted else "mount_down")

func _on_loot_collected(item_data: Dictionary) -> void:
	var item_id := String(item_data.get("item_id", ""))
	play_sfx("gold_pickup" if item_id == "Gold" else "ui_click")

func _on_equipment_changed(_slot: String, _item: Dictionary) -> void:
	play_sfx("ui_equip")

func _on_node_added(node: Node) -> void:
	if _shutdown:
		return
	if node is BaseButton:
		call_deferred("_bind_button_by_id", node.get_instance_id())

func _bind_existing_buttons(parent: Node) -> void:
	for child in parent.get_children():
		if child is BaseButton:
			_bind_button(child as BaseButton)
		_bind_existing_buttons(child)

func _bind_button_by_id(instance_id: int) -> void:
	if _shutdown:
		return
	var node := instance_from_id(instance_id) as BaseButton
	if node != null:
		_bind_button(node)

func _bind_button(button: BaseButton) -> void:
	if not is_instance_valid(button):
		return
	var id := button.get_instance_id()
	if _bound_button_ids.has(id):
		return
	_bound_button_ids[id] = true
	button.pressed.connect(_on_ui_button_pressed.bind(button))

func _on_ui_button_pressed(button: BaseButton) -> void:
	if not is_instance_valid(button):
		return
	var caption := ""
	if button is Button:
		caption = (button as Button).text
	elif button is CheckBox:
		caption = (button as CheckBox).text
	var probe := (caption + " " + String(button.get("tooltip_text"))).to_lower()
	if probe.contains("equip") or probe.contains("ارتداء") or probe.contains("خلع") or probe.contains("عتاد"):
		play_sfx("ui_equip")
	elif probe.contains("gold") or probe.contains("loot") or probe.contains("ذهب") or probe.contains("جمع"):
		play_sfx("gold_pickup")
	elif probe.contains("chat") or probe.contains("شات") or probe.contains("إرسال"):
		play_sfx("chat")
	elif probe.contains("setting") or probe.contains("إعداد"):
		play_sfx("settings")
	else:
		play_sfx("ui_click")

func get_current_bgm_name() -> String:
	return _current_bgm_name

func get_sfx_pool_size() -> int:
	return _sfx_pool.size()

func get_last_sfx_name() -> String:
	return _last_sfx_name

func get_bgm_bus_index() -> int:
	return AudioServer.get_bus_index("BGM")

func get_sfx_bus_index() -> int:
	return AudioServer.get_bus_index("SFX")

func shutdown_audio() -> void:
	if _shutdown:
		return
	_shutdown = true
	set_process(false)
	set_physics_process(false)
	if _bgm_tween != null and _bgm_tween.is_valid():
		_bgm_tween.kill()
	_bgm_tween = null
	var tree := get_tree()
	if tree != null:
		if tree.node_added.is_connected(_on_node_added):
			tree.node_added.disconnect(_on_node_added)
		for button in tree.root.find_children("*", "BaseButton", true, false):
			if not is_instance_valid(button):
				continue
			var callback := _on_ui_button_pressed.bind(button)
			if button.pressed.is_connected(callback):
				button.pressed.disconnect(callback)
	_disconnect_source_signal(get_node_or_null("/root/CombatSystem"), &"damage_dealt", Callable(self, "_on_damage_dealt"))
	_disconnect_source_signal(get_node_or_null("/root/CombatSystem"), &"monster_killed", Callable(self, "_on_monster_killed"))
	_disconnect_source_signal(get_node_or_null("/root/SkillSystem"), &"skill_used", Callable(self, "_on_skill_used"))
	_disconnect_source_signal(get_node_or_null("/root/MountSystem"), &"mount_state_changed", Callable(self, "_on_mount_state_changed"))
	_disconnect_source_signal(get_node_or_null("/root/LootDropManager"), &"loot_collected", Callable(self, "_on_loot_collected"))
	_disconnect_source_signal(get_node_or_null("/root/GearSystem"), &"equipment_changed", Callable(self, "_on_equipment_changed"))
	var players_to_release: Array[AudioStreamPlayer] = []
	players_to_release.append_array(_bgm_players.duplicate())
	players_to_release.append_array(_sfx_pool.duplicate())
	AudioServer.lock()
	for player in players_to_release:
		if not is_instance_valid(player):
			continue
		player.stop()
		player.stream = null
		var parent := player.get_parent()
		if parent != null:
			parent.remove_child(player)
		player.queue_free()
	for child in get_children().duplicate():
		if child is AudioStreamPlayer:
			var extra_player := child as AudioStreamPlayer
			if not is_instance_valid(extra_player):
				continue
			extra_player.stop()
			extra_player.stream = null
			var extra_parent := extra_player.get_parent()
			if extra_parent != null:
				extra_parent.remove_child(extra_player)
			extra_player.queue_free()
	_bgm_streams.clear()
	_sfx_streams.clear()
	_bgm_players.clear()
	_sfx_pool.clear()
	players_to_release.clear()
	AudioServer.unlock()
	_bgm_tween = null
	_active_bgm_index = -1
	_sfx_cursor = 0
	_current_bgm_name = ""
	_last_sfx_name = ""
	_bound_button_ids.clear()
	AudioServer.set_bus_mute(0, true)
	print("PHASE5C_AUDIO_SHUTDOWN_OK: players_stopped=true players_freed=true streams_released=true master_muted=true signal_bindings_disconnected=true")

func _disconnect_source_signal(source: Object, signal_name: StringName, callback: Callable) -> void:
	if source != null and is_instance_valid(source) and source.has_signal(signal_name) and source.is_connected(signal_name, callback):
		source.disconnect(signal_name, callback)

func clear_cache() -> void:
	if _bgm_tween != null and _bgm_tween.is_valid():
		_bgm_tween.kill()
	_bgm_tween = null
	AudioServer.lock()
	for player in _bgm_players.duplicate():
		if not is_instance_valid(player):
			continue
		player.stop()
		player.stream = null
		if player.get_parent() == self:
			remove_child(player)
		player.free()
	for player in _sfx_pool.duplicate():
		if not is_instance_valid(player):
			continue
		player.stop()
		player.stream = null
		if player.get_parent() == self:
			remove_child(player)
		player.free()
	for child in get_children().duplicate():
		if child is AudioStreamPlayer:
			var extra_player := child as AudioStreamPlayer
			extra_player.stop()
			extra_player.stream = null
			remove_child(extra_player)
			extra_player.free()
	_bgm_streams.clear()
	_sfx_streams.clear()
	_bgm_players.clear()
	_sfx_pool.clear()
	AudioServer.unlock()
	_bound_button_ids.clear()
	_active_bgm_index = -1
	_sfx_cursor = 0
	_current_bgm_name = ""
	_last_sfx_name = ""

func _exit_tree() -> void:
	shutdown_audio()
