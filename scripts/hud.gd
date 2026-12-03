extends CanvasLayer
## Minimal dev HUD: money, stock, and a transient message line.
## Real suspicious meter reads off the world (GDD §5.2), so here it is only a
## small debug number for testing.

var _top: Label
var _msg: Label
var _hint: Label


func _ready() -> void:
	layer = 6
	process_mode = Node.PROCESS_MODE_ALWAYS
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_top = Label.new()
	_top.position = Vector2(16, 12)
	_top.add_theme_font_size_override("font_size", 18)
	root.add_child(_top)

	_hint = Label.new()
	_hint.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_hint.offset_left = -220
	_hint.offset_top = 12
	_hint.offset_right = -12
	_hint.offset_bottom = 36
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_hint.add_theme_font_size_override("font_size", 14)
	_hint.modulate = Color(1, 1, 1, 0.5)
	root.add_child(_hint)

	_msg = Label.new()
	_msg.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_msg.position = Vector2(-260, -110)
	_msg.custom_minimum_size = Vector2(520, 0)
	_msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_msg.add_theme_font_size_override("font_size", 20)
	_msg.modulate = Color(1, 0.9, 0.6)
	root.add_child(_msg)

	GameState.money_changed.connect(func(_a): _refresh())
	GameState.item_added.connect(func(_i, _c): _refresh())
	GameState.item_removed.connect(func(_i, _c): _refresh())
	GameState.suspicion_changed.connect(func(_v): _refresh())
	GameState.message.connect(_show_msg)
	_refresh()


func _refresh() -> void:
	var beer: int = int(GameState.inventory.get("beer", 0))
	var line := "Монеты: %d    Бочки пива: %d" % [GameState.money, beer]
	if GameState.suspicion_enabled:
		line += "    Подозрение: %d" % int(GameState.suspicion)
	_top.text = line
	_hint.text = "ЧИТ-ПАНЕЛЬ: F1"


func _show_msg(text: String) -> void:
	_msg.text = text
	_msg.modulate.a = 1.0
	var tw := create_tween()
	tw.tween_interval(2.5)
	tw.tween_property(_msg, "modulate:a", 0.0, 0.8)
