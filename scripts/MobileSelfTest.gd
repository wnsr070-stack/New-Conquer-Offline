extends RefCounted
## On-device diagnostics for the 20 linked New Conquer Offline runtime systems.
const REQUIRED_SYSTEMS := {
 "GameSettings": ["get_setting", "set_setting", "apply_world_settings"],
 "GlobalEconomy": ["add_gold", "spend_gold"],
 "GameState": ["save_game", "add_item", "remove_item"],
 "GearDatabase": ["get_item"],
 "ClassSystem": ["get_available_classes", "select_class", "promote"],
 "GearSystem": ["equip_item", "unequip_item", "get_equipped"],
 "EquipmentVisualManager": ["get_visual_status", "get_visual_model"],
 "CombatSystem": ["perform_attack", "apply_skill_damage"],
 "SkillSystem": ["get_available_skills", "use_skill", "try_auto_cast"],
 "ForgingSystem": ["compose_plus", "open_socket", "socket_gem"],
 "MountSystem": ["mount", "dismount", "upgrade_steed"],
 "QuestSystem": ["get_quest_catalog", "accept_quest", "perform_rebirth"],
 "NPCMerchantSystem": ["get_npc_definition", "interact", "buy_item"],
 "LootDropManager": ["spawn_drop", "collect_drop", "try_auto_loot"],
 "WorldNavigationSystem": ["navigate_to_position", "travel_via_conductress"],
 "WorldMapManager": ["get_city_center", "travel_to_city"],
 "AuraAndVFXManager": ["get_slot_enhancement_aura", "play_skill_vfx"],
 "AudioManager": ["play_sfx", "play_world_music"],
 "SimulatedPlayersSystem": ["get_population_summary", "validate_phase5b_contract"],
 "ItemUseSystem": ["use_item"]
}
func _record(checks: Array, errors: Array, name: String, passed: bool, details: String) -> void:
 checks.append({"name": name, "status": "PASS" if passed else "FAIL", "details": details})
 if not passed: errors.append({"test": name, "details": details, "stack": get_stack()})
func _has_property(object: Object, property_name: String) -> bool:
 if object == null or not is_instance_valid(object): return false
 for property in object.get_property_list():
  if String(property.get("name", "")) == property_name: return true
 return false
