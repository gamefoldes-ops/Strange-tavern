extends Interactable
## Запасное ведро, которое стоит на полу у пивоварни. E пустыми руками — берёшь
## его, E с ведром в руках — ставишь обратно. Полное ведро (вода/сусло) можно
## положить в любом месте пола клавишей G: оно не теряет содержимое и рисует его
## внутри. Этот объект — просто ещё одно ведро, чтобы не бегать к колодцу за
## пустым, когда котёл уже просит сусло.

const BUCKET_MODEL := "res://assets/models/vedro.glb"
const BUCKET_H := 0.28
const DroppedPropScript := preload("res://scripts/dropped_prop.gd")

## Что стоит здесь изначально: "" = пустое, "water" = вода, "wort" = сусло.
@export var starts_with := ""
@export var wort_style := "lager"
@export var wort_quality := 0.9

var _model: Node3D
var _fill: MeshInstance3D
var _liquid := Vector3(0.34, 0.72, 0.012)
var _taken := false
var _kind := ""


func _init() -> void:
	add_to_group("spare_bucket")
	prompt_text = "Ведро"
	highlight_enabled = true   # a small prop: it flashes when aimed at


func _ready() -> void:
	super._ready()
	_kind = starts_with
	_build()
	_refresh()


func _build() -> void:
	_model = get_node_or_null("Model") as Node3D
	if _model == null:
		_model = Node3D.new()
		_model.name = "Model"
		add_child(_model)
		if ResourceLoader.exists(BUCKET_MODEL):
			var m := (load(BUCKET_MODEL) as PackedScene).instantiate() as Node3D
			if m != null:
				_model.add_child(m)
				PropFit.fit(m, _model, BUCKET_H)
		if _model.get_child_count() == 0:
			var box := BoxMesh.new()
			box.size = Vector3(0.24, BUCKET_H, 0.24)
			var mi := MeshInstance3D.new()
			mi.mesh = box
			var mat := StandardMaterial3D.new()
			mat.albedo_color = Color(0.5, 0.36, 0.2)
			mi.material_override = mat
			mi.position = Vector3(0, BUCKET_H * 0.5, 0)
			_model.add_child(mi)
	_fill = MeshInstance3D.new()
	_liquid = DroppedPropScript.floor_liquid()
	var disc := CylinderMesh.new()
	disc.top_radius = BUCKET_H * _liquid.x
	disc.bottom_radius = BUCKET_H * _liquid.x
	disc.height = _liquid.z
	disc.radial_segments = 16
	_fill.mesh = disc
	var fmat := StandardMaterial3D.new()
	fmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_fill.material_override = fmat
	_fill.position = Vector3(0, BUCKET_H * _liquid.y, 0)
	add_child(_fill)
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.3, BUCKET_H, 0.3)
	var col := PropFit.collider_under(self)
	col.shape = shape
	col.position = Vector3(0, BUCKET_H * 0.5, 0)
	# a Model he placed by hand wins: the collider wraps the visible bucket
	if PropFit.authored(_model):
		shape.size = Vector3(0.32, 0.34, 0.32)
		col.shape = shape
		PropFit.wrap(self, _model, col, 0.95)


func _refresh() -> void:
	_model.visible = not _taken
	_fill.visible = not _taken and _kind != ""
	if _fill.visible:
		(_fill.material_override as StandardMaterial3D).albedo_color = \
			Color(0.62, 0.47, 0.2) if _kind == "wort" else Color(0.32, 0.46, 0.58)


func set_liquid(v: Vector3) -> void:
	_liquid = v
	_apply_liquid()


func get_liquid() -> Vector3:
	return _liquid


func _apply_liquid() -> void:
	if _fill == null:
		return
	var disc := _fill.mesh as CylinderMesh
	if disc == null:
		return
	disc.top_radius = BUCKET_H * _liquid.x
	disc.bottom_radius = disc.top_radius
	disc.height = _liquid.z
	_fill.position.y = BUCKET_H * _liquid.y


func get_prompt() -> String:
	if _taken:
		if GameState.carry in ["bucket", "water", "wort"]:
			return "Поставить ведро сюда (E)"
		return "Место занято ведром (руки: %s)" % GameState.carry_label()
	if GameState.carry != "":
		return "Руки заняты (G — положить)"
	match _kind:
		"water":
			return "Взять ведро воды (E)"
		"wort":
			return "Взять ведро сусла (E)"
		_:
			return "Взять пустое ведро (E)"


func interact(player: Node) -> void:
	if GameState.busy:
		return
	if _taken:
		if not (GameState.carry in ["bucket", "water", "wort"]):
			GameState.say("Сюда ставят только ведро (G — положить своё).")
			return
		_kind = "wort" if GameState.carry == "wort" else ("water" if GameState.carry == "water" else "")
		wort_quality = GameState.carry_quality
		_taken = false
		GameState.clear_carry()
		_refresh()
		_gesture(player)
		GameState.say("Ведро стоит на месте.")
		return
	if GameState.carry != "":
		GameState.say("Сначала освободи руки (G).")
		return
	_taken = true
	GameState.set_carry("bucket" if _kind == "" else _kind, "lager", wort_quality)
	_refresh()
	_gesture(player)
	GameState.say("Ведро в руках.")


func _gesture(player: Node) -> void:
	if player != null and player.has_method("_reach"):
		player._reach()