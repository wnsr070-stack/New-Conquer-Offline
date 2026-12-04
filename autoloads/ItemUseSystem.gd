extends Node
## Centralized inventory item activation.
const POTION_VALUES := {"HPPotion":250,"MPPotion":250,"Panacea":500}
const CITY_SCROLLS := {"TwinCityScroll":"TwinCity","PhoenixCastleScroll":"PhoenixCastle","ApeMountainScroll":"ApeMountain","DesertCityScroll":"DesertCity","BirdIslandScroll":"BirdIsland","MarketScroll":"Market"}
const SKILL_BOOKS := {"ScatterBook":"scatter","RapidFireBook":"rapid_fire","ThunderBook":"thunder","CureBook":"cure","TornadoBook":"tornado","BladeTempestBook":"blade_tempest","KineticSparkBook":"kinetic_spark"}
func use_item(item_id: String, slot_index: int = -1) -> bool:
 var state := get_node_or_null("/root/GameState")
 if state == null or item_id.is_empty(): return false
 if slot_index >= 0:
  if slot_index >= state.inventory_slots.size() or String(state.inventory_slots[slot_index].get("item_id","")) != item_id: return false
 elif state.get_item_count(item_id) <= 0: return false
 if POTION_VALUES.has(item_id):
  if not _consume(state,item_id,slot_index): return false
  if item_id in ["HPPotion","Panacea"]: state.modify_hp(int(POTION_VALUES[item_id]))
  if item_id in ["MPPotion","Panacea"]: state.modify_mp(int(POTION_VALUES[item_id]))
  _sync_hero_vitals(state)
  print("ITEM_USE_POTION_APPLIED: id=",item_id," hp=",state.player_data.get("hp",0)," mana=",state.player_data.get("mana",0))
  return true
 if CITY_SCROLLS.has(item_id):
  var navigation := get_node_or_null("/root/WorldNavigationSystem")
  if navigation == null or not _consume(state,item_id,slot_index): return false
  var city := String(CITY_SCROLLS[item_id])
  if not navigation.instant_teleport(city,Vector3.ZERO):
   state.add_item(item_id,1)
   return false
  var audio := get_node_or_null("/root/AudioManager")
  if audio != null and audio.has_method("play_world_music"): audio.play_world_music(city)
  return true
 if SKILL_BOOKS.has(item_id):
  var skill_id := String(SKILL_BOOKS[item_id])
  var skill_system := get_node_or_null("/root/SkillSystem")
  if skill_system == null or not skill_system.SKILL_DATA.has(skill_id): return false
  var learned: Array = state.player_data.get("learned_skills",[])
  if learned.has(skill_id) or not _consume(state,item_id,slot_index): return false
  learned.append(skill_id)
  state.player_data["learned_skills"] = learned
  var hotbar: Array = state.player_data.get("skill_hotbar",[])
  if hotbar.size() < 4: hotbar.resize(4)
  var empty_slot := hotbar.find("")
  if empty_slot >= 0: hotbar[empty_slot] = skill_id
  state.player_data["skill_hotbar"] = hotbar
  state.save_game()
  return true
 if item_id in ["GearBox","GarmentBox","MountBox","GiftBox","RandomWeapon","RandomArmor"]:
  if not _consume(state,item_id,slot_index): return false
  return _open_gift_box(state,item_id)
 if item_id in ["MeteorScroll","MeteorScrollPack"]:
  if not _consume(state,item_id,slot_index): return false
  if state.add_item("Meteor",10): return true
  state.add_item(item_id,1)
  return false
 if item_id in ["DragonBallScroll","DragonBallScrollPack"]:
  if not _consume(state,item_id,slot_index): return false
  if state.add_item("DragonBall",10): return true
  state.add_item(item_id,1)
  return false
 return false
func _sync_hero_vitals(state: Node) -> void:
 var hero := get_tree().get_first_node_in_group("player")
 if hero == null or not is_instance_valid(hero):
  hero = get_tree().root.find_child("PlayableHero",true,false)
 if hero == null or not is_instance_valid(hero):
  return
 var data: Dictionary = state.player_data
 for pair in [["current_hp","hp"],["max_hp","max_hp"],["current_mana","mana"],["max_mana","max_mana"]]:
  var property_name := String(pair[0])
  var data_key := String(pair[1])
  for property in hero.get_property_list():
   if String(property.name) == property_name:
    hero.set(property_name,int(data.get(data_key,hero.get(property_name))))
    break

func _consume(state: Node,item_id: String,slot_index: int) -> bool:
 if slot_index >= 0: return state.remove_item_from_slot(slot_index,1)
 return state.remove_item(item_id,1)
func _open_gift_box(state: Node,box_id: String) -> bool:
 var rewards := ["Meteor","DragonBall","HPPotion","MPPotion","DragonGem","PhoenixGem","RainbowGem","TortoiseGem"]
 var rng := RandomNumberGenerator.new()
 rng.randomize()
 var reward: String = String(rewards[rng.randi_range(0, rewards.size() - 1)])
 var quantity := 3 if reward in ["HPPotion","MPPotion"] else 1
 if state.add_item(reward,quantity): return true
 state.add_item(box_id,1)
 return false