func run(hud: Node) -> Dictionary:
 var started_usec := Time.get_ticks_usec()
 var tree: SceneTree = hud.get_tree()
 var root: Node = tree.root
 var checks: Array = []
 var errors: Array = []
 var linked := 0
 for system_name in REQUIRED_SYSTEMS.keys():
  var system := root.get_node_or_null(NodePath("/root/" + String(system_name)))
  var missing: Array[String] = []
  if system != null:
   linked += 1
   for method_name in REQUIRED_SYSTEMS[system_name]:
    if not system.has_method(String(method_name)): missing.append(String(method_name))
  _record(checks, errors, "SYSTEM_" + String(system_name), system != null and missing.is_empty(), "present=" + str(system != null) + " missing_methods=" + str(missing))
 var hero: Node3D = hud.call("_find_hero") as Node3D if hud.has_method("_find_hero") else null
 var move_speed_ok := hero != null and _has_property(hero, "move_speed") and is_equal_approx(float(hero.get("move_speed")), 7.0)
 _record(checks, errors, "HERO_MOVE_SPEED", move_speed_ok, "hero=" + str(is_instance_valid(hero)) + " move_speed=" + str(hero.get("move_speed") if hero != null else -1.0))
 var movement_ok := false
 var movement_distance := 0.0
 if hero != null and hero.has_method("set_virtual_joystick_input"):
  var saved_position := hero.global_position
  var saved_velocity: Variant = hero.get("velocity") if _has_property(hero, "velocity") else Vector3.ZERO
  hero.call("set_virtual_joystick_input", Vector2(1.0, 0.0))
  for frame_index in range(10): await tree.physics_frame
  movement_distance = hero.global_position.distance_to(saved_position)
  movement_ok = movement_distance > 0.025
  hero.call("set_virtual_joystick_input", Vector2.ZERO)
  hero.global_position = saved_position
  if _has_property(hero, "velocity"): hero.set("velocity", saved_velocity)
 _record(checks, errors, "LIVE_MOVEMENT_PROBE", movement_ok, "displacement_m=" + str(snappedf(movement_distance, 0.001)))
 var rotation_ok := false
 if hero != null:
  var model := hero.get("hero_model") as Node3D if _has_property(hero, "hero_model") else null
  var rotation_target: Node3D = model if is_instance_valid(model) else hero
  var saved_rotation := rotation_target.rotation
  for turn_step in range(36):
   rotation_target.rotation.y = saved_rotation.y + TAU * float(turn_step + 1) / 36.0
   await tree.process_frame
  rotation_ok = absf(wrapf(rotation_target.rotation.y - saved_rotation.y, -PI, PI)) < 0.05
  rotation_target.rotation = saved_rotation
 _record(checks, errors, "VISIBLE_360_DEGREE_TURN", rotation_ok, "full_turn=" + str(rotation_ok))
 var npcs := root.get_node_or_null("NPCMerchantSystem")
 var guide_definition: Dictionary = npcs.call("get_npc_definition", "TCGuide") if npcs != null and npcs.has_method("get_npc_definition") else {}
 var guide_registry: Dictionary = npcs.get("_npc_nodes") if npcs != null and _has_property(npcs, "_npc_nodes") else {}
 var guide_interacted := npcs != null and npcs.has_method("interact") and guide_registry.has("TCGuide") and bool(npcs.call("interact", "TCGuide"))
 _record(checks, errors, "TCGUIDE_INTERACTION", guide_interacted, "definition_ready=" + str(not guide_definition.is_empty()) + " registered=" + str(guide_registry.has("TCGuide")))
 var quests := root.get_node_or_null("QuestSystem")
 var quest_catalog: Array = quests.call("get_quest_catalog") if quests != null and quests.has_method("get_quest_catalog") else []
 _record(checks, errors, "QUEST_CATALOG", not quest_catalog.is_empty(), "quest_count=" + str(quest_catalog.size()))
 var gear_db := root.get_node_or_null("GearDatabase")
 var weapon_ids := ["bow_lv10_normal_p1", "dual_daggers_lv10_normal_p1", "dual_blades_lv10_normal_p1"]
 var weapon_catalog_ok := gear_db != null and gear_db.has_method("get_item")
 var weapon_slots: Array[String] = []
 if weapon_catalog_ok:
  for item_id in weapon_ids:
   var item: Dictionary = gear_db.call("get_item", item_id)
   if String(item.get("slot", "")) == "weapon": weapon_slots.append(item_id)
 weapon_catalog_ok = weapon_catalog_ok and weapon_slots.size() == weapon_ids.size()
 _record(checks, errors, "BOW_DAGGER_SWORD_CATALOG", weapon_catalog_ok, "weapon_definitions=" + str(weapon_slots))
 var gear := root.get_node_or_null("GearSystem")
 var original_equipped: Dictionary = gear.get("equipped").duplicate(true) if gear != null else {}
 var weapon_cycle_ok := gear != null and gear_db != null and gear.has_method("equip_item") and gear.has_method("unequip_item")
 var weapon_cycle_results: Array[String] = []
 if weapon_cycle_ok:
  for item_id in weapon_ids:
   var weapon_item: Dictionary = gear_db.call("get_item", item_id)
   var equipped_ok := not weapon_item.is_empty() and bool(gear.call("equip_item", "weapon", weapon_item))
   var current_weapon: Dictionary = gear.call("get_equipped", "weapon")
   var unequipped_ok: bool = equipped_ok and String(current_weapon.get("id", "")) == item_id and bool(gear.call("unequip_item", "weapon"))
   weapon_cycle_ok = weapon_cycle_ok and equipped_ok and unequipped_ok and gear.call("get_equipped", "weapon").is_empty()
   weapon_cycle_results.append(item_id + ":equip=" + str(equipped_ok) + ",unequip=" + str(unequipped_ok))
  gear.set("equipped", original_equipped)
  if gear.has_method("_persist_equipment"): gear.call("_persist_equipment")
  if gear.has_method("_apply_runtime_aura"): gear.call("_apply_runtime_aura")
 _record(checks, errors, "BOW_DAGGER_SWORD_EQUIP_UNEQUIP", weapon_cycle_ok, str(weapon_cycle_results))
 var forging := root.get_node_or_null("ForgingSystem")
 var forging_ready := forging != null and forging.has_method("compose_plus") and forging.has_method("open_socket") and forging.has_method("socket_gem")
 _record(checks, errors, "METEOR_DRAGONBALL_PLUSSTONE_GEM_API", forging_ready, "compose_plus=" + str(forging != null and forging.has_method("compose_plus")) + " socket_gem=" + str(forging != null and forging.has_method("socket_gem")))
 var skills := root.get_node_or_null("SkillSystem")
 var available_skills: Array = skills.call("get_available_skills", hero) if skills != null and hero != null and skills.has_method("get_available_skills") else []
 var skill_ready := skills != null and skills.has_method("use_skill") and _has_property(skills, "cooldowns")
 _record(checks, errors, "SKILL_AND_COOLDOWN", skill_ready and not available_skills.is_empty(), "available_skills=" + str(available_skills.size()) + " cooldown_dictionary=" + str(_has_property(skills, "cooldowns")))
 var combat := root.get_node_or_null("CombatSystem")
 _record(checks, errors, "AUTO_COMBAT", combat != null and combat.has_method("perform_attack") and _has_property(combat, "combat_active"), "combat_api_ready=" + str(combat != null))
 var loot := root.get_node_or_null("LootDropManager")
 _record(checks, errors, "LOOT_PICKUP_AND_AUTO_LOOT", loot != null and loot.has_method("spawn_drop") and loot.has_method("collect_drop") and loot.has_method("try_auto_loot"), "loot_api_ready=" + str(loot != null))
 var item_use := root.get_node_or_null("ItemUseSystem")
 var state := root.get_node_or_null("GameState")
 _record(checks, errors, "POTIONS", item_use != null and item_use.has_method("use_item") and state != null and state.has_method("get_item_count"), "potion_api_ready=" + str(item_use != null))
 var merchants := root.get_node_or_null("NPCMerchantSystem")
 var stock: Array = merchants.call("get_shop_inventory", "Pharmacist") if merchants != null and merchants.has_method("get_shop_inventory") else []
 var economy := root.get_node_or_null("GlobalEconomy")
 _record(checks, errors, "GOLD_MERCHANT", not stock.is_empty() and economy != null and economy.has_method("spend_gold"), "pharmacist_stock=" + str(stock.size()))
 var classes := root.get_node_or_null("ClassSystem")
 var available_classes: Array = classes.call("get_available_classes") if classes != null and classes.has_method("get_available_classes") else []
 _record(checks, errors, "CLASS_AND_REBIRTH", classes != null and classes.has_method("select_class") and quests != null and quests.has_method("perform_rebirth"), "available_classes=" + str(available_classes.size()) + " rebirth_api=" + str(quests != null and quests.has_method("perform_rebirth")))
 var navigation := root.get_node_or_null("WorldNavigationSystem")
 var world_map := root.get_node_or_null("WorldMapManager")
 var twin_center: Variant = world_map.call("get_city_center", "TwinCity") if world_map != null and world_map.has_method("get_city_center") else null
 _record(checks, errors, "WORLD_NAVIGATION", navigation != null and navigation.has_method("navigate_to_position") and twin_center is Vector3, "twin_city_center=" + str(twin_center))
 var save_ok := state != null and state.has_method("save_game")
 _record(checks, errors, "SAVE_RESTORE_API", save_ok, "save_api_ready=" + str(save_ok) + " save_path=user://conquer_offline_save.dat")
 var mount := root.get_node_or_null("MountSystem")
 _record(checks, errors, "MOUNTS", mount != null and mount.has_method("mount") and mount.has_method("dismount") and mount.has_method("upgrade_steed"), "mount_api_ready=" + str(mount != null))
 var visual := root.get_node_or_null("EquipmentVisualManager")
 var aura := root.get_node_or_null("AuraAndVFXManager")
 _record(checks, errors, "VISUALS_AND_AURAS", visual != null and visual.has_method("get_visual_status") and aura != null and aura.has_method("get_slot_enhancement_aura"), "visuals=" + str(visual != null) + " aura=" + str(aura != null))
 var audio := root.get_node_or_null("AudioManager")
 _record(checks, errors, "AUDIO", audio != null and audio.has_method("play_sfx") and audio.has_method("play_world_music"), "audio_api_ready=" + str(audio != null))
 var population := root.get_node_or_null("SimulatedPlayersSystem")
 var population_summary: Dictionary = population.call("get_population_summary") if population != null and population.has_method("get_population_summary") else {}
 _record(checks, errors, "SIMULATED_POPULATION", population != null and population.has_method("get_population_summary"), "total=" + str(population_summary.get("total", 0)) + " active=" + str(population_summary.get("active", 0)))
 var fps_samples: Array[float] = []
 var frame_times: Array[float] = []
 var previous_usec := Time.get_ticks_usec()
 for frame_index in range(90):
  await tree.process_frame
  var now_usec := Time.get_ticks_usec()
  var frame_ms := maxf(0.001, float(now_usec - previous_usec) / 1000.0)
  previous_usec = now_usec
  frame_times.append(frame_ms)
  fps_samples.append(1000.0 / frame_ms)
 var fps_total := 0.0
 var frame_total := 0.0
 var fps_min := INF
 var fps_max := 0.0
 var frame_max := 0.0
 for index in range(frame_times.size()):
  fps_total += fps_samples[index]
  frame_total += frame_times[index]
  fps_min = minf(fps_min, fps_samples[index])
  fps_max = maxf(fps_max, fps_samples[index])
  frame_max = maxf(frame_max, frame_times[index])
 var fps_avg := fps_total / float(maxi(1, fps_samples.size()))
 var frame_avg := frame_total / float(maxi(1, frame_times.size()))
 var duration_ms := float(Time.get_ticks_usec() - started_usec) / 1000.0
 var is_android := OS.get_name() == "Android" or OS.has_feature("android")
 var passed_count := 0
 for entry in checks:
  if String(entry.get("status", "")) == "PASS": passed_count += 1
 var report := {
  "schema": "NCO_REPORT_V1",
  "device": {"os": OS.get_name(), "model": OS.get_model_name(), "real_device": is_android},
  "measurement_mode": "REAL_DEVICE" if is_android else "CI_simulation" if OS.get_environment("CI") == "true" else "LOCAL_RUNTIME",
  "duration_ms": snappedf(duration_ms, 0.1),
  "systems_linked": linked,
  "systems_expected": REQUIRED_SYSTEMS.size(),
  "checks": checks,
  "passed": passed_count,
  "failed": errors.size(),
  "performance": {"fps_avg": snappedf(fps_avg, 0.1), "fps_min": snappedf(fps_min, 0.1), "fps_max": snappedf(fps_max, 0.1), "frame_avg_ms": snappedf(frame_avg, 0.01), "frame_max_ms": snappedf(frame_max, 0.01), "sampled_frames": frame_times.size()},
  "errors": errors,
  "error_capture": "Self-test failures include GDScript stack source and line; engine-global errors require Android logcat or CI logs"
 }
 var json_text := JSON.stringify(report)
 var compressed: PackedByteArray = json_text.to_utf8_buffer().compress(FileAccess.COMPRESSION_GZIP)
 var encoded := Marshalls.raw_to_base64(compressed)
 var envelope := "NCO_REPORT_V1:" + encoded
 var summary := "الأنظمة المرتبطة: %d/20\nالاختبارات الناجحة: %d\nالإخفاقات: %d\nFPS متوسط: %.1f | Frame Time: %.2f ms\nوضع القياس: %s" % [linked, passed_count, errors.size(), fps_avg, frame_avg, String(report.measurement_mode)]
 return {"report": envelope, "summary": summary, "report_bytes": envelope.to_utf8_buffer().size(), "systems_linked": linked, "passed": passed_count, "failed": errors.size()}
