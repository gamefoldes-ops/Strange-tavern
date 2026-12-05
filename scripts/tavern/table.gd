extends StaticBody3D
## A tavern table with its chairs. Fits stol.glb to a real height, pushes every
## "chairs"-group child out to just past the plank edge (so the layout survives
## an artist swapping the model), turns each seat to face the table and records
## where the top surface is, so a seated dwarf and the mug he leaves land right.


var top_y := 0.74
var floor_y := 0.0
var center := Vector3.ZERO        # world XZ of the plank (the glb pivot is not centred)
var chairs := []
var _half := Vector2(0.65, 0.45)   # tabletop half-extents in metres


static var _paired_frame := -1


func _ready() -> void:
	add_to_group("tables")
	await get_tree().physics_frame
	_fit_table()
	_bind_chairs()
	# the author's stools are not always parented under the plank they stand at,
	# and neighbours are only fitted now: pair every stool to its nearest plank
	# once, after all tables have measured themselves
	await get_tree().physics_frame
	_pair_planks()


## Turns each stool toward the plank it physically stands at and remembers that
## plank's centre/top, so the sitter faces the right table and the empty mug
## lands on it. Runs a single time for the whole level.
func _pair_planks() -> void:
	var f := Engine.get_physics_frames()
	if f == _paired_frame:
		return
	_paired_frame = f
	var planks: Array = []
	for t in get_tree().get_nodes_in_group("tables"):
		if t is Node3D and t.has_method("center_point"):
			planks.append([t.center_point(), float(t.top_y)])
	if planks.is_empty():
		return
	for c in get_tree().get_nodes_in_group("chairs"):
		if not (c is Node3D):
			continue
		var p: Vector3 = (c as Node3D).global_position
		var best: Array = planks[0]
		var bd := INF
		for pl in planks:
			var q: Vector3 = pl[0]
			var d := Vector2(q.x - p.x, q.z - p.z).length()
			if d < bd:
				bd = d
				best = pl
		var centre: Vector3 = best[0]
		c.pair_centre = centre
		c.pair_top = best[1]
		var face := centre - p
		face.y = 0.0
		if face.length() < 0.05:
			continue
		c.facing = face.normalized()
		var parent := c.get_parent() as Node3D
		var parent_yaw := parent.global_rotation.y if parent != null else 0.0
		c.rotation.y = atan2(c.facing.x, c.facing.z) - parent_yaw


func _fit_table() -> void:
	var h: float = GameData.tv("table_height", 0.74)
	var w: float = GameData.tv("table_width", 1.45)
	var model: Node3D = get_node_or_null("Model")
	if model == null:
		_build_boxes(h)
		top_y = h
		floor_y = global_position.y
		center = global_position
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
	center = Vector3(bb.get_center().x, floor_y, bb.get_center().z)
	# a plinth the player cannot walk through, from the floor up to the plank —
	# unless the level author already left collision shapes on this body: his
	# hand-built stools/tables are placed against the walls, and a second, bigger
	# box around them wedged the player between the two (he got stuck at tables)
	var authored_col := false
	for c in get_children():
		if c is CollisionShape3D:
			authored_col = true
			break
	if authored_col:
		return
	var ph := maxf(top_y - floor_y, 0.2)
	var shape := BoxShape3D.new()
	shape.size = Vector3(bb.size.x * 0.92, ph, bb.size.z * 0.92)
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position = global_transform.affine_inverse() * Vector3(center.x, floor_y + ph * 0.5, center.z)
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
		var model: Node3D = c.get_node_or_null("Model")
		if model != null:
			# his stools are top_level models whose editor spot is absolute; that
			# spot IS the seat, so the root moves onto the stool instead of
			# dragging the drawn stool away to a computed ring
			var mc := PropFit.aabb_of(model).get_center()
			c.global_position = Vector3(mc.x, floor_y, mc.z)
		else:
			# procedural stool: the authored offset decides which side it sits on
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
			c.global_position = Vector3(center.x + dir.x * r, floor_y,
				center.z + dir.z * r)
		var to_table_y: Vector3 = center - (c as Node3D).global_position
		to_table_y.y = 0.0
		if to_table_y.length() < 0.05:
			to_table_y = -global_transform.basis.z
		c.facing = to_table_y.normalized()
		# local yaw = world yaw minus the table's own turn
		c.rotation.y = atan2(c.facing.x, c.facing.z) - rotation.y
		if c.has_method("seat_floor"):
			c.seat_floor(floor_y)


## Where the plank really stands: guests and mugs aim at this, not the pivot.
func center_point() -> Vector3:
	return center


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
