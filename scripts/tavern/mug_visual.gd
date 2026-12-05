extends RefCounted
## Builds the little tankard mesh used in an NPC's hand, left on a table and
## stacked on the mug tray. krushka.glb is the artist model; when it is missing
## (or the import has not run yet) a blocky mug with a handle stands in, so the
## seating loop still reads correctly in test scenes.


## Returns the mug's root Node3D. `liquid` tints the drink surface when true.
static func build(parent: Node3D, size: float, liquid := true) -> Node3D:
	var root := Node3D.new()
	root.name = "Mug"
	parent.add_child(root)
	var model := _glb_child()
	if model != null:
		root.add_child(model)
		PropFit.fit(model, root, size, true)
	else:
		root.add_child(_box(size, size, size * 0.85, Color(0.72, 0.66, 0.58)))
		var handle := _box(size * 0.34, size * 0.55, size * 0.22, Color(0.72, 0.66, 0.58))
		handle.position = Vector3(size * 0.55, 0.0, 0.0)
		root.add_child(handle)
	if liquid:
		var top := _box(size * 0.62, size * 0.08, size * 0.62, Color(0.92, 0.85, 0.6))
		top.position = Vector3(0.0, size * 0.42, 0.0)
		top.name = "Foam"
		root.add_child(top)
	return root


static func _glb_child() -> Node3D:
	var path := "res://assets/models/krushka.glb"
	if not ResourceLoader.exists(path):
		return null
	var res = load(path)
	if res == null or not (res is PackedScene):
		return null
	return (res as PackedScene).instantiate()


static func _box(w: float, h: float, d: float, color: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(w, h, d)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 1.0
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	return mi
