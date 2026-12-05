extends Node
## In-game test for the kettle-only changes: the wort reads as a body of liquid
## (not a coin hanging in the pot), firewood is a real fuel that burns out and
## stalls the boil, and skimming the foam is an aimed action with the черпак.
## Builds its own world — no main.tscn, so it cannot collide with the keg pass.
## Run: Godot --headless --path . res://tests/test_kettle.tscn

const Kettle := preload("res://scripts/beer/beer_kettle.gd")
const WoodPile := preload("res://scripts/props/wood_pile.gd")
const ToolShelf := preload("res://scripts/props/tool_shelf.gd")

var checks := 0
var fails := 0


func _expect(ok: bool, what: String) -> int:
	if not ok:
		push_warning("FAIL: " + what)
		return 1
	print("  ok  " + what)
	return 0


func _done() -> void:
	print("== test_kettle: %d checks, %d failed ==" % [checks, fails])
	get_tree().quit(1 if fails > 0 else 0)


## Skip a prop's animation cooldown so a test can drive several presses in a row.
func _dry(prop: Node) -> void:
	if "_left" in prop:
		prop._left = 0.0


func _ready() -> void:
	# short timers so the whole boil runs inside a second of headless frames
	GameData.beer_process["boil1_seconds"] = 0.3
	GameData.beer_process["boil2_seconds"] = 0.3
	GameData.beer_process["foam_seconds"] = 0.3
	GameData.beer_process["water_per_kettle"] = 1.0
	GameData.beer_process["stir_strokes"] = 1.0
	GameData.beer_process["buckets_per_kettle"] = 1.0
	GameData.beer_process["fuel_start"] = 0.4
	GameData.beer_process["fuel_per_log"] = 0.6

	var kettle: Node = (load("res://scenes/beer/beer_kettle.tscn") as PackedScene).instantiate()
	add_child(kettle)
	await get_tree().physics_frame
	await get_tree().physics_frame

	checks += 1; fails += _expect(kettle._liquid != null, "the pot has one authored liquid disc")
	var surf: AABB = PropFit.world_aabb(kettle._liquid)
	var bore: AABB = PropFit.aabb_of(kettle._pot)
	checks += 1; fails += _expect(surf.size.x > bore.size.x * 0.45,
		"liquid spans the bore, not a coin: %.2f of %.2f m" % [surf.size.x, bore.size.x])

	# fill the pot: the disc IS the surface, and only its Y travels
	kettle._set_fill(1.0, Kettle.C_WORT)
	var full: AABB = PropFit.world_aabb(kettle._liquid)
	var full_top: float = full.end.y
	checks += 1; fails += _expect(full_top > kettle._base_y + 0.2,
		"a full pot rises well above the floor (%.2f)" % full_top)
	checks += 1; fails += _expect(full.size.x <= bore.size.x,
		"the disc stays inside the pot wall (%.3f of %.3f m)" % [full.size.x, bore.size.x])
	kettle._set_fill(0.4, Kettle.C_WORT)
	var low: AABB = PropFit.world_aabb(kettle._liquid)
	checks += 1; fails += _expect(low.end.y < full_top - 0.05,
		"level drops with the wort: %.2f -> %.2f m" % [full_top, low.end.y])
	checks += 1; fails += _expect(absf(low.size.y - full.size.y) < 0.005
		and low.position.y < full.position.y - 0.05 and low.size.x <= full.size.x + 0.001,
		"the same disc moves down: never stretched, never wider than the pot (y %.3f/%.3f, x %.3f/%.3f)" % [
			low.size.y, full.size.y, low.size.x, full.size.x])
	kettle._set_fill(0.0, Kettle.C_WORT)
	checks += 1; fails += _expect(not kettle._liquid.visible, "empty pot hides the liquid")

	# --- the liquid disc is tuned live (aim at the pot, press U; H is the clock, T the drain) ---
	kettle._set_fill(1.0, Kettle.C_WORT)
	checks += 1; fails += _expect(not kettle.key_action(KEY_H) and not kettle.key_action(KEY_T)
		and not kettle._tune_on,
		"H and T keep their station jobs: neither opens the kettle tuner")
	checks += 1; fails += _expect(kettle.key_action(KEY_U) and kettle._tune_on,
		"U opens the kettle liquid tuner")
	var lr0: float = kettle.liquid_full_r
	var ly0: float = kettle._liq_full_y
	var lt0: float = kettle.liquid_thickness_k
	kettle.tune_key(KEY_RIGHT, false)
	checks += 1; fails += _expect(absf(kettle.liquid_full_r - (lr0 + 0.002)) < 0.0005
		and absf(kettle._liq_k - kettle.liquid_full_r / kettle._bore_r) < 0.001
		and kettle._liquid.visible,
		"←/→ widens the surface live (r %.3f)" % kettle.liquid_full_r)
	kettle.tune_key(KEY_UP, false)
	checks += 1; fails += _expect(absf(kettle._liq_full_y - (ly0 + 0.004)) < 0.0005,
		"↑/↓ moves the full level (y %.3f)" % kettle._liq_full_y)
	kettle.tune_key(KEY_PAGEUP, false)
	checks += 1; fails += _expect(absf(kettle.liquid_thickness_k - (lt0 + 0.01)) < 0.0005,
		"PgUp/PgDn changes the disc thickness (×%.2f)" % kettle.liquid_thickness_k)
	kettle.tune_key(KEY_BACKSPACE, false)
	checks += 1; fails += _expect(absf(kettle.liquid_full_r - lr0) < 0.0005
		and absf(kettle._liq_full_y - ly0) < 0.0005
		and absf(kettle.liquid_thickness_k - lt0) < 0.0005,
		"Backspace rolls the kettle liquid back")
	kettle.tune_key(KEY_TAB, false)
	var c0: Color = kettle.water_color
	kettle.tune_key(KEY_RIGHT, false)
	var mat := kettle._liquid.material_override as StandardMaterial3D
	checks += 1; fails += _expect(kettle._tune_mode == Kettle.TUNE_LOOK
		and absf(kettle.water_color.r - (c0.r + 0.01)) < 0.0005
		and absf(mat.albedo_color.r - kettle.water_color.r) < 0.0005,
		"Tab opens the look page and ←/→ repaints the water live (R %.2f)" % kettle.water_color.r)
	kettle.tune_key(KEY_BRACKETLEFT, false)
	checks += 1; fails += _expect(kettle.water_color.a < c0.a
		and mat.transparency == StandardMaterial3D.TRANSPARENCY_ALPHA,
		"a see-through water on [ (A %.2f)" % kettle.water_color.a)
	kettle.tune_key(KEY_BACKSPACE, false)
	checks += 1; fails += _expect(kettle.water_color.is_equal_approx(c0),
		"Backspace restores the water colour")
	kettle.tune_key(KEY_TAB, false)
	checks += 1; fails += _expect(kettle._tune_mode == Kettle.TUNE_FILL,
		"another Tab reaches the charge heights")
	kettle.tune_key(KEY_TAB, false)
	var fs0: float = kettle.foam_spread
	var fl0: float = kettle.foam_lift
	var ft0: float = kettle.foam_thick
	checks += 1; fails += _expect(kettle._tune_mode == Kettle.TUNE_FOAM
		and kettle._foam.visible,
		"the foam page previews the head on the water")
	kettle.tune_key(KEY_RIGHT, false)
	kettle.tune_key(KEY_UP, false)
	kettle.tune_key(KEY_PAGEUP, false)
	checks += 1; fails += _expect(absf(kettle.foam_spread - (fs0 + 0.002)) < 0.0005
		and absf(kettle.foam_lift - (fl0 + 0.004)) < 0.0005
		and absf(kettle.foam_thick - (ft0 + 0.01)) < 0.0005,
		"←/→ spread, ↑/↓ lift, PgUp/PgDn thickness move the foam (%.2f · %+.3f · %.2f)" % [
			kettle.foam_spread, kettle.foam_lift, kettle.foam_thick])
	checks += 1; fails += _expect(absf(kettle._foam.position.y
		- (kettle._liq_full_y - 0.006 + kettle.foam_lift)) < 0.001,
		"the foam rides above the wort surface by the tuned lift")
	kettle.tune_key(KEY_BACKSPACE, false)
	checks += 1; fails += _expect(absf(kettle.foam_spread - fs0) < 0.0005
		and absf(kettle.foam_lift - fl0) < 0.0005 and absf(kettle.foam_thick - ft0) < 0.0005,
		"Backspace rolls the foam shape back")
	kettle.tune_key(KEY_TAB, false)
	var fc0: Color = kettle.foam_color
	kettle.tune_key(KEY_RIGHT, false)
	checks += 1; fails += _expect(kettle._tune_mode == Kettle.TUNE_FOAM_LOOK
		and absf(kettle.foam_color.r - (fc0.r + 0.01)) < 0.0005
		and absf(kettle._foam_mat.albedo_color.r - kettle.foam_color.r) < 0.0005,
		"the foam look page repaints the cap live (R %.2f)" % kettle.foam_color.r)
	kettle.tune_key(KEY_BRACKETLEFT, false)
	checks += 1; fails += _expect(kettle.foam_color.a < fc0.a
		and kettle._foam_mat.transparency == StandardMaterial3D.TRANSPARENCY_ALPHA,
		"a see-through foam on [ (A %.2f)" % kettle.foam_color.a)
	kettle.tune_key(KEY_BACKSPACE, false)
	checks += 1; fails += _expect(kettle.foam_color.is_equal_approx(fc0),
		"Backspace restores the foam colour")
	kettle.tune_end(false)
	checks += 1; fails += _expect(not kettle._tune_on and not kettle._tune_panel.visible,
		"the kettle tuner closes without saving")
	checks += 1; fails += _expect(not kettle._foam.visible,
		"closing the tuner takes the previewed foam away")
	kettle._set_fill(0.0, Kettle.C_WORT)

	# --- firewood: no pile in the level means the old, unkillable fire ---
	checks += 1; fails += _expect(not kettle._wants_wood(), "no wood pile -> fuel rule off")
	GameState.clear_carry()
	kettle.state = Kettle.S.MASHED
	kettle.interact(null)
	checks += 1; fails += _expect(kettle.state == Kettle.S.BOILING1 and kettle._fuel > 100.0,
		"bare kettle lights without firewood")
	kettle._reset()

	var pile: Node = (load("res://scenes/props/wood_pile.tscn") as PackedScene).instantiate()
	add_child(pile)
	await get_tree().physics_frame
	checks += 1; fails += _expect(kettle._wants_wood(), "wood pile present -> fuel rule on")
	checks += 1; fails += _expect(pile.get_child_count() > 1 and int(pile._stock) == int(pile.capacity),
		"pile starts full: %d bundles" % pile._stock)

	kettle.state = Kettle.S.MASHED
	GameState.clear_carry()
	kettle.interact(null)
	checks += 1; fails += _expect(kettle.state == Kettle.S.MASHED,
		"empty hands cannot light a diegetic fire")
	pile.interact(null)
	checks += 1; fails += _expect(GameState.carry == "wood" and int(pile._stock) == int(pile.capacity) - 1,
		"pile hands over an armful and misses it")
	checks += 1; fails += _expect(kettle._ring != null and not kettle._ring.visible,
		"the fire ring is hidden until an armful is delivered")
	checks += 1; fails += _expect(kettle._wood_pile.get_child_count() == 0,
		"the carried bundle is a viewmodel only: no second pile under the pot")
	kettle.interact(null)
	checks += 1; fails += _expect(kettle.state == Kettle.S.BOILING1 and kettle._lit
		and GameState.carry == "", "armful thrown -> boiling, hands free")
	checks += 1; fails += _expect(kettle._ring.visible, "the delivered armful shows the fire ring")
	await get_tree().physics_frame
	checks += 1; fails += _expect(kettle._ring.visible, "the ring stays while the fire burns")

	# --- the fire dies and the boil stalls with it ---
	kettle._fuel = 0.02
	await get_tree().physics_frame
	await get_tree().physics_frame
	checks += 1; fails += _expect(not kettle._lit and kettle._ring.visible
		and kettle._coals_on,
		"fuel out -> the log ring stays as coals under the kettle")
	var stall_at: float = kettle.boil_t
	for i in 12:
		await get_tree().physics_frame
	checks += 1; fails += _expect(absf(kettle.boil_t - stall_at) < 0.001,
		"the boil does not advance without fire (%.2f frozen)" % kettle.boil_t)
	checks += 1; fails += _expect(not kettle._flame.emitting and kettle._fire.light_energy < 0.05,
		"flame and glow die with the fuel")
	checks += 1; fails += _expect("погас" in kettle.get_prompt().to_lower(),
		"prompt asks for firewood: %s" % kettle.get_prompt())
	pile.interact(null)
	kettle.interact(null)
	checks += 1; fails += _expect(kettle._lit and kettle._fuel >= 0.5,
		"a new armful restarts the boil: %.2f s of fuel" % kettle._fuel)

	# --- the foam: aimed + черпак in hand, or the batch is ruined ---
	var shelf: Node = (load("res://scenes/props/tool_shelf.tscn") as PackedScene).instantiate()
	add_child(shelf)
	await get_tree().physics_frame
	checks += 1; fails += _expect(kettle._wants_ladle(), "tool shelf present -> черпак rule on")
	GameState.clear_carry()
	shelf.interact(null)
	checks += 1; fails += _expect(GameState.carry == "ladle" and not shelf._slots[0]["holder"].visible,
		"rack gives up the черпак")
	kettle.fill_fire()
	kettle.state = Kettle.S.BOILING1
	kettle._fuel = 9999.0
	kettle._lit = true
	for i in 40:
		await get_tree().physics_frame
		if kettle.state == Kettle.S.FOAM:
			break
	checks += 1; fails += _expect(kettle.state != Kettle.S.BOILING1,
		"boil runs out -> foam (state %d)" % kettle.state)
	if kettle.state == Kettle.S.FOAM:
		# the foam is not a frozen texture: it mirrors on its own timer
		kettle.foam_flip_seconds = 0.02
		var flipped := false
		for _f in 8:
			await get_tree().physics_frame
			if kettle._foam_flip < 0.0:
				flipped = true
		checks += 1; fails += _expect(flipped
			and signf(kettle._foam.transform.basis.determinant())
				== signf(kettle._foam_basis.determinant()) * kettle._foam_flip,
			"the foam sheet mirrors on a timer instead of standing still")
		GameState.clear_carry()
		var before: int = kettle._skim_left
		kettle.interact(null)
		checks += 1; fails += _expect(kettle.state == Kettle.S.FOAM and kettle._skim_left == before,
			"no черпак -> the foam stays put")
		GameState.set_carry("ladle")   # the rack already counts it as taken
		kettle.interact(null)
		await get_tree().physics_frame
		checks += 1; fails += _expect(kettle.state == Kettle.S.BOILING2 and kettle._batch_good,
			"aimed skim with the черпак saves the batch")
	else:
		checks += 1; fails += _expect(false, "kettle reached FOAM")

	# missed foam ruins it
	kettle.state = Kettle.S.FOAM
	kettle._skim_left = kettle._skim_need()
	kettle.boil_t = GameData.bp("foam_seconds", 0.3)
	kettle.fill_fire()
	await get_tree().physics_frame
	checks += 1; fails += _expect(kettle.state == Kettle.S.BOILING2 and not kettle._batch_good,
		"foam left alone ruins the wort")

	# --- the rack takes its tool back ---
	GameState.set_carry("ladle")
	shelf.interact(null)
	checks += 1; fails += _expect(GameState.carry == "" and shelf._slots[0]["holder"].visible
		and shelf._slots[0]["taken"] == false, "черпак goes back on the shelf")
	GameState.set_carry("wood")
	var stock_before: int = pile._stock
	pile.interact(null)
	checks += 1; fails += _expect(GameState.carry == "" and int(pile._stock) == stock_before + 1,
		"an unused armful goes back on the pile")

	# --- firewood is bought: an empty pile stays empty until an auction lot lands ---
	var keep_pile: int = pile._stock
	pile.set_stock(0)
	for _i in 30:
		await get_tree().physics_frame
	checks += 1; fails += _expect(int(pile._stock) == 0 and str(pile.get_prompt()).contains("аукцион"),
		"an empty pile stays empty and points at the auction")
	pile.add_supply(2)
	checks += 1; fails += _expect(int(pile._stock) == 2 and pile._bundles[0].visible
		and pile._bundles[0].position.y > pile._bundle_rest[0].y + 0.1,
		"bought armfuls fall back onto the stack")
	pile.set_stock(keep_pile)

	# --- the well: the bucket is hung, then the water is won by cranking ---
	var well: Node = (load("res://scenes/beer/well.tscn") as PackedScene).instantiate()
	add_child(well)
	await get_tree().physics_frame
	kettle._reset()
	GameState.clear_carry()
	_dry(well)
	well.interact(null)
	checks += 1; fails += _expect(GameState.carry == "" and not well._hooked,
		"bare hands at the well get no water: the bucket lies on the floor")
	GameState.set_carry("bucket")
	_dry(well)
	well.interact(null)
	checks += 1; fails += _expect(well._hooked and GameState.carry == "" and well._bucket.visible,
		"hanging the bucket empties the hands and shows it on the hook")
	var posts := int(well.crank_presses)
	for i in posts:
		_dry(well)
		well.interact(null)
		if i == posts / 2 - 1:
			await get_tree().physics_frame
			checks += 1; fails += _expect(well._bucket.position.y < well.bucket_rest_y - 0.1,
				"half the cranking has the bucket down the shaft")
	await get_tree().physics_frame
	checks += 1; fails += _expect(well._full and well._bucket_fill.visible and GameState.carry == "",
		"the bucket comes back up full, still on the hook")
	_dry(well)
	well.interact(null)
	checks += 1; fails += _expect(GameState.carry == "water" and not well._hooked,
		"the full bucket is then taken into the hands")
	_dry(well)
	well.interact(null)
	checks += 1; fails += _expect(GameState.carry == "bucket", "pouring back down the shaft keeps the bucket")
	GameState.set_carry("malt", "lager")
	kettle.interact(null)
	checks += 1; fails += _expect(kettle.state == Kettle.S.HAS_MALT, "malt dumped -> HAS_MALT")
	# the charge surface is a per-stage knob: malt alone, then each water bucket
	var span_y: float = kettle._fill_span()
	checks += 1; fails += _expect(span_y > 0.0
		and absf(kettle._fill_goal - clampf(kettle.charge_h[0] / span_y, 0.0, 1.0)) < 0.001,
		"malt-only surface uses its own charge height (%.3f m)" % kettle.charge_h[0])
	# FILL page: ↑/↓ pick the stage, ←/→ move its height, saved to the cfg
	kettle._tune_mode = Kettle.TUNE_FILL
	kettle._fill_sel = 0
	var ch0: float = kettle.charge_h[0]
	var ch1: float = kettle.charge_h[1]
	kettle.tune_key(KEY_RIGHT, false)
	checks += 1; fails += _expect(absf(kettle.charge_h[0] - (ch0 + 0.01)) < 0.0005
		and absf(kettle._liquid.position.y - kettle._surface_y_at(
			clampf(kettle.charge_h[0] / span_y, 0.0, 1.0))) < 0.001,
		"FILL ←/→ raises the malt-only height live (%.3f m)" % kettle.charge_h[0])
	kettle.tune_key(KEY_DOWN, false)
	checks += 1; fails += _expect(kettle._fill_sel == 1,
		"↓ selects the next charge stage")
	kettle.tune_key(KEY_LEFT, true)
	checks += 1; fails += _expect(absf(kettle.charge_h[1] - (ch1 - 0.04)) < 0.0005,
		"Shift+← moves the one-bucket height by 4 cm")
	kettle.tune_key(KEY_BACKSPACE, false)
	checks += 1; fails += _expect(absf(kettle.charge_h[0] - ch0) < 0.0005
		and absf(kettle.charge_h[1] - ch1) < 0.0005,
		"Backspace rolls the charge heights back")
	kettle._tune_mode = Kettle.TUNE_SIZE
	kettle._place_liquid(kettle._fill_col)
	GameState.set_carry("bucket")
	kettle.interact(null)
	checks += 1; fails += _expect(kettle.state == Kettle.S.HAS_MALT and int(kettle._water_added) == 0,
		"an empty bucket pours nothing into the pot")
	GameState.set_carry("water")
	kettle.interact(null)
	checks += 1; fails += _expect(kettle.state == Kettle.S.STIR and GameState.carry == "bucket",
		"malt + water -> STIR, and the emptied bucket stays in hand")
	var top: float = PropFit.world_aabb(kettle._liquid).get_center().y
	kettle._stir_anim = 0.0
	kettle.interact(null)
	checks += 1; fails += _expect(kettle.state == Kettle.S.STIR,
		"a bucket in hand is not a paddle: the черпак is required")
	GameState.set_carry("ladle")
	kettle.interact(null)
	checks += 1; fails += _expect(kettle.state == Kettle.S.MASHED,
		"one stroke with the черпак finishes the mash")
	checks += 1; fails += _expect(kettle._stir_anim > 0.5,
		"a stroke lasts long enough that two cannot overlap (%.2f s)" % kettle._stir_anim)
	kettle.set_stir_done()
	kettle.state = Kettle.S.BOILING2
	kettle.boil_t = GameData.bp("boil2_seconds", 0.3)
	kettle.fill_fire()
	await get_tree().physics_frame
	checks += 1; fails += _expect(kettle.state == Kettle.S.DRAIN, "BOILING2 elapsed -> DRAIN")
	GameState.clear_carry()
	kettle.interact(null)
	checks += 1; fails += _expect(kettle.state == Kettle.S.DRAIN,
		"wort needs a bucket: bare hands are refused")
	GameState.set_carry("water")
	kettle.interact(null)
	checks += 1; fails += _expect(kettle.state == Kettle.S.DRAIN, "a bucket of water cannot take wort")
	GameState.set_carry("bucket")
	kettle.interact(null)
	checks += 1; fails += _expect(GameState.carry == "wort" and kettle.state == Kettle.S.IDLE,
		"the bucket comes back full of wort and resets the pot")
	checks += 1; fails += _expect(not kettle._liquid.visible and absf(kettle._fill_frac) < 0.001,
		"emptied pot shows no liquid again (was surface %.2f m)" % top)

	_done()
