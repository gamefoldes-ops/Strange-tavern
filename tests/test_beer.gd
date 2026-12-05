extends Node
## In-game test: the scripted beer pipeline, no GUI, no timing minigame.
##   sack -> carry malt -> kettle (1 malt + 3 water) -> STIR with the ladle ->
##   fire -> BOILING1 -> FOAM (skim in time or the batch is ruined) -> BOILING2 ->
##   DRAIN (3 wort buckets) -> fill a cask -> YEAST -> ferment -> tap.
## Also: models from Downloads land on the right props, dead code stays deleted.
## Run: Godot --headless --path . res://tests/test_beer.tscn

const Kettle := preload("res://scripts/beer/beer_kettle.gd")
const Barrel := preload("res://scripts/beer/beer_barrel.gd")
const PlayerScript := preload("res://scripts/player.gd")
const AuctionScript := preload("res://scripts/tavern/auction.gd")
const Supply := preload("res://scripts/props/supply.gd")

func _ready() -> void:
	var checks := 0
	var fails := 0

	var world: Node = load("res://scenes/main.tscn").instantiate()
	add_child(world)
	await get_tree().physics_frame

	var kettle: Node = get_tree().get_first_node_in_group("beer_kettle")
	var sack: Node = get_tree().get_first_node_in_group("malt_sack")
	var well: Node = get_tree().get_first_node_in_group("well")
	var barrel: Node = get_tree().get_first_node_in_group("ferment_barrels")
	var yeast: Node = get_tree().get_first_node_in_group("yeast_bin")
	var player: Node = get_tree().get_first_node_in_group("player")
	checks += 1; fails += _expect(kettle != null and sack != null and well != null, "kettle + sack + well in scene")
	checks += 1; fails += _expect(barrel != null, "horizontal barrel placed in scene")
	checks += 1; fails += _expect(yeast != null, "yeast tub placed in scene")
	checks += 1; fails += _expect(player != null, "player registered in group")
	checks += 1; fails += _expect(get_tree().get_first_node_in_group("ferment_vats") == null, "old ferment vat removed from scene")
	if kettle == null or sack == null or well == null or barrel == null or yeast == null:
		_done(checks, fails)
		return

	# every Interactable must actually join the interactable group (super._ready)
	for n in [kettle, barrel, sack, well, yeast]:
		checks += 1
		fails += _expect(n.is_in_group("interactable"), "%s is in group 'interactable'" % n.name)

	# --- dead code stays dead ---
	for p in ["res://scripts/beer/ferment_vat.gd", "res://scripts/ui/brewing_ui.gd",
			"res://scripts/cauldron.gd", "res://scenes/cauldron.tscn"]:
		checks += 1; fails += _expect(not ResourceLoader.exists(p), "dead file gone: %s" % p)

	# --- legacy tuning keys removed from the table ---
	for k in ["needs", "malt_per_kettle", "wort_quality", "bonus_barrel_quality", "barrels_per_batch"]:
		checks += 1; fails += _expect(not GameData.beer_process.has(k), "obsolete key '%s' removed" % k)
	checks += 1; fails += _expect(GameData.recipe_by_id("berry_stout").is_empty(), "berry_stout recipe dropped")

	# --- the beer models from Downloads sit where they belong ---
	# The pot's own черпак is OPTIONAL now: the shelf prop is the one the game
	# requires, and the level author may delete the decorative one.
	checks += 1; fails += _expect(kettle._ring != null, "koster.glb attached to the kettle")
	if kettle._ring != null:
		var rb: AABB = PropFit.aabb_of(kettle._ring)
		var rwide: float = maxf(rb.size.x, rb.size.z)
		# a pit he placed by hand keeps the size the viewport shows; only the
		# auto-fitted one is driven to RING_D = 1.2 m
		var hand_ring: bool = kettle.hand_placed
		checks += 1; fails += _expect((rwide > 0.4 and rwide < 3.0) if hand_ring else absf(rwide - 1.2) < 0.2,
			"fire ring %.2f m wide" % rwide)
	checks += 1; fails += _expect(kettle._base_y >= 0.0 and kettle._rim_y > kettle._base_y,
		"wort lives inside the pot: base %.2f, rim %.2f m" % [kettle._base_y, kettle._rim_y])
	if kettle._ladle != null:
		var lb: AABB = PropFit.aabb_of(kettle._ladle)
		checks += 1; fails += _expect(maxf(lb.size.x, maxf(lb.size.y, lb.size.z)) <= 0.8, "ladle fits the kettle (%.2f m)" % maxf(lb.size.x, maxf(lb.size.y, lb.size.z)))
		checks += 1; fails += _expect(kettle._ladle_pivot != null, "ladle orbits on its own pivot")
	var wm: Node3D = well.get_node_or_null("Model")
	var sm: Node3D = sack._visual()
	checks += 1; fails += _expect(wm != null, "kolodec.glb instanced on the well")
	checks += 1; fails += _expect(sm != null, "malt sack has its model, no placeholder boxes")
	if wm != null:
		var wb: AABB = PropFit.aabb_of(wm)
		var hand_well: bool = well.hand_placed
		checks += 1; fails += _expect((wb.size.y > 0.8 and wb.size.y < 3.0) if hand_well
			else absf(wb.size.y - 1.45) < 0.25, "well %.2f m tall" % wb.size.y)
	checks += 1; fails += _expect(well._water_surf != null and well._water_surf.visible
		and absf(well._water_surf.position.y - well.water_y) < 0.01,
		"water surface sits in the shaft at %.2f m" % well.water_y)
	checks += 1; fails += _expect(well._rope != null and well._rope.visible
		and well._hook != null and well._hook.visible,
		"rope hangs from the drum and ends in a visible hook")
	if sm != null:
		var sb: AABB = PropFit.aabb_of(sack)
		var swide: float = maxf(sb.size.x, maxf(sb.size.y, sb.size.z))
		var hand_sack: bool = sack.hand_placed
		checks += 1; fails += _expect((swide > 0.3 and swide < 2.0) if hand_sack
			else absf(swide - 0.62) < 0.15, "malt sack %.2f m" % swide)
	checks += 1; fails += _expect(ResourceLoader.exists("res://assets/models/vedro.glb"), "vedro.glb imported for the carried bucket")
	if player != null:
		checks += 1; fails += _expect(player._bucket_mesh != null, "viewmodel bucket built")
		# the same vedro.glb stands on the floor untinted: a tint here made the
		# bucket change colour the moment it went into the hands
		GameState.set_carry("bucket")
		checks += 1; fails += _expect(player._bucket_mesh.material_override == null,
			"hand bucket keeps the floor bucket's own textured material")
		GameState.clear_carry()
		checks += 1; fails += _expect(player._prop_yeast != null, "viewmodel has a yeast prop")
		checks += 1; fails += _expect(not PlayerScript.HEAVY_CARRY.has("yeast"), "yeast does not slow the player down")
		# a whole arms2.glb copy in EACH hand holder puts two pairs of hands in
		# view: each holder must show exactly its own arm
		checks += 1; fails += _expect(player._scene_hand_l != null and player._scene_hand_r != null,
			"HandL/HandR holders present in player.tscn")
		checks += 1; fails += _expect(_arm_meshes(player._scene_hand_l, true) == 1
			and _arm_meshes(player._scene_hand_r, false) == 1,
			"each hand holder shows only its own arm (no second pair)")
		# a keg in the hands rolls the way it is walked, and its size is a live knob
		GameState.set_carry("keg")
		player._keg_roll = 0.0
		player._update_keg_roll(0.1, 1.0)
		checks += 1; fails += _expect(player._keg_roll < 0.0,
			"walking forward rolls the keg forward (roll %.2f)" % player._keg_roll)
		player._toggle_tune()
		var ks: float = player._prop_keg.scale.x
		player._tune_key(KEY_EQUAL, false)
		checks += 1; fails += _expect(absf(player._prop_keg.scale.x - ks * 1.04) < 0.001,
			"= grows the carried keg (%.3f -> %.3f)" % [ks, player._prop_keg.scale.x])
		player._tune_key(KEY_BACKSPACE, false)
		checks += 1; fails += _expect(absf(player._prop_keg.scale.x - ks) < 0.0005,
			"Backspace restores the keg size")
		player._tune_off(false)
		GameState.clear_carry()

	# FBX/GLB bakes unit scale; a fitted kettle stays ~0.75 m tall, a hand-placed one
