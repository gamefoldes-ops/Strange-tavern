extends Node
## Standalone check for the keg -> mug -> sale loop, built in code so it does not
## depend on main.tscn (or on whatever else is mid-edit right now).
##   rack (empty hands) -> mug;  rack (keg) -> placed keg;  keg (mug) -> animated
##   pour;  register (full mug + waiting guest) -> coins.
## Run: Godot --headless --path . res://tests/test_keg.tscn

const POUR_GUARD := 400

var checks := 0
var fails := 0

## A dependency that fails to parse makes every `if node != null:` block skip, so
## a GREEN run with fewer checks than this is evaporated coverage, not luck.
## Bump only when checks are deliberately added or removed.
const EXPECT_CHECKS := 76


func _ready() -> void:
	var rack := _instance("res://scenes/beer/keg_rack.tscn", Vector3(0, 0, 0))
	var reg := _instance("res://scenes/register.tscn", Vector3(0, 0, 1.6))
	var player := _instance("res://scenes/player.tscn", Vector3(0, 1.0, 3.0))
	await get_tree().physics_frame
	checks += 1; fails += _expect(rack != null, "rack present")
	checks += 1; fails += _expect(reg != null, "register present")
	if rack == null or reg == null:
		_done()
		return

	var kegs_q := maxi(1, int(GameData.bp("keg_servings", 6.0)))
	var good_q := GameData.bp("wort_quality_good", 0.9)
	var bad_q := GameData.bp("wort_quality_bad", 0.4)

	# --- the rack is built and hidden, the slots are open ---
	checks += 1; fails += _expect(rack._kegs.size() == rack.slots, "rack built %d slots" % rack.slots)
	checks += 1; fails += _expect(not rack._wood.visible, "rack woodwork hidden (show_rack off)")
	var keg: Node = rack.free_slot()
	checks += 1; fails += _expect(keg != null and not keg.visible, "slot empty and non-colliding")
	checks += 1; fails += _expect(keg != null and keg._body != null, "keg model found")
	checks += 1; fails += _expect(keg != null and keg._tap != null, "keg tap mesh found")
	if keg == null:
		_done()
		return
	# the grid may be lifted/lowered as a whole with the T tuner's row_offset,
	# so the contract is "shelf_y above that offset", not a world height
	checks += 1; fails += _expect(absf(keg.position.y - (rack.row_offset.y + rack.shelf_y)) < 0.05,
		"keg sits on the shelf height")
	checks += 1; fails += _expect(rack.get_node_or_null("MugShelf") == null and rack._mug_stack.is_empty(),
		"no placeholder plank hangs above the rack")
	checks += 1; fails += _expect(rack.get_node_or_null("AimBox") is CollisionShape3D,
		"one aim box covers the grid instead of board-sized phantoms")

	# --- the rack holds 12 kegs in a 4×3 grid, spacing tunable live ---
	checks += 1; fails += _expect(rack.slots == 12 and rack.per_row == 4, "the rack is a 4×3 grid of 12")
	var k0: Node3D = rack._kegs[0]
	var k1: Node3D = rack._kegs[1]
	var k4: Node3D = rack._kegs[4]
	var k8: Node3D = rack._kegs[8]
	var d_col: Vector3 = k1.position - k0.position
	checks += 1; fails += _expect(absf(d_col.x - rack.slot_step) < 0.0005 and absf(d_col.y) < 0.0005,
		"neighbours in a row sit slot_step apart (%.2f)" % d_col.x)
	checks += 1; fails += _expect(absf(k4.position.x - k0.position.x) < 0.0005
		and absf((k4.position - k0.position).y - rack.row_step) < 0.0005,
		"the next row sits straight above, row_step up (%.2f)" % (k4.position.y - k0.position.y))
	checks += 1; fails += _expect(absf(k8.position.y - k4.position.y - rack.row_step) < 0.0005
		and absf(k8.position.x - k0.position.x) < 0.0005,
		"the third row keeps the same vertical gap")

	# --- the row is code-placed, so it is tuned live instead (aim, press T) ---
	var row_keg: Node3D = rack._kegs[0]
	var rk_x: float = row_keg.position.x
	var rk_yaw: float = rack.row_yaw
	var rk_step: float = rack.slot_step
	var rk_row: float = rack.row_step
	rack.tune_begin()
	rack.tune_key(KEY_RIGHT, false)
	checks += 1; fails += _expect(absf(row_keg.position.x - (rk_x + 0.01)) < 0.0005,
		"the row tuner slides the kegs: x %.2f -> %.2f" % [rk_x, row_keg.position.x])
	rack.tune_key(KEY_LEFT, true)
	checks += 1; fails += _expect(absf(rack.row_yaw - (rk_yaw + 0.10)) < 0.0005,
		"Shift+arrow turns the row: yaw %.2f" % rack.row_yaw)
	var k0_x: float = rack._kegs[0].position.x
	rack.tune_key(KEY_PAGEUP, true)
	checks += 1; fails += _expect(absf(rack.slot_step - (rk_step + 0.01)) < 0.0005,
		"Shift+PgUp widens the gap between kegs by a small step: %.3f" % rack.slot_step)
	checks += 1; fails += _expect(absf(rack._kegs[0].position.x - k0_x) < 0.0005
		and absf(Vector2(rack._kegs[1].position.x - rack._kegs[0].position.x,
			rack._kegs[1].position.z - rack._kegs[0].position.z).length() - rack.slot_step) < 0.0005,
		"the first keg stays put while the others move away from it")
	rack.tune_key(KEY_UP, true)
	checks += 1; fails += _expect(absf(rack.row_step - (rk_row + 0.01)) < 0.0005
		and absf(rack._kegs[4].position.y - rack._kegs[0].position.y - rack.row_step) < 0.0005,
		"Shift+Up widens the gap between rows by a small step: %.3f" % rack.row_step)
	rack.tune_key(KEY_BACKSPACE, false)
	checks += 1; fails += _expect(absf(row_keg.position.x - rk_x) < 0.0005
		and absf(rack.row_yaw - rk_yaw) < 0.0005 and absf(rack.slot_step - rk_step) < 0.0005
		and absf(rack.row_step - rk_row) < 0.0005,
		"Backspace puts the grid back as it was")
	rack.tune_end(false)
	checks += 1; fails += _expect(not rack._tune_on and not rack._tune_panel.visible,
		"the row tuner closes with no panel")

	# --- mug from the stack ---
	GameState.clear_carry()
	rack.interact(null)
	checks += 1; fails += _expect(GameState.carry == "mug", "empty hands take a mug")
	checks += 1; fails += _expect(player != null and player._prop_mug.visible, "the hand shows the mug")
	keg.interact(null)
	checks += 1; fails += _expect(GameState.carry == "mug" and not keg.is_pouring(), "an empty keg refuses")

	# --- a keg carried in hands goes onto the rack ---
	GameState.set_carry("keg", "lager", good_q, kegs_q)
	checks += 1; fails += _expect("keg" in _heavy(), "a keg is heavy (slows the walk)")
	rack.interact(null)
	checks += 1; fails += _expect(GameState.carry == "", "the keg leaves the hands")
	checks += 1; fails += _expect(keg.visible and int(keg.servings_left) == kegs_q, "keg placed, %d mugs" % kegs_q)
	checks += 1; fails += _expect(int(rack.servings()) == kegs_q, "rack counts servings")
	checks += 1; fails += _expect(_collider_active(keg), "placed keg is raycastable")
	checks += 1; fails += _expect(keg.good(), "a good batch reads good in the keg")

	# --- the keg goes into the slot under the crosshair, not the first free one ---
	var slot5: Node3D = rack._kegs[5]
	GameState.set_carry("keg", "lager", good_q, kegs_q)
	player._aim_point = slot5.global_position
	rack.interact(player)
	checks += 1; fails += _expect(GameState.carry == "" and int(slot5.servings_left) == kegs_q,
		"the keg lands in the aimed slot (№6)")
	slot5.interact(null)
	checks += 1; fails += _expect(GameState.carry == "keg" and int(slot5.servings_left) == 0,
		"empty hands lift that keg back out")
	GameState.clear_carry()

	# --- each beer tints its keg a little: dark ale darker, honey warmer ---
	keg.fill("lager", good_q, kegs_q)
	var lager_col: Color = keg._keg_mat.albedo_color
	keg.fill("dark_ale", good_q, kegs_q)
	var dark_col: Color = keg._keg_mat.albedo_color
	checks += 1; fails += _expect(dark_col.r < lager_col.r and dark_col.g < lager_col.g,
		"a dark-ale keg reads darker than a lager one")
	keg.fill("honey_brew", good_q, kegs_q)
	var honey_col: Color = keg._keg_mat.albedo_color
	checks += 1; fails += _expect(honey_col.g > dark_col.g and honey_col.b > dark_col.b,
		"a honey keg stays lighter and warmer than dark ale")
	keg.fill("lager", good_q, kegs_q)

	# --- pouring ---
	GameState.set_carry("water")
	keg.interact(null)
	checks += 1; fails += _expect(GameState.carry == "water", "the wrong item cannot pour")
	GameState.set_carry("mug", "", 0.0, 1)
	keg.interact(player)
	checks += 1; fails += _expect(keg.is_pouring(), "pour started")
	checks += 1; fails += _expect(GameState.carry == "mug", "the mug is not full yet (not instant)")
	checks += 1; fails += _expect(GameState.busy, "the player is planted during the pour")
	checks += 1; fails += _expect(keg._mug.visible, "a mug hangs under the tap")
	# the mug must hang clear of the cask, not inside the wood
	var bb: AABB = PropFit.world_aabb(keg._body)
	var mp: Vector3 = keg._mug.global_position
	print("       body %s · mug floor %s · tap %s" % [str(bb), str(mp), str(keg._tap.global_position)])
	checks += 1; fails += _expect(mp.y < bb.position.y + 0.02, "the mug hangs under the cask floor")
	var mug_box := AABB(mp - Vector3(0.05, 0.0, 0.05), Vector3(0.1, 0.12, 0.1))
	checks += 1; fails += _expect(not mug_box.intersects(bb.grow(0.01)),
		"the mug and the stream clear the cask body")
	checks += 1; fails += _expect(keg._jet.visible and keg._splash.emitting, "the stream and the splash run")
	checks += 1; fails += _expect(keg._liquid.visible, "the beer column is visible")
	if player != null:
		checks += 1; fails += _expect(not player._prop_mug.visible, "the hand mug hides while the keg holds it")
	# let the animation actually run and time it
	var t0 := Time.get_ticks_msec()
	var fill_low: float = keg._liquid.position.y
	var fill_mid: float = fill_low
	var guard := 0
	while keg.is_pouring() and guard < POUR_GUARD:
		await get_tree().physics_frame
		guard += 1
		if guard == 20:
			fill_mid = keg._liquid.position.y
	var elapsed := float(Time.get_ticks_msec() - t0) / 1000.0
	var want := GameData.bp("pour_seconds", 1.6)
	checks += 1; fails += _expect(elapsed >= want * 0.7, "pour ran %.2f s (want ~%.2f)" % [elapsed, want])
	checks += 1; fails += _expect(fill_mid > fill_low, "the beer level rises while pouring")
	checks += 1; fails += _expect(GameState.carry == "beer_mug", "a full mug ends the pour")
	checks += 1; fails += _expect(not GameState.busy, "the pour gives the player back")
	checks += 1; fails += _expect(not keg._jet.visible and not keg._splash.emitting, "the stream stops")
	checks += 1; fails += _expect(not keg._mug.visible, "the world mug is put away")
	checks += 1; fails += _expect(int(keg.servings_left) == kegs_q - 1, "one serving gone")
	checks += 1; fails += _expect(GameState.mug_is_good(), "the poured mug is sellable")
	if player != null:
		checks += 1; fails += _expect(player._prop_mug.visible and player._mug_beer.visible,
			"the hand shows a full mug")

	# --- selling at the register: the guest pays with coins left on the counter ---
	var guest := _make_guest(reg)
	await get_tree().physics_frame
	var money_before := GameState.money
	GameState.set_carry("beer_mug", "lager", bad_q, 1)
	reg.interact(null)
	checks += 1; fails += _expect(GameState.money == money_before and _piles().is_empty(),
		"a sour mug earns nothing — no coins on the counter")
	checks += 1; fails += _expect(GameState.carry == "beer_mug", "the refused mug stays in hand")
	GameState.set_carry("beer_mug", "lager", good_q, 1)
	reg.interact(null)
	var pay := int(guest.data.get("pay", 5))
	checks += 1; fails += _expect(GameState.money == money_before,
		"the purse waits: %d coins lie on the counter, not in hand" % pay)
	var piles := _piles()
	checks += 1; fails += _expect(piles.size() == 1 and int(piles[0].amount) == pay,
		"one pile of %d coins" % pay if piles.size() == 1 else "piles: %d" % piles.size())
	if piles.size() == 1:
		checks += 1; fails += _expect(piles[0].get_prompt().contains("Собрать") \
			and piles[0].get_prompt().contains(str(pay)), "the pile offers to be collected: %s" % piles[0].get_prompt())
	checks += 1; fails += _expect(GameState.carry == "", "the mug goes over the counter")
	checks += 1; fails += _expect(not guest.is_waiting(), "the guest took it and left the queue")
	if piles.size() == 1:
		piles[0].interact(null)
		await get_tree().physics_frame
		checks += 1; fails += _expect(GameState.money == money_before + pay,
			"collecting the pile pays %d into the purse" % pay)
		checks += 1; fails += _expect(_piles().is_empty(), "the collected pile is gone")
	GameState.clear_carry()
	var m2 := GameState.money
	reg.interact(null)
	checks += 1; fails += _expect(GameState.money == m2, "empty hands sell nothing")

	# --- a dry keg vacates the slot by itself ---
	for i in kegs_q - 1:
		GameState.set_carry("mug", "", 0.0, 1)
		keg.interact(player)
		keg.skip_pour()
		await get_tree().physics_frame
	checks += 1; fails += _expect(int(keg.servings_left) == 0 and not keg.visible, "dry keg leaves the rack")
	checks += 1; fails += _expect(rack.free_slot() == keg, "the slot is free again")
	checks += 1; fails += _expect(not _collider_active(keg), "an empty keg cannot be aimed at")
	checks += 1; fails += _expect(not GameState.busy, "nothing left the player locked")

	# --- the packaged sale area lands exactly where the flat main.tscn nodes were
	var zone := _instance("res://scenes/tavern/sale_area.tscn", Vector3.ZERO)
	await get_tree().physics_frame
	checks += 1; fails += _expect(zone != null, "sale_area.tscn loads")
	if zone != null:
		var zr: Node = zone.get_node_or_null("Register")
		var zk: Node = zone.get_node_or_null("KegRack")
		checks += 1; fails += _expect(zr != null and zr.global_position == Vector3(-1.5, 0, -5),
			"the counter sits at (-1.5, 0, -5)")
		checks += 1; fails += _expect(zk != null and zk.is_in_group("keg_rack") \
			and zk.global_position == Vector3(-1.5, 0, -6.6), "the rack sits behind it at z -6.6")
		checks += 1; fails += _expect(zk != null and int(zk.servings()) == 0 \
			and zk.free_slot() != null, "the packaged rack starts with free slots")

		# CONTRACT (2026-12-04, agreed in the «Покупатели» chat): the bar stand was
		# hand-placed in the editor as authored children of KegRack, so its collider
		# answers as the rack. Re-flattening sale_area.tscn from the standalone
		# scenes would silently delete the stand, so it is asserted here.
		var stand: MeshInstance3D = null
		var stand_col: CollisionShape3D = null
		for c in zk.get_children():
			if stand == null and c is MeshInstance3D:
				stand = c
			if stand_col == null and c is CollisionShape3D and c.name == "CollisionShape3D":
				stand_col = c as CollisionShape3D
		checks += 1
		fails += _expect(stand != null and stand_col != null,
			"the hand-placed stand mesh + collider live inside sale_area.tscn")
		if stand != null:
			var sb := PropFit.world_aabb(stand)
			print("       stand world ", sb)
			# pushed any further forward it would stand between the bartender and
			# the kegs and start eating the aim at Keg1..3
			checks += 1
			fails += _expect(sb.position.z < -6.9 and sb.end.z > -7.3,
					"the stand face stays behind the keg shelf (front edge z %.2f)" % sb.end.z)
			# the wide right half of the stand is pure counter: aiming there must
			# resolve to the rack, which is what hands out the mug
			var eyes: Vector3 = zk.global_position + Vector3(1.9, 1.2, 0.2)
			var hit := _ray(zone, eyes, eyes + Vector3(0, 0, -1.4))
			checks += 1
			fails += _expect(hit == zk, "the right end of the stand answers as the rack (got %s)" % hit)

	# --- once a mug tray stands in the level it is the only mug source ---
	var tray := _instance("res://scenes/tavern/mug_tray.tscn", Vector3(3, 0, 0))
	await get_tree().physics_frame
	GameState.clear_carry()
	rack.interact(null)
	checks += 1; fails += _expect(tray != null and GameState.carry == "",
		"with a mug tray standing, the rack gives no mug")
	checks += 1; fails += _expect(str(rack.get_prompt()).contains("подносе"),
		"the rack points at the tray: %s" % rack.get_prompt())

	_done()


