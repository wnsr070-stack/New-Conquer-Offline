extends RefCounted
class_name JDungeonTwinCityBuilder
const COAST := "res://assets/world_clean/Coast.tscn"
const ROOT := "res://assets/world_clean/assets/models/"
const ROCK_ROOT := "res://.cache/hf-assets/wilderness/"
const OWDB_SCRIPT := "res://addons/open-world-database/src/open_world_database.gd"
const CITY_SIZE := 220.0
const TILE_SIZE := 300.0
const CITY_IDS := ["TwinCity","PhoenixCastle","ApeMountain","DesertCity","BirdIsland","Market"]
const CENTERS := {"TwinCity":Vector3(0,0,0),"PhoenixCastle":Vector3(950,0,950),"ApeMountain":Vector3(0,0,-1150),"DesertCity":Vector3(-1150,0,150),"BirdIsland":Vector3(1150,0,-350),"Market":Vector3(-850,0,950)}
const BUILDINGS := [
 {"path":"buildings/celtic_house/CelticHouseModel.glb","id":"House","pos":Vector3(-48,0,-48)},
 {"path":"buildings/celtic_barn/CelticBarnModel.glb","id":"Barn","pos":Vector3(48,0,-48)},
 {"path":"buildings/celtic_blacksmith/CelticBlackSmithModel.glb","id":"Blacksmith","pos":Vector3(-48,0,48)},
 {"path":"buildings/celtic_tavern/TavernModel.glb","id":"Tavern","pos":Vector3(48,0,48)}
]
const PROPS := [
 {"path":"attributes/bench/Bench.glb","id":"Bench","pos":Vector3(-14,0,12)},
 {"path":"attributes/cart/Cart.glb","id":"Cart","pos":Vector3(14,0,12)},
 {"path":"attributes/chest/Chest.glb","id":"Chest","pos":Vector3(-14,0,-12)},
 {"path":"attributes/light_post/LightPost.glb","id":"LightPost","pos":Vector3(14,0,-12)}
]
const LINKS := {"TwinCity":["PhoenixCastle","ApeMountain","DesertCity","BirdIsland","Market"],"PhoenixCastle":["TwinCity","ApeMountain"],"ApeMountain":["TwinCity","PhoenixCastle","DesertCity"],"DesertCity":["TwinCity","ApeMountain","BirdIsland","Market"],"BirdIsland":["TwinCity","DesertCity"],"Market":["TwinCity","DesertCity"]}
const PINE := ROOT+"nature/pine_tree/PineTreeModel.glb"
const TRUNK := ROOT+"nature/hollow_trunk/HollowTrunk.glb"
const ROCKS := ["rock_face_01","rock_face_02","boulder_01"]
static var _rock_cache: Dictionary = {}

static func build(scene_root: Node3D) -> bool:
 if scene_root == null: return false
 Engine.max_fps = 30
 var db := _ensure_db(scene_root)
 if db == null: return false
 if bool(db.get_meta("continent_built",false)): return true
 if not _build_tiles(db): return false
 for city in CITY_IDS:
  if not _build_city(db,String(city)): return false
 if not _build_nature(db): return false
 db.set_meta("continent_built",true)
 print("NEW_CONQUER_CONTINENT_READY: 3300x3300m tiles=121 cities=6 city=220x220 chunks=12,24,64")
 return true

static func build_single_city(scene_root: Node3D, city_id: String) -> bool:
 if scene_root == null or not CENTERS.has(city_id): return false
 var db := _ensure_db(scene_root)
 return _build_city(db,city_id) if db != null else false

static func _ensure_db(root: Node) -> Node:
 var found := root.find_child("OpenWorldDatabase",true,false)
 if found != null: return found
 var script := load(OWDB_SCRIPT) as Script
 if script == null:
  push_error("CONTINENT_OWDB_SCRIPT_MISSING")
  return null
 var db := Node.new()
 db.name = "OpenWorldDatabase"
 db.set_script(script)
 db.set("chunk_sizes",[12.0,24.0,64.0])
 db.set("threshold_ratio",1.0)
 db.set("chunk_load_range",3)
 db.set("batch_processing_enabled",true)
 db.set("batch_time_limit_ms",3.0)
 db.set("batch_interval_ms",50.0)
 db.set("auto_network_enabled",false)
 db.set("force_network_mode",2)
 root.add_child(db)
 return db

