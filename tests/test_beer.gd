extends Node
## In-game test: full beer pipeline kettle -> vat -> barrels, no GUI.
## Run: Godot --headless --path . res://tests/test_beer.tscn

func _ready() -> void:
	var checks := 0
	var fails := 0
	GameState.add_item("water", 5)
	GameState.add_item("malt", 5)
	GameState.add_item("hops", 5)

	var world: Node = load("res://scenes/main.tscn").instantiate()
	add_child(world)
	await get_tree().physics_frame
	var kettle: Node = get_tree().get_first_node_in_group("beer_kettle")
	var vat: Node = get_tree().get_first_node_in_group("ferment_vats")
	checks += 1; fails += _expect(kettle != null and vat != null, "kettle & vat exist in scene")
	if kettle == null:
		_done(checks, fails)
		return

	kettle.interact(null)  # mash
	checks += 1; fails += _expect(kettle.state == 1, "mash started")
	checks += 1; fails += _expect(GameState.has_item("water", 4) and GameState.has_item("malt", 4), "water+malt consumed")

	kettle.interact(null)  # fire
	checks += 1; fails += _expect(kettle.state == 2, "boiling started")

	# deterministic foam peak: phase 0.5 => sin(+..)=~1 => foam near rim
	kettle._phase = 0.5
	await get_tree().physics_frame
	kettle.interact(null)  # hop at peak
	checks += 1; fails += _expect(kettle.hops_left == int(GameData.bp("hop_additions", 2)) - 1, "one hop thrown")
	checks += 1; fails += _expect(kettle.hop_total > 0.8, "hop landed at foam peak (quality)")

	kettle.hops_left = 0
	kettle.boil_left = 0.0
	await get_tree().physics_frame
	kettle.interact(null)  # take off -> transfer
	checks += 1; fails += _expect(vat.state == 1, "wort in vat, fermenting")
	checks += 1; fails += _expect(kettle.state == 0, "kettle reset to idle")

	vat.ferment_left = 0.0
	await get_tree().physics_frame
	checks += 1; fails += _expect(vat.state == 2, "vat ready after timer")
	vat.interact(null)
	var barrels: int = int(GameState.inventory.get("beer", 0))
	checks += 1; fails += _expect(barrels >= int(GameData.bp("barrels_per_batch", 4)), "barrels in stock: %d" % barrels)

	_done(checks, fails)


func _done(checks: int, fails: int) -> void:
	print("BEER TESTS: %d/%d passed" % [checks - fails, checks])
	get_tree().quit(1 if fails > 0 else 0)


func _expect(cond: bool, label: String) -> int:
	print(("  ok   " if cond else "  FAIL ") + label)
	return 0 if cond else 1
