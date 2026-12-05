extends CanvasLayer
## Dev cheat panel (GDD §14: cheat panel day 1). F1 toggles it. Every button
## pokes a real system so the vertical slice is testable without grinding.
## Opening it freezes player input (GameState.ui_open) so clicks don't brew.

const Kettle := preload("res://scripts/beer/beer_kettle.gd")
const Barrel := preload("res://scripts/beer/beer_barrel.gd")
const Suspicion := preload("res://scripts/tavern/suspicion.gd")

var _root: PanelContainer
var _open := false
var _clients_btn: Button
var _susp_btn: Button
## The only place the suspicion number is ever shown: play reads it off the guests.
var _susp_line: Label


func _ready() -> void:
	add_to_group("cheat_panel")
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	_set_open(false)
	GameState.suspicion_changed.connect(func(_v): _refresh_susp_line())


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
	box.add_child(_btn("Спавн эльфа (за зельем)", _on_spawn_elf))

	_section(box, "Время")
	box.add_child(_btn("Время +1 час", func(): _clock_advance(60)))
	box.add_child(_btn("След. смена", func(): _clock_advance(360)))
	box.add_child(_btn("Суббота 18:00 — банда за долгом", _on_debt_due))

	_section(box, "Ресурсы")
	box.add_child(_btn("+50 пинт", func(): GameState.add_money(50)))
	box.add_child(_btn("Ингредиенты +5 (всё)", _on_all_items))
	box.add_child(_btn("Кег в руки (готовый)", _on_cheat_keg))
	box.add_child(_btn("Пополнить мешки солода", _on_refill_sacks))
	box.add_child(_btn("Пополнить кадки дрожжей", _on_refill_yeast))

	_section(box, "Руки (переноска)")
	box.add_child(_btn("Взять солод (lager)", func(): GameState.set_carry("malt", "lager")))
	box.add_child(_btn("Взять солод (dark_ale)", func(): GameState.set_carry("malt", "dark_ale")))
	box.add_child(_btn("Взять солод (honey_brew)", func(): GameState.set_carry("malt", "honey_brew")))
	box.add_child(_btn("Взять солод (wheat_beer)", func(): GameState.set_carry("malt", "wheat_beer")))
	box.add_child(_btn("Набрать воду", func(): GameState.set_carry("water")))
	box.add_child(_btn("Набрать сусло (100%)", func(): GameState.set_carry("wort", "lager", 1.0)))
	box.add_child(_btn("Набрать сусло (испорченное)", func():
		GameState.set_carry("wort", "lager", GameData.bp("wort_quality_bad", 0.4))))
	box.add_child(_btn("Взять дрожжи", func(): GameState.set_carry("yeast")))
	box.add_child(_btn("Пустое ведро", func(): GameState.set_carry("bucket")))
	box.add_child(_btn("Охапка дров", func(): GameState.set_carry("wood")))
	box.add_child(_btn("Черпак", func(): GameState.set_carry("ladle")))
	box.add_child(_btn("Освободить руки", func(): GameState.clear_carry()))

	_section(box, "Котёл")
	box.add_child(_btn("Котёл: след. шаг", _on_kettle_step))
	box.add_child(_btn("Котёл: огонь сразу", _on_kettle_fire))
	box.add_child(_btn("Котёл: сбить качество (пена убежала)", _on_kettle_spoil))
	box.add_child(_btn("Котёл: снять пену без черпака", _on_kettle_skim))
	box.add_child(_btn("Дров на поленницу", _on_pile_refill))
	box.add_child(_btn("Котёл: сброс", _on_kettle_reset))
	box.add_child(_btn("Котёл: крышка (снять/надеть)", _on_kettle_lid))

	_section(box, "Бочки (подвал)")
	box.add_child(_btn("Бочка: залить сусло", _on_barrel_fill))
	box.add_child(_btn("Бочка: всыпать дрожжи", _on_barrel_pitch))
	box.add_child(_btn("Бочка: сразу готово", _on_barrel_ready))
	box.add_child(_btn("Бочка: разлить (кег в руки)", _on_barrel_tap))

	_section(box, "Стеллаж и кружки")
	box.add_child(_btn("Кег на стеллаж", _on_cheat_place_keg))
	box.add_child(_btn("Взять кружку", _on_cheat_mug))
	box.add_child(_btn("Налить кружку (без анимации)", _on_cheat_pour))
	box.add_child(_btn("Стеллаж: освободить", _on_cheat_rack_reset))

	_section(box, "Алхимия (стол)")
	box.add_child(_btn("Стол: состояние", _on_bench_state))
	box.add_child(_btn("Стол: сброс котла", _on_bench_reset))
	box.add_child(_btn("Стол: костёр вкл/выкл", _on_bench_fire))
	box.add_child(_btn("Стол: котёл вверх/вниз", _on_bench_pot))
	box.add_child(_btn("Стол: оборот часов", _on_bench_turn))
	box.add_child(_btn("Стол: слить сейчас", _on_bench_drain))
	box.add_child(_btn("Пополнить кучки на столе", _on_refill_props))
	_forage_buttons(box)
	var tree_btn := _btn("Древо зелий: рост по одному", _on_show_tree)
	tree_btn.name = "TreeGrowBtn"
	box.add_child(tree_btn)
	box.add_child(_btn("Изучить все рецепты", _on_learn_all))
	box.add_child(_btn("Забыть рецепты", _on_forget_all))

	_section(box, "Подозрение")
	_susp_line = Label.new()
	_susp_line.name = "SuspicionLine"
	_susp_line.add_theme_font_size_override("font_size", 14)
	_susp_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_susp_line)
	_susp_btn = _btn("", _on_toggle_susp)
	box.add_child(_susp_btn)
	box.add_child(_btn("Подозрение +10", func(): GameState.add_suspicion(10)))
	box.add_child(_btn("Подозрение сброс", func(): GameState.set_suspicion(0)))
	box.add_child(_btn("Гномы видят зелье у меня", _on_fake_potion_seen))
	box.add_child(_btn("Конец дня (тихий день −10%)", _on_end_day))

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


