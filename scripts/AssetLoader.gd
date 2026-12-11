extends RefCounted
class_name AssetLoader

const DEFAULT_FALLBACK_ID := "boulder_01"
static var _catalog: Dictionary = {}
static var _prototypes: Dictionary = {}
static var _spawned_models: Array[Node] = []

static func _track_spawned_model(model: Node) -> void:
 for index in range(_spawned_models.size() - 1, -1, -1):
  if not is_instance_valid(_spawned_models[index]):
   _spawned_models.remove_at(index)
 if is_instance_valid(model):
  _spawned_models.append(model)

static func _free_node_tree(node: Node) -> void:
 if not is_instance_valid(node):
  return
 var children: Array[Node] = []
 for child in node.get_children():
  if is_instance_valid(child):
   children.append(child)
 for child in children:
  if not is_instance_valid(child):
   continue
  if child.get_parent() == node:
   node.remove_child(child)
  _free_node_tree(child)
 var parent := node.get_parent()
 if is_instance_valid(parent):
  parent.remove_child(node)
 node.free()

static func _node_tree_matches_tokens(root: Node, tokens: Array[String]) -> bool:
 if not is_instance_valid(root):
  return false
 var stack: Array[Node] = [root]
 while not stack.is_empty():
  var current: Node = stack.pop_back()
  if not is_instance_valid(current):
   continue
  var node_name := String(current.name)
  var asset_id := String(current.get_meta("asset_loader_asset_id", ""))
  for token in tokens:
   if node_name.contains(token) or asset_id.contains(token):
    return true
  for child in current.get_children():
   if is_instance_valid(child):
    stack.append(child)
 return false

static func release_spawned_models_by_name_tokens(tokens: Array[String]) -> int:
 var released := 0
 var tracked: Array[Node] = []
 for model in _spawned_models:
  if is_instance_valid(model):
   tracked.append(model)
 _spawned_models.clear()
 for model in tracked:
  if not is_instance_valid(model):
   continue
  if _node_tree_matches_tokens(model, tokens):
   _free_node_tree(model)
   released += 1
  elif is_instance_valid(model):
   _spawned_models.append(model)
 return released

static func _cache_root() -> String:
 var configured := OS.get_environment("HF_ASSET_CACHE_DIR")
 if configured.strip_edges() != "": return configured.simplify_path()
 return "res://assets/runtime_hf_cache"

static func _read_catalog() -> Dictionary:
 if not _catalog.is_empty(): return _catalog
 var path := _cache_root().path_join("twin_city_runtime_assets.json")
 if not (ResourceLoader.exists(path) if path.begins_with("res://") else FileAccess.file_exists(path)): return {}
 var f := FileAccess.open(path,FileAccess.READ)
 if f == null: return {}
 var parsed: Variant = JSON.parse_string(f.get_as_text())
 if typeof(parsed) == TYPE_DICTIONARY: _catalog = parsed
 return _catalog

static func load_model(asset_id: String, fallback_id: String = DEFAULT_FALLBACK_ID) -> Node3D:
 var catalog := _read_catalog()
 var actual_id := asset_id
 if not catalog.has(actual_id):
  if fallback_id.is_empty():
   push_error("AssetLoader: required asset is missing: " + asset_id)
   return null
  push_warning("AssetLoader: missing '%s'; trying explicit fallback '%s'." % [asset_id,fallback_id])
  actual_id = fallback_id
 if not catalog.has(actual_id): return null
 if _prototypes.has(actual_id):
  var cached_prototype: Node = _prototypes[actual_id] as Node
  if not is_instance_valid(cached_prototype):
   _prototypes.erase(actual_id)
  else:
   var cached_instance := (cached_prototype as Node3D).duplicate(0) as Node3D
   if is_instance_valid(cached_instance):
    cached_instance.set_meta("asset_loader_asset_id", actual_id)
    _track_spawned_model(cached_instance)
   return cached_instance
 var path := String(catalog[actual_id].get("path",""))
 var instance := _load_gltf(path)
 if instance == null and not fallback_id.is_empty() and actual_id != fallback_id:
  return load_model(fallback_id,"")
 if instance == null: return null
 instance.set_meta("asset_loader_asset_id", actual_id)
 var prototype := instance.duplicate(0) as Node3D
 if is_instance_valid(prototype):
  prototype.set_meta("asset_loader_asset_id", actual_id)
  _prototypes[actual_id] = prototype
 _track_spawned_model(instance)
 return instance

static func _load_gltf(path: String) -> Node3D:
 if path.is_empty(): return null
 var is_resource_path := path.begins_with("res://")
 if is_resource_path and ResourceLoader.exists(path):
  var imported_resource := ResourceLoader.load(path)
  var imported_scene := imported_resource as PackedScene
  if imported_scene != null:
   var imported_node := imported_scene.instantiate()
   if imported_node is Node3D:
    var imported_model := imported_node as Node3D
    _apply_vertex_color_pbr(imported_model)
    return imported_model
   if imported_node != null: imported_node.free()

 # A missing imported ResourceLoader entry is not proof that the source GLB
 # is absent. Runtime catalogs and headless previews may need the raw GLTF path.
 if not (ResourceLoader.exists(path) or FileAccess.file_exists(path)):
  push_warning("AssetLoader: GLB source file is missing: " + path)
  return null

 var doc := GLTFDocument.new()
 var state := GLTFState.new()
 var err: Error = ERR_CANT_OPEN
 if OS.get_name() == "Android" or is_resource_path:
  var file_bytes := FileAccess.get_file_as_bytes(path)
  if file_bytes.is_empty():
   push_warning("AssetLoader: GLB bytes unavailable for fallback: " + path)
   return null
  var base_path := "" if OS.get_name() == "Android" and is_resource_path else path.get_base_dir().trim_suffix("/") + "/"
  err = doc.append_from_buffer(file_bytes,base_path,state)
 else:
  err = doc.append_from_file(path,state)
 if err != OK:
  push_warning("AssetLoader: GLB import failed (%s): %s" % [err,path])
  return null
 var node: Node = doc.generate_scene(state)
 if node == null or not node is Node3D:
  if node != null: node.free()
  return null
 var model := node as Node3D
 _apply_vertex_color_pbr(model)
 return model

