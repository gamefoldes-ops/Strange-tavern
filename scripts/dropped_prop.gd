extends Interactable
## Something you were carrying and put down with G. It is not deleted and it
## does not drift: it is parented to the level (not to the player) at the world
## position where it left your hands, and it waits there until you pick it back
## up — same kind, same style, same wort quality as when you dropped it.

const MODELS := {
	"malt": "res://assets/models/ALT_HMEL.glb",
	"water": "res://assets/models/vedro.glb",
	"wort": "res://assets/models/vedro.glb",
	"bucket": "res://assets/models/vedro.glb",
	"keg": "res://assets/models/superboshka.glb",
	"mug": "res://assets/models/krushka.glb",
	"beer_mug": "res://assets/models/krushka.glb",
	"dirty_mug": "res://assets/models/krushka.glb",
	"wood": "res://assets/models/drova.glb",
	"ladle": "res://assets/models/mernaia_loshka.glb",
}
## A sack set down with G is the bag of its own grain — the same one the pile and
## the shoulder wear. Unknown styles fall back to the textured hop-bag mesh;
## meshok.glb is untextured and reads white.
const MALT_SCENES := {
	"lager": "res://assets/models/hmel2.glb",
	"dark_ale": "res://assets/models/hmel1.glb",
	"honey_brew": "res://assets/models/openboshka.glb",
}
const MALT_MESH := "res://assets/meshes/meshok_hmel.tres"
const SIZES := {
	"malt": 0.62, "water": 0.28, "wort": 0.28, "bucket": 0.28, "yeast": 0.2,
	"keg": 0.46, "mug": 0.12, "beer_mug": 0.12, "dirty_mug": 0.12,
	"wood": 0.62, "ladle": 0.46,
}

var carry_kind := ""
var carry_style := ""
var carry_quality := 0.0
var carry_amount := 0
var carry_ground := false
var label := "вещь"

# liquid disc of a bucket on the floor: r/top are fractions of the bucket size,
# h is metres — one tuning for every floor bucket, see floor_liquid()
static var _floor_live := Vector3.ZERO
var _liquid := Vector3(0.34, 0.72, 0.012)
var _liquid_base := 0.0
var _contents: MeshInstance3D


## One tuning for every bucket standing on the floor (the spare one by the well
## and anything put down with G). It shares the well tuner's cfg: [floor] wins,
## a live unsaved tune beats the file, otherwise the authored proportions.
static func floor_liquid() -> Vector3:
	if _floor_live != Vector3.ZERO:
		return _floor_live
	var cfg := ConfigFile.new()
	if cfg.load("user://well_tune.cfg") == OK and cfg.has_section_key("floor", "r"):
		return Vector3(float(cfg.get_value("floor", "r", 0.34)),
			float(cfg.get_value("floor", "top", 0.72)),
			float(cfg.get_value("floor", "h", 0.012)))
	return Vector3(0.34, 0.72, 0.012)


static func set_floor_live(v: Vector3) -> void:
	_floor_live = v


func set_liquid(v: Vector3) -> void:
	_liquid = v
	_apply_liquid()


func get_liquid() -> Vector3:
	return _liquid


func _apply_liquid() -> void:
	if _contents == null or _liquid_base <= 0.0:
		return
	var mesh := _contents.mesh as CylinderMesh
	if mesh == null:
		return
	mesh.top_radius = _liquid_base * _liquid.x
	mesh.bottom_radius = mesh.top_radius
	mesh.height = _liquid.z
	_contents.position.y = _liquid_base * _liquid.y


## Put one down. `parent` must be a node that lives as long as the level, so the
## drop keeps its world position after the player walks away. `amount` is how
## many servings the thing holds (a keg), so it survives being set down.
static func drop(parent: Node, kind: String, style: String, quality: float,
		pos: Vector3, text: String, amount: int = 0, ground := false) -> Node:
	var d := new()
	d.carry_kind = kind
	d.carry_style = style
	d.carry_quality = quality
	d.carry_amount = amount
	d.carry_ground = ground
	d.label = text
	parent.add_child(d)
	d.global_position = pos
	return d


func _init() -> void:
	add_to_group("dropped")
	prompt_text = "Поднять"


func _ready() -> void:
	super._ready()
	_build()


