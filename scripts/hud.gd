extends CanvasLayer
## Minimal dev HUD: money, stock, and a transient message line.
## Real suspicious meter reads off the world (GDD §5.2), so here it is only a
## small debug number for testing.

## The aim point: a soft grey dot, small enough not to sit on a prop you target.
const DOT_SIZE := 8.0
const DOT_COLOR := Color(0.62, 0.62, 0.62, 0.45)
const DialogStyle := preload("res://scripts/ui/dialog_style.gd")

var _top: Label
var _clock: Label
var _quest: Label
var _quest_panel: PanelContainer
var _msg: Label
var _msg_panel: PanelContainer
## The key column above the inventory: bare yellow words, one per usable key.
var _hint_col: VBoxContainer
var _hint_labels: Array[Label] = []
var _dot: Control
## Aim prompt: what the crosshair points at and what it holds/offers.
var _prompt: Label
var _prompt_panel: PanelContainer
## Always-on process plate (kettle boil, fermentation %, potion brew).
var _proc: Label
var _proc_panel: PanelContainer
var _poll_t := 0.0
## Inventory plate: 3 slots + 2 gaps wide/tall, plus the screen edge margin.
## Kept in step with inventory_grid.gd so the key strip hangs right above it.
const INV_SLOT := 68.0
const INV_GAP := 6.0
const INV_EDGE := 10.0


func _ready() -> void:
	layer = 6
	process_mode = Node.PROCESS_MODE_ALWAYS
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# top-left: money only
	var left := VBoxContainer.new()
	left.position = Vector2(16, 12)
	left.add_theme_constant_override("separation", 6)
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(left)

	_top = Label.new()
	_top.add_theme_font_size_override("font_size", 18)
	var top_panel := DialogStyle.wrap(_top)
	top_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	left.add_child(top_panel)

	# workweek clock and the day's pint quest, right under the purse
	_clock = Label.new()
	_clock.add_theme_font_size_override("font_size", 15)
	_clock.modulate = Color(0.82, 0.88, 1.0, 0.9)
	var clock_panel := DialogStyle.wrap(_clock)
	clock_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	left.add_child(clock_panel)

	_quest = Label.new()
	_quest.add_theme_font_size_override("font_size", 15)
	var quest_panel := DialogStyle.wrap(_quest)
	_quest_panel = quest_panel
	quest_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	left.add_child(quest_panel)

	# key column: right above the inventory, bare yellow words stacked one per
	# line, growing leftwards/upwards from the corner. No WASD: only what a tool
	# or the hands offer.
	_hint_col = VBoxContainer.new()
	_hint_col.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_hint_col.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_hint_col.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hint_col.alignment = BoxContainer.ALIGNMENT_END
	_hint_col.add_theme_constant_override("separation", 2)
	_hint_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var above := INV_SLOT * 3.0 + INV_GAP * 2.0 + INV_EDGE + 8.0
	_hint_col.offset_left = -INV_EDGE
	_hint_col.offset_right = -INV_EDGE
	_hint_col.offset_top = -above
	_hint_col.offset_bottom = -above
	root.add_child(_hint_col)

	_msg = Label.new()
	_msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_msg.add_theme_font_size_override("font_size", 15)
	_msg.modulate = Color(1, 0.9, 0.6)
	_msg_panel = DialogStyle.wrap(_msg)
	_msg_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_msg_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_msg_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_msg_panel.offset_bottom = -96
	_msg_panel.modulate.a = 0.0
	root.add_child(_msg_panel)

	_build_dot(root)
	_build_prompt(root)
	_build_process(root)

	GameState.money_changed.connect(func(_a): _refresh())
	GameState.item_added.connect(func(_i, _c): _refresh())
	GameState.item_removed.connect(func(_i, _c): _refresh())
	GameState.suspicion_changed.connect(func(_v): _refresh())
	GameState.message.connect(_show_msg)
	GameState.carry_changed.connect(func(_k, _s): _refresh())
	var grid: Control = preload("res://scripts/ui/inventory_grid.gd").new()
	root.add_child(grid)
	_refresh()
	_refresh_hint()


