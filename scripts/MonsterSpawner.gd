extends Node3D
class_name MonsterSpawner
## Phase 4B Steps 2-3: runtime instances, five-city ground placement and real scene activation.

const TABLE = preload("res://scripts/MonsterGeneratorTable.gd")
const MonsterActorScript = preload("res://scripts/MonsterActor.gd")
const ACTIVATION_DISTANCE_M := 45.0
const MAX_ACTIVE_MONSTERS := 15
var _activation_distance_m: float = ACTIVATION_DISTANCE_M
var _active_monster_cap: int = MAX_ACTIVE_MONSTERS
const MAX_SPAWNS_PER_FRAME := 2
const DISTANCE_SCAN_INTERVAL_MSEC := 500
const KING_SCALE := 1.3
const KING_HP_MULTIPLIER := 2.0
const KING_EXP_MULTIPLIER := 1.5
const BOSS_OFFSETS := {
	"TwinCity": Vector3(65.0, 0.0, -230.0),
	"PhoenixCastle": Vector3(0.0, 0.0, 330.0),
	"ApeMountain": Vector3(0.0, 0.0, 380.0),
	"DesertCity": Vector3(0.0, 0.0, 380.0),
	"BirdIsland": Vector3(50.0, 0.0, -25.0)
}
const BOSS_MODEL_FILES := {
	"Mushroom King":"res://assets/phase3b/monsters/bosses/mushroom_king.glb",
	"Orc Skull":"res://assets/phase3b/monsters/bosses/orc_skull.glb",
	"Alpaking Evolved":"res://assets/phase3b/monsters/bosses/alpaking_evolved.glb",
	"Blue Demon":"res://assets/phase3b/monsters/bosses/blue_demon.glb",
	"Dragon Evolved":"res://assets/phase3b/monsters/bosses/dragon_evolved.glb",
	"Reborn Guardian":"res://assets/phase3b/monsters/bosses/dragon_evolved.glb"
}

# Compatibility surface for legacy Phase 4B validation scripts.
# Normal monster paths are sourced from MonsterGeneratorTable; boss paths
# are merged from the approved boss model mapping.
static var MODEL_FILES: Dictionary = _build_model_files()

static func _build_model_files() -> Dictionary:
	var result: Dictionary = {}
	for definition in TABLE.MONSTERS:
		var monster_id := String(definition.get("id", ""))
		var model_path := String(definition.get("model_file", ""))
		if not monster_id.is_empty() and not model_path.is_empty():
			result[monster_id] = model_path
	# The 21-entry validation catalog is 16 normal monsters, four major
	# world bosses, and the Reborn quest boss. Mushroom King remains available
	# through BOSS_MODEL_FILES for runtime spawning but is not in this catalog.
	for definition in TABLE.WORLD_BOSSES:
		if not bool(definition.get("is_major_boss", false)):
			continue
		var boss_id := String(definition.get("id", ""))
		var boss_path := String(BOSS_MODEL_FILES.get(boss_id, ""))
		if not boss_id.is_empty() and not boss_path.is_empty():
			result[boss_id] = boss_path
	for definition in TABLE.QUEST_BOSSES:
		var boss_id := String(definition.get("id", ""))
		var boss_path := String(BOSS_MODEL_FILES.get(boss_id, ""))
		if not boss_id.is_empty() and not boss_path.is_empty():
			result[boss_id] = boss_path
	return result

var hero: Node3D
var current_city := "TwinCity"
var spawn_points: Array[Node3D] = []
var active_spawn_points: int = 0
var _definitions: Dictionary = {}
var _model_cache: Dictionary = {}
var _last_population_frame: int = -1
var _last_distance_scan_msec: int = -DISTANCE_SCAN_INTERVAL_MSEC
var _pending_spawn_jobs: Array[Dictionary] = []

func _ready() -> void:
	if OS.has_feature("android"):
		_activation_distance_m = 25.0
		_active_monster_cap = 6
	set_process(false)
	set_physics_process(false)
	add_to_group("monster_spawner")
	var manager := get_node_or_null("/root/WorldMapManager")
	if manager != null:
		current_city = String(manager.get("current_city"))
	for item in TABLE.MONSTERS:
		_definitions[String(item.id)] = item
	for item in TABLE.WORLD_BOSSES:
		_definitions[String(item.id)] = item
	for item in TABLE.QUEST_BOSSES:
		_definitions[String(item.id)] = item
	call_deferred("build_spawn_points")
	var initial_hero := _find_hero()
	if initial_hero is Node3D:
		hero = initial_hero
	_update_distance_activation()

