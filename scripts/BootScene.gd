extends Control

const TWIN_CITY_SCENE_PATH := "res://scenes/TwinCity.tscn"
const BOOT_TRACE_PATH := "user://last_boot_trace.txt"
const ERROR_LOG_PATH := "user://logs/godot.log"
const MAX_LOG_LINES := 12

@onready var progress_overlay: Control = $ProgressOverlay
@onready var status_label: Label = $ProgressOverlay/CenterContainer/VBoxContainer/StatusLabel
@onready var progress_bar: ProgressBar = $ProgressOverlay/CenterContainer/VBoxContainer/ProgressFrame/ProgressBar
@onready var retry_button: Button = $ProgressOverlay/CenterContainer/VBoxContainer/RetryWrap/RetryButton

var _trace_initialized: bool = false
var _frames_before_load: int = 0
var _load_pending: bool = false

func _ready() -> void:
	var diagnostics := _read_previous_diagnostics()
	if not diagnostics.is_empty():
		status_label.text = diagnostics
		progress_bar.visible = false
		retry_button.get_parent().visible = true
		retry_button.visible = true
		retry_button.disabled = false
		set_process(false)
		return
	retry_button.visible = false
	progress_bar.value = 0.0
	_begin_twin_city_load()

func _process(_delta: float) -> void:
	if not _load_pending:
		return
	if _frames_before_load > 0:
		_frames_before_load -= 1
		if _frames_before_load > 0:
			return
	_load_pending = false
	_load_twin_city_main_thread()

func _begin_twin_city_load() -> void:
	_trace_initialized = false
	_load_pending = true
	_frames_before_load = 2
	retry_button.get_parent().visible = false
	retry_button.visible = false
	retry_button.disabled = true
	progress_bar.visible = true
	progress_bar.value = 2.0
	status_label.text = "Preparing Twin City..."
	set_process(true)

func _load_twin_city_main_thread() -> void:
	_write_trace("LOADING_TWIN_CITY_PACKED")
	progress_bar.value = 5.0
	status_label.text = "Loading Twin City resources..."
	var packed_scene := load(TWIN_CITY_SCENE_PATH) as PackedScene
	if packed_scene == null:
		status_label.text = "Loading failed: TwinCity.tscn is not a valid PackedScene.\nTrace: LOADING_TWIN_CITY_PACKED"
		retry_button.get_parent().visible = true
		retry_button.visible = true
		retry_button.disabled = false
		set_process(false)
		return
	_write_trace("CHANGING_TO_TWIN_CITY")
	progress_bar.value = 8.0
	status_label.text = "Building the world..."
	remove_child(progress_overlay)
	progress_overlay.name = "BootProgressLayer"
	get_tree().root.add_child(progress_overlay)
	var change_error := get_tree().change_scene_to_packed(packed_scene)
	if change_error != OK:
		status_label.text = "Scene change failed: " + error_string(change_error)
		retry_button.get_parent().visible = true
		retry_button.visible = true
		retry_button.disabled = false
		progress_bar.visible = false
		set_process(false)

func _on_retry_button_pressed() -> void:
	_begin_twin_city_load()

func _write_trace(step: String) -> void:
	var mode := FileAccess.WRITE if not _trace_initialized else FileAccess.READ_WRITE
	var file := FileAccess.open(BOOT_TRACE_PATH, mode)
	if file == null:
		push_error("BOOT_TRACE_OPEN_FAILED: " + BOOT_TRACE_PATH)
		return
	if _trace_initialized:
		file.seek_end()
	file.store_line(step)
	file.flush()
	file.close()
	_trace_initialized = true

func _read_previous_diagnostics() -> String:
	var trace_text := ""
	if FileAccess.file_exists(BOOT_TRACE_PATH):
		trace_text = FileAccess.get_file_as_string(BOOT_TRACE_PATH)
	var last_step := _last_nonempty_line(trace_text)
	var log_text := ""
	if FileAccess.file_exists(ERROR_LOG_PATH):
		log_text = FileAccess.get_file_as_string(ERROR_LOG_PATH)
	var previous_boot_incomplete := not last_step.is_empty() and last_step != "TWIN_CITY_READY"
	var has_errors := (log_text.contains("ERROR:") or log_text.contains("SCRIPT ERROR:")) and (last_step.is_empty() or previous_boot_incomplete)
	if not previous_boot_incomplete and not has_errors:
		return ""
	var lines := PackedStringArray()
	lines.append("Previous startup did not finish cleanly.")
	lines.append("Last boot trace: " + (last_step if not last_step.is_empty() else "No trace recorded"))
	if has_errors:
		lines.append("")
		lines.append("Recent godot.log lines:")
		var log_lines := log_text.split("\n")
		var first_line := maxi(0, log_lines.size() - MAX_LOG_LINES)
		for index in range(first_line, log_lines.size()):
			var line := String(log_lines[index]).strip_edges()
			if not line.is_empty():
				lines.append(line)
	lines.append("")
	lines.append("Press Retry Load to try again.")
	return "\n".join(lines)

func _last_nonempty_line(value: String) -> String:
	var lines := value.split("\n")
	for index in range(lines.size() - 1, -1, -1):
		var line := String(lines[index]).strip_edges()
		if not line.is_empty():
			return line
	return ""
