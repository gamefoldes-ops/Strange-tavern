extends Node3D
## A guest's speech as a proper dialogue window: the name in gold on its own
## line, the spoken line under it, and one dark plate behind both. The gameplay
## Label3D stays the source of truth — customer.gd keeps writing text and
## visible into it — this node only mirrors what it holds, so the speech rules
## and their tests are untouched.

const DS := preload("res://scripts/ui/dialog_style.gd")

const NAME_COLOR := Color(1.0, 0.84, 0.36)
const GAP_PX := 8.0
## The source label sits 0.7 m above the placeholder guest's head; a taller
## window centred there would hang into the screen corners at counter range.
const DROP := Vector3(0.0, -0.45, 0.0)
## Breathing room on top of the glyph outline, which is drawn outside the
## measured text box and so must not be treated as margin.
const MARGIN := 0.012

var source: Label3D
var _name_lbl: Label3D
var _body_lbl: Label3D
var _mesh := QuadMesh.new()
var _mi: MeshInstance3D
var _mat: StandardMaterial3D
var _last_px := Vector2i.ZERO
var _shown_text := ""


static func attach(host: Node, l: Label3D) -> void:
	var scr: Script = load("res://scripts/ui/speech_window.gd")
	var w = scr.new()
	w.name = "SpeechWindow"
	w.source = l
	host.add_child(w)


func _ready() -> void:
	# the raw label's text stays the source of truth but must not draw under the
	# mirrors; gameplay still owns its visible flag, so it is only made clear
	source.modulate.a = 0.0
	source.outline_modulate.a = 0.0
	_name_lbl = _mirror()
	_name_lbl.modulate = NAME_COLOR
	_name_lbl.font_size = source.font_size + 2
	_body_lbl = _mirror()
	_mi = MeshInstance3D.new()
	_mi.mesh = _mesh
	_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	_mi.material_override = _mat
	_mi.position.z = 0.003
	add_child(_mi)
	visible = false


## Same geometry the source label has, so the copy wraps and scales alike.
func _mirror() -> Label3D:
	var l := Label3D.new()
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.fixed_size = source.fixed_size
	l.pixel_size = source.pixel_size
	l.font = source.font
	l.font_size = source.font_size
	l.outline_size = source.outline_size
	l.outline_modulate = source.outline_modulate
	l.line_spacing = source.line_spacing
	l.width = source.width
	l.autowrap_mode = source.autowrap_mode
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(l)
	return l


func _process(_delta: float) -> void:
	if source == null or not is_instance_valid(source):
		return
	var cam := get_viewport().get_camera_3d()
	var text := source.text
	var shown := source.visible and not text.is_empty() and _in_range(cam)
	if visible != shown:
		visible = shown
	if not shown:
		return
	if text != _shown_text:
		_shown_text = text
		var cut := text.find("\n")
		_name_lbl.text = text if cut < 0 else text.substr(0, cut)
		_body_lbl.text = "" if cut < 0 else text.substr(cut + 1)
	global_position = source.global_position + DROP
	# turn the plate parallel to the screen: the billboarded glyphs are, but the
	# quad is not, and a camera-facing point would skew it off-centre
	if cam != null:
		var sc := global_transform.basis.get_scale()
		var b := cam.global_transform.basis.orthonormalized() * Basis(Vector3.UP, PI)
		global_transform.basis = b.scaled_local(sc)
	var k := source.global_transform.basis.get_scale().x \
		/ maxf(global_transform.basis.get_scale().x, 0.0001)
	_layout(_screen_scale(cam), k)


func _layout(dist_scale: float, k: float) -> void:
	var f: Font = source.font
	if f == null:
		f = ThemeDB.fallback_font
	var w := -1.0 if source.width <= 0.0 else source.width
	var name_px: Vector2 = f.get_multiline_string_size(_name_lbl.text,
			HORIZONTAL_ALIGNMENT_LEFT, w, _name_lbl.font_size)
	var body_px: Vector2 = f.get_multiline_string_size(_body_lbl.text,
			HORIZONTAL_ALIGNMENT_LEFT, w, source.font_size)
	if _body_lbl.text.is_empty():
		body_px = Vector2.ZERO
	var gap := GAP_PX if not _name_lbl.text.is_empty() and body_px.y > 0.0 else 0.0
	# a fixed_size label keeps its size on screen by scaling with the depth in
	# front of the camera, so the distance between the two lines and the plate
	# behind them must scale the same way
	var u := source.pixel_size * k * dist_scale
	# a left-aligned Label3D draws from its origin, not from the centre of the
	# wrapped box, so the block itself has to step left to sit in the plate.
	# The plate is turned half round to face the camera, which mirrors local x.
	var x := maxf(name_px.x, body_px.x) * 0.5 * u
	_name_lbl.position = Vector3(x, (body_px.y + gap) * 0.5 * u, 0.0)
	_body_lbl.position = Vector3(x, -(name_px.y + gap) * 0.5 * u, 0.0)
	var pad_px := float(source.outline_size) + MARGIN / maxf(source.pixel_size * k, 0.000001)
	var union_w := maxf(name_px.x, body_px.x) + pad_px * 2.0
	var total_h := name_px.y + gap + body_px.y + pad_px * 2.0
	_mesh.size = Vector2(union_w * u, total_h * u)
	# draw the plate at the text's own pixel aspect so rim and corners stay even
	var px := Vector2i(maxi(8, int(roundf(union_w))), maxi(8, int(roundf(total_h))))
	if px != _last_px:
		_last_px = px
		_mat.albedo_texture = DS.window_tex(px.x, px.y)


## A fixed_size label keeps one size on screen (speech, KCD-style): the engine
## scales it by its depth in front of the camera, so the window does the same.
func _screen_scale(cam: Camera3D) -> float:
	if not source.fixed_size or cam == null:
		return 1.0
	if cam.projection == Camera3D.PROJECTION_ORTHOGONAL:
		return cam.size * 0.5
	return maxf(0.0, -(cam.global_transform.affine_inverse() * global_position).z)


func _in_range(cam: Camera3D) -> bool:
	var end := source.visibility_range_end
	if end <= 0.0 or cam == null:
		return true
	return cam.global_position.distance_to(source.global_position) <= end