func build_spawn_points() -> void:
	var scene := get_tree().current_scene
	var owdb := scene.find_child("OpenWorldDatabase",true,false) if scene != null else null
	var continent := owdb != null
	var parent: Node = owdb if continent else self
	for child in parent.get_children():
		if child.is_in_group("monster_spawn_point"):
			parent.remove_child(child)
			child.queue_free()
	spawn_points.clear()
	var centers := _city_centers()
	for monster in TABLE.MONSTERS:
		if not continent and String(monster.city) != current_city: continue
		var city: String = monster.city
		var offsets: Array = TABLE.CAMP_OFFSETS[city]
		var center: Vector3 = centers[city]
		for i in range(monster.camp_sizes.size()):
			var point := _make_spawn_point(monster,i,int(monster.camp_sizes[i]),center+offsets[i])
			_stamp_owdb_chunk(point,24.0)
			parent.add_child(point)
			spawn_points.append(point)
	for boss in TABLE.WORLD_BOSSES:
		if not continent and String(boss.city) != current_city: continue
		var center: Vector3 = centers[String(boss.city)]
		var point := Node3D.new()
		point.name = "WorldBoss_"+String(boss.id).replace(" ","")
		point.position = center+BOSS_OFFSETS.get(String(boss.city),Vector3(0,0,500))
		point.add_to_group("monster_spawn_point")
		point.set_meta("spawn_kind","world_boss")
		point.set_meta("monster_id",boss.id)
		point.set_meta("level",boss.level)
		point.set_meta("hp",boss.hp)
		point.set_meta("damage",boss.damage)
		point.set_meta("exp",boss.exp)
		point.set_meta("max_npc",boss.max_npc)
		point.set_meta("scale",boss.scale)
		point.set_meta("rest_secs",boss.rest_secs)
		_stamp_owdb_chunk(point,24.0)
		parent.add_child(point)
		spawn_points.append(point)
	for boss in TABLE.QUEST_BOSSES:
		if not continent and String(boss.city) != current_city: continue
		var center: Vector3 = centers[String(boss.city)]
		var point := Node3D.new()
		point.name = "QuestZone_"+String(boss.id).replace(" ","")
		point.position = center+Vector3(130,0,-75)
		point.add_to_group("monster_spawn_point")
		point.set_meta("spawn_kind","quest_boss")
		point.set_meta("quest_zone","RebornQuestZone")
		var marker := Label3D.new()
		marker.name = "RebornQuestZoneMarker"
		marker.text = "REBORN QUEST ZONE  •  Lv.130+"
		marker.font_size = 48
		marker.pixel_size = 0.012
		marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		marker.no_depth_test = true
		marker.modulate = Color(0.25,0.85,1.0,1.0)
		marker.position = Vector3(0,8,0)
		point.add_child(marker)
		point.set_meta("monster_id",boss.id)
		point.set_meta("level",boss.level)
		point.set_meta("hp",boss.hp)
		point.set_meta("damage",boss.damage)
		point.set_meta("exp",boss.exp)
		point.set_meta("max_npc",boss.max_npc)
		point.set_meta("scale",boss.scale)
		point.set_meta("rest_secs",boss.rest_secs)
		_stamp_owdb_chunk(point,24.0)
		parent.add_child(point)
		spawn_points.append(point)
	print("CONTINENT_MONSTER_ZONES_REGISTERED: camps=",TABLE.camp_count()," definitions=",TABLE.MONSTERS.size()," chunk=24 direct_owdb_children=",continent)

func _stamp_owdb_chunk(node: Node,size_m: float) -> void:
	if node is Node3D:
		var spatial := node as Node3D
		spatial.set_meta("_owd_last_scale",spatial.scale)
		spatial.set_meta("_owd_last_size",size_m)
	for child in node.get_children():
		_stamp_owdb_chunk(child,size_m)

func _make_spawn_point(monster: Dictionary, camp_index: int, camp_size: int, camp_position: Vector3) -> Node3D:
	var point := Node3D.new()
	point.name = "Spawn_" + String(monster.id) + "_%02d" % camp_index
	point.position = camp_position
	point.add_to_group("monster_spawn_point")
	point.set_meta("spawn_kind", "monster_camp")
	point.set_meta("monster_id", monster.id)
	point.set_meta("cq_monstertype", monster.cq_name)
	point.set_meta("city_id", monster.city)
	point.set_meta("camp_index", camp_index)
	point.set_meta("rect_size", TABLE.CAMP_SIZE_M)
	point.set_meta("max_npc", camp_size)
	point.set_meta("level", monster.level)
	point.set_meta("hp", monster.hp)
	point.set_meta("damage", monster.damage)
	point.set_meta("exp", monster.exp)
	point.set_meta("rest_secs", monster.rest_secs)
	point.set_meta("king_count", 1)
	point.set_meta("king_scale", KING_SCALE)
	point.set_meta("king_hp", int(monster.hp) * int(KING_HP_MULTIPLIER))
	point.set_meta("king_exp", int(round(int(monster.exp) * KING_EXP_MULTIPLIER)))
	return point

