extends Node
## Alchemy self-test: data integrity, deduction helpers, and the bench driven
## headlessly end to end (water -> ingredient -> turns -> drain -> grid).
## Run: Godot --headless --path . res://tests/test_alchemy.tscn

var checks := 0
var fails := 0
var bench: Node = null
var gd: Node = null


func _ready() -> void:
	gd = get_node("/root/GameData")
	_check_data()
	_check_logic()
	await _check_bench()
	print("ALCHEMY TESTS: %d/%d passed" % [checks - fails, checks])
	get_tree().quit(1 if fails > 0 else 0)


func _check_data() -> void:
	var potions: Array = gd.alchemy_recipes()
	_expect(potions.size() == 17, "17 potions in the tree (%d)" % potions.size())
	_expect(int(potions[0].get("tier", 9)) == 1, "tree sorted: tier1 first")
	var forage: Array = gd.forage_ingredients()
	_expect(forage.size() == 6, "six forage ingredients")
	var seen := {}
	var drinks := 0
	var sales := 0
	var waterless := true
	var uses_ok := true
	for r in potions:
		var combo: Array = r.get("combo", [])
		var key := _sorted_key(combo)
		if seen.has(key):
			_expect(false, "duplicate combo %s" % key)
		seen[key] = true
		for id in combo:
			if id == "water":
				waterless = false
			if gd.ingredient(id).get("category", "") != "forage":
				_expect(false, "combo %s uses non-forage %s" % [r.get("id"), id])
		var use := str(r.get("use", ""))
		if use == "drink":
			drinks += 1
		elif use == "sale":
			sales += 1
		else:
			uses_ok = false
	_expect(waterless, "no recipe lists water as an ingredient")
	_expect(uses_ok, "every recipe declares use drink|sale")
	_expect(drinks == 5 and sales == 12, "5 drink buffs, 12 sale goods (%d/%d)" % [drinks, sales])
	var branches := {}
	for r in potions:
		branches[str(r.get("branch", ""))] = true
	_expect(branches.has("root") and branches.has("fog") and branches.has("form") and branches.has("solvent"),
		"all four branches populated")
	_expect(gd.ingredient("honey").get("alchemy", true) == false,
		"beer staples excluded from alchemy")


func _check_logic() -> void:
	_expect(int(gd.ingredient("acorn").get("boils", 0)) == 2, "acorn wants two turns")
	_expect(int(gd.ingredient("pollen").get("boils", 9)) == 0, "pollen needs no fire")
	_expect(BrewLogic.alchemy_turns(["acorn", "orchid"]) == 3, "turns add up per step")
	var sig: Dictionary = gd.attrs_of(["acorn", "orchid"])
	_expect(int(sig.get("life", 0)) == 2 and int(sig.get("form", 0)) == 1,
		"acorn+orchid reads ЖИВОЕ×2, ФОРМА")
	_expect(gd.recipes_by_sig(gd.sig_of(["acorn", "orchid"])).size() >= 1,
		"signature finds its recipe")
	var full := BrewLogic.brew_alchemy(["acorn"], [1.0], false)
	_expect(full.matched and full.product_id == "growth" and full.price > 8, "acorn -> Зелье роста")
	var half := BrewLogic.brew_alchemy(["acorn"], [0.5], false)
	_expect(half.product_id == "slop" and half.ok, "half-boiled step is slop, never empty")
	var stewed := BrewLogic.brew_alchemy(["acorn"], [1.0], true)
	_expect(not stewed.matched and stewed.product_id == "slop", "over-stewing turns it to бурда")
	var junk := BrewLogic.brew_alchemy(["venom", "foot", "acorn"], [1.0, 1.0, 1.0], false)
	_expect(not junk.matched and junk.product_id == "slop", "unknown triple -> slop")
	var nothing := BrewLogic.brew_alchemy([], [], false)
	_expect(nothing.product_id == "slop", "empty pot -> slop")
	var near := BrewLogic.closest_recipe(["acorn", "venom", "foot"])
	_expect(not near.is_empty(), "closest_recipe names something")
	_expect(BrewLogic.combo_stench(["orchid", "venom"]) > 0.3, "stench from the nasty pairs")
	_expect(BrewLogic.brew(["water", "malt", "yeast"], 0.9, 0.9).product_id == "lager",
		"beer path untouched")


