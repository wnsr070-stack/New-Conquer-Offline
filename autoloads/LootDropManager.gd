extends Node
signal loot_dropped(drop_node: Node3D,item_data: Dictionary)
signal loot_collected(item_data: Dictionary)
const AUTO_LOOT_DISTANCE:=2.2
const NORMAL_DESPAWN_SECONDS:=120.0
const RARE_DESPAWN_SECONDS:=120.0
const ASSET_MANIFEST_PATH:="res://assets/items_and_consumables/asset_manifest.json"
const MODEL_ROOT:="res://assets/imported_rpg/models/"
const MODEL_BY_TYPE:={"gold_small":"loot/coin.glb","gold_medium":"loot/coin_stack_large.glb","gold_large":"loot/chest_gold.glb","meteor":"weapons/axe_1handed.gltf","dragon_ball":"weapons/wand.gltf","dragon_gem":"weapons/dagger.gltf","phoenix_gem":"weapons/staff.gltf","rainbow_gem":"weapons/crossbow_1handed.gltf","violet_gem":"weapons/shield_round.gltf","moon_gem":"weapons/sword_1handed.gltf","hp_potion":"loot/bottle_A_green.glb","mp_potion":"loot/bottle_B_green.glb","panacea":"loot/box_small_decorated.glb","gear_box":"loot/chest.glb","random_weapon":"weapons/sword_2handed.gltf","random_armor":"loot/barrel_large_decorated.glb"}
const RARITY_COLORS:={"normal":Color(1,1,1),"refined":Color(0.22,0.62,1),"refinedblue":Color(0.22,0.62,1),"unique":Color(0.18,0.95,0.34),"uniquegreen":Color(0.18,0.95,0.34),"elite":Color(1,0.20,0.16),"elitered":Color(1,0.20,0.16),"super":Color(1,0.78,0.16),"meteor":Color(1,0.78,0.16),"dragonball":Color(1,0.78,0.16)}
var _rng:=RandomNumberGenerator.new()
var _drops:Dictionary={}
var _next_drop_id:=1
var _asset_manifest_summary:Dictionary={"assets":0,"models":0,"icons":0,"missing":0}
var _asset_manifest_valid:=false
var _icon_texture_cache:Dictionary={}

func _ready()->void:
	_rng.randomize()
	_load_asset_manifest()
	set_process(true)
	print("PHASE4D_LOOT_DROP_MANAGER_READY: auto_loot=2.2m scatter=1.5-3.5m normal_ttl=120s rare_ttl=120s")

func _process(delta:float)->void:
	_tick_despawn(delta)
	var hero:=_find_hero()
	var settings:=get_node_or_null("/root/GameSettings")
	if hero!=null and (settings==null or bool(settings.get_setting("auto_loot",true))): try_auto_loot(hero)

func _find_hero()->Node3D:
	var hero:=get_tree().root.find_child("PlayableHero",true,false)
	if hero is Node3D: return hero as Node3D
	hero=get_tree().root.find_child("TwinCityPlayableHero",true,false)
	return hero as Node3D if hero is Node3D else null