func _city_centers() -> Dictionary:
	var centers: Dictionary = {}
	var manager := get_node_or_null("/root/WorldMapManager")
	for city in TABLE.CITY_ORDER:
		var center: Vector3 = TABLE.CITY_CENTER_FALLBACKS[city]
		if manager != null and manager.has_method("get_city_center"):
			center = manager.get_city_center(city)
		centers[city] = center
	return centers

func set_hero(target: Node3D) -> void:
	hero = target
	if _world_ready() and is_processing():
		_update_distance_activation()

func set_world_simulation_enabled(enabled: bool) -> void:
	var ready_to_run := enabled and _world_ready() and is_instance_valid(_find_hero())
	set_process(ready_to_run)
	set_physics_process(ready_to_run)
	if ready_to_run:
		hero = _find_hero()
		_update_distance_activation()
	print("MONSTER_SPAWNER_WORLD_SIMULATION: enabled=", ready_to_run, " hero=", is_instance_valid(hero), " world_ready=", _world_ready())

func _world_ready() -> bool:
	var scene := get_tree().current_scene
	if scene == null:
		return false
	for property_info in scene.get_property_list():
		if String(property_info.get("name", "")) == "is_world_ready":
			return bool(scene.get("is_world_ready"))
	return false

func clear_runtime_state() -> void:
	set_process(false)
	set_physics_process(false)
	hero = null
	spawn_points.clear()
	_model_cache.clear()
	_definitions.clear()
	_pending_spawn_jobs.clear()
	active_spawn_points = 0
	print("MONSTER_SPAWNER_RUNTIME_CLEANUP_OK: hero=null spawn_points=0 model_cache=0 definitions=0")

func _find_hero() -> Node3D:
	var candidate := get_tree().get_first_node_in_group("player")
	if candidate is Node3D:
		return candidate as Node3D
	var named_hero := get_tree().root.find_child("TwinCityPlayableHero", true, false)
	if named_hero is Node3D:
		return named_hero as Node3D
	return null

func _process(delta: float) -> void:
	delta = minf(delta, 0.05)
	if not _world_ready():
		return
	if not is_instance_valid(hero):
		hero = _find_hero()
	if not is_instance_valid(hero):
		return
	var now_msec := Time.get_ticks_msec()
	if now_msec - _last_distance_scan_msec >= DISTANCE_SCAN_INTERVAL_MSEC:
		_last_distance_scan_msec = now_msec
		_update_distance_activation()
	_process_pending_spawns()

func update_active_monsters(_hero_position: Vector3 = Vector3.ZERO) -> void:
	if not is_instance_valid(hero):
		hero = _find_hero()
	if not is_instance_valid(hero):
		return
	_update_distance_activation()
	_process_pending_spawns()

func _update_distance_activation() -> void:
	active_spawn_points = 0
	if not _world_ready() or not is_instance_valid(hero):
		return
	for point in spawn_points:
		if not is_instance_valid(point):
			continue
		var enabled := hero.global_position.distance_squared_to(point.global_position) <= _activation_distance_m * _activation_distance_m
		point.visible = enabled
		point.process_mode = Node.PROCESS_MODE_INHERIT if enabled else Node.PROCESS_MODE_DISABLED
		point.set_process(false)
		point.set_physics_process(false)
		point.set_meta("distance_active", enabled)
		if enabled:
			active_spawn_points += 1
			if bool(point.get_meta("actors_spawned", false)):
				_wake_point_population(point)
			else:
				_ensure_point_population(point)
		else:
			_release_point_population(point)

func _wake_point_population(point: Node3D) -> void:
	for child in point.get_children():
		if child.get_script() == MonsterActorScript:
			child.process_mode = Node.PROCESS_MODE_INHERIT
			child.call("set_sleeping", false)
	point.set_meta("sleeping", false)

