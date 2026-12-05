extends Node3D
## The bench hourglass, KCD-style: chesi.glb is the empty frame, pesok.glb is a
## separate sand body. H at the bench FLIPS it, the sand runs for `run_seconds`,
## and only when the last grain falls does the turn count.
## Only part of the sand model is visible: a shader keeps the upper bulb below a
## sinking surface and the lower bulb below a rising pile, mirrored by flip
## parity, so one mesh reads as draining and filling at the same time.

signal turn_finished

const CHASI := "res://assets/models/chesi.glb"
const PESOK := "res://assets/models/pesok.glb"
const GLASS_H := 0.34
const TextBackdrop := preload("res://scripts/ui/text_backdrop.gd")

const SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform sampler2D sand_tex : source_color, filter_nearest;
uniform bool has_tex = false;
uniform float u_center = 0.0;
uniform float u_half = 1.0;
uniform float u_progress = 0.0;
uniform float u_dir = 1.0;
uniform vec3 sand_color = vec3(0.95, 0.76, 0.32);
varying float v_y;
varying vec2 v_uv;

void vertex() {
	v_y = (VERTEX.y - u_center) / max(u_half, 0.0001) * u_dir;
	v_uv = UV;
}

void fragment() {
	// bulb space: +1 is the bulb that is currently up
	float y = v_y;
	if (y > 0.0) {
		if (y > 1.0 - u_progress) {
			discard;
		}
	} else if (y > u_progress - 1.0) {
		discard;
	}
	if (has_tex) {
		// the authored texture only modulates grain: its own hue made the sand
		// read as a teal sliver inside dark glass
		float g = dot(texture(sand_tex, v_uv).rgb, vec3(0.3333));
		ALBEDO = sand_color * (0.75 + 0.5 * g);
	} else {
		ALBEDO = sand_color;
	}
}
"""

## Point these at the nodes in scenes/alchemy/hourglass.tscn. Leave them empty
## and the script builds the same tree from the two GLBs at runtime, so nothing
## breaks if the scene is ever reverted to a bare root.
@export var glass: Node3D         # what actually rotates on a flip
@export var sand: MeshInstance3D  # the pesok mesh the shader clips

var run_seconds := 5.0
var running := false
var flips := 0

var _glass: Node3D
var _sand_mat: ShaderMaterial
var _label: Label3D
var _shader: Shader
var _done := 0
var _need := 0
var _left := 0.0
var _dir := -1.0
var _p := 0.0
## The glass turns around the middle of its own meshes, not around the empty
## node origin the model happens to hang off: the pivot is measured once and the
## origin is compensated while the node spins.
var _pivot := Vector3.ZERO       # visual centre in the glass's local space
var _pivot_home := Vector3.ZERO  # where that point sits in the parent's space
var _base_basis := Basis.IDENTITY
var _spin_deg := 0.0
var _pivot_ready := false


func _ready() -> void:
	_glass = glass if glass != null else Node3D.new()
	if glass == null:
		add_child(_glass)
		_build()
	else:
		_link()
	_capture_pivot()
	TextBackdrop.attach(self, _label)
	# the countdown readout is a debug aid: it appears with the F1 cheat panel
	_label.visible = GameState.ui_open
	# at rest the sand all lies in the lower bulb, like a real glass left standing
	_set_progress(1.0)


## Scene-authored variant: no scaling, no moving, only the material is ours.
func _link() -> void:
	if sand == null or not is_instance_valid(sand):
		var s := _sand_host(_glass)
		if s != null:
			for c in s.find_children("*", "MeshInstance3D", true, false):
				sand = c as MeshInstance3D
				break
	if sand != null:
		_sand_mat = _sand_material(sand)
		# every mesh of the sand body takes the same clip: the scene can hold a
		# saved copy with an older material, and two clips disagree on what shows
		var host: Node = sand.get_parent()
		if host == null:
			host = sand
		for c in host.find_children("*", "MeshInstance3D", true, false):
			c.material_override = _sand_mat
		sand.material_override = _sand_mat
	for c in find_children("*", "Label3D", true, false):
		_label = c as Label3D
		break
	if _label == null:
		_label = _make_label()
		add_child(_label)


func _sand_host(g: Node) -> Node:
	if g == null:
		return null
	if str(g.name) == "Sand":
		return g
	for c in g.find_children("*", "", true, false):
		if str(c.name) == "Sand":
			return c
	return null


func _make_label() -> Label3D:
	var l := Label3D.new()
	l.name = "Label"
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.font_size = 84
	l.outline_size = 14
	l.position = Vector3(0, GLASS_H + 0.18, 0)
	l.text = "0/0"
	return l


func _build() -> void:
	_glass.name = "Glass"
	var frame_scale := 1.0
	if ResourceLoader.exists(CHASI):
		var scene: PackedScene = load(CHASI)
		if scene != null:
			var frame := scene.instantiate() as Node3D
			if frame != null:
				frame.name = "Frame"
				_glass.add_child(frame)
				var bb := PropFit.aabb_of(frame)
				frame_scale = GLASS_H / maxf(bb.size.y, 0.001)
				PropFit.fit(frame, _glass, GLASS_H, true)
				# both halves must share one factor, so undo the auto-fit scale
				frame.scale = Vector3.ONE * frame_scale
				_center_under(frame, _glass)
	else:
		var stub := _box(0.2, GLASS_H, 0.2, Color(0.42, 0.29, 0.16))
		stub.position = Vector3(0, GLASS_H * 0.5, 0)
		_glass.add_child(stub)
	if ResourceLoader.exists(PESOK):
		var scene2: PackedScene = load(PESOK)
		if scene2 != null:
			var body := scene2.instantiate() as Node3D
			if body != null:
				body.name = "Sand"
				_glass.add_child(body)
				body.scale = Vector3.ONE * frame_scale
				_center_under(body, _glass)
				for c in body.find_children("*", "MeshInstance3D", true, false):
					if sand == null:
						sand = c as MeshInstance3D
				if sand != null:
					_sand_mat = _sand_material(sand)
					for c in body.find_children("*", "MeshInstance3D", true, false):
						c.material_override = _sand_mat
					sand.material_override = _sand_mat
	_label = _make_label()
	add_child(_label)
	glass = _glass


func _box(w: float, h: float, d: float, c: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(w, h, d)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = c
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	return mi


## Centred on the frame it belongs to, but resting on this node's floor: never
## bare -center, which would collapse the copy to the world origin.
func _center_under(model: Node3D, root: Node3D) -> void:
	var bb := PropFit.aabb_of(model)
	var rb := PropFit.aabb_of(root)
	var c := bb.get_center()
	model.global_position += Vector3(rb.get_center().x - c.x, rb.position.y - bb.position.y,
		rb.get_center().z - c.z)


## The clip is written in the mesh's LOCAL Y, so rotating the hourglass cannot
## confuse which bulb is up: flip parity is folded into the shader instead.
func _sand_material(mi: MeshInstance3D) -> ShaderMaterial:
	var la := mi.get_aabb()
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SHADER
	var m := ShaderMaterial.new()
	m.shader = _shader
	m.set_shader_parameter("u_center", (la.position.y + la.end.y) * 0.5)
	m.set_shader_parameter("u_half", maxf((la.end.y - la.position.y) * 0.5, 0.001))
	m.set_shader_parameter("u_dir", _dir)
	var am = mi.get_active_material(0)
	if am is StandardMaterial3D:
		var tex: Texture2D = am.albedo_texture
		if tex != null:
			m.set_shader_parameter("sand_tex", tex)
			m.set_shader_parameter("has_tex", true)
	return m


func set_counts(done: int, need: int) -> void:
	_done = done
	_need = need
	if _label != null and not running:
		_label.text = "%d/%d" % [done, need]


func _process(delta: float) -> void:
	if _label != null and _label.visible != GameState.ui_open:
		_label.visible = GameState.ui_open
	if not running:
		return
	_left = maxf(0.0, _left - delta)
	var f := 1.0 - _left / maxf(run_seconds, 0.001)
	_set_progress(f)
	# the label counts down as well, so a run reads as time, not as a tick
	if _label != null:
		_label.text = "%d/%d · %d" % [_done, _need, int(ceilf(_left))]
	if _left <= 0.0:
		_finish()


## H at the bench. False while the sand is still falling — one run at a time.
## Every flip is one full pour, brewing or not: the sand starts up top (the clip
## half that the turn is about to lift there) and runs down over run_seconds.
func flip() -> bool:
	if running:
		return false
	running = true
	_left = run_seconds
	flips += 1
	_dir = -_dir
	_set_progress(0.0)
	if _sand_mat != null:
		_sand_mat.set_shader_parameter("u_dir", _dir)
	_twist()
	return true


## Just the turning motion, no timer (a step that is already brewed).
func spin() -> void:
	if running:
		return
	_dir = -_dir
	if _sand_mat != null:
		_sand_mat.set_shader_parameter("u_dir", _dir)
	_twist()


func _capture_pivot() -> void:
	if _glass == null:
		return
	var bb := PropFit.aabb_of(_glass)
	_base_basis = Basis.from_euler(_glass.rotation)
	_pivot = _glass.global_transform.affine_inverse() * bb.get_center()
	_pivot_home = _base_basis * _pivot + _glass.position
	_pivot_ready = true


func _twist() -> void:
	_spin_deg += 180.0
	var tw := create_tween()
	tw.tween_method(_set_spin, _spin_deg - 180.0, _spin_deg, 0.45)


## Rotates the glass about its visual centre: the node origin is pushed back so
## the measured middle of the model never travels.
func _set_spin(deg: float) -> void:
	if not _pivot_ready:
		_glass.rotation_degrees.z = deg
		return
	var b := _base_basis * Basis(Vector3.BACK, deg_to_rad(deg))
	_glass.basis = b
	_glass.position = _pivot_home - b * _pivot


func _finish() -> void:
	running = false
	_done += 1
	_set_progress(1.0)
	if _label != null:
		_label.text = "%d/%d" % [_done, _need]
	turn_finished.emit()


func _set_progress(p: float) -> void:
	_p = clampf(p, 0.0, 1.0)
	if _sand_mat != null:
		_sand_mat.set_shader_parameter("u_progress", _p)


## Cheat / headless test: end the current run at once, or grant a turn.
func complete_now() -> void:
	if running:
		_finish()
	elif _need > _done:
		_finish()


func stop() -> void:
	running = false
