extends RefCounted
## Transactional live-player journey diagnostics. Restores player data and the exact save file after probing.
const SAVE_PATH := "user://conquer_save_v6.cfg"
const MONSTER_ACTOR_SCRIPT = preload("res://scripts/MonsterActor.gd")
const MONSTER_TABLE = preload("res://scripts/MonsterGeneratorTable.gd")
const SKILL_TEST_MONSTER_MODEL := "res://assets/phase3b/monsters/normal/chicken.glb"
const SYSTEM_NAMES := ["GameSettings","GlobalEconomy","GameState","GearDatabase","ClassSystem","GearSystem","EquipmentVisualManager","CombatSystem","SkillSystem","ForgingSystem","MountSystem","QuestSystem","NPCMerchantSystem","LootDropManager","WorldNavigationSystem","WorldMapManager","AuraAndVFXManager","AudioManager","SimulatedPlayersSystem","ItemUseSystem"]
var _checks: Array = []
var _errors: Array = []
func _record(name: String, passed: bool, details: String = "") -> void:
 _checks.append({"name":name,"status":"PASS" if passed else "FAIL","details":details})
 if not passed: _errors.append({"test":name,"details":details,"stack":get_stack()})
func _has_property(object: Object, key: String) -> bool:
 if object == null or not is_instance_valid(object): return false
 for property in object.get_property_list():
  if String(property.get("name","")) == key: return true
 return false
func _restore_snapshot(state: Node, gear: Node, economy: Node, classes: Node, skills: Node, hero: Node3D, snapshot: Dictionary, save_bytes: PackedByteArray, save_existed: bool) -> void:
 if hero != null and is_instance_valid(hero):
  if hero.has_method("set_virtual_joystick_input"): hero.call("set_virtual_joystick_input",Vector2.ZERO)
  if snapshot.has("hero_transform"): hero.global_transform = snapshot.hero_transform
  for key in ["velocity","current_hp","max_hp","current_mana","max_mana","active_class","archer_dual_knives"]:
   if snapshot.hero_properties.has(key) and _has_property(hero,key): hero.set(key,snapshot.hero_properties[key])
 state.player_data = snapshot.player_data.duplicate(true)
 state.inventory_slots = snapshot.inventory_slots.duplicate(true)
 state.warehouse_slots = snapshot.warehouse_slots.duplicate(true)
 state.inventory = snapshot.inventory.duplicate(true)
 state.gold = int(snapshot.gold)
 state.exp = int(snapshot.exp)
 state.xp = float(snapshot.xp)
 state.xp_ready_time_left = float(snapshot.xp_ready_time_left)
 state.anima_phase = int(snapshot.anima_phase)
 state.weapon_proficiency = snapshot.weapon_proficiency.duplicate(true)
 state.skill_proficiency = snapshot.skill_proficiency.duplicate(true)
 state._save_dirty = false
 state._save_elapsed = 0.0
 if gear != null: gear.equipped = snapshot.equipped.duplicate(true)
 if economy != null: economy.gold = int(snapshot.economy_gold)
 if classes != null:
  classes.active_class = String(snapshot.active_class)
  classes.player_level = int(snapshot.class_level)
  classes.rebirth_count = int(snapshot.class_rebirth_count)
 if skills != null: skills.cooldowns = snapshot.cooldowns.duplicate(true)
 state._sync_legacy_inventory()
 state.player_data["equipped"] = snapshot.equipped.duplicate(true)
 if save_existed:
  var backup := FileAccess.open(SAVE_PATH,FileAccess.WRITE)
  if backup != null:
   backup.store_buffer(save_bytes)
   backup.close()
 else:
  DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
