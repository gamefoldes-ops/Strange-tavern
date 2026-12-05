extends Node
## The map must produce a walkable trimesh collider, and both door leaves must
## hinge at a measured jamb, swing on E and carry their collider with them.
## Run: Godot --headless --path . res://tests/test_map_doors.tscn

var checks := 0
var fails := 0


func _expect(ok: bool, what: String) -> int:
	if not ok:
		push_warning("FAIL: " + what)
		return 1
	print("  ok  " + what)
	return 0


func _done() -> void:
	print("== test_map_doors: %d checks, %d failed ==" % [checks, fails])
	get_tree().quit(1 if fails > 0 else 0)


func _ready() -> void:
	var map: Node = (load("res://scenes/tavern/map.tscn") as PackedScene).instantiate()
	add_child(map)
	await get_tree().physics_frame
	var tris := 0
	for c in map.find_children("*", "CollisionShape3D", true, false):
		if c.shape is ConcavePolygonShape3D:
			tris = c.shape.get_faces().size() / 3
	checks += 1; fails += _expect(tris > 1000, "map collider has %d triangles" % tris)
	await get_tree().physics_frame
	var wall := PhysicsRayQueryParameters3D.create(Vector3(20, 1.5, -2), Vector3(-20, 1.5, -2))
	var wall_hit := get_viewport().world_3d.direct_space_state.intersect_ray(wall)
	checks += 1; fails += _expect(not wall_hit.is_empty() and wall_hit.collider == map,
		"map walls stop a physics ray")

	# The kitchen stair mesh is 0.12 m steps, which a CharacterBody3D cannot climb;
	# an invisible ramp is laid over it and buried in the kitchen floor at the bottom.
	var ramp := map.get_node_or_null("WalkRamps/KitchenStairs")
	checks += 1; fails += _expect(ramp != null, "kitchen stairs have a walk ramp")
	var heights := []
	var slope_ok := true
	for z in [-5.6, -6.0, -6.4, -6.8]:
		var q := PhysicsRayQueryParameters3D.create(Vector3(2.37, 1.0, z), Vector3(2.37, -2.0, z))
		var hit := get_viewport().world_3d.direct_space_state.intersect_ray(q)
		heights.append(hit.position.y if not hit.is_empty() else 99.0)
		if hit.is_empty() or hit.normal.y > 0.95 or hit.normal.y < 0.7:
			slope_ok = false
	checks += 1; fails += _expect(slope_ok, "stair ramp reads as one even slope")
	checks += 1; fails += _expect(heights[0] > heights[1] and heights[1] > heights[2] and heights[2] > heights[3],
		"ramp descends monotonically (%s)" % str(heights))
	var foot := PhysicsRayQueryParameters3D.create(Vector3(2.37, 0.5, -7.3), Vector3(2.37, -2.0, -7.3))
	var foot_hit := get_viewport().world_3d.direct_space_state.intersect_ray(foot)
	checks += 1; fails += _expect(not foot_hit.is_empty() and foot_hit.normal.y > 0.95 and absf(foot_hit.position.y + 0.86) < 0.03,
		"ramp bottom merges into the kitchen floor (y=%.2f)" % (foot_hit.position.y if not foot_hit.is_empty() else 99.0))

	# The cellar flight (kitchen -> basement) has the same 0.12 m risers; a second
	# ramp runs down the middle of the same stairwell, z -7.80..-8.80.
	var cellar := map.get_node_or_null("WalkRamps/CellarStairs")
	checks += 1; fails += _expect(cellar != null, "cellar stairs have a walk ramp")
	var cellar_h := []
	var cellar_ok := true
	for cx in [-5.6, -5.0, -4.4, -3.8]:
		var q := PhysicsRayQueryParameters3D.create(Vector3(cx, 1.0, -8.3), Vector3(cx, -3.0, -8.3))
		var hit := get_viewport().world_3d.direct_space_state.intersect_ray(q)
		cellar_h.append(hit.position.y if not hit.is_empty() else 99.0)
		if hit.is_empty() or hit.normal.y > 0.95 or hit.normal.y < 0.7:
			cellar_ok = false
	checks += 1; fails += _expect(cellar_ok, "cellar ramp reads as one even slope")
	checks += 1; fails += _expect(cellar_h[0] < cellar_h[1] and cellar_h[1] < cellar_h[2] and cellar_h[2] < cellar_h[3],
		"cellar ramp climbs eastward (%s)" % str(cellar_h))
	# The stone terrace covers the cellar, so probe from below its slab.
	var cellar_foot := PhysicsRayQueryParameters3D.create(Vector3(-6.6, -1.0, -8.3), Vector3(-6.6, -3.0, -8.3))
	var cellar_foot_hit := get_viewport().world_3d.direct_space_state.intersect_ray(cellar_foot)
	checks += 1; fails += _expect(not cellar_foot_hit.is_empty() and cellar_foot_hit.normal.y > 0.95 and absf(cellar_foot_hit.position.y + 1.95) < 0.03,
		"cellar ramp ends on the basement floor (y=%.2f)" % (cellar_foot_hit.position.y if not cellar_foot_hit.is_empty() else 99.0))

	var x := 20.0
	for path in ["res://scenes/tavern/door_main.tscn", "res://scenes/tavern/door_simple.tscn"]:
		var door: Node3D = (load(path) as PackedScene).instantiate()
		door.position = Vector3(x, 0, 0)
		x += 5.0
		add_child(door)
		await get_tree().physics_frame
		var cs := _own_shape(door)
		checks += 1; fails += _expect(cs != null and cs.shape is BoxShape3D,
			"%s: collider is a direct child of the body" % path.get_file())
		if cs == null:
			continue
		checks += 1; fails += _expect(absf(cs.position.x) > 0.1,
			"%s: pivot sits on the leaf edge (shape x=%.2f)" % [path.get_file(), cs.position.x])
		checks += 1; fails += _expect(door.get_prompt() == "Открыть (E)",
			"%s: closed prompt" % path.get_file())
		var side: int = int(door.get("hinge_side"))
		var ox: float = door.position.x + (0.7 if side == 0 else -0.7)
		var closed_hit := _ray(ox, door)
		checks += 1; fails += _expect(closed_hit, "%s: closed door blocks the way" % path.get_file())
		door.interact(null)
		await get_tree().create_timer(0.7).timeout
		await get_tree().physics_frame
		var want: float = deg_to_rad(float(door.get("open_angle_deg"))) * (1.0 if side == 0 else -1.0)
		checks += 1; fails += _expect(absf(angle_difference(door.rotation.y, want)) < 0.01,
			"%s: swung to %.0f°" % [path.get_file(), rad_to_deg(door.rotation.y)])
		checks += 1; fails += _expect(bool(door.is_open()) and door.get_prompt() == "Закрыть (E)",
			"%s: open prompt" % path.get_file())
		checks += 1; fails += _expect(not _ray(ox, door),
			"%s: open door lets the ray through" % path.get_file())
		door.interact(null)
		await get_tree().create_timer(0.7).timeout
		await get_tree().physics_frame
		checks += 1; fails += _expect(absf(door.rotation.y) < 0.01,
			"%s: closed again" % path.get_file())
		checks += 1; fails += _expect(_ray(ox, door),
			"%s: collider came back with the leaf" % path.get_file())

	# The three doors the author's scene carried now stand in the building itself.
	var world: Node = (load("res://scenes/world.tscn") as PackedScene).instantiate()
	add_child(world)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var specs := [
		{"name": "DoorKitchen", "from": Vector3(2.3775, 1.0, -3.5), "to": Vector3(2.3775, 1.0, -5.6)},
		{"name": "DoorCellar", "from": Vector3(-2.7, -0.4, -8.27), "to": Vector3(-4.4, -0.4, -8.27),
			"prompt": "Открыть (E) · Запереть (F)"},
	]
	for spec in specs:
		var door: Node = world.get_node_or_null(spec.name)
		checks += 1; fails += _expect(door != null, "%s stands in the building" % spec.name)
		if door == null:
			continue
		checks += 1; fails += _expect(door.get_prompt() == str(spec.get("prompt", "Открыть (E)")),
			"%s: closed prompt (%s)" % [spec.name, door.get_prompt()])
		checks += 1; fails += _expect(_hit_is(spec.from, spec.to, door), "%s: closed leaf stops the way" % spec.name)
		door.interact(null)
		await get_tree().create_timer(0.7).timeout
		await get_tree().physics_frame
		checks += 1; fails += _expect(not _hit_is(spec.from, spec.to, door) and door.get_prompt() == "Закрыть (E)",
			"%s: open leaf clears the way" % spec.name)
		door.interact(null)
		await get_tree().create_timer(0.7).timeout
		await get_tree().physics_frame
		checks += 1; fails += _expect(_hit_is(spec.from, spec.to, door), "%s: closed again" % spec.name)

	# The cellar door carries a lock: F turns it over while the leaf is shut, a
	# locked leaf ignores E and keeps blocking the way, F opens it again.
	var cellar_door: Node = world.get_node_or_null("DoorCellar")
	if cellar_door != null:
		var a := Vector3(-2.7, -0.4, -8.27)
		var b := Vector3(-4.4, -0.4, -8.27)
		checks += 1; fails += _expect(bool(cellar_door.get("lockable")), "DoorCellar is lockable")
		cellar_door.call("key_action", KEY_F)
		checks += 1; fails += _expect(bool(cellar_door.call("is_locked")), "F locks the shut leaf")
		checks += 1; fails += _expect(cellar_door.get_prompt() == "Заперто — отпереть (F)",
			"locked prompt (%s)" % cellar_door.get_prompt())
		var yaw_before: float = cellar_door.rotation.y
		cellar_door.interact(null)
		await get_tree().physics_frame
		checks += 1; fails += _expect(bool(cellar_door.call("is_locked"))
			and absf(angle_difference(cellar_door.rotation.y, yaw_before)) < 0.01 and _hit_is(a, b, cellar_door),
			"E leaves the locked leaf shut")
		cellar_door.call("key_action", KEY_F)
		checks += 1; fails += _expect(not bool(cellar_door.call("is_locked")), "F unlocks it again")
		cellar_door.interact(null)
		await get_tree().create_timer(0.7).timeout
		await get_tree().physics_frame
		checks += 1; fails += _expect(not _hit_is(a, b, cellar_door) and cellar_door.get_prompt() == "Закрыть (E)",
			"unlocked leaf opens on E")
		cellar_door.call("key_action", KEY_F)
		checks += 1; fails += _expect(not bool(cellar_door.call("is_locked")), "F will not lock an open leaf")
		cellar_door.interact(null)
		await get_tree().create_timer(0.7).timeout
		await get_tree().physics_frame
		checks += 1; fails += _expect(_hit_is(a, b, cellar_door) and not bool(cellar_door.call("is_locked")),
			"leaf closes unlocked again")

	# The round front door is decoration: only NPCs use it, the player cannot.
	var main_door: Node = world.get_node_or_null("DoorMain")
	checks += 1; fails += _expect(main_door != null, "DoorMain stands in the building")
	if main_door != null:
		checks += 1; fails += _expect(bool(main_door.get("decorative")) and not main_door.is_in_group("interactable"),
			"DoorMain is decoration, not player-operable")
		checks += 1; fails += _expect(main_door.get_prompt() == "" and _own_shape(main_door) == null,
			"DoorMain has no prompt and no collider")
		var main_yaw: float = main_door.rotation.y
		main_door.interact(null)
		await get_tree().create_timer(0.6).timeout
		checks += 1; fails += _expect(absf(angle_difference(main_door.rotation.y, main_yaw)) < 0.001,
			"E leaves the decorative door shut")
		checks += 1; fails += _expect(not _hit_is(Vector3(-0.24, 1.0, 2.6), Vector3(-0.24, 1.0, 4.3), main_door),
			"the leaf never blocks the player's ray")

	_done()


func _hit_is(from: Vector3, to: Vector3, node: Node) -> bool:
	var q := PhysicsRayQueryParameters3D.create(from, to)
	var hit := get_viewport().world_3d.direct_space_state.intersect_ray(q)
	return not hit.is_empty() and hit.collider == node


func _own_shape(door: Node) -> CollisionShape3D:
	for c in door.get_children():
		if c is CollisionShape3D:
			return c
	return null


func _ray(x: float, door: Node) -> bool:
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, 0.2, 3), Vector3(x, 0.2, -3))
	var hit := get_viewport().world_3d.direct_space_state.intersect_ray(q)
	return not hit.is_empty() and hit.collider == door
