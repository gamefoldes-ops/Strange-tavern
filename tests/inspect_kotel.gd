extends SceneTree
# Dump kotel FBX transforms to find the runtime scale bug.

func _initialize() -> void:
	var ps: PackedScene = load("res://assets/models/kotel.fbx")
	var root: Node = ps.instantiate()
	self.root.add_child(root)
	_walk(root, 0)
	quit()


func _walk(n: Node, d: int) -> void:
	var line := "%s- %s (%s)" % ["  ".repeat(d), n.name, n.get_class()]
	if n is Node3D:
		var n3 := n as Node3D
		line += " scale=%s pos=%s" % [str(n3.transform.basis.get_scale()), str(n3.position)]
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		var local := mi.get_aabb()
		var world := mi.global_transform * local.position
		line += " mesh_local_aabb_size=%s world_origin_of_aabb=%s" % [str(local.size), str(world)]
	print(line)
	for c in n.get_children():
		_walk(c, d + 1)
