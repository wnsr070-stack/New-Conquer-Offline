extends SceneTree
const AUTOLOAD_ORDER := ["GameSettings","GlobalEconomy","GameState","GearDatabase","ClassSystem","GearSystem","EquipmentVisualManager","CombatSystem","SkillSystem","ForgingSystem","MountSystem","QuestSystem","NPCMerchantSystem","LootDropManager","WorldNavigationSystem","WorldMapManager","AuraAndVFXManager","AudioManager","SimulatedPlayersSystem","ItemUseSystem"]
const AUDIT_SCENE := "res://scenes/TwinCity.tscn"
var _world: Node3D
var _hero: CharacterBody3D
var _hud: Node
var _failures := 0
func _initialize() -> void:
 call_deferred("_run_audit")
func _run_audit() -> void:
 print("[AUDIT_BEGIN] mode=diagnostic_only engine=",Engine.get_version_info().string)
 _audit_autoloads()
 var packed := load(AUDIT_SCENE) as PackedScene
 if packed == null:
  _fail("[AUDIT_SCENE] unable_to_load="+AUDIT_SCENE)
  _finish()
  return
 _world = packed.instantiate() as Node3D
 if _world == null:
  _fail("[AUDIT_SCENE] root_is_not_Node3D")
  _finish()
  return
 root.add_child(_world)
 for frame in range(5):
  await process_frame
 _hero = _find_hero()
 _hud = _find_named(root,"MobileHUD")
 if _hero == null:
  var hero_script := load("res://scripts/HeroController.gd") as Script
  if hero_script != null:
   _hero = hero_script.new() as CharacterBody3D
   if _hero != null:
    _hero.name = "AuditPlayableHero"
    _world.add_child(_hero)
    _hero.global_position = Vector3(0.0,0.2,-49.0)
 if _hud == null:
  var hud_scene := load("res://scenes/MobileHUD.tscn") as PackedScene
  if hud_scene != null:
   _hud = hud_scene.instantiate()
   root.add_child(_hud)
 for frame in range(5):
  await process_frame
 _hero = _find_hero() if _hero == null else _hero
 _hud = _find_named(root,"MobileHUD") if _hud == null else _hud
 await _audit_joystick()
 _audit_camera()
 await _audit_collision()
 await _audit_quest()
 _audit_systems()
 _audit_disk_size()
 _finish()
func _audit_autoloads() -> void:
 var actual: Array[String] = []
 for child in root.get_children():
  if String(child.name) in AUTOLOAD_ORDER:
   actual.append(String(child.name))
 var missing: Array[String] = []
 var misplaced: Array[String] = []
 for index in range(AUTOLOAD_ORDER.size()):
  var name: String = str(AUTOLOAD_ORDER[index])
  var node := root.get_node_or_null(NodePath("/root/"+name))
  if node == null:
   missing.append(name)
  elif index >= actual.size() or actual[index] != name:
   misplaced.append(name+"@"+str(index))
 var passed := missing.is_empty() and misplaced.is_empty() and actual.size() == AUTOLOAD_ORDER.size()
 print("[AUDIT_AUTOLOADS] expected=20 found=",actual.size()," order_match=",passed," missing=",missing," misplaced=",misplaced," actual=",actual)
 if not passed:
  _failures += 1
func _find_named(parent: Node, wanted: String) -> Node:
 if parent == null:
  return null
 if String(parent.name) == wanted:
  return parent
 return parent.find_child(wanted,true,false)
func _find_hero() -> CharacterBody3D:
 var named := _find_named(root,"PlayableHero")
 if named is CharacterBody3D:
  return named as CharacterBody3D
 var legacy := _find_named(root,"TwinCityPlayableHero")
 if legacy is CharacterBody3D:
  return legacy as CharacterBody3D
 var grouped := root.find_children("*","CharacterBody3D",true,false)
 for candidate in grouped:
  if candidate.is_in_group("player"):
   return candidate as CharacterBody3D
 return null
