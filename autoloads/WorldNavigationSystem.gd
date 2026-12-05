extends Node
## Unified city directory, target navigation and instant travel.

const CITY_DIRECTORIES := {
    "TwinCity": {
        "Celestine":{"position":Vector3(-9,0,-58),"type":"npc"},"GeneralQing":{"position":Vector3(-4.5,0,-58),"type":"npc"},"ImperialEnvoy":{"position":Vector3(0,0,-58),"type":"npc"},"RebirthMaster":{"position":Vector3(4.5,0,-58),"type":"npc"},"ItemSocketingMaster":{"position":Vector3(9,0,-58),"type":"npc"},
        "ArcherGod":{"position":Vector3(-22,0,-18),"type":"npc"},"EventMaster":{"position":Vector3(-22,0,-13.5),"type":"npc"},"MonsterSlayer":{"position":Vector3(-22,0,-9),"type":"npc"},"GemCollector":{"position":Vector3(-22,0,-4.5),"type":"npc"},"TCGuide":{"position":Vector3(-22,0,0),"type":"npc"},"ArenaGuard":{"position":Vector3(-22,0,4.5),"type":"npc"},
        "Blacksmith":{"position":Vector3(-22.5,0,20),"type":"npc"},"Armorer":{"position":Vector3(-18,0,20),"type":"npc"},"ArtisanMaster":{"position":Vector3(-13.5,0,20),"type":"npc"},"AccessoryMerchant":{"position":Vector3(-9,0,20),"type":"npc"},"WeaponMaster":{"position":Vector3(-4.5,0,20),"type":"npc"},"GuildOfficer":{"position":Vector3(0,0,20),"type":"npc"},"Pharmacist":{"position":Vector3(4.5,0,20),"type":"npc"},"Warehouseman":{"position":Vector3(9,0,20),"type":"npc"},"Ming":{"position":Vector3(13.5,0,20),"type":"npc"},"LongDong":{"position":Vector3(18,0,20),"type":"npc"},"GuildDirector":{"position":Vector3(22.5,0,20),"type":"npc"},
        "Conductress":{"position":Vector3(22,0,0),"type":"npc"},"Blacknull":{"position":Vector3(22,0,-4.5),"type":"npc"},"F.Chen":{"position":Vector3(22,0,-9),"type":"npc"},"Synsia":{"position":Vector3(22,0,-13.5),"type":"npc"},"DailyEnvoy":{"position":Vector3(22,0,-18),"type":"npc"},"LoveStone":{"position":Vector3(22,0,4.5),"type":"npc"},"Fortuneteller":{"position":Vector3(22,0,9),"type":"npc"},"CaptainLi":{"position":Vector3(22,0,13.5),"type":"npc"},
        "CentralPlaza":{"position":Vector3(0,0,0),"type":"landmark"},"ImperialPalace":{"position":Vector3(0,3.5,-75),"type":"landmark"},"QuestHall":{"position":Vector3(-92,0,-92),"type":"landmark"},"Pagoda":{"position":Vector3(92,0,-92),"type":"landmark"},"TeaHouse":{"position":Vector3(92,0,92),"type":"landmark"},"BlacksmithForge":{"position":Vector3(-92,0,92),"type":"landmark"}
    },
    "PhoenixCastle":{"Pharmacist":{"position":Vector3(-9,0,-98),"type":"npc"},"Blacksmith":{"position":Vector3(-4.5,0,-98),"type":"npc"},"Warehouseman":{"position":Vector3(0,0,-98),"type":"npc"},"Conductress":{"position":Vector3(4.5,0,-98),"type":"npc"},"CoachLin":{"position":Vector3(9,0,-98),"type":"npc"},"Alchemist":{"position":Vector3(13.5,0,-98),"type":"npc"},"CityCenter":{"position":Vector3.ZERO,"type":"landmark"}},
    "ApeMountain":{"Pharmacist":{"position":Vector3(-84,0,-52),"type":"npc"},"Blacksmith":{"position":Vector3(-79.5,0,-52),"type":"npc"},"Warehouseman":{"position":Vector3(-75,0,-52),"type":"npc"},"Conductress":{"position":Vector3(-70.5,0,-52),"type":"npc"},"SolarSaint":{"position":Vector3(-66,0,-52),"type":"npc"},"CelestialTaoist":{"position":Vector3(-61.5,0,-52),"type":"npc"},"CityCenter":{"position":Vector3.ZERO,"type":"landmark"}},
    "DesertCity":{"Pharmacist":{"position":Vector3(-6.75,0,-88),"type":"npc"},"Blacksmith":{"position":Vector3(-2.25,0,-88),"type":"npc"},"Warehouseman":{"position":Vector3(2.25,0,-88),"type":"npc"},"Conductress":{"position":Vector3(6.75,0,-88),"type":"npc"},"CityCenter":{"position":Vector3.ZERO,"type":"landmark"}},
    "BirdIsland":{"Pharmacist":{"position":Vector3(25.25,4.6,2),"type":"npc"},"Blacksmith":{"position":Vector3(29.75,4.6,2),"type":"npc"},"Warehouseman":{"position":Vector3(34.25,4.6,2),"type":"npc"},"Conductress":{"position":Vector3(38.75,4.6,2),"type":"npc"},"CityCenter":{"position":Vector3(0,4.6,0),"type":"landmark"}},
    "Market":{"CloudSaint":{"position":Vector3(-9,0,14),"type":"npc"},"TaoistMoon":{"position":Vector3(-4.5,0,14),"type":"npc"},"BlessedGreatMaster":{"position":Vector3(0,0,14),"type":"npc"},"Warehouseman":{"position":Vector3(4.5,0,14),"type":"npc"},"Conductress":{"position":Vector3(9,0,14),"type":"npc"},"MarketSquare":{"position":Vector3.ZERO,"type":"landmark"}}
}
const CONDUCTRESS_DESTINATIONS := ["TwinCity","PhoenixCastle","ApeMountain","DesertCity","BirdIsland","Market"]
var last_target_id := ""
var navigation_in_progress := false

