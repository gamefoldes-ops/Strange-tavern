extends Node
## Voices the guests from outside (customer.gd / chair.gd are never edited):
## the bell door when a dwarf arrives, a chair scrape when he sits, the wooden
## mug on the table when he finishes drinking, the plain door when he leaves.
## Tracks customers by instance id and polls their public `state`.

var _known := {}
var _states := {}
var _last_pos := {}


func _process(_delta: float) -> void:
	var seen := {}
	for c in get_tree().get_nodes_in_group("customers"):
		var id := c.get_instance_id()
		seen[id] = true
		var pos := (c as Node3D).global_position if c is Node3D else Vector3.ZERO
		_last_pos[id] = pos
		var st := int(c.get("state")) if c.get("state") != null else -1
		if not _known.has(id):
			_known[id] = true
			_states[id] = st
			Sfx.play("door_bell", pos)
			continue
		var prev := int(_states.get(id, -1))
		# WALK_TO_TABLE -> SIT: the chair scrapes
		if st == c.State.SIT and prev == c.State.WALK_TO_TABLE:
			var chair: Node3D = c.get("chair") as Node3D
			Sfx.play("chair", chair.global_position if chair != null else pos)
		# DRINK -> LEAVE: the empty mug lands on the table
		if st == c.State.LEAVE and prev == c.State.DRINK:
			Sfx.play("mug_table", pos)
		_states[id] = st
	for id in _known.keys():
		if not seen.has(id):
			Sfx.play("door", _last_pos.get(id, Vector3.ZERO))
			_known.erase(id)
			_states.erase(id)
			_last_pos.erase(id)