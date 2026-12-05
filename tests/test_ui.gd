extends Node
## UI guard: the aim dot, the corner inventory (detail plate + five slots, one
## always selected, wheel / 1..5 to walk it, no captions on the items), the
## no-stacking cells, the start menu and the Esc pause menu.
## Built from scenes/ui/ui_layer.tscn alone, so it does not care what the other
## lanes are doing to the level.
## Run: Godot --headless --quit-after 600 --path . res://tests/test_ui.tscn

const GridScript := preload("res://scripts/ui/inventory_grid.gd")
const AudioSettings := preload("res://scripts/ui/audio_settings.gd")
const ICON_DIR := "res://assets/icons/"

var checks := 0
var fails := 0

## A parse error in any UI script skips whole blocks silently, so a GREEN run
## with fewer checks than this is evaporated coverage. Bump on purpose only.
const EXPECT_CHECKS := 68


func _ready() -> void:
	var ps: PackedScene = load("res://scenes/ui/ui_layer.tscn")
	var ui := ps.instantiate() if ps != null else null
	checks += 1; fails += _expect(ui != null, "ui_layer.tscn instantiates")
	if ui == null:
		_done()
		return
	add_child(ui)
	await get_tree().physics_frame
	await get_tree().physics_frame

	var hud: CanvasLayer = ui.get_node_or_null("HUD")
	checks += 1; fails += _expect(hud != null, "HUD mounted")
	if hud == null:
		_done()
		return

	# --- the aim dot ---
	var dot: Control = hud.get("_dot")
	var vp := get_viewport().get_visible_rect().size
	checks += 1; fails += _expect(dot != null, "hud builds an aim dot")
	if dot != null:
		var c := dot.get_global_rect().get_center()
		checks += 1; fails += _expect(c.distance_to(vp * 0.5) < 1.0,
				"dot sits on the screen centre (%s vs %s)" % [c, vp * 0.5])
		var sb := dot.get_theme_stylebox("panel") as StyleBoxFlat
		checks += 1; fails += _expect(sb != null and sb.corner_radius_top_left > 0,
				"dot is a round stylebox, not a square")
		checks += 1; fails += _expect(sb != null and sb.bg_color.a < 1.0,
				"dot is semi-transparent (alpha %s)" % (sb.bg_color.a if sb else "?"))
		GameState.ui_open = true
		hud._process(0.0)
		checks += 1; fails += _expect(not dot.visible, "dot hides while a screen is open")
		GameState.ui_open = false
		hud._process(0.0)
		checks += 1; fails += _expect(dot.visible, "dot comes back when the screen closes")

	# --- the corner: detail plate plus five slots, on an empty bag ---
	var strip: Control = _grid_under(hud)
	checks += 1; fails += _expect(strip != null, "hud mounts the item strip")
	if strip != null:
		checks += 1; fails += _expect(int(strip.cells) == 5,
				"strip is 5 cells from data/alchemy.json")
		checks += 1; fails += _expect(strip.get("_cells").size() == 5, "strip built 5 cells")
		checks += 1; fails += _expect(is_equal_approx(strip.offset_right, -10.0) \
				and is_equal_approx(strip.offset_bottom, -10.0),
				"strip sits in the bottom-right corner (%s, %s)" %
				[strip.offset_right, strip.offset_bottom])
		checks += 1; fails += _expect(GameState.inventory.is_empty(),
				"the run starts with an empty bag")
		checks += 1; fails += _expect(_filled(strip) == 0, "an empty bag shows no items")
		var plate: PanelContainer = strip.get("_plate")
		var plate_name: Label = strip.get("_plate_name")
		checks += 1; fails += _expect(plate != null and plate_name != null,
				"the detail plate is mounted")
		checks += 1; fails += _expect(int(strip.selected) >= 0 \
				and int(strip.selected) < int(strip.cells),
				"one slot is selected from the start (%d)" % int(strip.selected))
		var captions := 0
		for cd in strip.get("_cells"):
			for ch in (cd as Dictionary)["cell"].get_children():
				if ch is Label:
					captions += 1
		checks += 1; fails += _expect(captions == 0, "cells carry no captions on the items")
		checks += 1; fails += _expect(str(plate_name.text) == "",
				"the plate stays quiet with an empty bag")

	# --- icons ---
	checks += 1; fails += _expect(FileAccess.file_exists(ICON_DIR + "slot.png"),
			"slot frame icon is in the project")
	var missing := []
	for ing in GameData.forage_ingredients():
		var id := str(ing.get("id", ""))
		if not FileAccess.file_exists(ICON_DIR + id + ".png"):
			missing.append(id)
	checks += 1; fails += _expect(missing.is_empty(),
			"forage icons cover the six (still bare: %s)" % [missing])
	if strip != null:
		checks += 1; fails += _expect(strip._tex("foot") is Texture2D,
				"a named icon loads into its cell")
		checks += 1; fails += _expect(strip._tex("water") == null \
				and strip._placeholder(Color(0.5, 0.5, 0.5)) is ImageTexture,
				"an item without art gets a hatched placeholder")

	# --- nothing stacks ---
	GameState.add_item("malt", 3)
	if strip != null:
		checks += 1; fails += _expect(_filled(strip) == 3,
				"three sacks of malt are three single cells, never one 3x cell")

	# --- the cheat panel fills the bag ---
	var cheat: CanvasLayer = ui.get_node_or_null("CheatPanel")
	if cheat != null:
		cheat._on_all_forage()
		checks += 1; fails += _expect(GameState.inventory.size() == 7,
				"the cheat puts all six forage items in the bag (plus the malt)")
		checks += 1; fails += _expect(cheat.find_child("TreeGrowBtn", true, false) != null,
				"the cheat panel has the tree growth button")
	else:
		checks += 1; fails += _expect(false, "cheat panel found")
	checks += 1; fails += _expect(strip != null and _filled(strip) == 5,
			"the 5-cell strip caps what it shows and never overflows")

	# --- selection: number keys and the wheel ---
	if strip != null:
		_key(KEY_3)
		await get_tree().physics_frame
		checks += 1; fails += _expect(int(strip.selected) == 2,
				"key 3 selects the third slot (got %d)" % int(strip.selected))
		_key(KEY_5)
		await get_tree().physics_frame
		_wheel(1)
		await get_tree().physics_frame
		checks += 1; fails += _expect(int(strip.selected) == 0,
				"wheel down wraps past the last slot (got %d)" % int(strip.selected))
		_wheel(-1)
		await get_tree().physics_frame
		checks += 1; fails += _expect(int(strip.selected) == 4,
				"wheel up wraps back to the last slot (got %d)" % int(strip.selected))
		var units: Array = strip._units()
		var sel_id := str(units[int(strip.selected)]) \
				if int(strip.selected) < units.size() else ""
		var plate_name: Label = strip.get("_plate_name")
		checks += 1; fails += _expect(sel_id != "" and plate_name != null \
				and str(plate_name.text) == str(strip._name(sel_id)),
				"the plate names the selected item (%s)" % sel_id)
		var rows: Array = strip.get("_plate_attrs").get_children()
		var attrs: Array = GameData.ingredient(sel_id).get("attrs", [])
		var bars_ok := rows.size() == attrs.size() and not attrs.is_empty()
		for row in rows:
			var bar: ColorRect = null
			for ch in row.get_children():
				if ch is ColorRect:
					bar = ch
			bars_ok = bars_ok and bar != null and bar.color.a > 0.5
		checks += 1; fails += _expect(bars_ok,
				"each element gets a colour bar under the word (%d rows)" % rows.size())

	# --- the bag screen is gone: Tab is unbound ---
	checks += 1; fails += _expect(ui.get_node_or_null("ItemBook") == null,
			"no bag screen is mounted in ui_layer")
	_key(KEY_TAB)
	await get_tree().physics_frame
	checks += 1; fails += _expect(not GameState.ui_open,
			"Tab opens nothing and does not freeze the player")

	# --- the alchemy tree: water dead centre; only what you've met is drawn ---
	var tree: CanvasLayer = strip.get("_tree") if strip != null else null
	checks += 1; fails += _expect(tree != null and tree.name == "AlchemyTree",
			"the item plate mounts the alchemy tree")
	if tree != null:
		checks += 1; fails += _expect(tree.get("_hub") != null,
				"the tree grows from water at its centre")
		_key(KEY_B)
		await get_tree().physics_frame
		await get_tree().process_frame
		await get_tree().process_frame
		checks += 1; fails += _expect(tree.is_open() and GameState.ui_open,
				"B unfolds the tree and frees the mouse")
		var hubc := (tree.get("_hub_circle") as Control).get_global_rect().get_center()
		var fieldc := (tree.get("_field") as Control).get_global_rect().get_center()
		checks += 1; fails += _expect(absf(hubc.x - fieldc.x) < 2.0 \
				and absf(hubc.y - fieldc.y) < 2.0,
				"the water hub sits dead centre of the window (%s vs %s)" % [hubc, fieldc])
		var vis := _tree_visible(tree)
		checks += 1; fails += _expect(int(vis["ing"]) == 6,
				"six roots grow for the six items already picked up (got %d)" % int(vis["ing"]))
		checks += 1; fails += _expect((vis["pots"] as Dictionary).is_empty(),
				"a forgotten (never-brewed) recipe draws no circle")
		for rec in GameData.alchemy_recipes():
			GameState.learn_recipe(str(rec.get("id", "")))
		tree._refresh_visibility()
		vis = _tree_visible(tree)
		checks += 1; fails += _expect((vis["pots"] as Dictionary).size() == 17,
				"learning the recipes draws all 17 potions (got %d)"
				% (vis["pots"] as Dictionary).size())
		var seen_back: Dictionary = GameState.seen_items.duplicate()
		GameState.seen_items.clear()
		tree._refresh_visibility()
		vis = _tree_visible(tree)
		checks += 1; fails += _expect(int(vis["ing"]) == 0 \
				and (vis["pots"] as Dictionary).is_empty(),
				"an item that never dropped stays hidden (roots: %d)" % int(vis["ing"]))
		GameState.seen_items = seen_back
		tree._refresh_visibility()
		var pr: Rect2 = tree.get("_panel").get_global_rect()
		var share := pr.size.x * pr.size.y / maxf(1.0, vp.x * vp.y)
		checks += 1; fails += _expect(share > 0.7 and share < 0.98,
				"the tree opens as a near-full overlay (%.0f%%, %s of %s)" %
				[share * 100.0, pr.size, vp])
		tree._select("growth")
		var det: Label = tree.get("_detail")
		checks += 1; fails += _expect(det != null and str(det.text).contains("Жёлудь") \
				and str(det.text).contains("14"),
				"clicking a potion shows its combo and price")
		tree.close()
		await get_tree().physics_frame
		checks += 1; fails += _expect(not tree.is_open() and not GameState.ui_open,
				"closing the tree hands the run back")
		tree.open_grow()
		await get_tree().process_frame
		await get_tree().process_frame
		await get_tree().process_frame
		checks += 1; fails += _expect(tree.is_growing(),
				"the cheat button opens the tree one node at a time")
		tree._finish_growth()
		var hub := tree.get("_hub") as Control
		checks += 1; fails += _expect(not tree.is_growing() and hub != null \
				and (hub as Control).scale.is_equal_approx(Vector2.ONE),
				"skipping the growth shows the finished tree")
		tree.close()
		await get_tree().physics_frame

	# --- the start menu: placeholders + working volume sliders ---
	var ms: PackedScene = load("res://scenes/start_menu.tscn")
	var menu := ms.instantiate() if ms != null else null
	checks += 1; fails += _expect(menu != null, "start_menu.tscn instantiates")
	if menu != null:
		add_child(menu)
		await get_tree().physics_frame
		var sfx := get_node_or_null("/root/Sfx")
		var track := (sfx.get_node_or_null("Music_menu") if sfx != null else null) as AudioStreamPlayer
		checks += 1; fails += _expect(track != null and track.bus == &"Music" and track.playing,
				"the menu starts the menu track on the Music bus")
		var play := menu.find_child("Play", true, false) as TextureButton
		var cont := menu.find_child("Continue", true, false) as TextureButton
		var quit_b := menu.find_child("Exit", true, false) as TextureButton
		checks += 1; fails += _expect(play != null and not play.disabled
				and play.texture_normal != null, "the menu has a live wooden Играть button")
		checks += 1; fails += _expect(cont != null and cont.disabled,
				"Продолжить is inert at launch: there is no run to go back to")
		checks += 1; fails += _expect(quit_b != null and not quit_b.disabled,
				"the menu has a live Выйти button")
		if play != null:
			var t := play.texture_normal
			checks += 1; fails += _expect(t is AtlasTexture
					and t.get_width() < (t as AtlasTexture).atlas.get_width(),
					"button art is cropped to the drawn wood, not the empty margin")
		var rects := menu.find_children("*", "TextureRect", true, false)
		var painted := false
		for tr in rects:
			if (tr as TextureRect).texture != null \
					and (tr as TextureRect).texture.resource_path.ends_with("menu_bg.png"):
				painted = true
		checks += 1; fails += _expect(painted, "the hand-painted tavern is the menu background")
		var sliders: Array = menu.find_children("*", "HSlider", true, false)
		checks += 1; fails += _expect(sliders.size() == 2,
				"music and sfx sliders present (%d)" % sliders.size())
		if sliders.size() == 2:
			var sfx_slider: HSlider = sliders[1]
			sfx_slider.value = 0.3
			var si := AudioServer.get_bus_index("Sfx")
			checks += 1; fails += _expect(si >= 0 and absf(
					AudioServer.get_bus_volume_db(si) - linear_to_db(0.3)) < 0.01,
					"the sfx slider drives the Sfx bus the sound lane routes to")
			var music_slider: HSlider = sliders[0]
			music_slider.value = 0.5
			var mi := AudioServer.get_bus_index("Music")
			checks += 1; fails += _expect(mi >= 0 and absf(
					AudioServer.get_bus_volume_db(mi) - linear_to_db(0.5)) < 0.01,
					"the music slider drives the Music bus the tracks play on")
			sfx_slider.value = 0.0
			checks += 1; fails += _expect(AudioServer.is_bus_mute(si),
					"zero volume mutes instead of -inf dB")
			var cf := ConfigFile.new()
			checks += 1; fails += _expect(cf.load("user://settings.cfg") == OK
					and absf(float(cf.get_value("audio", "sfx", -1.0))) < 0.001,
					"slider values persist to user://settings.cfg")
			# leave the player's real settings audible, not the test's zero
			sfx_slider.value = 0.8
			music_slider.value = 0.8
		var sbtn := menu.find_child("SoundToggle", true, false) as TextureButton
		checks += 1; fails += _expect(sbtn != null and sbtn.texture_normal != null,
				"the wooden sound on/off token sits in the volume block")
		if sbtn != null:
			var was_muted := AudioSettings.is_muted()
			sbtn.pressed.emit()
			var now_muted := AudioSettings.is_muted()
			var si2 := AudioServer.get_bus_index("Sfx")
			var mi2 := AudioServer.get_bus_index("Music")
			checks += 1; fails += _expect(now_muted != was_muted \
					and AudioServer.is_bus_mute(si2) == now_muted \
					and AudioServer.is_bus_mute(mi2) == now_muted,
					"one press silences both buses and flips the icon")
			sbtn.pressed.emit()   # put the player's own setting back
		menu._music("ingame")
		checks += 1; fails += _expect(sfx != null and str(sfx.get("_music_id")) == "ingame",
				"leaving the menu hands the mix over to the level track")
		menu._music("")
		menu.queue_free()
		await get_tree().physics_frame

	# --- the pause menu: Esc freezes the level, Продолжить / Esc lets it go ---
	var pause: CanvasLayer = ui.get_node_or_null("PauseMenu")
	checks += 1; fails += _expect(pause != null, "PauseMenu mounted in ui_layer")
	if pause != null:
		GameState.ui_open = false
		_key(KEY_ESCAPE)
		await get_tree().process_frame
		checks += 1; fails += _expect(pause.is_open() and get_tree().paused and GameState.ui_open,
				"Esc opens the pause menu and freezes the level")
		_key(KEY_TAB)
		await get_tree().process_frame
		checks += 1; fails += _expect(pause.is_open() and get_tree().paused,
				"stray keys do not reach the level while paused")
		_key(KEY_ESCAPE)
		await get_tree().process_frame
		checks += 1; fails += _expect(not pause.is_open() and not get_tree().paused
				and not GameState.ui_open, "Esc again closes it and unfreezes")
		GameState.ui_open = true
		_key(KEY_ESCAPE)
		await get_tree().process_frame
		checks += 1; fails += _expect(not pause.is_open(),
				"another open window keeps Esc for itself")
		GameState.ui_open = false
		pause.open()
		pause._to_menu()
		await get_tree().process_frame
		var over: Node = pause.get("_menu")
		var oc := over.find_child("Continue", true, false) as TextureButton if over != null else null
		checks += 1; fails += _expect(oc != null and not oc.disabled,
				"Выйти opens the start menu over the run, with a live Продолжить")
		if over != null:
			over._continue()
			await get_tree().create_timer(0.4, true).timeout
		checks += 1; fails += _expect(not pause.is_open() and not get_tree().paused
				and not is_instance_valid(over), "its Продолжить goes straight back to the run")
		get_tree().paused = false
		GameState.ui_open = false
	_done()


