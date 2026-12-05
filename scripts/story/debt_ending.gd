extends Node
## «Конец сюжета» (Сюжет.docx): at the deadline — data/cutscenes.json "debt",
## Saturday 18:00 — the casino gang walks into the tavern for its 200 pints.
## Both endings are final, as in the scenario: «Конец», the credits, the menu.
##   Good (200 or more): «Хей-хей, родной…»; the hero throws the bag of pints
##     with his line; = 200: «Молодец…», (he picks it up), «Знай: мы за тобой
##     следим»; > 200: (he laughs) «Ты интересный гномик…», (keeps only 200, the
##     rest comes back), «В следующий раз не ставь ставки…». The gang leaves.
##   Bad (less): the gang brings wooden clubs; the hero begs; «Плохо… дружок»;
##     one of the gnomes hits him; ringing ears, everything muffled, the line
##     barely heard: «Ты разочаровал нас ВСЕХ»; the last blow — black.
## Space / Esc skips straight to the outcome. Lives in scenes/main.tscn.
## The whole hall is frozen meanwhile (GameState.ui_open, guests hidden).

signal finished(paid: bool)

const Stage := preload("res://scripts/story/stage.gd")
const CutsceneLayer := preload("res://scripts/story/cutscene_layer.gd")
const MENU := "res://scenes/start_menu.tscn"

var fired := false
var running := false
var go_to_menu := true    # tests stay in the level
var cs: CutsceneLayer

var _cam: Camera3D
var _cam_home := Transform3D()   # where the head was before the club
var _actors: Array = []
var _boss
var _thugs: Array = []
var _hidden: Array = []          # [node, visible, process_mode]
var _customers_were := false
var _taken := false
var _player: Node3D
var _door_c := Vector3.ZERO
var _in := Vector3.BACK          # from the door into the hall
var _floor := 0.0
var _hero_at := Vector3.ZERO
var _eye := 1.0


func _ready() -> void:
	add_to_group("debt_deadline")


func debt() -> Dictionary:
	return GameData.cutscenes.get("debt", {})


func amount() -> int:
	return int(debt().get("amount", 200))


func line(id: String) -> Variant:
	return debt().get("lines", {}).get(id, [])


## Has the clock reached the deadline (the due day's hour, or any later day)?
func is_due(dc: Node) -> bool:
	var day := int(debt().get("day", 5))
	var minute := int(debt().get("hour", 18)) * 60
	return int(dc.day) > day or (int(dc.day) == day and int(dc.minute) >= minute)


func _process(delta: float) -> void:
	_feed_ring(delta)
	if fired or running or not GameState.in_game or GameState.ui_open:
		return
	var dc := get_node_or_null("/root/DayClock")
	if dc != null and is_due(dc):
		start()


func start() -> void:
	if running:
		return
	fired = true
	running = true
	_taken = false
	var paid := GameState.money >= amount()
	var extra := GameState.money > amount()
	GameState.ui_open = true
	cs = CutsceneLayer.new()
	add_child(cs)
	await _play(paid, extra)
	_outcome(paid)


func _play(paid: bool, extra: bool) -> void:
	cs.set_black(0.0)
	await cs.fade(1.0, 0.5)
	_stage(paid)
	if cs.skipped: return
	Stage.sfx(self, "door_bell", _door_c)
	Stage.sfx(self, "door", _door_c)
	cs.fade(0.0, 0.9)
	await cs.wait(0.5)
	if cs.skipped: return
	# they walk in: the boss in front, his two behind
	var side := _in.cross(Vector3.UP).normalized()
	var to_door := -_in
	var boss_stop := _hero_at + to_door * 1.25
	var secs: float = _boss.walk_to(boss_stop, 1.0)
	for i in _thugs.size():
		var s := -1.0 if i == 0 else 1.0
		_thugs[i].walk_to(_hero_at + to_door * 1.75 + side * s * 0.6, 1.0)
	_steps(secs)
	await cs.wait(secs + 0.3)
	if cs.skipped: return
	for a in _actors:
		a.face(_hero_at)
	await cs.say_entry(line("greet"))
	if cs.skipped: return
	if paid:
		await _good(extra)
	else:
		await _bad()


