extends Node3D
## A placeholder dwarf: colored rectangle that walks to the register,
## states what it wants, waits (patience), then leaves.
## States: WALK_IN -> WAIT -> (served | impatient) -> LEAVE -> freed.

enum State { WALK_IN, WAIT, LEAVE }

const WALK_SPEED := 1.6

var state := State.WALK_IN
var data := {}
var patience_left := 0.0

var _target := Vector3.ZERO
var _leave_to := Vector3.ZERO
var _bubble: Label3D


func _ready() -> void:
	add_to_group("customers")
	_bubble = $Bubble


func setup(client: Dictionary, slot: Vector3, door: Vector3) -> void:
	data = client
	_target = slot
	_leave_to = door
	patience_left = float(client.get("patience", 40))
	global_position = Vector3(door.x, 0.0, door.z)

	var arr: Array = client.get("color", [0.6, 0.5, 0.4])
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(arr[0], arr[1], arr[2])
	$Body.material_override = mat

	var wants_name := _product_name(client.get("wants", ""))
	_bubble.text = "%s\n%s" % [client.get("name", "?"), client.get("line", "")]
	_bubble.visible = false
	_wait_hint = wants_name


var _wait_hint := ""


func _physics_process(delta: float) -> void:
	match state:
		State.WALK_IN:
			if _walk_to(_target, delta):
				state = State.WAIT
				_bubble.visible = true
		State.WAIT:
			patience_left -= delta
			_bubble.text = "%s\n%s  [%.0f]" % [data.get("name", "?"), data.get("line", ""), maxf(0.0, patience_left)]
			if patience_left <= 0.0:
				impatient()
		State.LEAVE:
			if _walk_to(_leave_to, delta):
				queue_free()


func is_waiting() -> bool:
	return state == State.WAIT


func served() -> void:
	state = State.LEAVE
	_bubble.text = "%s\nСпасибо, друг!" % data.get("name", "?")


func impatient() -> void:
	state = State.LEAVE
	_bubble.text = "%s\nДа всё, я ушёл!" % data.get("name", "?")
	GameState.say("%s ушёл недовольный (ждал %s)" % [data.get("name", "?"), _wait_hint])


func _walk_to(point: Vector3, delta: float) -> bool:
	var flat := Vector3(global_position.x, 0.0, global_position.z)
	var to := point - flat
	if to.length() < 0.15:
		return true
	var dir := to.normalized()
	global_position = flat + dir * WALK_SPEED * delta
	rotation.y = atan2(dir.x, dir.z)
	return false


func _product_name(id: String) -> String:
	var r := GameData.recipe_by_id(id)
	return r.get("name", id)
