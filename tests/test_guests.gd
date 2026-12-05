extends Node
## Guard for the flattened guests zone: scenes/tavern/guests.tscn must contain
## real, editable nodes (tables with their chairs inside) rather than links to
## table.tscn / mug_tray.tscn, and every script must still find its props.

## Godot loads a scene whose script fails to parse with no script at all, so its
## nodes lose their groups and checks quietly disappear instead of failing. Raise
## this only together with checks actually added here.
const EXPECT_CHECKS := 23

var checks := 0
var fails := 0


func _expect(cond: bool, what: String) -> int:
	if not cond:
		print("   FAIL ", what)
		return 1
	print("   ok   ", what)
	return 0


func _ready() -> void:
	var zone: Node = load("res://scenes/tavern/guests.tscn").instantiate()
	add_child(zone)
	await get_tree().physics_frame
	await get_tree().physics_frame

	# --- the file itself must not instance the old sub-scenes ---
	var text := _read("res://scenes/tavern/guests.tscn")
	checks += 1
	fails += _expect("table.tscn" not in text and "chair.tscn" not in text and "mug_tray.tscn" not in text,
			"guests.tscn no longer links to table/chair/mug_tray scenes")
	checks += 1
	fails += _expect("stol2.glb" in text and "chair.glb" in text, "the .glb models stay instances")

	# --- real nodes, not instance wrappers ---
	for path in ["Spawner", "Table_hall", "Table_corner"]:
		var n := zone.get_node_or_null(NodePath(path))
		checks += 1
		fails += _expect(n != null and n.owner == zone, "%s exists and is owned by the zone" % path)
	for path in ["Table_hall/Model", "Table_hall/ChairNorth", "Table_hall/ChairSouth",
			"Table_corner/Model", "Table_corner/ChairNorth", "Table_corner/ChairSouth"]:
		var d := zone.get_node_or_null(NodePath(path))
		checks += 1
		fails += _expect(d != null, "%s is reachable inside the scene" % path)

	checks += 1
	fails += _expect(zone.get_node("Table_hall") is StaticBody3D, "a table is a StaticBody3D")
	checks += 1
	fails += _expect(zone.get_node("Table_hall/ChairNorth") is Node3D, "a chair is a Node3D")
	checks += 1
	fails += _expect(zone.get_node("Table_hall/ChairNorth").get_script() != null, "the chair script survived")

	# --- authored transforms kept ---
	var hall: Node3D = zone.get_node("Table_hall")
	var corner: Node3D = zone.get_node("Table_corner")
	checks += 1
	fails += _expect(hall.global_position.is_equal_approx(Vector3(1.55, 0.15, 1.3)), "Table_hall at (1.55, 0.15, 1.3)")
	checks += 1
	fails += _expect(corner.global_position.is_equal_approx(Vector3(1.55, 0.15, -1.9)), "Table_corner at (1.55, 0.15, -1.9)")
	# table.gd re-seats every chair in _ready: out to the plank edge + chair_room.
	# What must survive the flattening is that binding happens at all.
	var chair: Node3D = zone.get_node("Table_hall/ChairNorth")
	var room := float(GameData.tv("chair_room", 0.62))
	var dz := hall.global_position.z - chair.global_position.z
	checks += 1
	fails += _expect(absf(dz - (hall._half.y + room)) < 0.02,
			"the table re-seated its chair (%.2f m north, plank %.2f + room %.2f)" % [dz, hall._half.y, room])
	checks += 1
	fails += _expect(chair.table == hall and chair.top_y > 0.2, "the chair is bound to its table and knows its seat height")

	# --- scripts still do their jobs at runtime ---
	checks += 1
	fails += _expect(_group("tables") == 2, "group tables has 2 (got %d)" % _group("tables"))
	checks += 1
	fails += _expect(_group("chairs") == 4, "group chairs has 4 (got %d)" % _group("chairs"))
	checks += 1
	fails += _expect(_group("spawner") == 1, "group spawner has 1 (got %d)" % _group("spawner"))
	var sp: Node = zone.get_node("Spawner")
	checks += 1
	fails += _expect(sp.queue_step == Vector3(1.2, 0, 0) and sp.door == Vector3(8, 0, 8),
			"the spawner exports kept their authored values")
	checks += 1
	fails += _expect(_has_mesh(zone.get_node("Table_hall")), "the table model has meshes after load")

	if checks != EXPECT_CHECKS:
		print("   FAIL coverage: %d checks ran, %d expected — some script failed to parse" % [
			checks, EXPECT_CHECKS])
		fails += 1
	print("TEST GUESTS: %d/%d checks passed" % [checks - fails, checks])
	get_tree().quit(0 if fails == 0 else 1)


func _group(name: String) -> int:
	return get_tree().get_nodes_in_group(name).size()


func _has_mesh(node: Node) -> bool:
	return not node.find_children("*", "MeshInstance3D", true, false).is_empty()


func _read(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	return f.get_as_text() if f != null else ""
