extends Interactable
## The rack that stands behind the counter: a 4×3 grid of keg slots (12 kegs).
## Its woodwork is a placeholder and hidden by default (`show_rack`) until the
## artist models the real thing — the kegs sitting on it are visible, and one
## invisible aim box over the grid still catches the interaction raycast.
##
## Hands decide what the rack does:
##   empty hands  -> lift a mug off the stack — only in a level with no mug tray.
##                   Where the tray stands (sale area) it is the one source of
##                   clean mugs: the rack hands none out and its stack is hidden,
##                   so every mug goes round tray -> keg -> guest -> table -> tray.
##   keg in hands -> set it into the slot under the crosshair
##   mug in hands -> nothing here, aim at a keg instead

const KegScene := preload("res://scenes/beer/keg.tscn")
const MUG_MODEL := "res://assets/models/krushka.glb"
const MUG_VM_H := 0.11
const DialogStyle := preload("res://scripts/ui/dialog_style.gd")

## Всего кегов, колонок в ряду и шаги сетки (в метрах стеллажа). 12 = 4×3.
@export var slots := 12
@export var per_row := 4
## Tuned in game with T; the saved cfg wins, these are the shipped values.
@export var slot_step := 0.26
@export var row_step := 0.29
@export var shelf_y := 0.48
@export var mug_y := 1.12
@export var show_rack := false
## The plank the clean mug stack stands on hangs ABOVE the keg grid and read as
## a random rectangle, so it stays off until the mug stack is wanted again.
@export var show_mug_shelf := false
## The keg row is placed by code, in rack-local metres, so a counter model that
## is turned or pushed aside does not pull the kegs with it: move the WHOLE row
## with row_offset, turn it with row_yaw (radians about Y). Both are tunable in
## game — aim at the rack, press F4 (see the tuner at the bottom of the file).
## The shipped offset is the tuned anchor spot of the first keg (bottom-left).
@export var row_offset := Vector3(-0.255, -0.31, -0.1)
@export var row_yaw := 0.0
## The board the clean mug stack stands on. Authored as a `MugShelf` node in
## scenes/tavern/sale_area.tscn so it can be dragged onto real furniture; when
## the scene has no such node the script makes its own placeholder. Moving it
## moves the mugs with it at _ready.
@export var mug_shelf: Node3D

var _wood := Node3D.new()
var _kegs: Array = []
var _mug_stack: Array[Node3D] = []   # the decorative clean mugs on the shelf


func _init() -> void:
	add_to_group("keg_rack")
	prompt_text = "Стеллаж"
	highlight_enabled = false  # furniture: only small props flash


func _ready() -> void:
	super._ready()
	if show_mug_shelf:
		if mug_shelf == null:
			mug_shelf = get_node_or_null("MugShelf")
		if mug_shelf == null:
			mug_shelf = _build_shelf()
	add_child(_wood)
	_wood.visible = show_rack
	_build_wood()
	if mug_shelf != null:
		_build_mugs()
		_sync_mug_stack.call_deferred()   # the tray may join the tree after the rack
	_load_tune()
	for i in slots:
		var k := KegScene.instantiate() as Node3D
		if k == null:
			continue
		add_child(k)
		k.name = "Keg%d" % (i + 1)
		_kegs.append(k)
	_place_kegs()
	_build_aim_collider()


## The grid lives in the rack's own frame, so a rack that is turned in the scene
## (or moved) carries its kegs along instead of lining them up along world X.
## Index runs left-to-right, then bottom row upwards: 4×3 = 12.
## The first keg (bottom-left) is the anchor: it stands where row_offset points
## and never moves when the gaps change. slot_step is the distance from it to
## its neighbour in the row, row_step the one to the keg above it.
func _place_kegs() -> void:
	var per := maxi(1, per_row)
	var b := Basis(Vector3.UP, row_yaw)
	for i in _kegs.size():
		var k: Node3D = _kegs[i]
		var row: int = i / per
		var col: int = i % per
		k.position = row_offset + b * Vector3(
			float(col) * slot_step, shelf_y + float(row) * row_step, 0.0)
		k.rotation.y = row_yaw


# ---------- woodwork (hidden until modelled) ----------

func _build_wood() -> void:
	_board(Vector3(0, shelf_y, -0.06), Vector3(2.0, 0.06, 0.62))
	_board(Vector3(0, 0.8, -0.34), Vector3(2.0, 1.6, 0.1))
	for sx in [-1, 1]:
		_board(Vector3(sx * 0.95, 0.8, -0.06), Vector3(0.1, 1.6, 0.62))


