extends Node
## Story cutscenes (Сюжет.docx, Downloads):
##   * Играть → the opening cutscene (scenes/cutscenes/intro.tscn): «Дуб казино»
##     for 5 s, the lost game, the 200-pint debt, thrown out, the logo; Space/Esc
##     skips it; the workweek clock stays frozen meanwhile;
##   * Saturday 18:00 (data/cutscenes.json "debt") the gang comes to the tavern:
##     exactly 200 / more than 200 / less — the lines and stage directions in
##     the scenario's order (the bag is picked up after «Молодец», only 200 is
##     kept, clubs, ringing ears and a barely heard line), and both endings are
##     final: «Конец», the credits, the run over; skipping still pays.
## Run: Godot --headless --path . res://tests/test_cutscene.tscn

const INTRO := "res://scenes/cutscenes/intro.tscn"
const DialogStyle := preload("res://scripts/ui/dialog_style.gd")
const EXPECT_CHECKS := 39
const SPEED := 12.0

var checks := 0
var fails := 0
var _world: Node
var _debt: Node


func _ready() -> void:
	Engine.time_scale = SPEED
	var cut: Dictionary = GameData.cutscenes
	var intro_lines: Dictionary = cut.get("intro", {}).get("lines", {})
	var debt_lines: Dictionary = cut.get("debt", {}).get("lines", {})

	# --- data straight from the scenario ---
	var ok := true
	for id in ["plea", "think_a", "think_b", "promise", "deadline", "alone_a", "alone_b", "alone_c"]:
		ok = ok and intro_lines.get(id, []) is Array and intro_lines.get(id, []).size() == 2
	checks += 1; fails += _expect(ok, "all eight opening lines are in data/cutscenes.json")
	ok = true
	for id in ["greet", "pay_exact", "pay_more", "exact_a", "exact_b", "more_a", "more_b", "beg", "bad", "disappoint"]:
		ok = ok and debt_lines.get(id, []) is Array and debt_lines.get(id, []).size() == 2
	checks += 1; fails += _expect(ok, "all ten ending lines are in data/cutscenes.json")
	var debt: Dictionary = cut.get("debt", {})
	var days: Array = GameData.dayclock.get("days", [])
	var day := int(debt.get("day", -1))
	checks += 1; fails += _expect(day >= 0 and day < days.size() and str(days[day].get("name", "")) == "Суббота"
		and int(debt.get("hour", 0)) == 18 and int(debt.get("amount", 0)) == 200,
		"the deadline is Saturday 18:00, 200 pints")

	# --- Играть and F6 lead into the opening ---
	var menu_src := (load("res://scripts/ui/start_menu.gd") as Script).source_code
	checks += 1; fails += _expect(ResourceLoader.exists(INTRO) and menu_src.contains("INTRO_SCENE := \"%s\"" % INTRO)
		and menu_src.contains("change_scene_to_file(first)"), "Играть opens the opening cutscene first")
	var boot_src := (load("res://scripts/boot.gd") as Script).source_code
	checks += 1; fails += _expect(boot_src.contains(INTRO), "F6 on the cutscene starts a run instead of swapping it out")

	await _intro_full()
	await _intro_skip(KEY_SPACE)
	await _intro_skip(KEY_ESCAPE)
	await _endings()
	Engine.time_scale = 1.0
	_done()


# --- the opening -------------------------------------------------------------

