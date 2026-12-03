extends CanvasLayer
## KCD-style alchemy table (GDD §5.1). Modal, pauses the world.
## Loop per ingredient: pick from the list -> BOIL (bubble gauge) -> back to the
## list. When done -> DRAIN (steam colour) sets purity -> result -> commit.
## A "Древо рецептов" tab shows discovered / craftable / locked potions.

signal closed

const BubbleGauge := preload("res://scripts/ui/bubble_gauge.gd")
const SteamValve := preload("res://scripts/ui/steam_valve.gd")
const MAX_STEPS := 4

enum Phase { PICK, BOIL, DRAIN, RESULT }
var phase := Phase.PICK
var show_tree := false

var combo: Array = []
var step_scores: Array = []
var pending_used := {}
var result: BrewLogic.BrewResult

# widget refs
var title: Label
var info: Label
var names_label: Label
var quality_label: Label
var hint_label: Label
var ing_grid: GridContainer
var left_v: VBoxContainer
var boil_box: VBoxContainer
var drain_box: VBoxContainer
var gauge: Control
var valve: Control
var result_label: Label
var done_btn: Button
var actions_row: HBoxContainer
var tree_center: Control
var tree_list: VBoxContainer


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_build()
	_set_phase(Phase.PICK)


func _unhandled_input(event: InputEvent) -> void:
	if show_tree:
		return  # Esc handled by the tree close button
	if event.is_action_pressed("ui_cancel"):
		_abort()


