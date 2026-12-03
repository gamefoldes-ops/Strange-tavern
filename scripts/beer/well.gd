extends Interactable
## Stone well with a bucket on a rope — the physical source of "water".
## Interact lowers the bucket and returns with water (splash + bucket bob).

@export var amount := 2
@export var cooldown := 0.5

var _left := 0.0
var _bucket: MeshInstance3D
var _splash: CPUParticles3D
var _bob: Tween


func _init() -> void:
	add_to_group("well")
	prompt_text = "Колодец"


func _ready() -> void:
	_build()
	_splash = _make_splash()
	_splash.emitting = false


func _make_box(w: float, h: float, d: float, color: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(w, h, d)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 1.0
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	return mi


func _build() -> void:
	# stone curb (dark grey box) around an open water surface
	var curb := _make_box(1.1, 0.55, 1.1, Color(0.42, 0.42, 0.46))
	curb.position = Vector3(0, 0.27, 0)
	add_child(curb)
	var water := _make_box(0.82, 0.04, 0.82, Color(0.1, 0.2, 0.4))
	water.position = Vector3(0, 0.5, 0)
	add_child(water)
	# two posts + crossbeam the bucket rope hangs from
	var post_l := _make_box(0.12, 1.1, 0.12, Color(0.3, 0.2, 0.12))
	post_l.position = Vector3(-0.5, 0.85, 0.0)
	add_child(post_l)
	var post_r := _make_box(0.12, 1.1, 0.12, Color(0.3, 0.2, 0.12))
	post_r.position = Vector3(0.5, 0.85, 0.0)
	add_child(post_r)
	var beam := _make_box(1.2, 0.12, 0.14, Color(0.34, 0.24, 0.14))
	beam.position = Vector3(0, 1.4, 0)
	add_child(beam)
	# the bucket
	_bucket = _make_box(0.24, 0.24, 0.24, Color(0.5, 0.36, 0.2))
	_bucket.position = Vector3(0, 1.15, 0)
	add_child(_bucket)
	var rope := _make_box(0.03, 0.3, 0.03, Color(0.2, 0.16, 0.1))
	rope.position = Vector3(0, 1.3, 0)
	add_child(rope)
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.3, 1.6, 1.3)
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position = Vector3(0, 0.8, 0)
	add_child(col)


func _make_splash() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = 24
	p.lifetime = 0.5
	p.one_shot = true
	p.explosiveness = 1.0
	p.direction = Vector3(0, 1, 0)
	p.spread = 55.0
	p.gravity = Vector3(0, -3.0, 0)
	p.initial_velocity_min = 0.5
	p.initial_velocity_max = 1.3
	p.scale_amount_min = 0.02
	p.scale_amount_max = 0.05
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.55, 0.72, 0.95, 0.9)
	p.material_override = mat
	p.position = Vector3(0, 0.55, 0)
	add_child(p)
	return p


func get_prompt() -> String:
	if _left > 0.0:
		return "…"
	if GameState.carry != "":
		return "Руки заняты (%s)" % GameState.carry
	return "Зачерпнуть воды ведром (E)"


func interact(_player: Node) -> void:
	if _left > 0.0:
		return
	if GameState.carry != "":
		GameState.say("Сначала освободи руки.")
		return
	_left = cooldown
	GameState.set_carry("water")
	_splash.restart()
	_lower_bucket()
	GameState.say("Ведро воды набрано. Неси к котлу.")


func _lower_bucket() -> void:
	if _bob != null and _bob.is_valid():
		_bob.kill()
	var up := Vector3(0, 1.15, 0)
	var down := Vector3(0, 0.7, 0)
	_bob = create_tween()
	_bob.tween_property(_bucket, "position", down, 0.25).set_trans(Tween.TRANS_QUAD)
	_bob.tween_property(_bucket, "position", up, 0.35).set_trans(Tween.TRANS_SINE)


func _physics_process(delta: float) -> void:
	if _left > 0.0:
		_left = maxf(0.0, _left - delta)
