extends Node
## Headless measure of the alchemy prop batch: real imported world AABB, node
## names and mesh count, so station placement targets are numbers, not guesses.
## Run: Godot --headless --path . res://tests/inspect_props.tscn

const NAMES := ["alhimica", "stol", "kuvshin", "knigga", "kolba", "retorta", "stupa",
	"pestik", "sklanka", "sklanka_burdga", "nektar", "shkural", "sir",
	"muhomoroboroten", "svecha", "fakel", "chain", "koster", "vedro", "meshok",
	"kotel2", "chesi", "pesok", "kotel_lid", "kostyor", "kolodec", "mernaia_loshka", "alhimica"]


func _ready() -> void:
	var seen := {}
	for n in NAMES:
		if seen.has(n):
			continue
		seen[n] = true
		var p := "res://assets/models/%s.glb" % n
		if not ResourceLoader.exists(p):
			print("%-20s MISSING" % n)
			continue
		var scene: PackedScene = load(p)
		var inst := scene.instantiate()
		add_child(inst)
		await get_tree().process_frame
		var bb := PropFit.aabb_of(inst)
		var meshes := inst.find_children("*", "MeshInstance3D", true, false)
		var names := []
		for c in inst.find_children("*", "*", true, false):
			if names.size() < 6:
				names.append(str(c.get_name()) + ":" + c.get_class())
		print("%-20s size=[%.2f %.2f %.2f] pos=[%.2f %.2f %.2f] max=%.2f mesh=%d  %s" % [
			n, bb.size.x, bb.size.y, bb.size.z, bb.position.x, bb.position.y, bb.position.z,
			maxf(bb.size.x, maxf(bb.size.y, bb.size.z)), meshes.size(), " ".join(names)])
		inst.queue_free()
		await get_tree().process_frame
	get_tree().quit(0)
