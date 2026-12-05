extends Interactable
## Стойка с инструментом: бортик с полками, на которых лежит черпак (и что угодно
## из TOOL_MODELS). E берёт инструмент в руки, E у стойки ставит его обратно на его
## полку. Стойка — единственный дом для инструмента: котёл требует черпак только
## когда такая стойка стоит в уровне (beer_kettle._wants_ladle).

const TOOL_MODELS := {
	"ladle": "res://assets/models/mernaia_loshka.glb",
	"wood": "res://assets/models/drova.glb",
	"rod": "res://assets/models/UDOSHKA.glb",
}
const TOOL_NAMES := {"ladle": "черпак", "wood": "охапка дров", "rod": "удочка"}
const TOOL_SIZES := {"ladle": 0.44, "wood": 0.6, "rod": 1.05}
## Rest pose per stand. On the code-built shelf the tools lie flat on the top
## board; against an authored rack board they stand on the floor and lean on it —
## the ladle bowl-down with its scoop turned to the player.
const TOOL_POSE_LIE := {"ladle": Vector3(78, 0, 0), "rod": Vector3(78, 0, 0)}
const TOOL_POSE_LEAN := {"ladle": Vector3(-115, 0, 180), "rod": Vector3(-8, 0, 0)}
## A line under "Взял: …" saying where the tool is used. No line = none.
const TOOL_HINTS := {
	"ladle": "Пену снимают им — держи в руках у котла.",
	"rod": "Иди к колодцу и забрось её в шахту.",
}

@export var tool_kinds: Array[String] = ["ladle"]
@export var slot_gap := 0.5    # metres between tools on the shelf
@export var shelf_h := 0.9     # top shelf height, metres
## Authoring hooks: a child named "Rack" (any furniture model) replaces the
## code-built boards, and a child named "Model_ladle" / "Model_wood" (or plain
## "Model" for a one-tool shelf) is the tool that lies on the shelf. Positions,
## turns and scales set in the editor are kept.
@export var rack_path: NodePath = ^"Rack"


func _init() -> void:
	add_to_group("tool_shelf")
	prompt_text = "Стойка с инструментом"
	highlight_enabled = false  # furniture: only small props flash


var _slots: Array[Dictionary] = []   # {kind, holder, taken}
var _rack_authored := false


func _ready() -> void:
	super._ready()
	_build_rack()
	for i in tool_kinds.size():
		_add_slot(tool_kinds[i], i)


func _build_rack() -> void:
	var authored := get_node_or_null(rack_path) as Node3D
	if authored != null:
		# he placed the furniture himself: no code boards, just a body around it
		_rack_authored = true
		PropFit.wrap(self, authored, PropFit.collider_under(self))
		return
	var wood := StandardMaterial3D.new()
	wood.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	wood.albedo_color = Color(0.38, 0.26, 0.15)
	var w := maxf(0.8, float(tool_kinds.size()) * slot_gap + 0.2)
	for i in 2:   # two boards: the tools lie on the upper one
		var mesh := BoxMesh.new()
		mesh.size = Vector3(w, 0.05, 0.34)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = wood
		mi.position = Vector3(0, shelf_h - i * 0.34, 0)
		add_child(mi)
	for side in [-1, 1]:
		var leg := BoxMesh.new()
		leg.size = Vector3(0.07, shelf_h, 0.07)
		var mi := MeshInstance3D.new()
		mi.mesh = leg
		mi.material_override = wood
		mi.position = Vector3(side * (w * 0.5 - 0.05), shelf_h * 0.5, 0)
		add_child(mi)
	_add_body(Vector3(w, shelf_h, 0.4), Vector3(0, shelf_h * 0.5, 0))


func _add_body(size: Vector3, center_local: Vector3) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position = center_local
	add_child(col)


## A tool he put in the scene (Model_ladle, …) wins over the raw glb, so the shelf
## shows exactly the asset he chose, where he put it.
func _authored_tool(kind: String) -> Node3D:
	var m := get_node_or_null("Model_" + kind) as Node3D
	if m == null and tool_kinds.size() == 1:
		m = get_node_or_null("Model") as Node3D
	return m


func _add_slot(kind: String, index: int) -> void:
	var holder := Node3D.new()
	var m := _authored_tool(kind)
	if m == null:
		# against a rack board the tools stand on the floor in front of it
		holder.position = Vector3((float(index) - float(tool_kinds.size() - 1) * 0.5) * slot_gap,
			0.0 if _rack_authored else shelf_h + 0.03, -0.06 if _rack_authored else 0.0)
	add_child(holder)
	if m != null:
		# he placed the tool himself: it hangs exactly where the editor shows it —
		# no sizing, no re-seat, no stored pose
		var copy := m.duplicate() as Node3D
		if copy != null:
			copy.visible = true
			m.visible = false
			holder.add_child(copy)
			_slots.append({"kind": kind, "holder": holder, "taken": false})
			return
	var size: float = TOOL_SIZES.get(kind, 0.4)
	var path := str(TOOL_MODELS.get(kind, ""))
	var pose: Vector3 = (TOOL_POSE_LEAN if _rack_authored else TOOL_POSE_LIE).get(kind, Vector3.ZERO)
	var built := false
	if path != "" and ResourceLoader.exists(path):
		var scene: PackedScene = load(path)
		if scene != null:
			var mod := scene.instantiate() as Node3D
			if mod != null:
				holder.add_child(mod)
				PropFit.fit(mod, holder, size)
				mod.rotation_degrees = pose
				PropFit.anchor(mod, holder)
				built = true
	if not built:
		var mesh := BoxMesh.new()
		mesh.size = Vector3(size * 0.7, 0.05, size * 0.28)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(0.6, 0.62, 0.66)
		mi.material_override = mat
		holder.add_child(mi)
	_slots.append({"kind": kind, "holder": holder, "taken": false})


func _name(kind: String) -> String:
	return str(TOOL_NAMES.get(kind, kind))


func _slot(kind: String) -> Dictionary:
	for s in _slots:
		if s["kind"] == kind:
			return s
	return {}


func _free_slot() -> Dictionary:
	for s in _slots:
		if not s["taken"]:
			return s
	return {}


func get_prompt() -> String:
	var held := GameState.carry
	if held != "" and _slot(held) != {}:
		return "Поставить %s на стойку (E)" % _name(held)
	var free := _free_slot()
	if free != {}:
		if held != "":
			return "Руки заняты (G — положить)"
		return "Взять %s (E)" % _name(str(free["kind"]))
	return "Стойка пуста — всё в руках"


func interact(_player: Node) -> void:
	if GameState.busy:
		return
	var held := GameState.carry
	if held != "" and _slot(held) != {}:
		var s := _slot(held)
		s["taken"] = false
		(s["holder"] as Node3D).visible = true
		GameState.clear_carry()
		GameState.say("%s на месте." % _name(held).capitalize())
		return
	var free := _free_slot()
	if free == {}:
		GameState.say("Со стойки всё взято.")
		return
	if held != "":
		GameState.say("Сначала освободи руки (G).")
		return
	free["taken"] = true
	(free["holder"] as Node3D).visible = false
	GameState.set_carry(str(free["kind"]))
	var hint := str(TOOL_HINTS.get(str(free["kind"]), ""))
	GameState.say("Взял: %s. %s" % [_name(str(free["kind"])), hint] if hint != "" \
		else "Взял: %s." % _name(str(free["kind"])))
