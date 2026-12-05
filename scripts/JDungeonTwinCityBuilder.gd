extends RefCounted
class_name JDungeonTwinCityBuilder

const WORLD_SCENE := "res://assets/imported_world/jdungeon3d/scenes/maps/coast/Coast.tscn"
const MODEL_ROOT := "res://assets/imported_world/jdungeon3d/assets/models/"
const CITY_SIZE := 220.0
const WORLD_SIZE := 2048.0
const BUILDINGS := [
    {"name":"CelticHouse","path":"buildings/celtic_house/CelticHouseModel.glb","position":Vector3(-58,0,-48),"height":6.2},
    {"name":"CelticBarn","path":"buildings/celtic_barn/CelticBarnModel.glb","position":Vector3(58,0,-48),"height":6.0},
    {"name":"CelticBlacksmith","path":"buildings/celtic_blacksmith/CelticBlackSmithModel.glb","position":Vector3(-58,0,48),"height":6.0},
    {"name":"CelticTavern","path":"buildings/celtic_tavern/TavernModel.glb","position":Vector3(58,0,48),"height":6.4}
]
const PROPS := [
    {"name":"MarketBench","path":"attributes/bench/Bench.glb","position":Vector3(-12,0,12)},
    {"name":"MarketCart","path":"attributes/cart/Cart.glb","position":Vector3(12,0,12)},
    {"name":"MarketFurnace","path":"attributes/furnace/Furnace.glb","position":Vector3(-72,0,48)},
    {"name":"MarketChest","path":"attributes/chest/Chest.glb","position":Vector3(0,0,20)},
    {"name":"MarketLightPost","path":"attributes/light_post/LightPost.glb","position":Vector3(0,0,-18)}
]

static func build(scene_root: Node3D) -> bool:
    if scene_root == null: return false
    Engine.max_fps = 30
    var owdb := Node.new()
    owdb.name = "OpenWorldDatabase"
    owdb.set_script(load("res://addons/open-world-database/src/open_world_database.gd"))
    owdb.set("chunk_sizes", [12.0, 24.0, 64.0])
    owdb.set("threshold_ratio", 1.0)
    owdb.set("chunk_load_range", 2)
    owdb.set("batch_processing_enabled", true)
    owdb.set("batch_time_limit_ms", 3.0)
    owdb.set("batch_interval_ms", 50.0)
    scene_root.add_child(owdb)
    var terrain_root := Node3D.new()
    terrain_root.name = "OpenWorldTerrain_2048m"
    owdb.add_child(terrain_root)
    if not ResourceLoader.exists(WORLD_SCENE):
        push_error("JDUNGEON_COAST_WORLD_SCENE_MISSING: " + WORLD_SCENE)
        return false
    var coast_pack := load(WORLD_SCENE) as PackedScene
    var coast := coast_pack.instantiate() as Node3D if coast_pack != null else null
    if coast == null: return false
    coast.name = "CoastNaturalWorld"
    terrain_root.add_child(coast)
    var bounds := _measure_bounds(coast)
    if bounds.size.x <= 0.001 or bounds.size.z <= 0.001: return false
    var factor := WORLD_SIZE / maxf(bounds.size.x, bounds.size.z)
    coast.scale = Vector3.ONE * factor
    coast.position = -bounds.get_center() * factor
    coast.set_meta("world_bounds_m", Vector2(WORLD_SIZE, WORLD_SIZE))
    coast.set_meta("source", "jdungeon3d Coast.tscn")
    print("OPEN_WORLD_COAST_TERRAIN_SCALED: width_m=", WORLD_SIZE, " depth_m=", WORLD_SIZE, " scale=", factor)
    var city := Node3D.new()
    city.name = "TwinCity_JDungeon3D_220m"
    city.set_meta("city_bounds_m", Vector2(CITY_SIZE, CITY_SIZE))
    city.set_meta("source_policy", "jdungeon3d_only")
    owdb.add_child(city)
    var ground := StaticBody3D.new()
    ground.name = "TwinCityGroundCollider"
    var collision := CollisionShape3D.new()
    var shape := BoxShape3D.new()
    shape.size = Vector3(CITY_SIZE, 0.4, CITY_SIZE)
    collision.shape = shape
    collision.position.y = -0.2
    ground.add_child(collision)
    city.add_child(ground)
    for item in BUILDINGS:
        var model := _instantiate_scaled(String(item.path), float(item.height))
        if model == null:
            push_error("JDUNGEON_CITY_BUILDING_MISSING: " + String(item.path))
            return false
        model.name = String(item.name)
        model.position = item.position
        model.set_meta("owdb_size_m", 64.0)
        model.set_meta("android_cull_kind", "building")
        city.add_child(model)
    for item in PROPS:
        var prop := _instantiate_scaled(String(item.path), 1.6)
        if prop == null: continue
        prop.name = String(item.name)
        prop.position = item.position
        prop.set_meta("owdb_size_m", 12.0)
        prop.set_meta("android_cull_kind", "decoration")
        city.add_child(prop)
    print("TWIN_CITY_JDUNGEON_LAYOUT_READY: area_m=", CITY_SIZE, "x", CITY_SIZE, " buildings=4 props=", PROPS.size(), " source=jdungeon3d_only; no source wall/gate meshes")
    return true

static func _instantiate_scaled(relative_path: String, target_height: float) -> Node3D:
    var path := MODEL_ROOT + relative_path
    if not ResourceLoader.exists(path): return null
    var packed := load(path) as PackedScene
    var instance := packed.instantiate() as Node3D if packed != null else null
    if instance == null: return null
    var bounds := _measure_bounds(instance)
    if bounds.size.y > 0.001: instance.scale = Vector3.ONE * (target_height / bounds.size.y)
    return instance

static func _measure_bounds(root: Node3D) -> AABB:
    var combined := AABB()
    var has_bounds := false
    for mesh_value in root.find_children("*", "MeshInstance3D", true, false):
        var mesh := mesh_value as MeshInstance3D
        if mesh.mesh == null: continue
        var mesh_bounds: AABB = mesh.transform * mesh.get_aabb()
        combined = mesh_bounds if not has_bounds else combined.merge(mesh_bounds)
        has_bounds = true
    return combined