func _good(extra: bool) -> void:
	# «(Кидает мешок пинтов)» with his line: it lands at the boss's feet
	var feet: Vector3 = _boss.global_position + (_hero_at - _boss.global_position).normalized() * 0.3
	feet.y = _floor
	var bag := Stage.prop(_scene(), "res://assets/models/money3.glb",
			_cam.global_position + _cam.global_basis * Vector3(0.1, -0.35, -0.45), 0.2, false)
	_actors.append(bag)
	_toss(bag, feet, 0.65)
	var thud := cs.tween()
	thud.tween_interval(0.65)
	thud.tween_callback(func() -> void: Stage.sfx(self, "take_dry", feet))
	await cs.say_entry(line("pay_more" if extra else "pay_exact"))
	if cs.skipped: return
	if extra:
		# «(Смеётся)»
		_boss.laugh(5)
		await cs.say_entry(line("more_a"))
		if cs.skipped: return
		# «(Забирает только 200 пинтов)»: the rest comes back
		await _pick_up(bag)
		if cs.skipped: return
		var back := Stage.prop(_scene(), "res://assets/models/money1.glb",
				_boss.global_position + Vector3(0.0, 0.75, 0.0), 0.12, false)
		_actors.append(back)
		var at_us: Vector3 = _hero_at + (_boss.global_position - _hero_at).normalized() * 0.45
		at_us.y = _floor
		await _toss(back, at_us, 0.55)
		Stage.sfx(self, "take_dry", at_us)
		await cs.wait(0.3)
		await cs.say_entry(line("more_b"))
	else:
		await cs.say_entry(line("exact_a"))
		if cs.skipped: return
		# «(Забирает)»
		await _pick_up(bag)
		if cs.skipped: return
		await cs.say_entry(line("exact_b"))
	if cs.skipped: return
	# they leave the way they came
	var secs := 0.0
	for a in [_boss] + _thugs:
		secs = maxf(secs, a.walk_to(_door_c_floor(), 1.1))
	_steps(secs)
	await cs.wait(maxf(0.6, secs - 0.6))
	Stage.sfx(self, "door", _door_c)
	await cs.fade(1.0, 0.6)
	if cs.skipped: return
	await cs.credits()


## The boss bends for the bag and it is his: the debt is taken here.
func _pick_up(bag: Node3D) -> void:
	_boss.sip_nod()
	_boss.hop(0.05)
	await cs.wait(0.25)
	var hand: Vector3 = _boss.global_position + Vector3(0.0, 0.7, 0.0)
	var tw := cs.tween()
	tw.tween_property(bag, "global_position", hand, 0.3).set_trans(Tween.TRANS_SINE)
	await cs.wait(0.32)
	bag.visible = false
	Stage.sfx(self, "take_dry", hand)
	_take()
	await cs.wait(0.35)


func _bad() -> void:
	await cs.say_entry(line("beg"))
	if cs.skipped: return
	await cs.say_entry(line("bad"))
	if cs.skipped: return
	# «(Подходит гномик главы и дубинкой ударяет нас)»
	var thug = _thugs[0]
	var close := _hero_at - _in * 0.7
	var secs: float = thug.walk_to(close, 1.3)
	_steps(secs)
	await cs.wait(secs + 0.15)
	if cs.skipped: return
	thug.face(_hero_at)
	thug.swing()
	await cs.wait(0.42)
	if cs.skipped: return
	_hit(1.0)
	_muffle(true)
	_ring_start()
	await cs.wait(1.4)
	if cs.skipped: return
	# «(Еле как слышим, шум в ушах)»
	cs.faint(true)
	await cs.say_entry(line("disappoint"), 3.6)
	cs.faint(false)
	if cs.skipped: return
	# «(Последний удар дубинкой)»
	thug.swing()
	await cs.wait(0.42)
	if cs.skipped: return
	Stage.sfx(self, "dump", _cam.global_position)
	cs.set_black(1.0)
	cs.letterbox(false)
	await cs.wait(2.5)
	_ring_stop()
	if cs.skipped: return
	await cs.credits()


## Apply what the scene decided — also when it was skipped half way. Both
## endings close the story: the run is over and the start menu comes up.
func _outcome(paid: bool) -> void:
	_muffle(false)
	_ring_stop()
	if paid:
		_take()
	GameState.in_game = false
	_restore()
	running = false
	finished.emit(paid)
	if go_to_menu:
		get_tree().paused = false
		get_tree().change_scene_to_file(MENU)


## The boss keeps exactly the debt; never twice.
func _take() -> void:
	if _taken:
		return
	_taken = true
	GameState.add_money(-amount())


# --- staging --------------------------------------------------------------------

