extends Control

const TWIN_CITY_SCENE_PATH := "res://scenes/TwinCity.tscn"
const ERROR_LOG_DIRECTORY := "user://logs"
const ERROR_LOG_DISPLAY_SECONDS := 4.0

@onready var status_label: Label = $CenterContainer/VBoxContainer/StatusLabel

var _error_log_remaining: float = 0.0
var _load_requested: bool = false

func _ready() -> void:
	status_label.text = "New Conquer Offline - Loading..."
	var previous_errors := _read_latest_error_log()
	if not previous_errors.is_empty():
		status_label.text = "Previous startup errors:\n" + previous_errors
		_error_log_remaining = ERROR_LOG_DISPLAY_SECONDS
	set_process(true)
	if _error_log_remaining <= 0.0:
		_start_twin_city_load()

func _process(delta: float) -> void:
	if _error_log_remaining > 0.0:
		_error_log_remaining = maxf(0.0, _error_log_remaining - delta)
		if _error_log_remaining <= 0.0:
			_start_twin_city_load()
		return

	if not _load_requested:
		return

	var progress: Array = []
	var load_status := ResourceLoader.load_threaded_get_status(TWIN_CITY_SCENE_PATH, progress)
	if not progress.is_empty():
		var percentage := clampi(roundi(float(progress[0]) * 100.0), 0, 100)
		status_label.text = "Loading TwinCity: %d%%" % percentage

	match load_status:
		ResourceLoader.THREAD_LOAD_LOADED:
			var packed_scene := ResourceLoader.load_threaded_get(TWIN_CITY_SCENE_PATH) as PackedScene
			if packed_scene == null:
				status_label.text = "Loading failed: TwinCity resource is not a PackedScene."
				set_process(false)
				return
			var change_error := get_tree().change_scene_to_packed(packed_scene)
			if change_error != OK:
				status_label.text = "Scene change failed: " + error_string(change_error)
				set_process(false)
		ResourceLoader.THREAD_LOAD_FAILED:
			status_label.text = "Loading TwinCity failed. Check user://logs/godot.log"
			set_process(false)
		ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			status_label.text = "Loading TwinCity failed: invalid resource."
			set_process(false)

func _start_twin_city_load() -> void:
	if _load_requested:
		return
	var request_error := ResourceLoader.load_threaded_request(TWIN_CITY_SCENE_PATH)
	if request_error != OK:
		status_label.text = "Could not start TwinCity loading: " + error_string(request_error)
		set_process(false)
		return
	_load_requested = true
	status_label.text = "Loading TwinCity: 0%"

func _read_latest_error_log() -> String:
	var directory := DirAccess.open(ERROR_LOG_DIRECTORY)
	if directory == null:
		return ""

	var latest_path := ""
	var latest_modified: int = -1
	for file_name in directory.get_files():
		if file_name.get_extension().to_lower() != "log":
			continue
		var candidate_path := ERROR_LOG_DIRECTORY.path_join(file_name)
		var modified := FileAccess.get_modified_time(candidate_path)
		if modified > latest_modified:
			latest_modified = modified
			latest_path = candidate_path

	if latest_path.is_empty():
		return ""
	var log_text := FileAccess.get_file_as_string(latest_path)
	if not log_text.contains("ERROR:") and not log_text.contains("SCRIPT ERROR:"):
		return ""

	var lines := log_text.split("\n")
	var first_line := maxi(0, lines.size() - 12)
	var recent_lines := PackedStringArray()
	for index in range(first_line, lines.size()):
		var line := String(lines[index]).strip_edges()
		if not line.is_empty():
			recent_lines.append(line)
	return "\n".join(recent_lines)
