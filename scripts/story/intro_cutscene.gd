extends Node3D
## The opening cutscene (Сюжет.docx, «Начало»), played after Играть:
##   1. the «Дуб казино» entrance at night, a slow 5 s push in;
##   2. hard cut: the hero at a candle-lit table with the bad gnomes, his ~100
##      pints raked away; he begs, the boss thinks… and sets the debt: 200 pints,
##      end of the week, 18:00;
##   3. the hero is thrown out into the street and decides to go back to his old
##      trade — potions and butterflies;
##   4. the game logo, then the tavern (scenes/main.tscn).
## Space / Esc skips straight to the tavern. All lines: data/cutscenes.json.
## The run itself was started by the menu (GameState.new_run()); the workweek
## clock stays frozen here through GameState.ui_open.
## The tavern level is requested in the background on the first frame, so its
## asset load runs alongside the acting and the handover is just a scene swap.

const Stage := preload("res://scripts/story/stage.gd")
const MenuArt := preload("res://scripts/ui/menu_art.gd")
const TextBackdrop := preload("res://scripts/ui/text_backdrop.gd")
const CutsceneLayer := preload("res://scripts/story/cutscene_layer.gd")
const NEXT_SCENE := "res://scenes/main.tscn"
const MAP := "res://scenes/tavern/map.tscn"
const DOOR := "res://scenes/tavern/door_main.tscn"
const SET_SCALE := 0.75                       # the level's World node scale
const DOOR_AT := Vector3(0.5682, 0.86205, 2.657175)  # the main door, world space
const TABLE_AT := Vector3(60.0, 0.0, 0.0)    # the casino table, far from the street

var cs: CutsceneLayer
var finished := false
var next_scene := NEXT_SCENE   # tests point this elsewhere

var _cam: Camera3D
var _street: Node3D
var _hall: Node3D
var _door: Node3D
var _hero      # StageActor (scripts/story/stage_actor.gd)
var _boss
var _gang: Array = []
var _hero_pile: Node3D
var _boss_pile: Node3D
var _seat_hero := Vector3.ZERO
var _door_c := DOOR_AT     # the door's visual centre (its node sits on the hinge)
var _street_y := 0.0


func _ready() -> void:
	GameState.ui_open = true
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	_music("boss")
	_environment()
	_cam = Camera3D.new()
	_cam.fov = 55.0
	add_child(_cam)
	_cam.current = true
	_build_street()
	_build_hall()
	cs = CutsceneLayer.new()
	add_child(cs)
	cs.set_black(1.0)
	if next_scene != "":
		# the level's files load on worker threads while the cutscene plays; the
		# request goes one frame late so the intro's own sets get the disk first
		_request_level.call_deferred()
	_run.call_deferred()


func _request_level() -> void:
	ResourceLoader.load_threaded_request(next_scene)


func cfg() -> Dictionary:
	return GameData.cutscenes.get("intro", {})


func line(id: String) -> Variant:
	return cfg().get("lines", {}).get(id, [])


func _run() -> void:
	await _play()
	_finish()