func _on_spawn_elf() -> void:
	var s: Node = get_tree().get_first_node_in_group("spawner")
	if s == null or not s.has_method("spawn_elf") or not s.spawn_elf():
		GameState.say("Эльф не пришёл: очередь полна или спавнера нет")


func _on_fake_potion_seen() -> void:
	var p: Node3D = get_tree().get_first_node_in_group("player") as Node3D
	if p == null:
		return
	var n := Suspicion.report("saw_potion", p.global_position + Vector3(0, 1.2, 0))
	GameState.say("Зелье заметили: %d свид." % n)


func _on_end_day() -> void:
	GameState.say("Тихий день: подозрение −10%" if Suspicion.end_day() 		else "День был неспокойный — подозрение не спало")


func _refresh_susp_line() -> void:
	if _susp_line == null:
		return
	var v := GameState.suspicion
	_susp_line.text = "Подозрение: %d%% — %s
Свидетелей помнят: %d · происшествий за день: %d" % [
		int(round(v)), Suspicion.tier_name(v), Suspicion.witnesses_now(), GameState.incidents_today]


func _process(_d: float) -> void:
	if _open:
		_refresh_susp_line()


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


func _on_refill_yeast() -> void:
	var n := 0
	for s in get_tree().get_nodes_in_group("yeast_bin"):
		if s.has_method("refill"):
			s.refill()
			n += 1
	GameState.say("Кадок дрожжей пополнено: %d" % n)


func _on_kettle_step() -> void:
	var k: Node = get_tree().get_first_node_in_group("beer_kettle")
	if k != null:
		k.interact(null)


func _on_kettle_fire() -> void:
	var k: Node = get_tree().get_first_node_in_group("beer_kettle")
	if k == null:
		return
	# fast-forward charging so the fire step is ready: 1 sack + 3 water + stirring
	GameState.clear_carry()
	GameState.set_carry("malt", "lager")
	k.interact(null)              # dump malt
	var need := int(GameData.bp("water_per_kettle", 3.0))
	for i in need:
		GameState.set_carry("water")
		k.interact(null)          # pour one bucket
	GameState.clear_carry()
	k.set_stir_done()             # skip the ladle strokes
	var pile: Node = get_tree().get_first_node_in_group("wood_pile")
	if pile != null:
		pile.interact(null)       # a diegetic fire wants the armful first
	k.interact(null)              # light fire


