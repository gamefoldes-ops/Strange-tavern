extends Node
## In-game data/logic self-test. Run:
##   Godot --headless --path . res://tests/test_brew.tscn
## Exits with code 0 if all pass, 1 otherwise. Autoloads are available here
## because this runs inside the real main loop.

func _ready() -> void:
	var gd: Node = get_node("/root/GameData")
	var checks := 0
	var fails := 0

	checks += 1; fails += _expect(gd.ingredients.size() >= 8, "ingredients loaded")
	checks += 1; fails += _expect(gd.recipes.size() >= 5, "recipes loaded")
	checks += 1; fails += _expect(gd.clients.size() >= 5, "clients loaded")

	var r: Dictionary = gd.recipe_for(["water", "malt", "yeast"])
	checks += 1; fails += _expect(r.get("id", "") == "lager", "ordered combo matches lager")

	var good := BrewLogic.brew(["water", "malt", "yeast"], 0.9, 0.95)
	checks += 1; fails += _expect(good.matched and good.type == "beer" and good.price > 4, "good brew -> priced lager")

	var botch := BrewLogic.brew(["water", "malt", "yeast"], 0.9, 0.1)
	checks += 1; fails += _expect(botch.product_id == "slop", "bad timing -> slop (never empty)")

	var unknown := BrewLogic.brew(["water", "berries", "ashcap"], 0.8, 0.8)
	checks += 1; fails += _expect(unknown.product_id == "slop" and not unknown.matched, "unknown combo -> slop")

	var stench: float = BrewLogic.combo_stench(["water", "dreamroot", "honey"])
	checks += 1; fails += _expect(stench > 0.2 and stench < 0.4, "potion combo stench ~0.27")

	# integration: boot the real scene, spawn via spawner (auto-arrival is off)
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().physics_frame
	var spawner: Node = get_tree().get_first_node_in_group("spawner")
	checks += 1; fails += _expect(spawner != null, "spawner registered")
	if spawner != null:
		checks += 1; fails += _expect(spawner.spawn_one(), "spawner.spawn_one() works")
	await get_tree().physics_frame
	var custs := get_tree().get_nodes_in_group("customers")
	checks += 1; fails += _expect(custs.size() >= 1, "spawner created %d customer(s)" % custs.size())
	if not custs.is_empty():
		checks += 1; fails += _expect(not custs[0].data.is_empty(), "customer got client data")

	print("TESTS: %d/%d passed" % [checks - fails, checks])
	get_tree().quit(1 if fails > 0 else 0)


func _expect(cond: bool, label: String) -> int:
	print(("  ok   " if cond else "  FAIL ") + label)
	return 0 if cond else 1