func _audit_joystick() -> void:
 var joystick := _find_named(root,"VirtualJoystick") as Control
 if joystick == null or _hero == null:
  print("[AUDIT_JOYSTICK] status=FAIL joystick_found=",joystick != null," hero_found=",_hero != null," input=unavailable displacement=0.000")
  _failures += 1
  return
 var center := joystick.get_global_rect().get_center()
 var radius := maxf(24.0,minf(joystick.size.x,joystick.size.y)*0.41)
 var start := _hero.global_position
 var touch := InputEventScreenTouch.new()
 touch.index = 77
 touch.position = center
 touch.pressed = true
 Input.parse_input_event(touch)
 var drag := InputEventScreenDrag.new()
 drag.index = 77
 drag.position = center+Vector2(radius,0.0)
 drag.relative = Vector2(radius,0.0)
 Input.parse_input_event(drag)
 for frame in range(10):
  await physics_frame
 var vector := Vector2.ZERO
 if _hero.get("_virtual_joystick_input") is Vector2:
  vector = _hero.get("_virtual_joystick_input")
 var displacement := start.distance_to(_hero.global_position)
 var passed := vector.length() > 0.05 and displacement > 0.1
 print("[AUDIT_JOYSTICK] status=",("PASS" if passed else "FAIL")," input=",vector," displacement_m=",snappedf(displacement,0.001)," center=",center)
 var release := InputEventScreenTouch.new()
 release.index = 77
 release.position = center
 release.pressed = false
 Input.parse_input_event(release)
 if not passed:
  _failures += 1
func _audit_camera() -> void:
 if _hero == null or not _hero.has_method("_rotate_camera") or not is_instance_valid(_hero.get("camera_pivot")):
  print("[AUDIT_CAMERA] status=FAIL reason=hero_camera_or_rotate_method_missing pitch_min=NA pitch_max=NA")
  _failures += 1
  return
 var pivot := _hero.get("camera_pivot") as Node3D
 pivot.rotation_degrees.x = 0.0
 _hero.call("_rotate_camera",Vector2(0.0,10000.0))
 var low := pivot.rotation_degrees.x
 _hero.call("_rotate_camera",Vector2(0.0,-20000.0))
 var high := pivot.rotation_degrees.x
 _hero.call("_rotate_camera",Vector2(10000.0,0.0))
 var yaw_after_right := pivot.rotation_degrees.y
 _hero.call("_rotate_camera",Vector2(-20000.0,0.0))
 var yaw_after_left := pivot.rotation_degrees.y
 var passed := low <= -65.0 and high >= 30.0
 print("[AUDIT_CAMERA] status=",("PASS" if passed else "FAIL")," pitch_min_deg=",snappedf(low,0.01)," pitch_max_deg=",snappedf(high,0.01)," yaw_right_deg=",snappedf(yaw_after_right,0.01)," yaw_left_deg=",snappedf(yaw_after_left,0.01)," sky_target=30 ground_target=-65")
 if not passed:
  _failures += 1
func _is_building_mesh(mesh: MeshInstance3D) -> bool:
 var label := String(mesh.name).to_lower()
 for word in ["building","house","palace","tower","pagoda","column","wall","temple","shop","gate","pavilion","inn","hall","market"]:
  if label.contains(word):
   return true
 return false
func _world_mesh_aabb(mesh: MeshInstance3D) -> AABB:
 var local := mesh.get_aabb()
 var result := AABB()
 for index in range(8):
  var point := local.position+Vector3(local.size.x if (index&1)!=0 else 0.0,local.size.y if (index&2)!=0 else 0.0,local.size.z if (index&4)!=0 else 0.0)
  point = mesh.global_transform*point
  result = AABB(point,Vector3.ZERO) if index == 0 else result.expand(point)
 return result
func _mesh_has_collision(mesh: MeshInstance3D) -> bool:
 var cursor: Node = mesh
 while cursor != null and cursor != _world:
  if cursor is StaticBody3D and not cursor.find_children("*","CollisionShape3D",true,false).is_empty():
   return true
  for child in cursor.get_children():
   if child is StaticBody3D and not child.find_children("*","CollisionShape3D",true,false).is_empty():
    return true
  cursor = cursor.get_parent()
 return false
