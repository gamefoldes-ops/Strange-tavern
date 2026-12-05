extends Interactable
## Horizontal ferment cask (assets/models/superboshka.glb — barrel + tap, already
## modelled lying on its side). Bring the bucket of WORT you scooped at the kettle
## and pour it into the bung hole; the empty bucket stays in your hands for the
## next trip. Wort alone never ferments: you have to pitch YEAST.
## Pitch whenever you like once the cask has at least one bucket in it — a full
## cask gives a full keg, an early pitch gives a smaller one. The average wort
## quality of the buckets decides whether the run taps as beer or as spoiled beer.
## The cask itself is bolted to the floor: only KEGS get carried around.

enum S { IDLE, NEEDS_YEAST, FERMENTING, READY }

const BARREL_TARGET := 1.0    # longest dimension of the cask, metres
const C_WORT := Color(0.75, 0.55, 0.18)
const C_BEER := Color(0.68, 0.44, 0.1)
const C_BEER_BAD := Color(0.36, 0.33, 0.22)   # spoiled run: murky, grey-green
const C_FOAM := Color(0.93, 0.9, 0.78)

@export var model_yaw := 0.0   # rotate the cask so the tap faces you in the room

var state: int = S.IDLE
var ferment_left := 0.0
var quality := 0.0
var style := "lager"
var capacity := 6         # wort buckets the cask holds before it ferments
var fills_left := 0       # buckets still needed to fill it
var kegs_left := 0        # kegs the finished run still holds (3 buckets = 1 keg)

var _quality_sum := 0.0
var _fills_done := 0
var _batches_in := 0      # buckets of wort the run was sealed with (scales the keg)
var _good := true
var _beer_col := C_BEER

var _model: Node3D
var hand_placed := false   # the cask was placed by hand in the level: viewport wins
var _barrel_mesh: MeshInstance3D
var _tap_mesh: MeshInstance3D
var _bung: Node3D
var _bung_foam: MeshInstance3D
var _stream: CPUParticles3D
var _bubbles: CPUParticles3D
var _dispense: CPUParticles3D


func _init() -> void:
	add_to_group("ferment_barrels")
	prompt_text = "Бочка"
	highlight_enabled = false  # big furniture: only small props flash


func _ready() -> void:
	super._ready()
	capacity = maxi(1, int(GameData.bp("buckets_per_kettle", 3.0) * GameData.bp("kettles_per_barrel", 2.0)))
	fills_left = capacity
	_model = $Model
	hand_placed = PropFit.authored(_model)
	# model_yaw stacks on whatever rotation the cask was authored with in the
	# scene, so turning it in the editor and tuning the export both work. A cask
	# he rotated himself is already turned: adding the export on top would spin
	# the tap to the far side.
	if not hand_placed:
		_model.rotation.y += deg_to_rad(model_yaw)
	_find_parts()
	_fit()
	_build_marks()


func _find_parts() -> void:
	# Don't trust node names: Godot's GLB importer may rename "Cylinder.001".
	# The cask body is the mesh with the largest world volume; anything else
	# attached to the model is the tap/spout.
	var meshes: Array = []
	for mi in _model.find_children("*", "MeshInstance3D", true, false):
		meshes.append(mi)
	if meshes.is_empty():
		return
	var body: MeshInstance3D = meshes[0]
	var body_v := _world_aabb(body).get_volume()
	for mi in meshes:
		var v := _world_aabb(mi).get_volume()
		if v > body_v:
			body_v = v
			body = mi
	_barrel_mesh = body
	for mi in meshes:
		if mi != body:
			_tap_mesh = mi
			break


