extends CanvasLayer
## Three-phase brewing modal (GDD §5.1). Pauses the world while open.
##   Phase 1 LOADING  – pick 2-3 ingredients, order matters, 1 hint each
##   Phase 2 REACTION – BubbleGauge minigame -> strength
##   Phase 3 DISTILL  – SteamValve minigame -> purity (miss => slop)
## Result committed to GameState on close.

signal closed

const BubbleGauge := preload("res://scripts/ui/bubble_gauge.gd")
const SteamValve := preload("res://scripts/ui/steam_valve.gd")
const MAX_INGREDIENTS := 3

enum Phase { LOADING, REACTION, DISTILL, RESULT }
var phase := Phase.LOADING
var combo: Array = []
var pending_used := {}
var hold_score := 0.0
var result: BrewLogic.BrewResult

# widget refs
var title: Label
var slots_label: Label
var hint_label: Label
var ing_grid: GridContainer
var load_box: VBoxContainer
var action_btn: Button
var gauge: Control
var gauge_hint: Label
var distill_box: VBoxContainer
var valve: Control
var result_label: Label
var info: Label


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_build()
	_set_phase(Phase.LOADING)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_abort()


func _build() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(root)

	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.72)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(640, 470)
	center.add_child(panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	panel.add_child(v)

	title = _label("", 26)
	v.add_child(title)
	info = _label("", 15)
	info.modulate = Color(0.8, 0.75, 0.6)
	v.add_child(info)

	# --- Phase 1: loading ---
	load_box = VBoxContainer.new()
	load_box.add_theme_constant_override("separation", 8)
	v.add_child(load_box)
	slots_label = _label("Котёл пуст", 18)
	load_box.add_child(slots_label)
	ing_grid = GridContainer.new()
	ing_grid.columns = 4
	load_box.add_child(ing_grid)
	hint_label = _label("Выбери 2-3 ингредиента. Порядок важен.", 14)
	hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	load_box.add_child(hint_label)
	var load_btns := HBoxContainer.new()
	load_box.add_child(load_btns)
	var clear_btn := _button("Очистить")
	clear_btn.pressed.connect(_clear_combo)
	load_btns.add_child(clear_btn)
	action_btn = _button("На огонь ->")
	action_btn.pressed.connect(_start_reaction)
	load_btns.add_child(action_btn)

	# --- Phase 2: reaction ---
	var react_box := VBoxContainer.new()
	v.add_child(react_box)
	gauge_hint = _label("Держи пузырь в зелёной зоне (SPACE/LMB).", 15)
	gauge_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	react_box.add_child(gauge_hint)
	gauge = BubbleGauge.new()
	gauge.custom_minimum_size = Vector2(120, 260)
	gauge.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	react_box.add_child(gauge)
	gauge.finished.connect(_on_reaction_done)
	_react_box = react_box

	# --- Phase 3: distill ---
	distill_box = VBoxContainer.new()
	v.add_child(distill_box)
	var dh := _label("Сними с огня, когда пар совпадёт с эталоном снизу.", 15)
	dh.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	distill_box.add_child(dh)
	valve = SteamValve.new()
	valve.custom_minimum_size = Vector2(320, 200)
	valve.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	distill_box.add_child(valve)
	var stop_btn := _button("Снять с огня!")
	stop_btn.pressed.connect(func(): valve.stop())
	distill_box.add_child(stop_btn)
	valve.resolved.connect(_on_distill_done)

	# --- Result ---
	var res_box := VBoxContainer.new()
	v.add_child(res_box)
	result_label = _label("", 20)
	result_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	res_box.add_child(result_label)
	done_btn = _button("Готово")
	done_btn.pressed.connect(_commit_and_close)
	res_box.add_child(done_btn)
	_res_box = res_box

	_refresh_ingredients()


var _react_box: Control
var _res_box: Control
var done_btn: Button


func _set_phase(p: Phase) -> void:
	phase = p
	load_box.visible = p == Phase.LOADING
	_react_box.visible = p == Phase.REACTION
	distill_box.visible = p == Phase.DISTILL
	_res_box.visible = p == Phase.RESULT


# ---------- Phase 1 ----------

func _refresh_ingredients() -> void:
	for c in ing_grid.get_children():
		c.queue_free()
	for id in GameState.inventory:
		var ing: Dictionary = GameData.ingredient(id)
		if ing.is_empty():
			continue
		var avail: int = int(GameState.inventory[id]) - int(pending_used.get(id, 0))
		if avail <= 0:
			continue
		var b := _button("%s x%d" % [ing.get("name", id), avail])
		b.tooltip_text = "[%s] %s" % [ing.get("hint_type", ""), ing.get("hint_text", "")]
		b.pressed.connect(_add_ingredient.bind(id, ing))
		ing_grid.add_child(b)
	_update_slots()


func _add_ingredient(id: String, ing: Dictionary) -> void:
	if combo.size() >= MAX_INGREDIENTS:
		return
	combo.append(id)
	pending_used[id] = int(pending_used.get(id, 0)) + 1
	hint_label.text = "Подсказка (%s): %s" % [ing.get("hint_type", ""), ing.get("hint_text", "")]
	_refresh_ingredients()


func _clear_combo() -> void:
	combo.clear()
	pending_used.clear()
	hint_label.text = "Выбери 2-3 ингредиента. Порядок важен."
	_refresh_ingredients()


func _update_slots() -> void:
	if combo.is_empty():
		slots_label.text = "Котёл пуст"
		return
	var names := []
	for id in combo:
		names.append(GameData.ingredient(id).get("name", id))
	slots_label.text = "Котёл: " + " -> ".join(names)


# ---------- Phase 2 ----------

func _start_reaction() -> void:
	if combo.is_empty():
		return
	_set_phase(Phase.REACTION)
	gauge.start()


func _on_reaction_done(score: float) -> void:
	hold_score = score
	_set_phase(Phase.DISTILL)
	var recipe := GameData.recipe_for(combo)
	var arr: Array = recipe.get("target_steam_color", [0.5, 0.5, 0.5])
	valve.start(Color(arr[0], arr[1], arr[2]))


func _on_distill_done(timing: float) -> void:
	result = BrewLogic.brew(combo, hold_score, timing)
	_set_phase(Phase.RESULT)
	if result.matched:
		result_label.text = "%s (%s)\nКрепость %d%%, чистота %d%%\nЦена: %d\n%s" % [
			result.product_name, result.quality,
			int(result.strength * 100), int(result.purity * 100),
			result.price, result.effect_text]
	else:
		result_label.text = "%s\nПорядок не сработал. %s" % [result.product_name, result.effect_text]


# ---------- commit ----------

func _commit_and_close() -> void:
	if result != null:
		for id in pending_used:
			GameState.remove_item(id, int(pending_used[id]))
		GameState.add_item(result.product_id, 1)
		var stench := BrewLogic.combo_stench(combo)
		if result.type == "potion":
			GameState.add_suspicion(3.0 + stench * 10.0)
		elif result.type == "beer":
			GameState.add_suspicion(1.0)
	_finish()


func _abort() -> void:
	result = null
	_finish()


func _finish() -> void:
	get_tree().paused = false
	closed.emit()
	queue_free()


# ---------- helpers ----------

func _label(text: String, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	return l


func _button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(140, 40)
	return b