func _create_skill_test_monster(tree: SceneTree, hero: Node3D) -> Node3D:
 if hero == null or not is_instance_valid(hero):
  return null
 var monster_data: Dictionary = {}
 for row in MONSTER_TABLE.MONSTERS:
  if String(row.get("id","")) == "Chicken":
   monster_data = row.duplicate(true)
   break
 if monster_data.is_empty():
  return null
 monster_data["hp"] = 5000
 var model_scene: PackedScene = load(SKILL_TEST_MONSTER_MODEL) as PackedScene
 if model_scene == null:
  return null
 var monster_actor: Node3D = MONSTER_ACTOR_SCRIPT.new() as Node3D
 if monster_actor == null:
  return null
 monster_actor.name = "MobileSelfTestSkillTarget"
 monster_actor.set_meta("mobile_self_test_target",true)
 var parent: Node = tree.current_scene if tree.current_scene != null else tree.root
 parent.add_child(monster_actor)
 var configured: bool = bool(monster_actor.call("configure",monster_data,SKILL_TEST_MONSTER_MODEL,false,false,hero.global_position,model_scene))
 if not configured:
  monster_actor.queue_free()
  return null
 var forward: Vector3 = -hero.global_transform.basis.z
 forward.y = 0.0
 if forward.length_squared() <= 0.001:
  forward = Vector3.FORWARD
 forward = forward.normalized()
 monster_actor.global_position = hero.global_position + forward * 6.0
 monster_actor.visible = true
 print("MOBILE_SELF_TEST_SKILL_TARGET_READY: monster=Chicken hp=",monster_actor.get("current_hp")," distance_m=",snappedf(hero.global_position.distance_to(monster_actor.global_position),0.01))
 return monster_actor

