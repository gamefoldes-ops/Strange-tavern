extends Node
## In-game test: the scripted beer pipeline, no GUI, no timing minigame.
##   sack -> carry malt -> kettle (1 malt + 3 water) -> fire -> BOILING1 ->
##   FOAM (skim) -> BOILING2 -> DRAIN (3 wort buckets) -> fill a barrel ->
##   ferment -> tap beer. Plus lid toggle, free-fly, metal-not-red checks.
## Run: Godot --headless --path . res://tests/test_beer.tscn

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
	var player: Node = get_tree().get_first_node_in_group("player")
	checks += 1; fails += _expect(kettle != null and sack != null and well != null, "kettle + sack + well in scene")
	checks += 1; fails += _expect(barrel != null, "horizontal barrel placed in scene")
	checks += 1; fails += _expect(player != null, "player registered in group")
	# the vat is gone now
	checks += 1; fails += _expect(get_tree().get_first_node_in_group("ferment_vats") == null, "old ferment vat removed from scene")
	if kettle == null or sack == null or well == null or barrel == null:
		_done(checks, fails)
		return

	# FBX/GLB bakes unit scale; fitted kettle stays ~0.75 m tall
	var cyl: MeshInstance3D = kettle._biggest_mesh(kettle._pot)
	checks += 1; fails += _expect(cyl != null, "kettle body mesh found")
	var wa: AABB = kettle._world_aabb(cyl)
	checks += 1; fails += _expect(absf(wa.size.y - 0.75) < 0.02, "kettle world height %.2f m" % wa.size.y)
	var col_h := 0.0
	for ch in kettle.get_children():
		if ch is CollisionShape3D and ch.shape is BoxShape3D:
			col_h = (ch.shape as BoxShape3D).size.y * ch.global_transform.basis.get_scale().y
			break
	checks += 1; fails += _expect(absf(col_h - 0.75) < 0.02, "kettle collision height %.2f m matches model" % col_h)

	# kettle metal restored, but NOT tinted red (artist adds heat via sprites)
	checks += 1; fails += _expect(kettle._pot_mat != null, "kettle material assigned")
	checks += 1; fails += _expect(kettle._pot_mat.albedo_texture != null, "kettle uses the metal texture")
	checks += 1; fails += _expect(not kettle._pot_mat.emission_enabled, "kettle has no red emission tint")

	# barrel: horizontal cask, tap found, capacity = buckets_per_kettle * kettles_per_barrel
	var ba: AABB = barrel._model_aabb()
	checks += 1; fails += _expect(absf(maxf(ba.size.x, maxf(ba.size.y, ba.size.z)) - 1.0) < 0.06,
		"barrel longest dim %.2f m" % maxf(ba.size.x, maxf(ba.size.y, ba.size.z)))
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

	# --- carry props: sack grants malt+style, well grants water, hands are single-slot ---
	GameState.clear_carry()
	sack.interact(null)
	checks += 1; fails += _expect(GameState.carry == "malt", "sack puts malt in hands")
	checks += 1; fails += _expect(GameState.carry_style == sack.beer_style, "sack sets beer style on the malt")
	well.interact(null)  # hands busy -> must refuse
	checks += 1; fails += _expect(GameState.carry == "malt", "busy hands refuse the well")
	GameState.clear_carry()
	well.interact(null)
	checks += 1; fails += _expect(GameState.carry == "water", "well fills the free hands with water")

	# --- kettle charging: 1 malt + 3 water ---
	GameState.clear_carry()
	GameState.set_carry("malt", "dark_ale")
	kettle.interact(null)  # dump malt
	checks += 1; fails += _expect(kettle.state == 1, "malt dumped -> HAS_MALT")
	# strict hands: empty hands and the wrong item must NOT pour water
	GameState.clear_carry()
	kettle.interact(null)
	checks += 1; fails += _expect(kettle.state == 1 and int(kettle._water_added) == 0,
		"empty hands cannot pour into the kettle")
	GameState.set_carry("malt", "lager")
	kettle.interact(null)
	checks += 1; fails += _expect(kettle.state == 1 and int(kettle._water_added) == 0,
		"wrong item (malt) refused at the pour step")
	GameState.clear_carry()
	need_water_loop(kettle)
	checks += 1; fails += _expect(kettle.state == 2, "%d waters -> MASHED" % int(GameData.bp("water_per_kettle", 3.0)))

	# --- fire + scripted boil (no player timing skill) ---
	GameState.clear_carry()
	kettle.interact(null)  # light fire
	checks += 1; fails += _expect(kettle.state == 3, "fire lit -> BOILING1")
	await get_tree().physics_frame
	checks += 1; fails += _expect(kettle._flame.emitting and kettle._steam.emitting and kettle._boil.emitting,
		"flame + steam + boiling bubbles on")
	checks += 1; fails += _expect(kettle._fire.light_energy > 0.0, "fire light glowing")
	checks += 1; fails += _expect(not kettle._pot_mat.emission_enabled, "still no red wall tint while boiling")
	checks += 1; fails += _expect(kettle._foam is MeshInstance3D and kettle._pour != null and kettle._malt != null,
		"foam ring + pour + malt props built")

	kettle.boil_t = GameData.bp("boil1_seconds", 30.0)
	await get_tree().physics_frame
	checks += 1; fails += _expect(kettle.state == 4, "BOILING1 elapsed -> FOAM")
	checks += 1; fails += _expect(kettle._foam.visible, "foam ring visible during FOAM")
	kettle.interact(null)  # skim
	checks += 1; fails += _expect(kettle.state == 5, "skimmed -> BOILING2")
	checks += 1; fails += _expect(not kettle._foam.visible, "foam hidden after skimming")

	kettle.boil_t = GameData.bp("boil2_seconds", 30.0)
	await get_tree().physics_frame
	checks += 1; fails += _expect(kettle.state == 6, "BOILING2 elapsed -> DRAIN")
	checks += 1; fails += _expect(int(kettle._batches_left) == int(GameData.bp("buckets_per_kettle", 3.0)),
		"kettle yields %d buckets" % int(kettle._batches_left))

	# --- scoop the buckets; each one goes to the barrel ---
	var first := true
	var seen_style := ""
	for i in int(GameData.bp("buckets_per_kettle", 3.0)):
		GameState.clear_carry()
		kettle.interact(null)
		if first:
			checks += 1; fails += _expect(GameState.carry == "wort", "first drain -> wort in hands")
			seen_style = GameState.carry_style
			checks += 1; fails += _expect(seen_style == "dark_ale", "wort keeps the sack's beer style")
			checks += 1; fails += _expect(GameState.carry_quality > 0.8, "wort quality %.2f" % GameState.carry_quality)
			# feed the barrel manually to exercise the per-bucket counter
			var before := int(barrel.fills_left)
			barrel.interact(null)
			checks += 1; fails += _expect(barrel.fills_left == before - 1 and barrel.state == 0,
				"barrel took a bucket (%d->%d), not fermenting yet" % [before, barrel.fills_left])
			first = false
	checks += 1; fails += _expect(kettle.state == 0, "after all buckets the kettle resets to IDLE")

	# --- finish the cask (cheat fill) -> ferment ~2-3 min -> tap -> beer ---
	GameState.clear_carry()
	var b0 := int(GameState.inventory.get("beer", 0))
	barrel.receive_wort("dark_ale", 1.0)
	checks += 1; fails += _expect(barrel.state == 1, "full cask -> FERMENTING")
	barrel.ferment_left = 0.0
	await get_tree().physics_frame
	checks += 1; fails += _expect(barrel.state == 2, "barrel READY after ferment timer")
	barrel.interact(null)  # tap
	checks += 1; fails += _expect(int(GameState.inventory.get("beer", 0)) > b0,
		"beer tapped: %d -> %d" % [b0, int(GameState.inventory.get("beer", 0))])
	checks += 1; fails += _expect(barrel.state == 0 and int(barrel.fills_left) == int(barrel.capacity),
		"barrel reset to empty (fills %d/%d)" % [barrel.fills_left, barrel.capacity])

	# --- lid toggle ---
	var was_on: bool = kettle.is_lid_on()
	kettle.toggle_lid()
	checks += 1; fails += _expect(kettle.is_lid_on() != was_on, "lid toggles open/closed")
	kettle.toggle_lid()

	# --- free-fly cheat ---
	if player != null:
		player.set_fly(true)
		checks += 1; fails += _expect(player._fly, "free-fly turns on")
		player.set_fly(false)
		checks += 1; fails += _expect(not player._fly, "free-fly turns off")

	_done(checks, fails)


# pour all the kettle's water, re-fetching a bucket each time
func need_water_loop(kettle: Node) -> void:
	var need := int(GameData.bp("water_per_kettle", 3.0))
	for i in need:
		GameState.set_carry("water")
		kettle.interact(null)


func _done(checks: int, fails: int) -> void:
	print("BEER TESTS: %d/%d passed" % [checks - fails, checks])
	get_tree().quit(1 if fails > 0 else 0)


func _expect(cond: bool, label: String) -> int:
	print(("  ok   " if cond else "  FAIL ") + label)
	return 0 if cond else 1
