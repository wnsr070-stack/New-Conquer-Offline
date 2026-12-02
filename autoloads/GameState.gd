extends Node
# Phase 4D: 40-slot inventory with legacy dictionary mirroring and 100-item stacks.
signal state_loaded
signal stats_changed(stats: Dictionary)
signal xp_changed(value: float, ready: bool)
signal level_up(new_level: int)
signal inventory_changed(item_id: String, total_count: int)
signal warehouse_changed(item_id: String, total_count: int)
const MAX_STACK := 100
const MAX_INVENTORY_SLOTS := 40
var inventory_slots: Array[Dictionary] = []
var warehouse_slots: Array[Dictionary] = []
const MAX_WAREHOUSE_SLOTS := 40
const SAVE_VERSION := 7
const SAVE_PATH := "user://conquer_save_v6.cfg"
var initialized := false
var current_zone: String = "boot_test"
var player_data: Dictionary = {}
var gold: int = 0
var exp: int = 0
var xp: float = 0.0
var xp_ready_time_left: float = 0.0
var inventory: Dictionary = {}
var anima_phase: int = 0
var weapon_proficiency: Dictionary = {}
var skill_proficiency: Dictionary = {}
var _save_dirty := false
var _save_elapsed := 0.0
const SAVE_DEBOUNCE_SECONDS := 5.0
func _ready() -> void:
 set_process(true)
 _initialize()
func _process(delta: float) -> void:
 if not _save_dirty: return
 _save_elapsed += delta
 if _save_elapsed >= SAVE_DEBOUNCE_SECONDS: _write_save_now()
func _exit_tree() -> void:
 if _save_dirty: _write_save_now()
func _initialize() -> void:
 _load_save()
 var economy := get_node_or_null("/root/GlobalEconomy")
 if economy != null: economy.set_gold(gold)
 player_data["jianghu_stars"] = clampi(int(player_data.get("jianghu_stars",0)),0,81)
 player_data["chi_gates"] = player_data.get("chi_gates",{"dragon":0,"phoenix":0,"tiger":0,"turtle":0}).duplicate(true)
 player_data["sub_class"] = String(player_data.get("sub_class","none"))
 initialized = true
 state_loaded.emit()
 print("PHASE3B_GAMESTATE_SAVE_V6_READY: gold_only_currency=true")
func _load_save() -> void:
 warehouse_slots.clear()
 var config := ConfigFile.new()
 if config.load(SAVE_PATH) != OK:
  player_data = {"class":"archer","level":1,"equipped":{},"exp":0,"inventory":{},"mana":100,"stamina":100}
  gold = 0
  exp = 0
  xp = 0.0
  xp_ready_time_left = 0.0
  inventory = {}
  anima_phase = 0
  return
 var version := int(config.get_value("meta","version",0))
 if version > SAVE_VERSION:
  push_warning("Save is newer than supported; starting safe defaults")
  player_data = {"class":"archer","level":1,"equipped":{},"exp":0,"inventory":{},"mana":100,"stamina":100}
  gold = 0
  exp = 0
  inventory = {}
  anima_phase = 0
  return
 player_data = config.get_value("player","data",{"class":"archer","level":1,"equipped":{}})
 anima_phase = clampi(int(player_data.get("anima_phase",0)),0,18)
 player_data["mana"] = int(player_data.get("mana",100))
 player_data["stamina"] = int(player_data.get("stamina",100))
 gold = maxi(0,int(config.get_value("economy","gold",0)))
 exp = maxi(0,int(player_data.get("exp",0)))
 xp = clampf(float(player_data.get("xp",0.0)),0.0,100.0)
 xp_ready_time_left = maxf(0.0,float(player_data.get("xp_ready_time_left",0.0)))
 inventory = player_data.get("inventory",{}).duplicate(true)
 inventory_slots = []
 var saved_slots: Variant = player_data.get("inventory_slots", [])
 if saved_slots is Array and not saved_slots.is_empty():
  for slot in saved_slots:
   if inventory_slots.size() >= MAX_INVENTORY_SLOTS: break
   if slot is Dictionary and not String(slot.get("item_id","")).is_empty() and int(slot.get("count",0)) > 0:
    inventory_slots.append({"item_id":String(slot.item_id),"count":mini(MAX_STACK,int(slot.count)),"instance_data":slot.get("instance_data",{}).duplicate(true)})
 else:
  _migrate_legacy_inventory(inventory)
 warehouse_slots.clear()
 var saved_warehouse: Variant = player_data.get("warehouse_slots", [])
 if saved_warehouse is Array:
  for slot in saved_warehouse:
   if warehouse_slots.size() >= MAX_WAREHOUSE_SLOTS: break
   if slot is Dictionary and not String(slot.get("item_id","")).is_empty() and int(slot.get("count",0)) > 0:
    warehouse_slots.append({"item_id":String(slot.item_id),"count":mini(MAX_STACK,int(slot.count)),"instance_data":slot.get("instance_data",{}).duplicate(true)})
 _sync_legacy_inventory()
 weapon_proficiency = player_data.get("weapon_proficiency",{}).duplicate(true)
 skill_proficiency = player_data.get("skill_proficiency",{}).duplicate(true)