func _load_asset_manifest()->void:
	_asset_manifest_valid=false
	if not ResourceLoader.exists(ASSET_MANIFEST_PATH) and not FileAccess.file_exists(ASSET_MANIFEST_PATH):
		push_warning("PHASE4D_LOOT_ASSET_MANIFEST_MISSING: "+ASSET_MANIFEST_PATH)
		return
	var file:=FileAccess.open(ASSET_MANIFEST_PATH,FileAccess.READ)
	if file==null: push_warning("PHASE4D_LOOT_ASSET_MANIFEST_UNREADABLE"); return
	var parsed:Variant=JSON.parse_string(file.get_as_text())
	file.close()
	if not parsed is Dictionary: push_warning("PHASE4D_LOOT_ASSET_MANIFEST_INVALID"); return
	var assets:Array=parsed.get("assets",[])
	var models:=0
	var icons:=0
	var missing:=0
	for entry in assets:
		if not entry is Dictionary:
			print("PHASE4D_LOOT_ASSET_MISSING_PATH: <invalid-manifest-entry>")
			missing+=1
			continue
		var relative_path:=String(entry.get("path",""))
		var asset_path:="res://"+relative_path.trim_prefix("res://")
		if asset_path.ends_with(".txt"):
			if not FileAccess.file_exists(asset_path):
				print("PHASE4D_LOOT_ASSET_MISSING_PATH: ", asset_path)
				missing+=1
			else:
				print("PHASE4D_LOOT_LICENSE_FILE_OK: ", asset_path)
			continue
		if relative_path.is_empty() or (not ResourceLoader.exists(asset_path) and not FileAccess.file_exists(asset_path)):
			print("PHASE4D_LOOT_ASSET_MISSING_PATH: ", asset_path)
			missing+=1
			continue
		if asset_path.ends_with(".glb"):
			models+=1
		elif asset_path.ends_with(".png"):
			icons+=1
	var required_model_files:Dictionary={}
	for model_key in MODEL_BY_TYPE: required_model_files[String(MODEL_BY_TYPE[model_key])]=true
	var required_models_valid:=true
	for model_file in required_model_files:
		var required_path:=MODEL_ROOT+String(model_file)
		if not ResourceLoader.exists(required_path) and not FileAccess.file_exists(required_path):
			required_models_valid=false
			print("PHASE4D_LOOT_ASSET_MISSING_PATH: ", required_path)
			missing+=1
	var items:Dictionary=parsed.get("items",{})
	var required_items:Array[String]=["Gold","Meteor","DragonBall","DragonGem","PhoenixGem","RainbowGem","VioletGem","MoonGem","HPPotion","MPPotion","Panacea","GearBox","RandomWeapon","RandomArmor"]
	var definitions_valid:=String(parsed.get("schema",""))=="conquer-offline-loot-v1" and items.size()>=required_items.size()
	for item_id in required_items:
		if not items.has(item_id) or not items[item_id] is Dictionary:
			definitions_valid=false
			continue
		var definition:Dictionary=items[item_id]
		if String(definition.get("item_type","")).is_empty() or String(definition.get("category","")).is_empty() or String(definition.get("model_key","")).is_empty(): definitions_valid=false
	var categories:Dictionary=parsed.get("categories",{})
	for category in ["currency","upgrade_materials","gems","potions","equipment"]:
		if not categories.get(category,[]) is Array or (categories.get(category,[]) as Array).is_empty(): definitions_valid=false
	_asset_manifest_summary={"assets":assets.size(),"models":models,"icons":icons,"missing":missing,"items":items.size(),"required_models":required_model_files.size()}
	var assets_valid:=assets.size()>=145 and models>=12 and icons>=131 and missing==0 and required_models_valid
	_asset_manifest_valid=definitions_valid and assets_valid
	print("PHASE4D_LOOT_ASSET_MANIFEST_CHECK: assets=",assets.size()," models=",models," icons=",icons," missing=",missing," definitions=",items.size()," required_models=",required_model_files.size()," valid=",_asset_manifest_valid)
	if not _asset_manifest_valid: push_warning("PHASE4D_LOOT_ASSET_MANIFEST_NOT_COMPLETE: "+str(_asset_manifest_summary))

func get_asset_manifest_summary()->Dictionary:
	var summary:Dictionary=_asset_manifest_summary.duplicate(true)
	summary["definitions"]=int(summary.get("items",0))
	return summary
func is_asset_manifest_valid()->bool: return _asset_manifest_valid
func get_icon_texture(asset_path:String)->Texture2D:
	var path:=asset_path if asset_path.begins_with("res://") else "res://"+asset_path.trim_prefix("/")
	if _icon_texture_cache.has(path): return _icon_texture_cache[path] as Texture2D
	if not ResourceLoader.exists(path): return null
	var texture:=ResourceLoader.load(path) as Texture2D
	if texture!=null: _icon_texture_cache[path]=texture
	return texture
