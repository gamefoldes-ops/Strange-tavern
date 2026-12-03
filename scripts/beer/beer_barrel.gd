extends Interactable
## Horizontal ferment cask (assets/models/superboshka.glb — barrel + tap, already
## modelled lying on its side). This replaces the old vertical vat as the beer
## fermenter. Bring a bucket of WORT (from the kettle) and pour it into the bung
## hole; the cask ferments for ~2 minutes, then you tap beer of that style.

enum S { IDLE, FERMENTING, READY }

const BARREL_TARGET := 1.0    # longest dimension of the cask, metres
const C_WORT := Color(0.75, 0.55, 0.18)
const C_BEER := Color(0.68, 0.44, 0.1)
const C_FOAM := Color(0.93, 0.9, 0.78)

@export var model_yaw := 0.0   # rotate the cask so the tap faces you in the room

var state: int = S.IDLE
var ferment_left := 0.0
var quality := 0.0
var style := "lager"
var capacity := 6         # wort buckets the cask holds before it ferments
var fills_left := 0       # buckets still needed to fill it

var _model: Node3D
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


func _ready() -> void:
	capacity = maxi(1, int(GameData.bp("buckets_per_kettle", 3.0) * GameData.bp("kettles_per_barrel", 2.0)))
	fills_left = capacity
	_model = $Model
	_model.rotation.y = deg_to_rad(model_yaw)
	_find_parts()
	_fit()
	_build_marks()
	_build_stand()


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
	shape.size = box.size * 1.05
	var col := CollisionShape3D.new()
	col.shape = shape
	add_child(col)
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


func _build_stand() -> void:
	var box := _model_aabb()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.22, 0.13, 0.07)
	mat.roughness = 1.0
	for sx in [-1, 1]:
		var mesh := BoxMesh.new()
		mesh.size = Vector3(0.16, box.size.y * 0.55, box.size.z * 0.95)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = mat
		mi.position = Vector3(box.get_center().x + sx * box.size.x * 0.34, box.size.y * 0.18, 0)
		add_child(mi)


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
		S.FERMENTING:
			return "Бродит… %d%%  (%s)" % [int(100.0 * _progress()), GameData.product_name(style)]
		S.READY:
			return "Разлить по кружкам (E)  ·  %s" % GameData.product_name(style)
		_:
			if GameState.carry == "wort":
				return "Залить ведро сусла  %d/%d (E)" % [capacity - fills_left + 1, capacity]
			return "Бочка: долить %d ведр(а) сусла" % fills_left


func interact(_player: Node) -> void:
	match state:
		S.IDLE:
			if GameState.carry == "wort":
				var s: String = GameState.carry_style
				var q: float = GameState.carry_quality
				GameState.clear_carry()
				_add_bucket(s, q)
			else:
				GameState.say("Нужно ведро сусла из котла.")
		S.READY:
			_tap_beer()


func _add_bucket(wort_style: String, q: float) -> void:
	if wort_style != "":
		style = wort_style
	quality = q
	fills_left -= 1
	_stream.restart()
	if fills_left <= 0:
		_start_ferment()
	else:
		GameState.say("Ведро вылито. До полной: ещё %d." % fills_left)


func _start_ferment() -> void:
	state = S.FERMENTING
	ferment_left = GameData.bp("ferment_seconds", 150.0)
	_bung_foam.visible = true
	_bung_foam.material_override.albedo_color = C_WORT
	_bubbles.emitting = true
	GameState.say("Бочка полна (%s). Бродит ~%d мин." % [GameData.product_name(style), ceili(GameData.bp("ferment_seconds", 150.0) / 60.0)])


# cheat/test: pour a full cask in one call (bypasses the bucket-by-bucket carry)
func receive_wort(wort_style: String, q: float) -> void:
	fills_left = 1
	_add_bucket(wort_style, q)


func _tap_beer() -> void:
	var barrels := int(GameData.bp("barrels_per_batch", 4.0))
	if quality >= GameData.bp("bonus_barrel_quality", 0.8):
		barrels += 1
		GameState.say("Отличное пиво! +%d-я бочка сверху" % barrels)
	else:
		GameState.say("Разлито %s: %d боч." % [GameData.product_name(style), barrels])
	GameState.add_item("beer", barrels)
	_dispense.restart()
	_reset()


func _reset() -> void:
	state = S.IDLE
	quality = 0.0
	fills_left = capacity
	_bung_foam.visible = false
	_bubbles.emitting = false


func _progress() -> float:
	return clampf(1.0 - ferment_left / maxf(0.001, GameData.bp("ferment_seconds", 150.0)), 0.0, 1.0)


func _physics_process(delta: float) -> void:
	if state != S.FERMENTING:
		return
	ferment_left -= delta
	_bung_foam.material_override.albedo_color = C_WORT.lerp(C_BEER, _progress())
	if ferment_left <= 0.0:
		state = S.READY
		_bubbles.emitting = false
		GameState.say("Готово! %s можно разливать." % GameData.product_name(style))