func _stage(paid: bool) -> void:
	var scene := _scene()
	# the hall holds still: guests and guards out of the shot, no new arrivals,
	# no HUD, no hands
	_customers_were = GameState.customers_enabled
	GameState.customers_enabled = false
	for g in ["customers", "police_officers"]:
		for n in get_tree().get_nodes_in_group(g):
			_hide(n)
	for n in get_tree().root.find_children("*", "CanvasLayer", true, false):
		if n != cs and not cs.is_ancestor_of(n):
			_hide(n)
	_player = get_tree().get_first_node_in_group("player") as Node3D
	var pcam: Camera3D = null
	if _player != null:
		pcam = _player.get_node_or_null("Head/Camera3D") as Camera3D
		var vm := _player.get_node_or_null("Head/Camera3D/VM")
		if vm != null:
			_hide(vm)
		if pcam != null:
			_eye = clampf(pcam.global_position.y - _player.global_position.y, 0.6, 1.8)
	# where: a few steps inside the main door, looking at it
	var door: Node3D = null
	var light: Node3D = null
	if scene != null:
		door = scene.find_child("DoorMain", true, false) as Node3D
		light = scene.find_child("RoomLight", true, false) as Node3D
	var hall := Vector3.ZERO
	if light != null:
		hall = light.global_position
	if door != null:
		var db := PropFit.aabb_of(door)
		_door_c = db.get_center()
	else:
		_door_c = hall + Vector3(0.0, 0.8, 2.6)
	_in = Vector3(hall.x - _door_c.x, 0.0, hall.z - _door_c.z)
	if _in.length() < 0.01:
		_in = Vector3.FORWARD
	_in = _in.normalized()
	var world: World3D = scene.get_world_3d() if scene != null else null
	var probe := _door_c + _in * 1.2
	_floor = Stage.floor_y(world, Vector3(probe.x, _door_c.y, probe.z), 0.15)
	var reach := minf(2.6, Vector3(hall.x - _door_c.x, 0.0, hall.z - _door_c.z).length() + 0.2)
	# the hall gets rearranged: stand where no table is in the gang's way
	_hero_at = _pick_spot(world, maxf(1.8, reach))
	_in = Vector3(_hero_at.x - _door_c.x, 0.0, _hero_at.z - _door_c.z).normalized()
	if _player != null:
		_player.global_position = _hero_at
		_player.rotation.y = atan2(_in.x, _in.z)   # the player's front is −Z
		var head := _player.get_node_or_null("Head") as Node3D
		if head != null:
			head.rotation.x = 0.0
	_cam = Camera3D.new()
	_cam.name = "DebtCamera"
	_cam.fov = pcam.fov if pcam != null else 75.0
	scene.add_child(_cam)
	_cam.global_position = _hero_at + Vector3(0.0, _eye, 0.0)
	_cam.look_at(_door_c + Vector3(0.0, -0.1, 0.0))
	_cam.current = true
	# the gang, already in the doorway when the picture comes back
	var models: Dictionary = GameData.cutscenes.get("models", {})
	var gang_ids: Array = models.get("gang", ["gnom4", "gnom4"])
	var at := _door_c_floor() + _in * 0.35
	var side := _in.cross(Vector3.UP).normalized()
	_boss = Stage.actor(scene, str(models.get("boss", "gnom6")), at,
			float(GameData.cutscenes.get("boss_height", 1.45)))
	_actors.append(_boss)
	for i in 2:
		var s := -1.0 if i == 0 else 1.0
		var t = Stage.actor(scene, str(gang_ids[i % gang_ids.size()]), at - _in * 0.05 + side * s * 0.55)
		_thugs.append(t)
		_actors.append(t)
		if not paid:
			Stage.give_club(t)   # «приходит банда с дубинками из дерева»
	for a in _actors:
		a.face(_hero_at)


## A clear patch of floor a few steps inside the door: no table (chairs
## included) and nothing solid between the door and us, nor where the gang
## stops. The straight line from the door is tried first, then to the sides.
func _pick_spot(world: World3D, base: float) -> Vector3:
	var blocks: Array[AABB] = []
	for t in get_tree().get_nodes_in_group("tables"):
		if t is Node3D and (t as Node3D).is_visible_in_tree():
			blocks.append(PropFit.aabb_of(t).grow(0.15))
	var side := _in.cross(Vector3.UP).normalized()
	var start := _door_c_floor() + _in * 0.35
	var best := _door_c_floor() + _in * base
	var best_score := 1 << 30
	for d in [base, base - 0.3, base + 0.3, base - 0.5, base + 0.6]:
		for o in [0.0, 0.4, -0.4, 0.8, -0.8, 1.2, -1.2]:
			var p: Vector3 = _door_c_floor() + _in * float(d) + side * float(o)
			var score := _blocked(world, blocks, start, p)
			if score < best_score:
				best_score = score
				best = p
			if score == 0:
				return p
	return best