## Cheat: take the foam off without the черпак in hand.
func _on_kettle_skim() -> void:
	var k: Node = get_tree().get_first_node_in_group("beer_kettle")
	if k != null and k.has_method("skim_done"):
		k.skim_done()
	else:
		GameState.say("Котёл не найден")


func _on_pile_refill() -> void:
	var p: Node = get_tree().get_first_node_in_group("wood_pile")
	if p != null and p.has_method("set_stock"):
		p.set_stock(int(p.capacity))
		GameState.say("Поленница полна.")
	else:
		GameState.say("Поленница не найдена (расставь её в scenes/beer/beer_station.tscn)")


func _on_kettle_spoil() -> void:
	var k: Node = get_tree().get_first_node_in_group("beer_kettle")
	if k != null and k.has_method("spoil_batch"):
		k.spoil_batch()
	else:
		GameState.say("Котёл не найден")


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
		if b.state == Barrel.S.IDLE:
			# cheat: instantly top up the cask (bypasses carrying every bucket)
			var q := GameData.bp("wort_quality_good", 0.9)
			b.receive_wort(str(GameState.carry_style) if GameState.carry_style != "" else "lager", q)
			GameState.say("Бочка залита (чит). Осталось всыпать дрожжи.")
			return
	GameState.say("Свободной бочки нет")


func _on_barrel_pitch() -> void:
	for b in get_tree().get_nodes_in_group("ferment_barrels"):
		if b.state == Barrel.S.NEEDS_YEAST:
			GameState.set_carry("yeast")
			b.interact(null)
			return
	GameState.say("Полных бочек без дрожжей нет")


func _on_barrel_ready() -> void:
	for b in get_tree().get_nodes_in_group("ferment_barrels"):
		if b.state == Barrel.S.FERMENTING:
			b.ferment_left = 0.0
			GameState.say("Бочка догуляла — можно разливать")
			return
	GameState.say("Ни одна бочка не бродит")


func _on_barrel_tap() -> void:
	for b in get_tree().get_nodes_in_group("ferment_barrels"):
		if b.state == Barrel.S.READY:
			b.interact(null)
			return
	GameState.say("Готовых бочек нет")


func _rack() -> Node:
	return get_tree().get_first_node_in_group("keg_rack")


func _on_cheat_keg() -> void:
	var s := str(GameState.carry_style) if GameState.carry_style != "" else "lager"
	var n := int(GameData.bp("keg_servings", 6.0))
	GameState.set_carry("keg", s, GameData.bp("wort_quality_good", 0.9), n)
	GameState.say("Кег в руках (%s, %d круж.)." % [GameData.product_name(s), n])


func _on_cheat_place_keg() -> void:
	var r := _rack()
	if r == null:
		GameState.say("Стеллаж не найден")
		return
	if r.cheat_place("lager", GameData.bp("wort_quality_good", 0.9), 0):
		GameState.say("Кег поставлен на стеллаж (чит).")
	else:
		GameState.say("Все гнёзда заняты")


func _on_cheat_mug() -> void:
	GameState.set_carry("mug", "", 0.0, 1)
	GameState.say("Кружка в руках.")


func _on_cheat_pour() -> void:
	var r := _rack()
	if r == null:
		GameState.say("Стеллаж не найден")
		return
	var kegs: Array = r.placed_kegs()
	if kegs.is_empty():
		GameState.say("На стеллаже нет полных кегов")
		return
	var p: Node = get_tree().get_first_node_in_group("player")
	GameState.set_carry("mug", "", 0.0, 1)
	kegs[0].interact(p)
	kegs[0].skip_pour()


func _on_cheat_rack_reset() -> void:
	var r := _rack()
	if r == null:
		return
	for k in r.placed_kegs():
		k.eject()
	GameState.say("Стеллаж освобождён")


func _bench() -> Node:
	var t: Node = get_tree().get_first_node_in_group("alchemy_table")
	if t == null:
		GameState.say("Алхимический стол не найден")
	return t


