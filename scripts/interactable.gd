extends StaticBody3D
class_name Interactable
## Base for anything the player can activate with E (cauldron, register, barrel).
## Player raycasts forward, finds a node in group "interactable", calls interact().

@export var prompt_text := "Взаимодействовать (E)"

## Small props flash white under the crosshair so you see what you can take.
## Big furniture (a cauldron, a cask) turns this off: the wash just fogged the
## whole thing, and the prompt already names what you are aiming at.
@export var highlight_enabled := true

## One shared overlay for every interactable: a faint white wash says "this is
## the thing the crosshair is on" without repainting any of the authored materials.
const HL_ALPHA := 0.04
## Glass and liquid swallow the faint wash, so see-through stuff gets a stronger
## one drawn after the glass itself.
const HL_GLASS_ALPHA := 0.1125
static var _hl_mat: StandardMaterial3D = null
static var _hl_glass: StandardMaterial3D = null


func _ready() -> void:
	add_to_group("interactable")


func get_prompt() -> String:
	return prompt_text


func interact(_player: Node) -> void:
	pass


## Slight glow on every mesh under this node while the player is aiming at it.
## Only the focused node gets it, so it never lights up a whole room.
func set_highlight(v: bool) -> void:
	if not highlight_enabled and v:
		return
	highlight(self, v)


## The overlay itself, split out so a bare collider can light the model it stands
## for: the pot and the bowl hang under other nodes, not under their own body.
## With a mask, only the meshes the hitbox covers glow — chains, spouts and other
## bits hanging off the model stay dark.
func highlight(n: Node, v: bool, mask := AABB()) -> void:
	_ensure_hl()
	var meshes := _meshes_under(n)
	var pick := {}
	if not v:
		for mi in meshes:
			mi.material_overlay = null
		return
	var masked := mask.size != Vector3.ZERO
	if masked:
		for mi in meshes:
			if _share_inside(mi, mask) >= 0.5:
				pick[mi] = true
		if pick.is_empty():
			# его коробку подвинули мимо модели — подсвечиваем хоть самую большую часть
			var big: MeshInstance3D = null
			var best := 0.0
			for mi in meshes:
				var vol := PropFit.world_aabb(mi).get_volume()
				if vol > best:
					best = vol
					big = mi
			if big != null:
				pick[big] = true
	for mi in meshes:
		if masked and not pick.has(mi):
			continue
		mi.material_overlay = _pick(mi)


func _ensure_hl() -> void:
	if _hl_mat == null:
		_hl_mat = _wash(HL_ALPHA)
	if _hl_glass == null:
		_hl_glass = _wash(HL_GLASS_ALPHA)


func _wash(alpha: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(1, 1, 1, alpha)
	mat.no_depth_test = true
	mat.render_priority = 1
	return mat


## a glass flask or a drop of venom takes the strong wash, drawn over the glass
func _pick(mi: MeshInstance3D) -> StandardMaterial3D:
	return _hl_glass if _is_transparent(mi) else _hl_mat


static func _is_transparent(mi: MeshInstance3D) -> bool:
	var mats: Array = []
	if mi.material_override != null:
		mats.append(mi.material_override)
	elif mi.mesh != null:
		for i in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(i)
			if m != null:
				mats.append(m)
	for m in mats:
		if m is BaseMaterial3D \
				and (m as BaseMaterial3D).transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
			return true
	return false


static func _share_inside(mi: MeshInstance3D, box: AABB) -> float:
	var a: AABB = PropFit.world_aabb(mi)
	if not box.intersects(a):
		return 0.0
	return box.intersection(a).get_volume() / maxf(1e-9, a.get_volume())


func _meshes_under(n: Node) -> Array:
	var out: Array = []
	for c in n.get_children():
		if c is MeshInstance3D:
			out.append(c)
		out.append_array(_meshes_under(c))
	return out
