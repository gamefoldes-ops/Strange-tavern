extends CanvasLayer
## Esc in the level: the game freezes under a dark veil with the two wooden
## buttons drawn for it — Продолжить (back to work) and Выйти (to the start menu,
## which opens over the still-paused run, so its own Продолжить comes back here).
## Also fades the level up from black when it loads.
## Only opens when no other window owns the screen (cheats, bag, auction).

const MenuArt := preload("res://scripts/ui/menu_art.gd")
const DialogStyle := preload("res://scripts/ui/dialog_style.gd")
const START_MENU := "res://scenes/start_menu.tscn"
const VEIL := 0.55
const OPEN_SECS := 0.18
const LEVEL_FADE := 0.6

var _root: Control
var _veil: ColorRect
var _panel: VBoxContainer
var _open := false
var _menu: Node = null       # the start menu while it sits over this run


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("pause_menu")
	_build()
	_root.visible = false
	# the level comes up out of black instead of popping in
	var holder := Control.new()
	holder.set_anchors_preset(Control.PRESET_FULL_RECT)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(holder)
	var fade := MenuArt.fader(holder, 1.0)
	var tw := create_tween()
	tw.tween_property(fade, "color:a", 0.0, LEVEL_FADE)
	tw.tween_callback(holder.queue_free)


func _build() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)
	_veil = ColorRect.new()
	_veil.color = Color(0, 0, 0, VEIL)
	_veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	_veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_veil)

	_panel = VBoxContainer.new()
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_panel.add_theme_constant_override("separation", 12)
	_root.add_child(_panel)
	_panel.resized.connect(func() -> void: _panel.pivot_offset = _panel.size * 0.5)

	var title := Label.new()
	title.text = "Пауза"
	title.add_theme_font_size_override("font_size", 20)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var win := DialogStyle.wrap(title)
	win.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_panel.add_child(win)
	_panel.add_child(MenuArt.art_button(MenuArt.BTN_CONTINUE, "Continue", close))
	_panel.add_child(MenuArt.art_button(MenuArt.BTN_EXIT, "Exit", _to_menu))
	_panel.add_child(MenuArt.volume_block(self))


func is_open() -> bool:
	return _open


## While open, every key belongs to this window: Tab, F1, E… must not reach the
## frozen level underneath. Esc closes it.
func _input(event: InputEvent) -> void:
	if not _open or _menu != null:
		return
	if event is InputEventKey:
		if event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
			close()
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if _open or GameState.ui_open:
		return
	if event is InputEventKey and event.pressed and not event.echo \
			and event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		open()


func open() -> void:
	if _open:
		return
	_open = true
	GameState.ui_open = true
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_root.visible = true
	_root.modulate.a = 1.0
	_panel.visible = true
	_veil.color.a = 0.0
	_panel.modulate.a = 0.0
	_panel.scale = Vector2(0.92, 0.92)
	var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(_veil, "color:a", VEIL, OPEN_SECS)
	tw.tween_property(_panel, "modulate:a", 1.0, OPEN_SECS)
	tw.tween_property(_panel, "scale", Vector2.ONE, OPEN_SECS)


func close() -> void:
	if not _open:
		return
	_open = false
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_veil, "color:a", 0.0, OPEN_SECS * 0.8)
	tw.tween_property(_panel, "modulate:a", 0.0, OPEN_SECS * 0.8)
	tw.chain().tween_callback(func() -> void:
		if not _open:
			_root.visible = false)
	get_tree().paused = false
	GameState.ui_open = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## Выйти: the start menu slides over the frozen run. Its Продолжить calls
## resume_from_menu(); its Играть replaces the run with a fresh level.
func _to_menu() -> void:
	if _menu != null:
		return
	var ps: PackedScene = load(START_MENU)
	if ps == null:
		return
	_panel.visible = false
	_menu = ps.instantiate()
	_menu.set("overlay", true)
	get_tree().root.add_child(_menu)


func resume_from_menu() -> void:
	_menu = null
	_panel.visible = true
	close()