func _ensure_point_population(point: Node3D) -> void:
	if bool(point.get_meta("actors_spawned", false)):
		_wake_point_population(point)
		return
	if bool(point.get_meta("spawn_queued", false)):
		_wake_point_population(point)
		return
	var monster_id := String(point.get_meta("monster_id", ""))
	if not _definitions.has(monster_id):
		push_error("MonsterSpawner: missing definition " + monster_id)
		return
	var definition: Dictionary = _definitions[monster_id]
	var spawn_kind := String(point.get_meta("spawn_kind", ""))
	var is_boss := spawn_kind in ["world_boss", "quest_boss"]
	var king_pending := not is_boss and int(point.get_meta("king_count", 0)) > 0
	var requested_population := 1 if is_boss else int(point.get_meta("max_npc", 1))
	var reserved_capacity := _count_active_monsters() + _count_pending_monsters()
	var population := mini(requested_population, maxi(0, _active_monster_cap - reserved_capacity))
	if population <= 0:
		return
	var king_count := 1 if king_pending and population > 0 else 0
	var regular_count := population - king_count
	if is_boss:
		regular_count = population
	var king_data: Dictionary = definition.duplicate(true)
	king_data["hp"] = int(point.get_meta("king_hp", definition.get("hp", 1)))
	king_data["exp"] = int(point.get_meta("king_exp", definition.get("exp", 0)))
	_pending_spawn_jobs.append({
		"point": point,
		"monster_id": monster_id,
		"definition": definition,
		"king_data": king_data,
		"center": point.global_position,
		"is_boss": is_boss,
		"regular_remaining": regular_count,
		"king_pending": king_count > 0,
		"spawned_count": 0
	})
	point.set_meta("sleeping", false)
	point.set_meta("spawn_queued", true)

func _count_pending_monsters() -> int:
	var total := 0
	for job in _pending_spawn_jobs:
		var point := job.get("point") as Node3D
		if not is_instance_valid(point) or not bool(point.get_meta("distance_active", false)):
			continue
		total += int(job.get("regular_remaining", 0))
		if bool(job.get("king_pending", false)):
			total += 1
	return total

func _process_pending_spawns() -> void:
	var spawned_this_frame := 0
	var inactive_scans := 0
	while spawned_this_frame < MAX_SPAWNS_PER_FRAME and not _pending_spawn_jobs.is_empty():
		var job: Dictionary = _pending_spawn_jobs[0]
		var point := job.get("point") as Node3D
		if not is_instance_valid(point):
			_pending_spawn_jobs.pop_front()
			continue
		if not bool(point.get_meta("distance_active", false)):
			_pending_spawn_jobs.pop_front()
			_pending_spawn_jobs.append(job)
			inactive_scans += 1
			if inactive_scans >= _pending_spawn_jobs.size():
				break
			continue
		inactive_scans = 0
		var success := false
		if int(job.get("regular_remaining", 0)) > 0:
			success = _spawn_actor(point, job["definition"], false, bool(job["is_boss"]), job["center"])
			if success:
				job["regular_remaining"] = int(job["regular_remaining"]) - 1
		elif bool(job.get("king_pending", false)):
			success = _spawn_actor(point, job["king_data"], true, false, job["center"])
			if success:
				job["king_pending"] = false
		else:
			success = true
		if not success:
			push_error("MonsterSpawner: progressive spawn failed for " + String(job.get("monster_id", "")))
			point.set_meta("spawn_queued", false)
			_pending_spawn_jobs.pop_front()
			continue
		job["spawned_count"] = int(job.get("spawned_count", 0)) + 1
		spawned_this_frame += 1
		if int(job.get("regular_remaining", 0)) == 0 and not bool(job.get("king_pending", false)):
			point.set_meta("active_population", int(job["spawned_count"]))
			point.set_meta("actors_spawned", true)
			point.set_meta("spawn_queued", false)
			print("MONSTER_CAMP_ACTIVE: id=", job["monster_id"], " population=", point.get_meta("active_population"), " radius_m=", _activation_distance_m, " cap=", _active_monster_cap)
			_pending_spawn_jobs.pop_front()
		else:
			_pending_spawn_jobs[0] = job

func _count_active_monsters() -> int:
	var total := 0
	for point in spawn_points:
		if not is_instance_valid(point) or not bool(point.get_meta("distance_active", false)):
			continue
		for child in point.get_children():
			if child.get_script() == MonsterActorScript:
				total += 1
	return total

func _release_point_population(point: Node3D) -> void:
	for child in point.get_children():
		if child.get_script() == MonsterActorScript:
			child.call("set_sleeping", true)
			child.process_mode = Node.PROCESS_MODE_DISABLED
	point.set_meta("sleeping", true)
	# Retain sleeping actors and partial spawn jobs for allocation-free re-entry.

