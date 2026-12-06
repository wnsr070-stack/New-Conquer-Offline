extends Node3D
class_name MonsterActor
const AssetLoaderScript = preload("res://scripts/AssetLoader.gd")
# Step 3 visual proof uses the measured 5.0m World Boss runtime height.

signal respawned(actor: MonsterActor)

const NORMAL_MIN_HEIGHT := 1.6
const NORMAL_MAX_HEIGHT := 2.2
const KING_SCALE := 1.3
const BOSS_SCALE := 2.5

var definition: Dictionary = {}
var is_king := false
var is_boss := false
var current_hp := 1
var max_hp := 1
var rest_secs := 5.0
var camp_center := Vector3.ZERO
var camp_half_extent := Vector2(20.0, 20.0)
var ground_y := 0.0
var move_speed := 1.6
var animation_mode := "procedural"
var embedded_idle_clip := ""
var embedded_walk_clip := ""
var embedded_attack_clip := ""
var embedded_hit_clip := ""
var embedded_death_clip := ""

var _target := Vector3.ZERO
var _dead := false
var _model: Node3D
var _animation_player: AnimationPlayer
var _respawn_timer: Timer
var _nameplate: Label3D
var _health_bar_viewport: SubViewport
var _health_bar: ProgressBar
var _health_bar_sprite: Sprite3D
var _boss_aura: OmniLight3D
var _rng := RandomNumberGenerator.new()
var _procedural_clock := 0.0
var _model_rest_position := Vector3.ZERO
var _model_rest_scale := Vector3.ONE
var _death_tween: Tween
var _model_height := 1.8
var empty_mesh_nodes_removed := 0
var _sleeping := false
var _attack_cooldown := 0.0
var aggro_radius := 14.0
var attack_range := 2.4

func configure(data: Dictionary, model_path: String, king: bool, boss: bool, center: Vector3, cached_scene: PackedScene = null) -> bool:
	definition = data.duplicate(true)
	is_king = king
	is_boss = boss
	camp_center = center
	ground_y = center.y
	max_hp = int(definition.get("hp", 1))
	current_hp = max_hp
	rest_secs = maxf(0.1, float(definition.get("rest_secs", 5.0)))
	_rng.randomize()

	var packed := cached_scene
	if packed == null:
		if not ResourceLoader.exists(model_path):
			push_error("MonsterActor: Phase 3B GLB missing: " + model_path)
			return false
		packed = load(model_path) as PackedScene
	if packed == null:
		push_error("MonsterActor: GLB PackedScene failed: " + model_path)
		return false
	_model = packed.instantiate() as Node3D
	if _model == null:
		push_error("MonsterActor: GLB root is not Node3D: " + model_path)
		return false
	empty_mesh_nodes_removed = _prune_empty_mesh_instances(_model)
	if empty_mesh_nodes_removed > 0:
		print("PHASE4B_EMPTY_GLTF_MESH_NODES_PRUNED: model=", definition.get("id", ""), " count=", empty_mesh_nodes_removed)
	_stamp_owdb_chunk(_model,24.0)
	add_child(_model)

	_model_height = _target_height(String(definition.get("id", "")))
	if is_king:
		_model_height *= KING_SCALE
	elif is_boss:
		_model_height *= BOSS_SCALE
	var fit_factor: float = AssetLoaderScript.fit_height(_model, _model_height)
	if fit_factor <= 0.0:
		push_error("MonsterActor: could not normalize model height: " + model_path)
		return false
	_model_rest_position = _model.position
	_model_rest_scale = _model.scale

	_animation_player = _find_animation_player(_model)
	if _animation_player != null:
		embedded_idle_clip = _find_clip(["idle", "animation_idle"])
		embedded_walk_clip = _find_clip(["walk", "walking", "animation_walk"])
		embedded_attack_clip = _find_clip(["attack", "attack_01", "bite"])
		embedded_hit_clip = _find_clip(["hit", "hurt", "damage"])
		embedded_death_clip = _find_clip(["death", "die", "dead"])
	if _animation_player != null and not embedded_idle_clip.is_empty() and not embedded_walk_clip.is_empty():
		animation_mode = "embedded"
		_animation_player.play(embedded_idle_clip)
	else:
		animation_mode = "procedural"
		if _animation_player != null:
			_animation_player.stop()

	_build_nameplate()
	_build_health_bar()
	if is_boss:
		_boss_aura = OmniLight3D.new()
		_boss_aura.name = "WorldBossAura"
		_boss_aura.light_color = Color(0.25, 0.72, 1.0, 1.0) if String(definition.get("boss_tier","")) == "reborn" else Color(1.0, 0.48, 0.12, 1.0)
		_boss_aura.light_energy = 1.35
		_boss_aura.omni_range = 5.5
		_boss_aura.position = Vector3(0.0, 1.4, 0.0)
		add_child(_boss_aura)
	_respawn_timer = Timer.new()
	_respawn_timer.name = "AutoRespawn"
	_respawn_timer.one_shot = true
	_respawn_timer.timeout.connect(_on_respawn_timeout)
	add_child(_respawn_timer)
	_target = _random_camp_point()
	global_position = camp_center
	_play_idle()
	return true