func _play() -> void:
	var d := _door_c
	# --- 1. the entrance, slowly ----------------------------------------------
	_show(_street)
	var secs := float(cfg().get("entrance_seconds", 5.0))
	_shot(d + Vector3(0.0, 0.25, 6.6), d + Vector3(0.0, 0.45, 0.0))
	_move(d + Vector3(0.0, 0.3, 2.9), secs)
	cs.fade(0.0, 1.2)
	await cs.wait(secs)
	if cs.skipped: return

	# --- 2. hard cut to the table ----------------------------------------------
	_show(_hall)
	var c := TABLE_AT
	_shot(c + Vector3(1.7, 1.35, 1.6), c + Vector3(0.0, 0.62, 0.0))
	_move(c + Vector3(1.15, 1.22, 1.9), 4.5, Tween.TRANS_LINEAR)
	await cs.wait(1.3)
	if cs.skipped: return
	# the hero's pile slides across to the boss: the last ~100 pints are gone
	for g in _gang:
		g.laugh(3)
		Stage.sfx(self, "chair", g.global_position)
	Stage.sfx(self, "take_dry", _hero_pile.global_position)
	var rake := cs.tween()
	rake.tween_property(_hero_pile, "global_position", _boss_pile.global_position + Vector3(0.12, 0.0, 0.05), 1.1) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	await cs.wait(1.4)
	if cs.skipped: return
	_boss.laugh(2)
	Stage.sfx(self, "chair", _boss.global_position)
	await cs.wait(0.9)
	if cs.skipped: return

	# the hero cries
	var hero_head: Vector3 = _hero.global_position + Vector3(0.0, 0.8, 0.0)
	_shot(c + Vector3(0.45, 1.0, -0.15), hero_head)
	_move(c + Vector3(0.3, 1.0, -0.03), 5.0)
	_hero.sob(4)
	Stage.sfx(self, "chair", _hero.global_position)
	await cs.wait(0.6)
	await cs.say_entry(line("plea"))
	if cs.skipped: return

	# the boss thinks…
	var boss_head: Vector3 = _boss.global_position + Vector3(0.0, 0.95, 0.0)
	_shot(_seat_hero + Vector3(0.35, 1.2, 0.45), boss_head)
	_move(_seat_hero + Vector3(0.35, 1.2, 0.2), 7.0)
	await cs.say_entry(line("think_a"))
	await cs.wait(2.0)            # «пауза (2 сек)»
	await cs.say_entry(line("think_b"))
	if cs.skipped: return

	_shot(c + Vector3(-0.4, 1.0, -0.1), hero_head)
	_hero.hop(0.05)
	await cs.say_entry(line("promise"))
	if cs.skipped: return

	_shot(_seat_hero + Vector3(-0.3, 1.15, 0.5), boss_head)
	_move(_seat_hero + Vector3(-0.3, 1.1, 0.3), 5.0)
	_boss.sip_nod()
	await cs.say_entry(line("deadline"))
	if cs.skipped: return

	# --- 3. thrown out into the street ------------------------------------------
	_show(_street)
	_seat_out()
	var out_at := Vector3(d.x + 0.35, _street_y, d.z + 2.0)
	_shot(Vector3(d.x + 2.6, _street_y + 0.9, d.z + 3.6), Vector3(d.x + 0.2, _street_y + 0.45, d.z + 1.2))
	# the door bursts open on him (the wall behind it is solid: it only kicks)
	Stage.sfx(self, "door", d)
	var kick := cs.tween()
	kick.tween_property(_door, "rotation:y", _door.rotation.y + 0.35, 0.12)
	kick.tween_property(_door, "rotation:y", _door.rotation.y, 0.35).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	_hero.global_position = Vector3(d.x, _street_y + 0.25, d.z + 0.3)
	_hero.face(out_at + Vector3(0.0, 0.0, 1.0))
	var fly := cs.tween()
	fly.set_parallel(true)
	fly.tween_property(_hero, "global_position:x", out_at.x, 0.7)
	fly.tween_property(_hero, "global_position:z", out_at.z, 0.7)
	fly.tween_property(_hero, "rotation:x", deg_to_rad(80.0), 0.7)
	var arc := cs.tween()
	arc.tween_property(_hero, "global_position:y", _street_y + 0.8, 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	arc.tween_property(_hero, "global_position:y", _street_y + 0.08, 0.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	await cs.wait(0.72)
	if cs.skipped: return
	Stage.sfx(self, "dump", out_at)
	_shake(0.05, 0.25)
	await cs.wait(1.4)
	if cs.skipped: return
	# he gets up, alone in the dark
	var up := cs.tween()
	up.tween_property(_hero, "rotation:x", 0.0, 0.9).set_trans(Tween.TRANS_SINE)
	up.parallel().tween_property(_hero, "global_position:y", _street_y, 0.9)
	await cs.wait(1.0)
	if cs.skipped: return
	var cam_at := out_at + Vector3(0.9, 0.95, 1.9)
	_hero.face(cam_at)
	var face_at: Vector3 = _hero.global_position + Vector3(0.0, 0.85, 0.0)
	_shot(cam_at, face_at)
	_move(cam_at + Vector3(-0.3, -0.05, -0.6), 11.0)
	_hero.sob(2)
	await cs.say_entry(line("alone_a"))
	await cs.say_entry(line("alone_b"))
	await cs.wait(2.0)            # «пауза (2 сек)»
	await cs.say_entry(line("alone_c"))
	if cs.skipped: return

	# --- 4. the game logo -------------------------------------------------------
	await cs.fade(1.0, 0.9)
	cs.letterbox(false)
	_music("ingame")
	await cs.card(MenuArt.GAME_LOGO, "", 2.4, 440.0)


func _finish() -> void:
	if finished:
		return
	finished = true
	cs.set_black(1.0)
	GameState.ui_open = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_music("ingame")
	if next_scene != "":
		var packed := await _level(next_scene)
		if packed != null:
			get_tree().change_scene_to_packed(packed)
		else:
			get_tree().change_scene_to_file(next_scene)


## The level requested in _ready. Usually the load finished long ago, and this
## hands back the packed scene at once; if the cutscene was skipped in its first
## seconds the loader may still be running, so the black frame waits for it.
func _level(path: String) -> PackedScene:
	var st := ResourceLoader.load_threaded_get_status(path)
	while st == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		await get_tree().process_frame
		st = ResourceLoader.load_threaded_get_status(path)
	if st == ResourceLoader.THREAD_LOAD_LOADED:
		return ResourceLoader.load_threaded_get(path) as PackedScene
	return null


# --- sets ---------------------------------------------------------------------

func _environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.015, 0.018, 0.035)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.32, 0.36, 0.55)
	env.ambient_light_energy = 0.35
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color(0.05, 0.06, 0.1)
	env.fog_density = 0.035
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var moon := DirectionalLight3D.new()
	moon.light_color = Color(0.55, 0.62, 0.95)
	moon.light_energy = 0.22
	moon.rotation_degrees = Vector3(-38.0, 25.0, 0.0)
	add_child(moon)


