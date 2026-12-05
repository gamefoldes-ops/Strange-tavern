extends CanvasLayer
## The screen-bottom dialogue window for a scripted NPC talk (the guard's visit).
## One speaker line at a time in the same dark gold-rimmed window every other
## text uses; it folds away by itself once the line's time is up.

const DialogStyle := preload("res://scripts/ui/dialog_style.gd")
const EDGE := 64.0

var _panel: PanelContainer
var _name: Label
var _text: Label
var _tw: Tween


func _ready() -> void:
	layer = 8
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", DialogStyle.box())
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_panel.offset_bottom = -EDGE
	root.add_child(_panel)

	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override("separation", 3)
	_panel.add_child(col)

	_name = Label.new()
	_name.add_theme_font_size_override("font_size", DialogStyle.FONT)
	_name.add_theme_color_override("font_color", DialogStyle.RIM)
	col.add_child(_name)

	_text = Label.new()
	_text.add_theme_font_size_override("font_size", DialogStyle.FONT + 2)
	_text.custom_minimum_size = Vector2(560.0, 0.0)
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_text)

	_panel.visible = false


## Show one line; it stays for `seconds`, then the window folds away.
func show_line(speaker: String, text: String, seconds: float) -> void:
	_name.text = speaker
	_text.text = text
	_panel.visible = true
	_panel.reset_size()
	if _tw != null and _tw.is_valid():
		_tw.kill()
	_tw = create_tween()
	_tw.tween_interval(maxf(1.0, seconds))
	_tw.tween_callback(func(): _panel.visible = false)


func hide_now() -> void:
	if _tw != null and _tw.is_valid():
		_tw.kill()
	if _panel != null:
		_panel.visible = false
