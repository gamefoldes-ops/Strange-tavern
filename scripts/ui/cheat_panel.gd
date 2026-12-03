extends CanvasLayer
## Dev cheat panel (GDD §14: cheat panel day 1). F1 toggles it. Every button
## pokes a real system so the vertical slice is testable without grinding.
## Opening it freezes player input (GameState.ui_open) so clicks don't brew.

var _root: PanelContainer
var _open := false
var _clients_btn: Button
var _susp_btn: Button


func _ready() -> void:
	add_to_group("cheat_panel")
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	_set_open(false)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F1:
		_set_open(not _open)
		get_viewport().set_input_as_handled()


func _set_open(v: bool) -> void:
	_open = v
	GameState.ui_open = v
	_root.visible = v
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if v else Input.MOUSE_MODE_CAPTURED
	if v:
		_refresh_labels()


# ---------- build ----------

func _build() -> void:
	_root = PanelContainer.new()
	_root.anchor_left = 1.0
	_root.anchor_right = 1.0
	_root.anchor_bottom = 1.0
	_root.offset_left = -320
	_root.offset_right = -12
	_root.offset_top = 12
	_root.offset_bottom = -12
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_root.add_child(scroll)

	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 6)
	scroll.add_child(box)

	var title := Label.new()
	title.text = "ЧИТ-ПАНЕЛЬ (F1)"
	title.add_theme_font_size_override("font_size", 20)
	box.add_child(title)

	_section(box, "Клиенты")
	_clients_btn = _btn("", _on_toggle_clients)
	box.add_child(_clients_btn)
	box.add_child(_btn("Спавн клиента", _on_spawn_client))

	_section(box, "Ресурсы")
	box.add_child(_btn("+50 монет", func(): GameState.add_money(50)))
	box.add_child(_btn("Ингредиенты +5 (всё)", _on_all_items))
	box.add_child(_btn("Пиво +5 бочек", func(): GameState.add_item("beer", 5)))
	box.add_child(_btn("Пополнить мешки солода", _on_refill_sacks))

	_section(box, "Руки (переноска)")
	box.add_child(_btn("Взять солод (lager)", func(): GameState.set_carry("malt", "lager")))
	box.add_child(_btn("Взять солод (dark_ale)", func(): GameState.set_carry("malt", "dark_ale")))
	box.add_child(_btn("Взять солод (honey_brew)", func(): GameState.set_carry("malt", "honey_brew")))
	box.add_child(_btn("Взять солод (wheat_beer)", func(): GameState.set_carry("malt", "wheat_beer")))
	box.add_child(_btn("Набрать воду", func(): GameState.set_carry("water")))
	box.add_child(_btn("Набрать сусло (100%)", func(): GameState.set_carry("wort", "lager", 1.0)))
	box.add_child(_btn("Освободить руки", func(): GameState.clear_carry()))

	_section(box, "Котёл")
	box.add_child(_btn("Котёл: след. шаг", _on_kettle_step))
	box.add_child(_btn("Котёл: огонь сразу", _on_kettle_fire))
	box.add_child(_btn("Котёл: сброс", _on_kettle_reset))
	box.add_child(_btn("Котёл: крышка (снять/надеть)", _on_kettle_lid))

	_section(box, "Бочки (подвал)")
	box.add_child(_btn("Бочка: залить сусло", _on_barrel_fill))
	box.add_child(_btn("Бочка: сразу готово", _on_barrel_ready))
	box.add_child(_btn("Бочка: разлить", _on_barrel_tap))

	_section(box, "Алхимия")
	box.add_child(_btn("Открыть алхим-стол", _on_open_alchemy))
	box.add_child(_btn("Жидкости +5 (всё)", _on_all_liquids))
	box.add_child(_btn("Изучить все рецепты", _on_learn_all))
	box.add_child(_btn("Забыть рецепты", _on_forget_all))

	_section(box, "Подозрение")
	_susp_btn = _btn("", _on_toggle_susp)
	box.add_child(_susp_btn)
	box.add_child(_btn("Подозрение +10", func(): GameState.add_suspicion(10)))
	box.add_child(_btn("Подозрение сброс", func(): GameState.set_suspicion(0)))

	_section(box, "Отладка")
	box.add_child(_btn("Свободный полёт (F2)", _on_toggle_fly))


func _section(box: VBoxContainer, text: String) -> void:
	var l := Label.new()
	l.text = "— %s —" % text
	l.add_theme_font_size_override("font_size", 14)
	l.modulate = Color(1, 0.85, 0.5)
	box.add_child(l)


