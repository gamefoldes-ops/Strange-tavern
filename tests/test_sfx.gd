extends Node
## Sound-lane self-test: the Sfx autoload loads every clip, the watcher attaches
## to a bench on its own, and each alchemy action voices the right sound AT THE
## PRESS (not when the animation finishes). Builds its own code-built bench.
## Run: Godot --headless --path . res://tests/test_sfx.tscn

const Bench := preload("res://scripts/alchemy/alchemy_table.gd")
const EXPECT_CHECKS := 24

var checks := 0
var fails := 0


func _expect(ok: bool, what: String) -> int:
	if not ok:
		push_warning("FAIL: " + what)
		return 1
	print("  ok  " + what)
	return 0


func _done() -> void:
	checks += 1
	fails += _expect(checks == EXPECT_CHECKS,
		"coverage: %d checks ran (want %d)" % [checks, EXPECT_CHECKS])
	print("SFX TESTS: %d/%d passed" % [checks - fails, checks])
	get_tree().quit(1 if fails > 0 else 0)


func _shots(id: String) -> int:
	var n := 0
	for c in get_tree().current_scene.find_children("Sfx_" + id, "AudioStreamPlayer3D", true, false):
		if is_instance_valid(c):
			n += 1
	return n


func _loop_on(host: Node, id: String) -> AudioStreamPlayer3D:
	if host == null:
		return null
	for c in host.find_children("Sfx_" + id, "AudioStreamPlayer3D", true, false):
		return c as AudioStreamPlayer3D
	return null