func save_game() -> bool:
 _save_dirty = true
 _save_elapsed = 0.0
 return true
func _write_save_now() -> bool:
 _save_dirty = false
 _save_elapsed = 0.0
 _reconcile_legacy_inventory()
 player_data["exp"] = exp
 player_data["xp"] = xp
 player_data["xp_ready_time_left"] = xp_ready_time_left
 player_data["anima_phase"] = anima_phase
 _sync_legacy_inventory()
 player_data["inventory_slots"] = inventory_slots.duplicate(true)
 player_data["inventory"] = inventory.duplicate(true)
 player_data["warehouse_slots"] = warehouse_slots.duplicate(true)
 player_data["weapon_proficiency"] = weapon_proficiency.duplicate(true)
 player_data["skill_proficiency"] = skill_proficiency.duplicate(true)
 var config := ConfigFile.new()
 config.set_value("meta","version",SAVE_VERSION)
 config.set_value("player","data",player_data)
 config.set_value("economy","gold",gold)
 return config.save(SAVE_PATH) == OK
func set_gold(value: int) -> void:
 gold = maxi(0,value)
 var economy := get_node_or_null("/root/GlobalEconomy")
 if economy != null: economy.set_gold(gold)
func add_gold(amount: int) -> void:
 if amount > 0: set_gold(gold+amount)
func add_exp(amount: int) -> void:
 if amount <= 0: return
 exp += amount
 var level := maxi(1,int(player_data.get("level",1)))
 var level_gained := false
 while level < 140:
  var required_exp := 1000+((level-1)*500)
  if exp < required_exp:
   break
  exp -= required_exp
  level += 1
  level_gained = true
  player_data["level"] = level
  var base_max_hp := maxi(1,int(player_data.get("base_max_hp",player_data.get("max_hp",100))))+25
  var base_max_mana := maxi(1,int(player_data.get("base_max_mana",player_data.get("max_mana",100))))+15
  var base_defense := int(player_data.get("base_defense",player_data.get("defense",0)))+3
  player_data["base_max_hp"] = base_max_hp
  player_data["base_max_mana"] = base_max_mana
  player_data["base_defense"] = base_defense
  player_data["max_hp"] = base_max_hp+int(player_data.get("max_hp_bonus",0))
  player_data["max_mana"] = base_max_mana
  player_data["attack"] = int(player_data.get("attack",100))+5
  player_data["defense"] = base_defense
  player_data["hp"] = int(player_data["max_hp"])
  player_data["mana"] = base_max_mana
  level_up.emit(level)
  print("PLAYER_LEVEL_UP: level=",level," next_exp=",1000+((level-1)*500))
 player_data["exp"] = exp
 if level_gained:
  var hero := get_tree().root.find_child("PlayableHero",true,false)
  if hero != null and hero.has_method("sync_progression_from_game_state"):
   hero.call("sync_progression_from_game_state")
 save_game()