func _stamp_owdb_chunk(node: Node,size_m: float) -> void:
	if node is Node3D:
		var spatial := node as Node3D
		spatial.set_meta("_owd_last_scale",spatial.scale)
		spatial.set_meta("_owd_last_size",size_m)
	for child in node.get_children():
		_stamp_owdb_chunk(child,size_m)

func _prune_empty_mesh_instances(root: Node) -> int:
	var removed := 0
	for child in root.get_children():
		if child is MeshInstance3D and (child as MeshInstance3D).mesh == null:
			root.remove_child(child)
			child.free()
			removed += 1
		else:
			removed += _prune_empty_mesh_instances(child)
	return removed

func _target_height(monster_id: String) -> float:
	var normal_ids := ["Pheasant","Turtledove","Robin","Apparition","Bandit","Ratling","Macaque","Giant Ape","Thunder Ape","Snakeman","Sand Monster","Hill Monster","Blade Ghost","Birdman","HawKing","Senior Birdman"]
	var index := normal_ids.find(monster_id)
	if index >= 0:
		return lerpf(NORMAL_MIN_HEIGHT, NORMAL_MAX_HEIGHT, float(index) / float(normal_ids.size() - 1))
	return 2.0

func _find_animation_player(root: Node) -> AnimationPlayer:
	if root is AnimationPlayer:
		return root as AnimationPlayer
	for child in root.get_children():
		var found := _find_animation_player(child)
		if found != null:
			return found
	return null

func _find_clip(aliases: Array[String]) -> String:
	if _animation_player == null:
		return ""
	for clip in _animation_player.get_animation_list():
		var clip_name := String(clip).get_slice("/", String(clip).get_slice_count("/") - 1)
		var normalized := clip_name.to_lower().replace("_", "").replace("-", "").replace(" ", "")
		for alias in aliases:
			var wanted := alias.to_lower().replace("_", "").replace("-", "").replace(" ", "")
			if normalized == wanted:
				return String(clip)
	return ""

func has_idle_walk() -> bool:
	return animation_mode == "embedded" or animation_mode == "procedural"

func _build_nameplate() -> void:
	_nameplate = Label3D.new()
	_nameplate.name = "MonsterNameplate"
	_nameplate.set_meta("game_settings_role", "name")
	var level := int(definition.get("level", 1))
	var display_name := String(definition.get("id", "Monster"))
	if is_king:
		display_name = "King " + display_name
	_nameplate.text = "[Lv.%d] %s" % [level, display_name]
	_nameplate.font = ThemeDB.fallback_font
	_nameplate.font_size = 48
	_nameplate.pixel_size = 0.008
	_nameplate.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_nameplate.no_depth_test = true
	_nameplate.outline_size = 8
	_nameplate.outline_modulate = Color(0.04, 0.035, 0.025, 1.0)
	if is_boss:
		_nameplate.modulate = Color(1.0, 0.72, 0.12, 1.0)
	elif is_king:
		_nameplate.modulate = Color(1.0, 0.9, 0.12, 1.0)
	else:
		_nameplate.modulate = Color.WHITE
	_nameplate.position.y = maxf(0.35, _model_height * 1.12)
	_nameplate.position.y += 0.18
	assert(_nameplate.billboard == BaseMaterial3D.BILLBOARD_ENABLED)
	assert(_nameplate.pixel_size >= 0.008)
	print("MONSTER_NAMEPLATE_VISIBILITY_ASSERT_OK: id=", display_name, " y=", _nameplate.position.y, " pixel_size=", _nameplate.pixel_size, " billboard=true")
	add_child(_nameplate)

