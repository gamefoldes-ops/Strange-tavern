extends CharacterBody3D

const WALK_SPEED := 3.2
const SPRINT_SPEED := 5.5
const JUMP_VELOCITY := 4.5
const MOUSE_SENSITIVITY := 0.0025
const PITCH_LIMIT := deg_to_rad(70.0)
const INTERACT_RANGE := 2.2
const CARRY_SPEED_MULT := 0.55   # KCD-style: hauling a sack/bucket slows you
const FLY_SPEED := 6.0

@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera3D

var _prompt_label: Label
var _focus: Interactable = null
var _fly := false                # cheat free-fly: no gravity, but still collides

# first-person viewmodel: blocky hands + a carried prop (sack on the shoulder,
# bucket in the hands). Camera sways/bobs while carrying, like walking heavy.
var _vm: Node3D
var _hand_l: MeshInstance3D
var _hand_r: MeshInstance3D
var _prop_sack: Node3D
var _prop_bucket: MeshInstance3D
var _bob_t := 0.0


func _ready() -> void:
	add_to_group("player")
	_set_captured(true)
	_build_prompt()
	_build_viewmodel()
	GameState.carry_changed.connect(_on_carry_changed)
	_on_carry_changed(GameState.carry, GameState.carry_style)


func _build_prompt() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	_prompt_label = Label.new()
	_prompt_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_prompt_label.position = Vector2(-120, -60)
	_prompt_label.custom_minimum_size = Vector2(240, 0)
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_label.visible = false
	_prompt_label.add_theme_font_size_override("font_size", 18)
	layer.add_child(_prompt_label)


func _make_vm_box(w: float, h: float, d: float, color: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(w, h, d)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	return mi


func _build_viewmodel() -> void:
	_vm = Node3D.new()
	camera.add_child(_vm)
	# two blocky forearms poking into the bottom of the view
	_hand_l = _make_vm_box(0.11, 0.13, 0.34, Color(0.45, 0.3, 0.2))
	_hand_l.position = Vector3(-0.26, -0.3, -0.5)
	_hand_l.rotation.x = -0.35
	_vm.add_child(_hand_l)
	_hand_r = _make_vm_box(0.11, 0.13, 0.34, Color(0.45, 0.3, 0.2))
	_hand_r.position = Vector3(0.26, -0.3, -0.5)
	_hand_r.rotation.x = -0.35
	_vm.add_child(_hand_r)
	# a malt sack slung over the right shoulder
	_prop_sack = Node3D.new()
	var sack := _make_vm_box(0.34, 0.44, 0.3, Color(0.5, 0.4, 0.24))
	sack.position = Vector3(0.42, 0.16, -0.5)
	sack.rotation.z = -0.5
	_prop_sack.add_child(sack)
	_prop_sack.visible = false
	_vm.add_child(_prop_sack)
	# a bucket held in both hands (water or wort)
	_prop_bucket = _make_vm_box(0.28, 0.24, 0.28, Color(0.5, 0.36, 0.2))
	_prop_bucket.position = Vector3(0.0, -0.34, -0.56)
	_prop_bucket.visible = false
	_vm.add_child(_prop_bucket)


func _on_carry_changed(kind: String, style: String) -> void:
	if _vm == null:
		return
	_prop_sack.visible = kind == "malt"
	_prop_bucket.visible = kind == "water" or kind == "wort"
	if kind == "wort":
		var mat := _prop_bucket.material_override as StandardMaterial3D
		mat.albedo_color = Color(0.6, 0.46, 0.22)  # amber wort, not clear water
	elif kind == "water":
		var mat2 := _prop_bucket.material_override as StandardMaterial3D
		mat2.albedo_color = Color(0.5, 0.36, 0.2)


func _update_focus() -> void:
	if camera == null:
		return
	var from := camera.global_position
	var to := from - camera.global_transform.basis.z * INTERACT_RANGE
	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	_focus = hit.get("collider") as Interactable
	if _focus and is_instance_valid(_focus):
		_prompt_label.text = _focus.get_prompt()
		_prompt_label.visible = true
	else:
		_focus = null
		_prompt_label.visible = false


func _set_captured(captured: bool) -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if captured else Input.MOUSE_MODE_VISIBLE


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F2:
		toggle_fly()
		get_viewport().set_input_as_handled()
		return
	if GameState.ui_open:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_E:
		if _focus and is_instance_valid(_focus):
			_focus.interact(self)
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_G:
		if GameState.carry != "":
			GameState.clear_carry()
			GameState.say("Положил обратно.")
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_L:
		if _focus != null and is_instance_valid(_focus) and _focus.is_in_group("beer_kettle"):
			_focus.toggle_lid()
	elif event.is_action_pressed("ui_cancel"):
		_set_captured(Input.mouse_mode != Input.MOUSE_MODE_CAPTURED)
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_set_captured(true)
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		rotate_y(-event.relative.x * MOUSE_SENSITIVITY)
		head.rotate_x(-event.relative.y * MOUSE_SENSITIVITY)
		head.rotation.x = clampf(head.rotation.x, -PITCH_LIMIT, PITCH_LIMIT)


func _physics_process(delta: float) -> void:
	if GameState.ui_open:
		return
	if _fly:
		_fly_physics()
		_update_focus()
		return
	if not is_on_floor():
		velocity += get_gravity() * delta

	if Input.is_action_just_pressed("jump") and is_on_floor():
		velocity.y = JUMP_VELOCITY

	var input_dir := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var direction := transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)
	var carrying: bool = GameState.carry != ""
	var speed := WALK_SPEED * CARRY_SPEED_MULT if carrying \
		else (SPRINT_SPEED if Input.is_action_pressed("sprint") else WALK_SPEED)
	var moving := direction != Vector3.ZERO

	if moving:
		velocity.x = direction.x * speed
		velocity.z = direction.z * speed
	else:
		velocity.x = move_toward(velocity.x, 0.0, speed)
		velocity.z = move_toward(velocity.z, 0.0, speed)

	move_and_slide()
	_update_sway(delta, moving, carrying)
	_update_focus()