func get_supported_drop_categories()->Array[String]: return ["Gold","Meteor","Dragon Ball","Gems","Potions","Gear"]
func get_gold_visual_variant(amount:int)->String:
	if amount>=10000: return "gold_large"
	if amount>=1000: return "gold_medium"
	return "gold_small"
func get_lifetime_for_item(item_id:String,rarity:String="Normal")->float:
	var normalized:=item_id.to_lower().replace(" ","").replace("_","")
	return RARE_DESPAWN_SECONDS if normalized in ["meteor","dragonball"] or rarity.to_lower()=="super" else NORMAL_DESPAWN_SECONDS

func on_monster_killed(monster:Node3D)->int:
	if monster==null or not is_instance_valid(monster): return 0
	var origin:=monster.global_position
	var is_boss:=bool(monster.get("is_king")) or bool(monster.get("is_boss"))
	var spawned:=0
	var gold_roll:=_rng.randf()
	var definition: Dictionary = monster.get("definition") if monster.get("definition") is Dictionary else {}
	if is_boss or gold_roll<0.88:
		var gold_min := maxi(1,int(definition.get("gold_min",1)))
		var gold_max := maxi(gold_min,int(definition.get("gold_max",999)))
		var amount := _rng.randi_range(gold_min,gold_max)
		if spawn_drop({"item_id":"Gold","item_type":"Gold","amount":amount,"rarity":"Normal"},origin)!=null: spawned+=1
	if _rng.randf()<(0.30 if is_boss else 0.045):
		if spawn_drop({"item_id":"Meteor","item_type":"Meteor","amount":1,"rarity":"Super"},origin)!=null: spawned+=1
	if _rng.randf()<(0.025 if is_boss else 0.0015):
		if spawn_drop({"item_id":"DragonBall","item_type":"Dragon Ball","amount":1,"rarity":"Super"},origin)!=null: spawned+=1
	if _rng.randf()<(0.32 if is_boss else 0.10):
		var gem_id := String(["DragonGem","PhoenixGem","RainbowGem","VioletGem","MoonGem"][_rng.randi_range(0,4)])
		if spawn_drop({"item_id":gem_id,"item_type":"Gems","amount":1,"rarity":"Elite"},origin)!=null: spawned+=1
	if _rng.randf()<(0.40 if is_boss else 0.16):
		var potion_id := String(["HPPotion","MPPotion","Panacea"][_rng.randi_range(0,2)])
		if spawn_drop({"item_id":potion_id,"item_type":"Potions","amount":_rng.randi_range(1,3),"rarity":"Refined"},origin)!=null: spawned+=1
	if _rng.randf()<(0.06 if is_boss else 0.008):
		var material := String(["EuxeniteOre","RebuildOre","CleanWater","PeaceCommandToken","ChaosCommandToken","DesertedCommandToken","ProsperousCommandToken","DisturbedCommandToken","CalmedCommandToken"][_rng.randi_range(0,8)])
		if spawn_drop({"item_id":material,"item_type":"Quest Material","amount":1,"rarity":"Refined"},origin)!=null: spawned+=1
	if is_boss and _rng.randf()<0.12:
		if spawn_drop({"item_id":"MountBox","item_type":"Mount Treasure Box","amount":1,"rarity":"Super"},origin)!=null: spawned+=1
	if is_boss and _rng.randf()<0.12:
		if spawn_drop({"item_id":"GarmentBox","item_type":"Garment Treasure Box","amount":1,"rarity":"Super"},origin)!=null: spawned+=1
	if is_boss and _rng.randf()<0.02:
		var relic := String(["SoulJade","MoonBox","CelestialStone","HeavenFan","StarTower","ThunderGem","GloryGem"][_rng.randi_range(0,6)])
		if spawn_drop({"item_id":relic,"item_type":"Quest Relic","amount":1,"rarity":"Super"},origin)!=null: spawned+=1
	if _rng.randf()<(0.24 if is_boss else 0.035):
		var gear_id := String(["GearBox","RandomWeapon","RandomArmor"][_rng.randi_range(0,2)])
		var quality := String(["Unique","Elite","Super"][_rng.randi_range(0,2)])
		if spawn_drop({"item_id":gear_id,"item_type":"Gear","amount":1,"rarity":quality},origin)!=null: spawned+=1
	var guaranteed: Array = get_guaranteed_quest_drops(definition)
	for quest_drop in guaranteed:
		if spawn_drop(quest_drop,origin)!=null: spawned+=1
	print("PHASE4D_MONSTER_LOOT_ROLLED: monster=",monster.name," boss=",is_boss," drops=",spawned)
	return spawned