func _fit() -> void:
	# measure the whole model's world AABB and correct scale empirically so the
	# cask reads at BARREL_TARGET regardless of the glb's baked units
	var box := _model_aabb()
	var longest: float = maxf(box.size.x, maxf(box.size.y, box.size.z))
	if longest <= 0.001:
		return
	if not hand_placed:
		_model.scale *= BARREL_TARGET / longest
		box = _model_aabb()
		# Anchor the model UNDER THIS BARREL'S ROOT, not world 0,0: put its horizontal
		# centre on the root x/z and drop its bottom onto the root floor. (Using the
		# bare -center here made every cask collapse to the origin — the reported bug.)
		var c := box.get_center()
		var root := global_position
		_model.global_position += Vector3(root.x - c.x, root.y - box.position.y, root.z - c.z)
	box = _model_aabb()
	var shape := BoxShape3D.new()
	# the AABB is in world metres, the body hangs under this node: undo the root's
	# own scale so a barrel resized in the editor still gets a matching collider
	var gs := global_transform.basis.get_scale()
	shape.size = Vector3(
		box.size.x / maxf(0.01, absf(gs.x)), box.size.y / maxf(0.01, absf(gs.y)),
		box.size.z / maxf(0.01, absf(gs.z))) * 1.05
	var col := PropFit.collider_under(self)
	col.shape = shape
	col.global_position = box.get_center()


func _model_aabb() -> AABB:
	var out := AABB()
	var first := true
	for mi in _model.find_children("*", "MeshInstance3D", true, false):
		var a := _world_aabb(mi)
		if first:
			out = a
			first = false
		else:
			out = out.merge(a)
	return out


func _world_aabb(mi: MeshInstance3D) -> AABB:
	var a := mi.get_aabb()
	var gt := mi.global_transform
	var res := AABB(gt * a.position, Vector3.ZERO)
	for i in 8:
		res = res.expand(gt * a.get_endpoint(i))
	return res


func _build_marks() -> void:
	_bung = Node3D.new()
	add_child(_bung)
	# the bung sits on top of the cask, a third of the way from the tap end
	var box := _model_aabb()
	_bung.position = Vector3(box.size.x * 0.28, box.end.y - 0.02, 0)
	_bung_foam = MeshInstance3D.new()
	var m := CylinderMesh.new()
	m.top_radius = BARREL_TARGET * 0.09
	m.bottom_radius = BARREL_TARGET * 0.09
	m.height = 0.02
	_bung_foam.mesh = m
	_bung_foam.material_override = PsxTex.psx_material(PsxTex.foam(555, 32, 26), C_FOAM)
	_bung_foam.visible = false
	_bung.add_child(_bung_foam)

	# wort poured into the bung
	_stream = _particles(26, Color(0.8, 0.6, 0.25, 0.9), Vector3(0, -2.2, 0), 0.8, Vector3(0, 0.7, 0), true, 6.0)
	_stream.position = _bung.position + Vector3(0, 0.35, 0)
	# yeast bubbling out of the airlock while fermenting
	_bubbles = _particles(10, Color(1, 1, 1, 0.6), Vector3(0, 1.1, 0), 1.0, Vector3(0, 0.25, 0), false, 4.0)
	_bubbles.position = _bung.position + Vector3(0, 0.02, 0)
	_bubbles.emitting = false
	# beer from the tap when serving
	_dispense = _particles(20, Color(0.85, 0.62, 0.2, 0.95), Vector3(0, -3.2, 0), 0.7, Vector3(0, 0.4, 0), true, 3.0)
	if _tap_mesh != null:
		_dispense.global_position = _tap_mesh.global_position + Vector3(0, -0.05, 0)
	else:
		_dispense.position = _bung.position + Vector3(0, -0.4, 0)