func _intro_full() -> void:
	GameState.new_run()
	var intro: Node = (load(INTRO) as PackedScene).instantiate()
	intro.next_scene = ""
	add_child(intro)
	var t := 0.0
	var lines: Array = []
	var starts: Array = []
	var ends: Array = []
	var cut_at := -1.0
	var frozen := false
	var logo := false
	var prev := ""
	var frames := 0
	while not intro.finished and frames < 20000:
		await get_tree().process_frame
		frames += 1
		t += get_process_delta_time()
		if frames == 3:
			frozen = GameState.ui_open
		var cs: Node = intro.cs
		var cur: String = cs.subtitle_text()
		if cur != prev:
			if prev != "":
				ends.append(t)
			if cur != "":
				lines.append(cur)
				starts.append(t)
			prev = cur
		if cut_at < 0.0 and intro.get("_hall").visible:
			cut_at = t
		for c in cs.find_children("Card", "", true, false):
			if c is TextureRect:
				logo = true
	var want: Array = []
	for id in ["plea", "think_a", "think_b", "promise", "deadline", "alone_a", "alone_b", "alone_c"]:
		want.append(GameData.cutscenes["intro"]["lines"][id][1])
	checks += 1; fails += _expect(frozen, "the clock is frozen while the opening plays (ui_open)")
	var sign := intro.find_child("CasinoSign", true, false) as Label3D
	checks += 1; fails += _expect(sign != null and sign.text.contains("Дуб казино") and _has_window(sign),
		"«Дуб казино» over the door, in a dialog window")
	checks += 1; fails += _expect(cut_at >= 4.9, "the entrance holds ~5 s before the hard cut (%.1f s)" % cut_at)
	checks += 1; fails += _expect(lines == want, "the eight lines, in the scenario's order (%d shown)" % lines.size())
	var ia := lines.find(want[1])
	checks += 1; fails += _expect(ia >= 0 and ia < ends.size() and ia + 1 < starts.size()
		and starts[ia + 1] - ends[ia] >= 2.0, "«Хорошо…» — a 2 s pause — then the debt")
	var ib := lines.find(want[6])
	checks += 1; fails += _expect(ib >= 0 and ib < ends.size() and ib + 1 < starts.size()
		and starts[ib + 1] - ends[ib] >= 2.0, "«Только если…» — a 2 s pause — the old trade")
	checks += 1; fails += _expect(logo and intro.finished and not GameState.ui_open,
		"the game logo closes it and the game takes over")
	var panel: PanelContainer = intro.cs.subtitle_panel()
	var sb := panel.get_theme_stylebox("panel") as StyleBoxFlat
	checks += 1; fails += _expect(sb != null and sb.bg_color == DialogStyle.BG and sb.border_color == DialogStyle.RIM,
		"subtitles sit in the shared dialog window")
	intro.queue_free()
	await get_tree().process_frame


func _intro_skip(key: Key) -> void:
	GameState.new_run()
	var intro: Node = (load(INTRO) as PackedScene).instantiate()
	intro.next_scene = ""
	add_child(intro)
	for i in 10:
		await get_tree().process_frame
	_press(key)
	var frames := 0
	while not intro.finished and frames < 30:
		await get_tree().process_frame
		frames += 1
	checks += 1; fails += _expect(intro.finished and frames < 10 and not GameState.ui_open,
		"%s skips the opening at once (%d frames)" % [OS.get_keycode_string(key), frames])
	intro.queue_free()
	await get_tree().process_frame


# --- Saturday 18:00 -------------------------------------------------------------

