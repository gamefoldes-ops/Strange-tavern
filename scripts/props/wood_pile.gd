extends Interactable
## Поленница — the firewood the kettle burns. E takes an armful (carry "wood"),
## E at the pile puts it back. The kettle only demands firewood while a pile like
## this stands in the level (see beer_kettle._wants_wood), so placing or removing
## this prop is what switches the fuel rule on and off.
## Firewood is bought: the pile starts stacked and only an auction lot of дрова
## restocks it (see props/supply.gd). A big lot may pile up past what the stack
## shows; the prompt then counts the armfuls.

const MODEL := "res://assets/models/drova.glb"
const Supply := preload("res://scripts/props/supply.gd")
const DialogStyle := preload("res://scripts/ui/dialog_style.gd")
## How high the second row sits, as a fraction of one bundle's REAL height (the
## fitted model's AABB, not bundle_size): the row beds into the one below.
const ROW_SQUASH := 0.85

@export var capacity := 10           # дрованник: ten armful slots, one bundle each
@export var start_bundles := 10
@export var bundle_size := 0.62      # metres, longest log of a bundle
@export var supply_item := "firewood"   # auction lot item that restocks the pile
## Put a drova.glb (or any bundle model) in as a child and name it "Model": the
## pile then duplicates THAT — its placement, turn and size are the template every
## bundle copies, so the look can be authored in the editor instead of here.
@export var model_path: NodePath = ^"Model"
## Height of the bottom row in the pile root's own metres (0 = the root's origin).
## The live F tuner writes it and the saved file wins over the Inspector; the
## shipped default is the value tuned in game, so a fresh install stacks right.
@export var stack_base := -0.7
## Gap between the rows, metres. 0 = measured from the bundle model itself.
@export var row_gap := 0.0

var _stock := 0
var _bundles: Array[Node3D] = []
var _bundle_rest: Array[Vector3] = []   # where each bundle lies when stacked
var _template: Node3D
var _at := Vector3.ZERO
var _row_step := 0.0
var _col: CollisionShape3D


func _init() -> void:
	add_to_group("wood_pile")
	add_to_group(Supply.GROUP)
	prompt_text = "Поленница"
	highlight_enabled = false  # furniture: only small props flash


func _ready() -> void:
	super._ready()
	_stock = clampi(start_bundles, 0, capacity)
	_load_tune()
	_build()
	for b in _bundles:
		_bundle_rest.append(b.position)
	_show_stock()
	# an authored template is a placeholder for the look, never a visible bundle
	if _template != null and _template.get_parent() == self:
		_template.visible = false


func _build() -> void:
	# The stack stands where he dropped the model, not at the root origin: his
	# placement is the viewport he is looking at. Size stays the bundle_size knob,
	# because one authored pile becomes several armfuls in the game.
	var at := Vector3.ZERO
	var tpl := get_node_or_null(model_path) as Node3D
	if tpl != null and PropFit.authored(tpl):
		at = Vector3(tpl.position.x, 0.0, tpl.position.z)
	_at = at
	var shape := BoxShape3D.new()
	shape.size = Vector3(bundle_size * 2.9, bundle_size * 0.9, bundle_size * 1.3)
	var col := PropFit.collider_under(self)
	col.shape = shape
	_col = col
	for i in capacity:
		var holder := Node3D.new()
		holder.position = at
		add_child(holder)
		var m := _new_bundle()
		if m != null:
			holder.add_child(m)
			PropFit.refit(m, holder, bundle_size)
			holder.rotate_y(0.35 if floori(float(i) / 5.0) == 0 else -0.4)
			_bundles.append(holder)
			continue
		# no model yet: a crate-brown block still reads as stacked firewood
		var mesh := BoxMesh.new()
		mesh.size = Vector3(bundle_size, bundle_size * 0.3, bundle_size * 0.42)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(0.36, 0.24, 0.14)
		mi.material_override = mat
		holder.add_child(mi)
		_bundles.append(holder)
	# a дрованник: two rows of five, one visible armful per slot. The row step
	# comes from the bundle model itself, so a higher/lower drova.glb stacks
	# correctly instead of floating or sinking into the row below.
	_apply_stack()


