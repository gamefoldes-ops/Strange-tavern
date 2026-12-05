extends Interactable
## A hinged door leaf. E swings it around the vertical edge picked by hinge_side.
##
## The scene root sits ON the hinge: the measured leaf is shifted so its edge
## lands under the root, and the collider is a direct child of this body, so it
## swings together with the art. That means you drop the door with its origin at
## the jamb and the leaf grows to the chosen side. hinge_side flips the jamb,
## a signed open_angle_deg flips the swing (negative opens the other way).

@export_enum("Левая", "Правая") var hinge_side := 0
## Degrees of swing; negative opens the other way.
@export var open_angle_deg := 100.0
@export var open_time := 0.45
@export var closed_prompt := "Открыть (E)"
@export var open_prompt := "Закрыть (E)"
## Decoration: the player cannot touch it — no collider, no prompt, E does
## nothing. Only NPCs pass through.
@export var decorative := false
## A lock for the shut leaf: lock_key (F) turns it over, a locked leaf ignores E
## until the player unlocks it. The cellar door uses this so the lab below can
## be sealed before a check.
@export var lockable := false
@export var lock_key := KEY_F
## An entrance door hangs a bell: opening it rings "door_bell" on top of the
## creak. Normal interior doors leave this off.
@export var bell := false

var _open := false
var _locked := false
var _tween: Tween
var _yaw0 := 0.0
## Decorative entrance only: the dark "night" disc that shows while the leaf is
## swung away, turning the faked doorway into an opening.
var _hole: MeshInstance3D = null


func _ready() -> void:
	super._ready()
	if decorative:
		remove_from_group("interactable")
	highlight_enabled = false
	_yaw0 = rotation.y
	_build()


func get_prompt() -> String:
	if decorative:
		return ""
	if _locked:
		return "Заперто — отпереть (F)"
	if _open:
		return open_prompt
	return closed_prompt + (" · Запереть (F)" if lockable else "")


func interact(_player: Node) -> void:
	if decorative:
		return
	if _locked:
		GameState.say("Заперто — отопри (F).")
		return
	_open = not _open
	Sfx.play("door", global_position)
	if bell:
		Sfx.play("door_bell", global_position)
	_swing()


## NPC passage: swings the leaf with no prompt, no lock and no sound of its own
## (the caller voices the creak/bell). A decorative entrance uses this so guests
## are seen walking through an opening door instead of clipping through a shut one.
func set_open(open: bool) -> void:
	if _open == open:
		return
	_open = open
	_swing()


func _swing() -> void:
	if _hole != null:
		_hole.visible = _open
	var target := _yaw0
	if _open:
		target += deg_to_rad(open_angle_deg) * (1.0 if hinge_side == 0 else -1.0)
	if _tween != null:
		_tween.kill()
	_tween = create_tween()
	_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_tween.tween_property(self, "rotation:y", target, open_time)


func is_open() -> bool:
	return _open


func is_locked() -> bool:
	return _locked


## The player's F on an aimed door: the lock only turns over while the leaf is
## shut. Returns true when the key was ours, so the player stops dispatching.
func key_action(k: int) -> bool:
	if decorative or not lockable or k != lock_key:
		return false
	if _open:
		GameState.say("Сначала закрой дверь.")
		return true
	_locked = not _locked
	GameState.say("Заперто." if _locked else "Замок открыт.")
	return true


func _build() -> void:
	var model := get_node_or_null("Model") as Node3D
	if model == null:
		return
	var box := _model_aabb(model)
	if box.size.length() <= 0.001:
		return
	var hinge_x: float = box.position.x if hinge_side == 0 else box.end.x
	model.position -= Vector3(hinge_x, 0, 0)
	if decorative:
		# the imported map is a closed shell — the entrance leaf is flush with a
		# solid wall. A dark disc at the leaf's spot, shown only while the leaf is
		# swung away, turns the open doorway into a night-time opening instead of
		# a bare wall (guests walk out of that darkness).
		var disc := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = maxf(box.size.x, box.size.y) * 0.46
		cm.bottom_radius = cm.top_radius
		cm.height = 0.02
		disc.mesh = cm
		var dmat := StandardMaterial3D.new()
		dmat.albedo_color = Color(0.015, 0.012, 0.01)
		dmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		dmat.cull_mode = BaseMaterial3D.CULL_DISABLED
		disc.material_override = dmat
		disc.rotation.x = PI / 2.0
		var gp := global_transform * (box.get_center() - Vector3(hinge_x, 0, 0))
		var inward := -gp
		inward.y = 0.0
		if inward.length() > 0.01:
			inward = inward.normalized()
		else:
			inward = Vector3.FORWARD
		gp += inward * 0.05
		disc.visible = false
		# the swing turns this very node, so the "night" disc hangs in world
		# space on the wall instead of riding the leaf.
		disc.top_level = true
		add_child(disc)
		disc.global_position = gp
		disc.global_rotation = Vector3(PI / 2.0, atan2(inward.x, inward.z), 0.0)
		_hole = disc
		return

	var shape := BoxShape3D.new()
	shape.size = Vector3(maxf(0.04, box.size.x), box.size.y, maxf(0.04, box.size.z))
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position = box.get_center() - Vector3(hinge_x, 0, 0)
	add_child(cs)


## Envelope of the leaf in this body's own space, so the hinge maths survive a
## scaled or turned root.
func _model_aabb(model: Node3D) -> AABB:
	var inv := global_transform.affine_inverse()
	var out := AABB()
	var first := true
	for n in model.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		var rel: Transform3D = inv * mi.global_transform
		var b: AABB = rel * mi.get_aabb()
		out = b if first else out.merge(b)
		first = false
	return out