## The street in front of the casino: the level's building and its round door,
## two torches, the casino's name over the door, dark ground.
func _build_street() -> void:
	_street = Node3D.new()
	_street.name = "Street"
	add_child(_street)
	var block := Node3D.new()
	block.scale = Vector3.ONE * SET_SCALE
	_street.add_child(block)
	if ResourceLoader.exists(MAP):
		block.add_child((load(MAP) as PackedScene).instantiate())
	_door = (load(DOOR) as PackedScene).instantiate()
	_door.transform = Transform3D(Basis(Vector3.UP, PI), DOOR_AT / SET_SCALE)
	block.add_child(_door)
	var db := PropFit.aabb_of(_door)
	_door_c = db.get_center()
	_door_c.z = db.end.z
	_street_y = 0.0
	Stage.ground(_street, Vector3(0.0, _street_y - 0.01, 8.0), 40.0, Color(0.09, 0.075, 0.06))
	var half := maxf(0.5, db.size.x * 0.5)
	for side in [-1.0, 1.0]:
		Stage.torch(_street, Vector3(_door_c.x + side * (half + 0.35), _door_c.y - 0.1, _door_c.z + 0.05))
	var sign := Label3D.new()
	sign.name = "CasinoSign"
	sign.text = str(cfg().get("casino_name", "«Дуб казино»"))
	sign.font_size = 64
	sign.outline_size = 12
	sign.pixel_size = 0.0035
	sign.modulate = Color(1.0, 0.86, 0.55)
	sign.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_street.add_child(sign)
	sign.global_position = Vector3(_door_c.x, db.end.y + 0.3, _door_c.z + 0.2)
	TextBackdrop.attach(_street, sign)


