extends Node3D
## A pixel-art gnome body. The authored FBX is one rigid T-pose mesh with atlas
## UVs and no skeleton, so build() cuts it into five parts (torso, two arms, two
## boots) and animates the parts as a hand-made rig: arms hang at the sides and
## swing with the stride, the boots step, the body bobs. Cutting is triangle
## based: an arm is everything past |x| > 20% of height at shoulder level, a boot
## is the bottom sliver below the tunic.
## The atlas texture is applied per part with NEAREST filtering: that is what
## makes the pixel art read as pixel art instead of a smeared blur.

const MODELS := {
	"gnom3": {
		"scene": "res://assets/models/gnomes/GNOM3.fbx",
		"tex": "res://assets/textures/gnomes/gnom3.png",
	},
	"gnom4": {
		"scene": "res://assets/models/gnomes/GNOM4.fbx",
		"tex": "res://assets/textures/gnomes/gnom44.png",
	},
	"gnom6": {
		"scene": "res://assets/models/gnomes/GNOM6.fbx",
		"tex": "res://assets/textures/gnomes/ATLL.png",
	},
	"police": {
		"scene": "res://assets/models/gnomes/GNOM_police.fbx",
		"tex": "res://assets/textures/gnomes/altgnom_Police.png",
	},
	# a rigid low-poly robed figure: one cloak mesh plus a face and two hands
	# as separate surfaces, no skeleton and no limbs to cut
	"elf": {
		"scene": "res://assets/models/ELF.glb",
		"tex": "",
		"elf": true,
	},
}
const FALLBACK_IDS := ["gnom3", "gnom4", "gnom6"]

## The robe keeps its own colour per visitor (client "color"), the face and
## hands get a warm skin tone so the hood does not read as a blank void.
const ELF_CLOAK := Color(0.55, 0.7, 0.85)
const ELF_SKIN := Color(0.95, 0.82, 0.7)

# Cut lines, as fractions of the final height.
const ARM_X := 0.20      # arm triangles start here, out from the body
const ARM_Y0 := 0.45
const ARM_Y1 := 0.85
const BOOT_Y := 0.10     # boots are the only geometry below this
const SHOULDER := Vector2(0.17, 0.615)
const HIP := Vector2(0.09, 0.22)

const P_BODY := 0
const P_ARM_R := 1
const P_ARM_L := 2
const P_BOOT_R := 3
const P_BOOT_L := 4

const ARM_HANG := 1.35   # radians the T-pose arms rotate down at rest

var height := 1.3
var model_id := ""

var _wrap: Node3D = null
var _arm_r: Node3D = null
var _arm_l: Node3D = null
var _boot_r: Node3D = null
var _boot_l: Node3D = null
var _t := 0.0
var _phase := 0.0
var _walking := false
var _seated := false
var _holding := false
var _base_y := 0.0
var _y_smooth := 0.0
var _lean := 0.0
var _hop := 0.0
var _nod := 0.0
var _sip := 0.0
var _step_bob := 0.05
var _step_sway := 0.05
var _stride_hz := 1.6
var _lean_fwd := 0.09
var _breath_bob := 0.008


class _Group:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var minv := Vector3(INF, INF, INF)
	var maxv := Vector3(-INF, -INF, -INF)

	func is_empty() -> bool:
		return verts.is_empty()

	func push(p: Vector3, n: Vector3, uv: Vector2) -> void:
		verts.append(p)
		normals.append(n)
		uvs.append(uv)
		minv = minv.min(p)
		maxv = maxv.max(p)


## A valid model id for this guest: the client's own one, else a stable pick
## from the three guest skins (the same guest keeps the same face every visit).
static func pick_id(preferred: String, seed_key: int) -> String:
	if MODELS.has(preferred):
		return preferred
	return FALLBACK_IDS[absi(seed_key) % FALLBACK_IDS.size()]


func has_body() -> bool:
	return _wrap != null