func _check_bench() -> void:
	# The pot cfg is the user's live tuning file; it loads in _ready, so park it
	# before the level comes up and put it back when the suite is done.
	var tune_path := ProjectSettings.globalize_path("user://alchemy_tune.cfg")
	var tune_had := FileAccess.file_exists(tune_path)
	var tune_bytes := FileAccess.get_file_as_bytes(tune_path) if tune_had else PackedByteArray()
	if tune_had:
		DirAccess.remove_absolute(tune_path)
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().physics_frame
	bench = get_tree().get_first_node_in_group("alchemy_table")
	_expect(bench != null and bench is Interactable, "bench in main.tscn & interactable")
	if bench == null:
		_restore_tune_cfg(tune_path, tune_bytes, tune_had)
		return
	bench.bench_no_anim()
	GameState.set_busy(false)
	var props: Array = get_tree().get_nodes_in_group("alchemy_props")
	_expect(props.size() == 6, "six ingredient piles on the bench")
	var shelves_empty := true
	for p in props:
		if int(p.take_left()) != 0:
			shelves_empty = false
	_expect(shelves_empty, "the shelves open empty")
	var book: Node = bench._find_node("Node3D", "Book")
	_expect(book != null, "bench book exists as decor")
	_expect(not book.has_method("interact") and not book is Interactable,
		"the book is decor only: no E, no prompt")

	# --- the loop: water only ever comes out of a full bucket ---
	bench.bench_reset()
	_expect(str(bench.debug_state().get("stage", "")) == "dry", "starts dry")
	GameState.clear_carry()
	_expect(str(bench.get_prompt()).contains("колодца"), "an empty pot asks for a bucket")
	bench.interact(null)
	_expect(not bool(bench.debug_state().get("water", false)), "bare hands pour no water")
	GameState.set_carry("bucket")
	bench.interact(null)
	_expect(not bool(bench.debug_state().get("water", false)), "an empty bucket pours nothing")
	_expect(str(bench.get_prompt()).contains("Ведро пусто"), "the prompt says the bucket is empty")
	GameState.set_carry("water")
	_expect(str(bench.get_prompt()).contains("E"), "a full bucket gets the E prompt")
	bench.interact(null)
	_expect(bool(bench.debug_state().get("water", false)), "E pours water")
	_expect(GameState.carry == "bucket", "the bucket stays in hand, now empty")
	_expect(str(bench.debug_state().get("stage", "")) == "watered", "stage: watered")

	bench.bench_add_ingredient("acorn")
	var st: Dictionary = bench.debug_state()
	_expect(int(st.get("need", 0)) == 1 and int(st.get("done", -1)) == 0,
		"one countdown per potion")
	_expect(str(st.get("stage", "")) == "boiling", "stage: boiling")
	bench.bench_turn()
	_expect(int(bench.debug_state().get("done", -1)) == 0, "turn refused: cold pot")
	bench.bench_set_pot(true)
	bench.bench_set_fire(true)
	bench.bench_turn()
	st = bench.debug_state()
	_expect(int(st.get("done", -1)) == 1 and str(st.get("stage", "")) == "next",
		"one run of the glass finishes the potion")
	bench.bench_turn()
	_expect(int(bench.debug_state().get("done", -1)) == 1, "another flip changes nothing")
	bench.bench_drain()
	_expect(int(GameState.inventory.get("growth", 0)) == 1, "drain puts the potion in the bag")
	_expect(GameState.is_recipe_known("growth"), "drain teaches the recipe")
	_expect(str(bench.debug_state().get("stage", "")) == "dry", "pot empties after draining")

	# --- carrying, dropping, picking back up ---
	GameState.clear_carry()
	GameState.set_busy(false)
	props[0].add_supply(1)   # shelves open empty; stock it for the lift
	props[0].interact(null)
	var nm := str(GameState.carry_style)
	_expect(GameState.carry == "ing", "a pile puts the ingredient in the hands")
	_expect(GameState.busy == false, "the lift finished, hands free again")
	GameState.set_busy(true)
	_expect(not bench.key_action(KEY_R), "busy blocks a bench key")
	bench.interact(null)
	_expect(str(bench.debug_state().get("stage", "")) == "dry", "busy blocks the bench")
	GameState.set_busy(false)
	var player: Node = get_tree().get_first_node_in_group("player")
	_expect(player != null, "player present")
	var flask_prop := player.get("_prop_flask") as Node3D
	_expect(flask_prop != null and flask_prop.get_child_count() > 0,
		"the hands carry a flask model for the pour")
	var viewmodel := player.get_node("Head/Camera3D/VM") as Node
	var ap_flask := viewmodel.get_node("AnimationPlayer") as AnimationPlayer
	var pour := ap_flask.get_animation("flask_pour")
	_expect(pour != null and pour.get_track_count() > 0 and is_equal_approx(pour.length, 2.4),
		"the designer's flask_pour clip is wired and as long as the pour")
	var broken := ""
	if pour != null:
		for i in pour.get_track_count():
			var rel := str(pour.track_get_path(i)).split(":")[0]
			if viewmodel.get_node_or_null(NodePath(rel)) == null:
				broken = rel
				break
	_expect(broken == "", "every flask_pour track finds its node (%s)" % broken)
	var arm_l := player.get_node("Head/Camera3D/VM/Arms/HandL/Arms2/arm_left") as Node3D
	var arm_rest := arm_l.transform
	var flask_rest := flask_prop.transform
	var cam := player.get_node("Head/Camera3D") as Camera3D
	var bottle := flask_prop.get_node_or_null("sklanka") as Node3D
	player.rotation.y = 1.0
	player.get_node("Head").rotation.x = -0.3
	_expect(bool(player.call("flask_pose", 0.2)) and flask_prop.visible,
		"flask_pose brings the flask up")
	if bottle != null:
		var gaze := -cam.global_transform.basis.z
		var to_b := (bottle.global_position - cam.global_position).normalized()
		_expect(gaze.dot(to_b) > 0.99,
			"the pour turns the eyes to the flask first (%.3f)" % gaze.dot(to_b))
	_expect(bool(player.get("_pose_lock")), "the pour takes the camera from the mouse")
	var cam_rest := cam.transform
	cam.rotation.y = 0.7
	await get_tree().create_timer(0.8).timeout
	_expect(not flask_prop.transform.is_equal_approx(flask_rest) \
		or not arm_l.transform.is_equal_approx(arm_rest),
		"the flask_pour clip carries the flask and the hands")
	player.call("flask_pose_end")
	_expect(not flask_prop.visible, "the flask leaves the hands when the pour ends")
	_expect(not bool(player.get("_pose_lock")) and cam.transform.is_equal_approx(cam_rest),
		"the view comes back when the pour ends")
	_expect(arm_l.transform.is_equal_approx(arm_rest),
		"the hands come back to rest when the pour ends")

	# --- the bucket pour pins the body: no walking until the tilt ends ---
	# the flask pose was locked while the level was still dropping the body from
	# its spawn hover, and the release puts it back there: let it land first,
	# else the fall itself shows up as a "walk". physics_frame is emitted BEFORE
	# _physics_process, so is_on_floor() read right after one await is a tick
	# stale — skip two frames per look and give the drop plenty of time.
	for s in 90:
		await get_tree().physics_frame
		await get_tree().physics_frame
		if player.is_on_floor():
			break
	player.call("pour_pose", 0.5)
	_expect(bool(player.get("_pour_lock")), "the bucket pour locks the body")
	var p0: Vector3 = (player as Node3D).global_position
	Input.action_press("move_forward")
	for i in 5:
		await get_tree().physics_frame
	Input.action_release("move_forward")
	var p1: Vector3 = (player as Node3D).global_position
	_expect(absf(p1.x - p0.x) < 0.001 and absf(p1.z - p0.z) < 0.001,
		"no walking while the bucket pours (%s → %s)" % [p0, p1])
	await get_tree().create_timer(0.6).timeout
	_expect(not bool(player.get("_pour_lock")), "the pour releases the body when it ends")
	var before: Vector3 = player.global_position
	player._put_down()
	GameState.set_busy(false)
	await get_tree().physics_frame
	var dropped: Array = get_tree().get_nodes_in_group("dropped")
	_expect(dropped.size() == 1, "the handful became a world prop, not thin air")
	_expect(GameState.carry == "", "hands emptied")
	if dropped.size() == 1:
		var at: Vector3 = dropped[0].global_position
		player.global_position = before + Vector3(6.0, 0.0, 0.0)
		await get_tree().physics_frame
		_expect(dropped[0].global_position == at, "the drop stays exactly where it was left")
		var pile_model: Node = null
		for p in props:
			if str(p.get("ingredient_id")) == nm:
				pile_model = p.get_node_or_null("Model")
				break
		var mine: Array = dropped[0].find_children("*", "MeshInstance3D", true, false)
		var theirs: Array = []
		if pile_model != null:
			theirs = pile_model.find_children("*", "MeshInstance3D", true, false)
		_expect(not theirs.is_empty() and mine.size() == theirs.size(),
			"a dropped handful wears the pile's author meshes, not the old placeholder")
		dropped[0].interact(null)
		_expect(GameState.carry == "ing" and GameState.carry_style == nm, "lifted again, same thing")
		await get_tree().physics_frame
		_expect(get_tree().get_nodes_in_group("dropped").is_empty(), "the prop leaves once carried")

	# --- one countdown cooks the whole pot ---
	GameState.clear_carry()
	bench.bench_reset()
	bench.bench_add_water()
	bench.bench_add_ingredient("acorn")
	bench.bench_set_pot(true)
	bench.bench_set_fire(true)
	bench.bench_add_ingredient("orchid")
	bench.bench_turn()
	bench.bench_drain()
	_expect(int(GameState.inventory.get("regeneration", 0)) == 1,
		"two ingredients cook together under one clock")
	var full: int = bench.last_result().price
	var proper: int = BrewLogic.brew_alchemy(["acorn", "orchid"], [1.0, 1.0], false).price
	_expect(full == proper, "a finished count pays full price (%d)" % full)
	bench.bench_reset()
	bench.bench_add_water()
	bench.bench_add_ingredient("pollen")
	bench.bench_set_pot(true)
	bench.bench_set_fire(true)
	bench.bench_turn()
	bench.bench_drain()
	_expect(GameState.is_recipe_known("tear"), "even pollen waits for its 10 seconds")

	# --- leaving it on the fire past the window ---
	GameState.clear_carry()
	bench.bench_reset()
	bench.bench_add_water()
	bench.bench_add_ingredient("venom")
	bench.bench_set_pot(true)
	bench.bench_set_fire(true)
	bench.bench_turn()
	bench._process(gd.al("over_stew_seconds", 5.0) + 1.0)
	_expect(bool(bench.debug_state().get("stewed", false)), "past the window the brew stews")
	bench.bench_drain()
	_expect(str(bench.last_result().product_id) == "slop", "over-stewed venom is бурда, not a Раствор")
	_expect(bench.last_result().purity < 1.0, "stewing shows up in purity")

	# --- pot capacity and the three-slot limit ---
	GameState.clear_carry()
	bench.bench_reset()
	bench.bench_add_water()
	for id in ["acorn", "orchid", "pollen", "venom"]:
		bench.bench_add_ingredient(id)
	_expect((bench.debug_state().get("combo") as Array).size() == 3, "three is the pot limit")
	_expect((bench.debug_state().get("combo") as Array).size() <= 3, "never more than pot_slots")

	# --- flasks follow the scene: move, duplicate or delete them freely ---
	var list: Array = bench._collect_flasks()
	_expect(list.size() >= 3, "%d flasks on the rack" % list.size())
	_expect(not list.any(func(f) -> bool: return str(f.name) == "Flasks"),
		"the container is not counted as a flask")
	var named := str(list[0].name).begins_with("Flask")
	if named:
		_expect(str(list[0].name) == "Flask1", "rack order follows the numbers")
	else:
		# a rack that is one model: the glasses fill left to right, and the order
		# must not depend on how the file happens to list its meshes
		var lanes: Array = []
		for f in list:
			lanes.append(bench._flask_lane(f))
		var sorted_lanes := lanes.duplicate()
		sorted_lanes.sort()
		_expect(lanes == sorted_lanes, "mesh rack fills left to right (%d glasses)" % lanes.size())
	var moved: Node = list[1]
	var was := moved.get_parent()
	was.remove_child(moved)
	bench.add_child(moved)
	_expect(bench._collect_flasks().size() == list.size(),
		"a flask moved out of its container is still counted")
	var extra: Node3D = moved.duplicate() as Node3D
	extra.name = "Flask9"
	bench.add_child(extra)
	var grown: Array = bench._collect_flasks()
	_expect(grown.any(func(f) -> bool: return str(f.name) == "Flask9"),
		"a duplicated flask joins the rack")
	_expect(not named or str(grown[grown.size() - 1].name) == "Flask9",
		"a numbered flask sorts by its number")
	_expect(named or grown.size() == list.size() + 1,
		"the copy is one more glass, not a lost one (%d of %d)" % [grown.size(), list.size()])
	bench.remove_child(extra)
	bench.remove_child(moved)
	was.add_child(moved)
	_expect(bench._collect_flasks().size() == list.size(), "the rack goes back as it was")

	# --- the mortar: fill it, pound it, take it back crushed ---
	GameState.clear_carry()
	GameState.set_busy(false)
	bench.bench_reset()
	var bowl = bench._bowl
	_expect(bowl != null, "the bench found the mortar model")
	if bowl != null:
		_expect(bowl.is_in_group("grab_target"), "the bowl is a grab target")
		_expect(str(bowl.get_prompt()).contains("E"), "the bowl explains itself")
		_expect(bool(bowl.debug_state().get("grinding", true)) == false, "starts idle")
		GameState.set_carry("ing", "acorn")
		bowl.interact(null)
		GameState.set_busy(false)
		bowl.mortar_finish()
		_expect(str(bowl.debug_state().get("id", "")) == "acorn", "a handful goes into the bowl")
		_expect(GameState.carry == "", "the hands emptied into it")
		_expect(bool(bowl.debug_state().get("ground", false)), "pounding marks it ground")
		bowl.interact(null)
		_expect(GameState.carry == "ing" and bool(GameState.carry_ground),
			"it comes back as a crushed handful")
		_expect(str(bowl.debug_state().get("id", "")) == "", "the bowl is empty again")
		GameState.clear_carry()
		# crushed or whole, the pot takes one clock; the juice itself comes out easier
		GameState.clear_carry()
		bench.bench_reset()
		bench.bench_add_water()
		bench.bench_add_ingredient("acorn", true)
		_expect(int(bench.debug_state().get("need", 0)) == 1, "ground or whole, one clock")
		var flat = BrewLogic.brew_alchemy(["acorn"], [0.5], false)
		var crushed = BrewLogic.brew_alchemy(["acorn"], [0.5], false, [true])
		_expect(crushed.strength > flat.strength, "grinding lifts the extraction")
		_expect(BrewLogic.combo_stench(["venom"], [true]) < BrewLogic.combo_stench(["venom"]),
			"crushed stuff stinks less")
		var plain: int = BrewLogic.brew_alchemy(["acorn", "orchid"], [0.5, 0.5], false).price
		var pounded: int = BrewLogic.brew_alchemy(["acorn", "orchid"], [0.5, 0.5], false,
			[true, true]).price
		_expect(pounded >= plain, "a pounded combo is worth at least as much (%d >= %d)" % [pounded, plain])
		# ant venom is a liquid: the bowl refuses it and the handful stays put
		GameState.clear_carry()
		GameState.set_carry("ing", "venom")
		GameState.set_busy(false)
		bowl.interact(null)
		_expect(str(bowl.debug_state().get("id", "")) == "", "venom never goes in the bowl")
		_expect(GameState.carry == "ing" and str(GameState.carry_style) == "venom",
			"and it stays in your hands")
		GameState.clear_carry()

	# --- pouring: every glass answers the crosshair, the pot stays above the floor
	_expect(bench._flask_bodies.size() >= 1
		or get_tree().get_first_node_in_group("alchemy_flask") != null,
		"the glasses are clickable (a body each, or one box around the rack)")
	bench.bench_reset()
	bench.bench_set_pot(true)
	var low: float = bench._pot.position.y - bench._pot_bottom_dy
	_expect(low >= GameData.al("pot_floor", 0.12) - 0.001,
		"the lowered pot does not sink under the floor (%.3f)" % low)
	bench.bench_set_pot(false)

	# --- R on a pot that cannot boil names the missing piece ---
	var said := [""]
	var _grab := func(t: String) -> void: said[0] = t
	GameState.message.connect(_grab)
	bench.bench_reset()
	bench.key_action(KEY_R)
	_expect(said[0].contains("налей воды") and said[0].contains("костёр"),
		"lowering a dry pot over a cold hearth says what is missing (%s)" % said[0])
	bench.bench_set_fire(true)
	bench.bench_set_pot(false)
	said[0] = ""
	bench.key_action(KEY_R)
	_expect(said[0].contains("налей воды"),
		"lowering a dry pot on a live hearth asks for water (%s)" % said[0])
	GameState.message.disconnect(_grab)
	bench.bench_reset()
	bench.bench_set_fire(false)
	bench.bench_set_pot(false)

	# --- grabbing: a shelf pile behind the bench's own collider still answers E ---
	var piles: Array = get_tree().get_nodes_in_group("grab_target")
	_expect(piles.size() >= 7, "%d things on the bench answer to the hand" % piles.size())
	GameState.clear_carry()
	for i in 40:
		await get_tree().physics_frame   # let the pile cooldowns lapse
	var pile: Node = null
	for p in get_tree().get_nodes_in_group("alchemy_props"):
		if bool(p.wants_carry()):
			pile = p
			break
	_expect(pile != null, "at least one pile is ready to be lifted")
	if pile != null:
		player.global_position = pile.global_position + Vector3(1.6, -0.455, 0.0)
		player.camera.look_at(pile.global_position)
		player._update_focus()
		_expect(player._focus == pile,
			"aiming at a shelf pile focuses it, not the table (focus=%s left=%d at %.2f m)"
			% [player._focus, pile.take_left(),
				pile.global_position.distance_to(player.camera.global_position)])
		GameState.set_carry("ing", "acorn")
		player._update_focus()
		_expect(player._focus != pile, "full hands aim at the pot instead")
		GameState.clear_carry()
		player._update_focus()
		_expect(player._focus == pile, "empty hands reach for the pile again")

		# --- the hit area is the collider, nothing added on top of it ---
		var pot_body: Node = get_tree().get_first_node_in_group("alchemy_pot")
		_expect(pot_body != null, "the pot got a collider of its own")
		if pot_body != null:
			player.global_position = pot_body.global_position + Vector3(0.0, 0.5, 1.5)
			player.camera.look_at(pot_body.global_position)
			player._update_focus()
			_expect(player._focus == pot_body,
				"aiming at the pot focuses the pot, not the bench (focus=%s)" % player._focus)
		var wide: AABB = player._collider_box(pile)
		player.global_position = pile.global_position + Vector3(1.6, -0.455, 0.0)
		player.camera.look_at(pile.global_position + Vector3(wide.size.x * 3.0, 0.0, 0.0))
		player._update_focus()
		_expect(player._focus != pile,
			"a sight line one collider-width aside misses the pile")
		var mortar_body: Node = get_tree().get_first_node_in_group("alchemy_mortar")
		if mortar_body != null:
			var bhost: Node3D = mortar_body.get("_host")
			if bhost != null:
				# his own shape from the scene is taken over untouched: whatever size
				# he drew is the hit area, so the code must not have replaced it
				_expect(mortar_body.get_node_or_null("CollisionShape3D") != null,
					"the bowl body uses the box he drew in the scene")
			player.global_position = mortar_body.global_position + Vector3(-1.0, 0.4, 1.0)
			player.camera.look_at(mortar_body.global_position)
			player._update_focus()
			_expect(player._focus == mortar_body,
				"aiming at the bowl focuses the bowl (focus=%s)" % player._focus)
		var rack: Node = get_tree().get_first_node_in_group("alchemy_flask")
		if rack != null:
			player.global_position = rack.global_position + Vector3(0.0, 0.3, 1.4)
			player.camera.look_at(rack.global_position)
			player._update_focus()
			_expect(player._focus == rack,
				"aiming at the rack focuses it (focus=%s)" % player._focus)
	# --- the pot never whitens itself: the wash stays off, chains included ---
	var pot_body: Node = get_tree().get_first_node_in_group("alchemy_pot")
	if pot_body != null and bench._pot != null:
		pot_body.set_highlight(true)
		var meshes_lit := 0
		for c in bench._pot.get_children():
			if c is MeshInstance3D and c.material_overlay != null:
				meshes_lit += 1
		_expect(meshes_lit == 0, "the whole cauldron stays matte, chains included (%d lit)" % meshes_lit)
		_expect(bench._liquid == null or bench._liquid.material_overlay == null,
			"the brew inside stays matte too")
		pot_body.set_highlight(false)
	# --- a see-through pile gets the strong wash, an opaque one the faint wash ---
	var ven: Node = null
	var pol: Node = null
	for p in get_tree().get_nodes_in_group("alchemy_props"):
		if str(p.get("ingredient_id")) == "venom":
			ven = p
		elif str(p.get("ingredient_id")) == "pollen":
			pol = p
	if ven != null and pol != null:
		ven.set_highlight(true)
		pol.set_highlight(true)
		var vm: StandardMaterial3D = (ven.get_node("Model/MeshInstance3D") as MeshInstance3D).material_overlay
		var pm: StandardMaterial3D = (pol.get_node("Model/MeshInstance3D") as MeshInstance3D).material_overlay
		_expect(vm != null and pm != null and vm.albedo_color.a > pm.albedo_color.a,
			"the venom glass whitens through the glass (%.2f > %.2f)"
			% [vm.albedo_color.a if vm != null else 0.0, pm.albedo_color.a if pm != null else 0.0])
		ven.set_highlight(false)
		pol.set_highlight(false)
	# --- the hourglass answers the crosshair, and the eye sits where the scene put it ---
	var hg_body: Node = get_tree().get_first_node_in_group("alchemy_hourglass")
	_expect(hg_body != null, "the hourglass got a hit body")
	if hg_body != null:
		player.global_position = hg_body.global_position + Vector3(0.0, 0.35, 1.2)
		player.camera.look_at(hg_body.global_position)
		player._update_focus()
		_expect(player._focus == hg_body,
			"aiming at the hourglass focuses it (focus=%s)" % player._focus)
		_expect(str(hg_body.get_prompt()).contains("E")
			or str(hg_body.get_prompt()).contains("идут"),
			"the hourglass explains itself: %s" % hg_body.get_prompt())
	_expect(absf(player.camera.position.y - player._cam_base_y) < 0.08,
		"the camera bobs around the height set in the scene (%.3f vs %.3f)"
		% [player.camera.position.y, player._cam_base_y])
	var held: Node = player._authored_prop_model("acorn")
	_expect(held != null and held.get_child_count() > 0, "the hand shows the shelf model itself")

	# --- the ingredient piles are plain scene nodes too: rename, delete, copy ---
	var proot: Node = bench.props_root
	var n0 := proot.get_child_count()
	_expect(not proot.get_children().any(func(c) -> bool: return str(c.name).begins_with("@")),
		"nothing on the shelf is left auto-named")
	var want: Array = []
	for ing in gd.forage_ingredients():
		want.append(str(ing.get("id", "")))
	var ids := []
	for c in proot.get_children():
		var id := str(c.get("ingredient_id"))
		if id != "":
			ids.append(id)
	_expect(want.all(func(x) -> bool: return x in ids), "every forage item has a prop")
	var gone: Node = null
	for c in proot.get_children():
		if str(c.get("ingredient_id")) == want[0]:
			gone = c
			break
	proot.remove_child(gone)
	bench._sync_props()
	var ids2 := []
	for c in proot.get_children():
		var id2 := str(c.get("ingredient_id"))
		if id2 != "":
			ids2.append(id2)
	_expect(want.all(func(x) -> bool: return x in ids2),
		"a deleted prop is replaced, so its potion stays craftable")
	_expect(proot.get_child_count() == n0, "the replacement keeps the shelf the same size")
	for c in proot.get_children():
		if str(c.get("ingredient_id")) == want[0] and c != gone:
			proot.remove_child(c)
			break
	proot.add_child(gone)
	_expect(proot.get_child_count() == n0, "the shelf goes back as it was")

	# --- the hourglass itself: real models, timed run, one flip at a time ---
	var hg: Node = bench._hg
	_expect(hg != null, "the bench carries an hourglass")
	_expect(ResourceLoader.exists("res://assets/models/chesi.glb")
		and ResourceLoader.exists("res://assets/models/pesok.glb"),
		"frame and sand models imported")
	_expect(hg._sand_mat != null and str(hg._sand_mat.shader.get_code()).contains("discard"),
		"sand is clipped by a shader instead of scaled")
	_expect(str(hg._sand_mat.shader.get_code()).contains("VERTEX.y"),
		"sand is clipped in model space, so it never silently vanishes")
	var stale := 0
	for mi in hg.find_children("*", "MeshInstance3D", true, false):
		if str(hg.get_path_to(mi)).contains("Sand") and mi.material_override != hg._sand_mat:
			stale += 1
	_expect(stale == 0, "every sand mesh shares one clip (%d stale)" % stale)
	var label_was := GameState.ui_open
	GameState.ui_open = false
	hg._process(0.016)
	_expect(not hg._label.visible, "the countdown readout is hidden until F1 opens")
	GameState.ui_open = true
	hg._process(0.016)
	_expect(hg._label.visible, "F1 shows the countdown readout")
	GameState.ui_open = label_was
	hg._process(0.016)
	bench.bench_reset()
	GameState.clear_carry()
	bench.bench_add_water()
	bench.bench_add_ingredient("acorn")
	bench.bench_set_pot(true)
	bench.bench_set_fire(true)
	var fired := [0]
	hg.turn_finished.connect(func() -> void: fired[0] += 1)
	var secs: float = hg.run_seconds
	_expect(absf(secs - float(gd.al("turn_seconds", 0.0))) < 0.001 and secs > 0.0,
		"hourglass run time comes from alchemy.json (%.1fs)" % secs)
	bench.bench_turn()
	_expect(int(bench.debug_state().get("done", -1)) == 1, "bench_turn counts a turn at once")
	GameState.set_busy(false)
	hg_body.set_highlight(true)
	_expect(hg.sand.material_overlay != null, "an idle glass glows under the crosshair")
	_expect(hg_body.key_action(KEY_H), "H flips the hourglass")
	_expect(hg.sand.material_overlay == null, "the wash clears the moment the sand starts")
	_expect(int(bench.debug_state().get("done", -1)) == 1, "a flip counts only when the sand lands")
	_expect(hg.running, "the hourglass is counting")
	hg_body.set_highlight(true)
	_expect(hg.sand.material_overlay == null, "a running glass does not glow")
	_expect(not hg.flip(), "it cannot be flipped again mid-run")
	hg._process(secs + 0.1)
	_expect(fired[0] == 2 and int(bench.debug_state().get("done", -1)) == 1,
		"the sand lands; a finished potion adds nothing")
	hg_body.set_highlight(true)
	_expect(hg.sand.material_overlay != null, "once the sand lands it can glow again")
	hg_body.set_highlight(false)
	hg.spin()
	_expect(fired[0] == 2 and not hg.running, "a spin without the sand adds no turn")
	# the glass turns about its own middle, not the node origin: the model stays put
	await get_tree().create_timer(0.6).timeout
	var pv0: Vector3 = hg._glass.global_transform * hg._pivot
	var mid0: Vector3 = PropFit.aabb_of(hg).get_center()
	hg.spin()
	await get_tree().create_timer(0.6).timeout
	var pv1: Vector3 = hg._glass.global_transform * hg._pivot
	var mid1: Vector3 = PropFit.aabb_of(hg).get_center()
	_expect(pv1.distance_to(pv0) < 0.01,
		"the measured middle of the glass stays put (%.3f m)" % pv1.distance_to(pv0))
	_expect(mid0.distance_to(mid1) < 0.05,
		"a whole turn keeps the model in place (drifted %.3f m)" % mid0.distance_to(mid1))
	GameState.set_busy(false)
	bench.bench_reset()
	# --- the glass works on an empty pot: it flips, the sand runs, nothing counts ---
	var turns_before: int = hg.flips
	var dir_before: float = hg._dir
	_expect(bench.key_action(KEY_H), "H turns the glass even with an empty pot")
	_expect(hg.running, "and the sand starts running")
	_expect(hg._dir != dir_before and float(hg._sand_mat.get_shader_parameter("u_progress")) < 0.001,
		"the pour starts at the top of the bulb the turn lifts up")
	hg._process(secs * 0.5)
	var mid: float = float(hg._sand_mat.get_shader_parameter("u_progress"))
	_expect(mid > 0.2 and mid < 0.9, "an idle flip still pours sand (%.2f midway)" % mid)
	hg._process(secs * 0.5 + 0.1)
	_expect(absf(float(hg._sand_mat.get_shader_parameter("u_progress")) - 1.0) < 0.001,
		"and the sand lands at the bottom")
	_expect(int(bench.debug_state().get("done", -1)) == 0, "an idle run counts no brew turn")
	_expect(hg.flips > turns_before, "the glass really turned")
	bench.bench_reset()

	# --- whole ingredients refuse the pot: grind first, venom excepted ---
	GameState.clear_carry()
	bench.bench_reset()
	bench.bench_add_water()
	GameState.set_carry("ing", "acorn", 0.0, 0, false)
	GameState.set_busy(false)
	bench.interact(null)
	_expect((bench.debug_state().get("combo") as Array).is_empty(),
		"an unground handful refuses the pot")
	_expect(GameState.carry == "ing" and str(GameState.carry_style) == "acorn",
		"and stays in the hands")
	GameState.set_carry("ing", "venom", 0.0, 0, false)
	GameState.set_busy(false)
	bench.interact(null)
	_expect((bench.debug_state().get("combo") as Array).has("venom"),
		"venom goes in whole")

	# --- boiling is visible: steam and flame exist even in an authored bench ---
	bench.bench_reset()
	bench.bench_add_water()
	_expect(bench._steam != null and bench._flames != null,
		"an authored bench still gets steam and flame")
	bench.bench_set_pot(true)
	bench.bench_set_fire(true)
	bench._process(0.016)
	_expect(bench._boiling(), "water on the fire boils before any ingredient")
	_expect(bench._steam.emitting and bench._flames.emitting,
		"steam and flame emit while it boils")
	bench.bench_set_fire(false)
	bench._process(0.016)
	_expect(not bench._steam.emitting and not bench._flames.emitting,
		"dousing the fire stops both")
	_expect(bench._steam.get_parent() == bench._pot, "steam travels with the pot")

	# --- ignition burst, bubbling, and the kettle leans on its nose to drain ---
	_expect(bench._bubbles != null and bench._spark != null and bench._smoke != null,
		"boil bubbles and fire bursts exist")
	bench.bench_set_fire(true)
	_expect(bench._spark.visible, "lighting the fire throws a spark burst")
	bench.bench_set_pot(true)
	bench._process(0.016)
	_expect(bench._bubbles.emitting, "the surface bubbles while it boils")
	bench.bench_set_fire(false)
	_expect(bench._smoke.visible, "dousing throws a smoke puff")
	bench.bench_reset()
	bench.bench_add_water()
	bench.bench_add_ingredient("pollen")
	bench._pour_start(0)
	await get_tree().create_timer(0.4).timeout
	_expect(bench._tilt_deg < -30.0,
		"the kettle leans on its nose while draining (%.0f deg)" % bench._tilt_deg)
	_expect(bench._stream.visible, "the stream runs from the nose")
	bench._pour_finish()
	await get_tree().create_timer(0.4).timeout
	_expect(absf(bench._tilt_deg) < 0.5, "and stands back up afterwards")

	# --- the hand gets its lead-in: the brew waits for the flask to stand ---
	bench.bench_reset()
	bench.bench_add_water()
	bench.bench_add_ingredient("pollen")
	bench.anim_enabled = true
	bench._pour_start(0)
	var lead := float(gd.al("hand_lead", 0.8))
	await get_tree().create_timer(lead * 0.5).timeout
	_expect(absf(bench._tilt_deg) < 0.5 and not bench._stream.visible,
		"nothing pours while the hand still carries the flask (lead %.2fs)" % lead)
	await get_tree().create_timer(lead * 0.5 + 0.4).timeout
	_expect(bench._tilt_deg < -30.0 and bench._stream.visible,
		"the kettle leans and the stream runs once the flask stands")
	bench.anim_enabled = false
	bench._pour_finish()
	bench.bench_reset()

	# --- the pour turns the body to the kettle, not to some absolute yaw ---
	bench.bench_reset()
	bench.bench_add_water()
	bench.bench_add_ingredient("pollen")
	var pl := get_tree().get_first_node_in_group("player") as Node3D
	var head_cam := pl.get_node("Head/Camera3D") as Node3D
	var pot := bench._pot as Node3D
	pl.rotation.y = 2.6
	bench.anim_enabled = false
	bench._pour_start(0)
	var to_pot := pot.global_position - head_cam.global_position
	var want_yaw := atan2(-to_pot.x, -to_pot.z)
	_expect(absf(angle_difference(pl.rotation.y, want_yaw)) < 0.02,
		"the pour turns the body toward the kettle (%.2f vs %.2f)" % [pl.rotation.y, want_yaw])
	bench._pour_finish()
	bench.bench_reset()

	# --- a hand pour takes the flask right away: nothing goes back on the shelf ---
	bench.bench_reset()
	bench.bench_add_water()
	bench.bench_add_ingredient("pollen")
	bench.anim_enabled = true
	bench._pour_start(0)
	bench._finish_drain()
	bench.anim_enabled = false
	_expect(bench.flask_full_count() == 0,
		"a hand pour leaves no filled flask on the rack")
	_expect(bench.flask_potion_at(0) == "", "the rack slot stays bare")
	bench.bench_reset()

	# --- the clock waits for the hand: nothing flips on its own ---
	bench.bench_reset()
	bench.bench_add_water()
	bench.bench_add_ingredient("acorn")
	bench.bench_set_fire(true)
	bench.bench_set_pot(true)
	bench.anim_enabled = true
	bench._process(0.016)
	_expect(not bench._hg.running, "boiling alone does not start the clock")
	bench.anim_enabled = false
	bench._hg.stop()
	bench.bench_reset()
	bench.bench_add_water()
	bench.bench_set_fire(true)
	bench.bench_set_pot(true)
	bench.bench_add_ingredient("acorn")
	_expect(bench._evap != null and bench._evap.visible,
		"dumping into a boiling pot throws an evaporation puff")
	bench.bench_reset()

	# --- every potion in the tree crafts end to end, hourglass turns included ---
	var crafted := 0
	var total: int = gd.alchemy_recipes().size()
	for r in gd.alchemy_recipes():
		var combo: Array = r.get("combo", [])
		GameState.clear_carry()
		bench.bench_reset()
		bench.bench_add_water()
		for id in combo:
			bench.bench_add_ingredient(id)
			var need_turns: int = int(bench.debug_state().get("need", 0))
			if need_turns > 0:
				bench.bench_set_pot(true)
				bench.bench_set_fire(true)
				for k in need_turns:
					bench.bench_turn()
		bench.bench_drain()
		var res: BrewLogic.BrewResult = bench.last_result()
		if res != null and res.matched and str(res.product_id) == str(r.get("id")):
			crafted += 1
	_expect(crafted == total, "all %d potions craft with their turns (%d)" % [total, crafted])

	# --- the water disc stays inside the kettle, under the rim ---
	var kb: AABB = bench._kettle_bb()
	var wb: AABB = PropFit.aabb_of(bench._liquid)
	_expect(wb.end.y <= kb.end.y and minf(wb.size.x, wb.size.z) <= minf(kb.size.x, kb.size.z),
		"the level disc fits inside the kettle under its rim")

	# --- one slot per glass: a duplicate mesh in the rack GLB is not a flask ---
	var slots: Array = bench._collect_flasks()
	var close := 0
	for i in slots.size():
		for j in range(i + 1, slots.size()):
			if PropFit.aabb_of(slots[i]).get_center().distance_to(
					PropFit.aabb_of(slots[j]).get_center()) < 0.02:
				close += 1
	_expect(close == 0, "no two flask slots sit in the same place (%d)" % close)
	_expect(bench._flask_fills.size() == bench._flask_mats.size(),
		"every glass owns one fill column")

	# --- a filled glass is taken off the rack and is free for the next brew ---
	var full_i: int = bench._flask_used.find(true)
	_expect(full_i >= 0, "brewing left a filled glass on the rack")
	if full_i >= 0:
		var pid: String = bench.flask_potion_at(full_i)
		_expect(pid != "", "the glass knows which potion stands in it (%s)" % pid)
		var bag_before := int(GameState.inventory.get(pid, 0))
		GameState.clear_carry()
		bench.flask_take(full_i)
		_expect(bench.flask_free_at(full_i) == 1 and bench.flask_potion_at(full_i) == "",
			"taking the potion frees the glass")
		_expect(int(GameState.inventory.get(pid, 0)) == bag_before,
			"taking it does not put the potion in the bag a second time")
	# the rack as one box (how the scene ships it): with nothing in the pot to
	# pour, E there takes the filled glass instead of saying the pot is empty
	if bench.flask_total() > 0:
		bench._flask_used[0] = true
		bench._flask_potion[0] = "chimera"
		_expect(not bench.drain_ready(), "the pot holds nothing to pour")
		var full0: int = bench.flask_full_count()
		bench.flask_use_near(Vector3.ZERO)
		_expect(bench.flask_full_count() == full0 - 1 and bench.flask_free_at(0) == 1,
			"with nothing to pour, E on the rack takes a potion off it")

	# --- herb piles grow back only from goods carted in (auction lots) ---
	var herb: Node = get_tree().get_first_node_in_group("alchemy_props")
	if herb != null:
		var left0: int = herb.take_left()
		herb.add_supply(3)
		_expect(herb.is_in_group("supply") and str(herb.supply_item) == str(herb.ingredient_id)
			and int(herb.take_left()) == left0 + 3, "an ingredient lot lands on its own pile")
	bench.bench_reset()

	# --- shelves open empty; the framed bag cell goes down with E ---
	GameState.clear_carry()
	GameState.set_busy(false)
	for id in GameState.inventory.keys():
		GameState.remove_item(str(id), int(GameState.inventory.get(id, 0)))
	var grid: Node = get_tree().get_first_node_in_group("inventory_grid")
	_expect(grid != null, "the corner inventory owns the framed cell")
	var acorn_pile: Node = null
	for p in get_tree().get_nodes_in_group("alchemy_props"):
		if str(p.ingredient_id) == "acorn":
			acorn_pile = p
			break
	_expect(acorn_pile != null, "the acorn pile stands on the bench")
	if grid != null and acorn_pile != null:
		GameState.add_item("acorn", 1)
		grid.selected = 0
		_expect(str(grid.selected_item()) == "acorn", "the framed cell holds the acorn")
		var a0: int = acorn_pile.take_left()
		_expect(str(acorn_pile.get_prompt()).contains("Положить"),
			"with the acorn framed the shelf offers to take it (%s)" % acorn_pile.get_prompt())
		acorn_pile.interact(null)
		_expect(int(acorn_pile.take_left()) == a0 + 1 and not GameState.has_item("acorn"),
			"E on the shelf puts the framed acorn down")

	# --- U at the pot: the water look and where the drain clip starts ---
	var pour0: Vector3 = bench.pour_offset
	var col0: Color = bench.water_color
	var flask_node := pl.get_node_or_null("FlaskPour") as Node3D
	var flask_place := flask_node.position if flask_node != null else Vector3.ZERO
	_expect(bench.key_action(KEY_U) and bench._tune_on and bench._tune_panel.visible,
		"U opens the pot tuner")
	var r0: float = bench.water_color.r
	bench.tune_key(KEY_RIGHT, false)
	_expect(absf(bench.water_color.r - (r0 + 0.01)) < 0.0005
		and absf(bench._liquid_mat.albedo_color.r - bench.water_color.r) < 0.0005
		and bench._liquid.visible,
		"←/→ repaints the pot water live (R %.2f)" % bench.water_color.r)
	bench.tune_key(KEY_BRACKETLEFT, false)
	_expect(bench.water_color.a < col0.a
		and bench._liquid_mat.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA,
		"a see-through pot disc on [ (A %.2f)" % bench.water_color.a)
	bench.tune_key(KEY_BACKSPACE, false)
	_expect(bench.water_color.is_equal_approx(col0), "Backspace restores the water colour")
	bench.tune_key(KEY_TAB, false)
	_expect(bench._tune_page == bench.TUNE_POUR, "Tab opens the drain start page")
	bench.tune_key(KEY_RIGHT, false)
	var off_now: Vector3 = pl.get("flask_pour_offset")
	_expect(absf(bench.pour_offset.x - (pour0.x + 0.001)) < 0.0001
		and absf(off_now.x - bench.pour_offset.x) < 0.0001,
		"←/→ moves the drain start sideways (X %.3f)" % bench.pour_offset.x)
	bench.tune_key(KEY_UP, true)
	_expect(absf(bench.pour_offset.y - (pour0.y + 0.01)) < 0.0001,
		"Shift+↑ lifts the drain start by 1 cm")
	_expect(flask_node != null and flask_node.visible,
		"the start of the clip is held over the pot while tuning")
	await get_tree().process_frame
	_expect(flask_node != null
		and flask_node.position.distance_to(flask_place + bench.pour_offset) < 0.002,
		"the first frame of the clip stands at the tuned offset (%s)"
			% str(flask_node.position - flask_place if flask_node != null else Vector3.ZERO))
	bench.tune_key(KEY_ENTER, false)
	_expect(FileAccess.file_exists(tune_path), "Enter writes the pot cfg")
	bench.key_action(KEY_U)
	_expect(not bench._tune_on and not bench._tune_panel.visible
		and (flask_node == null or not flask_node.visible),
		"U closes the tuner and the preview flask leaves")
	bench.pour_offset = pour0
	bench.water_color = col0
	pl.call("set_flask_offset", pour0)
	DirAccess.remove_absolute(tune_path)
	_restore_tune_cfg(tune_path, tune_bytes, tune_had)


func _restore_tune_cfg(tune_path: String, tune_bytes: PackedByteArray, tune_had: bool) -> void:
	if tune_had:
		var f := FileAccess.open(tune_path, FileAccess.WRITE)
		if f != null:
			f.store_buffer(tune_bytes)
			f.close()


func _sorted_key(combo: Array) -> String:
	var c := combo.duplicate()
	c.sort()
	return ",".join(c)


func _expect(cond: bool, label: String) -> void:
	checks += 1
	if not cond:
		fails += 1
	print(("  ok   " if cond else "  FAIL ") + label)