func _build_dot(root: Control) -> void:
	_dot = Panel.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = DOT_COLOR
	sb.set_corner_radius_all(int(DOT_SIZE / 2.0))
	_dot.add_theme_stylebox_override("panel", sb)
	_dot.set_anchors_preset(Control.PRESET_CENTER)
	_dot.offset_left = -DOT_SIZE / 2.0
	_dot.offset_top = -DOT_SIZE / 2.0
	_dot.offset_right = DOT_SIZE / 2.0
	_dot.offset_bottom = DOT_SIZE / 2.0
	_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_dot)


## One line under the crosshair, straight from the aimed prop's get_prompt():
## for kegs and casks that is exactly what is inside them (style, mugs left,
## fermentation percent, quality).
func _build_prompt(root: Control) -> void:
	_prompt = Label.new()
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt.add_theme_font_size_override("font_size", 14)
	_prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt_panel = DialogStyle.wrap(_prompt)
	_prompt_panel.set_anchors_preset(Control.PRESET_CENTER)
	_prompt_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_prompt_panel.grow_vertical = Control.GROW_DIRECTION_END
	_prompt_panel.offset_top = DOT_SIZE + 8.0
	_prompt_panel.offset_bottom = DOT_SIZE + 8.0
	_prompt_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt_panel.visible = false
	root.add_child(_prompt_panel)


## Small plate at the top of the screen: which process runs right now and how
## far along it is. Fed by the kettle/barrel brew_status() and the hourglass.
func _build_process(root: Control) -> void:
	_proc = Label.new()
	_proc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_proc.add_theme_font_size_override("font_size", 13)
	_proc.modulate = Color(1.0, 0.93, 0.72)
	_proc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_proc_panel = DialogStyle.wrap(_proc)
	_proc_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_proc_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_proc_panel.grow_vertical = Control.GROW_DIRECTION_END
	_proc_panel.offset_top = 10.0
	_proc_panel.offset_bottom = 10.0
	_proc_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_proc_panel.visible = false
	root.add_child(_proc_panel)


func _process(_delta: float) -> void:
	# Any full screen (F1 cheats, Esc pause) owns the mouse and the aim point.
	if _dot.visible == GameState.ui_open:
		_dot.visible = not GameState.ui_open
	_refresh_prompt()
	_poll_t -= _delta
	if _poll_t <= 0.0:
		_poll_t = 0.25
		_refresh_hint()
		_refresh_clock()
		_refresh_process()


## The aim prompt follows the crosshair every frame, so looking at a keg shows
## its style and mugs without a delay.
func _refresh_prompt() -> void:
	if _prompt_panel == null:
		return
	var text := ""
	if not GameState.ui_open:
		var player := get_tree().get_first_node_in_group("player")
		if player != null and player.has_method("focus_node"):
			var focus: Node = player.focus_node()
			if focus != null and is_instance_valid(focus) and focus.has_method("get_prompt"):
				text = str(focus.call("get_prompt"))
	_prompt.text = text
	_prompt_panel.visible = not text.is_empty()


## The process plate: kettle stage/timer, every cask that is fermenting (with
## its percentage) and the potion brew while the hourglass runs. Hidden when
## nothing is going on.
func _refresh_process() -> void:
	if _proc_panel == null:
		return
	var lines: Array[String] = []
	if not GameState.ui_open:
		var kettle := get_tree().get_first_node_in_group("beer_kettle")
		if kettle != null and kettle.has_method("brew_status"):
			var ks := str(kettle.call("brew_status"))
			if not ks.is_empty():
				lines.append(ks)
		var casks := 0
		for b in get_tree().get_nodes_in_group("ferment_barrels"):
			if casks >= 3:
				break
			if b.has_method("brew_status"):
				var bs := str(b.call("brew_status"))
				if not bs.is_empty():
					lines.append(bs)
					casks += 1
		var potion := _alchemy_status()
		if not potion.is_empty():
			lines.append(potion)
	_proc_panel.visible = not lines.is_empty()
	if not lines.is_empty():
		_proc.text = "\n".join(lines)