func _endings() -> void:
	GameState.new_run()
	GameState.tutorial_requested = false
	_world = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	add_child(_world)
	await get_tree().physics_frame
	_debt = _world.get_node_or_null("DebtDeadline")
	checks += 1; fails += _expect(_debt != null, "the level carries the deadline watcher")
	if _debt == null:
		return
	_debt.go_to_menu = false
	var dc: Node = get_node("/root/DayClock")

	# when it is due
	var due := []
	for at in [[4, 1080], [5, 1079], [5, 1080], [6, 600]]:
		dc.day = at[0]
		dc.minute = at[1]
		due.append(_debt.is_due(dc))
	checks += 1; fails += _expect(due == [false, false, true, true], "due from Saturday 18:00 on, not a minute before (%s)" % [due])

	# the clock itself sets it off; Space skips — the debt is still paid
	_fresh(200)
	dc.day = 4
	dc.minute = 1080
	await get_tree().process_frame
	checks += 1; fails += _expect(not _debt.running, "Friday 18:00: nobody comes")
	dc.day = 5
	await get_tree().process_frame
	await get_tree().process_frame
	checks += 1; fails += _expect(_debt.running and GameState.ui_open, "Saturday 18:00: the gang's scene starts, the hall freezes")
	for i in 5:
		await get_tree().process_frame
	_press(KEY_SPACE)
	var f := 0
	while _debt.running and f < 60:
		await get_tree().process_frame
		f += 1
	checks += 1; fails += _expect(not _debt.running and GameState.money == 0 and not GameState.ui_open
		and not GameState.in_game, "skipped: 200 paid anyway and the story ends (money %d)" % GameState.money)
	checks += 1; fails += _expect(_debt.fired and not _debt.running, "it comes only once a run")

	# exactly 200
	var hud_before := _visible_layers()
	var were := GameState.customers_enabled
	var rec := await _run_debt(200)
	var L: Dictionary = GameData.cutscenes["debt"]["lines"]
	checks += 1; fails += _expect(_saw(rec, L, ["greet", "pay_exact", "exact_a", "exact_b"]) and not _saw(rec, L, ["pay_more", "beg"]),
		"exactly 200: «тут ровно…», «молодец…», «мы за тобой следим»")
	checks += 1; fails += _expect(rec.names.has("Глава банды") and rec.names.has("Герой"), "speakers are named in gold over the line")
	checks += 1; fails += _expect(rec.paid == true and GameState.money == 0, "the boss takes the 200 (money %d)" % GameState.money)
	checks += 1; fails += _expect(rec.cards.has(GameData.cutscenes["credits"]["end_title"]), "«Конец» and the credits roll")
	checks += 1; fails += _expect(_world.find_children("Actor_*", "", true, false).is_empty()
		and _world.find_child("DebtCamera", true, false) == null, "the gang and the scene camera are gone afterwards")
	var pcam := _world.get_node("Player/Head/Camera3D") as Camera3D
	checks += 1; fails += _expect(pcam.current and _visible_layers() == hud_before and GameState.customers_enabled == were
		and _world.get_node("Player/Head/Camera3D/VM").visible, "our eyes, hands, HUD and guests are back")
	checks += 1; fails += _expect(not GameState.in_game and not GameState.ui_open,
		"the good ending is final too: the run is over, the menu comes next")
	checks += 1; fails += _expect(rec.money_at.get(L["pay_exact"][1], -1) == 200 and rec.money_at.get(L["exact_a"][1], -1) == 200
		and rec.money_at.get(L["exact_b"][1], -1) == 0, "the bag lands at his feet; he takes it after «Молодец…» (%s)" % [rec.money_at.values()])

	# more than 200: he keeps only 200
	rec = await _run_debt(260)
	checks += 1; fails += _expect(_saw(rec, L, ["pay_more", "more_a", "more_b"]) and not _saw(rec, L, ["pay_exact"]),
		"more than 200: «даже больше…», he laughs, «не ставь ставки»")
	checks += 1; fails += _expect(GameState.money == 60, "only 200 taken, the rest comes back (money %d)" % GameState.money)
	checks += 1; fails += _expect(rec.money_at.get(L["more_a"][1], -1) == 260 and rec.money_at.get(L["more_b"][1], -1) == 60,
		"he laughs first, then keeps only 200, then warns about bets (%s)" % [rec.money_at.values()])

	# less: clubs, the blow, the end
	rec = await _run_debt(120)
	checks += 1; fails += _expect(_saw(rec, L, ["greet", "beg", "bad", "disappoint"]) and not _saw(rec, L, ["pay_exact", "pay_more"]),
		"short of 200: begging, «плохо… дружок», «ты разочаровал нас ВСЕХ»")
	checks += 1; fails += _expect(rec.club, "the gang came with wooden clubs")
	checks += 1; fails += _expect(rec.muffled and not _debt.is_muffled(), "the blow muffles all sound; hearing comes back after")
	checks += 1; fails += _expect(rec.ring and not _debt.is_ringing() and _debt.get_node_or_null("EarRing") == null,
		"ringing in the ears after the blow, gone when it ends")
	checks += 1; fails += _expect(rec.faint.has(L["disappoint"][1]) and not rec.faint.has(L["bad"][1]),
		"«Ты разочаровал нас ВСЕХ» is barely heard (faint subtitle), the lines before are clear")
	checks += 1; fails += _expect(rec.paid == false and not GameState.in_game and GameState.money == 120,
		"the run is over (they took nothing, the hero is done)")

	var btn := false
	for b in _world.find_children("*", "Button", true, false):
		if (b as Button).text.contains("Суббота 18:00"):
			btn = true
	checks += 1; fails += _expect(btn, "F1 can jump straight to the deadline")