func _particles(amount: int, color: Color, grav: Vector3, life: float, vel: Vector3, burst: bool, spread: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	p.one_shot = burst
	p.explosiveness = 1.0 if burst else 0.0
	p.direction = vel
	p.spread = spread
	p.gravity = grav
	p.initial_velocity_min = vel.length() * 0.6
	p.initial_velocity_max = vel.length() * 1.3
	p.scale_amount_min = 0.02
	p.scale_amount_max = 0.05
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	p.material_override = mat
	add_child(p)
	return p


func get_prompt() -> String:
	match state:
		S.NEEDS_YEAST:
			if GameState.carry == "yeast":
				return "Всыпать дрожжи и поставить бродить (E)  ·  %s" % GameData.product_name(style)
			return "Бочка полна (%s) — нужны дрожжи из кадки" % GameData.product_name(style)
		S.FERMENTING:
			return "Бродит… %d%%  ·  %s  ·  качество %d%%" % [
				int(100.0 * _progress()), GameData.product_name(style), int(100.0 * quality)]
		S.READY:
			if GameState.carry != "":
				return "Кег готов (%s) — освободи руки (G), чтобы снять его" % GameData.product_name(style)
			var what := "Снять кег (E)" if _good else "Снять кег с кислятиной (E)"
			var more := "" if kegs_left <= 1 else "  ·  в бочке ещё %d" % (kegs_left - 1)
			return "%s  ·  %s  ·  качество %d%%  ·  неси на стеллаж за стойкой%s" % [
				what, GameData.product_name(style), int(100.0 * quality), more]
		_:
			if GameState.carry == "yeast" and _fills_done > 0:
				return "Всыпать дрожжи в %d/%d ведёр и начать (E)  ·  долить потом нельзя" % [
					_fills_done, capacity]
			if GameState.carry == "wort":
				var tail := "  ·  дрожжи в руках = забродит сейчас" if _fills_done > 0 else ""
				return "Залить ведро сусла  %d/%d (E)%s" % [_fills_done + 1, capacity, tail]
			if _fills_done > 0:
				return "В бочке %d/%d ведёр сусла (%s)  ·  долей ещё или всыпь дрожжи" % [
					_fills_done, capacity, GameData.product_name(style)]
			return "Пустая бочка: нужно %d ведр(а) сусла — зачерпни в котле" % fills_left


## Always-on status for the HUD: a 150 s ferment had no indicator unless you
## stood aiming at the cask.
func brew_status() -> String:
	match state:
		S.NEEDS_YEAST:
			return "Бочка: полна — всыпь дрожжи"
		S.FERMENTING:
			return "Бочка: бродит %d%% · ещё %d с" % [int(100.0 * _progress()), ceili(ferment_left)]
		S.READY:
			return "Бочка: пиво готово — снимай кег пустыми руками"
		_:
			if _fills_done > 0:
				return "Бочка: сусло %d/%d" % [_fills_done, capacity]
	return ""


func interact(_player: Node) -> void:
	match state:
		# Filling and pitching share one branch: yeast works on a FULL cask and on
		# a cask that holds a single bucket — the run just comes out smaller.
		S.IDLE, S.NEEDS_YEAST:
			if GameState.carry == "yeast":
				if _fills_done <= 0:
					GameState.say("Пустая бочка: сначала ведро сусла из котла.")
					return
				GameState.clear_carry()
				quality = _quality_sum / float(maxi(1, _fills_done))
				_good = quality >= GameData.bp("good_beer_quality", 0.7)
				_start_ferment()
			elif GameState.carry == "wort":
				if fills_left <= 0:
					GameState.say("Бочка полна. Всыпь дрожжи — возьми кадку с дрожжами.")
					return
				var s: String = GameState.carry_style
				var q: float = GameState.carry_quality
				# the wort goes in, the bucket stays in your hands for the next trip
				GameState.set_carry("bucket")
				_add_bucket(s, q)
			else:
				if fills_left <= 0:
					GameState.say("Бочка полна — всыпь дрожжи из кадки.")
				else:
					GameState.say("Нужно ведро сусла из котла.")
		S.READY:
			# the keg goes into your hands: tapping with something held used to
			# silently delete whatever you were carrying
			if GameState.carry != "":
				GameState.say("Руки заняты — положи (G), потом снимай кег.")
				return
			_tap_beer()
		_:
			GameState.say("Рано — пиво ещё бродит.")


func _add_bucket(wort_style: String, q: float) -> void:
	if wort_style != "":
		style = wort_style
	_quality_sum += clampf(q, 0.0, 1.0)
	_fills_done += 1
	fills_left -= 1
	_stream.restart()
	if fills_left <= 0:
		state = S.NEEDS_YEAST
		quality = _quality_sum / float(maxi(1, _fills_done))
		_good = quality >= GameData.bp("good_beer_quality", 0.7)
		_bung_foam.visible = true
		_bung_foam.material_override.albedo_color = C_WORT
		var note := "качество %d%%" % int(100.0 * quality)
		if _good:
			GameState.say("Бочка полна (%s, %s). Всыпь дрожжи." % [GameData.product_name(style), note])
		else:
			GameState.say("Бочка полна (%s, %s — пена убегала!). Всыпь дрожжи." % [
				GameData.product_name(style), note])


func _start_ferment() -> void:
	state = S.FERMENTING
	_batches_in = capacity - fills_left   # buckets actually in, cheat fills included
	ferment_left = GameData.bp("ferment_seconds", 150.0)
	_beer_col = C_BEER if _good else C_BEER_BAD
	_bung_foam.visible = true
	_bung_foam.material_override.albedo_color = C_WORT
	_bubbles.emitting = true
	var less := "" if _fills_done >= capacity else " Бочка неполная (%d/%d ведёр) — кег выйдет поменьше." % [
		_fills_done, capacity]
	GameState.say("Дрожжи всыпаны. %s бродит ~%d мин.%s" % [
		GameData.product_name(style), ceili(GameData.bp("ferment_seconds", 150.0) / 60.0), less])


# cheat/test: fill a whole cask in one call (bypasses the bucket-by-bucket carry).
# It still stops at NEEDS_YEAST so the yeast step stays exercised.
func receive_wort(wort_style: String, q: float) -> void:
	fills_left = 1
	_add_bucket(wort_style, q)


## A finished cask is not "4 units of beer" in a grid: you pull KEGS off the tap
## into your hands, one at a time. Three buckets of wort (half a cask) make one
## keg, a full cask makes two, and each keg pours `keg_servings` mugs. A keg is
## heavy, so it slows you down on the way to the rack behind the counter.
func _tap_beer() -> void:
	var per := maxi(1, int(GameData.bp("buckets_per_keg", 3.0)))
	if kegs_left <= 0:
		kegs_left = maxi(1, int(round(float(maxi(1, _batches_in)) / float(per))))
	var base := maxi(1, int(GameData.bp("keg_servings", 6.0)))
	# a run sealed on less wort than its kegs claim taps smaller kegs, not fewer
	var frac := clampf(float(maxi(1, _batches_in)) / float(per * kegs_left), 0.0, 1.0)
	var servings := clampi(int(round(float(base) * frac)), 1, base)
	_dispense.restart()
	GameState.set_carry("keg", style, quality, servings)
	kegs_left -= 1
	var nm := GameData.product_name(style)
	if _good:
		GameState.say("Кег на боку: %s, %d круж. Тащи на стеллаж за стойкой." % [nm, servings])
	else:
		GameState.say("Кег с кислятиной (%s, %d круж.) — гости такое не возьмут." % [nm, servings])
	if kegs_left > 0:
		GameState.say("В бочке остался ещё %d кег — снимай пустыми руками." % kegs_left)
	else:
		_reset()


func _reset() -> void:
	state = S.IDLE
	quality = 0.0
	_good = true
	_beer_col = C_BEER
	_quality_sum = 0.0
	_fills_done = 0
	_batches_in = 0
	kegs_left = 0
	fills_left = capacity
	_bung_foam.visible = false
	_bubbles.emitting = false


func _progress() -> float:
	return clampf(1.0 - ferment_left / maxf(0.001, GameData.bp("ferment_seconds", 150.0)), 0.0, 1.0)


func _physics_process(delta: float) -> void:
	if state != S.FERMENTING:
		return
	ferment_left -= delta
	_bung_foam.material_override.albedo_color = C_WORT.lerp(_beer_col, _progress())
	if ferment_left <= 0.0:
		state = S.READY
		_bubbles.emitting = false
		if _good:
			GameState.say("Готово! %s можно разливать." % GameData.product_name(style))
		else:
			GameState.say("Готово, но мутное: %s вышло плохим." % GameData.product_name(style))
