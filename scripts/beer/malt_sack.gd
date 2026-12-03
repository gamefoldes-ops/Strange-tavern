extends Interactable
## Burlap malt sack pile by the well — the physical source of malt. Interact with
## free hands to heave a sack onto the shoulder (GameState.carry="malt"); its
## beer_style is what the kettle will brew. Then walk it to the kettle and dump.

@export var beer_style := "lager"     # recipe id this sack's grain produces
@export var sack_label := "Солод"
@export var grain := Vector3(0.72, 0.58, 0.3)
@export var stock := 30
@export var cooldown := 0.4

var _left := 0.0
var _stock_left := 0
var _dust: CPUParticles3D


func _init() -> void:
	add_to_group("malt_sack")
	prompt_text = "Мешок солода"


func _ready() -> void:
	_stock_left = stock
	_build()
	_dust = _make_dust()
	_dust.emitting = false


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
	var burlap := Color(0.5, 0.4, 0.24)
	var open := Color(grain.x, grain.y, grain.z)
	# two fat sacks lying down + one propped open showing grain
	var a := _make_box(0.5, 0.4, 0.75, burlap)
	a.position = Vector3(-0.18, 0.2, 0.0)
	a.rotation.y = 0.3
	add_child(a)
	var b := _make_box(0.45, 0.36, 0.7, burlap.darkened(0.12))
	b.position = Vector3(0.28, 0.18, 0.18)
	b.rotation.y = -0.5
	add_child(b)
	var c := _make_box(0.42, 0.5, 0.42, burlap.lightened(0.05))
	c.position = Vector3(0.05, 0.25, -0.42)
	add_child(c)
	var grain_top := _make_box(0.3, 0.06, 0.3, open)
	grain_top.position = Vector3(0.05, 0.5, -0.42)
	add_child(grain_top)
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.1, 0.6, 1.1)
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position = Vector3(0, 0.3, 0)
	add_child(col)


func _make_dust() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = 22
	p.lifetime = 0.6
	p.one_shot = true
	p.explosiveness = 1.0
	p.direction = Vector3(0, 1, 0)
	p.spread = 45.0
	p.gravity = Vector3(0, -1.2, 0)
	p.initial_velocity_min = 0.4
	p.initial_velocity_max = 1.0
	p.scale_amount_min = 0.02
	p.scale_amount_max = 0.06
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(grain.x, grain.y, grain.z, 0.9)
	p.material_override = mat
	p.position = Vector3(0.05, 0.6, -0.42)
	add_child(p)
	return p


func get_prompt() -> String:
	if _left > 0.0:
		return "…"
	if GameState.carry != "":
		return "Руки заняты (%s)" % GameState.carry
	if _stock_left <= 0:
		return "Мешки пусты"
	return "Взять мешок: %s (E)  ·  осталось: %d" % [sack_label, _stock_left]


func interact(_player: Node) -> void:
	if _left > 0.0 or _stock_left <= 0:
		return
	if GameState.carry != "":
		GameState.say("Сначала освободи руки.")
		return
	_left = cooldown
	_stock_left -= 1
	GameState.set_carry("malt", beer_style)
	_dust.restart()
	GameState.say("Мешок на плече: %s. Тащи к котлу." % sack_label)


func _physics_process(delta: float) -> void:
	if _left > 0.0:
		_left = maxf(0.0, _left - delta)


func refill() -> void:
	_stock_left = stock
