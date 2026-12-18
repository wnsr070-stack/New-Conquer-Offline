extends Node3D

const SHOTS := [
	{"scene":"res://scenes/cities/PhoenixCastle.tscn","city":"PhoenixCastle","file":"city_phoenix_castle.png","pos":Vector3(90,100,90),"target":Vector3(0,12,0),"fov":52.0},
	{"scene":"res://scenes/cities/ApeMountain.tscn","city":"ApeMountain","file":"city_ape_mountain.png","pos":Vector3(90,108,90),"target":Vector3(0,18,0),"fov":52.0},
	{"scene":"res://scenes/cities/DesertCity.tscn","city":"DesertCity","file":"city_desert_city.png","pos":Vector3(110,100,90),"target":Vector3(80,10,0),"fov":52.0},
	{"scene":"res://scenes/cities/BirdIsland.tscn","city":"BirdIsland","file":"city_bird_island.png","pos":Vector3(90,105,90),"target":Vector3(0,5,0),"fov":52.0},
	{"scene":"res://scenes/cities/DesertCity.tscn","city":"DesertCity","file":"city_desert_oasis_closeup.png","pos":Vector3(80,100,80),"target":Vector3(410,8,-65),"fov":42.0},
	{"scene":"res://scenes/cities/BirdIsland.tscn","city":"BirdIsland","file":"city_bird_island_bridges_closeup.png","pos":Vector3(90,105,90),"target":Vector3(0,5,0),"fov":42.0}
]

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

		# City builders place each city under OpenWorldDatabase at its world
		# center. Aim relative to that generated city node, not world origin.
		var city_focus: Node3D = null
		var city_name := String(shot.city)
		if is_instance_valid(city) and String(city.name) == city_name:
			city_focus = city as Node3D
		if city_focus == null and is_instance_valid(city):
			city_focus = city.find_child(city_name, true, false) as Node3D
		if city_focus == null:
			city_focus = city as Node3D
		if not is_instance_valid(city_focus):
			await _fail_capture(city, String(shot.file), "generated_city_node_missing name=%s" % city_name)
			return

		var city_bounds := _get_city_world_aabb(city_focus)
		if city_bounds.size == Vector3.ZERO:
			await _fail_capture(city, String(shot.file), "city_mesh_aabb_empty name=%s" % city_name)
			return

		var city_center: Vector3 = city_bounds.get_center()
		var city_extent := maxf(city_bounds.size.x, maxf(city_bounds.size.y, city_bounds.size.z))
		var camera_distance := clampf(city_extent * 0.75, 85.0, 110.0)
		var camera_direction: Vector3 = Vector3(shot.pos).normalized()
		var camera_offset: Vector3 = camera_direction * camera_distance
		camera.global_position = city_center + camera_offset
		camera.fov = float(shot.fov)
		camera.look_at(city_center, Vector3.UP)
		print("PHASE3A3_CAMERA_TARGET: city=", shot.city, " origin=", city_center, " bounds=", city_bounds, " distance=", camera_distance, " camera=", camera.global_position)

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
		remove_child(city)
		city.queue_free()
		city = null
		packed = null
		await get_tree().process_frame
		await RenderingServer.frame_post_draw

	print("PHASE3A3_ALL_SIX_CAPTURES_COMPLETE")
	await _cleanup_capture_nodes()
	get_tree().quit(0)


func _get_city_world_aabb(city_root: Node3D) -> AABB:
	var combined_bounds := AABB()
	var has_mesh := false
	var pending_nodes: Array[Node] = [city_root]

	while not pending_nodes.is_empty():
		var current: Node = pending_nodes.pop_back()
		if current is MeshInstance3D:
			var mesh_instance := current as MeshInstance3D
			if mesh_instance.mesh != null:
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
	await _cleanup_capture_nodes()
	get_tree().quit(1)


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
