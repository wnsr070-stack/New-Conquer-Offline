extends Node3D
const WorldBuilder = preload("res://scripts/JDungeonTwinCityBuilder.gd")
func _ready() -> void:
    build()
func build() -> bool:
    return WorldBuilder.build_single_city(self,"PhoenixCastle")