func _audit_collision() -> void:
 var meshes := _world.find_children("*","MeshInstance3D",true,false)
 var buildings: Array[MeshInstance3D] = []
 var protected := 0
 var nearest: MeshInstance3D
 var nearest_distance := INF
 for candidate in meshes:
  var mesh := candidate as MeshInstance3D
  if mesh.mesh == null or not _is_building_mesh(mesh):
   continue
  var bounds := _world_mesh_aabb(mesh)
  if bounds.size.y < 2.0:
   continue
  buildings.append(mesh)
  if _mesh_has_collision(mesh):
   protected += 1
  if _hero != null:
   var distance := _hero.global_position.distance_to(bounds.get_center())
   if distance < nearest_distance:
    nearest_distance = distance
    nearest = mesh
 var unprotected := buildings.size()-protected
 var ratio := 100.0*float(protected)/float(maxi(1,buildings.size()))
 var blocked := false
 if nearest != null and _hero != null:
  var box := _world_mesh_aabb(nearest)
  var center := box.get_center()
  var direction := Vector3(center.x-_hero.global_position.x,0.0,center.z-_hero.global_position.z).normalized()
  if direction.length_squared() < 0.01:
   direction = Vector3.FORWARD
  var half_extent := maxf(box.size.x,box.size.z)*0.5
  var original_position := _hero.global_position
  var original_physics := _hero.is_physics_processing()
  _hero.set_physics_process(false)
  _hero.global_position = center-direction*(half_extent+2.0)+Vector3.UP*0.2
  var start := _hero.global_position
  for frame in range(30):
   _hero.velocity = direction*7.0
   _hero.move_and_slide()
   await physics_frame
  var moved := start.distance_to(_hero.global_position)
  var remaining := _hero.global_position.distance_to(center)
  blocked = _mesh_has_collision(nearest) and moved < 4.5 and remaining >= half_extent-0.1
  _hero.global_position = original_position
  _hero.velocity = Vector3.ZERO
  _hero.set_physics_process(original_physics)
 var passed := not buildings.is_empty() and unprotected == 0 and blocked
 print("[AUDIT_COLLISION] status=",("PASS" if passed else "FAIL")," buildings=",buildings.size()," protected=",protected," unprotected=",unprotected," protection_pct=",snappedf(ratio,0.01)," nearest=",nearest.name if nearest != null else "none"," approach_blocked=",blocked)
 if not passed:
  _failures += 1
func _audit_quest() -> void:
 var quest := root.get_node_or_null("QuestSystem")
 var combat := root.get_node_or_null("CombatSystem")
 var state := root.get_node_or_null("GameState")
 if quest == null or combat == null or state == null or not combat.has_signal("monster_killed") or not quest.has_method("accept_quest"):
  print("[AUDIT_QUEST] status=FAIL reason=quest_combat_or_state_unavailable")
  _failures += 1
  return
 var original_data: Dictionary = state.player_data.duplicate(true)
 var active: Dictionary = state.player_data.get("active_quests",{}).duplicate(true)
 var completed: Array = state.player_data.get("completed_quests",[]).duplicate(true)
 state.player_data["level"] = maxi(5,int(state.player_data.get("level",1)))
 active.erase("novice_2")
 completed.erase("novice_2")
 state.player_data["active_quests"] = active
 state.player_data["completed_quests"] = completed
 var accepted: bool = quest.accept_quest("novice_2")
 var connected: bool = combat.monster_killed.is_connected(Callable(quest, "_on_monster_killed"))
 var before := int(state.player_data.get("active_quests",{}).get("novice_2",{}).get("progress",0))
 var monster := Node3D.new()
 monster.name = "AuditMonster"
 root.add_child(monster)
 combat.emit_signal("monster_killed",monster)
 await process_frame
 var after := int(state.player_data.get("active_quests",{}).get("novice_2",{}).get("progress",0))
 var passed: bool = accepted and connected and after > before
 print("[AUDIT_QUEST] status=",("PASS" if passed else "FAIL")," accepted=",accepted," signal_connected=",connected," progress_before=",before," progress_after=",after," quest=novice_2")
 monster.queue_free()
 state.player_data = original_data
 state.save_game()
 if not passed:
  _failures += 1
