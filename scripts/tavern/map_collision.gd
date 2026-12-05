extends StaticBody3D
## One trimesh collider for the whole building, so walls, stairs and the floor
## stop the player. The map is a low-poly export (a couple of thousand
## triangles), so building the shape at load costs nothing.


func _ready() -> void:
	var faces := _faces()
	if faces.is_empty():
		return
	var shape := ConcavePolygonShape3D.new()
	# The export has single-sided shells: floors and terrace tops are visible from
	# both sides, so collide with faces regardless of their normal, or the player
	# drops through whole tiers.
	shape.backface_collision = true
	shape.set_faces(faces)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	add_child(cs)


func _faces() -> PackedVector3Array:
	var inv := global_transform.affine_inverse()
	var out := PackedVector3Array()
	for n in find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		var xf: Transform3D = inv * mi.global_transform
		for s in mi.mesh.get_surface_count():
			var arrays := mi.mesh.surface_get_arrays(s)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			if verts.is_empty():
				continue
			var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			if idx.is_empty():
				for i in range(0, verts.size() - 2, 3):
					out.append(xf * verts[i])
					out.append(xf * verts[i + 1])
					out.append(xf * verts[i + 2])
			else:
				for i in range(0, idx.size() - 2, 3):
					out.append(xf * verts[idx[i]])
					out.append(xf * verts[idx[i + 1]])
					out.append(xf * verts[idx[i + 2]])
	return out
