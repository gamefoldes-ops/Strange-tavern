extends Node3D
## Small dark window behind a floating Label3D (speech, timers). A billboarded
## Label3D only turns its glyphs to the camera, not its children, so the backer
## faces the camera itself and matches the text size every frame.

const DS := preload("res://scripts/ui/dialog_style.gd")

const BEHIND := 0.003   # metres toward the far side of the label plane
## Breathing room on top of the glyph outline (which is drawn outside the
## measured text box, so it must not be treated as margin).
const MARGIN := 0.012

var label: Label3D
var _mesh := QuadMesh.new()
var _mi: MeshInstance3D
var _mat: StandardMaterial3D
var _last_px := Vector2i.ZERO


## The backer has to be a sibling, not a child: the label keeps its static
## transform while the shader billboards the glyphs, so a child would stay
## edge-on whenever the camera circles the owner.
static func attach(host: Node, l: Label3D) -> void:
	var scr: Script = load("res://scripts/ui/text_backdrop.gd")
	var b = scr.new()
	b.name = "TextWindow"
	b.label = l
	host.add_child(b)


func _ready() -> void:
	_mi = MeshInstance3D.new()
	_mi.mesh = _mesh
	_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	_mi.material_override = _mat
	_mi.position.z = BEHIND
	add_child(_mi)
	visible = false


func _process(_delta: float) -> void:
	if label == null or not is_instance_valid(label):
		return
	var cam := get_viewport().get_camera_3d()
	var shown := label.is_visible_in_tree() and not label.text.is_empty() and _in_range(cam)
	if visible != shown:
		visible = shown
	if not shown:
		return
	global_position = label.global_position
	if cam != null:
		# parallel to the screen, the way the billboarded glyphs are drawn: a
		# plate turned toward the camera point skews when the text is off-centre.
		# Turned half round so -Z faces the viewer and BEHIND stays behind the text.
		var sc := global_transform.basis.get_scale()
		var b := cam.global_transform.basis.orthonormalized() * Basis(Vector3.UP, PI)
		global_transform.basis = b.scaled_local(sc)
	# the glyphs carry the label's own scale, the quad only the host's: without
	# this ratio a scaled-down label (hourglass) gets a plate several times its text
	var k := label.global_transform.basis.get_scale().x \
		/ maxf(global_transform.basis.get_scale().x, 0.0001)
	var pad: float = (float(label.outline_size) * label.pixel_size + MARGIN) * k
	var s := _text_px() * label.pixel_size * k
	var world := Vector2(s.x + pad * 2.0, s.y + pad * 2.0)
	_mesh.size = world * _screen_scale(cam)
	# redraw the window only when the text box actually changes size, at the
	# text's own pixel aspect so rim and corners never stretch
	var px := Vector2i(maxi(8, int(roundf(world.x / (label.pixel_size * k)))),
			maxi(8, int(roundf(world.y / (label.pixel_size * k)))))
	if px != _last_px:
		_last_px = px
		_mat.albedo_texture = DS.window_tex(px.x, px.y)


## A fixed_size label keeps one size on screen (speech, KCD-style): the engine
## scales it by its depth in front of the camera, so the window does the same.
func _screen_scale(cam: Camera3D) -> float:
	if not label.fixed_size or cam == null:
		return 1.0
	if cam.projection == Camera3D.PROJECTION_ORTHOGONAL:
		return cam.size * 0.5
	return maxf(0.0, -(cam.global_transform.affine_inverse() * global_position).z)


## The label's own visibility_range_end hides its glyphs far away; the window
## follows, or an empty plate would hang over a distant guest.
func _in_range(cam: Camera3D) -> bool:
	var end := label.visibility_range_end
	if end <= 0.0 or cam == null:
		return true
	return cam.global_position.distance_to(label.global_position) <= end


func _text_px() -> Vector2:
	var f: Font = label.font
	if f == null:
		f = ThemeDB.fallback_font
	var w := -1.0 if label.width <= 0.0 else label.width
	return f.get_multiline_string_size(label.text, label.horizontal_alignment, w,
			label.font_size)
