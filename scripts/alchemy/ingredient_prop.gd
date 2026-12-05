extends Interactable
## One bench ingredient in its own container: a sack of acorns, a mortar of
## petals, a flask of venom. Works like the malt sack (diegetic stock, free
## hands required) but the lift is animated and locks everything else while it
## runs (GameState.busy) — you can't grab a second thing mid-heave.
## Piles start empty: goods carted in (props/supply.gd, auction lots) land here,
## and a player whose selected bag cell holds this very ingredient can put it
## down with E (one unit per press).

const Supply := preload("res://scripts/props/supply.gd")

@export var ingredient_id := ""
@export var stock := 0

## What the supply cart brings to this pile: its own ingredient.
var supply_item: String:
	get:
		return ingredient_id

var _cooldown := 0.0
var _left := 0
var _model: Node3D
var _anim_enabled := true


func _init() -> void:
	add_to_group("alchemy_props")
	add_to_group("grab_target")
	add_to_group(Supply.GROUP)
	prompt_text = "Ингредиент"


## Called by the bench right after instantiate(), before it enters the tree.
func setup(id: String, s: int = 0) -> void:
	ingredient_id = id
	if s > 0:
		stock = s


func _ready() -> void:
	super._ready()
	if ingredient_id == "":
		return
	# The bench opens with empty shelves: `stock` is the lot capacity for the
	# auction and the refill cheat, never a starting pile. The player stocks a
	# pile from the bag (E with this ingredient framed in the corner inventory).
	_left = 0
	_build()
	_show_pile()


## An empty container does not draw its ingredient: the bench showed a full
## mortar and sack with nothing in stock (the authored model stayed visible).
func _show_pile() -> void:
	if _model != null:
		_model.visible = _left > 0


func _info() -> Dictionary:
	return GameData.ingredient(ingredient_id)


func _build() -> void:
	var ing := _info()
	var size := float(ing.get("prop_size", 0.28))
	var path := str(ing.get("prop", ""))
	var authored := get_node_or_null("Model") as Node3D
	if authored != null:
		# the pile was placed in the scene: keep the designer's transforms
		_model = authored
		if get_node_or_null("Shape") == null:
			_build_collision(size)
		return
	_model = Node3D.new()
	_model.name = "Model"
	add_child(_model)
	if path != "" and ResourceLoader.exists(path):
		var scene: PackedScene = load(path)
		if scene != null:
			var m := scene.instantiate() as Node3D
			if m != null:
				_model.add_child(m)
				if ing.has("prop_rot_x"):
					m.rotation_degrees.x = float(ing.get("prop_rot_x", 0.0))
				PropFit.fit(m, _model, size)
	else:
		var mesh := BoxMesh.new()
		mesh.size = Vector3(size, size * 0.8, size)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = GameData.ingredient_color(ingredient_id)
		mat.roughness = 1.0
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = mat
		mi.position = Vector3(0, size * 0.4, 0)
		_model.add_child(mi)
	_build_collision(size)


func _build_collision(size: float) -> void:
	var shape := BoxShape3D.new()
	var s := maxf(0.28, size)
	shape.size = Vector3(s, s, s)
	var col := CollisionShape3D.new()
	col.name = "Shape"
	col.shape = shape
	col.position = Vector3(0, s * 0.5, 0)
	add_child(col)


## Only a pair of empty hands are interested in this pile, so aim is not stolen
## from the pot while you are carrying something. An empty pile still answers:
## that is where the selected bag item goes.
func wants_carry() -> bool:
	return GameState.carry == "" and _cooldown <= 0.0


## The bag cell the corner inventory has framed right now, or "" for none.
func _selected() -> String:
	var grid := get_tree().get_first_node_in_group("inventory_grid")
	if grid != null and grid.has_method("selected_item"):
		return str(grid.call("selected_item"))
	return ""


func get_prompt() -> String:
	var nm := str(_info().get("name", ingredient_id))
	if _cooldown > 0.0:
		return "…"
	if GameState.carry != "":
		return "Руки заняты (G — положить)"
	if _selected() == ingredient_id:
		return "Положить из сумки: %s (E)  ·  на кучке: %d" % [nm, _left]
	if _left <= 0:
		if GameState.has_item(ingredient_id):
			return "%s — пусто. Выбери его в сумке (1–5/колесо) и жми E" % nm
		return "%s — пусто" % nm
	return "Взять: %s (E)  ·  осталось: %d" % [nm, _left]


func interact(_player: Node) -> void:
	if _cooldown > 0.0:
		return
	if GameState.busy:
		return
	if GameState.carry != "":
		GameState.say("Сначала освободи руки (G).")
		return
	if _info().is_empty():
		GameState.say("Непонятный предмет")
		return
	# the framed bag cell wins: E puts that unit down on its own pile
	if _selected() == ingredient_id and GameState.has_item(ingredient_id):
		_place()
		return
	if _left <= 0:
		GameState.say("Пусто. Выбери \"%s\" в сумке (1–5 или колесо) и жми E."
			% str(_info().get("name", ingredient_id)))
		return
	_take()


func _take() -> void:
	_left -= 1
	_cooldown = GameData.al("prop_cooldown", 0.35)
	var nm := str(_info().get("name", ingredient_id))
	if not _anim_enabled:
		_show_pile()
		GameState.set_carry("ing", ingredient_id)
		GameState.say("В руках: %s. Неси к котлу (E)." % nm)
		return
	GameState.set_busy(true)
	var up := create_tween()
	up.tween_property(_model, "position:y", 0.16, GameData.al("lift_seconds", 0.55) * 0.5)
	up.parallel().tween_property(_model, "rotation:y", 0.35, GameData.al("lift_seconds", 0.55) * 0.5)
	up.tween_property(_model, "position:y", 0.0, GameData.al("lift_seconds", 0.55) * 0.5)
	up.parallel().tween_property(_model, "rotation:y", 0.0, GameData.al("lift_seconds", 0.55) * 0.5)
	up.tween_callback(func() -> void:
		_show_pile()
		GameState.set_busy(false)
		GameState.set_carry("ing", ingredient_id)
		GameState.say("В руках: %s. Неси к котлу (E)." % nm))


func _physics_process(delta: float) -> void:
	if _cooldown > 0.0:
		_cooldown = maxf(0.0, _cooldown - delta)


## One unit leaves the bag and lands in the pile: the count goes up and the
## container hops once and settles.
func _place() -> void:
	if not GameState.remove_item(ingredient_id, 1):
		return
	_left += 1
	_cooldown = GameData.al("prop_cooldown", 0.35)
	_show_pile()
	GameState.say("Положил на кучку: %s. Теперь %d."
		% [str(_info().get("name", ingredient_id)), _left])
	_hop()


## Goods for this pile arrive: the count goes up and the container hops once
## and settles, the same lift the hands give it.
func add_supply(n: int) -> void:
	if n <= 0:
		return
	_left += n
	_show_pile()
	_hop()


func _hop() -> void:
	if _model == null or not _anim_enabled or not is_inside_tree():
		return
	var y0 := _model.position.y
	var tw := create_tween()
	tw.tween_property(_model, "position:y", y0 + 0.12, 0.16) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(_model, "position:y", y0, 0.3) \
		.set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	Sfx.play("take_dry", global_position)


func supply_where() -> String:
	return "к алхимическому столу"


## Cheat / test hook: refill the container.
func refill() -> void:
	_left = stock if stock > 0 else int(GameData.al("prop_stock", 9.0))
	_show_pile()


func take_left() -> int:
	return _left


func set_anim(v: bool) -> void:
	_anim_enabled = v
