extends Node3D

const SHOTS := [
	{"scene":"res://scenes/cities/PhoenixCastle.tscn","city":"PhoenixCastle","file":"city_phoenix_castle.png","pos":Vector3(90,100,90),"target":Vector3(0,12,0),"fov":52.0},
	{"scene":"res://scenes/cities/ApeMountain.tscn","city":"ApeMountain","file":"city_ape_mountain.png","pos":Vector3(90,108,90),"target":Vector3(0,18,0),"fov":52.0},
	{"scene":"res://scenes/cities/DesertCity.tscn","city":"DesertCity","file":"city_desert_city.png","pos":Vector3(110,100,90),"target":Vector3(80,10,0),"fov":52.0},
	{"scene":"res://scenes/cities/BirdIsland.tscn","city":"BirdIsland","file":"city_bird_island.png","pos":Vector3(90,105,90),"target":Vector3(0,5,0),"fov":52.0},
	{"scene":"res://scenes/cities/DesertCity.tscn","city":"DesertCity","file":"city_desert_oasis_closeup.png","pos":Vector3(80,100,80),"target":Vector3(410,8,-65),"fov":42.0},
	{"scene":"res://scenes/cities/BirdIsland.tscn","city":"BirdIsland","file":"city_bird_island_bridges_closeup.png","pos":Vector3(90,105,90),"target":Vector3(0,5,0),"fov":42.0}
]

const CITY_CENTERS := {
	"TwinCity": Vector3(0, 0, 0),
	"PhoenixCastle": Vector3(950, 0, 950),
	"ApeMountain": Vector3(0, 0, -1150),
	"DesertCity": Vector3(-1150, 0, 150),
	"BirdIsland": Vector3(1150, 0, -350),
	"Market": Vector3(-850, 0, 950)
}

var camera: Camera3D


func _ready() -> void:
	var envnode := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.72, 0.76, 0.82)
	env.ambient_light_energy = 0.8
	envnode.environment = env
	add_child(envnode)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, -32, 0)
	sun.light_energy = 1.25
	add_child(sun)

	camera = Camera3D.new()
	camera.current = true
	add_child(camera)

	if OS.get_environment("CI_CAPTURE") == "1":
		await capture_all()
	else:
		var packed := load(SHOTS[0].scene) as PackedScene
		if packed != null:
			add_child(packed.instantiate())