## Puts every bundle on its slot and the collider around the stack. The row step
## is the tuned gap when one was set, otherwise the bundle's own height.
func _apply_stack() -> void:
	_row_step = row_gap if row_gap > 0.0 else maxf(0.10, _bundle_height() * ROW_SQUASH)
	for i in _bundles.size():
		var row := floori(float(i) / 5.0)
		var slot := i % 5
		_bundles[i].position = _at + Vector3((slot - 2.0) * bundle_size * 0.42,
			stack_base + row * _row_step, (row * 0.5 - 0.25) * bundle_size)
	if _col != null and _col.shape is BoxShape3D:
		_col.position = _at + Vector3(0.0, stack_base + (_col.shape as BoxShape3D).size.y * 0.5, 0.0)


## Height of one fitted bundle in the pile's local metres (the world AABB holds
## whatever scale the level gave the pile, so it is divided back out).
func _bundle_height() -> float:
	if _bundles.is_empty():
		return bundle_size * 0.3
	var bb := PropFit.aabb_of(_bundles[0])
	var gs := maxf(0.001, absf(global_transform.basis.get_scale().y))
	return bb.size.y / gs


## One armful: a copy of the authored "Model" child when the level has one, so what
## he placed in the editor is what every bundle looks like; otherwise the raw glb.
func _new_bundle() -> Node3D:
	if _template == null:
		var authored := get_node_or_null(model_path) as Node3D
		if authored != null:
			_template = authored
		elif ResourceLoader.exists(MODEL):
			var scene: PackedScene = load(MODEL)
			if scene != null:
				_template = scene.instantiate() as Node3D
	if _template == null:
		return null
	var copy := _template.duplicate() as Node3D
	if copy != null:
		copy.visible = true   # a duplicate inherits the hidden template
	return copy


func _show_stock() -> void:
	for i in _bundles.size():
		_bundles[i].visible = i < _stock


func get_prompt() -> String:
	if GameState.carry == "wood":
		return "Положить охапку на поленницу (E)"
	if _stock <= 0:
		return "Дров нет — купи на аукционе (доска у стойки)"
	if GameState.carry != "":
		return "Руки заняты (G — положить)"
	if _stock > capacity:
		return "Взять охапку дров (E)  ·  охапок: %d  ·  F — высота" % _stock
	return "Взять охапку дров (E)  ·  %d/%d  ·  F — высота" % [_stock, capacity]


func interact(_player: Node) -> void:
	if GameState.busy:
		return
	if GameState.carry == "wood":
		if _stock >= capacity:
			GameState.say("Поленница и так полна — неси дрова к котлу.")
			return
		GameState.clear_carry()
		_stock += 1
		_show_stock()
		GameState.say("Вернул охапку на поленницу (%d/%d)." % [_stock, capacity])
		return
	if GameState.carry != "":
		GameState.say("Сначала освободи руки (G).")
		return
	if _stock <= 0:
		GameState.say("Дров нет. Купи дрова на аукционе — доска у стойки.")
		return
	_stock -= 1
	_show_stock()
	GameState.set_carry("wood")
	GameState.say("Охапка дров в руках. Подкинь её под котёл (E).")


# ---------- supply (props/supply.gd) ----------

func stock_left() -> int:
	return _stock


## A won lot of дрова: the armfuls count up and every bundle that was missing
## from the stack falls back onto it, one after another.
func add_supply(n: int) -> void:
	if n <= 0:
		return
	var before := mini(_stock, _bundles.size())
	_stock += n
	_show_stock()
	var after := mini(_stock, _bundles.size())
	if after == before:
		Supply.bump(Supply.visuals(self), 0.06, 0.3)
	for i in range(before, after):
		_drop_bundle(i, float(i - before) * 0.12)
	if is_inside_tree():
		Sfx.play("dump", global_position)


func supply_where() -> String:
	return "на поленницу"


func _drop_bundle(i: int, delay: float) -> void:
	if i >= _bundle_rest.size():
		return
	var b := _bundles[i]
	var rest := _bundle_rest[i]
	b.position = rest + Vector3(0.0, 1.2, 0.0)
	var tw := create_tween()
	tw.tween_interval(delay)
	tw.tween_property(b, "position", rest, 0.36) \
		.set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)


# ---------- dev helpers ----------

func set_stock(n: int) -> void:
	_stock = clampi(n, 0, capacity)
	_show_stock()


## --- live stack tuner (aim at the pile, press F) -----------------------------
## The stack is spawned by code, so it cannot be dragged in the editor; its
## height is tuned live instead. ↑/↓ moves the whole stack (a pile whose root
## sits above the floor comes down onto it), Shift+↑/↓ sets the row gap.
## Enter saves to user://wood_pile.cfg (re-applied on every start, wins over the
## Inspector), Shift+Backspace deletes the file, Backspace undoes this session,
## F exits (saves).
const TUNE_FILE := "user://wood_pile.cfg"