func _spawn_actor(point: Node3D, definition: Dictionary, king: bool, boss: bool, center: Vector3) -> bool:
	var monster_id := String(definition.get("id", ""))
	var path := String(definition.get("model_file",BOSS_MODEL_FILES.get(monster_id,"")))
	if path.is_empty():
		push_error("MonsterSpawner: no unique approved GLB mapping for " + monster_id)
		return false
	if not _model_cache.has(monster_id):
		if not ResourceLoader.exists(path):
			push_error("MonsterSpawner: Phase 3B model missing: " + path)
			return false
		var packed := load(path) as PackedScene
		if packed == null:
			push_error("MonsterSpawner: Phase 3B GLB failed to load: " + path)
			return false
		_model_cache[monster_id] = packed
	var actor: Variant = MonsterActorScript.new()
	actor.name = ("King_" if king else ("Boss_" if boss else "Mob_")) + monster_id.replace(" ", "")
	actor.process_mode = Node.PROCESS_MODE_INHERIT
	actor.set_meta("_owd_last_scale",actor.scale)
	actor.set_meta("_owd_last_size",24.0)
	point.add_child(actor)
	var actor_data := definition.duplicate(true)
	var packed_scene := _model_cache.get(monster_id) as PackedScene
	if not actor.configure(actor_data, path, king, boss, center, packed_scene):
		actor.queue_free()
		return false
	actor.camp_half_extent = Vector2.ZERO if boss else TABLE.CAMP_SIZE_M * 0.5
	actor.global_position = center if boss else center + Vector3(_rng_offset(), 0.0, _rng_offset())
	_apply_monster_render_policy(actor)
	var current_scene := get_tree().current_scene
	if current_scene != null and current_scene.has_method("register_android_runtime_actor"):
		current_scene.call("register_android_runtime_actor", actor)
	return true

func _apply_monster_render_policy(node: Node) -> void:
	for child in node.get_children():
		if child is GeometryInstance3D:
			var geometry := child as GeometryInstance3D
			geometry.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			geometry.visibility_range_end = 45.0
		_apply_monster_render_policy(child)

func _rng_offset() -> float:
	return randf_range(-18.0, 18.0)

func get_spawn_summary() -> Dictionary:
	return {
		"camp_count": TABLE.camp_count(),
		"boss_count": TABLE.WORLD_BOSSES.size(),
		"normal_population": TABLE.scheduled_normal_count(),
		"total_scheduled": TABLE.scheduled_world_count(),
		"king_count": TABLE.king_count(),
		"spawn_point_count": spawn_points.size(),
		"loaded_model_count": _model_cache.size(),
		"active_monsters": _count_active_monsters(),
		"activation_distance_m": _activation_distance_m,
		"active_monster_cap": _active_monster_cap
	}

func get_monster_camp_position(monster_id: String) -> Vector3:
	var centers := _city_centers()
	for monster in TABLE.MONSTERS:
		if String(monster.id) != monster_id:
			continue
		var city := String(monster.city)
		var offsets: Array = TABLE.CAMP_OFFSETS.get(city, [])
		if offsets.is_empty():
			return centers.get(city, Vector3.ZERO)
		var center: Vector3 = centers.get(city, Vector3.ZERO)
		var offset: Vector3 = offsets[0]
		return center + offset
	for boss in TABLE.WORLD_BOSSES:
		if String(boss.id) == monster_id:
			var city := String(boss.city)
			var center: Vector3 = centers.get(city, Vector3.ZERO)
			var offset: Vector3 = BOSS_OFFSETS.get(city, Vector3(0.0,0.0,330.0))
			return center + offset
	for boss in TABLE.QUEST_BOSSES:
		if String(boss.id) == monster_id:
			return centers.get(String(boss.city), Vector3.ZERO) + Vector3(130.0, 0.0, -75.0)
	return Vector3.ZERO

func get_monster_camp_city(monster_id: String) -> String:
	for monster in TABLE.MONSTERS:
		if String(monster.id) == monster_id:
			return String(monster.city)
	for boss in TABLE.WORLD_BOSSES:
		if String(boss.id) == monster_id:
			return String(boss.city)
	for boss in TABLE.QUEST_BOSSES:
		if String(boss.id) == monster_id:
			return String(boss.city)
	return ""


func _phase5d_trace_before_world_ready() -> bool:
	var ancestor: Node = self
	while is_instance_valid(ancestor):
		for property_info in ancestor.get_property_list():
			if String(property_info.get("name", "")) == "is_world_ready":
				return not bool(ancestor.get("is_world_ready"))
		ancestor = ancestor.get_parent()
	return false