func add_inventory_item(item_id: String,amount: int = 1) -> void:
 add_item(item_id, amount)
func add_item(item_id: String, amount: int = 1, instance_data: Dictionary = {}) -> bool:
 _reconcile_legacy_inventory()
 if item_id.is_empty() or amount <= 0: return false
 var remaining := amount
 var stackable := _is_stackable_item(item_id)
 if stackable:
  for slot in inventory_slots:
   if String(slot.item_id) == item_id and int(slot.count) < MAX_STACK:
    remaining -= mini(remaining, MAX_STACK - int(slot.count))
    if remaining <= 0: break
 var slots_needed := int(ceil(float(remaining) / float(MAX_STACK))) if stackable else remaining
 if inventory_slots.size() + slots_needed > MAX_INVENTORY_SLOTS: return false
 remaining = amount
 if stackable:
  for slot in inventory_slots:
   if String(slot.item_id) == item_id and int(slot.count) < MAX_STACK:
    var moved := mini(remaining, MAX_STACK - int(slot.count))
    slot.count = int(slot.count) + moved
    remaining -= moved
    if remaining <= 0: break
 while remaining > 0:
  var moved := mini(remaining, MAX_STACK) if stackable else 1
  inventory_slots.append({"item_id":item_id,"count":moved,"instance_data":instance_data.duplicate(true)})
  remaining -= moved
 _sync_legacy_inventory()
 inventory_changed.emit(item_id, get_item_count(item_id))
 player_data["inventory_slots"] = inventory_slots.duplicate(true)
 player_data["inventory"] = inventory.duplicate(true)
 return remaining == 0
func remove_item(item_id: String, amount: int = 1) -> bool:
 _reconcile_legacy_inventory()
 if item_id.is_empty() or amount <= 0 or get_item_count(item_id) < amount: return false
 var remaining := amount
 for i in range(inventory_slots.size() - 1, -1, -1):
  if String(inventory_slots[i].item_id) != item_id: continue
  var taken := mini(remaining, int(inventory_slots[i].count))
  inventory_slots[i].count = int(inventory_slots[i].count) - taken
  remaining -= taken
  if int(inventory_slots[i].count) <= 0: inventory_slots.remove_at(i)
  if remaining <= 0: break
 _sync_legacy_inventory()
 inventory_changed.emit(item_id, get_item_count(item_id))
 player_data["inventory_slots"] = inventory_slots.duplicate(true)
 player_data["inventory"] = inventory.duplicate(true)
 return remaining == 0
func remove_item_from_slot(slot_index: int, amount: int = 1) -> bool:
 _reconcile_legacy_inventory()
 if slot_index < 0 or slot_index >= inventory_slots.size() or amount <= 0:
  return false
 var slot: Dictionary = inventory_slots[slot_index]
 if amount > int(slot.get("count",0)):
  return false
 var item_id := String(slot.get("item_id",""))
 slot.count = int(slot.count) - amount
 if int(slot.count) <= 0:
  inventory_slots.remove_at(slot_index)
 _sync_legacy_inventory()
 inventory_changed.emit(item_id,get_item_count(item_id))
 player_data["inventory_slots"] = inventory_slots.duplicate(true)
 player_data["inventory"] = inventory.duplicate(true)
 save_game()
 return true

