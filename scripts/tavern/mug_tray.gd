extends Interactable
## The mug tray by the register — the single diegetic source of clean tankards
## and the only place returned ones go. One blocky plank with a mug drawn on it
## per clean mug left, so the stock reads at a glance without a GUI.
##
## Same key closes the loop the pour needs: hand empty -> take a clean mug
## (carry "mug"), hands holding a used one -> put it back. Finished tankards
## also file themselves back here (dirty_mug.gd), so collecting is optional.


@export var label_text := "Поднос для кружек"

const MugVisual := preload("res://scripts/tavern/mug_visual.gd")

var capacity := 6
var clean := 3
var _mugs_root: Node3D
var _plank: MeshInstance3D


func _init() -> void:
	add_to_group("mug_tray")
	prompt_text = "Поднос для кружек"
	highlight_enabled = false  # furniture: only small props flash


func _ready() -> void:
	super._ready()
	# two tankards per table, so every seat can be drinking at once; standalone
	# scenes without tables fall back to the data knob
	var tables := get_tree().get_nodes_in_group("tables").size()
	capacity = maxi(1, tables * 2) if tables > 0 else maxi(1, GameData.tv_i("mug_tray_capacity", 6))
	clean = capacity
	_build()
	_relayout()


## A finished customer's tankard files itself back after a while; false when the
## tray is already full, so the mug stays on the table for the player.
func return_mug() -> bool:
	if clean >= capacity:
		return false
	clean += 1
	_relayout()
	return true


func _build() -> void:
	var model: Node3D = get_node_or_null("Model")
	if model != null:
		PropFit.fit(model, self, 0.95, false)
	else:
		_plank = _box(0.95, 0.07, 0.55, Color(0.36, 0.25, 0.14))
		_plank.position = Vector3(0, 0.86, 0)
		add_child(_plank)
		var post := _box(0.12, 0.86, 0.12, Color(0.27, 0.18, 0.1))
		post.position = Vector3(0, 0.43, 0)
		add_child(post)
		var foot := _box(0.5, 0.06, 0.5, Color(0.27, 0.18, 0.1))
		foot.position = Vector3(0, 0.03, 0)
		add_child(foot)
	_mugs_root = Node3D.new()
	_mugs_root.name = "Mugs"
	_mugs_root.position = Vector3(0, 0.9, 0)
	add_child(_mugs_root)
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.0, 1.0, 0.7)
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position = Vector3(0, 0.5, 0)
	add_child(col)


func _relayout() -> void:
	if _mugs_root == null:
		return
	for c in _mugs_root.get_children():
		c.queue_free()
	var size: float = GameData.tv("mug_size", 0.14)
	var per_row := 3
	for i in clean:
		var row := int(floor(float(i) / float(per_row)))
		var col := i % per_row
		var mug := MugVisual.build(_mugs_root, size, false)
		mug.position = Vector3((col - 1) * size * 1.8, 0.0, row * size * 2.0 - size * 0.6)


func get_prompt() -> String:
	if GameState.carry == "dirty_mug":
		return "Поставить кружку на поднос (E)  ·  %d/%d" % [clean + 1, capacity]
	if GameState.carry != "":
		return "Руки заняты (%s)" % GameState.carry_label()
	if clean <= 0:
		return "Поднос пуст — верни кружки со столов"
	return "Взять чистую кружку (E)  ·  осталось: %d" % clean


func interact(_player: Node) -> void:
	if GameState.busy:
		return
	var kind: String = GameState.carry
	if kind == "dirty_mug":
		if clean >= capacity:
			GameState.say("Поднос полон — сначала разбери кружки.")
			return
		GameState.clear_carry()
		clean += 1
		GameState.say("Кружка на подносе. Чистых: %d" % clean)
		_relayout()
		return
	if kind != "":
		GameState.say("Руки заняты: %s. Освободи (G)." % GameState.carry_label())
		return
	if clean <= 0:
		GameState.say("Чистых кружек нет — поднеси использованные к подносу.")
		return
	clean -= 1
	GameState.set_carry("mug")
	GameState.say("Кружка в руках. Налей её у кега.")
	_relayout()


## Test/cheat hook: how many clean mugs are ready to pour into.
func mug_count() -> int:
	return clean


func _box(w: float, h: float, d: float, color: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(w, h, d)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 1.0
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	return mi
