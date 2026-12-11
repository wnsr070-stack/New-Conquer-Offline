extends Node
const CITY_SCENES={"TwinCity":"res://scenes/TwinCity.tscn","PhoenixCastle":"res://scenes/cities/PhoenixCastle.tscn","ApeMountain":"res://scenes/cities/ApeMountain.tscn","DesertCity":"res://scenes/cities/DesertCity.tscn","BirdIsland":"res://scenes/cities/BirdIsland.tscn","Market":"res://scenes/cities/Market.tscn"}

# Scene-local city centers used by Phase 4B monster camps and world bosses.
const CITY_CENTERS := {"TwinCity":Vector3(0,0,0),"PhoenixCastle":Vector3(950,0,950),"ApeMountain":Vector3(0,0,-1150),"DesertCity":Vector3(-1150,0,150),"BirdIsland":Vector3(1150,0,-350),"Market":Vector3(-850,0,950)}
func get_city_center(city_id: String) -> Vector3:
    return CITY_CENTERS.get(city_id, Vector3.ZERO)

var current_city="TwinCity"
var pending_spawn=Vector3.ZERO
var transition_in_progress=false
func travel_to_city(city_id: String, spawn: Vector3=Vector3.ZERO) -> void:
    if transition_in_progress or not CITY_SCENES.has(city_id): return
    var active_scene := get_tree().current_scene
    var continent_db := active_scene.find_child("OpenWorldDatabase",true,false) if active_scene != null else null
    if continent_db != null:
        current_city = city_id
        var player := get_tree().get_first_node_in_group("player")
        if player is Node3D:
            var offset := spawn if spawn != Vector3.ZERO else Vector3(0.0,0.2,35.0)
            (player as Node3D).global_position = CITY_CENTERS[city_id]+offset
            if player is CharacterBody3D: (player as CharacterBody3D).velocity = Vector3.ZERO
        transition_in_progress = false
        print("WORLD_MAP_CONTINENT_TRAVEL_OK: city=",city_id," scene_reload=false")
        return
    var packed=load(CITY_SCENES[city_id]) as PackedScene
    if packed==null:
        push_error("WORLD_MAP_SCENE_LOAD_FAILED: "+city_id)
        return
    transition_in_progress=true
    pending_spawn=spawn
    current_city=city_id
    var err=get_tree().change_scene_to_packed(packed)
    if err!=OK:
        transition_in_progress=false
        push_error("WORLD_MAP_TRANSITION_FAILED: "+city_id+" error="+str(err))
        return
    call_deferred("_finish_transition")
func _finish_transition() -> void:
    await get_tree().process_frame
    _apply_mobile_performance_contract()
    var city_root := get_tree().current_scene as Node3D
    if city_root != null:
        _ensure_city_physics(city_root)
        _ensure_city_navigation(city_root)
    var player=get_tree().get_first_node_in_group("player")
    if player is Node3D and pending_spawn!=Vector3.ZERO: player.global_position=pending_spawn
    transition_in_progress=false
    print("WORLD_MAP_TRANSITION_OK: current_city=",current_city," five_city_network=true")

func _apply_mobile_performance_contract() -> void:
    Engine.max_fps = 30
    var viewport := get_viewport()
    if viewport != null and OS.get_name() == "Android":
        viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
        viewport.scaling_3d_scale = 0.65
    var cameras := get_tree().root.find_children("*", "Camera3D", true, false)
    for camera_node in cameras:
        var camera := camera_node as Camera3D
        if is_instance_valid(camera):
            camera.far = 75.0

func _ensure_city_navigation(city_root: Node3D) -> void:
    if city_root == null or not is_instance_valid(city_root):
        return
    if not city_root.find_children("*", "NavigationRegion3D", true, false).is_empty():
        return
    var nav_region := NavigationRegion3D.new()
    nav_region.name = "CityNavigationRegion3D"
    var nav_mesh := NavigationMesh.new()
    nav_mesh.agent_radius = 0.45
    nav_mesh.agent_height = 1.75
    nav_mesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
    nav_region.navigation_mesh = nav_mesh
    city_root.add_child(nav_region)
    nav_region.bake_navigation_mesh(true)
    print("WORLD_MAP_CITY_NAVIGATION_BAKED: city=", city_root.name, " source=static_colliders")
