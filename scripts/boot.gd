extends Node
## F6 ("run current scene") must boot the game, not a lone prop on a grey
## void. The menu and the test suites are legitimate current scenes; the
## level itself is too, but entered that way nobody called GameState.new_run(),
## so it starts one. Anything else is a dev thumbnail (player.tscn while
## tuning the viewmodel, a station, a prop), so it is swapped for the real
## level — fresh run, guests on, no menu — as if Играть had been pressed.

const MENU := "res://scenes/start_menu.tscn"
const LEVEL := "res://scenes/main.tscn"
const INTRO := "res://scenes/cutscenes/intro.tscn"
## The game's name on the window/taskbar. It is NOT application/config/name:
## renaming the project would rename user:// and orphan every tuned cfg on
## the players' machines.
const TITLE := "Gnome's Pub"


func _ready() -> void:
	get_window().title = TITLE
	_boot_into_level.call_deferred()


func _boot_into_level() -> void:
	var cs := get_tree().current_scene
	if cs == null:
		return
	var path := cs.scene_file_path
	if path == "" or path == MENU or path.begins_with("res://tests/"):
		return
	if path == LEVEL or path == INTRO:
		# the opening cutscene is the run's first scene (Играть starts there)
		_start_run()
		return
	print("Boot: F6 on %s -> loading %s" % [path, LEVEL])
	_start_run()
	get_tree().change_scene_to_file(LEVEL)


func _start_run() -> void:
	GameState.new_run()
	GameState.customers_enabled = true