func _update_sway(delta: float, moving: bool, carrying: bool) -> void:
	if camera == null:
		return
	var hspeed := Vector2(velocity.x, velocity.z).length()
	if moving and hspeed > 0.2:
		_bob_t += delta * hspeed * (0.55 if carrying else 0.45)
	else:
		_bob_t += delta * 0.4  # idle breathing
	# heavier, lopsided gait when hauling a sack/bucket (KCD2 feel)
	var amp_y := 0.06 if carrying else 0.022
	var amp_roll := 0.06 if carrying else 0.012
	camera.position.y = sin(_bob_t * TAU) * amp_y
	camera.rotation.z = sin(_bob_t * PI) * amp_roll
	if _vm:
		_vm.rotation.z = -camera.rotation.z * 0.6
		_vm.position.x = sin(_bob_t * PI) * (0.03 if carrying else 0.0)


# ---------- cheat free-fly ----------

func toggle_fly() -> void:
	set_fly(not _fly)


func set_fly(v: bool) -> void:
	_fly = v
	velocity = Vector3.ZERO
	if _vm:
		_vm.visible = not v  # hide the hands while flying the debug cam
	GameState.say("Свободный полёт: %s (SPACE/Ctrl — вверх/вниз)" % ("ВКЛ" if v else "ВЫКЛ"))


func _fly_physics() -> void:
	var iv := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var dir := transform.basis * Vector3(iv.x, 0.0, iv.y)
	if dir != Vector3.ZERO:
		dir = dir.normalized()
	var vert := 0.0
	if Input.is_key_pressed(KEY_SPACE):
		vert += 1.0
	if Input.is_key_pressed(KEY_CTRL):
		vert -= 1.0
	velocity = dir * FLY_SPEED + Vector3(0.0, vert * FLY_SPEED, 0.0)
	# move_and_slide keeps collisions on, so the fly cam can't clip into geometry
	move_and_slide()