func build(id: String, target_h := 1.3, tint := Color(0, 0, 0, 0)) -> bool:
	if not MODELS.has(id):
		id = FALLBACK_IDS[0]
	model_id = id
	height = maxf(0.2, target_h)
	_step_bob = GameData.tv("gnome_step_bob", 0.05)
	_step_sway = GameData.tv("gnome_step_sway", 0.05)
	_stride_hz = GameData.tv("gnome_stride_hz", 1.6)
	_lean_fwd = GameData.tv("gnome_lean_fwd", 0.09)
	_breath_bob = GameData.tv("gnome_breath_bob", 0.008)
	var ps: Variant = load(MODELS[id].scene)
	if not (ps is PackedScene):
		return false
	if MODELS[id].get("elf", false):
		return _build_elf(ps as PackedScene, height, tint)
	var tex: Variant = load(MODELS[id].tex)
	if not (tex is Texture2D):
		return false
	var inst: Node3D = (ps as PackedScene).instantiate()
	var box := _local_aabb(inst)
	if box.size.y <= 0.0001:
		inst.free()
		return false
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	mat.alpha_scissor_threshold = 0.5
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.roughness = 1.0
	var groups := _split(inst, box)
	inst.free()

	_wrap = Node3D.new()
	_wrap.name = "Model"
	add_child(_wrap)
	_add_static(groups[P_BODY], Vector3.ZERO, mat, "Torso")
	_arm_r = _add_limb(groups[P_ARM_R], Vector3(SHOULDER.x * height, SHOULDER.y * height, 0.0),
		mat, "ArmR")
	_arm_l = _add_limb(groups[P_ARM_L], Vector3(-SHOULDER.x * height, SHOULDER.y * height, 0.0),
		mat, "ArmL")
	_boot_r = _add_limb(groups[P_BOOT_R], Vector3(HIP.x * height, HIP.y * height, 0.0),
		mat, "BootR")
	_boot_l = _add_limb(groups[P_BOOT_L], Vector3(-HIP.x * height, HIP.y * height, 0.0),
		mat, "BootL")
	if _arm_r != null:
		_arm_r.rotation.z = -ARM_HANG
	if _arm_l != null:
		_arm_l.rotation.z = ARM_HANG
	_y_smooth = 0.0
	return true


## The elf has no limbs to cut: the sleeves are welded into the robe, so the
## whole figure rides the body moves (bob, sway, lean, hop, seat, sip nod).
## Surfaces are baked into the actor's space with the client's cloak colour.
func _build_elf(ps: PackedScene, target_h: float, tint: Color) -> bool:
	var inst: Node3D = ps.instantiate()
	var lo := Vector3(INF, INF, INF)
	var hi := Vector3(-INF, -INF, -INF)
	var meshes: Array = []
	for n in inst.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var xf := _rel_xform(mi, inst)
		meshes.append([mi, xf])
		for surf in mi.mesh.get_surface_count():
			var arrays := mi.mesh.surface_get_arrays(surf)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			for v in verts:
				var p: Vector3 = xf * v
				lo = lo.min(p)
				hi = hi.max(p)
	if hi.y - lo.y <= 0.0001:
		inst.free()
		return false
	# exact vertex bounds: an AABB-of-AABB inflates under the export rotation
	var s := target_h / (hi.y - lo.y)
	var c := (lo + hi) * 0.5
	var cloak := ELF_CLOAK if tint.a <= 0.0 else tint
	# pale client colours blew out under the torchlight and read as a blank
	# white model; deepening the robe keeps its hue in the warm hall
	cloak = cloak.darkened(0.45)
	var mat_cloak := _flat(cloak)
	var mat_skin := _flat(ELF_SKIN)
	_wrap = Node3D.new()
	_wrap.name = "Model"
	add_child(_wrap)
	for entry in meshes:
		var mi: MeshInstance3D = entry[0]
		var xf: Transform3D = entry[1]
		var nrm_xf := xf.basis.inverse().transposed()
		for surf in mi.mesh.get_surface_count():
			var arrays := mi.mesh.surface_get_arrays(surf)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			var baked := PackedVector3Array()
			baked.resize(verts.size())
			for i in verts.size():
				var p: Vector3 = xf * verts[i]
				baked[i] = Vector3((p.x - c.x) * s, (p.y - lo.y) * s, (p.z - c.z) * s)
			var baked_n := PackedVector3Array()
			baked_n.resize(normals.size())
			for i in normals.size():
				baked_n[i] = (nrm_xf * normals[i]).normalized()
			var out := []
			out.resize(Mesh.ARRAY_MAX)
			out[Mesh.ARRAY_VERTEX] = baked
			out[Mesh.ARRAY_NORMAL] = baked_n
			if not idx.is_empty():
				out[Mesh.ARRAY_INDEX] = idx
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out)
			var node := MeshInstance3D.new()
			node.name = "%s_%d" % [mi.name, surf]
			node.mesh = mesh
			var src: Material = mi.mesh.surface_get_material(surf)
			var is_skin := src != null and String(src.resource_name).contains(".0")
			node.material_override = mat_skin if is_skin else mat_cloak
			_wrap.add_child(node)
	inst.free()
	_y_smooth = 0.0
	return true