func _fresh(money: int) -> void:
	GameState.new_run()
	GameState.tutorial_requested = false
	GameState.money = money
	_debt.fired = false


func _run_debt(money: int) -> Dictionary:
	_fresh(money)
	var rec := {"lines": [], "names": [], "cards": [], "club": false, "muffled": false, "paid": null,
		"money_at": {}, "ring": false, "faint": []}
	var on_done := func(p: bool) -> void: rec.paid = p
	_debt.finished.connect(on_done, CONNECT_ONE_SHOT)
	_debt.start()
	var frames := 0
	while _debt.running and frames < 20000:
		await get_tree().process_frame
		frames += 1
		var cs: Node = _debt.cs
		if cs != null and is_instance_valid(cs):
			var t: String = cs.subtitle_text()
			if t != "" and (rec.lines.is_empty() or rec.lines[-1] != t):
				rec.lines.append(t)
				rec.names.append(str(cs.get("_name").text))
				rec.money_at[t] = GameState.money
			if t != "" and cs.subtitle_panel().modulate.a < 0.8 and not rec.faint.has(t):
				rec.faint.append(t)
			for c in cs.find_children("Card", "", true, false):
				if c.get_child_count() > 0 and c.get_child(0) is Label:
					var ct: String = (c.get_child(0) as Label).text
					if not rec.cards.has(ct):
						rec.cards.append(ct)
		for th in _debt.get("_thugs"):
			if is_instance_valid(th) and th.find_child("Club", true, false) != null:
				rec.club = true
		if _debt.is_muffled():
			rec.muffled = true
		if _debt.is_ringing():
			rec.ring = true
	await get_tree().process_frame
	return rec


func _saw(rec: Dictionary, lines: Dictionary, ids: Array) -> bool:
	for id in ids:
		if not rec.lines.has(lines[id][1]):
			return false
	return true


func _visible_layers() -> Array:
	var out := []
	for n in _world.find_children("*", "CanvasLayer", true, false):
		if n.visible:
			out.append(n.get_path())
	return out


func _has_window(l: Label3D) -> bool:
	for c in l.get_parent().get_children():
		if c != l and c.get("label") == l:
			return true
	return false


func _press(key: Key) -> void:
	var ev := InputEventKey.new()
	ev.keycode = key
	ev.pressed = true
	Input.parse_input_event(ev)
	var up := InputEventKey.new()
	up.keycode = key
	up.pressed = false
	Input.parse_input_event(up)


func _expect(ok: bool, msg: String) -> int:
	print(("  ok   " if ok else "  FAIL ") + msg)
	return 0 if ok else 1


func _done() -> void:
	if checks != EXPECT_CHECKS:
		print("  FAIL coverage: %d checks ran, expected %d" % [checks, EXPECT_CHECKS])
		fails += 1
	print("CUTSCENE TESTS: %d/%d passed" % [checks - fails, checks])
	get_tree().quit(1 if fails > 0 else 0)