func _bench_state() -> void:
	var t := _bench()
	if t == null:
		return
	var st: Dictionary = t.debug_state()
	GameState.say("Стол: %s · вода=%s · %s · обороты %d/%d · огонь=%s · котёл=%s" % [
		str(st.get("stage", "")), str(st.get("water", false)),
		str(st.get("combo", [])), int(st.get("done", 0)), int(st.get("need", 0)),
		str(st.get("fire", false)), "на огне" if st.get("down", false) else "поднят"])


func _on_bench_state() -> void:
	_bench_state()


func _on_bench_reset() -> void:
	var t := _bench()
	if t != null:
		t.bench_reset()
		GameState.say("Котёл стола очищен")


func _on_bench_fire() -> void:
	var t := _bench()
	if t != null:
		t.bench_set_fire(not bool(t.debug_state().get("fire", false)))


func _on_bench_pot() -> void:
	var t := _bench()
	if t != null:
		t.bench_set_pot(not bool(t.debug_state().get("down", false)))


func _on_bench_turn() -> void:
	var t := _bench()
	if t != null:
		t.bench_turn()


func _on_bench_drain() -> void:
	var t := _bench()
	if t != null:
		t.bench_drain()


## The bag starts empty, so the six bench ingredients are one click each here.
func _forage_buttons(box: VBoxContainer) -> void:
	box.add_child(_btn("Все 6 в сумку (по 1)", _on_all_forage))
	for ing in GameData.forage_ingredients():
		var id := str(ing.get("id", ""))
		box.add_child(_btn("+1 в сумку: %s" % str(ing.get("name", id)),
				func(): GameState.add_item(id, 1)))


func _on_all_forage() -> void:
	for ing in GameData.forage_ingredients():
		GameState.add_item(str(ing.get("id", "")), 1)
	GameState.say("Шесть предметов в сумке.")


func _on_refill_props() -> void:
	var n := 0
	for p in get_tree().get_nodes_in_group("alchemy_props"):
		if p.has_method("refill"):
			p.refill()
			n += 1
	GameState.say("Кучек пополнено: %d" % n)


func _on_carry_ing(id: String) -> void:
	GameState.set_carry("ing", id)


func _on_learn_all() -> void:
	for r in GameData.alchemy_recipes():
		GameState.learn_recipe(str(r.get("id", "")))
	GameState.say("Все зелья изучены")


func _on_forget_all() -> void:
	GameState.known_recipes.clear()
	GameState.say("Рецепты забыты")


## Закрывает чит-панель и раскрывает древо «ростом»: вода в центре, корни
## распускаются по одному узлу — видно, как собирается всё дерево.
func _on_show_tree() -> void:
	var tree := get_tree().get_first_node_in_group("alchemy_tree")
	if tree == null or not tree.has_method("open_grow"):
		GameState.say("Древо не смонтировано")
		return
	_set_open(false)
	tree.call("open_grow")


func _refresh_labels() -> void:
	if _clients_btn:
		_clients_btn.text = "Приход клиентов: %s" % ("ВКЛ" if GameState.customers_enabled else "ВЫКЛ")
	if _susp_btn:
		_susp_btn.text = "Подозрение: %s" % ("ВКЛ" if GameState.suspicion_enabled else "ВЫКЛ")
	_refresh_susp_line()


## Jump the workweek clock to the debt deadline (data/cutscenes.json "debt"):
## the gang's cutscene starts as soon as this panel closes.
func _on_debt_due() -> void:
	var dc: Node = get_node_or_null("/root/DayClock")
	if dc == null:
		return
	var debt: Dictionary = GameData.cutscenes.get("debt", {})
	dc.day = int(debt.get("day", 5))
	dc.minute = int(debt.get("hour", 18)) * 60
	dc.day_changed.emit(dc.day)
	for n in get_tree().get_nodes_in_group("debt_deadline"):
		n.set("fired", false)
	GameState.say("Суббота, 18:00. Закрой панель — за долгом уже идут.")


func _clock_advance(minutes: int) -> void:
	var dc: Node = get_node_or_null("/root/DayClock")
	if dc != null:
		dc.advance(minutes)