func instantiate_loot_model(model_path:String)->Node3D:
	# Dummy/headless rendering must never instantiate imported mesh scenes: Godot's
	# renderer may query surfaces on a null MeshInstance3D during scene teardown.
	# Parse the source GLTF document only, then return a mesh-free validation node.
	if DisplayServer.get_name() == "headless":
		var headless_document := GLTFDocument.new()
		var headless_state := GLTFState.new()
		var headless_error: Error = headless_document.append_from_file(model_path, headless_state)
		if headless_error != OK:
			push_warning("PHASE4D_LOOT_GLTF_PARSE_FAILED: "+model_path+" error="+str(headless_error))
			return null
		var validated_root := Node3D.new()
		validated_root.name = "HeadlessGLTFValidated"
		validated_root.set_meta("gltf_source_path", model_path)
		return validated_root

	# Prefer Godot's imported PackedScene when an import sidecar/cache exists.
	if ResourceLoader.exists(model_path):
		var packed:=ResourceLoader.load(model_path) as PackedScene
		if packed!=null:
			var instance:=packed.instantiate() as Node3D
			if instance!=null:
				_remove_empty_mesh_instances(instance)
				return instance

	# Generated or checkout-provided GLB/GLTF files may have no .import sidecar.
	var document:=GLTFDocument.new()
	var state:=GLTFState.new()
	var parse_error:Error=document.append_from_file(model_path,state)
	if parse_error!=OK:
		push_warning("PHASE4D_LOOT_GLTF_PARSE_FAILED: "+model_path+" error="+str(parse_error))
		return null
	var generated:=document.generate_scene(state)
	if generated is Node3D:
		_remove_empty_mesh_instances(generated)
		return generated as Node3D
	if generated!=null: generated.free()
	push_warning("PHASE4D_LOOT_GLTF_ROOT_INVALID: "+model_path)
	return null

func _remove_empty_mesh_instances(node: Node) -> void:
	for child in node.get_children():
		if child is MeshInstance3D and (child as MeshInstance3D).mesh == null:
			node.remove_child(child)
			child.queue_free()
		else:
			_remove_empty_mesh_instances(child)