# keeps the size the viewport shows — but its collider has to wrap it either way
	var cyl: MeshInstance3D = kettle._biggest_mesh(kettle._pot)
	checks += 1; fails += _expect(cyl != null, "kettle body mesh found")
	var wa: AABB = kettle._world_aabb(cyl)
	var hand_pot: bool = kettle.hand_placed
	checks += 1; fails += _expect(wa.size.y > 0.4 if hand_pot else absf(wa.size.y - 0.75) < 0.02,
		"kettle world height %.2f m" % wa.size.y)
	var col_h := 0.0
	for ch in kettle.get_children():
		if ch is CollisionShape3D and ch.shape is BoxShape3D:
			col_h = (ch.shape as BoxShape3D).size.y * ch.global_transform.basis.get_scale().y
			break
	checks += 1; fails += _expect(absf(col_h - kettle._pot_h) < 0.05,
		"kettle collision %.2f m wraps the pot" % col_h)

	# kettle metal restored, but NOT tinted red (artist adds heat via sprites)
	checks += 1; fails += _expect(kettle._pot_mat != null, "kettle material assigned")
	checks += 1; fails += _expect(kettle._pot_mat.albedo_texture != null, "kettle uses the metal texture")
	checks += 1; fails += _expect(not kettle._pot_mat.emission_enabled, "kettle has no red emission tint")

	# barrel: horizontal cask, tap found, capacity = buckets_per_kettle * kettles_per_barrel
	var ba: AABB = barrel._model_aabb()
	var bwide: float = maxf(ba.size.x, maxf(ba.size.y, ba.size.z))
	checks += 1; fails += _expect((bwide > 0.5 and bwide < 2.5) if barrel.hand_placed
		else absf(bwide - 1.0) < 0.06, "barrel longest dim %.2f m" % bwide)
	checks += 1; fails += _expect(barrel._tap_mesh != null, "tap mesh detected in barrel model")
	var cap := int(GameData.bp("buckets_per_kettle", 3.0) * GameData.bp("kettles_per_barrel", 2.0))
	checks += 1; fails += _expect(barrel.capacity == cap, "barrel capacity %d buckets" % cap)
	# barrels must stay at their own roots (regression: they all used to collapse to 0,0)
	var roots: Array = []
	for b in get_tree().get_nodes_in_group("ferment_barrels"):
		roots.append([roundi(b.global_position.x), roundi(b.global_position.z)])
	var distinct := {}
	for r in roots:
		distinct[str(r)] = true
	checks += 1; fails += _expect(distinct.size() == roots.size(), "barrels at %d distinct spots: %s" % [roots.size(), roots])

	# --- carry props: sack grants malt+style, the well's bucket is a real thing ---
	GameState.clear_carry()
	sack.interact(null)
	checks += 1; fails += _expect(GameState.carry == "malt", "sack puts malt in hands")
	checks += 1; fails += _expect(GameState.carry_style == sack.beer_style, "sack sets beer style on the malt")
	# the same sack goes back onto its own stack
	var st0: int = sack.stock_left()
	sack._left = 0.0   # the take cooldown has not ticked yet in the test
	sack.interact(null)
	checks += 1; fails += _expect(GameState.carry == "" and sack.stock_left() == st0 + 1,
		"a sack in hand goes back onto the stack (%d -> %d)" % [st0, sack.stock_left()])
	checks += 1; fails += _expect(sack.get_prompt().begins_with("Взять мешок"),
		"empty hands: the pile offers a sack again")
	var other := "dark_ale" if sack.beer_style != "dark_ale" else "lager"
	GameState.set_carry("malt", other)
	sack.interact(null)
	checks += 1; fails += _expect(GameState.carry == "malt" and sack.stock_left() == st0 + 1,
		"another grain's sack is not laid onto this stack")
	GameState.clear_carry()
	sack._left = 0.0
	sack.interact(null)
	checks += 1; fails += _expect(GameState.carry == "malt" and sack.stock_left() == st0,
		"and its own sack can be taken up again")
	well.interact(null)  # hands busy -> must refuse
	checks += 1; fails += _expect(GameState.carry == "malt", "busy hands refuse the well")
	yeast.interact(null)
	checks += 1; fails += _expect(GameState.carry == "malt", "busy hands refuse the yeast tub")
	GameState.clear_carry()
	# the empty bucket waits by the well as its own object, not on the hook
	var spare: Node = get_tree().get_first_node_in_group("spare_bucket")
	if spare != null:
		spare.interact(null)
	checks += 1; fails += _expect(GameState.carry == "bucket", "the bucket by the well goes into the hands")
	checks += 1; fails += _expect(well._crank_spin != null
		and well._crank_spin.get_child_count() == 1
		and str(well._crank_spin.get_child(0).name) == "Kranh"
		and well.get_node_or_null("Crank") == null,
		"the winch is his Kranv/Kranh: the drum turns, no substitute crank added")
	well.interact(null)
	checks += 1; fails += _expect(well._hooked and GameState.carry == "",
		"hanging it on the hook frees the hands")
	checks += 1; fails += _expect(not well._hook.visible and well._bucket.visible,
		"the bucket replaces the hook on the rope")
	var drum_c: Vector3 = PropFit.aabb_of(well._crank_spin).get_center()
	# a live-tuned pivot (well_tune.cfg) intentionally sits off the drum's centre
	checks += 1; fails += _expect(drum_c.distance_to(well._crank_spin.global_position)
		< 0.06 + well.crank_pivot_offset.length(),
		"the drum turns about the tuned pivot (%.3f m off, offset %.3f)" % [
			drum_c.distance_to(well._crank_spin.global_position),
			well.crank_pivot_offset.length()])

	# --- the crank pivot/axle and the HANDS bucket water are tuned live (aim, H) ---
	checks += 1; fails += _expect(well.key_action(KEY_H) and well._tune_on,
		"H opens the well tuner")
	var pv0: Vector3 = well.crank_pivot_offset
	well.tune_key(KEY_RIGHT, false)
	checks += 1; fails += _expect(absf(well.crank_pivot_offset.x - (pv0.x + 0.01)) < 0.0005
		and well._crank_spin.global_position.distance_to(well._pivot_world()) < 0.001,
		"the right arrow nudges the pivot (x %.2f)" % well.crank_pivot_offset.x)
	# the dot must slide alone: the drum itself keeps its authored pose
	var drum_child: Node3D = well._crank_spin.get_child(0)
	var drum_before: Vector3 = drum_child.global_position
	well.tune_key(KEY_UP, true)
	checks += 1; fails += _expect(drum_child.global_position.distance_to(drum_before) < 0.001,
		"the yellow dot moves without dragging the drum (%.3f m off)" %
			drum_child.global_position.distance_to(drum_before))
	well.tune_key(KEY_X, false)
	checks += 1; fails += _expect(well._crank_axis.is_equal_approx(Vector3(1, 0, 0)),
		"X locks the axle to the local X")
	well.tune_key(KEY_0, false)
	checks += 1; fails += _expect(well._crank_axis.is_equal_approx(well._auto_axis),
		"0 puts the axle back on auto")
	well._tune_mode = 1
	var hr0: float = well.hand_water_r
	well.tune_key(KEY_RIGHT, false)
	var hand_mesh: CylinderMesh = null
	if player != null and player._bucket_fill != null:
		hand_mesh = player._bucket_fill.mesh as CylinderMesh
	checks += 1; fails += _expect(player != null
		and absf(well.hand_water_r - (hr0 + 0.002)) < 0.0005
		and absf(float(player.bucket_water_r_frac) - well.hand_water_r) < 0.0005
		and hand_mesh != null
		and absf(hand_mesh.top_radius - player._fill_base.y * player.bucket_water_r_frac) < 0.001,
		"the water in the HANDS bucket resizes live (r %.2f)" % well.hand_water_r)
	well._tune_mode = 2
	var wr0: float = well.bucket_water_r
	var hand_keep: float = well.hand_water_r
	well.tune_key(KEY_RIGHT, false)
	var well_mesh := well._bucket_fill.mesh as CylinderMesh
	checks += 1; fails += _expect(absf(well.bucket_water_r - (wr0 + 0.002)) < 0.0005
		and absf(well_mesh.top_radius - well.bucket_water_r) < 0.0005
		and absf(well.hand_water_r - hand_keep) < 0.0005,
		"the well bucket water has its own knob (r %.3f)" % well.bucket_water_r)
	# a bucket lying on the floor has its own liquid knob too
	var dp: GDScript = load("res://scripts/dropped_prop.gd")
	var fb: Node = dp.drop(well.get_parent(), "water", "", 0.9,
		well.global_position + Vector3(0, 0.01, 1.2), "ведро")
	well._tune_mode = 3
	var fr0: float = well.floor_water_r
	well.tune_key(KEY_RIGHT, false)
	var fb_mesh: CylinderMesh = null
	if fb != null and fb._contents != null:
		fb_mesh = fb._contents.mesh as CylinderMesh
	checks += 1; fails += _expect(absf(well.floor_water_r - (fr0 + 0.002)) < 0.0005
		and fb_mesh != null
		and absf(fb_mesh.top_radius - fb._liquid_base * well.floor_water_r) < 0.001,
		"the liquid in a bucket on the floor tunes live (r %.2f)" % well.floor_water_r)
	well._tune_mode = 4
	well._seed_shaft()
	var sw0: float = well.well_water_r
	var sy0: float = well.well_water_y
	well.tune_key(KEY_RIGHT, false)
	var shaft_mesh := well._water_surf.mesh as CylinderMesh
	checks += 1; fails += _expect(absf(well.well_water_r - (sw0 + 0.002)) < 0.0005
		and absf(well.water_r - well.well_water_r) < 0.0005
		and shaft_mesh != null
		and absf(shaft_mesh.top_radius - well.well_water_r) < 0.0005,
		"the water in the well shaft resizes live (r %.2f)" % well.well_water_r)
	well.tune_key(KEY_UP, false)
	checks += 1; fails += _expect(absf(well.well_water_y - (sy0 + 0.004)) < 0.0005
		and absf(well._water_surf.position.y - well.well_water_y) < 0.0005,
		"the shaft water level rises live (y %.2f)" % well.well_water_y)
	well.tune_key(KEY_BACKSPACE, false)
	checks += 1; fails += _expect(well.crank_pivot_offset.is_equal_approx(pv0)
		and absf(well.bucket_water_r - wr0) < 0.0005
		and absf(well.hand_water_r - hr0) < 0.0005
		and absf(float(player.bucket_water_r_frac) - hr0) < 0.0005
		and absf(well.floor_water_r - fr0) < 0.0005
		and absf(well.well_water_r - sw0) < 0.0005
		and absf(well.well_water_y - sy0) < 0.0005
		and absf(well.water_r - sw0) < 0.0005
		and shaft_mesh != null
		and absf(shaft_mesh.top_radius - sw0) < 0.0005
		and fb_mesh != null
		and absf(fb_mesh.top_radius - fb._liquid_base * fr0) < 0.001,
		"Backspace rolls the tune back, hands/well/floor/shaft water included")
	fb.queue_free()
	well.tune_end(false)
	checks += 1; fails += _expect(not well._tune_on and not well._tune_panel.visible,
		"the tuner closes without saving")

	# water must appear on the pull that starts raising the bucket (half a cycle)
	var first_water := 0
	for i in int(well.crank_presses):
		well._left = 0.0
		well.interact(null)
		checks += 1; fails += _expect(well._bucket_fill.visible == (well._crank_k >= 0.5),
			"water and the rise match at pull %d (k %.2f)" % [i + 1, well._crank_k])
		if first_water == 0 and well._bucket_fill.visible:
			first_water = i + 1
	checks += 1; fails += _expect(first_water == int(ceil(float(well.crank_presses) * 0.5)),
		"the bucket shows water from pull %d of %d, as it starts up" % [
			first_water, int(well.crank_presses)])
	checks += 1; fails += _expect(GameState.carry == "", "cranking alone keeps the hands empty")
	well._left = 0.0
	well.interact(null)
	checks += 1; fails += _expect(GameState.carry == "water", "the full bucket comes off the hook as water")
	checks += 1; fails += _expect(well._hook.visible and not well._bucket.visible,
		"the hook is back once the bucket leaves the rope")
	well._left = 0.0
	well.interact(null)
	checks += 1; fails += _expect(GameState.carry == "bucket", "and the bucket survives being emptied")
	well._left = 0.0
	GameState.clear_carry()
	yeast.interact(null)
	checks += 1; fails += _expect(GameState.carry == "yeast", "yeast tub gives yeast")
	GameState.clear_carry()
	# the diegetic helpers the kettle's fuel and foam rules depend on
	var pile: Node = get_tree().get_first_node_in_group("wood_pile")
	var shelf: Node = get_tree().get_first_node_in_group("tool_shelf")
	checks += 1; fails += _expect(pile != null, "a wood pile stands in the brewery")
	checks += 1; fails += _expect(shelf != null, "a tool shelf stands in the brewery")

	# --- supplies are bought: no timer refills, an auction lot is carted to its prop ---
	for n in [sack, yeast, pile]:
		if n == null:
			continue
		checks += 1; fails += _expect(n.is_in_group(Supply.GROUP) and not ("refill_seconds" in n),
			"%s restocks only from the auction (no refill timer)" % n.name)
	var by_item := {}
	for s in get_tree().get_nodes_in_group("malt_sack"):
		by_item[str(s.supply_item)] = s
	var lot_items := []
	for l in GameData.auction.get("lots", []):
		lot_items.append(str(l.get("item", "")))
	var stocked := true
	for it in lot_items:
		if Supply.find(it) == null:
			stocked = false
	checks += 1; fails += _expect(stocked, "every auction lot has a prop to land on: %s" % [lot_items])
	var wheat_sack: Node = by_item.get("wheat")
	if wheat_sack != null:
		var w0: int = wheat_sack.stock_left()
		var bag0 := int(GameState.inventory.get("wheat", 0))
		var purse := GameState.money
		GameState.money = 60
		var au = AuctionScript.new()
		au.rng.seed = 7
		au.start()   # lot 1 is the wheat malt
		au.player_bid()
		au.advance(au.t_total + 0.2)
		var qty := int(au.lot.get("qty", 0))
		checks += 1; fails += _expect(int(wheat_sack.stock_left()) == w0 + qty,
			"a won wheat lot lands on the wheat sack (%d -> %d)" % [w0, wheat_sack.stock_left()])
		checks += 1; fails += _expect(int(GameState.inventory.get("wheat", 0)) == bag0,
			"…not in the bag")
		checks += 1; fails += _expect(str(au.result).contains("привезли"),
			"the hammer says where it went: %s" % au.result)
		var ghost := false
		for c in wheat_sack.get_children():
			if c.has_meta("supply_ghost"):
				ghost = true
		checks += 1; fails += _expect(ghost, "a delivered sack falls onto the pile")
		await get_tree().create_timer(0.9).timeout
		await get_tree().physics_frame   # back in step with the physics frames the rest awaits
		ghost = false
		for c in wheat_sack.get_children():
			if c.has_meta("supply_ghost"):
				ghost = true
		checks += 1; fails += _expect(not ghost, "the falling sack is gone once it lands")
		GameState.money = purse
		# an empty sack points at the board instead of a timer
		var keep: int = wheat_sack.stock_left()
		wheat_sack._stock_left = 0
		GameState.clear_carry()
		wheat_sack.interact(null)
		checks += 1; fails += _expect(GameState.carry == "" and wheat_sack.get_prompt().contains("аукцион"),
			"an empty sack gives nothing and sends you to the auction")
		wheat_sack._stock_left = keep
	var y0: int = yeast.stock_left()
	checks += 1; fails += _expect(Supply.deliver("yeast", 2) != "" and int(yeast.stock_left()) == y0 + 2,
		"a yeast lot tops up the tub")
	if pile != null:
		var p0: int = pile.stock_left()
		Supply.deliver("firewood", int(pile.capacity))
		checks += 1; fails += _expect(int(pile.stock_left()) == p0 + int(pile.capacity),
			"a firewood lot stacks the pile past its shelf (%d)" % pile.stock_left())
		checks += 1; fails += _expect(pile.get_prompt().contains("охапок"),
			"an overfull pile counts its armfuls: %s" % pile.get_prompt())

	# --- kettle charging: 1 malt + 3 water, then the stir phase ---
	GameState.set_carry("malt", "dark_ale")
	kettle.interact(null)  # dump malt
	checks += 1; fails += _expect(kettle.state == Kettle.S.HAS_MALT, "malt dumped -> HAS_MALT")
	# strict hands: empty hands and the wrong item must NOT pour water
	GameState.clear_carry()
	kettle.interact(null)
	checks += 1; fails += _expect(kettle.state == Kettle.S.HAS_MALT and int(kettle._water_added) == 0,
		"empty hands cannot pour into the kettle")
	GameState.set_carry("malt", "lager")
	kettle.interact(null)
	checks += 1; fails += _expect(kettle.state == Kettle.S.HAS_MALT and int(kettle._water_added) == 0,
		"wrong item (malt) refused at the pour step")
	GameState.clear_carry()
	need_water_loop(kettle)
	var strokes := maxi(1, int(GameData.bp("stir_strokes", 5.0)))
	checks += 1; fails += _expect(kettle.state == Kettle.S.STIR, "%d waters -> STIR" % int(GameData.bp("water_per_kettle", 3.0)))
	checks += 1; fails += _expect(int(kettle._stir_left) == strokes, "stir phase wants %d strokes" % strokes)
	# hands full -> no stirring
	GameState.set_carry("water")
	kettle._stir_anim = 0.0
	kettle.interact(null)
	checks += 1; fails += _expect(int(kettle._stir_left) == strokes, "busy hands cannot stir")
	GameState.set_carry("ladle")   # the shelf is in the level, so the черпак is the paddle
	for i in strokes:
		kettle._stir_anim = 0.0
		kettle.interact(null)
	checks += 1; fails += _expect(kettle.state == Kettle.S.MASHED, "%d ladle strokes -> MASHED" % strokes)
	GameState.clear_carry()

	# --- fire + scripted boil: a real fire is lit with a real armful ---
	GameState.clear_carry()
	if pile != null:
		pile.interact(null)
	kettle.interact(null)  # light fire
	checks += 1; fails += _expect(kettle.state == Kettle.S.BOILING1, "fire lit -> BOILING1")
	await get_tree().physics_frame
	checks += 1; fails += _expect(kettle._flame.emitting and not kettle._boil.emitting,
		"ignition first: flames catch before the wort bubbles")
	var ignite_guard := 0
	while kettle._ignite > 0.0 and ignite_guard < 600:
		await get_tree().physics_frame
		ignite_guard += 1
	checks += 1; fails += _expect(kettle._flame.emitting and kettle._steam.emitting and kettle._boil.emitting,
		"flame + steam + boiling bubbles on")
	checks += 1; fails += _expect(kettle._fire.light_energy > 0.0, "fire light glowing")
	checks += 1; fails += _expect(not kettle._pot_mat.emission_enabled, "still no red wall tint while boiling")
	checks += 1; fails += _expect(kettle._foam is MeshInstance3D and kettle._pour != null and kettle._malt != null,
		"foam ring + pour + malt props built")

	kettle.boil_t = GameData.bp("boil1_seconds", 30.0)
	await get_tree().physics_frame
	checks += 1; fails += _expect(kettle.state == Kettle.S.FOAM, "BOILING1 elapsed -> FOAM")
	checks += 1; fails += _expect(kettle._foam.visible, "foam ring visible during FOAM")

	# --- run 1: MISS the foam -> the wort is ruined ---
	kettle.boil_t = GameData.bp("foam_seconds", 10.0)
	await get_tree().physics_frame
	checks += 1; fails += _expect(kettle.state == Kettle.S.BOILING2, "untouched foam auto-advances to BOILING2")
	checks += 1; fails += _expect(not kettle._batch_good, "missed foam ruins the batch")

	kettle.boil_t = GameData.bp("boil2_seconds", 30.0)
	await get_tree().physics_frame
	checks += 1; fails += _expect(kettle.state == Kettle.S.DRAIN, "BOILING2 elapsed -> DRAIN")
	checks += 1; fails += _expect(int(kettle._batches_left) == int(GameData.bp("buckets_per_kettle", 3.0)),
		"kettle yields %d buckets" % int(kettle._batches_left))

	var bad_q := GameData.bp("wort_quality_bad", 0.4)
	var good_q := GameData.bp("wort_quality_good", 0.9)
	for i in int(GameData.bp("buckets_per_kettle", 3.0)):
		GameState.set_carry("bucket")
		kettle.interact(null)
		checks += 1; fails += _expect(GameState.carry == "wort", "wort bucket %d in hands" % (i + 1))
		checks += 1; fails += _expect(absf(GameState.carry_quality - bad_q) < 0.01,
			"ruined batch carries quality %.2f" % GameState.carry_quality)
		barrel.interact(null)
	checks += 1; fails += _expect(kettle.state == Kettle.S.IDLE, "after all buckets the kettle resets to IDLE")
	checks += 1; fails += _expect(barrel.state == Barrel.S.IDLE and int(barrel.fills_left) == cap - 3,
		"cask took 3 of %d buckets" % cap)

	# --- run 2: SKIM the foam in time -> good wort ---
	GameState.clear_carry()
	GameState.set_carry("malt", "lager")
	kettle.interact(null)                      # malt
	need_water_loop(kettle)                    # -> STIR
	GameState.set_carry("ladle")
	for i in strokes:
		kettle._stir_anim = 0.0
		kettle.interact(null)                  # stir strokes
	GameState.clear_carry()                     # the bucket waits by the pot
	if pile != null:
		pile.interact(null)                    # an armful for the second fire
	kettle.interact(null)                      # fire
	checks += 1; fails += _expect(kettle.state == Kettle.S.BOILING1, "second batch lit")
	kettle.boil_t = GameData.bp("boil1_seconds", 30.0)
	await get_tree().physics_frame
	if shelf != null:
		shelf.interact(null)                   # the черпак the foam needs
	kettle.interact(null)                      # skim in time
	checks += 1; fails += _expect(kettle.state == Kettle.S.BOILING2 and kettle._batch_good,
		"timely skim keeps the batch good")
	checks += 1; fails += _expect(not kettle._foam.visible, "foam hidden after skimming")
	kettle.boil_t = GameData.bp("boil2_seconds", 30.0)
	await get_tree().physics_frame
	for i in int(GameData.bp("buckets_per_kettle", 3.0)):
		GameState.set_carry("bucket")
		kettle.interact(null)
		checks += 1; fails += _expect(absf(GameState.carry_quality - good_q) < 0.01,
			"good batch carries quality %.2f" % GameState.carry_quality)
		barrel.interact(null)

	# --- a full cask waits for YEAST before it ferments ---
	var avg := (3.0 * bad_q + 3.0 * good_q) / 6.0
	checks += 1; fails += _expect(barrel.state == Barrel.S.NEEDS_YEAST, "full cask -> NEEDS_YEAST, not fermenting")
	checks += 1; fails += _expect(absf(barrel.quality - avg) < 0.02, "cask averages the buckets: %.2f" % barrel.quality)
	GameState.clear_carry()
	barrel.interact(null)
	checks += 1; fails += _expect(barrel.state == Barrel.S.NEEDS_YEAST, "empty hands cannot pitch")
	GameState.set_carry("wort", "lager", good_q)
	barrel.interact(null)
	checks += 1; fails += _expect(barrel.state == Barrel.S.NEEDS_YEAST, "wort cannot pitch either")
	GameState.set_carry("yeast")
	barrel.interact(null)
	checks += 1; fails += _expect(barrel.state == Barrel.S.FERMENTING, "yeast starts the fermentation")
	checks += 1; fails += _expect(GameState.carry == "", "the yeast left the hands")

	# --- a finished cask taps into a KEG in the hands, not into an inventory ---
	var kegs_q := int(GameData.bp("keg_servings", 6.0))
	var per_keg := maxi(1, int(GameData.bp("buckets_per_keg", 3.0)))
	barrel.ferment_left = 0.0
	await get_tree().physics_frame
	checks += 1; fails += _expect(barrel.state == Barrel.S.READY, "barrel READY after ferment timer")
	GameState.clear_carry()
	var beer_before := int(GameState.inventory.get("beer", 0))
	barrel.interact(null)  # tap
	checks += 1; fails += _expect(GameState.carry == "keg", "cask hands over a keg")
	checks += 1; fails += _expect(GameState.carry_amount == kegs_q, "keg holds %d mugs" % kegs_q)
	checks += 1; fails += _expect(GameState.carry_style == "lager", "keg keeps the cask style")
	checks += 1; fails += _expect(not GameState.mug_is_good(), "spoiled cask fails the quality gate")
	checks += 1; fails += _expect(int(GameState.inventory.get("beer", 0)) == beer_before,
		"tapping adds nothing to the inventory")
	# a full cask is TWO kegs: 3 buckets each, half the cask per keg
	var kegs_expected := maxi(1, int(round(float(cap) / float(per_keg))))
	checks += 1; fails += _expect(barrel.state == Barrel.S.READY and int(barrel.kegs_left) == kegs_expected - 1,
		"a full cask still holds %d keg(s)" % (kegs_expected - 1))
	GameState.clear_carry()
	for i in kegs_expected - 1:
		barrel.interact(null)
		GameState.clear_carry()
	checks += 1; fails += _expect(barrel.state == Barrel.S.IDLE and int(barrel.fills_left) == cap,
		"barrel reset to empty after the last keg (fills %d/%d)" % [barrel.fills_left, barrel.capacity])
	checks += 1; fails += _expect(GameData.product_name("bad_beer") != "bad_beer", "bad beer has a display name")

	# --- a clean cask taps into a drinkable keg ---
	barrel.receive_wort("lager", good_q)
	checks += 1; fails += _expect(barrel.state == Barrel.S.NEEDS_YEAST, "cheat fill also wants yeast")
	GameState.set_carry("yeast")
	barrel.interact(null)
	checks += 1; fails += _expect(barrel.quality > good_q - 0.01, "clean cask quality %.2f" % barrel.quality)
	barrel.ferment_left = 0.0
	await get_tree().physics_frame
	GameState.clear_carry()
	barrel.interact(null)  # tap
	checks += 1; fails += _expect(GameState.carry == "keg", "clean run also yields a keg")
	checks += 1; fails += _expect(GameState.mug_is_good(), "clean keg passes the quality gate")

	# --- the rack behind the counter: keg slots, mugs, an animated pour, a sale ---
	var rack: Node = get_tree().get_first_node_in_group("keg_rack")
	checks += 1; fails += _expect(rack != null, "keg rack placed behind the register")
	if rack != null and rack.free_slot() != null:
		var reg: Node = world.find_child("Register", true, false)
		var keg: Node = rack.free_slot()
		checks += 1; fails += _expect(rack._kegs.size() == rack.slots, "rack built %d keg slots" % rack.slots)
		checks += 1; fails += _expect(not rack._wood.visible, "rack woodwork stays hidden for now")
		checks += 1; fails += _expect(not keg.visible, "keg slots start empty")
		checks += 1; fails += _expect(keg._body != null and keg._tap != null, "keg has a body and a tap mesh")
		# the mug tray by the register is the one source of mugs: the rack gives none
		var tray: Node = get_tree().get_first_node_in_group("mug_tray")
		checks += 1; fails += _expect(tray != null, "a mug tray stands by the register")
		GameState.clear_carry()
		rack.interact(null)
		checks += 1; fails += _expect(GameState.carry == "", "with a tray in the level the rack hands out no mug")
		var stack_shown := false
		for m in rack._mug_stack:
			if m.visible:
				stack_shown = true
		checks += 1; fails += _expect(not stack_shown, "the rack's own mug stack is hidden")
		if tray != null:
			var clean0: int = tray.mug_count()
			tray.interact(null)
			checks += 1; fails += _expect(GameState.carry == "mug" and tray.mug_count() == clean0 - 1,
				"a clean mug comes off the tray")
		else:
			GameState.set_carry("mug")
		keg.interact(null)
		checks += 1; fails += _expect(GameState.carry == "mug", "an empty keg cannot pour")
		GameState.set_carry("keg", "lager", good_q, kegs_q)
		rack.interact(null)
		checks += 1; fails += _expect(GameState.carry == "", "the keg leaves the hands for the rack")
		checks += 1; fails += _expect(keg.visible and int(keg.servings_left) == kegs_q, "keg sits on the rack full")
		checks += 1; fails += _expect(int(rack.servings()) == kegs_q, "the rack counts the servings")
		GameState.set_carry("water")
		keg.interact(null)
		checks += 1; fails += _expect(GameState.carry == "water", "a bucket cannot take beer")
		# the pour itself: a mug and a stream under the spout, the player planted
		GameState.set_carry("mug", "", 0.0, 1)
		keg.interact(player)
		checks += 1; fails += _expect(keg.is_pouring() and GameState.busy, "pour starts, the player is frozen")
		checks += 1; fails += _expect(keg._mug.visible and keg._jet.visible and keg._liquid.visible,
			"mug, stream and beer column appear under the tap")
		if player != null:
			checks += 1; fails += _expect(not player._prop_mug.visible, "the hand mug hides while the keg holds it")
		keg.skip_pour()
		await get_tree().physics_frame
		checks += 1; fails += _expect(GameState.carry == "beer_mug", "the pour ends with a full mug")
		checks += 1; fails += _expect(not GameState.busy, "the pour gives the player back")
		checks += 1; fails += _expect(int(keg.servings_left) == kegs_q - 1, "the keg lost one serving")
		checks += 1; fails += _expect(not keg._mug.visible and not keg._jet.visible, "the stream stops")
		if player != null:
			checks += 1; fails += _expect(player._prop_mug.visible and player._mug_beer.visible,
				"the hand shows the full mug again")
		# selling means handing over what you hold
		var guest := preload("res://scenes/customer.tscn").instantiate()
		world.add_child(guest)
		guest.setup({"name": "Гость", "wants": "beer", "pay": 7, "patience": 90},
			reg.global_position, reg.global_position + Vector3(0, 0, 4))
		guest.state = 1  # State.WAIT
		await get_tree().physics_frame
		var money_before := GameState.money
		GameState.set_carry("beer_mug", "lager", GameData.bp("wort_quality_bad", 0.4), 1)
		reg.interact(null)
		checks += 1; fails += _expect(GameState.money == money_before and GameState.carry == "beer_mug",
			"a sour mug is refused by the guest")
		GameState.set_carry("beer_mug", "lager", good_q, 1)
		reg.interact(null)
		checks += 1; fails += _expect(GameState.money == money_before,
			"the coins wait on the counter, not in the purse")
		var piles := get_tree().get_nodes_in_group("coin_piles")
		checks += 1; fails += _expect(piles.size() == 1 and int(piles[0].amount) == 7,
			"one physical pile of 7 coins lands by the register")
		checks += 1; fails += _expect(GameState.carry == "", "the mug goes over the counter with the sale")
		if piles.size() == 1:
			piles[0].interact(null)
			await get_tree().physics_frame
		checks += 1; fails += _expect(GameState.money == money_before + 7,
			"collecting the pile pays the guest's 7")
		checks += 1; fails += _expect(get_tree().get_nodes_in_group("coin_piles").is_empty(),
			"the pile is gone once swept")
		# drain the keg: the last mug frees the slot by itself
		for i in kegs_q - 1:
			GameState.set_carry("mug", "", 0.0, 1)
			keg.interact(player)
			keg.skip_pour()
			await get_tree().physics_frame
		checks += 1; fails += _expect(int(keg.servings_left) == 0 and not keg.visible, "a dry keg leaves the rack")
		checks += 1; fails += _expect(rack.free_slot() == keg, "the slot is usable again")
		guest.queue_free()

	# --- charging order does not matter: water first, malt last is fine ---
	if kettle.state == Kettle.S.IDLE:
		GameState.clear_carry()
		need_water_loop(kettle)
		var need := int(GameData.bp("water_per_kettle", 3.0))
		checks += 1; fails += _expect(kettle.state == Kettle.S.HAS_MALT and int(kettle._water_added) == need,
			"water pours in before any malt")
		checks += 1; fails += _expect(kettle._fill_col.b > kettle._fill_col.r,
			"water without malt reads blue, not wort (%.2f %.2f %.2f)" %
				[kettle._fill_col.r, kettle._fill_col.g, kettle._fill_col.b])
		checks += 1; fails += _expect(kettle.state != Kettle.S.STIR, "water alone does not start the stir")
		GameState.set_carry("water")
		kettle.interact(null)
		checks += 1; fails += _expect(int(kettle._water_added) == need, "a fourth bucket is refused while malt is missing")
		GameState.set_carry("malt", "lager")
		kettle.interact(null)
		checks += 1; fails += _expect(kettle.state == Kettle.S.STIR, "malt last closes the charge -> STIR")
		checks += 1; fails += _expect(kettle._fill_col.r > kettle._fill_col.b,
			"the malt turns the surface from blue water to mash")
		kettle._reset()

	# --- lid toggle ---
	var was_on: bool = kettle.is_lid_on()
	kettle.toggle_lid()
	checks += 1; fails += _expect(kettle.is_lid_on() != was_on, "lid toggles open/closed")
	kettle.toggle_lid()

	# --- free-fly cheat: the hands stay behind in the world to be tuned from the side ---
	if player != null:
		var vm_xf: Transform3D = player._vm.transform
		player.set_fly(true)
		checks += 1; fails += _expect(player._fly, "free-fly turns on")
		checks += 1; fails += _expect(get_tree().paused, "and the whole world holds still")
		var vm_gp: Vector3 = player._vm.global_position
		player.global_position += Vector3(2.0, 0.0, 0.0)
		await get_tree().physics_frame
		checks += 1; fails += _expect(player._vm.top_level
			and player._vm.global_position.is_equal_approx(vm_gp),
			"the hands stay standing in the world while the camera flies away")
		player.set_fly(false)
		checks += 1; fails += _expect(not player._fly, "free-fly turns off")
		checks += 1; fails += _expect(not get_tree().paused, "and the world wakes up")
		checks += 1; fails += _expect(not player._vm.top_level
			and player._vm.transform.is_equal_approx(vm_xf),
			"and they snap back onto the camera")

	_done(checks, fails)


# pour all the kettle's water, re-fetching a bucket each time
func need_water_loop(kettle: Node) -> void:
	var need := int(GameData.bp("water_per_kettle", 3.0))
	for i in need:
		GameState.set_carry("water")
		kettle.interact(null)


## Visible meshes of one side inside a Hand holder: arms2.glb's left arm sits at
## -x, the right one at +x (holder-local), so the sign tells whose it is.
func _arm_meshes(holder: Node3D, left_side: bool) -> int:
	if holder == null:
		return -999
	var n := 0
	for mi in holder.find_children("*", "MeshInstance3D", true, false):
		if not (mi as MeshInstance3D).visible:
			continue
		var c: Vector3 = holder.to_local(PropFit.world_aabb(mi).get_center())
		if (c.x < 0.0) == left_side:
			n += 1
	return n


func _done(checks: int, fails: int) -> void:
	print("BEER TESTS: %d/%d passed" % [checks - fails, checks])
	get_tree().quit(1 if fails > 0 else 0)


func _expect(cond: bool, label: String) -> int:
	print(("  ok   " if cond else "  FAIL ") + label)
	return 0 if cond else 1