static func _apply_vertex_color_pbr(root: Node) -> void:
 var stack: Array[Node] = [root]
 while not stack.is_empty():
  var current: Node = stack.pop_back()
  if is_instance_valid(current) and current is MeshInstance3D:
   var mesh_instance := current as MeshInstance3D
   if is_instance_valid(mesh_instance) and mesh_instance.mesh != null:
    for surface in range(mesh_instance.mesh.get_surface_count()):
     var arrays: Array = mesh_instance.mesh.surface_get_arrays(surface)
     var has_vertex_colors := arrays.size() > Mesh.ARRAY_COLOR and arrays[Mesh.ARRAY_COLOR] != null
     var source = mesh_instance.get_active_material(surface)
     # Preserve imported PBR albedo and textures. Vertex colors are only an albedo
     # source when this exact mesh surface actually contains a color array.
     if source is StandardMaterial3D:
      var material := source as StandardMaterial3D
      material.vertex_color_use_as_albedo = has_vertex_colors
      material.metallic = maxf(material.metallic, 0.22)
      material.roughness = clampf(material.roughness, 0.16, 0.82)
      mesh_instance.set_surface_override_material(surface, material)
     elif has_vertex_colors:
      var material := StandardMaterial3D.new()
      material.vertex_color_use_as_albedo = true
      mesh_instance.set_surface_override_material(surface, material)
  for child in current.get_children():
   stack.append(child)

static func clear_cached_prototypes() -> void:
 var spawned_to_release: Array[Node] = []
 for spawned_model in _spawned_models:
  if is_instance_valid(spawned_model):
   spawned_to_release.append(spawned_model)
 _spawned_models.clear()
 var prototypes_to_release: Array[Node] = []
 for prototype in _prototypes.values():
  if is_instance_valid(prototype):
   prototypes_to_release.append(prototype)
 _prototypes.clear()
 _catalog.clear()
 for spawned_model in spawned_to_release:
  _free_node_tree(spawned_model)
 for prototype in prototypes_to_release:
  _free_node_tree(prototype)

static func _force_skeleton_transforms(node: Node) -> void:
 # force_update_transform is valid only for Node3D instances inside the SceneTree.
 # Detached imported prototypes are measured using their local transform chain.
 if node.is_inside_tree():
  if node is Node3D:
   (node as Node3D).force_update_transform()
  if node is Skeleton3D:
   var rig := node as Skeleton3D
   rig.force_update_all_bone_transforms()
 for child in node.get_children():
  _force_skeleton_transforms(child)

static func fit_height(model: Node3D, target_height: float) -> float:
 if model.is_inside_tree():
  _force_skeleton_transforms(model)
 var bounds := _measure_bounds(model,Transform3D.IDENTITY)
 if bounds.size.y <= 0.0001:
  push_warning("AssetLoader: empty AABB; cannot scale " + model.name)
  return 1.0
 var factor := target_height / bounds.size.y
 model.scale = model.scale * Vector3.ONE * factor
 if model.is_inside_tree():
  model.force_update_transform()
  _force_skeleton_transforms(model)
 var final_bounds := _measure_bounds(model,Transform3D.IDENTITY)
 if final_bounds.size.y > 0.0001:
  var correction := target_height / final_bounds.size.y
  model.scale *= correction
  factor *= correction
  if model.is_inside_tree():
   model.force_update_transform()
   _force_skeleton_transforms(model)
  final_bounds = _measure_bounds(model,Transform3D.IDENTITY)
 model.position.y -= final_bounds.position.y
 print("ASSET_HEIGHT_NORMALIZED: model=",model.name," target=",target_height," measured=",final_bounds.size.y," skeleton_bones_included=true factor=",factor)
 return factor

static func _measure_bounds(node: Node, parent_xform: Transform3D) -> AABB:
 if not is_instance_valid(node):
  return AABB()
 var result := AABB()
 var has_bounds := false
 var xform: Transform3D = parent_xform * node.transform if node is Node3D else parent_xform
 if is_instance_valid(node) and node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
  var a := (node as MeshInstance3D).get_aabb()
  for i in range(8):
   var corner := a.position + Vector3((a.size.x if (i&1)!=0 else 0.0),(a.size.y if (i&2)!=0 else 0.0),(a.size.z if (i&4)!=0 else 0.0))
   var point: Vector3 = xform * corner
   if not has_bounds: result=AABB(point,Vector3.ZERO); has_bounds=true
   else: result=result.expand(point)
 if node is Skeleton3D:
  var rig := node as Skeleton3D
  rig.force_update_all_bone_transforms()
  for bone_index in range(rig.get_bone_count()):
   var bone_point: Vector3 = xform * rig.get_bone_global_pose(bone_index).origin
   if not has_bounds: result=AABB(bone_point,Vector3.ZERO); has_bounds=true
   else: result=result.expand(bone_point)
 for child in node.get_children():
  var child_bounds := _measure_bounds(child,xform)
  if child_bounds.size.length_squared() > 0.0 or child is MeshInstance3D:
   if not has_bounds: result=child_bounds; has_bounds=true
   else: result=result.merge(child_bounds)
 return result