## How much is in the way from the doorway to `to`: the walking lanes of the
## boss and both thugs, at knee and table height.
func _blocked(world: World3D, blocks: Array[AABB], from: Vector3, to: Vector3) -> int:
	var dir := Vector3(to.x - from.x, 0.0, to.z - from.z)
	var side := dir.normalized().cross(Vector3.UP)
	var score := 0
	for lane in [0.0, 0.6, -0.6]:
		var a: Vector3 = from + side * float(lane)
		var b: Vector3 = to + side * float(lane) * 0.5
		for i in 13:
			var q: Vector3 = a.lerp(b, i / 12.0)
			for bx in blocks:
				if q.x > bx.position.x and q.x < bx.end.x and q.z > bx.position.z and q.z < bx.end.z 						and bx.position.y < _floor + 1.2:
					score += 10
					break
		if world != null:
			for h in [0.4, 0.8]:
				var ray := PhysicsRayQueryParameters3D.create(a + Vector3.UP * h, b + Vector3.UP * h)
				if _player is CollisionObject3D:
					ray.exclude = [(_player as CollisionObject3D).get_rid()]
				if not world.direct_space_state.intersect_ray(ray).is_empty():
					score += 1
	return score


## The level this node sits in (scenes/main.tscn), also when a test hosts it.
func _scene() -> Node3D:
	var p := get_parent() as Node3D
	return p if p != null else get_tree().current_scene as Node3D


func _door_c_floor() -> Vector3:
	return Vector3(_door_c.x, _floor, _door_c.z)


func _hide(n: Node) -> void:
	var vis: Variant = n.get("visible")
	_hidden.append([n, vis, n.process_mode])
	if vis != null:
		n.set("visible", false)
	if not (n is CanvasLayer) and str(n.name) != "VM":
		n.process_mode = Node.PROCESS_MODE_DISABLED


func _restore() -> void:
	for a in _actors:
		if is_instance_valid(a):
			a.queue_free()
	_actors.clear()
	_thugs.clear()
	for h in _hidden:
		var n: Node = h[0]
		if not is_instance_valid(n):
			continue
		if h[1] != null:
			n.set("visible", h[1])
		n.process_mode = h[2]
	_hidden.clear()
	if _cam != null and is_instance_valid(_cam):
		_cam.queue_free()
	if _player != null and is_instance_valid(_player):
		var pcam := _player.get_node_or_null("Head/Camera3D") as Camera3D
		if pcam != null:
			pcam.current = true
	GameState.customers_enabled = _customers_were
	GameState.ui_open = false
	if cs != null and is_instance_valid(cs):
		cs.queue_free()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


# --- effects --------------------------------------------------------------------

## A thrown thing in a short arc.
func _toss(n: Node3D, to: Vector3, secs: float) -> void:
	var from := n.global_position
	var tw := cs.tween()
	tw.tween_method(func(k: float) -> void:
		if is_instance_valid(n):
			n.global_position = from.lerp(to, k) + Vector3.UP * sin(k * PI) * 0.35
			n.rotation.x = k * 4.0, 0.0, 1.0, secs)
	await cs.wait(secs)


func _steps(secs: float) -> void:
	var tw := cs.tween()
	var n := int(secs / 0.38)
	for i in n:
		tw.tween_callback(func() -> void:
			# every gnome on the move gets his own steps: only the boss had them,
			# so the two thugs glided in silently
			for a in [_boss] + _thugs:
				if a != null and is_instance_valid(a):
					Stage.sfx(self, "step_stone", (a as Node3D).global_position))
		tw.tween_interval(0.38)