func _ready() -> void:
	var bench: Node = Bench.new()
	add_child(bench)
	bench.bench_no_anim()

	checks += 1; fails += _expect(Sfx != null, "Sfx autoload exists")
	var loaded := 0
	for id in ["boiling", "fire", "ignite", "pour", "dump", "drain", "shelf"]:
		if Sfx._streams.get(id) != null:
			loaded += 1
	checks += 1; fails += _expect(loaded == 7, "all 7 clips imported (%d)" % loaded)

	await get_tree().create_timer(0.4).timeout
	var watcher: Node = bench.get_node_or_null("AlchemySfx")
	checks += 1; fails += _expect(watcher != null, "watcher attached itself to the bench")

	# fire: ignite shot + fire loop on the pit
	bench.bench_set_fire(true)
	await get_tree().create_timer(0.1).timeout
	checks += 1; fails += _expect(_shots("ignite") >= 1, "lighting the fire plays ignite")
	var fire_loop := _loop_on(bench.find_child("FirePit", true, false), "fire")
	checks += 1; fails += _expect(fire_loop != null and fire_loop.playing, "fire loop hangs on the pit")

	# water: bucket-only contract — the bench voices the pour itself at the
	# press, while the pot is still dry
	bench.anim_enabled = true
	GameState.set_carry("water")
	var pour_before := _shots("pour")
	bench.interact(null)
	await get_tree().create_timer(0.1).timeout
	checks += 1; fails += _expect(_shots("pour") > pour_before, "pour sounds at the press")
	checks += 1; fails += _expect(not bool(bench.debug_state()["water"]),
		"the pour sounded before the water finished filling")
	await get_tree().create_timer(1.0).timeout
	bench.anim_enabled = false
	checks += 1; fails += _expect(_shots("pour") == pour_before + 1,
		"the finished fill does not double the pour sound")

	# boiling loop once pot is down over the fire with a step pending
	bench.bench_add_ingredient("acorn")
	bench.bench_set_pot(true)
	await get_tree().create_timer(0.1).timeout
	var boil_loop := _loop_on(bench.get("_pot"), "boiling")
	checks += 1; fails += _expect(boil_loop != null and boil_loop.playing,
		"boiling loop hangs on the pot")

	# dropping an ingredient into the boiling pot hisses at once. Old evaporate
	# shots are freed first: the first dump already hissed, and a short clip
	# could expire between counts (the dump commits after dump_seconds).
	for c in find_children("Sfx_evaporate", "AudioStreamPlayer3D", true, false):
		c.queue_free()
	await get_tree().process_frame
	bench.bench_add_ingredient("acorn")
	var evap_seen := 0
	for i in 30:
		await get_tree().create_timer(0.05).timeout
		evap_seen = maxi(evap_seen, _shots("evaporate"))
	checks += 1; fails += _expect(evap_seen >= 1,
		"ingredient into a boiling pot plays evaporate")

	# raising the pot stops the boiling even while the fire stays lit
	bench.bench_set_pot(false)
	await get_tree().create_timer(0.7).timeout
	checks += 1; fails += _expect(not is_instance_valid(boil_loop),
		"boiling stops when the pot leaves the fire")
	bench.bench_set_pot(true)
	await get_tree().create_timer(0.1).timeout
	boil_loop = _loop_on(bench.get("_pot"), "boiling")

	# hands: shelf take, then emptying the handful
	GameState.set_carry("ing", "acorn")
	await get_tree().create_timer(0.1).timeout
	checks += 1; fails += _expect(_shots("take_dry") >= 1, "taking a handful plays the dry shelf take")
	GameState.clear_carry()
	await get_tree().create_timer(0.1).timeout
	checks += 1; fails += _expect(_shots("dump") >= 1, "emptying the handful plays dump")

	# ant venom is a liquid: it pours, it does not rattle (old pour shots freed
	# first: the water pour clip can expire between exact counts)
	for c in find_children("Sfx_pour", "AudioStreamPlayer3D", true, false):
		c.queue_free()
	await get_tree().process_frame
	var pour_n := _shots("pour")
	var dump_n := _shots("dump")
	GameState.set_carry("ing", "venom")
	GameState.clear_carry()
	await get_tree().create_timer(0.1).timeout
	checks += 1; fails += _expect(_shots("pour") == pour_n + 1, "venom empties with a pour")
	checks += 1; fails += _expect(_shots("dump") == dump_n, "venom never plays the dry dump")

	# tools in hand: pickup clink, put-back knock (global carry watcher)
	GameState.set_carry("ladle")
	await get_tree().create_timer(0.1).timeout
	checks += 1; fails += _expect(_shots("tool_up") >= 1, "taking a tool plays tool_up")
	GameState.clear_carry()
	await get_tree().create_timer(0.1).timeout
	checks += 1; fails += _expect(_shots("tool_down") >= 1, "returning a tool plays tool_down")

	# music: menu track lands on the Music bus
	Sfx.play_music("menu")
	await get_tree().create_timer(0.1).timeout
	var mp: AudioStreamPlayer = Sfx.get_node_or_null("Music_menu")
	checks += 1; fails += _expect(mp != null and mp.bus == &"Music" and mp.playing,
		"menu music plays on the Music bus")
	Sfx.play_music("")

	# H: flipping the hourglass is the dry shelf knock (old shelf shots cleared
	# first: the clip is short and could expire mid-count)
	for c in find_children("Sfx_shelf", "AudioStreamPlayer3D", true, false):
		c.queue_free()
	await get_tree().process_frame
	bench.bench_turn()
	await get_tree().create_timer(0.1).timeout
	checks += 1; fails += _expect(_shots("shelf") >= 1, "hourglass flip plays shelf")

	# animated drain: the stream probe voices the pour into the flask
	bench.bench_turn()
	bench.anim_enabled = true
	bench.bench_drain()
	await get_tree().create_timer(0.15).timeout
	checks += 1; fails += _expect(_shots("drain") >= 1, "draining into a flask plays drain")
	await get_tree().create_timer(2.0).timeout
	bench.anim_enabled = false

	# dousing the fire fades its loop out and frees it
	bench.bench_set_fire(false)
	await get_tree().create_timer(0.7).timeout
	checks += 1; fails += _expect(not is_instance_valid(fire_loop), "doused fire loop is freed")
	checks += 1; fails += _expect(not is_instance_valid(boil_loop), "boiling loop stops with the fire")

	# water-only splash still voices the drain (old drain shots cleared first,
	# so the check proves a NEW one was spawned)
	for c in find_children("Sfx_drain", "AudioStreamPlayer3D", true, false):
		c.queue_free()
	await get_tree().process_frame
	bench.bench_reset()
	GameState.set_carry("water")
	bench.interact(null)
	await get_tree().create_timer(0.1).timeout
	bench.bench_drain()
	await get_tree().create_timer(0.1).timeout
	checks += 1; fails += _expect(_shots("drain") >= 1, "splashing plain water plays drain too")

	_done()