## One aim box for the whole grid instead of a collider per placeholder board:
## the old per-board boxes covered 2 m of empty air and swallowed the ray before
## it reached a keg. This one sits BEHIND the keg faces (keg front is z +0.15
## rack-local), so aiming at a keg still hits the keg, and the gap between the
## kegs resolves to the rack. It follows the grid when the T tuner moves it.
var _aim: CollisionShape3D


func _build_aim_collider() -> void:
	if _kegs.is_empty():
		return
	_aim = CollisionShape3D.new()
	_aim.name = "AimBox"
	_aim.shape = BoxShape3D.new()
	add_child(_aim)
	_update_aim()


func _update_aim() -> void:
	if _aim == null:
		return
	var per := maxi(1, per_row)
	var rows := int(ceil(float(_kegs.size()) / float(per)))
	var w: float = float(per - 1) * slot_step + 0.34
	var h: float = float(rows - 1) * row_step + 0.38
	(_aim.shape as BoxShape3D).size = Vector3(w, h, 0.26)
	var local := Vector3(float(per - 1) * 0.5 * slot_step,
		shelf_y - 0.02 + h * 0.5, -0.12)
	_aim.position = row_offset + Basis(Vector3.UP, row_yaw) * local
	_aim.rotation.y = row_yaw


## Placeholder for scenes that did not author one, so the stack never hangs on
## nothing. An authored `MugShelf` node is used instead of this.
func _build_shelf() -> Node3D:
	var n := Node3D.new()
	n.name = "MugShelf"
	n.position = Vector3(0, mug_y, 0.02)
	add_child(n)
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.7, 0.06, 0.4)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.3, 0.2, 0.12)
	mat.roughness = 1.0
	mi.material_override = mat
	mi.position = Vector3(0, -0.03, 0)
	n.add_child(mi)
	return n


func _shelf_local() -> Vector3:
	return mug_shelf.global_position - global_position


func _board(pos: Vector3, size: Vector3) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.24, 0.15, 0.08)
	mat.roughness = 1.0
	mi.material_override = mat
	mi.position = pos
	_wood.add_child(mi)


func _build_mugs() -> void:
	var at := _shelf_local()
	if not ResourceLoader.exists(MUG_MODEL):
		var stub := BoxMesh.new()
		stub.size = Vector3(0.1, MUG_VM_H, 0.1)
		for i in 3:
			var mi := MeshInstance3D.new()
			mi.mesh = stub
			var mat := StandardMaterial3D.new()
			mat.albedo_color = Color(0.62, 0.66, 0.7)
			mi.material_override = mat
			mi.position = at + Vector3((i - 1) * 0.16, MUG_VM_H * 0.5, 0)
			add_child(mi)
			_mug_stack.append(mi)
		return
	var scene: PackedScene = load(MUG_MODEL)
	if scene == null:
		return
	for i in 3:
		var holder := Node3D.new()
		add_child(holder)
		_mug_stack.append(holder)
		# the holder owns the spot on the shelf; PropFit then drops the model's
		# bottom onto that spot (setting position after the fit would undo it)
		holder.global_position = mug_shelf.global_position + Vector3((i - 1) * 0.17, 0, 0)
		holder.rotate_y(i * 0.7)
		var m := scene.instantiate() as Node3D
		if m == null:
			continue
		holder.add_child(m)
		PropFit.fit(m, holder, MUG_VM_H, true)


# ---------- slots ----------

func free_slot() -> Node:
	for k in _kegs:
		if int(k.servings_left) <= 0:
			return k
	return null


## The free slot the crosshair is actually on: the player's last aim point is
## mapped onto the rack-local grid, then the nearest free slot wins. Without a
## player (tests, scripts) the first free slot keeps working as before.
func aimed_slot(player: Node) -> Node:
	var free := []
	for k in _kegs:
		if int(k.servings_left) <= 0:
			free.append(k)
	if free.is_empty():
		return null
	var aim: Variant = player.get("_aim_point") if player != null else null
	if aim == null or not (aim is Vector3) or aim == Vector3.ZERO:
		return free[0]
	# world -> rack-local, where the keg positions already live
	var lp: Vector3 = global_transform.affine_inverse() * (aim as Vector3)
	var best: Node = null
	var best_d := INF
	for k in free:
		var d := Vector2(lp.x - k.position.x, lp.y - k.position.y).length()
		if d < best_d:
			best_d = d
			best = k
	return best