func spawn_drop(item_data:Dictionary,world_origin:Vector3)->Node3D:
	var item_id:=String(item_data.get("item_id",""))
	if item_id.is_empty(): return null
	var item_type:=String(item_data.get("item_type",item_id))
	var amount:=maxi(1,int(item_data.get("amount",1)))
	var rarity:=String(item_data.get("rarity","Normal"))
	var model_key:=_model_key(item_id,item_type,amount)
	var model_path:=MODEL_ROOT+String(MODEL_BY_TYPE.get(model_key,"loot/chest.glb"))
	var model:=instantiate_loot_model(model_path)
	if model==null:
		push_warning("PHASE4D_LOOT_MODEL_INVALID: "+model_path)
		return null
	var parent:Node=get_tree().current_scene
	if parent==null: parent=get_tree().root
	var drop_id:="loot_%08d" % _next_drop_id
	_next_drop_id+=1
	model.name="GroundLoot_"+drop_id
	parent.add_child(model)
	var angle:=_rng.randf_range(0.0,TAU)
	var radius:=_rng.randf_range(1.5,3.5)
	model.global_position=world_origin+Vector3(cos(angle)*radius,0.12,sin(angle)*radius)
	model.scale=Vector3.ONE*(0.28 if model_key.begins_with("gold_") else 0.34)
	model.set_meta("loot_drop_id",drop_id)
	var lifetime:=get_lifetime_for_item(item_id,rarity)
	var data:=item_data.duplicate(true)
	data["item_id"]=item_id
	data["item_type"]=item_type
	data["amount"]=amount
	data["rarity"]=rarity
	data["drop_id"]=drop_id
	data["lifetime"]=lifetime
	var resolved_item_name:=_display_name_for_drop(data)
	data["display_name"]=resolved_item_name
	model.set_meta("item_name",resolved_item_name)
	var vfx:=get_node_or_null("/root/AuraAndVFXManager")
	if vfx!=null and vfx.has_method("attach_loot_aura"): vfx.attach_loot_aura(model,rarity,item_type)
	_add_floating_icon(model,data)
	_add_floating_name(model,data)
	_drops[drop_id]={"node":model,"data":data,"remaining":lifetime}
	loot_dropped.emit(model,data.duplicate(true))
	print("PHASE4D_LOOT_DROP_CREATED: id=",drop_id," item=",item_id," amount=",amount," rarity=",rarity," scatter_m=",snappedf(radius,0.01)," ttl=",lifetime)
	return model

func _model_key(item_id:String,item_type:String,amount:int)->String:
	if item_id=="Gold": return get_gold_visual_variant(amount)
	var exact := {"Meteor":"meteor","DragonBall":"dragon_ball","DragonGem":"dragon_gem","PhoenixGem":"phoenix_gem","RainbowGem":"rainbow_gem","VioletGem":"violet_gem","MoonGem":"moon_gem","HPPotion":"hp_potion","MPPotion":"mp_potion","Panacea":"panacea","GearBox":"gear_box","RandomWeapon":"random_weapon","RandomArmor":"random_armor"}
	if exact.has(item_id): return String(exact[item_id])
	var normalized: String=(item_id+" "+item_type).to_lower()
	if "potion" in normalized: return "hp_potion"
	if "gem" in normalized: return "dragon_gem"
	return "gear_box"

func _add_floating_name(model:Node3D,data:Dictionary)->void:
	var label:=Label3D.new()
	label.name="GroundLootName"
	var item_name:=_display_name_for_drop(data)
	var amount:=int(data.get("amount",1))
	label.text=item_name+(" x"+str(amount) if amount>1 else "")
	label.billboard=BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test=true
	label.font_size=38
	label.pixel_size=0.007
	label.outline_size=6
	label.modulate=_rarity_color(String(data.get("rarity","Normal")))
	label.position=Vector3(0.0,0.82,0.0)
	model.add_child(label)

func _display_name_for_drop(data:Dictionary)->String:
	var supplied:=String(data.get("display_name",data.get("name",""))).strip_edges()
	if not supplied.is_empty(): return supplied
	var item_id:=String(data.get("item_id","Item"))
	var names:Dictionary={"Gold":"Gold","Meteor":"Meteor","DragonBall":"Dragon Ball","DragonGem":"Dragon Gem","PhoenixGem":"Phoenix Gem","RainbowGem":"Rainbow Gem","VioletGem":"Violet Gem","MoonGem":"Moon Gem","HPPotion":"HP Potion","MPPotion":"MP Potion","Panacea":"Panacea","GearBox":"Equipment Box","RandomWeapon":"Random Weapon","RandomArmor":"Random Armor"}
	return String(names.get(item_id,item_id.replace("_"," ")))

func _loot_icon_index(data:Dictionary)->int:
	var item_id:=String(data.get("item_id",""))
	var lookup:Dictionary={"Gold":0,"Meteor":1,"DragonBall":2,"DragonGem":3,"PhoenixGem":4,"RainbowGem":5,"VioletGem":6,"MoonGem":7,"HPPotion":8,"MPPotion":9,"Panacea":10,"GearBox":11,"RandomWeapon":12,"RandomArmor":13}
	if lookup.has(item_id): return int(lookup[item_id])
	return abs(hash(item_id)) % 72