var _tune_on := false
var _tune_layer: CanvasLayer
var _tune_panel: PanelContainer
var _tune_label: Label
var _tune_before := {"base": 0.0, "row": 0.0}


func _load_tune() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(TUNE_FILE) == OK:
		stack_base = float(cfg.get_value("stack", "base", stack_base))
		row_gap = float(cfg.get_value("stack", "row", row_gap))


func _save_tune() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("stack", "base", stack_base)
	cfg.set_value("stack", "row", row_gap)
	cfg.save(TUNE_FILE)
	print("wood pile: stack_base = %.3f, row_gap = %.3f" % [stack_base, row_gap])


func key_action(k: int) -> bool:
	if k != KEY_F:
		return false
	if _tune_on:
		tune_end(true)
	else:
		tune_begin()
	get_viewport().set_input_as_handled()
	return true


func _unhandled_input(event: InputEvent) -> void:
	if not _tune_on:
		return
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var key: int = event.keycode
	var phys: int = event.physical_keycode
	if key == KEY_F or phys == KEY_F:
		tune_end(true)
		get_viewport().set_input_as_handled()
		return
	# letters arrive as Cyrillic keycodes on a Russian layout: use the physical key
	if tune_key(phys if phys != 0 else key, event.shift_pressed):
		get_viewport().set_input_as_handled()


func tune_begin() -> bool:
	_tune_on = true
	_tune_before = {"base": stack_base, "row": row_gap}
	for b in _bundles:
		b.visible = true        # the whole stack previews while tuning
	_build_tune_panel()
	_tune_panel.visible = true
	_refresh_tune_panel()
	GameState.say("Поленница: ↑/↓ — высота стопки, Shift+↑/↓ — промежуток между рядами, Enter — сохранить, F — выход.")
	return true


func tune_end(save: bool) -> void:
	if save:
		_save_tune()
	_tune_on = false
	if _tune_panel != null:
		_tune_panel.visible = false
	_show_stock()


func tune_key(k: int, shift: bool) -> bool:
	match k:
		KEY_ENTER, KEY_KP_ENTER:
			_save_tune()
			GameState.say("Поленница сохранена (%s)." % ProjectSettings.globalize_path(TUNE_FILE))
			return true
		KEY_BACKSPACE:
			if shift:
				DirAccess.remove_absolute(ProjectSettings.globalize_path(TUNE_FILE))
				GameState.say("Файл поленницы удалён — F5 вернёт значения из сцены.")
			else:
				stack_base = _tune_before["base"]
				row_gap = _tune_before["row"]
				_apply_stack()
				_refresh_tune_panel()
			return true
		KEY_UP:
			if shift:
				row_gap = maxf(0.05, (row_gap if row_gap > 0.0 else _row_step) + 0.005)
			else:
				stack_base += 0.05
		KEY_DOWN:
			if shift:
				row_gap = maxf(0.05, (row_gap if row_gap > 0.0 else _row_step) - 0.005)
			else:
				stack_base -= 0.05
		KEY_PAGEUP:
			stack_base += 0.20
		KEY_PAGEDOWN:
			stack_base -= 0.20
		_:
			return false
	_apply_stack()
	for i in _bundles.size():
		if i < _bundle_rest.size():
			_bundle_rest[i] = _bundles[i].position
	_refresh_tune_panel()
	return true


func _build_tune_panel() -> void:
	if _tune_panel != null:
		return
	_tune_layer = CanvasLayer.new()
	_tune_layer.layer = 6
	add_child(_tune_layer)
	_tune_label = Label.new()
	_tune_label.add_theme_font_size_override("font_size", DialogStyle.FONT)
	_tune_panel = DialogStyle.wrap(_tune_label)
	_tune_layer.add_child(_tune_panel)


func _refresh_tune_panel() -> void:
	if _tune_panel == null:
		return
	_tune_label.text = "ПОЛЕННИЦА\nниз стопки y %.2f\nмежду рядами %.2f %s\n\n↑/↓ — вся стопка ±0.05 · PgUp/PgDn ±0.2 (до пола)\nShift+↑/↓ — промежуток между рядами ±0.005\nEnter — сохранить · Shift+Backspace — удалить файл\nBackspace — откатить · F — выход (сохраняет)" % [
		stack_base, _row_step, "(авто по модели)" if row_gap <= 0.0 else ""]
	var vp := _tune_panel.get_viewport_rect().size
	var box := _tune_panel.get_combined_minimum_size()
	_tune_panel.position = Vector2(16.0, vp.y - box.y - 16.0)
