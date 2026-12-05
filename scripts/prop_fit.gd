class_name PropFit
extends RefCounted
## GLB exports bake their own unit scale (a "2 m" pot can arrive as 270 units),
## so a prop cannot trust the file's numbers: measure the real WORLD AABB, scale
## empirically, then drop the bottom onto the owning root's floor and centre it
## on the root's x/z. Never anchor to bare -center — that collapses every copy
## of the prop to the world origin (the barrel bug).
##
## Two regimes, decided by the scene file itself:
##   authored transform  -> the artist placed it, the viewport IS the spec, the
##                          game must show it untouched (fit() does nothing)
##   identity transform  -> nobody hand-tuned it yet, so size it from the table


static func world_aabb(mi: MeshInstance3D) -> AABB:
	var a := mi.get_aabb()
	var gt := mi.global_transform
	var out := AABB(gt * a.position, Vector3.ZERO)
	for i in 8:
		out = out.expand(gt * a.get_endpoint(i))
	return out


static func aabb_of(root: Node) -> AABB:
	var out := AABB()
	var first := true
	# the root can BE the visible mesh (a MeshInstance3D dropped in the scene
	# with a .tres mesh), not only a holder of mesh children
	if root is MeshInstance3D:
		out = world_aabb(root)
		first = false
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var a := world_aabb(mi)
		if first:
			out = a
			first = false
		else:
			out = out.merge(a)
	if first:
		out = AABB(root.global_position, Vector3.ONE * 0.1)
	return out


## True when the level author moved, turned or resized this node in the editor.
## Hand the transform back to the automatic fit by resetting it to position 0,
## rotation 0, scale 1 in the Inspector.
static func authored(n: Node3D) -> bool:
	if n == null:
		return false
	return n.position != Vector3.ZERO or n.rotation != Vector3.ZERO \
		or not n.scale.is_equal_approx(Vector3.ONE)


## target = metres. by_height scales to the vertical size instead of the longest
## dimension (use it for things that are wider than they are tall).
## A node nobody touched in the editor is measured, sized and dropped onto the
## root's floor; an authored one is left exactly as the viewport shows it.
static func fit(model: Node3D, root: Node3D, target: float, by_height := false) -> void:
	if authored(model):
		return
	var bb := aabb_of(model)
	var dim: float = bb.size.y if by_height else maxf(bb.size.x, maxf(bb.size.y, bb.size.z))
	if dim <= 0.001:
		return
	model.scale *= target / dim
	anchor(model, root)


## Seat a node on root's floor and centre it on root's x/z, without touching its
## size or rotation.
static func anchor(model: Node3D, root: Node3D) -> void:
	var bb := aabb_of(model)
	var c := bb.get_center()
	var r := root.global_position
	model.global_position += Vector3(r.x - c.x, r.y - bb.position.y, r.z - c.z)


## Same sizing as fit() for a node the CODE lays out: copies generated from one
## authored template (firewood bundles, shelf tools, the pile under the pot).
## There his transform describes the whole prop, so it cannot be the size of one
## copy — resize and seat it on its holder regardless.
static func refit(model: Node3D, root: Node3D, target: float, by_height := false) -> void:
	model.position = Vector3.ZERO
	var bb := aabb_of(model)
	var dim: float = bb.size.y if by_height else maxf(bb.size.x, maxf(bb.size.y, bb.size.z))
	if dim <= 0.001:
		return
	model.scale *= target / dim
	anchor(model, root)


## Physics that follows the art: a box around wherever the model actually
## stands, so E works on the visible prop instead of on an empty root. The AABB
## is world metres while the shape hangs under a possibly scaled root, so that
## scale is divided back out.
static func wrap(root: Node3D, model: Node, col: CollisionShape3D, pad := 1.0) -> void:
	var bb := aabb_of(model)
	if bb.size.length() <= 0.001:
		return
	var gs := root.global_transform.basis.get_scale()
	var shape := BoxShape3D.new()
	shape.size = Vector3(
		maxf(0.05, bb.size.x / maxf(0.01, absf(gs.x))),
		maxf(0.05, bb.size.y / maxf(0.01, absf(gs.y))),
		maxf(0.05, bb.size.z / maxf(0.01, absf(gs.z)))) * pad
	col.shape = shape
	col.global_position = bb.get_center()


## Reuse the CollisionShape3D the author left in the scene instead of adding a
## second one: two shapes on one body read as an invisible wall around the prop.
static func collider_under(root: Node3D) -> CollisionShape3D:
	for c in root.get_children():
		if c is CollisionShape3D:
			return c
	var col := CollisionShape3D.new()
	root.add_child(col)
	return col