## The club lands: the world lurches and tilts, we sink, red washes over.
func _hit(strength: float) -> void:
	Stage.sfx(self, "dump", _cam.global_position)
	Stage.sfx(self, "tool_down", _cam.global_position)
	cs.flash_red(0.55 * strength, 0.22, 1.2)
	_cam_home = _cam.global_transform
	var home := _cam_home
	var low := home.origin + Vector3(0.0, -0.45 * strength, 0.0)
	var tw := cs.tween()
	tw.tween_method(func(k: float) -> void:
		if not is_instance_valid(_cam):
			return
		var t := home
		t.origin = home.origin.lerp(low, k) + Vector3(randf_range(-1, 1), randf_range(-1, 1), 0.0) * 0.04 * (1.0 - k)
		t.basis = home.basis * Basis(Vector3.FORWARD, deg_to_rad(24.0) * k * strength) \
				* Basis(Vector3.RIGHT, deg_to_rad(-10.0) * k)
		_cam.global_transform = t, 0.0, 1.0, 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_callback(_daze)


## The head comes back up from the club's tilt, then wobbles gently: leaving the
## camera rolled 24° and sunk half a metre made the whole rest of the ending —
## the boss's line and the credits — play sideways.
func _daze() -> void:
	if cs == null or cs.skipped or not is_instance_valid(_cam):
		return
	var from := _cam.global_transform
	var up := cs.tween()
	up.tween_method(func(k: float) -> void:
		if not is_instance_valid(_cam):
			return
		var t := from
		t.origin = from.origin.lerp(_cam_home.origin, k)
		t.basis = from.basis.slerp(_cam_home.basis, k).orthonormalized()
		_cam.global_transform = t, 0.0, 1.0, 1.8).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	up.tween_callback(_sway)


## The dazed sway: a small roll around the now-upright view.
func _sway() -> void:
	if cs == null or cs.skipped or not is_instance_valid(_cam):
		return
	var sway := cs.tween().set_loops(4)
	sway.tween_property(_cam, "rotation:z", 0.05, 0.7).set_trans(Tween.TRANS_SINE).as_relative()
	sway.tween_property(_cam, "rotation:z", -0.05, 0.7).set_trans(Tween.TRANS_SINE).as_relative()


## «Шум в ушах»: the room heard through cotton — a low-pass on the sound and
## music buses — while a thin ringing (made here, on the master bus) sits on
## top and fades. Both are removed however the scene ends.
const MUFFLE_BUSES := ["Sfx", "Music"]
const RING_HZ := 3300.0
const RING_RATE := 22050.0

var _muffled: Array = []          # [bus index, effect] pairs
var _ring: AudioStreamPlayer
var _ring_pb: AudioStreamGeneratorPlayback
var _ring_phase := 0.0
var _ring_vol := 0.0


func _muffle(on: bool) -> void:
	if on and _muffled.is_empty():
		var buses := []
		for b in MUFFLE_BUSES:
			var i := AudioServer.get_bus_index(b)
			if i >= 0:
				buses.append(i)
		if buses.is_empty():
			buses.append(AudioServer.get_bus_index("Master"))
		for i in buses:
			var lp := AudioEffectLowPassFilter.new()
			lp.cutoff_hz = 450.0
			AudioServer.add_bus_effect(i, lp)
			_muffled.append([i, lp])
	elif not on:
		for m in _muffled:
			var i: int = m[0]
			for k in range(AudioServer.get_bus_effect_count(i) - 1, -1, -1):
				if AudioServer.get_bus_effect(i, k) == m[1]:
					AudioServer.remove_bus_effect(i, k)
		_muffled.clear()


func is_muffled() -> bool:
	return not _muffled.is_empty()


func _ring_start() -> void:
	if _ring != null:
		return
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = RING_RATE
	gen.buffer_length = 0.2
	_ring = AudioStreamPlayer.new()
	_ring.name = "EarRing"
	_ring.stream = gen
	_ring.bus = &"Master"
	_ring.volume_db = -16.0
	_ring.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_ring)
	_ring.play()
	_ring_pb = _ring.get_stream_playback() as AudioStreamGeneratorPlayback
	_ring_vol = 1.0


func _ring_stop() -> void:
	if _ring != null and is_instance_valid(_ring):
		_ring.queue_free()
	_ring = null
	_ring_pb = null


func is_ringing() -> bool:
	return _ring != null


## Keep the generator fed: a sine that slowly fades and wavers.
func _feed_ring(delta: float) -> void:
	if _ring_pb == null:
		return
	_ring_vol = maxf(0.15, _ring_vol - delta * 0.1)
	var inc := TAU * RING_HZ / RING_RATE
	for i in _ring_pb.get_frames_available():
		_ring_phase = fmod(_ring_phase + inc, TAU)
		var w := sin(_ring_phase) * 0.25 * _ring_vol
		_ring_pb.push_frame(Vector2(w, w))
