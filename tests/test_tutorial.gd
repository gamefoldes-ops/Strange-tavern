extends Node
## Guard for the staged prologue and the week schedule: data tables parse, the
## window stays out of a non-running scene, the chain walks arrive -> brew ->
## ferment skip -> kegs -> scripted guest -> register -> evening auction off fake
## world state, the prologue silences random arrivals and gives them back, and
## the week panel freezes the player while open. Built from scenes/ui/ui_layer.tscn
## alone, like the other UI suites.
## Run: Godot --headless --quit-after 600 --path . res://tests/test_tutorial.tscn

const EXPECT_CHECKS := 43

var checks := 0
var fails := 0

class FakeKettle extends Node:
	var state := 0
	var _water_added := 0
	var _lit := false
	var body := MeshInstance3D.new()


class FakeBarrel extends Node:
	var state := 0
	var _fills_done := 0
	var ferment_left := 100.0


class FakePlayer extends Node3D:
	pass


class FakeRack extends Node:
	var servings_left := 0

	func servings() -> int:
		return servings_left

	func placed_kegs() -> Array:
		return [self] if servings_left > 0 else []


class FakeBoard extends Node:
	var _win := CanvasLayer.new()


func _ready() -> void:
	var ps: PackedScene = load("res://scenes/ui/ui_layer.tscn")
	var ui := ps.instantiate() if ps != null else null
	checks += 1; fails += _expect(ui != null, "ui_layer.tscn instantiates")
	if ui == null:
		_done()
		return
	add_child(ui)
	await get_tree().physics_frame

	var tut: CanvasLayer = ui.get_node_or_null("Tutorial")
	var wk: CanvasLayer = ui.get_node_or_null("WeekSchedule")
	checks += 1; fails += _expect(tut != null, "Tutorial mounted in ui_layer")
	checks += 1; fails += _expect(wk != null, "WeekSchedule mounted in ui_layer")
	checks += 1; fails += _expect(GameData.tutorial is Dictionary
			and (GameData.tutorial.get("steps", []) as Array).size() >= 15,
			"data/tutorial.json carries the staged chain")
	checks += 1; fails += _expect(GameData.week is Dictionary
			and (GameData.week.get("days", []) as Array).size() == 7,
			"data/week.json carries seven days")
	if tut == null or wk == null:
		_done()
		return

	# outside a run the window stays away; a screen on top hides it too
	tut.set_process(false)
	GameState.tutorial_requested = false
	GameState.ui_open = false
	tut._process(0.0)
	checks += 1; fails += _expect(not _win(tut).visible,
			"no tutorial window before a run starts")
	GameState.ui_open = true
	tut._process(0.0)
	checks += 1; fails += _expect(not _win(tut).visible,
			"the tutorial hides under another window")
	GameState.ui_open = false

	# a fresh run arms the prologue and it takes the arrivals for itself
	GameState.new_run()
	GameState.customers_enabled = true
	tut._process(0.0)
	checks += 1; fails += _expect(_step(tut) == 1,
			"the prologue opens on 'go to the kitchen' and passes it outside a level")
	checks += 1; fails += _expect(not GameState.customers_enabled,
			"scripted prologue pauses random arrivals")

	# the whole chain, one real state change per rung
	var well := Node3D.new()
	add_child(well)
	var well_mi := MeshInstance3D.new()
	well_mi.mesh = BoxMesh.new()
	well.add_child(well_mi)
	well.add_to_group("well")
	GameState.set_carry("bucket")
	_tick(tut)
	checks += 1; fails += _expect(_step(tut) == 2, "bucket taken -> fetch water")
	checks += 1; fails += _expect(well_mi.material_overlay != null,
			"the water step spotlights the well")
	GameState.set_carry("water")
	_tick(tut)
	checks += 1; fails += _expect(_step(tut) == 3, "water fetched -> charge the kettle")

	var kettle := FakeKettle.new()
	add_child(kettle)
	kettle.add_to_group("beer_kettle")
	kettle.body.mesh = BoxMesh.new()
	kettle.add_child(kettle.body)

	# the charge spotlight follows the hands: no bucket yet -> the well, only
	# water or malt in hand turns the gold onto the pot
	GameState.clear_carry()
	_tick(tut)
	checks += 1; fails += _expect(_step(tut) == 3
			and well_mi.material_overlay != null
			and kettle.body.material_overlay == null,
			"charge with empty hands points at the well, not the pot")
	GameState.set_carry("water")
	_tick(tut)
	checks += 1; fails += _expect(_step(tut) == 3
			and kettle.body.material_overlay != null
			and well_mi.material_overlay == null,
			"water in hand turns the charge spotlight onto the pot")

	kettle.state = 2   # STIR: water and malt are in
	_tick(tut)
	checks += 1; fails += _expect(_step(tut) == 4, "charged kettle -> stir with the ladle")
	kettle.state = 3   # MASHED
	_tick(tut)
	checks += 1; fails += _expect(_step(tut) == 5, "mashed wort -> light the fire")
	kettle.state = 4   # BOILING1
	kettle._lit = true
	_tick(tut)
	checks += 1; fails += _expect(_step(tut) == 6, "fire lit -> skim the foam")
	kettle.state = 6   # BOILING2: the foam is off, the wort still boils
	_tick(tut)
	checks += 1; fails += _expect(_step(tut) == 7
			and str((tut.get("_body") as Label).text).contains("докипает"),
			"foam skimmed -> wait for the second boil")
	kettle.state = 7   # DRAIN: the second boil ended
	_tick(tut)
	checks += 1; fails += _expect(_step(tut) == 8,
			"second boil done -> scoop the wort")
	GameState.set_carry("wort")
	_tick(tut)
	checks += 1; fails += _expect(_step(tut) == 9, "wort in the bucket -> pour into the cask")

	var barrel := FakeBarrel.new()
	add_child(barrel)
	barrel.add_to_group("ferment_barrels")
	barrel._fills_done = 1
	_tick(tut)
	checks += 1; fails += _expect(_step(tut) == 10, "cask filled -> pitch the yeast")
	barrel.state = 2   # FERMENTING
	_tick(tut)
	checks += 1; fails += _expect(_step(tut) == 11, "yeast in -> skip the ferment")

	_tick(tut)
	checks += 1; fails += _expect(_step(tut) == 11, "the ferment step waits for E")
	checks += 1; fails += _expect(bool(tut.call("_skip_ferment")),
			"E at the cask skips two in-game hours")
	checks += 1; fails += _expect(is_zero_approx(barrel.ferment_left),
			"the skip leaves the cask ready to finish")
	barrel.state = 3   # READY
	_tick(tut)
	checks += 1; fails += _expect(_step(tut) == 12, "beer ready -> tap a keg")

	var rack := FakeRack.new()
	add_child(rack)
	rack.add_to_group("keg_rack")
	rack.servings_left = 6
	_tick(tut)
	checks += 1; fails += _expect(_step(tut) == 13, "keg on the rack -> take a mug")
	GameState.set_carry("beer_mug")
	_tick(tut)
	checks += 1; fails += _expect(_step(tut) == 14, "mug poured -> serve the guest")
	GameState.add_money(5)
	_tick(tut)
	checks += 1; fails += _expect(_step(tut) == 15, "sale made -> evening potion")

	_tick(tut)
	checks += 1; fails += _expect(_step(tut) == 15, "the potion step waits for the kettle")
	GameState.learn_recipe("tutorial_probe")
	_tick(tut)
	checks += 1; fails += _expect(_step(tut) == 16, "potion brewed -> evening auction")
	_tick(tut)
	checks += 1; fails += _expect(_step(tut) == 16, "the auction step waits for the board")
	var board := FakeBoard.new()
	add_child(board)
	board.add_child(board._win)
	board.add_to_group("auction_board")
	GameState.ui_open = true   # the real board takes the screen when it opens
	_tick(tut)
	checks += 1; fails += _expect(bool(tut.get("_done")),
			"opening the evening board ends the prologue even though it owns the screen")
	GameState.ui_open = false
	checks += 1; fails += _expect(GameState.customers_enabled,
			"regular arrivals come back after the prologue")
	checks += 1; fails += _expect(str((tut.get("_head") as Label).text).contains("ГОТОВО"),
			"the finished window is the done card, not a stale step")
	checks += 1; fails += _expect(well_mi.material_overlay == null,
			"the step spotlight clears when the prologue ends")
	well.queue_free()

	# the kitchen gate in a level-shaped scene: the station's own bounds decide
	var tut2: CanvasLayer = load("res://scripts/ui/tutorial.gd").new()
	add_child(tut2)
	tut2.set_process(false)
	var station := Node3D.new()
	station.name = "BeerStation"
	add_child(station)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(2, 2, 2)
	mi.mesh = bm
	mi.position = Vector3(4, 1, -8)
	station.add_child(mi)
	var pl := FakePlayer.new()
	pl.position = Vector3(0, 0.5, 0)   # standing in the hall
	pl.add_to_group("player")
	add_child(pl)
	GameState.tutorial_requested = true
	GameState.customers_enabled = true
	tut2._process(0.0)
	checks += 1; fails += _expect(_step(tut2) == 0
			and str((tut2.get("_body") as Label).text).contains("кухню"),
			"a fresh prologue opens on «go to the kitchen»")
	checks += 1; fails += _expect(not GameState.customers_enabled,
			"the scripted prologue owns the arrivals in a real level too")
	_tick(tut2)
	checks += 1; fails += _expect(_step(tut2) == 0,
			"standing in the hall does not count as being in the kitchen")
	pl.position = Vector3(4, 1, -8)
	_tick(tut2)
	checks += 1; fails += _expect(_step(tut2) == 1,
			"stepping into the beer station bounds passes the kitchen step")
	pl.free()
	station.free()
	tut2.queue_free()
	await get_tree().physics_frame

	# the week window owns the screen while open
	GameState.ui_open = false
	wk.open()
	checks += 1; fails += _expect(wk.is_open() and GameState.ui_open
			and (wk.get("_root") as Control).visible,
			"N opens the week schedule and freezes the player")
	wk.close()
	checks += 1; fails += _expect(not wk.is_open() and not GameState.ui_open,
			"N/Esc closes it and gives the player back")
	var days := 0
	for c in (wk.get("_panel") as VBoxContainer).get_children():
		if c is HBoxContainer:
			days += 1
	checks += 1; fails += _expect(days == 7, "the schedule draws seven day rows (%d)" % days)

	GameState.tutorial_requested = false
	GameState.customers_enabled = false
	GameState.clear_carry()
	GameState.money = GameState.START_MONEY
	_done()


func _win(tut: CanvasLayer) -> Control:
	return tut.get("_col") as Control


func _step(tut: CanvasLayer) -> int:
	return int(tut.get("_step"))


func _tick(tut: CanvasLayer) -> void:
	tut.set("_t", 0.0)
	tut._process(0.0)


func _done() -> void:
	var shrunk := checks != EXPECT_CHECKS
	if shrunk:
		print("  FAIL coverage: %d checks ran, %d expected — some script failed to parse" %
				[checks, EXPECT_CHECKS])
	print("TUTORIAL TESTS: %d/%d passed" % [checks - fails, checks])
	get_tree().quit(1 if fails > 0 or shrunk else 0)


func _expect(cond: bool, label: String) -> int:
	print(("  ok   " if cond else "  FAIL ") + label)
	return 0 if cond else 1
