extends SceneTree

var failures: Array[String] = []
var checked: int = 0
const EXCLUDED_GENERATED_DIRS := [".git", ".godot", ".cache", ".venv"]

func _initialize() -> void:
	call_deferred("_validate_all_scripts")

func _validate_all_scripts() -> void:
	var scan_ok := _scan_directory("res://")
	if scan_ok and failures.is_empty():
		print("GODOT_GDSCRIPT_SYNTAX_GATE_PASS=true checked=", checked, " scope=res://")
		_finish_with_cleanup(0)
		return
	for failure in failures:
		push_error("GODOT_GDSCRIPT_SYNTAX_GATE_FAIL: " + failure)
	_finish_with_cleanup(1)

func _scan_directory(directory_path: String) -> bool:
	var directory := DirAccess.open(directory_path)
	if directory == null:
		failures.append("Cannot open project directory: " + directory_path)
		return false
	directory.list_dir_begin()
	var entry := directory.get_next()
	while not entry.is_empty():
		if entry == "." or entry == "..":
			entry = directory.get_next()
			continue
		var path := directory_path.path_join(entry)
		if directory.current_is_dir():
			if entry in EXCLUDED_GENERATED_DIRS:
				entry = directory.get_next()
				continue
			if not _scan_directory(path):
				directory.list_dir_end()
				return false
		elif entry.get_extension().to_lower() == "gd":
			checked += 1
			var loaded: Variant = load(path)
			if not (loaded is GDScript):
				failures.append("load(path) did not return GDScript: " + path)
				directory.list_dir_end()
				return false
			var script := loaded as GDScript
			if not script.can_instantiate():
				failures.append("GDScript cannot instantiate: " + path)
				directory.list_dir_end()
				return false
			print("GODOT_GDSCRIPT_SYNTAX_OK: ", path)
		entry = directory.get_next()
	directory.list_dir_end()
	return true

func _finish_with_cleanup(exit_code: int) -> void:
	_free_root_children()
	quit(exit_code)

func _free_root_children() -> void:
	var children: Array[Node] = root.get_children()
	children.reverse()
	for child in children:
		if not is_instance_valid(child):
			continue
		if child.get_parent() == root:
			root.remove_child(child)
		var child_object: Object = child
		if child_object is Object and not (child_object is RefCounted):
			child_object.free()