func placed_kegs() -> Array:
	var out := []
	for k in _kegs:
		if int(k.servings_left) > 0:
			out.append(k)
	return out


func servings() -> int:
	var n := 0
	for k in _kegs:
		n += int(k.servings_left)
	return n


## Cheat/test: put a filled keg straight onto the rack.
func cheat_place(s: String, q: float, n: int = 0) -> bool:
	var k := free_slot()
	if k == null:
		return false
	k.fill(s, q, n)
	return true


## Is there a mug tray in the level? Then it, not this shelf, holds the mugs.
func tray_present() -> bool:
	return is_inside_tree() and get_tree().get_first_node_in_group("mug_tray") != null


func _sync_mug_stack() -> void:
	var show := not tray_present()
	for m in _mug_stack:
		if is_instance_valid(m):
			m.visible = show


func get_prompt() -> String:
	match GameState.carry:
		"keg":
			if free_slot() == null:
				return "Стеллаж занят — сними кег пустыми руками (E)"
			return "Поставить кег туда, куда целишься (E)  ·  %d круж." % GameState.carry_amount
		"mug":
			return "Кружка в руках — наведи на кег с краном"
		"beer_mug":
			return "Кружка полна — неси гостю к кассе (E)"
		"":
			if tray_present():
				return "Чистые кружки — на подносе у кассы  ·  кегов: %d/%d  ·  T — ряд кегов" \
					% [placed_kegs().size(), slots]
			return "Взять кружку (E)  ·  кегов: %d/%d  ·  T — ряд кегов" \
				% [placed_kegs().size(), slots]
		_:
			return "Руки заняты (G — положить)"


## T on the focused rack opens/closes the live row tuner (the player forwards
## R/F/H/T to the aimed thing); the movement keys afterwards come straight here,
## so looking away does not cut the mode short.
func key_action(k: int) -> bool:
	if k != KEY_T:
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
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_T:
			tune_end(true)
			get_viewport().set_input_as_handled()
			return
		if tune_key(event.keycode, event.shift_pressed):
			get_viewport().set_input_as_handled()


func interact(_player: Node) -> void:
	if GameState.busy:
		return
	match GameState.carry:
		"keg":
			var k := aimed_slot(_player)
			if k == null:
				GameState.say("Стеллаж полон — разлей кег или сними его пустыми руками (E).")
				return
			var s := GameState.carry_style
			var q := GameState.carry_quality
			var n := GameState.carry_amount
			GameState.clear_carry()
			k.fill(s, q, n)
			GameState.say("Кег на стеллаже: %s, %d круж. Бери кружку." \
				% [GameData.product_name(s), k.servings_left])
		"":
			if tray_present():
				_sync_mug_stack()
				GameState.say("Чистые кружки — на подносе у кассы. Использованные со столов неси туда же.")
				return
			GameState.set_carry("mug", "", 0.0, 1)
			GameState.say("Кружка в руке. Поднеси её к кегу под краном.")
		"mug":
			GameState.say("Кружку держи в руке и наведись на сам кег.")
		"beer_mug":
			GameState.say("Кружка уже полна.")
		_:
			GameState.say("Сначала освободи руки (G).")


## --- in-game keg-row tuner (aim at the rack, press T) ------------------------
## Kegs are spawned by code, so they cannot be dragged in the editor; the row is
## tuned live instead. The first keg is the anchor: it never moves when the
## gaps change, slot_step/row_step are measured from it (sideways, up).
## Arrows slide the grid, PgUp/PgDn its depth, Shift+←/→ turns it, Shift+PgUp/PgDn
## sets the sideways gap, Shift+↑/↓ the vertical one. Enter saves to
## user://keg_rack.cfg (re-applied on every start) and prints ready-made values
## for the Inspector. Shift+Backspace deletes the file (F5 returns the scene
## values), Backspace undoes this session. The file wins over the Inspector.
## Any other prop spawned by code can grow the same three hooks (key_action +
## tune_begin + tune_key) and be tuned while aimed at.
const TUNE_FILE := "user://keg_rack.cfg"

var _tune_on := false
var _tune_layer: CanvasLayer
var _tune_panel: PanelContainer
var _tune_label: Label
var _tune_before := {"off": Vector3.ZERO, "yaw": 0.0, "step": 0.36, "row_step": 0.34}


