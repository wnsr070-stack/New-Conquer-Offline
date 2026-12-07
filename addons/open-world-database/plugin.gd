@tool
extends EditorPlugin

func _enter_tree():
	if DisplayServer.get_name() == "headless":
		return

	var owdb_icon: Texture2D = load("res://addons/open-world-database/OWDB.svg") if ResourceLoader.exists("res://addons/open-world-database/OWDB.svg") else null
	var owdb_position_icon: Texture2D = load("res://addons/open-world-database/OWDBPosition.svg") if ResourceLoader.exists("res://addons/open-world-database/OWDBPosition.svg") else null
	var owdb_sync_icon: Texture2D = load("res://addons/open-world-database/OWDBSync.svg") if ResourceLoader.exists("res://addons/open-world-database/OWDBSync.svg") else null

	add_custom_type("OpenWorldDatabase", "Node", preload("src/open_world_database.gd"), owdb_icon)
	add_custom_type("OWDBPosition", "Node", preload("src/OWDBPosition.gd"), owdb_position_icon)
	add_custom_type("OWDBSync", "Node", preload("src/network/OWDBSync.gd"), owdb_sync_icon)

func _exit_tree():
	remove_custom_type("OpenWorldDatabase")
	remove_custom_type("OWDBPosition")
	remove_custom_type("OWDBSync")