func _grid_under(n: Node) -> Control:
	for c in n.get_children():
		if c.get_script() == GridScript:
			return c as Control
		var found := _grid_under(c)
		if found != null:
			return found
	return null


func _filled(g: Control) -> int:
	var n := 0
	for c in g.get("_cells"):
		if (c as Dictionary)["icon"].texture != null:
			n += 1
	return n


func _tree_visible(tree: CanvasLayer) -> Dictionary:
	var ing := 0
	var pots := {}
	for sec in tree.get("_sectors"):
		if (sec["ing"] as Control).visible:
			ing += 1
		var ids: Array = sec["rids"]
		var ps: Array = sec["pots"]
		for i in ps.size():
			if (ps[i] as Control).visible:
				pots[str(ids[i])] = true
	return {"ing": ing, "pots": pots}


func _key(k: int) -> void:
	var ev := InputEventKey.new()
	ev.keycode = k
	ev.physical_keycode = k
	ev.pressed = true
	get_viewport().push_input(ev)


func _wheel(dir: int) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_WHEEL_DOWN if dir > 0 else MOUSE_BUTTON_WHEEL_UP
	ev.pressed = true
	get_viewport().push_input(ev)


func _done() -> void:
	var shrunk := checks != EXPECT_CHECKS
	if shrunk:
		print("  FAIL coverage: %d checks ran, %d expected — some script failed to parse" %
				[checks, EXPECT_CHECKS])
	print("UI TESTS: %d/%d passed" % [checks - fails, checks])
	get_tree().quit(1 if fails > 0 or shrunk else 0)


func _expect(cond: bool, label: String) -> int:
	print(("  ok   " if cond else "  FAIL ") + label)
	return 0 if cond else 1