func _load_tune() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(TUNE_FILE) != OK:
		return   # the shipped exports are already the tuned, anchored values
	row_offset = cfg.get_value("row", "offset", row_offset)
	row_yaw = float(cfg.get_value("row", "yaw", row_yaw))
	slot_step = float(cfg.get_value("row", "step", slot_step))
	row_step = float(cfg.get_value("row", "row_step", row_step))
	if int(cfg.get_value("row", "anchor", 0)) >= 2:
		return
	# Older files centred a row ON row_offset. The tuner now pins the first
	# keg instead, so shift the origin left by half a row: every keg — and the
	# tuned look — stays exactly where it was.
	var half := float(maxi(1, per_row) - 1) * 0.5
	row_offset -= Basis(Vector3.UP, row_yaw) * Vector3(half * slot_step, 0.0, 0.0)


func _save_tune() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("row", "offset", row_offset)
	cfg.set_value("row", "yaw", row_yaw)
	cfg.set_value("row", "step", slot_step)
	cfg.set_value("row", "row_step", row_step)
	cfg.set_value("row", "anchor", 2)
	cfg.save(TUNE_FILE)
	print("keg row: row_offset = Vector3(%.3f, %.3f, %.3f), row_yaw = %.3f, slot_step = %.3f, row_step = %.3f" % [
		row_offset.x, row_offset.y, row_offset.z, row_yaw, slot_step, row_step])


func tune_begin() -> bool:
	_tune_on = true
	_tune_before = {"off": row_offset, "yaw": row_yaw, "step": slot_step, "row_step": row_step}
	_build_tune_panel()
	_tune_panel.visible = true
	_refresh_tune_panel()
	GameState.say("Ряд кегов: стрелки и PgUp/PgDn двигают, T — сохранить и выйти.")
	return true


func tune_end(save: bool) -> void:
	if save:
		_save_tune()
	_tune_on = false
	if _tune_panel != null:
		_tune_panel.visible = false


func tune_key(k: int, shift: bool) -> bool:
	var step := 0.05 if shift else 0.01
	var spacing := 0.01 if shift else 0.005
	var turn := 0.10 if shift else 0.02
	match k:
		KEY_ENTER, KEY_KP_ENTER:
			_save_tune()
			GameState.say("Ряд кегов сохранён (%s)." % ProjectSettings.globalize_path(TUNE_FILE))
			return true
		KEY_BACKSPACE:
			if shift:
				DirAccess.remove_absolute(ProjectSettings.globalize_path(TUNE_FILE))
				GameState.say("Файл ряда кегов удалён — F5 вернёт значения из сцены.")
			else:
				row_offset = _tune_before["off"]
				row_yaw = _tune_before["yaw"]
				slot_step = _tune_before["step"]
				row_step = _tune_before["row_step"]
				_place_kegs()
				_update_aim()
				_refresh_tune_panel()
			return true
	match k:
		KEY_LEFT:
			if shift:
				row_yaw += turn
			else:
				row_offset.x -= step
		KEY_RIGHT:
			if shift:
				row_yaw -= turn
			else:
				row_offset.x += step
		KEY_UP:
			if shift:
				row_step += spacing
			else:
				row_offset.y += step
		KEY_DOWN:
			if shift:
				row_step -= spacing
			else:
				row_offset.y -= step
		KEY_PAGEUP:
			if shift:
				slot_step += spacing
			else:
				row_offset.z -= step
		KEY_PAGEDOWN:
			if shift:
				slot_step -= spacing
			else:
				row_offset.z += step
		_:
			return false
	slot_step = maxf(0.2, slot_step)
	row_step = maxf(0.15, row_step)
	_place_kegs()
	_update_aim()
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
	_tune_label.text = "СЕТКА КЕГОВ 4×3\n1-й кег   x %.2f   y %.2f   z %.2f\nповорот %d°   вбок до 2-го %.2f   вверх %.2f\n\nСтрелки — сдвиг 1-го кега x/y · PgUp/PgDn — глубина\nShift+←/→ — поворот · Shift+PgUp/PgDn — вбок (0.01 м)\nShift+↑/↓ — вверх (0.01 м)\n1-й кег стоит на месте, остальные расходятся от него\nEnter — сохранить · Shift+Backspace — удалить файл\nBackspace — откатить · T — выход (сохраняет)" % [
		row_offset.x, row_offset.y, row_offset.z,
		int(rad_to_deg(row_yaw)), slot_step, row_step]
	var vp := _tune_panel.get_viewport_rect().size
	var box := _tune_panel.get_combined_minimum_size()
	_tune_panel.position = Vector2(16.0, vp.y - box.y - 16.0)
