extends "res://scripts/tavern/gnome_actor.gd"
## A gnome on a cutscene set: the guests' own rig (gnome_actor.gd), animated by
## itself every frame, plus the few moves the story scripts ask for.

var club: Node3D = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(delta: float) -> void:
	animate(delta)


## Turn to look at a point on the floor plane (model front is +Z).
func face(point: Vector3) -> void:
	var d := point - global_position
	d.y = 0.0
	if d.length() > 0.001:
		look_at(global_position + d, Vector3.UP, true)


## Walk in a straight line; returns the seconds it takes (the tween runs alone).
func walk_to(to: Vector3, speed := 1.1) -> float:
	face(to)
	set_walking(true)
	var secs := maxf(0.05, global_position.distance_to(to) / maxf(speed, 0.05))
	var tw := create_tween()
	tw.tween_property(self, "global_position", to, secs)
	tw.tween_callback(set_walking.bind(false))
	return secs


## Raise the right arm and bring it down hard: the club blow. Lands at ~0.42 s.
func swing() -> void:
	var tw := create_tween()
	tw.tween_property(self, "_sip", 1.0, 0.3).set_trans(Tween.TRANS_SINE)
	tw.tween_interval(0.08)
	tw.tween_property(self, "_sip", 0.0, 0.06)
	tw.parallel().tween_property(self, "_nod", 0.12, 0.06)
	tw.tween_property(self, "_nod", 0.0, 0.3)


## Shoulders shake with sobs, the hand wipes the eyes now and then.
func sob(times := 3) -> void:
	var tw := create_tween()
	for i in times:
		tw.tween_callback(hop.bind(0.025))
		tw.tween_interval(0.28)
		tw.tween_callback(hop.bind(0.02))
		tw.tween_interval(0.35)
		if i % 2 == 1:
			tw.tween_callback(sip_nod)
			tw.tween_interval(0.5)


## Laughter: quick little hops.
func laugh(times := 3) -> void:
	var tw := create_tween()
	for i in times:
		tw.tween_callback(hop.bind(0.06))
		tw.tween_interval(0.22)


## The right hand's far end in this actor's space (the arms are rigid T-pose
## meshes hung at the shoulder; see gnome_actor.gd).
func hand_node() -> Node3D:
	return _arm_r