func _build() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(root)

	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.74)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(720, 560)
	center.add_child(panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	panel.add_child(v)

	title = _label("Алхимический стол", 26)
	v.add_child(title)
	info = _label("Кидай ингредиент за ингредиентом, вари каждый и слей в конце.", 15)
	info.modulate = Color(0.8, 0.75, 0.6)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(info)

	var pot := HBoxContainer.new()
	v.add_child(pot)
	names_label = _label("Котёл пуст", 18)
	names_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pot.add_child(names_label)
	quality_label = _label("", 16)
	quality_label.modulate = Color(0.7, 0.9, 0.7)
	pot.add_child(quality_label)

	var hsplit := HBoxContainer.new()
	hsplit.add_theme_constant_override("separation", 16)
	hsplit.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(hsplit)

	# ---- left: ingredient palette (the "list of items") ----
	left_v = VBoxContainer.new()
	left_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hsplit.add_child(left_v)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left_v.add_child(scroll)
	ing_grid = GridContainer.new()
	ing_grid.columns = 2
	ing_grid.add_theme_constant_override("h_separation", 8)
	ing_grid.add_theme_constant_override("v_separation", 6)
	scroll.add_child(ing_grid)
	hint_label = _label("", 14)
	hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint_label.custom_minimum_size = Vector2(0, 42)
	left_v.add_child(hint_label)

	# ---- right: minigames ----
	var right_v := VBoxContainer.new()
	right_v.custom_minimum_size = Vector2(260, 0)
	hsplit.add_child(right_v)

	boil_box = VBoxContainer.new()
	boil_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	right_v.add_child(boil_box)
	var bh := _label("Вари: держи пузырь в зелёной зоне (SPACE/LMB).", 14)
	bh.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	boil_box.add_child(bh)
	gauge = BubbleGauge.new()
	gauge.custom_minimum_size = Vector2(150, 300)
	boil_box.add_child(gauge)
	gauge.finished.connect(_on_boil_done)

	drain_box = VBoxContainer.new()
	drain_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	right_v.add_child(drain_box)
	var dh := _label("Слей, когда цвет пара совпадёт с образцом снизу.", 14)
	dh.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	drain_box.add_child(dh)
	valve = SteamValve.new()
	valve.custom_minimum_size = Vector2(240, 170)
	drain_box.add_child(valve)
	var stop := _button("Снять с огня!")
	stop.pressed.connect(func(): valve.stop())
	drain_box.add_child(stop)
	valve.resolved.connect(_on_drain_done)

	# ---- result ----
	result_label = _label("", 20)
	result_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	result_label.custom_minimum_size = Vector2(640, 120)
	v.add_child(result_label)

	# ---- action row ----
	actions_row = HBoxContainer.new()
	v.add_child(actions_row)
	var drain_btn := _button("Слить")
	drain_btn.pressed.connect(_start_drain)
	actions_row.add_child(drain_btn)
	var clear_btn := _button("Очистить")
	clear_btn.pressed.connect(_clear_combo)
	actions_row.add_child(clear_btn)
	var tree_btn := _button("Древо рецептов")
	tree_btn.pressed.connect(_toggle_tree)
	actions_row.add_child(tree_btn)
	var close_btn := _button("Выйти (Esc)")
	close_btn.pressed.connect(_abort)
	actions_row.add_child(close_btn)

	done_btn = _button("Забрать")
	done_btn.pressed.connect(_commit_and_close)
	v.add_child(done_btn)

	_build_tree()
	_refresh_ingredients()


func _build_tree() -> void:
	tree_center = CenterContainer.new()
	tree_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	tree_center.visible = false
	add_child(tree_center)
	var tp := PanelContainer.new()
	tp.custom_minimum_size = Vector2(600, 500)
	tree_center.add_child(tp)
	var tv := VBoxContainer.new()
	tv.add_theme_constant_override("separation", 8)
	tp.add_child(tv)
	tv.add_child(_label("Древо рецептов", 24))
	var tscroll := ScrollContainer.new()
	tscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tv.add_child(tscroll)
	tree_list = VBoxContainer.new()
	tree_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tree_list.add_theme_constant_override("separation", 6)
	tscroll.add_child(tree_list)
	var tc := _button("Закрыть")
	tc.pressed.connect(_toggle_tree)
	tv.add_child(tc)


# ---------- phases ----------

func _set_phase(p: Phase) -> void:
	phase = p
	left_v.visible = p == Phase.PICK
	actions_row.visible = p == Phase.PICK
	boil_box.visible = p == Phase.BOIL
	drain_box.visible = p == Phase.DRAIN
	result_label.visible = p == Phase.RESULT
	done_btn.visible = p == Phase.RESULT


# ---------- pick / boil ----------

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
		b.pressed.connect(_pick_ingredient.bind(id, ing))
		ing_grid.add_child(b)
	_update_pot_line()


func _pick_ingredient(id: String, ing: Dictionary) -> void:
	if combo.size() >= MAX_STEPS:
		hint_label.text = "Котёл полный — пора сливать."
		return
	combo.append(id)
	pending_used[id] = int(pending_used.get(id, 0)) + 1
	hint_label.text = "Подсказка (%s): %s" % [ing.get("hint_type", ""), ing.get("hint_text", "")]
	_update_pot_line()
	_set_phase(Phase.BOIL)
	gauge.start()


func _on_boil_done(score: float) -> void:
	step_scores.append(score)
	_set_phase(Phase.PICK)
	_refresh_ingredients()


func _clear_combo() -> void:
	combo.clear()
	step_scores.clear()
	pending_used.clear()
	hint_label.text = ""
	_update_pot_line()
	_refresh_ingredients()


func _update_pot_line() -> void:
	if combo.is_empty():
		names_label.text = "Котёл пуст"
		quality_label.text = ""
		return
	var names := []
	for id in combo:
		names.append(GameData.ingredient(id).get("name", id))
	names_label.text = "Котёл: " + " → ".join(names)
	if step_scores.is_empty():
		quality_label.text = ""
		return
	var s := 0.0
	for x in step_scores:
		s += float(x)
	var avg := s / step_scores.size()
	quality_label.text = "Варка: %d%%" % int(round(avg * 100.0))


# ---------- drain ----------

func _start_drain() -> void:
	if combo.is_empty():
		hint_label.text = "Сначала добавь хоть что-нибудь."
		return
	_set_phase(Phase.DRAIN)
	var recipe: Dictionary = GameData.recipe_for(combo)
	var arr: Array = recipe.get("target_steam_color", [0.5, 0.5, 0.5])
	valve.start(Color(arr[0], arr[1], arr[2]))


func _on_drain_done(timing: float) -> void:
	result = BrewLogic.brew_sequence(combo, step_scores, timing)
	_set_phase(Phase.RESULT)
	if result.matched:
		result_label.text = "%s (%s)\nКрепость %d%%, чистота %d%%\nЦена: %d пинт\n%s" % [
			result.product_name, result.quality,
			int(result.strength * 100), int(result.purity * 100),
			result.price, result.effect_text]
	else:
		result_label.text = "%s\nКомбинация не сработала. %s" % [
			result.product_name, result.effect_text]


# ---------- commit ----------

func _commit_and_close() -> void:
	if result != null:
		for id in pending_used:
			GameState.remove_item(id, int(pending_used[id]))
		GameState.add_item(result.product_id, 1)
		if result.matched:
			GameState.learn_recipe(result.product_id)
		var stench := BrewLogic.combo_stench(combo)
		if result.type == "potion":
			GameState.add_suspicion(3.0 + stench * 10.0)
		elif result.type == "beer":
			GameState.add_suspicion(1.0)
	# suspicion is off by default now, so those calls are no-ops unless enabled.
	_finish()


func _abort() -> void:
	result = null
	_finish()


func _finish() -> void:
	get_tree().paused = false
	closed.emit()
	queue_free()


# ---------- tree ----------

func _toggle_tree() -> void:
	show_tree = not show_tree
	tree_center.visible = show_tree
	if show_tree:
		_refresh_tree()


func _refresh_tree() -> void:
	for c in tree_list.get_children():
		c.queue_free()
	tree_list.add_child(_label("База: вода есть всегда. Дальше — жидкости покрепче.", 14))
	var recs: Array = GameData.alchemy_recipes()
	for r in recs:
		var rid: String = r.get("id", "")
		var known := GameState.is_recipe_known(rid)
		var unlocked := GameState.is_recipe_unlocked(r)
		var line := ""
		if known:
			line = "✓ %s  ·  %d пинт\n    %s" % [r.get("name", rid), int(r.get("base_price", 5)), _combo_names(r)]
		elif unlocked:
			line = "★ %s  ·  ещё не открыт\n    (шагов: %d — варите, чтобы узнать)" % [r.get("name", rid), (r.get("combo", []) as Array).size()]
		else:
			line = "🔒 %s\n    нужно сначала сварить: %s" % [r.get("name", rid), _recipe_name(r.get("requires", ""))]
		var l := _label(line, 15)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		if known:
			l.modulate = Color(0.8, 1.0, 0.8)
		elif unlocked:
			l.modulate = Color(1.0, 0.9, 0.6)
		else:
			l.modulate = Color(0.6, 0.6, 0.65)
		tree_list.add_child(l)


func _combo_names(r: Dictionary) -> String:
	var names := []
	for id in r.get("combo", []):
		names.append(GameData.ingredient(str(id)).get("name", str(id)))
	return " + ".join(names)


func _recipe_name(id: String) -> String:
	if id == "":
		return "—"
	return GameData.recipe_by_id(id).get("name", id)


# ---------- helpers ----------

func _label(text: String, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	return l


func _button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(150, 40)
	return b
