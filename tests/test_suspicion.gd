extends Node
## Suspicion + elves (design doc «Система подозрений», Downloads):
##   tiers of the police-attention meter, witnesses who see in a cone and hear in
##   a radius, walls block sight, each witness type (reports / gossips / stays
##   silent / forgets), great service and a quiet day calm the room, an elf buys
##   its potion at the register and the dwarves who see it remember.
##   The number lives only in the F1 panel, never in the HUD.
## Run: Godot --headless --path . res://tests/test_suspicion.tscn

const Suspicion := preload("res://scripts/tavern/suspicion.gd")
const CUSTOMER := "res://scenes/customer.tscn"
const EXPECT_CHECKS := 51

var checks := 0
var fails := 0
var _guests: Array = []


func _ready() -> void:
	# every witness notices for sure and gossip/forgetting run in a few frames
	for t in GameData.suspicion["witness_types"].values():
		t["notice"] = 1.0
	GameData.suspicion["witness_types"]["drunk"]["forget_seconds"] = 0.1
	GameData.suspicion["gossip_delay"] = 0.05
	GameState.new_run()
	GameState.suspicion_enabled = true
	var origin := Vector3(0, 1.2, 0)

	# --- tiers straight from the doc ---
	var names := {0.0: "Спокойно", 25.0: "Слухи", 45.0: "Доносы", 65.0: "Обыск",
		85.0: "Наблюдение", 100.0: "Срочный обыск"}
	for v in names:
		checks += 1; fails += _expect(Suspicion.tier_name(v) == names[v], "%d%% reads «%s»" % [v, names[v]])
	checks += 1; fails += _expect(Suspicion.delta_of("saw_elf_sale") == 35.0 and Suspicion.delta_of("great_service") == -3.0,
		"event table from the doc (+35 elf sale, −3 great service)")
	checks += 1; fails += _expect(Suspicion.delta_of("alibi") == -15.0 and Suspicion.delta_of("flask_warning") == 5.0,
		"an alibi clears −15, a spot of flask evidence costs +5")

	# --- nobody around: a potion costs nothing ---
	checks += 1; fails += _expect(Suspicion.report("saw_potion", origin) == 0 and GameState.suspicion == 0.0,
		"unseen potion adds nothing")

	# --- one undercover policeman looking at it ---
	var cop := _guest("undercover", Vector3(0, 0, 4), Vector3(0, 0, -1))
	var back := _guest("citizen", Vector3(0, 0, -6), Vector3(0, 0, -1))   # looks away, too far to hear
	await get_tree().physics_frame
	checks += 1; fails += _expect(cop.can_perceive(origin) and not back.can_perceive(origin), "sight cone: facing sees, back turned does not")
	var n := Suspicion.report("saw_potion", origin)
	checks += 1; fails += _expect(n == 1, "exactly one witness (%d)" % n)
	checks += 1; fails += _expect(is_equal_approx(GameState.suspicion, 22.5), "undercover weight 1.5: 15 → %.1f" % GameState.suspicion)
	checks += 1; fails += _expect(cop.personal_suspicion == 15.0 and back.personal_suspicion == 0.0, "only the witness remembers")
	checks += 1; fails += _expect(cop.alert_text() == "!!", "the policeman shows !! over his head")
	checks += 1; fails += _expect(_window_on(cop, "Alert"), "the mark sits in a dialog window")
	checks += 1; fails += _expect(GameState.incidents_today == 1, "the incident is counted for the day")

	# --- hearing works through the back, not for sight events ---
	back.global_position = Vector3(0, 0, -3)
	checks += 1; fails += _expect(back.can_perceive(origin, "hear") and not back.can_perceive(origin), "hears behind, cannot see behind")

	# --- a wall in between hides the deal ---
	var wall := StaticBody3D.new()
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4, 3, 0.3)
	col.shape = box
	wall.add_child(col)
	wall.position = Vector3(0, 1.5, 2)
	add_child(wall)
	await get_tree().physics_frame
	await get_tree().physics_frame
	checks += 1; fails += _expect(not cop.can_perceive(origin), "a wall blocks the line of sight")
	wall.queue_free()
	await get_tree().physics_frame
	await get_tree().physics_frame
	checks += 1; fails += _expect(cop.can_perceive(origin), "wall gone: seen again")

	# --- two witnesses: strongest counts whole, the other a share ---
	_clear()
	GameState.set_suspicion(0.0)
	_guest("undercover", Vector3(0, 0, 4), Vector3(0, 0, -1))
	_guest("undercover", Vector3(3, 0, 3), Vector3(-1, 0, -1))
	await get_tree().physics_frame
	n = Suspicion.report("saw_potion", origin)
	var want := 22.5 + 22.5 * GameData.sp("extra_witness_share", 0.25)
	checks += 1; fails += _expect(n == 2 and is_equal_approx(GameState.suspicion, want),
		"two witnesses → %.2f (got %.2f)" % [want, GameState.suspicion])

	# --- the mafioso sees and stays silent ---
	_clear()
	GameState.set_suspicion(0.0)
	var maf := _guest("mafioso", Vector3(0, 0, 4), Vector3(0, 0, -1))
	await get_tree().physics_frame
	Suspicion.report("saw_potion", origin)
	checks += 1; fails += _expect(maf.personal_suspicion > 0.0 and GameState.suspicion == 0.0, "mafioso remembers but tells nobody")

	# --- the gossip spreads it to the hall ---
	_clear()
	var gos := _guest("gossip", Vector3(0, 0, 4), Vector3(0, 0, -1))
	var lis := _guest("worker", Vector3(2, 0, 6), Vector3(0, 0, 1))   # looks away
	await get_tree().physics_frame
	Suspicion.report("saw_potion", origin)
	checks += 1; fails += _expect(lis.personal_suspicion == 0.0, "listener did not see it himself")
	for i in 12:
		await get_tree().physics_frame
	checks += 1; fails += _expect(lis.personal_suspicion > 0.0 and lis.alert_text() == "?", "gossip reached the listener (?)")
	checks += 1; fails += _expect(gos.alert_text() == "…", "the gossip shows … while talking")

	# --- the drunk forgets ---
	_clear()
	var drunk := _guest("drunk", Vector3(0, 0, 4), Vector3(0, 0, -1))
	await get_tree().physics_frame
	Suspicion.report("saw_potion", origin)
	checks += 1; fails += _expect(drunk.personal_suspicion > 0.0, "drunk saw it")
	for i in 20:
		await get_tree().physics_frame
	checks += 1; fails += _expect(drunk.personal_suspicion == 0.0, "…and forgot it")

	# --- calming: great service, quiet day ---
	GameState.set_suspicion(30.0)
	Suspicion.direct("great_service")
	checks += 1; fails += _expect(is_equal_approx(GameState.suspicion, 27.0), "great service −3")
	checks += 1; fails += _expect(not Suspicion.end_day() and is_equal_approx(GameState.suspicion, 27.0), "a day with incidents does not calm")
	checks += 1; fails += _expect(Suspicion.end_day() and is_equal_approx(GameState.suspicion, 17.0), "a quiet day −10")
	GameState.suspicion_enabled = false
	GameState.add_suspicion(50.0)
	checks += 1; fails += _expect(is_equal_approx(GameState.suspicion, 17.0), "switched off in F1: nothing moves")
	GameState.suspicion_enabled = true

	# --- elves come for potions and pay its price at the register ---
	_clear()
	GameState.set_suspicion(0.0)
	var reg: Node = load("res://scripts/register.gd").new()
	reg.name = "Register"
	add_child(reg)
	reg.global_position = Vector3(0, 0, 0)
	var elf_data: Dictionary = {}
	for c in GameData.clients:
		if str(c.get("race", "")) == "elf":
			elf_data = c
	checks += 1; fails += _expect(not elf_data.is_empty(), "clients.json carries elves")
	var elf: Node = (load(CUSTOMER) as PackedScene).instantiate()
	add_child(elf)
	elf.setup(elf_data, Vector3(0, 0, 1.2), Vector3(0, 0, 1.2))
	elf.state = elf.State.WAIT
	elf.patience_left = 99.0
	elf.rotation.y = PI
	_guests.append(elf)
	checks += 1; fails += _expect(elf.is_elf() and elf.wants_potion(), "the elf orders a potion (%s)" % elf.order)
	var price := int(GameData.recipe_by_id(elf.order).get("base_price", 0))
	checks += 1; fails += _expect(int(elf.data.get("pay", 0)) == price and price > 0, "the elf pays the recipe's base_price (%d)" % price)
	var elf_skin: Node = elf.get_node_or_null("Gnome")
	var elf_h := float(elf_skin.get("height")) if elf_skin != null else 0.0
	checks += 1; fails += _expect(elf_h > GameData.tv("gnome_height", 1.3),
		"elves stand taller than dwarves (%.2f m)" % elf_h)
	checks += 1; fails += _expect(not elf.witness("saw_potion", origin, 15.0, "see") >= 0.0, "an elf is never a witness")
	var watcher := _guest("citizen", Vector3(1, 0, 5), Vector3(0, 0, -1))
	var waiter := _guest("worker", Vector3(-1, 0, 2.5), Vector3(0, 0, 1))  # beer dwarf in line, back turned
	waiter.state = waiter.State.WAIT
	waiter.patience_left = 30.0
	await get_tree().physics_frame
	GameState.inventory.clear()
	GameState.clear_carry()
	checks += 1; fails += _expect("в сумке нет" in reg.get_prompt(), "no potion: the register says so")
	var money0 := GameState.money
	reg.interact(null)
	checks += 1; fails += _expect(GameState.money == money0 and elf.state == elf.State.WAIT, "nothing sold without the potion")
	GameState.add_item(elf.order, 1)
	checks += 1; fails += _expect("Продать" in reg.get_prompt(), "with the potion the register offers the sale")
	reg.interact(null)
	checks += 1; fails += _expect(GameState.money == money0 and not GameState.has_item(elf.order), "potion leaves the bag, coins wait on the counter")
	checks += 1; fails += _expect(elf.state == elf.State.LEAVE, "the elf leaves with the flask")
	checks += 1; fails += _expect(watcher.personal_suspicion == 35.0, "the dwarf who watched remembers an elf sale (+35)")
	var expect_meter := 35.0 * 1.25 + 5.0
	checks += 1; fails += _expect(is_equal_approx(GameState.suspicion, expect_meter),
		"meter: citizen 35×1.25 + ignored_for_elf 5 = %.2f (got %.2f)" % [expect_meter, GameState.suspicion])
	var piles := get_tree().get_nodes_in_group("coin_piles")
	checks += 1; fails += _expect(piles.size() == 1 and int(piles[0].amount) == price,
		"one pile of %d coins" % price if piles.size() == 1 else "piles: %d" % piles.size())
	# the elf walks off and frees itself on the next frame, so no guest is read
	# after this await
	if piles.size() == 1:
		piles[0].interact(null)
		await get_tree().physics_frame
	checks += 1; fails += _expect(GameState.money == money0 + price, "collecting the pile pays +%d" % price)

	# --- great service at the register ---
	GameState.set_suspicion(10.0)
	GameState.set_carry("beer_mug", "lager", 0.95, 1)
	waiter.patience_left = 90.0
	reg.interact(null)
	checks += 1; fails += _expect(is_equal_approx(GameState.suspicion, 7.0), "a quick good beer: great service −3")

	# --- elves speak their own corpus lines, quests stay silent ---
	var DialogueBook := preload("res://scripts/tavern/dialogue_book.gd")
	for g in ["elf_arrival", "potion_order", "elf_service_success", "elf_service_failed"]:
		checks += 1; fails += _expect(not DialogueBook.pool(g).is_empty(), "elf pool '%s' live" % g)

	# --- HUD never shows the number, the F1 panel does ---
	var ui: Node = (load("res://scenes/ui/ui_layer.tscn") as PackedScene).instantiate()
	add_child(ui)
	await get_tree().process_frame
	GameState.set_suspicion(45.0)
	await get_tree().process_frame
	var hud: Node = ui.get_node("HUD")
	checks += 1; fails += _expect(not ("Подозр" in str(hud._top.text)), "HUD has no suspicion line")
	var cheat: Node = ui.get_node("CheatPanel")
	var line: Label = cheat._susp_line
	checks += 1; fails += _expect(line != null and "45%" in line.text and "Доносы" in line.text,
		"F1 panel shows «%s»" % (line.text if line != null else "—"))

	_done()


func _guest(kind: String, at: Vector3, facing: Vector3) -> Node:
	var c: Node = (load(CUSTOMER) as PackedScene).instantiate()
	add_child(c)
	c.setup({"name": kind, "wants": "beer", "pay": 5, "patience": 99, "witness": kind}, at, at)
	c.state = c.State.WAIT
	c.patience_left = 99.0
	c.global_position = at
	c.rotation.y = atan2(facing.x, facing.z)
	_guests.append(c)
	return c


func _clear() -> void:
	for g in _guests:
		if is_instance_valid(g):
			g.free()
	_guests.clear()


func _window_on(host: Node, label_name: String) -> bool:
	var l := host.get_node_or_null(label_name)
	for c in host.get_children():
		if c.get("label") == l and l != null:
			return true
	return false


func _expect(ok: bool, msg: String) -> int:
	print(("  ok   " if ok else "  FAIL ") + msg)
	return 0 if ok else 1


func _done() -> void:
	if checks != EXPECT_CHECKS:
		print("  FAIL coverage: %d checks ran, expected %d" % [checks, EXPECT_CHECKS])
		fails += 1
	print("SUSPICION TESTS: %d/%d passed" % [checks - fails, checks])
	get_tree().quit(1 if fails > 0 else 0)
