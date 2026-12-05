extends RefCounted
## Walkers in the hall (gnomes, elves, the guard, cutscene actors) step around
## the tables instead of through them.
##
## Every table (group "tables") is a circle round what is actually drawn: its
## Model's footprint, wherever the editor moved it, plus half a body width.
## A walker whose straight line to the goal crosses a circle heads for that
## circle's tangent on the goal's side, so he curves round the table and goes
## on. A goal inside a circle (a chair at that table) is approached from its own
## side: round the table to the near edge first, then straight in.

const BODY := 0.22      # half a guest's width, kept clear of the plank edge
const MARGIN := 0.06    # extra angle off the tangent, radians

static var _circles: Array = []   # [Vector2 centre, float radius]
static var _frame := -1


## The table circles, measured once per physics frame and shared by everyone.
static func circles(tree: SceneTree) -> Array:
	var f := Engine.get_physics_frames()
	if f == _frame:
		return _circles
	_frame = f
	_circles = []
	if tree == null:
		return _circles
	for t in tree.get_nodes_in_group("tables"):
		if not (t is Node3D) or not (t as Node3D).is_visible_in_tree():
			continue
		var art: Node3D = (t as Node3D).get_node_or_null("Model") as Node3D
		var bb := PropFit.aabb_of(art if art != null else t)
		if bb.size.x < 0.05 or bb.size.z < 0.05:
			continue
		var c := bb.get_center()
		# a near-square plank: the circle through its corners, a hair inside
		var r := Vector2(bb.size.x, bb.size.z).length() * 0.5 * 0.97 + BODY
		_circles.append([Vector2(c.x, c.z), r])
	return _circles


## Which way to walk from `from` toward `goal`: a flat unit vector (y = 0),
## or zero when already there.
static func heading(tree: SceneTree, from: Vector3, goal: Vector3) -> Vector3:
	var p := Vector2(from.x, from.z)
	var g := Vector2(goal.x, goal.z)
	if p.distance_to(g) < 0.001:
		return Vector3.ZERO
	var cs := circles(tree)
	# a goal inside a table's circle: aim for the edge on its side first
	for c in cs:
		var centre: Vector2 = c[0]
		var r: float = c[1]
		if centre.distance_to(g) < r:
			if centre.distance_to(p) < r + 0.12:
				return _flat(g - p)   # at the edge already: straight in
			var out := g - centre
			if out.length() < 0.01:
				out = p - centre
			g = centre + out.normalized() * (r + 0.05)
			break
	var to := g - p
	var dist := to.length()
	if dist < 0.001:
		return Vector3.ZERO
	var dir := to / dist
	var hit_t := INF
	var hit: Array = []
	for c in cs:
		var centre: Vector2 = c[0]
		var r: float = c[1]
		var rel := centre - p
		var d := rel.length()
		if d < r:
			if centre.distance_to(Vector2(goal.x, goal.z)) < r:
				continue   # walking in to a chair at this very table
			# pushed inside by the crowd: out sideways, toward the goal's side
			var side := 1.0 if rel.cross(to) >= 0.0 else -1.0
			var away := -rel / maxf(d, 0.001)
			return _flat(away + (rel / maxf(d, 0.001)).rotated(side * PI * 0.5))
		var t := clampf(rel.dot(dir), 0.0, dist)
		if (p + dir * t).distance_to(centre) >= r:
			continue
		if rel.dot(dir) < hit_t:
			hit_t = rel.dot(dir)
			hit = c
	if hit.is_empty():
		return _flat(to)
	var hc: Vector2 = hit[0]
	var hr: float = hit[1]
	var rel := hc - p
	var d := rel.length()
	var ang := asin(clampf(hr / d, 0.0, 1.0)) + MARGIN
	var side := 1.0 if rel.cross(to) >= 0.0 else -1.0
	return _flat((rel / d).rotated(side * ang))


## A walkable polyline from `from` to `to` (the end point included), for
## tweened walks such as the cutscene actors'. `step` is metres per sample.
static func route(tree: SceneTree, from: Vector3, to: Vector3, step := 0.12) -> PackedVector3Array:
	var pts := PackedVector3Array()
	var p := from
	var last_dir := Vector3.ZERO
	for i in 400:
		var flat_left := Vector2(to.x - p.x, to.z - p.z).length()
		if flat_left <= step:
			break
		var h := heading(tree, p, to)
		if h == Vector3.ZERO:
			break
		p += h * step
		# keep only the corners of the path, not every sample
		if last_dir != Vector3.ZERO and h.dot(last_dir) < 0.995:
			pts.append(p)
		last_dir = h
	pts.append(to)
	return pts


static func _flat(v: Vector2) -> Vector3:
	if v.length() < 0.0001:
		return Vector3.ZERO
	var n := v.normalized()
	return Vector3(n.x, 0.0, n.y)