func _alchemy_status() -> String:
	var bench := get_tree().get_first_node_in_group("alchemy_table")
	if bench == null:
		return ""
	var hg: Variant = bench.get("_hg")
	if hg is Node and bool((hg as Node).get("running")):
		var left: Variant = (hg as Node).get("_left")
		if left != null:
			return "Зелье: варится · ещё %d с" % ceili(float(left))
		return "Зелье: варится"
	return ""


func _refresh() -> void:
	# Beer is not an inventory number any more: it sits in kegs on the rack
	# behind the counter and in the mug you are carrying.
	var rack: Node = get_tree().get_first_node_in_group("keg_rack")
	var kegs := 0
	var servings := 0
	if rack != null:
		kegs = rack.placed_kegs().size()
		servings = int(rack.servings())
	var line := "Пинты: %d    Кегов: %d (%d круж.)" % [GameState.money, kegs, servings]
	# suspicion is never shown in play: it reads through the guests (marks over
	# their heads, rumor chatter); the number lives in the F1 cheat panel only
	_top.text = line
	_refresh_hint()
	_refresh_clock()


## Workweek line + the day's quest, polled with the key strip. The clock itself
## lives in the DayClock autoload; nothing here owns time.
func _refresh_clock() -> void:
	var dc: Node = get_node_or_null("/root/DayClock")
	if dc == null or _clock == null:
		return
	_clock.text = "%s · %02d:%02d" % [dc.day_name(), int(dc.minute) / 60, int(dc.minute) % 60]
	var target: int = int(dc.quest_target())
	_quest_panel.visible = target > 0
	if target <= 0:
		return
	if bool(dc.quest_done):
		_quest.text = "Задание выполнено: %d пинт" % target
		_quest.modulate = Color(1.0, 0.86, 0.4)
	else:
		_quest.text = "Задание: %d/%d пинт" % [mini(int(dc.earned), target), target]
		_quest.modulate = Color(0.9, 0.92, 0.88)


## The key column above the inventory: each usable key is its own bare yellow
## word, one per line. Nothing is listed before it can be used.
func _refresh_hint() -> void:
	if _hint_col == null:
		return
	_hint_col.visible = not GameState.ui_open
	if GameState.ui_open:
		return
	var keys: Array[String] = []
	var focus: Node = null
	var player := get_tree().get_first_node_in_group("player")
	if player != null and player.has_method("focus_node"):
		focus = player.focus_node()
	if focus != null:
		keys.append("E — действие")
		if focus.is_in_group("beer_kettle") and focus.has_method("has_lid") \
				and focus.has_lid():
			keys.append("L — крышка")
		if _bench_of(focus) != null:
			keys.append("R — котёл")
			keys.append("F — костёр")
			keys.append("H — часы")
			keys.append("T — слить")
	if GameState.carry != "":
		keys.append("G — положить")
	_hint_col.visible = not keys.is_empty()
	for i in _hint_labels.size():
		_hint_labels[i].visible = i < keys.size()
		if i < keys.size():
			_hint_labels[i].text = keys[i]
	for i in range(_hint_labels.size(), keys.size()):
		_hint_labels.append(_make_key_label(keys[i]))


func _make_key_label(text: String) -> Label:
	var lab := Label.new()
	lab.text = text
	lab.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	lab.add_theme_font_size_override("font_size", DialogStyle.FONT)
	lab.add_theme_color_override("font_color", Color(1.0, 0.84, 0.36))
	lab.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	lab.add_theme_constant_override("outline_size", 3)
	lab.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint_col.add_child(lab)
	return lab


func _bench_of(n: Node) -> Node:
	var p := n
	while p != null:
		if p.is_in_group("alchemy_table"):
			return p
		p = p.get_parent()
	return null


func _show_msg(text: String) -> void:
	_msg.text = text
	_msg_panel.modulate.a = 1.0
	var tw := create_tween()
	tw.tween_interval(2.5)
	tw.tween_property(_msg_panel, "modulate:a", 0.0, 0.8)
