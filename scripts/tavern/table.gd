extends StaticBody3D
## A tavern table with its chairs. Fits stol.glb to a real height, pushes every
## "chairs"-group child out to just past the plank edge (so the layout survives
## an artist swapping the model), turns each seat to face the table and records
## where the top surface is, so a seated dwarf and the mug he leaves land right.


var top_y := 0.74
var floor_y := 0.0
var chairs := []
var _half := Vector2(0.65, 0.45)   # tabletop half-extents in metres


func _ready() -> void:
	add_to_group("tables")
	await get_tree().physics_frame
	_fit_table()
	_bind_chairs()


func _fit_table() -> void:
	var h: float = GameData.tv("table_height", 0.74)
	var w: float = GameData.tv("table_width", 1.45)
	var model: Node3D = get_node_or_null("Model")
	if model == null:
		_build_boxes(h)
		top_y = h
		floor_y = global_position.y
		_half = Vector2(0.65, 0.45)
		return
	# stol.glb is modelled much wider than it is tall, so fitting by height makes
	# a 2.7 m banquet table: size the footprint first, then correct the height.
	# The model's Y scale is squashed on purpose — its proportions are wrong.
	# An authored footprint is kept as placed; the plank height is always taken
	# to the dining height the chairs are built around.
	PropFit.fit(model, self, w, false)
	var bb := PropFit.aabb_of(model)
	if bb.size.y < 0.001:
		return
	model.scale.y *= h / bb.size.y
	# the model's own Y offset is ignored on purpose; the table lands on the real
	# floor under it, never on whatever Y the editor node happens to carry
	bb = PropFit.aabb_of(model)
	model.global_position.y += _floor_under() - bb.position.y
	bb = PropFit.aabb_of(model)
	_half = Vector2(bb.size.x * 0.5, bb.size.z * 0.5)
	top_y = bb.position.y + bb.size.y - 0.02
	floor_y = bb.position.y
	# a plinth the player cannot walk through, from the floor up to the plank
	var ph := maxf(top_y - floor_y, 0.2)
	var shape := BoxShape3D.new()
	shape.size = Vector3(bb.size.x * 0.92, ph, bb.size.z * 0.92)
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position = Vector3(0, floor_y - global_position.y + ph * 0.5, 0)
	add_child(col)


func _floor_under() -> float:
	var q := PhysicsRayQueryParameters3D.create(
			global_position + Vector3(0, 1.5, 0), global_position + Vector3(0, -3, 0))
	# every table body is a fat padded box; a neighbour's collider must not be
	# mistaken for the floor under this one
	var ex: Array[RID] = []
	for t in get_tree().get_nodes_in_group("tables"):
		if t is CollisionObject3D:
			ex.append(t.get_rid())
	if not ex.has(get_rid()):
		ex.append(get_rid())
	q.exclude = ex
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return global_position.y
	return hit.position.y


func _bind_chairs() -> void:
	chairs.clear()
	for c in get_children():
		if c is Node3D and c.is_in_group("chairs"):
			chairs.append(c)
	var room: float = GameData.tv("chair_room", 0.62)
	for c in chairs:
		c.table = self
		# the authored offset is in table-local axes, but the table may be turned
		# in the level: walk it out into world space before measuring the seat.
		var p: Vector3 = c.position
		p.y = 0.0
		if p.length() < 0.05:
			p = Vector3(0, 0, 1)
		var dir := (global_transform.basis * p)
		dir.y = 0.0
		if dir.length() < 0.001:
			dir = Vector3(0, 0, 1)
		dir = dir.normalized()
		var r: float = maxf(absf(dir.x) * _half.x, absf(dir.z) * _half.y) + room
		c.global_position = Vector3(global_position.x + dir.x * r, floor_y,
			global_position.z + dir.z * r)
		c.facing = -dir
		# local yaw = world yaw minus the table's own turn
		c.rotation.y = atan2(c.facing.x, c.facing.z) - rotation.y
		if c.has_method("seat_floor"):
			c.seat_floor(floor_y)


func free_chair() -> Node3D:
	for c in chairs:
		if c.is_free():
			return c
	return null


func is_full() -> bool:
	return free_chair() == null


func _build_boxes(h: float) -> void:
	var top := _box(1.3, 0.08, 0.9, Color(0.4, 0.27, 0.15))
	top.position = Vector3(0, h - 0.04, 0)
	add_child(top)
	for leg in [Vector2(-0.58, -0.38), Vector2(0.58, -0.38), Vector2(-0.58, 0.38), Vector2(0.58, 0.38)]:
		var l := _box(0.1, h, 0.1, Color(0.3, 0.2, 0.11))
		l.position = Vector3(leg.x, h * 0.5, leg.y)
		add_child(l)


func _box(w: float, h: float, d: float, color: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(w, h, d)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 1.0
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	return mi
