extends CanvasLayer
## Расписание недели: N открывает окно поверх сцены (игра замирает, мышь
## освобождается), N или Esc закрывают. Семь дней и их события лежат в
## data/week.json — строчка дня без событий остаётся пустой рамкой, чтобы
## текст вписывался без правок кода. N/Esc сами едят клавиши, пока окно
## открыто, поэтому F1 и пауза его не перебивают.

const DialogStyle := preload("res://scripts/ui/dialog_style.gd")
const NAME_W := 130.0
const EV_W := 360.0
const FADE := 0.15

var _open := false
var _root: Control
var _panel: VBoxContainer


func _ready() -> void:
	layer = 19
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	_root.visible = false


func _build() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	var veil := ColorRect.new()
	veil.color = Color(0, 0, 0, 0.55)
	veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(veil)

	_panel = VBoxContainer.new()
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_panel.add_theme_constant_override("separation", 5)
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_panel)

	var title := Label.new()
	title.text = "Расписание недели"
	title.add_theme_font_size_override("font_size", 20)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var title_win := DialogStyle.wrap(title)
	title_win.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_panel.add_child(title_win)

	var days: Array = []
	var week: Variant = GameData.week
	if week is Dictionary:
		days = week.get("days", [])
	for d in days:
		_panel.add_child(_day_row(d))

	var foot := Label.new()
	foot.text = "N · Esc — закрыть"
	foot.add_theme_font_size_override("font_size", DialogStyle.FONT)
	foot.modulate = Color(1, 1, 1, 0.6)
	foot.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var foot_win := DialogStyle.wrap(foot)
	foot_win.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_panel.add_child(foot_win)


func _day_row(d: Variant) -> Control:
	var rec: Dictionary = d if d is Dictionary else {}
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var name_l := Label.new()
	name_l.text = str(rec.get("name", ""))
	name_l.add_theme_font_size_override("font_size", DialogStyle.FONT)
	name_l.custom_minimum_size = Vector2(NAME_W, 0)
	var name_win := DialogStyle.wrap(name_l)
	row.add_child(name_win)

	var ev_l := Label.new()
	ev_l.add_theme_font_size_override("font_size", DialogStyle.FONT)
	ev_l.custom_minimum_size = Vector2(EV_W, 0)
	ev_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var lines := PackedStringArray()
	for e in rec.get("events", []):
		lines.append(str(e))
	ev_l.text = "\n".join(lines)
	var ev_win := DialogStyle.wrap(ev_l)
	ev_win.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(ev_win)
	return row


func is_open() -> bool:
	return _open


func open() -> void:
	if _open:
		return
	_open = true
	GameState.ui_open = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_root.visible = true
	_root.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(_root, "modulate:a", 1.0, FADE)


func close() -> void:
	if not _open:
		return
	_open = false
	GameState.ui_open = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	var tw := create_tween()
	tw.tween_property(_root, "modulate:a", 0.0, FADE)
	tw.tween_callback(func() -> void:
		if not _open:
			_root.visible = false)


func _unhandled_input(event: InputEvent) -> void:
	if _open or GameState.ui_open:
		return
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var key: int = event.physical_keycode if event.physical_keycode != 0 else event.keycode
	if key == KEY_N:
		get_viewport().set_input_as_handled()
		open()


## Пока окно открыто, клавиши принадлежат ему: пауза, читы и руки под ним
## молчат. N и Esc закрывают.
func _input(event: InputEvent) -> void:
	if not _open:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var key: int = event.physical_keycode if event.physical_keycode != 0 else event.keycode
		if key == KEY_N or key == KEY_ESCAPE:
			close()
	if event is InputEventKey:
		get_viewport().set_input_as_handled()
