extends Node3D
const WorldBuilder = preload("res://scripts/JDungeonTwinCityBuilder.gd")
func _ready() -> void:
    add_to_group("safe_zone")
    build()
    print("SAFE_MARKET_SCENE_READY: pvp=false city_id=Market monsters=false")
func build() -> bool:
    return WorldBuilder.build_single_city(self,"Market")