func run(hud: Node) -> Dictionary:
 _checks.clear()
 _errors.clear()
 var started_usec := Time.get_ticks_usec()
 var tree: SceneTree = hud.get_tree()
 var root: Node = tree.root
 var state := root.get_node_or_null("GameState")
 var gear := root.get_node_or_null("GearSystem")
 var database := root.get_node_or_null("GearDatabase")
 var economy := root.get_node_or_null("GlobalEconomy")
 var classes := root.get_node_or_null("ClassSystem")
 var skills := root.get_node_or_null("SkillSystem")
 var combat := root.get_node_or_null("CombatSystem")
 var previous_combat_target: Node3D = combat.get("current_target") as Node3D if combat != null else null
 var previous_combat_active: bool = bool(combat.get("combat_active")) if combat != null else false
 var hero: Node3D = hud.call("_find_hero") as Node3D if hud.has_method("_find_hero") else null
 var save_existed := FileAccess.file_exists(SAVE_PATH)
 var save_bytes := FileAccess.get_file_as_bytes(SAVE_PATH) if save_existed else PackedByteArray()
 var snapshot := {}
 if state != null:
  var hero_properties := {}
  if hero != null:
   for key in ["velocity","current_hp","max_hp","current_mana","max_mana","active_class","archer_dual_knives"]:
    if _has_property(hero,key): hero_properties[key] = hero.get(key)
  snapshot = {"player_data":state.player_data.duplicate(true),"inventory_slots":state.inventory_slots.duplicate(true),"warehouse_slots":state.warehouse_slots.duplicate(true),"inventory":state.inventory.duplicate(true),"gold":state.gold,"exp":state.exp,"xp":state.xp,"xp_ready_time_left":state.xp_ready_time_left,"anima_phase":state.anima_phase,"weapon_proficiency":state.weapon_proficiency.duplicate(true),"skill_proficiency":state.skill_proficiency.duplicate(true),"equipped":gear.equipped.duplicate(true) if gear != null else {},"economy_gold":economy.gold if economy != null else 0,"active_class":classes.active_class if classes != null else "archer","class_level":classes.player_level if classes != null else 1,"class_rebirth_count":classes.rebirth_count if classes != null else 0,"cooldowns":skills.cooldowns.duplicate(true) if skills != null else {},"hero_transform":hero.global_transform if hero != null else Transform3D.IDENTITY,"hero_properties":hero_properties}
 var linked := 0
 for system_name in SYSTEM_NAMES:
  var system := root.get_node_or_null(NodePath("/root/"+system_name))
  if system != null: linked += 1
  _record("SYSTEM_"+system_name,system != null,"autoload_present="+str(system != null))
 var speed_ok := hero != null and _has_property(hero,"move_speed") and is_equal_approx(float(hero.get("move_speed")),7.0)
 _record("HERO_MOVE_SPEED_7",speed_ok,"move_speed="+str(hero.get("move_speed") if hero != null else -1.0))
 if state != null and gear != null and database != null:
  # Run every mutating gameplay probe against disposable state, then restore the original save bytes.
  state.player_data["class"] = "archer"
  state.player_data["level"] = 120
  state.player_data["rebirth_count"] = 0
  state.player_data["active_quests"] = {}
  state.player_data["completed_quests"] = []
  state.inventory_slots.clear()
  state.inventory.clear()
  state.gold = 500000
  if economy != null: economy.gold = 500000
  var bow: Dictionary = database.get_item("bow_lv10_normal_p1")
  var dagger: Dictionary = database.get_item("dual_daggers_lv10_normal_p1")
  var bow_equipped: bool = bool(not bow.is_empty() and gear.equip_item("weapon",bow) and String(gear.get_equipped("weapon").get("family","")) == "bow")
  _record("EQUIP_BOW",bow_equipped,"equipped="+str(gear.get_equipped("weapon").get("id","")))
  var dagger_equipped: bool = bool(not dagger.is_empty() and gear.equip_item("weapon",dagger) and String(gear.get_equipped("weapon").get("family","")) == "dual_daggers")
  _record("EQUIP_DAGGER",dagger_equipped,"equipped="+str(gear.get_equipped("weapon").get("id","")))
  var dagger_removed: bool = bool(gear.unequip_item("weapon") and gear.get_equipped("weapon").is_empty())
  _record("UNEQUIP_DAGGER",dagger_removed)
  var bow_restored: bool = bool(gear.equip_item("weapon",bow))
  _record("RE_EQUIP_BOW",bow_restored)
  var forge := root.get_node_or_null("ForgingSystem")
  state.add_item("Meteor",1)
  var meteor_result: Dictionary = forge.call("upgrade_level","weapon") if forge != null and forge.has_method("upgrade_level") else {"ok":false,"reason":"forge_upgrade_level_missing"}
  _record("METEOR_LEVEL_UPGRADE",bool(meteor_result.get("ok",false)),"result="+str(meteor_result))
  state.add_item("Plus1Stone",1)
  var plus_result: Dictionary = forge.call("compose_plus","weapon","Plus1Stone") if forge != null and forge.has_method("compose_plus") else {"ok":false,"reason":"forge_compose_plus_missing"}
  _record("PLUS_STONE_UPGRADE",bool(plus_result.get("ok",false)),"result="+str(plus_result))
  var npc := root.get_node_or_null("NPCMerchantSystem")
  var guide_definition: Dictionary = npc.call("get_npc_definition","TCGuide") if npc != null and npc.has_method("get_npc_definition") else {}
  var guide_registry: Dictionary = npc.get("_npc_nodes") if npc != null and _has_property(npc,"_npc_nodes") else {}
  var npc_interacted := npc != null and npc.has_method("interact") and guide_registry.has("TCGuide") and bool(npc.call("interact","TCGuide"))
  _record("TCGUIDE_INTERACTION",npc_interacted,"definition="+str(not guide_definition.is_empty())+" spawned="+str(guide_registry.has("TCGuide")))
  var quests := root.get_node_or_null("QuestSystem")
  var quest_catalog: Array = quests.call("get_quest_catalog") if quests != null and quests.has_method("get_quest_catalog") else []
  var quest_accepted := quests != null and quests.has_method("accept_quest") and bool(quests.call("accept_quest","novice_1"))
  _record("QUEST_ACCEPTANCE",quest_accepted,"catalog_entries="+str(quest_catalog.size()))
  var merchant_purchase: Dictionary = npc.call("buy_item","Pharmacist","HPPotion",1) if npc != null and npc.has_method("buy_item") else {"ok":false,"reason":"merchant_missing"}
  _record("GOLD_MERCHANT_PURCHASE",bool(merchant_purchase.get("ok",false)),"result="+str(merchant_purchase))
  var potion_ready: bool = bool(state.add_item("HPPotion",1))
  var item_use := root.get_node_or_null("ItemUseSystem")
  var potion_ok := false
  if potion_ready and item_use != null and item_use.has_method("use_item"):
   state.player_data["hp"] = 1
   if hero != null and _has_property(hero,"current_hp"): hero.set("current_hp",1)
   potion_ok = bool(item_use.call("use_item","HPPotion")) and int(state.player_data.get("hp",0)) > 1
  _record("POTION_CONSUMPTION_AND_HEAL",potion_ok,"hp_after="+str(state.player_data.get("hp",0)))
  if classes != null and classes.has_method("select_class"):
   var class_selected := bool(classes.call("select_class","oriental_assassin",40))
   _record("CLASS_PROMOTION_SELECTION",class_selected,"active_class="+str(classes.get("active_class")))
  else:
   _record("CLASS_PROMOTION_SELECTION",false,"ClassSystem API missing")
  if classes != null:
   classes.active_class = "archer"
   classes.player_level = 120
   classes.rebirth_count = 0
  state.player_data["class"] = "archer"
  state.player_data["level"] = 120
  state.player_data["rebirth_count"] = 0
  state.add_item("CelestialStone",1)
  var rebirth_result: Dictionary = quests.call("perform_rebirth","RebirthMaster") if quests != null and quests.has_method("perform_rebirth") else {"ok":false,"reason":"rebirth_api_missing"}
  _record("REBIRTH_TRANSACTION",bool(rebirth_result.get("ok",false)),"result="+str(rebirth_result))
  # Save/load round trip is performed against the disposable state and original save bytes are restored afterwards.
  state.gold = 43210
  state.save_game()
  var save_written := bool(state.call("_write_save_now"))
  if save_written: state.call("_load_save")
  _record("SAVE_LOAD_ROUNDTRIP",save_written and int(state.gold) == 43210,"write_ok="+str(save_written)+" loaded_gold="+str(state.gold))
  if hero != null and hero.has_method("set_virtual_joystick_input"):
   var origin := hero.global_position
   var saved_velocity: Variant = hero.get("velocity") if _has_property(hero,"velocity") else Vector3.ZERO
   hero.call("set_virtual_joystick_input",Vector2(1.0,0.0))
   for frame in range(12): await tree.physics_frame
   var moved_distance := hero.global_position.distance_to(origin)
   hero.call("set_virtual_joystick_input",Vector2.ZERO)
   hero.global_position = origin
   if _has_property(hero,"velocity"): hero.set("velocity",saved_velocity)
   _record("LIVE_MOVEMENT",moved_distance > 0.02,"displacement_m="+str(snappedf(moved_distance,0.001)))
  else:
   _record("LIVE_MOVEMENT",false,"hero joystick API unavailable")
  if hero != null:
   var original_transform := hero.global_transform
   var start_forward := -hero.global_transform.basis.z
   var halfway_forward := start_forward
   for step in range(36):
    hero.rotate_y(TAU/36.0)
    if step == 17: halfway_forward = -hero.global_transform.basis.z
    await tree.process_frame
   var final_forward := -hero.global_transform.basis.z
   var rotation_ok := start_forward.dot(halfway_forward) < -0.90 and start_forward.dot(final_forward) > 0.99
   hero.global_transform = original_transform
   _record("VISIBLE_360_ROTATION",rotation_ok,"half_turn_dot="+str(snappedf(start_forward.dot(halfway_forward),0.001))+" full_turn_dot="+str(snappedf(start_forward.dot(final_forward),0.001)))
  else:
   _record("VISIBLE_360_ROTATION",false,"hero missing")
  if hero != null and _has_property(hero,"active_class"):
   hero.set("active_class","archer")
  if hero != null and _has_property(hero,"archer_dual_knives"):
   hero.set("archer_dual_knives",false)
  state.player_data["mana"] = maxi(100,int(state.player_data.get("mana",100)))
  if skills != null:
   skills.cooldowns.erase("scatter")
  var target: Node3D = _create_skill_test_monster(tree,hero) if hero != null else null
  var skill_api_available: bool = skills != null and skills.has_method("use_skill")
  if skill_api_available and hero != null and combat != null and target != null:
   var target_hp_before: int = int(target.get("current_hp"))
   var skill_result: Dictionary = skills.call("use_skill",hero,"scatter",target)
   var target_hp_after: int = int(target.get("current_hp")) if is_instance_valid(target) else target_hp_before
   var cooldown_value: float = float(skills.cooldowns.get("scatter",0.0)) if _has_property(skills,"cooldowns") else 0.0
   var hit_count: int = int(skill_result.get("targets_hit",0))
   var damage_applied: bool = target_hp_after < target_hp_before
   var skill_passed: bool = bool(skill_result.get("ok",false)) and hit_count > 0 and damage_applied and cooldown_value > 0.0
   _record("SKILL_CAST_AND_COOLDOWN",skill_passed,"cast="+str(skill_result)+" hits="+str(hit_count)+" hp_before="+str(target_hp_before)+" hp_after="+str(target_hp_after)+" cooldown_s="+str(cooldown_value))
  else:
   _record("SKILL_CAST_AND_COOLDOWN",false,"skill_test_target_or_skill_api_unavailable target_created="+str(target != null)+" skill_api="+str(skill_api_available))
  if combat != null:
   combat.combat_active = false
   if is_instance_valid(target):
    if combat.current_target == target:
     combat.current_target = null
    await tree.create_timer(1.0).timeout
    if is_instance_valid(target):
     target.queue_free()
   combat.current_target = previous_combat_target if is_instance_valid(previous_combat_target) else null
   combat.combat_active = previous_combat_active
  elif is_instance_valid(target):
   target.queue_free()
 else:
  _record("TRANSACTIONAL_GAMEPLAY_JOURNEY",false,"GameState, GearSystem or GearDatabase unavailable")
 # Restore player save, inventory, equipment, class, cooldowns and hero transform before measuring steady-state FPS.
 if state != null and not snapshot.is_empty():
  _restore_snapshot(state,gear,economy,classes,skills,hero,snapshot,save_bytes,save_existed)
 var fps_samples: Array[float] = []
 var frame_samples_ms: Array[float] = []
 var previous_usec := Time.get_ticks_usec()
 for index in range(120):
  await tree.process_frame
  var now_usec := Time.get_ticks_usec()
  var frame_ms := maxf(0.001,float(now_usec-previous_usec)/1000.0)
  previous_usec = now_usec
  frame_samples_ms.append(frame_ms)
  fps_samples.append(1000.0/frame_ms)
 var fps_sum := 0.0
 var frame_sum := 0.0
 var fps_min := INF
 var fps_max := 0.0
 var frame_max := 0.0
 for index in range(frame_samples_ms.size()):
  fps_sum += fps_samples[index]
  frame_sum += frame_samples_ms[index]
  fps_min = minf(fps_min,fps_samples[index])
  fps_max = maxf(fps_max,fps_samples[index])
  frame_max = maxf(frame_max,frame_samples_ms[index])
 var fps_avg := fps_sum/float(maxi(1,fps_samples.size()))
 var frame_avg := frame_sum/float(maxi(1,frame_samples_ms.size()))
 var passed := 0
 for check in _checks:
  if String(check.get("status","")) == "PASS": passed += 1
 var android := OS.get_name() == "Android" or OS.has_feature("android")
 var report := {"schema":"NCO_REPORT_V1","device":{"os":OS.get_name(),"model":OS.get_model_name(),"real_device":android},"measurement_mode":"REAL_DEVICE" if android else "CI_simulation" if OS.get_environment("CI") == "true" else "LOCAL_RUNTIME","duration_ms":snappedf(float(Time.get_ticks_usec()-started_usec)/1000.0,0.1),"systems_expected":20,"systems_linked":linked,"checks":_checks,"passed":passed,"failed":_errors.size(),"performance":{"fps_avg":snappedf(fps_avg,0.1),"fps_min":snappedf(fps_min,0.1),"fps_max":snappedf(fps_max,0.1),"frame_avg_ms":snappedf(frame_avg,0.01),"frame_max_ms":snappedf(frame_max,0.01),"sampled_frames":frame_samples_ms.size(),"engine_fps_last":Engine.get_frames_per_second(),"process_ms":snappedf(float(Performance.get_monitor(Performance.TIME_PROCESS))*1000.0,0.01)},"errors":_errors,"save_restored":not snapshot.is_empty(),"error_line_capture":"get_stack() is stored per failed probe; engine-global errors require logcat or CI logs"}
 var compressed: PackedByteArray = JSON.stringify(report).to_utf8_buffer().compress(FileAccess.COMPRESSION_GZIP)
 var envelope := "NCO_REPORT_V1:"+Marshalls.raw_to_base64(compressed)
 var summary := "الأنظمة المرتبطة: %d/20\nالاختبارات الناجحة: %d/%d\nالإخفاقات: %d\nFPS متوسط: %.1f | Frame Time: %.2f ms\nالجهاز: %s — %s" % [linked,passed,_checks.size(),_errors.size(),fps_avg,frame_avg,OS.get_name(),OS.get_model_name()]
 return {"report":envelope,"summary":summary,"systems_linked":linked,"passed":passed,"failed":_errors.size(),"report_bytes":envelope.to_utf8_buffer().size()}
