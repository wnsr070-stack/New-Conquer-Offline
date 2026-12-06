extends RefCounted
class_name MonsterGeneratorTable
const ACTIVATION_DISTANCE_M := 45.0
const CAMP_SIZE_M := Vector2(40.0,40.0)
const CITY_ORDER := ["TwinCity","PhoenixCastle","ApeMountain","DesertCity","BirdIsland"]
const CITY_CENTER_FALLBACKS := {"TwinCity":Vector3(0,0,0),"PhoenixCastle":Vector3(950,0,950),"ApeMountain":Vector3(0,0,-1150),"DesertCity":Vector3(-1150,0,150),"BirdIsland":Vector3(1150,0,-350)}
const CAMP_OFFSETS := {
 "TwinCity":[Vector3(0,0,-500),Vector3(0,0,-570),Vector3(-500,0,0),Vector3(-570,0,0),Vector3(500,0,0),Vector3(570,0,0),Vector3(0,0,500),Vector3(0,0,570)],
 "PhoenixCastle":[Vector3(0,0,-500),Vector3(-500,0,0),Vector3(500,0,0),Vector3(0,0,500),Vector3(-370,0,-370),Vector3(370,0,370)],
 "ApeMountain":[Vector3(0,0,-500),Vector3(-500,0,0),Vector3(500,0,0),Vector3(0,0,500),Vector3(-370,0,370),Vector3(370,0,-370)],
 "DesertCity":[Vector3(0,0,-500),Vector3(-500,0,0),Vector3(500,0,0),Vector3(0,0,500),Vector3(-370,0,-370),Vector3(370,0,370)],
 "BirdIsland":[Vector3(0,0,-500),Vector3(-500,0,0),Vector3(500,0,0),Vector3(0,0,500),Vector3(-370,0,370),Vector3(370,0,-370)]
}
const MONSTERS := [
 {"id":"Pheasant","cq_name":"Pheasant","city":"TwinCity","level":1,"hp":33,"damage":8,"defense":2,"exp":15,"gold_min":5,"gold_max":15,"rest_secs":4.0,"camp_sizes":[40,40],"model_file":"res://assets/phase3b/monsters/normal/chicken.glb"},
 {"id":"Turtledove","cq_name":"Turtledove","city":"TwinCity","level":7,"hp":81,"damage":18,"defense":5,"exp":35,"gold_min":10,"gold_max":25,"rest_secs":4.0,"camp_sizes":[40,40],"model_file":"res://assets/phase3b/monsters/normal/pigeon.glb"},
 {"id":"Robin","cq_name":"Robin","city":"TwinCity","level":12,"hp":183,"damage":32,"defense":9,"exp":65,"gold_min":20,"gold_max":40,"rest_secs":4.0,"camp_sizes":[40,40],"model_file":"res://assets/phase3b/monsters/normal/birb.glb"},
 {"id":"Apparition","cq_name":"Apparition","city":"TwinCity","level":17,"hp":303,"damage":50,"defense":14,"exp":110,"gold_min":30,"gold_max":60,"rest_secs":4.5,"camp_sizes":[40,40],"model_file":"res://assets/phase3b/monsters/normal/ghost.glb"},
 {"id":"Bandit","cq_name":"Bandit","city":"PhoenixCastle","level":22,"hp":548,"damage":78,"defense":20,"exp":180,"gold_min":40,"gold_max":80,"rest_secs":4.5,"camp_sizes":[40,40],"model_file":"res://assets/phase3b/monsters/normal/bunny.glb"},
 {"id":"Ratling","cq_name":"Ratling","city":"PhoenixCastle","level":30,"hp":850,"damage":115,"defense":30,"exp":270,"gold_min":60,"gold_max":120,"rest_secs":4.5,"camp_sizes":[40,40],"model_file":"res://assets/phase3b/monsters/normal/dog.glb"},
 {"id":"Macaque","cq_name":"Macaque","city":"PhoenixCastle","level":40,"hp":1350,"damage":170,"defense":42,"exp":410,"gold_min":80,"gold_max":160,"rest_secs":4.5,"camp_sizes":[40,40],"model_file":"res://assets/phase3b/monsters/normal/orc.glb"},
 {"id":"Giant Ape","cq_name":"Giant Ape","city":"ApeMountain","level":45,"hp":2100,"damage":245,"defense":60,"exp":620,"gold_min":100,"gold_max":220,"rest_secs":5.0,"camp_sizes":[40,40],"model_file":"res://assets/phase3b/monsters/normal/yeti.glb"},
 {"id":"Thunder Ape","cq_name":"Thunder Ape","city":"ApeMountain","level":55,"hp":3200,"damage":340,"defense":80,"exp":900,"gold_min":150,"gold_max":300,"rest_secs":5.0,"camp_sizes":[40,40],"model_file":"res://assets/phase3b/monsters/normal/frog.glb"},
 {"id":"Snakeman","cq_name":"Snakeman","city":"ApeMountain","level":65,"hp":4900,"damage":480,"defense":110,"exp":1350,"gold_min":200,"gold_max":400,"rest_secs":5.0,"camp_sizes":[40,40],"model_file":"res://assets/world_clean/assets/models/enemies/mushroomdog/MushroomdogModel.glb"},
 {"id":"Sand Monster","cq_name":"Sand Monster","city":"DesertCity","level":70,"hp":7200,"damage":650,"defense":145,"exp":1950,"gold_min":300,"gold_max":600,"rest_secs":5.0,"camp_sizes":[40,40],"model_file":"res://assets/phase3b/monsters/normal/cactoro.glb"},
 {"id":"Hill Monster","cq_name":"Hill Monster","city":"DesertCity","level":85,"hp":10500,"damage":880,"defense":185,"exp":2800,"gold_min":400,"gold_max":800,"rest_secs":5.0,"camp_sizes":[40,40],"model_file":"res://assets/phase3b/monsters/normal/dino.glb"},
 {"id":"Blade Ghost","cq_name":"Blade Ghost","city":"DesertCity","level":95,"hp":15000,"damage":1180,"defense":230,"exp":3900,"gold_min":500,"gold_max":1000,"rest_secs":5.5,"camp_sizes":[40,40],"model_file":"res://assets/phase3b/monsters/normal/blob.glb"},
 {"id":"Birdman","cq_name":"Birdman","city":"BirdIsland","level":100,"hp":21500,"damage":1550,"defense":290,"exp":5400,"gold_min":700,"gold_max":1300,"rest_secs":5.5,"camp_sizes":[40,40],"model_file":"res://assets/phase3b/monsters/normal/armabee.glb"},
 {"id":"HawKing","cq_name":"HawKing","city":"BirdIsland","level":115,"hp":30000,"damage":2050,"defense":360,"exp":7500,"gold_min":900,"gold_max":1800,"rest_secs":5.5,"camp_sizes":[40,40],"model_file":"res://assets/phase3b/monsters/normal/demon.glb"},
 {"id":"Senior Birdman","cq_name":"Senior Birdman","city":"BirdIsland","level":130,"hp":45000,"damage":2500,"defense":420,"exp":9500,"gold_min":1200,"gold_max":2400,"rest_secs":5.5,"camp_sizes":[40,40],"model_file":"res://assets/phase3b/monsters/normal/alien.glb"}
]
const WORLD_BOSSES := [
 {"id":"Mushroom King","city":"TwinCity","level":25,"hp":12000,"damage":220,"defense":160,"exp":3500,"gold_min":3000,"gold_max":6000,"boss_tier":"quest","is_major_boss":false,"max_npc":1,"scale":2.5,"rest_secs":45.0},
 {"id":"Orc Skull","city":"PhoenixCastle","level":55,"hp":45000,"damage":580,"defense":280,"exp":12000,"gold_min":7000,"gold_max":12000,"boss_tier":"world","is_major_boss":true,"max_npc":1,"scale":2.5,"rest_secs":60.0},
 {"id":"Alpaking Evolved","city":"ApeMountain","level":85,"hp":110000,"damage":1100,"defense":480,"exp":30000,"gold_min":12000,"gold_max":20000,"boss_tier":"world","is_major_boss":true,"max_npc":1,"scale":2.5,"rest_secs":60.0},
 {"id":"Blue Demon","city":"DesertCity","level":110,"hp":250000,"damage":1950,"defense":760,"exp":70000,"gold_min":20000,"gold_max":35000,"boss_tier":"world","is_major_boss":true,"max_npc":1,"scale":2.5,"rest_secs":60.0},
 {"id":"Dragon Evolved","cq_name":"Terato Dragon","city":"BirdIsland","level":135,"hp":600000,"damage":3500,"defense":1200,"exp":180000,"gold_min":35000,"gold_max":60000,"boss_tier":"world","is_major_boss":true,"max_npc":1,"scale":2.5,"rest_secs":60.0}
]
const QUEST_BOSSES := [{"id":"Reborn Guardian","cq_name":"Terato Dragon","city":"BirdIsland","level":130,"hp":900000,"damage":4200,"defense":1600,"exp":250000,"gold_min":50000,"gold_max":75000,"boss_tier":"reborn","is_major_boss":false,"max_npc":1,"scale":2.7,"rest_secs":45.0,"quest_drop_items":["CleanWater","DragonGem","PhoenixGem","RainbowGem","VioletGem","FuryGem","MoonGem","KylinGem"]}]
static func camp_count() -> int:
 var n := 0
 for monster in MONSTERS: n += monster.camp_sizes.size()
 return n