func capture_all() -> void:
	var output_dir := ProjectSettings.globalize_path("res://artifacts")
	var mkdir_error := DirAccess.make_dir_recursive_absolute(output_dir)
	if mkdir_error != OK and not DirAccess.dir_exists_absolute(output_dir):
		await _fail_capture(null, "artifacts", "cannot_create_output_directory error=%s" % error_string(mkdir_error))
		return

	for shot: Dictionary in SHOTS:
		var packed := load(String(shot.scene)) as PackedScene
		if packed == null:
			await _fail_capture(null, String(shot.file), "scene_load_failed path=%s" % String(shot.scene))
			return

		var city := packed.instantiate() as Node3D
		if city == null:
			await _fail_capture(null, String(shot.file), "scene_root_is_not_Node3D path=%s" % String(shot.scene))
			return

		add_child(city)
		await get_tree().process_frame
		await get_tree().process_frame

		# The continent city is stored by OpenWorldDatabase and only streamed
		# into the scene when an OWDBPosition requests its world chunk.
		var city_name := String(shot.city)
		var city_center: Vector3 = CITY_CENTERS.get(city_name, Vector3.ZERO)
		var owdb := city.find_child("OpenWorldDatabase", true, false)
		var capture_position: Node3D = null
		var batch_processor: Variant = null
		if owdb != null:
			var position_script := load("res://addons/open-world-database/src/OWDBPosition.gd") as Script
			batch_processor = owdb.get("batch_processor")
			if position_script != null and owdb.get("chunk_manager") != null:
				capture_position = Node3D.new()
				capture_position.name = "Phase3A3CaptureOWDBPosition"
				capture_position.set_script(position_script)
				owdb.add_child(capture_position)
				# OWDBPosition._find_owdb() relies on SceneTree.current_scene. The
				# preview runner can instantiate city scenes without a current_scene,
				# so explicitly bind and register it when its _ready() did not.
				capture_position.global_position = city_center
				capture_position.set("owdb", owdb)
				var chunk_manager: Variant = owdb.get("chunk_manager")
				if String(capture_position.get("position_id")).is_empty():
					capture_position.set("position_id", chunk_manager.call("register_position", capture_position))
				capture_position.call("force_update")
				chunk_manager.call("update_position_chunks",
					String(capture_position.get("position_id")), capture_position.global_position)
				# Drain OWDB's batch queue while allowing deferred scene instantiation
				# and render registration to complete for each streamed city.
				var active_positions := 0
				var loaded_nodes := 0
				var city_bounds := AABB()
				# Streamed buildings can appear well after the first OWDB node is
				# registered. Keep draining every queue and wait for real mesh bounds.
				for frame_index in range(180):
					if batch_processor != null:
						batch_processor.call("force_process_queues")
					await get_tree().process_frame
					if batch_processor != null:
						batch_processor.call("force_process_queues")
					await RenderingServer.frame_post_draw
					active_positions = int(owdb.call("get_active_position_count"))
					loaded_nodes = int(owdb.call("get_currently_loaded_nodes"))
					city_bounds = _get_city_world_aabb(owdb)
					if active_positions >= 1 and city_bounds.size != Vector3.ZERO:
						break
				print("PHASE3A3_CITY_STREAM_READY: city=", city_name,
					" center=", city_center,
					" active_positions=", active_positions,
					" loaded_nodes=", loaded_nodes,
					" database_nodes=", owdb.call("get_total_database_nodes"),
					" mesh_aabb=", city_bounds)
				if active_positions < 1 or city_bounds.size == Vector3.ZERO:
					await _fail_capture(city, String(shot.file),
						"city_stream_incomplete active_positions=%s loaded_nodes=%s database_nodes=%s mesh_aabb=%s" % [
							active_positions, loaded_nodes, owdb.call("get_total_database_nodes"), city_bounds])
					return
			else:
				await _fail_capture(city, String(shot.file),
					"owdb_position_registration_unavailable chunk_manager=%s script=%s" % [
						owdb.get("chunk_manager") != null, position_script != null])
				return
		else:
			await _fail_capture(city, String(shot.file), "open_world_database_missing")
			return

		# Streamed OWD nodes are children of OpenWorldDatabase, not necessarily
		# descendants of the city scene root. Include that subtree in the bounds.
		var city_bounds := _get_city_world_aabb(owdb)
		if city_bounds.size == Vector3.ZERO:
			await _fail_capture(city, String(shot.file), "loaded_city_mesh_aabb_empty loaded_nodes=%s" % owdb.call("get_currently_loaded_nodes"))
			return
		var city_extent := maxf(220.0, maxf(city_bounds.size.x, city_bounds.size.z))
		var camera_distance := clampf(city_extent * 1.15, 150.0, 260.0)
		var camera_direction: Vector3 = Vector3(shot.pos).normalized()
		var camera_offset: Vector3 = camera_direction * camera_distance
		var bounds_center: Vector3 = city_bounds.get_center()
		var target_offset: Vector3 = Vector3(shot.target)
		if Vector2(target_offset.x, target_offset.z).length() > maxf(city_extent * 0.45, 45.0):
			target_offset = Vector3.ZERO
		var camera_target: Vector3 = bounds_center + target_offset
		camera.global_position = camera_target + camera_offset
		camera.fov = float(shot.fov)
		camera.look_at(camera_target, Vector3.UP)
		print("PHASE3A3_CAMERA_TARGET: city=", shot.city, " origin=", city_center,
			" bounds=", city_bounds, " bounds_center=", bounds_center,
			" fallback_center=false target=", camera_target, " offset=", camera_offset,
			" distance=", camera_distance, " camera=", camera.global_position)

		for frame_index in range(4):
			await get_tree().process_frame
			await RenderingServer.frame_post_draw

		var viewport_texture := get_viewport().get_texture()
		if viewport_texture == null:
			await _fail_capture(city, String(shot.file), "viewport_texture_is_null")
			return
		var img := viewport_texture.get_image()
		if img == null or img.is_empty():
			await _fail_capture(city, String(shot.file), "viewport_image_empty")
			return
		if img.get_width() < 960 or img.get_height() < 540:
			await _fail_capture(city, String(shot.file), "unexpected_image_dimensions=%sx%s" % [img.get_width(), img.get_height()])
			return

		var output_path := output_dir.path_join(String(shot.file))
		var save_error: Error = img.save_png(output_path)
		if save_error != OK:
			await _fail_capture(city, String(shot.file), "save_png_failed error=%s" % error_string(save_error))
			return

		var file := FileAccess.open(output_path, FileAccess.READ)
		var byte_count := file.get_length() if file != null else 0
		if file != null:
			file.close()
		if byte_count <= 15000:
			await _fail_capture(city, String(shot.file), "png_below_size_gate bytes=%s" % byte_count)
			return

		print("PHASE3A3_CAPTURE_DONE: ", shot.file, " bytes=", byte_count, " dimensions=", img.get_width(), "x", img.get_height())
		img = null
		if is_instance_valid(capture_position):
			capture_position.queue_free()
		remove_child(city)
		city.queue_free()
		city = null
		packed = null
		await get_tree().process_frame
		await RenderingServer.frame_post_draw

	print("PHASE3A3_ALL_SIX_CAPTURES_COMPLETE")
	await _cleanup_capture_nodes()
	get_tree().quit(0)


func _get_city_world_aabb(root_node: Node) -> AABB:
	var combined_bounds := AABB()
	var has_mesh := false
	var pending_nodes: Array[Node] = [root_node]

	while not pending_nodes.is_empty():
		var current: Node = pending_nodes.pop_back()
		if current is MeshInstance3D:
			var mesh_instance := current as MeshInstance3D
			if mesh_instance.mesh != null and mesh_instance.is_inside_tree():
				var mesh_bounds: AABB = mesh_instance.get_aabb() * mesh_instance.global_transform
				if has_mesh:
					combined_bounds = combined_bounds.merge(mesh_bounds)
				else:
					combined_bounds = mesh_bounds
					has_mesh = true

		for child: Node in current.get_children():
			pending_nodes.append(child)

	return combined_bounds if has_mesh else AABB()


func _fail_capture(city: Node3D, file_name: String, reason: String) -> void:
	push_error("PHASE3A3_CAPTURE_FAILED: %s reason=%s" % [file_name, reason])
	if is_instance_valid(city):
		var parent := city.get_parent()
		if parent != null:
			parent.remove_child(city)
		city.queue_free()
	get_tree().quit(1)
	await _cleanup_capture_nodes()


func _cleanup_capture_nodes() -> void:
	if is_instance_valid(camera):
		camera.current = false
		camera = null
	for child in get_children():
		remove_child(child)
		child.queue_free()
	# Release AssetLoader-owned spawned models and cached GLB prototypes on
	# both successful and failed capture paths before the SceneTree exits.
	var asset_loader_script: GDScript = preload("res://scripts/AssetLoader.gd")
	if asset_loader_script != null:
		asset_loader_script.clear_cached_prototypes()
	for frame_index in range(3):
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
	print("PHASE3A3_CAPTURE_CLEANUP_OK: owned_scene_nodes=0 render_frames=3")