func _build_health_bar() -> void:
	_health_bar_viewport = SubViewport.new()
	_health_bar_viewport.name = "MonsterHPBarViewport"
	_health_bar_viewport.size = Vector2i(160, 16)
	_health_bar_viewport.transparent_bg = true
	_health_bar_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_health_bar = ProgressBar.new()
	_health_bar.name = "MonsterHPBarControl"
	_health_bar.min_value = 0
	_health_bar.max_value = maxf(1.0, float(max_hp))
	_health_bar.value = current_hp
	_health_bar.show_percentage = false
	_health_bar.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_health_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var background := StyleBoxFlat.new()
	background.bg_color = Color(0.08, 0.025, 0.025, 0.96)
	background.set_corner_radius_all(4)
	_health_bar.add_theme_stylebox_override("background", background)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.78, 0.08, 0.10, 1.0)
	fill.set_corner_radius_all(4)
	_health_bar.add_theme_stylebox_override("fill", fill)
	_health_bar_viewport.add_child(_health_bar)
	add_child(_health_bar_viewport)
	_health_bar_sprite = Sprite3D.new()
	_health_bar_sprite.name = "MonsterHPBarSprite"
	_health_bar_sprite.set_meta("game_settings_role", "hp_bar")
	_health_bar_sprite.texture = _health_bar_viewport.get_texture()
	_health_bar_sprite.pixel_size = 0.008
	_health_bar_sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_health_bar_sprite.no_depth_test = true
	_health_bar_sprite.position = Vector3(0.0, _model_height * 1.12 + 0.48, 0.0)
	add_child(_health_bar_sprite)


func _process(delta: float) -> void:
	if _sleeping or not _world_ready() or _dead or _model == null:
		return
	_procedural_clock += delta
	_attack_cooldown = maxf(0.0,_attack_cooldown-delta)
	if _health_bar != null:
		_health_bar.value = current_hp
	var hero := get_tree().get_first_node_in_group("player") as Node3D
	if hero == null:
		hero = get_tree().root.find_child("PlayableHero",true,false) as Node3D
	var hero_alive := hero != null
	if hero_alive:
		for property_info in hero.get_property_list():
			if String(property_info.name) == "current_hp":
				hero_alive = int(hero.get("current_hp")) > 0
				break
	var to_hero := Vector3.ZERO
	var hero_distance := INF
	if hero_alive:
		to_hero = hero.global_position-global_position
		to_hero.y = 0.0
		hero_distance = to_hero.length()
	if hero_alive and hero_distance <= aggro_radius:
		if hero_distance <= attack_range:
			_play_idle()
			if _attack_cooldown <= 0.0:
				_attack_cooldown = 1.6
				play_attack()
				var combat := get_node_or_null("/root/CombatSystem")
				if combat != null and combat.has_method("apply_incoming_damage"):
					var raw_damage := maxi(1,int(definition.get("attack",maxi(5,int(definition.get("level",1))*2))))
					combat.call("apply_incoming_damage",hero,raw_damage)
		else:
			var step := minf((move_speed+1.5)*delta,hero_distance-attack_range)
			global_position += to_hero.normalized()*step
			global_position.y = ground_y
			look_at(global_position+to_hero,Vector3.UP)
			_play_walk()
	else:
		var offset := Vector3(_target.x-global_position.x,0.0,_target.z-global_position.z)
		if offset.length() > 0.18:
			var step := minf(move_speed*delta,offset.length())
			global_position += offset.normalized()*step
			global_position.y = ground_y
			look_at(global_position+offset,Vector3.UP)
			_play_walk()
		else:
			_play_idle()
			if _rng.randf() < delta*0.35:
				_target = _random_camp_point()
	if animation_mode == "procedural":
		_apply_procedural_motion()

func _world_ready() -> bool:
	var scene := get_tree().current_scene
	if scene == null:
		return false
	for property_info in scene.get_property_list():
		if String(property_info.get("name", "")) == "is_world_ready":
			return bool(scene.get("is_world_ready"))
	return false

func is_sleeping() -> bool:
	return _sleeping

func set_sleeping(sleeping: bool) -> void:
	_sleeping = sleeping
	visible = not sleeping
	set_process(not sleeping and _world_ready())
	set_physics_process(not sleeping and _world_ready())
	_set_collision_shapes_enabled(self, not sleeping)
	if sleeping:
		_stop_active_animation_players(self)
		if _death_tween != null and _death_tween.is_valid():
			_death_tween.pause()
	elif _death_tween != null and _death_tween.is_valid():
		_death_tween.play()
	elif _animation_player != null and not _dead and not embedded_idle_clip.is_empty():
		_animation_player.play(embedded_idle_clip)
	if _respawn_timer != null:
		if sleeping:
			_respawn_timer.stop()
		elif _dead and _respawn_timer.is_stopped():
			_respawn_timer.start(rest_secs)
	print("MONSTER_ACTOR_SLEEP_STATE: id=", definition.get("id", ""), " sleeping=", sleeping)