static func _build_tiles(db: Node) -> bool:
 var packed := load(COAST) as PackedScene
 if packed == null:
  push_error("CONTINENT_COAST_TSCN_MISSING: "+COAST)
  return false
 var count := 0
 for gx in range(-5,6):
  for gz in range(-5,6):
   var tile := Node3D.new()
   tile.name = "TerrainTile_%+03d_%+03d" % [gx,gz]
   tile.position = Vector3(gx*TILE_SIZE,0.0,gz*TILE_SIZE)
   tile.scale = Vector3.ONE
   tile.rotation.y = float(posmod(gx*3+gz*5+gx*gz,4))*PI*0.5
   tile.set_meta("tile_grid",Vector2i(gx,gz))
   var coast := packed.instantiate() as Node3D
   if coast == null: return false
   coast.name = "Coast"
   coast.scale = Vector3.ONE
   _strip_tests(coast,gx==0 and gz==0)
   _stamp_terrain(coast,false)
   _stamp_size(tile,64.0)
   tile.add_child(coast)
   db.add_child(tile)
   count += 1
 print("CONTINENT_TERRAIN_TILING_OK: tiles=",count," grid=11x11 spacing=300 scale=1 rotations=0/90/180/270 Player_removed=true Mushroomdog_removed=true")
 return count == 121

static func _strip_tests(root: Node, keep_environment: bool) -> void:
 for child in root.get_children().duplicate():
  var n := String(child.name).to_lower()
  if child is NavigationRegion3D:
   for nested in child.get_children().duplicate():
    child.remove_child(nested)
    root.add_child(nested)
   root.remove_child(child)
   child.free()
   continue
  if n=="player" or n=="componentlist" or n=="respawncomponent" or n.begins_with("mushroomdog") or (not keep_environment and (child is WorldEnvironment or n=="lights")):
   root.remove_child(child)
   child.free()
  else:
   _strip_tests(child,keep_environment)

static func _stamp_terrain(root: Node, loot_parent: bool) -> void:
 var loot := loot_parent or String(root.name).to_lower().begins_with("kelp")
 if root is Node3D:
  var n := root as Node3D
  n.set_meta("_owd_last_scale",n.scale)
  n.set_meta("_owd_last_size",12.0 if loot else 64.0)
 for child in root.get_children(): _stamp_terrain(child,loot)

static func _stamp_size(root: Node, size_m: float) -> void:
 if root is Node3D:
  var n := root as Node3D
  n.set_meta("_owd_last_scale",n.scale)
  n.set_meta("_owd_last_size",size_m)
 for child in root.get_children(): _stamp_size(child,size_m)

static func _build_city(db: Node, city_id: String) -> bool:
 if db.get_node_or_null(city_id) != null: return true
 var city := Node3D.new()
 city.name = city_id
 city.position = CENTERS[city_id]
 city.set_meta("city_bounds_m",Vector2(CITY_SIZE,CITY_SIZE))
 city.set_meta("city_chunk_size_m",64.0)
 city.set_meta("source_policy","world_clean_jdungeon3d_only")
 city.add_to_group("world_city")
 if city_id=="Market":
  city.add_to_group("safe_zone")
  city.set_meta("pvp_enabled",false)
  city.set_meta("monster_spawns_enabled",false)
 var ground := StaticBody3D.new()
 ground.name = city_id+"GroundCollider"
 var cs := CollisionShape3D.new()
 var box := BoxShape3D.new()
 box.size = Vector3(CITY_SIZE,0.4,CITY_SIZE)
 cs.shape = box
 cs.position.y = -0.2
 ground.add_child(cs)
 city.add_child(ground)
 for item in BUILDINGS:
  var model := _clean_model(String(item.path))
  if model == null:
   push_error("CITY_WORLDCLEAN_BUILDING_MISSING: "+String(item.path))
   return false
  model.name = city_id+"_"+String(item.id)
  model.scale = Vector3.ONE
  model.position = item.pos
  _building_collision(model)
  city.add_child(model)
 for item in PROPS:
  var prop := _clean_model(String(item.path))
  if prop == null:
   push_error("CITY_WORLDCLEAN_PROP_MISSING: "+String(item.path))
   return false
  prop.name = city_id+"_"+String(item.id)
  prop.scale = Vector3.ONE
  prop.position = item.pos
  city.add_child(prop)
 var destinations: Array = LINKS.get(city_id,[])
 for i in range(destinations.size()):
  var angle := TAU*float(i)/maxf(1.0,float(destinations.size()))
  _portal(city,String(destinations[i]),Vector3(cos(angle)*92.0,0.0,sin(angle)*92.0))
 _stamp_size(city,64.0)
 db.add_child(city)
 print("CONTINENT_CITY_REGISTERED: ",city_id," center=",CENTERS[city_id]," size=220x220 scale=1.0 buildings=4 source=world_clean chunk=64 safe=",city_id=="Market")
 return true