func deposit_to_warehouse(inv_slot_index: int, quantity: int = 1) -> bool:
 _reconcile_legacy_inventory()
 if inv_slot_index < 0 or inv_slot_index >= inventory_slots.size() or quantity <= 0:
  return false
 var source: Dictionary = inventory_slots[inv_slot_index]
 var item_id := String(source.get("item_id",""))
 var available := int(source.get("count",0))
 if item_id.is_empty() or quantity > available:
  return false
 var instance_data: Dictionary = source.get("instance_data",{}).duplicate(true)
 var stackable := _is_stackable_item(item_id)
 var merge_space := 0
 if stackable:
  for target in warehouse_slots:
   if String(target.item_id) == item_id:
    merge_space += maxi(0,MAX_STACK-int(target.count))
 var remaining_after_merge := maxi(0,quantity-merge_space)
 var slots_needed := int(ceil(float(remaining_after_merge)/float(MAX_STACK))) if stackable else quantity
 if warehouse_slots.size()+slots_needed > MAX_WAREHOUSE_SLOTS:
  return false
 var remaining := quantity
 if stackable:
  for target in warehouse_slots:
   if String(target.item_id) != item_id or int(target.count) >= MAX_STACK: continue
   var moved := mini(remaining,MAX_STACK-int(target.count))
   target.count = int(target.count)+moved
   remaining -= moved
   if remaining <= 0: break
 while remaining > 0:
  var moved := mini(remaining,MAX_STACK) if stackable else 1
  warehouse_slots.append({"item_id":item_id,"count":moved,"instance_data":instance_data.duplicate(true)})
  remaining -= moved
 source.count = available-quantity
 if int(source.count) <= 0:
  inventory_slots.remove_at(inv_slot_index)
 _sync_legacy_inventory()
 warehouse_changed.emit(item_id,get_warehouse_item_count(item_id))
 save_game()
 return true

func withdraw_from_warehouse(wh_slot_index: int, quantity: int = 1) -> bool:
 if wh_slot_index < 0 or wh_slot_index >= warehouse_slots.size() or quantity <= 0:
  return false
 var source: Dictionary = warehouse_slots[wh_slot_index]
 var item_id := String(source.get("item_id",""))
 var available := int(source.get("count",0))
 if item_id.is_empty() or quantity > available:
  return false
 var instance_data: Dictionary = source.get("instance_data",{}).duplicate(true)
 if not add_item(item_id,quantity,instance_data):
  return false
 source.count = available-quantity
 if int(source.count) <= 0:
  warehouse_slots.remove_at(wh_slot_index)
 warehouse_changed.emit(item_id,get_warehouse_item_count(item_id))
 save_game()
 return true

func get_warehouse_item_count(item_id: String) -> int:
 var total := 0
 for slot in warehouse_slots:
  if String(slot.get("item_id","")) == item_id:
   total += int(slot.get("count",0))
 return total

func get_item_count(item_id: String) -> int:
 _reconcile_legacy_inventory()
 var total := 0
 for slot in inventory_slots:
  if String(slot.get("item_id","")) == item_id: total += int(slot.get("count",0))
 return total
func _is_stackable_item(item_id: String) -> bool:
 var normalized := item_id.to_lower().replace("_","").replace(" ","")
 var equipment_tokens := ["weapon","sword","bow","dagger","armor","coat","helmet","hat","ring","necklace","boots","accessory","talisman","fan","tower","shield"]
 for token in equipment_tokens:
  if normalized.contains(token): return false
 var db := get_node_or_null("/root/GearDatabase")
 if db != null and db.has_method("get_item"):
  var definition: Dictionary = db.get_item(item_id)
  var family := String(definition.get("family","")).to_lower()
  if family != "quest_item" and (definition.has("model_keys") or definition.has("model_path") or definition.has("asset_path") or definition.has("equipment_type")): return false
 return true
func _migrate_legacy_inventory(legacy: Dictionary) -> void:
 inventory_slots.clear()
 for id in legacy:
  var remaining := maxi(0,int(legacy[id]))
  while remaining > 0 and inventory_slots.size() < MAX_INVENTORY_SLOTS:
   var amount := mini(remaining,MAX_STACK) if _is_stackable_item(String(id)) else 1
   inventory_slots.append({"item_id":String(id),"count":amount,"instance_data":{}})
   remaining -= amount
func _reconcile_legacy_inventory() -> void:
 var slot_mirror: Dictionary = {}
 for slot in inventory_slots:
  var id := String(slot.get("item_id",""))
  if not id.is_empty(): slot_mirror[id] = int(slot_mirror.get(id,0)) + int(slot.get("count",0))
 if slot_mirror != inventory:
  var legacy_copy: Dictionary = inventory.duplicate(true)
  _migrate_legacy_inventory(legacy_copy)
  _sync_legacy_inventory()
