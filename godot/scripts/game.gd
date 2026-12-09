extends Node
## Game flow (autoload): which scenario to play, scene switching.

var scenario_id := "final"
var autotest := "--autotest" in OS.get_cmdline_user_args()

func play(id: String) -> void:
	scenario_id = id
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scenes/drive.tscn")

func menu() -> void:
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")

func arg(name: String, def := "") -> String:
	var a := OS.get_cmdline_user_args()
	var i := a.find(name)
	return a[i + 1] if i >= 0 and i + 1 < a.size() else def