func _stop_active_animation_players(node: Node) -> void:
	for child in node.get_children():
		if child is AnimationPlayer:
			var player := child as AnimationPlayer
			if player.is_playing():
				player.stop()
		_stop_active_animation_players(child)

func _set_collision_shapes_enabled(node: Node, enabled: bool) -> void:
	for child in node.get_children():
		if child is CollisionShape3D:
			(child as CollisionShape3D).disabled = not enabled
		elif child is CollisionPolygon3D:
			(child as CollisionPolygon3D).disabled = not enabled
		_set_collision_shapes_enabled(child, enabled)

func _apply_procedural_motion() -> void:
	if _model == null:
		return
	var bob := 0.0
	var breath := 0.0
	# Do not stop the GLB AnimationPlayer here: partial source libraries may still
	# contain valid Hit/Death clips even when Idle/Walk are absent.
	if _target.distance_to(global_position) > 0.18:
		bob = absf(sin(_procedural_clock * 8.0)) * 0.095
	_model.position = _model_rest_position + Vector3(0.0, bob + sin(_procedural_clock * 2.1) * 0.012, 0.0)
	breath = 1.0 + sin(_procedural_clock * 2.1) * 0.012
	_model.scale = Vector3(_model_rest_scale.x, _model_rest_scale.y * breath, _model_rest_scale.z)

func _random_camp_point() -> Vector3:
	return Vector3(
		camp_center.x + _rng.randf_range(-camp_half_extent.x, camp_half_extent.x),
		ground_y,
		camp_center.z + _rng.randf_range(-camp_half_extent.y, camp_half_extent.y)
	)

func _play_idle() -> void:
	if animation_mode == "embedded" and _animation_player != null and _animation_player.current_animation != embedded_idle_clip:
		_animation_player.play(embedded_idle_clip)

func _play_walk() -> void:
	if animation_mode == "embedded" and _animation_player != null and _animation_player.current_animation != embedded_walk_clip:
		_animation_player.play(embedded_walk_clip)

func play_hit() -> void:
	if _dead or _animation_player == null or embedded_hit_clip.is_empty():
		return
	_animation_player.play(embedded_hit_clip)

func play_attack() -> void:
	if _dead or _animation_player == null or embedded_attack_clip.is_empty():
		return
	_animation_player.play(embedded_attack_clip)

func die() -> void:
	if _dead:
		return
	_dead = true
	current_hp = 0
	if _nameplate != null:
		_nameplate.visible = false
	if _health_bar_sprite != null:
		_health_bar_sprite.visible = false
	if _boss_aura != null:
		_boss_aura.visible = false
	if _animation_player != null and not embedded_death_clip.is_empty():
		_animation_player.play(embedded_death_clip)
		var death_length := _animation_player.get_animation(embedded_death_clip).length
		await get_tree().create_timer(maxf(0.35, death_length)).timeout
	elif _model != null:
		# Keep a visible corpse if the imported GLB has no authored death clip.
		if _death_tween != null and _death_tween.is_valid():
			_death_tween.kill()
		_death_tween = create_tween()
		_death_tween.tween_property(_model, "rotation:z", deg_to_rad(82.0), 0.42)
		_death_tween.parallel().tween_property(_model, "position:y", _model_rest_position.y + 0.08, 0.42)
		await _death_tween.finished
		if is_instance_valid(self):
			_death_tween = null
	if _respawn_timer != null:
		_respawn_timer.start(rest_secs)

func _on_respawn_timeout() -> void:
	if not _dead:
		return
	_dead = false
	current_hp = max_hp
	_target = _random_camp_point()
	global_position = camp_center
	if _model != null:
		_model.visible = true
		_model.position = _model_rest_position
		_model.rotation = Vector3.ZERO
		_model.scale = _model_rest_scale
	var game_settings := get_node_or_null("/root/GameSettings")
	if _nameplate != null:
		_nameplate.visible = bool(game_settings.get_setting("show_names", true)) if game_settings != null else true
	if _health_bar_sprite != null:
		_health_bar_sprite.visible = bool(game_settings.get_setting("show_hp_bars", true)) if game_settings != null else true
	if _boss_aura != null:
		_boss_aura.visible = true
	_play_idle()
	respawned.emit(self)

func is_dead() -> bool:
	return _dead

func _exit_tree() -> void:
	if _death_tween != null and _death_tween.is_valid():
		_death_tween.kill()
	_death_tween = null

func get_model_height() -> float:
	return _model_height

func get_model_ground_offset() -> float:
	if _model == null:
		return INF
	return AssetLoaderScript._measure_bounds(_model, Transform3D.IDENTITY).position.y

func get_nameplate() -> Label3D:
	return _nameplate
