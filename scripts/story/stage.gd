extends RefCounted
## Set dressing for the story cutscenes, built only from the project's own models
## (assets/models/*.glb and the gnome rig): props sized with PropFit, gnome
## actors, flickering torch/candle lights, a club in a gnome's hand.

const StageActor := preload("res://scripts/story/stage_actor.gd")
const Flicker := preload("res://scripts/story/flicker.gd")


## A model on its own holder at `at`, sized to `size` metres (height by default)
## and seated on the holder's floor. `yaw` turns the holder afterwards.
static func prop(parent: Node3D, path: String, at: Vector3, size: float,
		by_height := true, yaw := 0.0) -> Node3D:
	var holder := Node3D.new()
	holder.name = path.get_file().get_basename().capitalize().replace(" ", "")
	parent.add_child(holder)
	holder.global_position = at
	if not ResourceLoader.exists(path):
		return holder
	var ps: Variant = load(path)
	if not (ps is PackedScene):
		return holder
	var model: Node3D = (ps as PackedScene).instantiate()
	holder.add_child(model)
	PropFit.refit(model, holder, size, by_height)
	holder.rotation.y = yaw
	return holder


## Top of a prop in world space (a table top, a stool seat).
static func top_of(n: Node3D) -> float:
	var bb := PropFit.aabb_of(n)
	return bb.end.y


static func actor(parent: Node3D, model_id: String, at: Vector3, height := 1.3) -> Node3D:
	var a: Node3D = StageActor.new()
	a.name = "Actor_" + model_id
	parent.add_child(a)
	a.global_position = at
	a.build(model_id, height)
	return a


static func light(parent: Node3D, at: Vector3, color: Color, energy: float,
		reach: float, flicker := true) -> OmniLight3D:
	var l: OmniLight3D = Flicker.new() if flicker else OmniLight3D.new()
	l.light_color = color
	l.light_energy = energy
	l.omni_range = reach
	l.omni_attenuation = 1.4
	l.shadow_enabled = true
	parent.add_child(l)
	l.global_position = at
	return l


## A torch on a wall: the model, a warm flickering light at its head and its
## crackle (the sound lane's "fire" loop).
static func torch(parent: Node3D, at: Vector3, size := 0.45) -> Node3D:
	var t := prop(parent, "res://assets/models/fakel.glb", at, size)
	light(parent, at + Vector3(0, size * 1.05, 0.12), Color(1.0, 0.58, 0.25), 2.4, 4.5)
	var sfx := parent.get_node_or_null("/root/Sfx")
	if sfx != null and sfx.has_method("start_loop"):
		sfx.start_loop("fire", t)
	return t


## The wooden club in the actor's right hand: the firewood model (drova.glb, the
## project's only wood-bark asset) drawn out into a stick, sticking forward out
## of the fist.
static func give_club(a: Node3D, length := 0.5, thick := 0.08) -> Node3D:
	var arm: Node3D = a.call("hand_node")
	if arm == null:
		return null
	var hand := Vector3.ZERO
	for c in arm.get_children():
		if c is MeshInstance3D:
			var bb: AABB = (c as MeshInstance3D).transform * (c as MeshInstance3D).get_aabb()
			hand = Vector3(bb.end.x - bb.size.x * 0.08, bb.get_center().y, bb.get_center().z)
	var grip := Node3D.new()
	grip.name = "Club"
	arm.add_child(grip)
	grip.position = hand
	if ResourceLoader.exists("res://assets/models/drova.glb"):
		var model: Node3D = (load("res://assets/models/drova.glb") as PackedScene).instantiate()
		grip.add_child(model)
		var mis := model.find_children("*", "MeshInstance3D", true, false)
		if not mis.is_empty():
			var mi := mis[0] as MeshInstance3D
			var ab: AABB = model.transform.affine_inverse() * mi.global_transform * mi.get_aabb() 					if mi.is_inside_tree() else mi.transform * mi.get_aabb()
			var sz := ab.size
			model.scale = Vector3(thick / maxf(sz.x, 0.001), thick / maxf(sz.y, 0.001),
					length / maxf(sz.z, 0.001))
			model.position = -ab.get_center() * model.scale + Vector3(0.0, 0.0, length * 0.3)
	# forward and up out of the fist (the arm runs along its +X), so the club
	# reads from the front instead of pointing straight at the camera
	grip.rotation.y = -PI * 0.25
	a.set("club", grip)
	a.call("hold_mug", true)
	return grip


## Floor height under a point (first hit straight down), else `fallback`.
static func floor_y(world: World3D, at: Vector3, fallback := 0.0) -> float:
	if world == null:
		return fallback
	var q := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 1.5, at + Vector3.DOWN * 6.0)
	var hit := world.direct_space_state.intersect_ray(q)
	return float(hit.position.y) if not hit.is_empty() else fallback


## Plain dark ground for exterior night shots (no model for it in the project).
static func ground(parent: Node3D, at: Vector3, size: float, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(size, size)
	mi.mesh = pm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 1.0
	mi.material_override = mat
	parent.add_child(mi)
	mi.global_position = at
	return mi


static func sfx(host: Node, id: String, at: Vector3) -> void:
	var s := host.get_node_or_null("/root/Sfx")
	if s != null and s.has_method("play"):
		s.play(id, at)
