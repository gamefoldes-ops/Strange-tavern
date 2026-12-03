extends Interactable
## Ferment vat (placeholder rectangle until 3D artist delivers).
## State 0 IDLE -> 1 FERMENTING (bubbling airlock, wort clears over time)
## -> 2 READY -> tap into barrels back into inventory ("beer").

enum S { IDLE, FERMENTING, READY }

const C_WORT := Color(0.75, 0.55, 0.18)
const C_BEER := Color(0.68, 0.44, 0.1)

var state: int = S.IDLE
var ferment_left := 0.0
var quality := 0.0

var _liquid: MeshInstance3D
var _bubbles: CPUParticles3D
var _top_y := 1.15


func _init() -> void:
	add_to_group("ferment_vats")


func _ready() -> void:
	var body: MeshInstance3D = $Body
	var aabb := body.get_aabb()
	_top_y = body.global_position.y + aabb.position.y + aabb.size.y
	_liquid = MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = minf(aabb.size.x, aabb.size.z) * 0.35
	mesh.bottom_radius = mesh.top_radius
	mesh.height = 0.03
	var mat := StandardMaterial3D.new()
	mat.albedo_color = C_WORT
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_liquid.material_override = mat
	_liquid.mesh = mesh
	_liquid.position = Vector3(0, _top_y + 0.02, 0)
	_liquid.visible = false
	add_child(_liquid)

	_bubbles = CPUParticles3D.new()
	_bubbles.amount = 6
	_bubbles.lifetime = 0.9
	_bubbles.direction = Vector3(0, 1, 0)
	_bubbles.spread = 4.0
	_bubbles.gravity = Vector3(0, 1.2, 0)
	_bubbles.initial_velocity_min = 0.4
	_bubbles.initial_velocity_max = 0.7
	_bubbles.scale_amount_min = 0.02
	_bubbles.scale_amount_max = 0.05
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(1, 1, 1, 0.7)
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_bubbles.material_override = bmat
	_bubbles.position = Vector3(0, _top_y + 0.05, 0)
	_bubbles.emitting = false
	add_child(_bubbles)


func receive_wort(q: float) -> void:
	quality = q
	state = S.FERMENTING
	ferment_left = GameData.bp("ferment_seconds", 40.0)
	_liquid.visible = true
	_liquid.material_override.albedo_color = C_WORT
	_bubbles.emitting = true


func get_prompt() -> String:
	match state:
		S.FERMENTING:
			return "Бродит… %d%%" % int(100.0 * (1.0 - ferment_left / maxf(0.001, GameData.bp("ferment_seconds", 40.0))))
		S.READY:
			return "Разлить по бочкам (E)"
		_:
			return "Чан пуст"


func interact(_player: Node) -> void:
	if state != S.READY:
		if state == S.FERMENTING:
			GameState.say("Рано. Гидрозатвор ещё булькает.")
		return
	var barrels := int(GameData.bp("barrels_per_batch", 4.0))
	if quality >= GameData.bp("bonus_barrel_quality", 0.8):
		barrels += 1
		GameState.say("Отличное пиво! +%d-я бочка сверху" % barrels)
	else:
		GameState.say("Разлито бочек: %d" % barrels)
	GameState.add_item("beer", barrels)
	_reset()


func _reset() -> void:
	state = S.IDLE
	quality = 0.0
	_liquid.visible = false
	_bubbles.emitting = false


func _physics_process(delta: float) -> void:
	if state != S.FERMENTING:
		return
	ferment_left -= delta
	var prog := clampf(1.0 - ferment_left / maxf(0.001, GameData.bp("ferment_seconds", 40.0)), 0.0, 1.0)
	# wort gets clearer/darker as yeast works
	_liquid.material_override.albedo_color = C_WORT.lerp(C_BEER, prog)
	if ferment_left <= 0.0:
		state = S.READY
		_bubbles.emitting = false
		GameState.say("Брожение кончилось — можно разливать!")