func _btn(text: String, fn: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(fn)
	return b


# ---------- actions ----------

func _on_toggle_clients() -> void:
	GameState.customers_enabled = not GameState.customers_enabled
	_refresh_labels()


func _on_toggle_susp() -> void:
	GameState.suspicion_enabled = not GameState.suspicion_enabled
	GameState.suspicion_changed.emit(GameState.suspicion)  # refresh HUD
	_refresh_labels()


func _on_spawn_client() -> void:
	var s: Node = get_tree().get_first_node_in_group("spawner")
	if s == null:
		GameState.say("Спавнер не найден")
	elif not s.spawn_one():
		GameState.say("Лимит клиентов или нет данных")


func _on_all_items() -> void:
	for id in ["water", "malt", "yeast", "hops", "berries", "wheat", "honey"]:
		GameState.add_item(id, 5)
	GameState.say("Всё сырьё +5")


func _on_refill_sacks() -> void:
	var n := 0
	for s in get_tree().get_nodes_in_group("malt_sack"):
		if s.has_method("refill"):
			s.refill()
			n += 1
	GameState.say("Мешков солода пополнено: %d" % n)


func _on_kettle_step() -> void:
	var k: Node = get_tree().get_first_node_in_group("beer_kettle")
	if k != null:
		k.interact(null)


func _on_kettle_fire() -> void:
	var k: Node = get_tree().get_first_node_in_group("beer_kettle")
	if k == null:
		return
	# fast-forward charging so the fire step is ready: 1 sack + 3 water buckets
	GameState.clear_carry()
	GameState.set_carry("malt", "lager")
	k.interact(null)              # dump malt
	var need := int(GameData.bp("water_per_kettle", 3.0))
	for i in need:
		GameState.set_carry("water")
		k.interact(null)          # pour one bucket
	GameState.clear_carry()
	k.interact(null)              # light fire


func _on_kettle_lid() -> void:
	var k: Node = get_tree().get_first_node_in_group("beer_kettle")
	if k != null and k.has_method("toggle_lid"):
		k.toggle_lid()


func _on_toggle_fly() -> void:
	var p: Node = get_tree().get_first_node_in_group("player")
	if p != null and p.has_method("toggle_fly"):
		p.toggle_fly()
	else:
		GameState.say("Игрок не найден")


func _on_kettle_reset() -> void:
	var k: Node = get_tree().get_first_node_in_group("beer_kettle")
	if k != null and k.has_method("_reset"):
		k._reset()


func _on_barrel_fill() -> void:
	for b in get_tree().get_nodes_in_group("ferment_barrels"):
		if b.state == 0:
			# cheat: instantly top up the cask (bypasses carrying every bucket)
			b.receive_wort(str(GameState.carry_style) if GameState.carry_style != "" else "lager", 1.0)
			GameState.say("Бочка заполнена (чит).")
			return
	GameState.say("Свободной бочки нет")


func _on_barrel_ready() -> void:
	for b in get_tree().get_nodes_in_group("ferment_barrels"):
		if b.state == 1:
			b.ferment_left = 0.0
			GameState.say("Бочка догуляла — можно разливать")
			return
	GameState.say("Ни одна бочка не бродит")


func _on_barrel_tap() -> void:
	for b in get_tree().get_nodes_in_group("ferment_barrels"):
		if b.state == 2:
			b.interact(null)
			return
	GameState.say("Готовых бочек нет")


func _on_open_alchemy() -> void:
	var t: Node = get_tree().get_first_node_in_group("alchemy_table")
	if t != null:
		t.interact(null)
	else:
		var ui: CanvasLayer = preload("res://scripts/ui/alchemy_ui.gd").new()
		get_tree().root.add_child(ui)


func _on_all_liquids() -> void:
	for id in ["water", "bourbon", "wine", "moonshine", "butterfly"]:
		GameState.add_item(id, 5)
	GameState.say("Жидкости +5")


func _on_learn_all() -> void:
	for r in GameData.alchemy_recipes():
		GameState.learn_recipe(str(r.get("id", "")))
	GameState.say("Все зелья изучены")


func _on_forget_all() -> void:
	GameState.known_recipes.clear()
	GameState.say("Рецепты забыты")


func _refresh_labels() -> void:
	if _clients_btn:
		_clients_btn.text = "Приход клиентов: %s" % ("ВКЛ" if GameState.customers_enabled else "ВЫКЛ")
	if _susp_btn:
		_susp_btn.text = "Подозрение: %s" % ("ВКЛ" if GameState.suspicion_enabled else "ВЫКЛ")