func _add_floating_icon(model:Node3D,data:Dictionary)->void:
	var index:=clampi(_loot_icon_index(data),0,71)
	var icon_path := "res://assets/imported_rpg/ui/item_icons/Item__%02d.png" % index
	var icon_texture := load(icon_path) as Texture2D
	if icon_texture == null: return
	var icon:=Sprite3D.new()
	icon.name="GroundLootIcon"
	icon.texture=icon_texture
	icon.pixel_size=0.012
	icon.billboard=BaseMaterial3D.BILLBOARD_ENABLED
	icon.no_depth_test=true
	icon.position=Vector3(0.0,1.18,0.0)
	icon.shaded=false
	model.add_child(icon)

func _rarity_color(rarity:String)->Color:
	var key:=rarity.to_lower().replace("/","").replace(" ","")
	return RARITY_COLORS.get(key,RARITY_COLORS.normal)

func try_auto_loot(hero:Node3D)->int:
	if hero==null or not is_instance_valid(hero): return 0
	var collected:=0
	for drop_id in _drops.keys():
		if not _drops.has(drop_id): continue
		var record:Dictionary=_drops[drop_id]
		var node:=record.get("node") as Node3D
		if node==null or not is_instance_valid(node):
			_drops.erase(drop_id)
			continue
		if hero.global_position.distance_to(node.global_position)<=AUTO_LOOT_DISTANCE and collect_drop(String(drop_id)): collected+=1
	return collected

func collect_drop(drop_id:String)->bool:
	if not _drops.has(drop_id): return false
	var record:Dictionary=_drops[drop_id]
	var state:=get_node_or_null("/root/GameState")
	if state==null: return false
	var node:=record.get("node") as Node3D
	var data:Dictionary=record.get("data",{}).duplicate(true)
	var item_id:=String(data.get("item_id",""))
	var amount:=maxi(1,int(data.get("amount",1)))
	if item_id=="Gold":
		state.add_gold(amount)
	elif not state.add_item(item_id,amount):
		return false
	_drops.erase(drop_id)
	if state.has_method("save_game"): state.save_game()
	if node!=null and is_instance_valid(node): node.queue_free()
	loot_collected.emit(data)
	print("PHASE4D_LOOT_AUTO_PICKUP_OK: id=",drop_id," item=",item_id," amount=",amount," gold=",state.gold," inventory_count=",state.inventory.size())
	return true

func _tick_despawn(delta:float)->void:
	for drop_id in _drops.keys():
		if not _drops.has(drop_id): continue
		var record:Dictionary=_drops[drop_id]
		record["remaining"]=float(record.get("remaining",0.0))-delta
		if float(record["remaining"])<=0.0:
			var raw_node: Variant = record.get("node")
			_drops.erase(drop_id)
			if raw_node != null and is_instance_valid(raw_node):
				var node := raw_node as Node3D
				if node != null: node.queue_free()
			print("PHASE4D_LOOT_DESPAWNED: id=",drop_id)

func get_active_drop_count()->int: return _drops.size()
func clear_cache()->void:
	set_process(false)
	for record in _drops.values():
		var raw_node: Variant = record.get("node")
		if raw_node != null and is_instance_valid(raw_node):
			var node := raw_node as Node3D
			if node != null and not node.is_queued_for_deletion():
				node.queue_free()
	_drops.clear()
	print("PHASE4D_LOOT_DROP_MANAGER_CLEARED: pending_node_deletions=deferred")
func _exit_tree()->void: clear_cache()

func get_guaranteed_quest_drops(definition: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for item_id in definition.get("quest_drop_items", []):
		var normalized := String(item_id)
		if normalized.is_empty(): continue
		var item_type := "Gems" if normalized.ends_with("Gem") else "Quest Material"
		result.append({"item_id":normalized,"item_type":item_type,"amount":1,"rarity":"Super","guaranteed":true})
	return result