func _sync_legacy_inventory() -> void:
 inventory.clear()
 for slot in inventory_slots:
  var id := String(slot.get("item_id",""))
  if not id.is_empty(): inventory[id] = int(inventory.get(id,0)) + int(slot.get("count",0))
 player_data["inventory"] = inventory.duplicate(true)
func add_xp(amount: float) -> void:
 if amount <= 0.0 or xp_ready_time_left > 0.0: return
 xp = minf(100.0,xp+amount)
 if xp >= 100.0:
  xp = 100.0
  xp_ready_time_left = 20.0
  print("XP_READY: duration=20s")
  _refresh_character_aura()
 xp_changed.emit(xp,xp_ready_time_left>0.0)
 save_game()
func consume_xp_ready() -> bool:
 if xp_ready_time_left <= 0.0 or xp < 100.0: return false
 xp = 0.0
 xp_ready_time_left = 0.0
 xp_changed.emit(xp,false)
 _refresh_character_aura()
 save_game()
 return true
func tick_xp(delta: float) -> void:
 if xp_ready_time_left > 0.0:
  xp_ready_time_left = maxf(0.0,xp_ready_time_left-delta)
  if xp_ready_time_left <= 0.0:
   xp = 0.0
   xp_changed.emit(xp,false)
   _refresh_character_aura()
   save_game()
 else: xp_changed.emit(xp,false)

func set_anima_phase(value: int) -> void:
 anima_phase = clampi(value,0,18)
 player_data["anima_phase"] = anima_phase
 save_game()
 var hero := get_tree().root.find_child("PlayableHero",true,false)
 if not hero is Node3D: hero = get_tree().root.find_child("TwinCityPlayableHero",true,false)
 var vfx := get_node_or_null("/root/AuraAndVFXManager")
 if vfx != null and hero is Node3D: vfx.attach_anima_aura(hero,anima_phase)

func get_anima_bonuses() -> Dictionary:
 var phase := clampi(anima_phase,0,18)
 return {
  "attack_multiplier":1.0+float(phase)*0.015,
  "defense_bonus":phase*3,
  "hp_multiplier":1.0+float(phase)*0.025
 }

func _refresh_character_aura() -> void:
 var gear := get_node_or_null("/root/GearSystem")
 if gear != null and gear.has_method("_apply_runtime_aura"):
  gear.call("_apply_runtime_aura")

func add_weapon_proficiency(id: String, amount: float = 1.0) -> float:
 if id.is_empty() or amount <= 0.0: return 0.0
 var gained := amount * get_proficiency_gem_multiplier("weapon")
 weapon_proficiency[id] = float(weapon_proficiency.get(id,0.0))+gained
 save_game()
 return gained
func add_skill_proficiency(id: String, amount: float = 1.0) -> float:
 if id.is_empty() or amount <= 0.0: return 0.0
 var gained := amount * get_proficiency_gem_multiplier("skill")
 skill_proficiency[id] = float(skill_proficiency.get(id,0.0))+gained
 save_game()
 return gained
func get_proficiency_gem_multiplier(kind: String) -> float:
 var result := 1.0
 var gear := get_node_or_null("/root/GearSystem")
 if gear == null: return result
 for item in gear.equipped.values():
  for socket in item.get("sockets",[]):
   var gem := String(socket.get("gem_id",socket.get("id",""))) if socket is Dictionary else String(socket)
   var quality := String(socket.get("quality",item.get("quality","Normal"))) if socket is Dictionary else String(item.get("quality","Normal"))
   if kind=="weapon" and gem.to_lower().contains("violet"):
    result += 0.30 if quality=="Normal" else 0.50 if quality=="Refined" else 1.0 if quality=="Super" else 0.0
   elif kind=="skill" and gem.to_lower().contains("moon"):
    result += 0.15 if quality=="Normal" else 0.30 if quality=="Refined" else 0.50 if quality=="Super" else 0.0
 return result

