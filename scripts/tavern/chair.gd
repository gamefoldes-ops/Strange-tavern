extends Node3D
## A chair a customer can sit on. The table owns the layout and tells each chair
## where its top surface is, so a dwarf sits at the seat and leaves the mug on
## the plank in front of it. Model is optional: stul.glb as a "Model" child,
## otherwise a blocky stool is built.


@export var model_yaw := 0.0

var table: Node3D
var occupant: Node = null
var top_y := 0.45          # world height of the seat plank
var facing := Vector3(0, 0, 1)  # which way the sitter looks (toward the table)
var pair_centre := Vector3.INF  # plank this stool actually stands at (his layout
                                # does not always parent a stool to its own table)
var pair_top := 0.0


func _ready() -> void:
	add_to_group("chairs")
	_build()


func _build() -> void:
	var h: float = GameData.tv("chair_height", 0.92)
	var model: Node3D = get_node_or_null("Model")
	if model != null:
		PropFit.fit(model, self, h, true)
		model.rotation.y += deg_to_rad(model_yaw)
		var bb := PropFit.aabb_of(model)
		top_y = bb.position.y + bb.size.y * float(GameData.tv("seat_ratio", 0.48))
	else:
		var plank := _box(0.44, 0.08, 0.44, Color(0.42, 0.29, 0.16))
		plank.position = Vector3(0, 0.44, 0)
		add_child(plank)
		for leg in [Vector2(-0.17, -0.17), Vector2(0.17, -0.17), Vector2(-0.17, 0.17), Vector2(0.17, 0.17)]:
			var l := _box(0.07, 0.44, 0.07, Color(0.32, 0.22, 0.12))
			l.position = Vector3(leg.x, 0.22, leg.y)
			add_child(l)
		var back := _box(0.44, 0.42, 0.07, Color(0.42, 0.29, 0.16))
		back.position = Vector3(0, 0.66, -0.19)
		add_child(back)
		top_y = 0.48


func is_free() -> bool:
	return occupant == null


## Drops an authored model (kept where the editor put it in X/Z) onto the floor
## its table stands on.
func seat_floor(fy: float) -> void:
	var model: Node3D = get_node_or_null("Model")
	if model == null:
		return
	var bb := PropFit.aabb_of(model)
	model.global_position.y += fy - bb.position.y
	bb = PropFit.aabb_of(model)
	top_y = bb.position.y + bb.size.y * float(GameData.tv("seat_ratio", 0.48))


func claim(who: Node) -> void:
	occupant = who


func release(who: Node) -> void:
	if occupant == who:
		occupant = null


## Where the empty tankard is left: on the table top, between the seat and the
## table centre. The height is the table's own top in world space — the chair
## may stand on a raised floor, so its own y must not be added again.
func mug_spot() -> Vector3:
	var dir := facing
	if table != null:
		var to_table := _table_centre() - global_position
		to_table.y = 0.0
		if to_table.length() > 0.05:
			dir = to_table.normalized()
	var ty := top_y + 0.28
	if table != null:
		ty = pair_top if pair_centre != Vector3.INF else float(table.top_y)
	var flat := Vector3(global_position.x, 0.0, global_position.z)
	return flat + dir * _reach() + Vector3(0, ty + 0.02, 0)


func _table_centre() -> Vector3:
	if pair_centre != Vector3.INF:
		return pair_centre
	if table == null:
		return global_position
	if table.has_method("center_point"):
		return table.center_point()
	return table.global_position


func _reach() -> float:
	if table == null:
		return 0.3
	var tc := _table_centre()
	var d := Vector2(tc.x - global_position.x, tc.z - global_position.z).length()
	return clampf(d * 0.45, 0.18, 0.7)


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