static func _clean_model(relative: String) -> Node3D:
 var path := ROOT+relative
 if not ResourceLoader.exists(path): return null
 var packed := load(path) as PackedScene
 return packed.instantiate() as Node3D if packed != null else null

static func _building_collision(model: Node3D) -> void:
 var bounds := _bounds(model)
 if bounds.size.length_squared() <= 0.001: return
 var body := StaticBody3D.new()
 body.name = "BuildingStaticBody"
 var shape := BoxShape3D.new()
 shape.size = bounds.size
 var collision := CollisionShape3D.new()
 collision.shape = shape
 collision.position = bounds.get_center()
 body.add_child(collision)
 model.add_child(body)

static func _portal(city: Node3D, destination: String, pos: Vector3) -> void:
 var area := Area3D.new()
 area.name = "Portal_To_"+destination
 area.position = pos
 area.collision_layer = 0
 area.collision_mask = 1
 var cs := CollisionShape3D.new()
 var shape := CylinderShape3D.new()
 shape.radius = 3.0
 shape.height = 4.0
 cs.shape = shape
 cs.position.y = 2.0
 area.add_child(cs)
 var label := Label3D.new()
 label.text = destination
 label.position.y = 4.0
 label.pixel_size = 0.012
 label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
 area.add_child(label)
 area.body_entered.connect(func(body: Node3D) -> void:
  if body.is_in_group("player"):
   var manager := area.get_tree().root.get_node_or_null("WorldMapManager")
   if manager != null: manager.call("travel_to_city",destination)
 )
 city.add_child(area)