func get_city_directory(city_id: String) -> Dictionary:
    var directory: Dictionary = CITY_DIRECTORIES.get(city_id,{})
    return directory.duplicate(true)

func navigate_to_target(target_id: String) -> bool:
    if navigation_in_progress:
        return false
    var world_map := get_node_or_null("/root/WorldMapManager")
    if world_map == null:
        push_error("WORLD_NAVIGATION_WORLD_MAP_MANAGER_MISSING")
        return false
    var city_id := String(world_map.current_city)
    var directory := get_city_directory(city_id)
    if not directory.has(target_id):
        for candidate_city in CITY_DIRECTORIES:
            if CITY_DIRECTORIES[candidate_city].has(target_id):
                city_id = candidate_city
                directory = get_city_directory(city_id)
                break
    if not directory.has(target_id):
        push_warning("WORLD_NAVIGATION_TARGET_UNKNOWN: "+target_id)
        return false
    var destination: Vector3 = directory[target_id].get("position",Vector3.ZERO)
    last_target_id = target_id
    if city_id == String(world_map.current_city):
        var settings := get_node_or_null("/root/GameSettings")
        if settings != null and not bool(settings.get_setting("auto_walk",true)):
            print("WORLD_NAVIGATION_AUTO_WALK_DISABLED: target=",target_id)
            return false
        _navigate_player_gradually(destination)
        return true
    navigation_in_progress = true
    world_map.travel_to_city(city_id,destination)
    await get_tree().process_frame
    await get_tree().process_frame
    _place_player(destination)
    navigation_in_progress = false
    return true

func instant_teleport(destination_city_id: String, spawn_pos: Vector3) -> bool:
    var world_map := get_node_or_null("/root/WorldMapManager")
    if world_map == null or not world_map.CITY_SCENES.has(destination_city_id):
        push_warning("WORLD_NAVIGATION_DESTINATION_UNKNOWN: "+destination_city_id)
        return false
    if navigation_in_progress:
        return false
    navigation_in_progress = true
    world_map.travel_to_city(destination_city_id,spawn_pos)
    await get_tree().process_frame
    await get_tree().process_frame
    _place_player(spawn_pos)
    navigation_in_progress = false
    print("WORLD_INSTANT_TELEPORT_OK: city=",destination_city_id," spawn=",spawn_pos)
    return true

func _navigate_player_gradually(destination: Vector3) -> void:
    var player := get_tree().get_first_node_in_group("player")
    if player == null or not is_instance_valid(player):
        push_warning("WORLD_NAVIGATION_PLAYER_NOT_FOUND")
        return
    if OS.get_environment("CI_CAPTURE") == "1":
        _place_player(destination)
        print("WORLD_NAVIGATION_QA_SNAP: destination=",destination)
        return
    if player.has_method("set_navigation_target"):
        player.call("set_navigation_target",destination)
        print("WORLD_NAVIGATION_WALK_TARGET_SET: destination=",destination)
        return
    var has_move_target := false
    for property in player.get_property_list():
        if String(property.name) == "move_target":
            player.set("move_target",destination)
        elif String(property.name) == "has_move_target":
            player.set("has_move_target",true)
            has_move_target = true
    if not has_move_target:
        push_warning("WORLD_NAVIGATION_PLAYER_MISSING_MOVE_TARGET")

func _place_player(position: Vector3) -> void:
    var player := get_tree().get_first_node_in_group("player")
    if player is Node3D:
        (player as Node3D).global_position = position
        if player is CharacterBody3D:
            (player as CharacterBody3D).velocity = Vector3.ZERO

func clear_cache() -> void:
    last_target_id = ""
    navigation_in_progress = false
    var player = get_tree().get_first_node_in_group("player") if is_inside_tree() else null
    if is_instance_valid(player) and player.has_method("clear_navigation_target"):
        player.call("clear_navigation_target")

func navigate_to_position(city_id: String, destination: Vector3) -> bool:
    var world_map := get_node_or_null("/root/WorldMapManager")
    if world_map == null or not world_map.CITY_SCENES.has(city_id): return false
    if navigation_in_progress: return false
    if city_id == String(world_map.current_city):
        var settings := get_node_or_null("/root/GameSettings")
        if settings != null and not bool(settings.get_setting("auto_walk",true)):
            print("WORLD_NAVIGATION_AUTO_WALK_DISABLED: city=",city_id)
            return false
        _navigate_player_gradually(destination)
        return true
    navigation_in_progress = true
    world_map.travel_to_city(city_id,destination)
    await get_tree().process_frame
    await get_tree().process_frame
    _place_player(destination)
    navigation_in_progress = false
    return true


func get_conductress_destinations() -> Array[String]:
    var result: Array[String] = []
    for city in CONDUCTRESS_DESTINATIONS: result.append(city)
    return result
func travel_via_conductress(destination_city_id: String) -> bool:
    if destination_city_id not in CONDUCTRESS_DESTINATIONS: return false
    return await instant_teleport(destination_city_id,Vector3.ZERO)