## The casino's back room: a candle-lit table in the dark, the hero with his
## pile, the boss with his, two of the gang on stools around.
func _build_hall() -> void:
	_hall = Node3D.new()
	_hall.name = "Casino"
	add_child(_hall)
	var c := TABLE_AT
	Stage.ground(_hall, c + Vector3(0.0, -0.005, 0.0), 9.0, Color(0.16, 0.11, 0.07))
	# the plank ends well short of the stools: knees under it, bodies clear of it
	var table := Stage.table(_hall, "res://assets/models/stol.glb", c, 1.0, 0.62)
	var top := Stage.top_of(table)
	var seats := {
		"hero": Vector3(0.0, 0.0, 0.8), "boss": Vector3(0.0, 0.0, -0.8),
		"g0": Vector3(0.8, 0.0, 0.0), "g1": Vector3(-0.8, 0.0, 0.0),
	}
	var models: Dictionary = GameData.cutscenes.get("models", {})
	var gang_ids: Array = models.get("gang", ["gnom4", "gnom4"])
	for key in seats:
		var at: Vector3 = c + seats[key]
		var stool := Stage.prop(_hall, "res://assets/models/stul.glb", at, 0.42)
		var seat_top := Stage.top_of(stool)
		var id := str(models.get("hero", "gnom3"))
		var h := 1.3
		if key == "boss":
			id = str(models.get("boss", "gnom6"))
			h = float(GameData.cutscenes.get("boss_height", 1.45))
		elif key.begins_with("g"):
			id = str(gang_ids[int(key.substr(1)) % gang_ids.size()])
		var a = Stage.actor(_hall, id, at, h)
		a.face(c)
		a.seat(seat_top)
		match key:
			"hero":
				_hero = a
				_seat_hero = at
			"boss":
				_boss = a
			_:
				_gang.append(a)
	for side in [-1.0, 1.0]:
		var cp := c + Vector3(side * 0.26, top, -0.12)
		Stage.prop(_hall, "res://assets/models/svecha.glb", cp, 0.16)
		Stage.light(_hall, cp + Vector3(0.0, 0.45, 0.0), Color(1.0, 0.66, 0.32), 0.6, 3.4)
	_hero_pile = Stage.prop(_hall, "res://assets/models/money2.glb", c + Vector3(0.05, top, 0.3), 0.14, false)
	_boss_pile = Stage.prop(_hall, "res://assets/models/money3.glb", c + Vector3(-0.05, top, -0.32), 0.18, false)
	Stage.prop(_hall, "res://assets/models/book (1).glb", c + Vector3(0.24, top, 0.12), 0.2, false, 0.4)
	Stage.prop(_hall, "res://assets/models/money1.glb", c + Vector3(0.32, top, -0.2), 0.1, false)


## Leaving the table: everybody stands, the hall set is hidden, the hero and one
## thug move to the street.
func _seat_out() -> void:
	for a in [_hero, _boss] + _gang:
		a.stand()
	_hero.reparent(_street)


func _show(which: Node3D) -> void:
	_street.visible = which == _street
	_hall.visible = which == _hall


# --- camera -------------------------------------------------------------------

var _aim := Vector3.ZERO
var _move_tw: Tween


## Cut: a new framing. Any travel still running from the last shot stops here,
## or its final step would yank the camera back across the cut.
func _shot(from: Vector3, at: Vector3) -> void:
	if _move_tw != null and _move_tw.is_valid():
		_move_tw.kill()
	_cam.global_position = from
	_aim = at
	_cam.look_at(at)


## Slow travel, still framed on the shot's aim point.
func _move(to: Vector3, secs: float, trans := Tween.TRANS_SINE) -> void:
	if _move_tw != null and _move_tw.is_valid():
		_move_tw.kill()
	var from := _cam.global_position
	_move_tw = cs.tween()
	_move_tw.tween_method(func(k: float) -> void:
		if not is_instance_valid(_cam):
			return
		_cam.global_position = from.lerp(to, k)
		if _cam.global_position.distance_to(_aim) > 0.01:
			_cam.look_at(_aim), 0.0, 1.0, secs).set_trans(trans).set_ease(Tween.EASE_IN_OUT)


func _shake(amount: float, secs: float) -> void:
	var home := _cam.global_position
	var tw := cs.tween()
	var steps := 6
	for i in steps:
		var k := 1.0 - float(i) / steps
		tw.tween_property(_cam, "global_position",
				home + Vector3(randf_range(-1, 1), randf_range(-1, 1), 0.0) * amount * k, secs / steps)
	tw.tween_property(_cam, "global_position", home, 0.05)


func _music(id: String) -> void:
	var sfx := get_node_or_null("/root/Sfx")
	if sfx != null and sfx.has_method("play_music"):
		sfx.play_music(id)