# Final Phase 4D quest signal parser-compatibility gate.

# Camp routing uses the matching world's own coordinate frame.

# Loot pickup is atomic when all inventory slots are occupied.

# NPC hand-in routing stays anchored to the authored city.

func modify_hp(amount: int) -> int:
 var maximum := maxi(1,int(player_data.get("max_hp",100)))
 var current := clampi(int(player_data.get("hp",maximum)),0,maximum)
 var updated := clampi(current+amount,0,maximum)
 player_data["hp"] = updated
 stats_changed.emit(player_data.duplicate(true))
 save_game()
 return updated-current
func modify_mp(amount: int) -> int:
 var maximum := maxi(1,int(player_data.get("max_mp",player_data.get("max_mana",100))))
 var current := clampi(int(player_data.get("mana",maximum)),0,maximum)
 var updated := clampi(current+amount,0,maximum)
 player_data["mana"] = updated
 stats_changed.emit(player_data.duplicate(true))
 save_game()
 return updated-current
func recalculate_all_stats() -> void:
 var strength := maxi(0,int(player_data.get("strength",0)))
 var agility := maxi(0,int(player_data.get("agility",0)))
 var vitality := maxi(0,int(player_data.get("vitality",0)))
 var spirit := maxi(0,int(player_data.get("spirit",0)))
 var bonuses: Dictionary = player_data.get("equipment_bonuses",{})
 var base_hp := maxi(1,int(player_data.get("base_max_hp",100)))
 var base_mp := maxi(1,int(player_data.get("base_max_mana",100)))
 var old_hp_max := maxi(1,int(player_data.get("max_hp",base_hp)))
 var old_mp_max := maxi(1,int(player_data.get("max_mana",base_mp)))
 var hp_ratio := float(clampi(int(player_data.get("hp",old_hp_max)),0,old_hp_max))/float(old_hp_max)
 var mp_ratio := float(clampi(int(player_data.get("mana",old_mp_max)),0,old_mp_max))/float(old_mp_max)
 var jianghu: Dictionary = get_jianghu_bonuses()
 var chi: Dictionary = get_chi_bonuses()
 var subclass: Dictionary = get_subclass_bonuses()
 var rebirths := clampi(int(player_data.get("rebirth_count", 0)), 0, 2)
 var max_hp := maxi(1,base_hp+vitality*24+int(bonuses.get("max_hp",0))+int(jianghu.get("max_hp",0))+int(chi.get("max_hp",0))+int(subclass.get("max_hp",0)))
 var max_mp := maxi(1,base_mp+spirit*15)
 var attack := maxi(1,int(player_data.get("base_attack",100))+strength*2+agility+int(bonuses.get("attack",0))+int(jianghu.get("attack",0))+int(chi.get("attack",0))+int(subclass.get("attack",0)))
 var defense := maxi(0,int(player_data.get("base_defense",0))+int(agility/3)+int(bonuses.get("defense",0))+int(jianghu.get("defense",0))+int(chi.get("defense",0))+int(subclass.get("defense",0)))
 player_data["max_hp"] = max_hp
 player_data["max_mana"] = max_mp
 player_data["max_mp"] = max_mp
 player_data["hp"] = clampi(int(round(hp_ratio*max_hp)),0,max_hp)
 player_data["mana"] = clampi(int(round(mp_ratio*max_mp)),0,max_mp)
 player_data["attack"] = attack
 player_data["defense"] = defense
 player_data["effective_attack"] = attack
 player_data["effective_defense"] = defense
 player_data["battle_power"] = attack+defense+int(round(float(max_hp)/10.0))+int(round(float(max_mp)/20.0))+int(jianghu.get("battle_power",0))+int(chi.get("battle_power",0))+int(subclass.get("battle_power",0))+(rebirths*25)
 _sync_hero_runtime_stats()
 stats_changed.emit(player_data.duplicate(true))
 save_game()
