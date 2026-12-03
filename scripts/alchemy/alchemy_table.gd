extends Interactable
## KCD-style alchemy station: the kotel cauldron sits on a wooden table with a
## shelf of ingredient bottles. Interacting opens the alchemy modal. Unmodelled
## props are plain rectangles (GDD art placeholder rule).

const TOP_H := 0.92      # table surface height
const CAUL_H := 0.5      # cauldron target height
const WOOD := Color(0.32, 0.2, 0.11)
const WOOD_DARK := Color(0.22, 0.14, 0.08)

var _pot: Node3D


func _init() -> void:
	prompt_text = "Варить зелье (E)"


func _ready() -> void:
	add_to_group("alchemy_table")
	_build_table()
	_fit_cauldron()
	_build_bottles()


func interact(_player: Node) -> void:
	if get_tree().paused:
		return
	var ui: CanvasLayer = preload("res://scripts/ui/alchemy_ui.gd").new()
	get_tree().root.add_child(ui)


# ---------- visuals ----------

func _build_table() -> void:
	_box(Vector3(2.0, 0.1, 1.1), WOOD, Vector3(0, TOP_H - 0.05, 0))
	for sx in [-0.9, 0.9]:
		for sz in [-0.5, 0.5]:
			_box(Vector3(0.12, TOP_H - 0.1, 0.12), WOOD_DARK, Vector3(sx, (TOP_H - 0.1) * 0.5, sz))
	# back shelf
	for sx in [-0.9, 0.9]:
		_box(Vector3(0.1, 1.6, 0.1), WOOD_DARK, Vector3(sx, 0.8, -0.5))
	_box(Vector3(2.0, 0.08, 0.4), WOOD, Vector3(0, 1.55, -0.45))
	# open recipe book on the table
	_box(Vector3(0.5, 0.05, 0.35), Color(0.85, 0.8, 0.65), Vector3(0.65, TOP_H + 0.02, 0.2))


func _build_bottles() -> void:
	var cols := [
		Color(0.55, 0.15, 0.25), Color(0.62, 0.32, 0.12), Color(0.86, 0.86, 0.82),
		Color(0.35, 0.7, 0.9), Color(0.6, 0.75, 0.35), Color(0.45, 0.3, 0.7),
	]
	for i in cols.size():
		var h := 0.2 + float(i % 3) * 0.06
		_box(Vector3(0.12, h, 0.12), cols[i], Vector3(-0.75 + i * 0.3, 1.59 + h * 0.5, -0.45))
	_box(Vector3(0.1, 0.22, 0.1), Color(0.85, 0.8, 0.65), Vector3(-0.7, TOP_H + 0.11, 0.15))


func _box(s: Vector3, col: Color, pos: Vector3) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = s
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = 0.9
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	add_child(mi)
	return mi


func _fit_cauldron() -> void:
	_pot = $Kotel
	if _pot == null:
		return
	var cyl: MeshInstance3D = _pot.get_node_or_null("Cylinder")
	if cyl == null:
		return
	var wa := _world_aabb(cyl)
	if wa.size.y <= 0.001:
		return
	_pot.scale *= CAUL_H / wa.size.y
	wa = _world_aabb(cyl)
	var kp := global_position
	_pot.global_position += Vector3(
		kp.x - wa.get_center().x,
		(kp.y + TOP_H + 0.02) - wa.position.y,
		kp.z - wa.get_center().z)


func _world_aabb(mi: MeshInstance3D) -> AABB:
	var a := mi.get_aabb()
	var gt := mi.global_transform
	var out := AABB(gt * a.position, Vector3.ZERO)
	for i in 8:
		out = out.expand(gt * a.get_endpoint(i))
	return out
