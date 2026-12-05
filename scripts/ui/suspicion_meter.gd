extends CanvasLayer
## The suspicion scale on screen: tier name, percent and a filled bar in the
## bottom-left corner, inside the same dark window every other text uses.
## Fed by GameState.suspicion_changed — both set_suspicion and add_suspicion
## emit it, so the bar drops as well as rises.
## Tier thresholds and names come from data/suspicion.json; the colour only
## mirrors that table, it never redefines it.

const DialogStyle := preload("res://scripts/ui/dialog_style.gd")
const Suspicion := preload("res://scripts/tavern/suspicion.gd")
const EDGE := 16.0
const TIER_COLORS := [
	Color(0.44, 0.66, 0.42),
	Color(0.78, 0.72, 0.32),
	Color(0.86, 0.56, 0.26),
	Color(0.82, 0.34, 0.28),
	Color(0.74, 0.30, 0.50),
	Color(0.90, 0.16, 0.16),
]

var _label: Label
var _bar: ProgressBar
var _fill: StyleBoxFlat


func _ready() -> void:
	layer = 6
	process_mode = Node.PROCESS_MODE_ALWAYS
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", DialogStyle.box())
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	panel.grow_horizontal = Control.GROW_DIRECTION_END
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	panel.offset_left = EDGE
	panel.offset_bottom = -EDGE
	root.add_child(panel)

	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override("separation", 3)
	panel.add_child(col)

	_label = Label.new()
	_label.add_theme_font_size_override("font_size", DialogStyle.FONT)
	col.add_child(_label)

	_bar = ProgressBar.new()
	_bar.min_value = 0.0
	_bar.max_value = 100.0
	_bar.show_percentage = false
	_bar.custom_minimum_size = Vector2(180.0, 9.0)
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var track := StyleBoxFlat.new()
	track.bg_color = Color(0.02, 0.02, 0.03, 0.9)
	track.border_color = DialogStyle.RIM
	track.set_border_width_all(1)
	track.set_corner_radius_all(3)
	_fill = StyleBoxFlat.new()
	_fill.set_corner_radius_all(3)
	_bar.add_theme_stylebox_override("background", track)
	_bar.add_theme_stylebox_override("fill", _fill)
	col.add_child(_bar)

	panel.reset_size()
	GameState.suspicion_changed.connect(_show_value)
	_show_value(GameState.suspicion)


func _show_value(value: float) -> void:
	var v := clampf(value, 0.0, 100.0)
	_bar.value = v
	_fill.bg_color = TIER_COLORS[_tier_index(v)]
	_label.text = "Подозрение: %s  %d%%" % [Suspicion.tier_name(v), int(round(v))]


## Palette index = the tier the value sits in, so the colour changes at the
## same numbers the name does.
func _tier_index(value: float) -> int:
	var idx := 0
	var tiers: Array = GameData.suspicion.get("tiers", [])
	for i in tiers.size():
		if value >= float(tiers[i].get("from", 0)):
			idx = i
	return mini(idx, TIER_COLORS.size() - 1)