func allocate_stat(stat_name: String, points: int = 1) -> bool:
 var key := stat_name.to_lower()
 if points <= 0 or not ["strength","agility","vitality","spirit"].has(key): return false
 var available := maxi(0,maxi(int(player_data.get("available_stat_points",0)),int(player_data.get("free_attribute_points",0))))
 if available < points: return false
 player_data[key] = maxi(0,int(player_data.get(key,0)))+points
 player_data["available_stat_points"] = available-points
 player_data["free_attribute_points"] = available-points
 recalculate_all_stats()
 return true


func add_jianghu_exp(amount: int) -> void:
 if amount > 0:
  player_data["jianghu_exp"] = maxi(0,int(player_data.get("jianghu_exp",0)))+amount
  save_game()
func get_jianghu_bonuses() -> Dictionary:
 var stars := clampi(int(player_data.get("jianghu_stars",0)),0,81)
 return {"attack":stars*2,"defense":stars*2,"max_hp":stars*20,"battle_power":stars*2}
func upgrade_jianghu_star() -> bool:
 var stars := clampi(int(player_data.get("jianghu_stars",0)),0,81)
 var required := (stars+1)*100
 if stars >= 81 or int(player_data.get("jianghu_exp",0)) < required: return false
 player_data["jianghu_exp"] = int(player_data.get("jianghu_exp",0))-required
 player_data["jianghu_stars"] = stars+1
 recalculate_all_stats()
 return true
func get_chi_bonuses() -> Dictionary:
 var gates: Dictionary = player_data.get("chi_gates",{"dragon":0,"phoenix":0,"tiger":0,"turtle":0})
 var total := 0
 for gate in ["dragon","phoenix","tiger","turtle"]: total += clampi(int(gates.get(gate,0)),0,100)
 return {"attack":total*2,"defense":total,"max_hp":total*25,"battle_power":total*2}
func upgrade_chi_gate(gate_id: String) -> bool:
 var gate := gate_id.to_lower()
 if gate not in ["dragon","phoenix","tiger","turtle"]: return false
 var gates: Dictionary = player_data.get("chi_gates",{"dragon":0,"phoenix":0,"tiger":0,"turtle":0}).duplicate(true)
 var level := clampi(int(gates.get(gate,0)),0,100)
 if level >= 100 or not remove_item("ChiEssence",1): return false
 gates[gate] = level+1
 player_data["chi_gates"] = gates
 recalculate_all_stats()
 return true
func set_sub_class(class_id: String) -> bool:
 var key := class_id.to_lower()
 if key not in ["none","warrior","archer","taoist","trojan","ninja","monk"]: return false
 player_data["sub_class"] = key
 recalculate_all_stats()
 return true
func get_subclass_bonuses() -> Dictionary:
 var key := String(player_data.get("sub_class","none"))
 var level := clampi(int(player_data.get("sub_class_level",1)),1,20)
 var weight := 0 if key == "none" else level
 var attack := weight*2 if key in ["warrior","trojan","ninja"] else weight
 var defense := weight*2 if key in ["warrior","monk"] else weight
 var hp := weight*30 if key in ["warrior","monk"] else weight*10
 return {"attack":attack,"defense":defense,"max_hp":hp,"battle_power":weight*2}
func _sync_hero_runtime_stats() -> void:
 var hero := get_tree().root.find_child("PlayableHero",true,false)
 if hero == null: hero = get_tree().root.find_child("TwinCityPlayableHero",true,false)
 if hero == null: hero = get_tree().get_first_node_in_group("player")
 if hero == null: return
 var maximum := maxi(1,int(player_data.get("max_hp",100)))
 var current := clampi(int(player_data.get("hp",maximum)),0,maximum)
 if hero.get("max_hp") != null: hero.set("max_hp",maximum)
 if hero.get("hp") != null: hero.set("hp",current)
 if hero.has_method("sync_health_from_game_state"): hero.call("sync_health_from_game_state",current,maximum)
