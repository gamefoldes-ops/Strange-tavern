extends Node
## Layout guard for the packaged main.tscn: one instance per zone, every
## interaction group still reachable, and the keg actually aimable from the
## bartender's spot behind the counter.
## Run: Godot --headless --quit-after 600 --path . res://tests/test_layout.tscn

var checks := 0
var fails := 0

## A dependency that fails to parse makes every `if node != null:` block skip, so
## a GREEN run with fewer checks than this is evaporated coverage, not luck.
## Bump only when checks are deliberately added or removed.
const EXPECT_CHECKS := 39


func _ready() -> void:
	var scene: PackedScene = load("res://scenes/main.tscn")
	var main := scene.instantiate() if scene != null else null
	checks += 1; fails += _expect(main != null, "main.tscn instantiates")
	if main == null:
		_done()
		return
	add_child(main)
	await get_tree().physics_frame
	await get_tree().physics_frame

	# --- one node per zone, nothing left lying flat on the level root ---
	for zone in ["World", "BeerStation", "SaleArea", "Guests", "UI", "Player"]:
		checks += 1; fails += _expect(main.get_node_or_null(zone) != null, "Main/%s instanced" % zone)
	for stray in ["Spawner", "Table_hall", "Table_corner", "MugTray", "KegRack", "Register",
			"Well", "BeerBarrel1", "HUD", "CheatPanel"]:
		checks += 1; fails += _expect(main.get_node_or_null(stray) == null,
			"%s is packaged inside its zone scene, not flat in main" % stray)

	# --- every system still finds its nodes through groups ---
	# The brewery props are authored by hand in the editor, and props get deleted
	# while the level is shaped: the repeatable ones are a MINIMUM, however many
	# stand in the level is how many the game runs on. Singletons stay exact.
	var want := {
		"keg_rack": 1, "beer_kettle": 1, "yeast_bin": 1,
		"spawner": 1, "tables": 2, "mug_tray": 1,
		"alchemy_table": 1, "cheat_panel": 1, "player": 1,
	}
	var at_least := {"ferment_barrels": 1, "malt_sack": 1}
	for g in want:
		var n := get_tree().get_nodes_in_group(g).size()
		checks += 1; fails += _expect(n == int(want[g]), "group %s: %d (want %d)" % [g, n, want[g]])
	for g in at_least:
		var n := get_tree().get_nodes_in_group(g).size()
		checks += 1; fails += _expect(n >= int(at_least[g]),
			"group %s: %d (want >=%d, count follows the scene)" % [g, n, at_least[g]])

	# --- the sale zone kept the layout the flat nodes had. The whole zone is an
	# instance the designer slides around the level by hand, so every coordinate
	# below is measured from the zone root, never from world zero.
	var off := (main.get_node_or_null("SaleArea") as Node3D).global_position \
		if main.get_node_or_null("SaleArea") != null else Vector3.ZERO
	var rack: Node = get_tree().get_first_node_in_group("keg_rack")
	var reg: Node = main.get_node_or_null("SaleArea/Register")
	checks += 1; fails += _expect(rack != null \
		and rack.global_position.distance_to(Vector3(-1.5, 0, -6.6) + off) < 0.02,
		"rack behind the counter (%s)" % [rack.global_position] if rack != null else "no rack")
	checks += 1; fails += _expect(reg != null \
		and reg.global_position.distance_to(Vector3(-1.5, 0, -5) + off) < 0.02,
		"counter (%s)" % [reg.global_position] if reg != null else "no register")
	checks += 1; fails += _expect(rack != null and not rack._wood.visible, "rack woodwork still hidden")
	if rack == null or reg == null:
		_done()
		return
	# the bartender stands between the counter's back face and the rack's front edge
	var room := absf((reg.global_position.z - 0.4) - (rack.global_position.z + 0.25))
	checks += 1; fails += _expect(room > 0.6, "%.2f m of standing room behind the counter" % room)

	# --- can the player actually hit the keg with the 2.2 m interact ray? ---
	checks += 1; fails += _expect(rack.cheat_place("lager", GameData.bp("wort_quality_good", 0.9), 0),
		"a keg fills a slot")
	var keg: Node = rack.placed_kegs()[0] if not rack.placed_kegs().is_empty() else null
	checks += 1; fails += _expect(keg != null, "the placed keg is counted")
	if keg == null:
		_done()
		return
	var eyes := Vector3(-1.5, 1.6, -5.6) + off
	var hit := _ray(main, eyes, keg.global_position)
	checks += 1; fails += _expect(hit != null and hit == keg,
		"aiming from (-1.5, 1.6, -5.6) hits the keg, not the counter (%s)" % str(_name_of(hit)))
	var reach: float = load("res://scripts/player.gd").INTERACT_RANGE
	checks += 1; fails += _expect(eyes.distance_to(keg.global_position) < reach,
		"the keg is inside the %.1f m interact range" % reach)
	# the mug stack must be aimable too — wherever the designer parked its shelf,
	# so aim off the authored node instead of a remembered world coordinate
	var shelf: Node3D = rack.mug_shelf
	checks += 1; fails += _expect(shelf != null, "the rack has an authored MugShelf to move around")
	var mug_spot := shelf.global_position if shelf != null else Vector3(-2.25, 1.12, -6.58) + off
	var hit2 := _ray(main, mug_spot + Vector3(0.3, 0.6, 0.9), mug_spot)
	checks += 1; fails += _expect(hit2 != null and (hit2 == rack or hit2 == keg),
		"the mug shelf answers as the rack (%s)" % str(_name_of(hit2)))
	# the register answers from where the queue actually starts: the spawner
	# derives queue_start from the counter, so a dragged zone stays honest
	var spawner: Node = get_tree().get_first_node_in_group("spawner")
	var qs: Vector3 = spawner.queue_start if spawner != null else Vector3(-1.5, 0, -3.5) + off
	var hit3 := _ray(main, Vector3(qs.x, 1.6, qs.z), Vector3(qs.x, 0.9, qs.z - 1.2))
	checks += 1; fails += _expect(hit3 != null and hit3 == reg,
		"the register is reachable from the queue (%s)" % str(_name_of(hit3)))

	_done()


func _name_of(n: Node) -> String:
	return n.name if n != null else "nothing"


func _ray(main: Node, from: Vector3, to: Vector3) -> Node:
	var q := PhysicsRayQueryParameters3D.create(from, to)
	q.exclude = [main.get_node("Player").get_rid()]
	var hit: Dictionary = main.get_world_3d().direct_space_state.intersect_ray(q)
	return hit.get("collider") as Node


func _done() -> void:
	var shrunk := checks != EXPECT_CHECKS
	if shrunk:
		print("  FAIL coverage: %d checks ran, %d expected — some script failed to parse" %
				[checks, EXPECT_CHECKS])
	print("LAYOUT TESTS: %d/%d passed" % [checks - fails, checks])
	get_tree().quit(1 if fails > 0 or shrunk else 0)


func _expect(cond: bool, label: String) -> int:
	print(("  ok   " if cond else "  FAIL ") + label)
	return 0 if cond else 1