## Whichever body owns a point of the stand: the rack hands out a mug there.
func _ray(space: Node, from: Vector3, to: Vector3) -> Node:
	var q := PhysicsRayQueryParameters3D.create(from, to)
	var hit: Dictionary = space.get_world_3d().direct_space_state.intersect_ray(q)
	return hit.get("collider") as Node


func _instance(path: String, pos: Vector3) -> Node:
	var scene: PackedScene = load(path)
	if scene == null:
		return null
	var n := scene.instantiate()
	if n == null:
		return null
	add_child(n)
	if n is Node3D:
		(n as Node3D).global_position = pos
	return n


## The register only needs is_waiting()/data/served(); use the real dwarf when
## its script compiles, otherwise a stub so this suite stays independent.
func _make_guest(reg: Node) -> Node:
	var scene: PackedScene = load("res://scenes/customer.tscn")
	if scene != null:
		var c = scene.instantiate()
		if c != null and c.has_method("setup"):
			add_child(c)
			c.setup({"name": "Гость", "wants": "beer", "pay": 7, "patience": 90},
				reg.global_position, reg.global_position + Vector3(0, 0, 4))
			c.state = 1  # State.WAIT
			return c
	var stub := FakeGuest.new()
	stub.data = {"name": "Гость", "wants": "beer", "pay": 7}
	add_child(stub)
	stub.add_to_group("customers")
	stub.global_position = reg.global_position
	return stub


## Coins the guest left on the counter (scripts/props/coin_pile.gd).
func _piles() -> Array:
	return get_tree().get_nodes_in_group("coin_piles")


## Loaded at run time, not preloaded: a parse error in player.gd must not take
## this whole suite down with it.
func _heavy() -> Array:
	var s = load("res://scripts/player.gd")
	return s.HEAVY_CARRY if s != null else []


func _collider_active(n: Node) -> bool:
	for c in n.get_children():
		if c is CollisionShape3D:
			return not c.disabled
	return false


func _done() -> void:
	var shrunk := checks != EXPECT_CHECKS
	if shrunk:
		print("  FAIL coverage: %d checks ran, %d expected — some script failed to parse" %
				[checks, EXPECT_CHECKS])
	print("KEG TESTS: %d/%d passed" % [checks - fails, checks])
	get_tree().quit(1 if fails > 0 or shrunk else 0)


func _expect(cond: bool, label: String) -> int:
	print(("  ok   " if cond else "  FAIL ") + label)
	return 0 if cond else 1


class FakeGuest extends Node3D:
	var data := {}
	var left := false

	func is_waiting() -> bool:
		return not left

	func served() -> void:
		left = true
