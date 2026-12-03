extends SceneTree
# Dev tool: dump FBX structure + texture size.
# Run: Godot --headless --path . -s res://tests/inspect_kotel.gd

func _initialize() -> void:
	var tex: Texture2D = load("res://assets/textures/metal.png")
	if tex:
		print("metal.png size: %dx%d" % [tex.get_width(), tex.get_height()])
	var ps: PackedScene = load("res://assets/models/kotel.fbx")
	if ps == null:
		print("FBX load FAILED")
		quit()
		return
	var root := ps.instantiate()
	_walk(root, 0)
	quit()


func _walk(n: Node, d: int) -> void:
	var info := "%s- %s (%s)" % ["  ".repeat(d), n.name, n.get_class()]
	if n is MeshInstance3D:
		var aabb := (n as MeshInstance3D).get_aabb()
		info += " aabb=%.2f,%.2f,%.2f pos=%.2f,%.2f,%.2f" % [
			aabb.size.x, aabb.size.y, aabb.size.z,
			aabb.position.x, aabb.position.y, aabb.position.z]
	print(info)
	for c in n.get_children():
		_walk(c, d + 1)
