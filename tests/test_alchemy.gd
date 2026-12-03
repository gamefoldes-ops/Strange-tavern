extends Node
## Alchemy self-test: KCD sequence logic, recipe tree unlock, table in scene.
## Run: Godot --headless --path . res://tests/test_alchemy.tscn

func _ready() -> void:
	var checks := 0
	var fails := 0
	var gd: Node = get_node("/root/GameData")

	var potions: Array = gd.alchemy_recipes()
	checks += 1; fails += _expect(potions.size() >= 6, "alchemy tree has %d potions" % potions.size())
	checks += 1; fails += _expect(int(potions[0].get("tier", 9)) == 1, "tree sorted: tier1 first")

	# liquid ingredients loaded from the docx list
	for id in ["bourbon", "wine", "moonshine", "butterfly"]:
		checks += 1; fails += _expect(not gd.ingredient(id).is_empty(), "liquid ingredient: %s" % id)

	# known-good potion sequence
	var good := BrewLogic.brew_sequence(["water", "dreamroot", "honey"], [0.9, 0.9, 0.9], 0.9)
	checks += 1; fails += _expect(good.matched and good.type == "potion" and good.price > 10, "sequence -> dream_draught")

	# weak final draw spoils it (purity < 0.25)
	var spoiled := BrewLogic.brew_sequence(["water", "dreamroot", "honey"], [0.9, 0.9, 0.9], 0.1)
	checks += 1; fails += _expect(spoiled.product_id == "slop", "bad drain -> slop (never empty)")

	# wrong order / unknown combo
	var unknown := BrewLogic.brew_sequence(["honey", "water", "dreamroot"], [0.8, 0.8, 0.8], 0.9)
	checks += 1; fails += _expect(not unknown.matched, "wrong order -> not matched")

	# recipe tree gating
	GameState.known_recipes.clear()
	var iron: Dictionary = gd.recipe_by_id("iron_tonic")
	var ember: Dictionary = gd.recipe_by_id("ember_elixir")
	checks += 1; fails += _expect(GameState.is_recipe_unlocked(iron), "tier1 unlocked with no prereq")
	checks += 1; fails += _expect(not GameState.is_recipe_unlocked(ember), "tier2 locked before iron_tonic")
	GameState.learn_recipe("iron_tonic")
	checks += 1; fails += _expect(GameState.is_recipe_known("iron_tonic") and GameState.is_recipe_unlocked(ember), "learning iron_tonic unlocks ember_elixir")

	# the alchemy table exists in the real scene and is interactable
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().physics_frame
	var table: Node = get_tree().get_first_node_in_group("alchemy_table")
	checks += 1; fails += _expect(table != null and table is Interactable, "alchemy table present & interactable")
	if table != null:
		checks += 1; fails += _expect(table.get_prompt().contains("E"), "table shows an interact prompt")

	# the modal must build without a script error (its _ready pauses the tree)
	var ui: CanvasLayer = preload("res://scripts/ui/alchemy_ui.gd").new()
	add_child(ui)
	var ui_ok := is_instance_valid(ui) and ui.get_child_count() > 0
	get_tree().paused = false
	ui.queue_free()
	checks += 1; fails += _expect(ui_ok, "alchemy UI builds (has content)")

	print("ALCHEMY TESTS: %d/%d passed" % [checks - fails, checks])
	get_tree().quit(1 if fails > 0 else 0)


func _expect(cond: bool, label: String) -> int:
	print(("  ok   " if cond else "  FAIL ") + label)
	return 0 if cond else 1
