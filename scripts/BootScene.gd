extends Control

@onready var status_label: Label = $CenterContainer/VBoxContainer/StatusLabel

var _frames_waited: int = 0

func _ready() -> void:
	status_label.text = "New Conquer Offline - Loading..."
	set_process(true)

func _process(_delta: float) -> void:
	_frames_waited += 1
	if _frames_waited < 2:
		return
	set_process(false)
	var error: Error = get_tree().change_scene_to_file("res://scenes/TwinCity.tscn")
	if error != OK:
		status_label.text = "Loading failed: " + error_string(error)