func _has_any_method(node: Node, names: Array[String]) -> bool:
 if node == null:
  return false
 for method_name in names:
  if node.has_method(method_name):
   return true
 return false
func _audit_systems() -> void:
 var gear := root.get_node_or_null("GearSystem")
 var mounts := root.get_node_or_null("MountSystem")
 var skills := root.get_node_or_null("SkillSystem")
 var merchants := root.get_node_or_null("NPCMerchantSystem")
 var state := root.get_node_or_null("GameState")
 var gear_ok := _has_any_method(gear,["equip_item","get_equipment_stats","get_equipped_stats"])
 var mount_ok := _has_any_method(mounts,["bind_hero","get_mount_catalog","get_available_mounts"])
 var skill_ok := _has_any_method(skills,["get_available_skills","use_skill"])
 var merchant_ok := _has_any_method(merchants,["get_shop_inventory","buy_item","sell_item"])
 var save_ok := false
 var save_note := "state_missing"
 if state != null and state.has_method("_write_save_now") and state.has_method("_load_save"):
  var save_path := String(state.SAVE_PATH)
  var existed := FileAccess.file_exists(save_path)
  var old_bytes := FileAccess.get_file_as_bytes(save_path) if existed else PackedByteArray()
  var gold_before := int(state.gold)
  state.save_game()
  var wrote := bool(state.call("_write_save_now"))
  state.call("_load_save")
  save_ok = wrote and int(state.gold) == gold_before and state.initialized
  if existed:
   var restore := FileAccess.open(save_path,FileAccess.WRITE)
   if restore != null:
    restore.store_buffer(old_bytes)
    restore.close()
  else:
   DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))
  save_note = "write="+str(wrote)+" reload_gold_stable="+str(save_ok)
 var passed := gear_ok and mount_ok and skill_ok and merchant_ok and save_ok
 print("[AUDIT_SYSTEMS] status=",("PASS" if passed else "FAIL")," GearSystem=",gear_ok," MountSystem=",mount_ok," SkillSystem=",skill_ok," NPCMerchantSystem=",merchant_ok," GameState_save_load=",save_ok," save_detail=",save_note)
 if not passed:
  _failures += 1
func _walk_disk(path: String, files: Array[Dictionary]) -> void:
 var directory := DirAccess.open(path)
 if directory == null:
  return
 for file_name in directory.get_files():
  var full_path := path.path_join(file_name)
  var handle := FileAccess.open(full_path,FileAccess.READ)
  if handle != null:
   files.append({"path":full_path,"bytes":handle.get_length()})
   handle.close()
 for dir_name in directory.get_directories():
  if dir_name in [".git",".cache",".venv"]:
   continue
  _walk_disk(path.path_join(dir_name),files)
func _audit_disk_size() -> void:
 var project_path := ProjectSettings.globalize_path("res://")
 var files: Array[Dictionary] = []
 _walk_disk(project_path,files)
 var total := 0
 for entry in files:
  total += int(entry.bytes)
 files.sort_custom(func(a: Dictionary,b: Dictionary) -> bool: return int(a.bytes)>int(b.bytes))
 print("[AUDIT_DISK_SIZE] total_mb=",snappedf(float(total)/1000000.0,0.01)," files=",files.size()," largest_15_begin")
 for index in range(mini(15,files.size())):
  var entry: Dictionary = files[index]
  print("[AUDIT_DISK_SIZE_FILE] rank=",index+1," mb=",snappedf(float(entry.bytes)/1000000.0,0.001)," path=",String(entry.path).trim_prefix(project_path))
 print("[AUDIT_DISK_SIZE] largest_15_end")
func _fail(message: String) -> void:
 _failures += 1
 push_error(message)
func _finish() -> void:
 print("[AUDIT_SUMMARY] findings=",_failures," mode=diagnostic_only")
 print("[AUDIT_COMPLETE] markers=AUDIT_AUTOLOADS,AUDIT_JOYSTICK,AUDIT_CAMERA,AUDIT_COLLISION,AUDIT_QUEST,AUDIT_SYSTEMS,AUDIT_DISK_SIZE")
 quit(0)