func _ensure_city_physics(city_root: Node3D) -> void:
    if city_root == null or not is_instance_valid(city_root):
        return
    var ground_ready := false
    var bodies: Array[Node] = city_root.find_children("*", "StaticBody3D", true, false)
    for body_node in bodies:
        if not is_instance_valid(body_node) or not body_node is StaticBody3D:
            continue
        var body := body_node as StaticBody3D
        if not is_instance_valid(body):
            continue
        var body_name := String(body.name).to_lower()
        if (body.has_meta("city_ground_collider") or "ground" in body_name or "floor" in body_name) and not body.find_children("*", "CollisionShape3D", true, false).is_empty():
            ground_ready = true
            break
    if not ground_ready:
        var floor_body := StaticBody3D.new()
        floor_body.name = "WorldMapCityGroundCollider"
        floor_body.collision_layer = 1
        floor_body.collision_mask = 1
        var city_size := 220.0
        var center: Vector3 = CITY_CENTERS.get(String(city_root.name), Vector3.ZERO)
        floor_body.position = Vector3(0.0, center.y - 0.1, 0.0)
        var floor_collision := CollisionShape3D.new()
        floor_collision.name = "WorldMapCityGroundShape"
        var floor_shape := BoxShape3D.new()
        floor_shape.size = Vector3(city_size, 0.2, city_size)
        floor_collision.shape = floor_shape
        floor_body.add_child(floor_collision)
        floor_body.set_meta("city_ground_collider", true)
        city_root.add_child(floor_body)
    var building_meshes: Array[Node] = city_root.find_children("*", "MeshInstance3D", true, false)
    var protected_meshes := 0
    for mesh_node in building_meshes:
        if not is_instance_valid(mesh_node) or not mesh_node is MeshInstance3D:
            continue
        var mesh := mesh_node as MeshInstance3D
        if not is_instance_valid(mesh) or mesh.mesh == null or not _is_named_building(mesh):
            continue
        var cursor: Node = mesh
        var authored_collision := false
        while cursor != null and cursor != city_root:
            if cursor.has_meta("city_building_collision_ready") and bool(cursor.get_meta("city_building_collision_ready")):
                authored_collision = true
                break
            cursor = cursor.get_parent()
        if not authored_collision:
            var bounds := mesh.get_aabb()
            if bounds.size.length_squared() <= 0.001:
                continue
            var building_body := StaticBody3D.new()
            building_body.name = "WorldMapBuildingCollision"
            building_body.collision_layer = 1
            building_body.collision_mask = 1
            var building_collision := CollisionShape3D.new()
            building_collision.name = "WorldMapBuildingCollisionShape"
            var building_shape := BoxShape3D.new()
            building_shape.size = bounds.size
            building_collision.shape = building_shape
            building_collision.position = bounds.get_center()
            building_body.add_child(building_collision)
            mesh.add_child(building_body)
            mesh.set_meta("city_building_collision_ready", true)
        protected_meshes += 1
    print("WORLD_MAP_CITY_PHYSICS_READY: city=", city_root.name, " floor=true named_buildings=", protected_meshes)

func _is_named_building(mesh: MeshInstance3D) -> bool:
    var label := String(mesh.name).to_lower()
    for token in ["building", "house", "palace", "tower", "pagoda", "column", "pillar", "wall", "fence", "temple", "shop", "gate", "pavilion", "inn", "hall", "market", "structure", "rock", "tree", "statue", "bridge"]:
        if token in label:
            return true
    return false

func clear_cache() -> void:
    pending_spawn = Vector3.ZERO
    transition_in_progress = false
    current_city = "TwinCity"
    print("PHASE4D_WORLD_MAP_CACHE_CLEARED")