static func scheduled_normal_count() -> int:
 var n := 0
 for monster in MONSTERS:
  for amount in monster.camp_sizes: n += int(amount)
 return n
static func king_count() -> int:
 return camp_count()
static func scheduled_world_count() -> int:
 return scheduled_normal_count()+WORLD_BOSSES.size()
static func validate() -> PackedStringArray:
 var errors := PackedStringArray()
 if MONSTERS.size()!=16: errors.append("Expected 16 normal monster definitions")
 if WORLD_BOSSES.size()!=5: errors.append("Expected five world bosses")
 var models := {}
 var names := {}
 for monster in MONSTERS:
  var city := String(monster.city)
  if not CITY_CENTER_FALLBACKS.has(city): errors.append("Missing city center: "+city)
  if monster.camp_sizes.size()>CAMP_OFFSETS.get(city,[]).size(): errors.append("Insufficient camps: "+String(monster.id))
  var model := String(monster.get("model_file",""))
  if model.is_empty() or models.has(model): errors.append("Missing/duplicate GLB: "+String(monster.id))
  models[model]=true
  var name := String(monster.get("cq_name",""))
  if name.is_empty() or names.has(name): errors.append("Missing/duplicate CQ name: "+String(monster.id))
  names[name]=true
  var offsets: Array = CAMP_OFFSETS.get(city,[])
  for i in range(monster.camp_sizes.size()):
   if int(monster.camp_sizes[i])<35 or int(monster.camp_sizes[i])>40: errors.append("Invalid camp population: "+String(monster.id))
   var radius := (offsets[i] as Vector3).length()
   if radius<460.0 or radius>660.0: errors.append("Camp outside 350-550m perimeter: "+String(monster.id))
 var previous := {"level":0,"hp":0,"damage":0,"defense":0,"exp":0,"gold_min":0,"gold_max":0}
 for monster in MONSTERS:
  for key in previous:
   if int(monster.get(key,0))<=int(previous[key]): errors.append("Non-monotonic progression: "+String(monster.id)+" "+String(key))
   previous[key]=int(monster.get(key,0))
 var major := 0
 for boss in WORLD_BOSSES:
  if int(boss.max_npc)!=1 or float(boss.scale)!=2.5: errors.append("Invalid boss policy: "+String(boss.id))
  if bool(boss.get("is_major_boss",false)): major+=1
 if major!=4: errors.append("Expected four major world bosses")
 if QUEST_BOSSES.size()!=1 or int(QUEST_BOSSES[0].level)<130: errors.append("Reborn boss must be level 130+")
 return errors