static func _build_nature(db: Node) -> bool:
 var pine_pack := load(PINE) as PackedScene
 var trunk_pack := load(TRUNK) as PackedScene
 if pine_pack == null or trunk_pack == null:
  push_error("CONTINENT_WORLDCLEAN_TREE_MODELS_MISSING")
  return false
 var prototypes := {}
 for id in ROCKS:
  var rock := _rock_prototype(String(id))
  if rock == null:
   push_error("CONTINENT_APPROVED_ROCK_GLB_MISSING: "+String(id))
   return false
  prototypes[String(id)] = rock
 var rng := RandomNumberGenerator.new()
 rng.seed = 330024
 var tree_count := 0
 var rock_count := 0
 for city_id in CITY_IDS:
  var center: Vector3 = CENTERS[city_id]
  for i in range(16):
   var angle := TAU*float(i)/16.0+rng.randf_range(-0.16,0.16)
   var radius := rng.randf_range(510.0,650.0)
   var pos := center+Vector3(cos(angle)*radius,0.0,sin(angle)*radius)
   if not _nature_clearance(pos): continue
   var tree := (pine_pack if i%2==0 else trunk_pack).instantiate() as Node3D
   if tree != null:
    tree.name = "WildernessTree_%03d" % tree_count
    tree.scale = Vector3.ONE
    tree.position = pos
    tree.rotation.y = rng.randf_range(0.0,TAU)
    _stamp_size(tree,24.0)
    db.add_child(tree)
    tree_count += 1
   var rock := (prototypes[String(ROCKS[(i+tree_count)%ROCKS.size()])] as Node3D).duplicate(0) as Node3D
   if rock != null:
    rock.name = "WildernessRock_%03d" % rock_count
    rock.scale = Vector3.ONE
    rock.position = pos+Vector3(rng.randf_range(-18.0,18.0),0.0,rng.randf_range(-18.0,18.0))
    rock.rotation.y = rng.randf_range(0.0,TAU)
    _stamp_size(rock,24.0)
    db.add_child(rock)
    rock_count += 1
 var roads := [["TwinCity","PhoenixCastle"],["TwinCity","ApeMountain"],["TwinCity","DesertCity"],["TwinCity","BirdIsland"],["DesertCity","Market"]]
 for route in roads:
  var a: Vector3 = CENTERS[String(route[0])]
  var b: Vector3 = CENTERS[String(route[1])]
  var direction := (b-a).normalized()
  var side := Vector3(-direction.z,0.0,direction.x)
  for i in range(1,7):
   var pos := a.lerp(b,float(i)/7.0)+side*rng.randf_range(-42.0,42.0)
   if not _nature_clearance(pos): continue
   var tree := (pine_pack if i%2==0 else trunk_pack).instantiate() as Node3D
   if tree != null:
    tree.name = "RoadsideTree_%03d" % tree_count
    tree.scale = Vector3.ONE
    tree.position = pos
    tree.rotation.y = rng.randf_range(0.0,TAU)
    _stamp_size(tree,24.0)
    db.add_child(tree)
    tree_count += 1
   var rock := (prototypes[String(ROCKS[i%ROCKS.size()])] as Node3D).duplicate(0) as Node3D
   if rock != null:
    rock.name = "RoadsideRock_%03d" % rock_count
    rock.scale = Vector3.ONE
    rock.position = pos+side*8.0
    rock.rotation.y = rng.randf_range(0.0,TAU)
    _stamp_size(rock,24.0)
    db.add_child(rock)
    rock_count += 1
 print("CONTINENT_NATURE_READY: trees=",tree_count," rocks=",rock_count," natural_scale=1.0 chunk=24 routes=5")
 return tree_count>=60 and rock_count>=60

static func _nature_clearance(pos: Vector3) -> bool:
 if absf(pos.x)>1620.0 or absf(pos.z)>1620.0: return false
 for city_id in CITY_IDS:
  var c: Vector3 = CENTERS[city_id]
  if Vector2(pos.x-c.x,pos.z-c.z).length()<175.0: return false
 return true

static func release_rock_prototypes() -> int:
 var prototypes: Array[Node3D] = []
 for value in _rock_cache.values():
  if is_instance_valid(value) and value is Node3D:
   prototypes.append(value as Node3D)
 _rock_cache.clear()
 var released := 0
 for prototype in prototypes:
  if not is_instance_valid(prototype):
   continue
  var parent := prototype.get_parent()
  if is_instance_valid(parent):
   parent.remove_child(prototype)
  prototype.free()
  released += 1
 print("CONTINENT_ROCK_PROTOTYPES_RELEASED: count=",released," cache_cleared=true")
 return released

static func _rock_prototype(id: String) -> Node3D:
 if _rock_cache.has(id): return _rock_cache[id] as Node3D
 var path := ProjectSettings.globalize_path(ROCK_ROOT+id+".godot43.glb")
 if not FileAccess.file_exists(path): return null
 var doc := GLTFDocument.new()
 var state := GLTFState.new()
 if doc.append_from_file(path,state)!=OK: return null
 var model := doc.generate_scene(state) as Node3D
 if model != null: _rock_cache[id]=model
 return model

static func _bounds(root: Node3D) -> AABB:
 var result := AABB()
 var has := false
 for value in root.find_children("*","MeshInstance3D",true,false):
  var mesh := value as MeshInstance3D
  if mesh.mesh == null: continue
  var bounds: AABB = mesh.transform*mesh.get_aabb()
  result = bounds if not has else result.merge(bounds)
  has = true
 return result