func _flat(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 1.0
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func set_walking(on: bool) -> void:
	_walking = on


## The guest carries a tankard: the right arm stays parked in a front-hold
## pose (the rigid arm cannot bend) so the mug has a hand to sit in.
func hold_mug(on: bool) -> void:
	_holding = on


func is_seated() -> bool:
	return _seated


## Sink onto a chair: hips land at seat height with a slight backwards lean.
func seat(seat_top: float) -> void:
	_seated = true
	_walking = false
	_base_y = seat_top - height * 0.45
	_lean = -0.16
	_y_smooth = _base_y
	if _wrap != null:
		_wrap.position.y = _base_y
		_wrap.rotation.x = _lean


func stand() -> void:
	_seated = false
	_base_y = 0.0
	_lean = 0.0


## A happy little hop when the order finally arrives.
func hop(strength := 0.12) -> void:
	var tw := create_tween()
	tw.tween_property(self, "_hop", strength, 0.12).set_trans(Tween.TRANS_SINE)
	tw.tween_property(self, "_hop", 0.0, 0.2).set_trans(Tween.TRANS_SINE)


## One sip: the right hand comes up toward the tankard while the head dips.
func sip_nod() -> void:
	var tw := create_tween()
	tw.tween_property(self, "_sip", 1.0, 0.18)
	tw.tween_property(self, "_sip", 0.0, 0.32)
	tw.parallel().tween_property(self, "_nod", 0.09, 0.18)
	tw.tween_property(self, "_nod", 0.0, 0.3)


func animate(delta: float) -> void:
	if _wrap == null:
		return
	_t += delta
	var target_y := _base_y
	var sway_z := 0.0
	var lean_x := _lean
	var arm_fwd := 0.0
	var arm_swing := 0.0
	var boot_swing := 0.0
	var arm_down := ARM_HANG
	if _walking and not _seated:
		_phase += delta * TAU * _stride_hz
		var s := sin(_phase)
		target_y += absf(s) * _step_bob
		sway_z = s * _step_sway
		lean_x = _lean_fwd + sin(_phase * 2.0) * 0.02
		arm_swing = s * 0.55
		boot_swing = -s * 0.35
		arm_down = ARM_HANG - 0.1
	elif _seated:
		target_y += sin(_t * TAU * 0.35) * _breath_bob
		arm_down = 1.15
		arm_fwd = -0.35
		boot_swing = -0.45
	else:
		target_y += sin(_t * TAU * 0.35) * _breath_bob
		sway_z = sin(_t * TAU * 0.2) * 0.01
		arm_swing = sin(_t * TAU * 0.2) * 0.04
	var k := minf(1.0, delta * 12.0)
	_y_smooth = lerpf(_y_smooth, target_y, minf(1.0, delta * 10.0))
	_wrap.position.y = _y_smooth + _hop
	_wrap.rotation.z = lerpf(_wrap.rotation.z, sway_z, minf(1.0, delta * 10.0))
	_wrap.rotation.x = lerpf(_wrap.rotation.x, lean_x + _nod, minf(1.0, delta * 8.0))
	if _arm_r != null:
		var ax := arm_swing + arm_fwd
		var az := -arm_down
		if _holding:
			ax = -0.5
			az = -1.2
		# Drinking: the shoulder lifts and swings the hand up in front of the
		# face (a straight arm cannot bend to the mouth otherwise); the tankard
		# itself is tweened by the guest to follow the hand.
		ax = lerpf(ax, 1.2, _sip)
		az = lerpf(az, 0.9, _sip)
		_arm_r.rotation.y = lerpf(_arm_r.rotation.y, -0.9 * _sip, k)
		_arm_r.rotation.x = lerpf(_arm_r.rotation.x, ax, k)
		_arm_r.rotation.z = lerpf(_arm_r.rotation.z, az, k)
	if _arm_l != null:
		_arm_l.rotation.x = lerpf(_arm_l.rotation.x, -arm_swing + arm_fwd, k)
		_arm_l.rotation.z = lerpf(_arm_l.rotation.z, arm_down, k)
	if _boot_r != null:
		_boot_r.rotation.x = lerpf(_boot_r.rotation.x, boot_swing, k)
	if _boot_l != null:
		_boot_l.rotation.x = lerpf(_boot_l.rotation.x, -boot_swing, k)


## Bake every surface of the imported mesh into the actor's own space (feet at
## y=0, height == target) and file each triangle into torso/arm/boot groups.
func _split(inst: Node3D, box: AABB) -> Dictionary:
	var s := height / box.size.y
	var c := box.get_center()
	var groups := {}
	for i in 5:
		groups[i] = _Group.new()
	for n in inst.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var xf := _rel_xform(mi, inst)
		var nrm_xf := xf.basis.inverse().transposed()
		for surf in mi.mesh.get_surface_count():
			var arr := mi.mesh.surface_get_arrays(surf)
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var normals: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
			var uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
			var baked := PackedVector3Array()
			baked.resize(verts.size())
			for i in verts.size():
				var p: Vector3 = xf * verts[i]
				baked[i] = Vector3((p.x - c.x) * s, (p.y - box.position.y) * s, (p.z - c.z) * s)
			var tri := (idx.size() if not idx.is_empty() else verts.size()) / 3
			for t in tri:
				var i0: int = idx[t * 3] if not idx.is_empty() else t * 3
				var i1: int = idx[t * 3 + 1] if not idx.is_empty() else t * 3 + 1
				var i2: int = idx[t * 3 + 2] if not idx.is_empty() else t * 3 + 2
				var centroid := (baked[i0] + baked[i1] + baked[i2]) / 3.0
				var g: _Group = groups[_classify(centroid)]
				for i in [i0, i1, i2]:
					var nv := Vector3.UP
					if i < normals.size():
						nv = (nrm_xf * normals[i]).normalized()
					var uv := Vector2.ZERO
					if i < uvs.size():
						uv = uvs[i]
					g.push(baked[i], nv, uv)
	return groups


func _classify(p: Vector3) -> int:
	var u := p.y / height
	if absf(p.x) > ARM_X * height and u > ARM_Y0 and u < ARM_Y1:
		return P_ARM_R if p.x > 0.0 else P_ARM_L
	if u < BOOT_Y:
		return P_BOOT_R if p.x >= 0.0 else P_BOOT_L
	return P_BODY


func _add_static(g: _Group, offset: Vector3, mat: Material, part_name: String) -> void:
	var mi := _mesh_node(g, offset, mat, part_name)
	if mi != null:
		_wrap.add_child(mi)


## A pivot Node3D at the joint with the part's vertices moved into pivot space:
## rotating the pivot swings the limb around the joint.
func _add_limb(g: _Group, pivot: Vector3, mat: Material, part_name: String) -> Node3D:
	if g.is_empty():
		return null
	var pivot_node := Node3D.new()
	pivot_node.name = part_name
	pivot_node.position = pivot
	_wrap.add_child(pivot_node)
	var mi := _mesh_node(g, pivot, mat, part_name + "Mesh")
	if mi != null:
		pivot_node.add_child(mi)
	return pivot_node


func _mesh_node(g: _Group, offset: Vector3, mat: Material, node_name: String) -> MeshInstance3D:
	if g.is_empty():
		return null
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	var v := PackedVector3Array()
	v.resize(g.verts.size())
	for i in g.verts.size():
		v[i] = g.verts[i] - offset
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_NORMAL] = g.normals
	if g.uvs.size() == g.verts.size():
		arrays[Mesh.ARRAY_TEX_UV] = g.uvs
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = mat
	return mi


func _local_aabb(root: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		var ab: AABB = _rel_xform(mi, root) * mi.get_aabb()
		if first:
			box = ab
			first = false
		else:
			box = box.merge(ab)
	return box


func _rel_xform(n: Node, root: Node) -> Transform3D:
	var t := Transform3D()
	var cur := n
	while cur != null and cur != root:
		if cur is Node3D:
			t = (cur as Node3D).transform * t
		cur = cur.get_parent()
	return t