func _build() -> void:
	var size: float = SIZES.get(carry_kind, 0.3)
	var path := str(MODELS.get(carry_kind, ""))
	if carry_kind == "ing":
		path = str(GameData.ingredient(carry_style).get("prop", ""))
		size = float(GameData.ingredient(carry_style).get("prop_size", 0.3))
	var holder := Node3D.new()
	add_child(holder)
	var mesh_root := holder
	# the bench pile was placed by hand with the author's meshes: a handful on
	# the floor is that same model, not the old placeholder GLB from the table
	var authored := _authored_pile_model() if carry_kind == "ing" else null
	if authored != null:
		holder.add_child(authored)
		PropFit.fit(authored, holder, size)
		mesh_root = authored
	if mesh_root == holder and carry_kind == "malt":
		var bag_path := str(MALT_SCENES.get(carry_style, ""))
		if bag_path != "" and ResourceLoader.exists(bag_path):
			var bag_scene: PackedScene = load(bag_path)
			if bag_scene != null:
				var bag := bag_scene.instantiate() as Node3D
				if bag != null:
					holder.add_child(bag)
					PropFit.fit(bag, holder, size)
					mesh_root = bag
		if mesh_root == holder and ResourceLoader.exists(MALT_MESH):
			var malt_mesh := load(MALT_MESH) as Mesh
			if malt_mesh != null:
				var old_bag := MeshInstance3D.new()
				old_bag.mesh = malt_mesh
				holder.add_child(old_bag)
				PropFit.fit(old_bag, holder, size)
				mesh_root = old_bag
	if mesh_root == holder and path != "" and ResourceLoader.exists(path):
		var scene: PackedScene = load(path)
		if scene != null:
			var m := scene.instantiate() as Node3D
			if m != null:
				holder.add_child(m)
				PropFit.fit(m, holder, size)
				mesh_root = m
	if carry_kind == "ing" and mesh_root == holder:
		var box := BoxMesh.new()
		box.size = Vector3(size, size * 0.8, size)
		var mi := MeshInstance3D.new()
		mi.mesh = box
		var mat := StandardMaterial3D.new()
		mat.albedo_color = GameData.ingredient_color(carry_style)
		mi.material_override = mat
		mi.position = Vector3(0, size * 0.4, 0)
		holder.add_child(mi)
	if carry_kind == "yeast":
		var scoop := BoxMesh.new()
		scoop.size = Vector3(0.2, 0.12, 0.2)
		var smat := StandardMaterial3D.new()
		smat.albedo_color = Color(0.86, 0.8, 0.55)
		var smi := MeshInstance3D.new()
		smi.mesh = scoop
		smi.material_override = smat
		smi.position = Vector3(0, 0.06, 0)
		holder.add_child(smi)
	_add_contents(holder, size)
	rotate_y(randf_range(0.0, TAU))
	var shape := BoxShape3D.new()
	var s := maxf(0.35, size)
	shape.size = Vector3(s, s * 0.8, s)
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position = Vector3(0, s * 0.4, 0)
	add_child(col)


## The author's model for this ingredient, taken from its pile on the bench —
## the same source the hands already use.
func _authored_pile_model() -> Node3D:
	for p in get_tree().get_nodes_in_group("alchemy_props"):
		if str(p.get("ingredient_id")) != carry_style:
			continue
		var src := (p as Node).get_node_or_null("Model") as Node3D
		if src == null:
			continue
		var copy := src.duplicate() as Node3D
		# an empty pile hides its model; the handful in the world is still real
		if copy != null:
			copy.visible = true
		return copy
	return null


## A bucket set down full is still full: the water/wort is drawn inside it, so
## "empty" and "carrying something" read differently from across the room.
func _add_contents(holder: Node3D, size: float) -> void:
	var col := Color(0, 0, 0, 0)
	_liquid = floor_liquid()
	_liquid_base = size
	match carry_kind:
		"water":
			col = Color(0.32, 0.46, 0.58)
		"wort":
			col = Color(0.62, 0.47, 0.2)
		"beer_mug":
			col = Color(0.84, 0.58, 0.16)
		_:
			return
	var disc := CylinderMesh.new()
	disc.top_radius = size * _liquid.x
	disc.bottom_radius = size * _liquid.x
	disc.height = _liquid.z
	disc.radial_segments = 16
	var mi := MeshInstance3D.new()
	mi.mesh = disc
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = col
	mi.material_override = mat
	mi.position = Vector3(0, size * _liquid.y, 0)
	holder.add_child(mi)
	_contents = mi


func get_prompt() -> String:
	if GameState.carry != "":
		return "Руки заняты (G — положить)"
	return "Поднять: %s (E)" % label


func interact(_player: Node) -> void:
	if GameState.busy:
		return
	if GameState.carry != "":
		GameState.say("Сначала освободи руки (G).")
		return
	_reclaim()


func _reclaim() -> void:
	GameState.set_carry(carry_kind, carry_style, carry_quality, carry_amount, carry_ground)
	GameState.say("Снова в руках: %s." % label)
	queue_free()
