extends CanvasLayer
## Сценарный пролог первой смены. Окно в левом нижнем углу ведёт игрока по
## цепочке: кухня (зона BeerStation) -> варка -> скип брожения -> кеги ->
## скриптовый гость -> касса -> вечерняя доска аукциона. Шаги засчитываются по
## живому состоянию мира (что в руках, состояние котла/бочки/стеллажа, кошелёк,
## открытая доска), а не по сигналам в чужих сценах. Пока пролог идёт,
## случайные гости выключены: клиент у кассы вызывается скриптом на шаге с
## кружкой, а после финала обычный поток включается обратно.
## Шаги и тексты — data/tutorial.json; id шага и есть проверка в _cond().
## O сворачивает/возвращает окно.

const DialogStyle := preload("res://scripts/ui/dialog_style.gd")
const TICK := 0.25
const BODY_W := 330.0
const DONE_HIDE := 6.0
## Зеркало enum S из beer_kettle.gd и beer_barrel.gd — только чтение состояния.
const K_STIR := 2
const K_MASHED := 3
const K_BOILING1 := 4
const K_BOILING2 := 6
const K_DRAIN := 7
const B_NEEDS_YEAST := 1
const B_FERMENTING := 2
const B_READY := 3
const SKIP_RADIUS := 3.5

var _steps: Array = []
var _done_text := ""
var _margin := 2.0
var _skip_hours := 2
var _step := 0
var _done := false
var _started := false
var _open := true
var _entry_money := 0
var _t := 0.0
var _done_left := 0.0
var _zone_ready := false
var _zone := AABB()
var _col: VBoxContainer
var _head: Label
var _body: Label
var _keys: Label

# Tutorial spotlight: the object the current step needs pulses with a soft gold
# wash so "куда идти" is answered by the world itself, not only by the text.
var _hl_mat: StandardMaterial3D = null
var _hl_meshes: Array = []
var _hl_key := ""
var _hl_t := 0.0


func _ready() -> void:
	layer = 7
	process_mode = Node.PROCESS_MODE_PAUSABLE
	var data: Variant = GameData.tutorial
	if data is Dictionary:
		_steps = data.get("steps", [])
		_done_text = str(data.get("done_text", ""))
		_margin = float(data.get("kitchen_margin", 2.0))
		_skip_hours = int(data.get("ferment_skip_hours", 2))
	_entry_money = GameState.money
	_build()
	_refresh()


func _build() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# top-right corner is the teaching spot (bottom-left belongs to the debug meter)
	_col = VBoxContainer.new()
	_col.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_col.offset_left = -16.0
	_col.offset_right = -16.0
	_col.offset_top = 12.0
	_col.offset_bottom = 12.0
	_col.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_col.grow_vertical = Control.GROW_DIRECTION_END
	_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_col)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", DialogStyle.box())
	panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_col.add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(box)

	_head = Label.new()
	_head.add_theme_font_size_override("font_size", 11)
	_head.modulate = Color(1.0, 0.9, 0.65)
	_head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_head)

	_body = Label.new()
	_body.add_theme_font_size_override("font_size", DialogStyle.FONT)
	_body.custom_minimum_size = Vector2(BODY_W, 0)
	_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_body)

	# the key legend: what every global button does, kept under the step text
	_keys = Label.new()
	_keys.text = "WASD — ходьба\n" \
		+ "E — действие · G — положить · 1–5/колесо — слоты\n" \
		+ "L — крышка котла · B — древо зелий · O — свернуть\n" \
		+ "N — расписание · Esc — пауза"
	_keys.add_theme_font_size_override("font_size", 10)
	_keys.modulate = Color(0.82, 0.88, 1.0, 0.7)
	_keys.custom_minimum_size = Vector2(BODY_W, 0)
	_keys.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_keys.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_keys)


func _process(delta: float) -> void:
	if GameState.tutorial_requested and not _started:
		_started = true
		GameState.customers_enabled = false
	var live := GameState.tutorial_requested and not GameState.ui_open
	if _done and _open and _done_left > 0.0:
		_done_left -= delta
		if _done_left <= 0.0:
			_open = false
	_col.visible = live and _open
	# The auction board itself sets ui_open: that one step must still be watched
	# while its window is up, or the prologue would never hand the run back.
	if not GameState.tutorial_requested or _done:
		_clear_hl()
		return
	if GameState.ui_open and _current_id() != "auction":
		_clear_hl()
		return
	_update_hl(delta)
	_t -= delta
	if _t > 0.0:
		return
	_t = TICK
	_advance()
	var cid := _current_id()
	if cid == "mug" or cid == "serve":
		_ensure_guest()


func _advance() -> void:
	while _step < _steps.size():
		var sd: Dictionary = _steps[_step]
		if not _cond(str(sd.get("id", ""))):
			break
		_step += 1
		_entry_money = GameState.money
		if _step >= _steps.size():
			_finish()
	_refresh()


func _finish() -> void:
	_done = true
	_done_left = DONE_HIDE
	_clear_hl()
	GameState.customers_enabled = true
	GameState.say("Обучение пройдено.")


func _refresh() -> void:
	if _done:
		_head.text = "ОБУЧЕНИЕ · ГОТОВО"
		_body.text = _done_text
	elif _steps.is_empty():
		_head.text = "ОБУЧЕНИЕ"
		_body.text = ""
	else:
		_head.text = "ОБУЧЕНИЕ  %d/%d" % [_step + 1, _steps.size()]
		_body.text = str((_steps[_step] as Dictionary).get("text", ""))


func _current_id() -> String:
	if _done or _step >= _steps.size():
		return ""
	return str((_steps[_step] as Dictionary).get("id", ""))


func _unhandled_input(event: InputEvent) -> void:
	if not GameState.tutorial_requested or GameState.ui_open:
		return
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var key: int = event.physical_keycode if event.physical_keycode != 0 else event.keycode
	if key == KEY_O:
		_open = not _open
		get_viewport().set_input_as_handled()
	elif key == KEY_E and _current_id() == "ferment":
		if _skip_ferment():
			get_viewport().set_input_as_handled()


# ---------- step conditions ----------

func _cond(id: String) -> bool:
	match id:
		"arrive":
			return _in_kitchen()
		"bucket":
			return GameState.carry == "bucket" or GameState.carry == "water"
		"water":
			return GameState.carry == "water" or _knum("_water_added") > 0
		"charge":
			return _kstate() >= K_STIR
		"stir":
			return _kstate() >= K_MASHED
		"fire":
			return _kbool("_lit") or _kstate() >= K_BOILING1
		"foam":
			return _kstate() == K_BOILING2 or _kstate() == K_DRAIN
		"boil2":
			# The second boil keeps running after the foam is off: the "take the
			# wort" step only appears once the pot is actually ready to drain.
			return _kstate() < 0 or _kstate() >= K_DRAIN
		"drain":
			return GameState.carry == "wort" or _barrel_fills() > 0
		"barrel":
			return _barrel_fills() > 0 or _barrel_state() >= B_NEEDS_YEAST
		"yeast":
			return _barrel_state() >= B_FERMENTING
		"ferment":
			return _barrel_state() >= B_READY
		"keg":
			return GameState.carry == "keg" or _rack_servings() > 0
		"mug":
			return GameState.carry == "beer_mug"
		"serve":
			return GameState.money > _entry_money
		"potion":
			return not GameState.known_recipes.is_empty()
		"auction":
			return _auction_seen()
	return false


# ---------- kitchen zone ----------

func _player() -> Node:
	return get_tree().get_first_node_in_group("player")


func _station() -> Node:
	var cs := get_tree().current_scene
	return cs.get_node_or_null("BeerStation") if cs != null else null


## Kitchen = the beer station's own bounds plus a margin, so dragging the room in
## the editor moves the gate with it. No player or no station means there is no
## level geometry to gate on (tests), and the step passes.
func _in_kitchen() -> bool:
	var p := _player()
	var st := _station()
	if p == null or st == null or not (p is Node3D):
		return true
	if not _zone_ready:
		_zone = _station_bounds(st)
		_zone_ready = true
	if _zone.size == Vector3.ZERO:
		return true
	return _zone.grow(_margin).has_point((p as Node3D).global_position)


func _station_bounds(st: Node) -> AABB:
	var out := AABB()
	var has := false
	for mi in st.find_children("*", "MeshInstance3D", true, false):
		var a := _world_aabb(mi as MeshInstance3D)
		out = a if not has else out.merge(a)
		has = true
	if has:
		return out
	if st is Node3D:
		return AABB((st as Node3D).global_position, Vector3.ONE * 2.0)
	return AABB()


func _world_aabb(mi: MeshInstance3D) -> AABB:
	var a := mi.get_aabb()
	var gt := mi.global_transform
	var out := AABB(gt * a.position, Vector3.ZERO)
	for i in 8:
		out = out.expand(gt * a.get_endpoint(i))
	return out


# ---------- ferment skip ----------

## E at the cask while the ferment step runs skips the wait (two in-game hours).
## The barrel's own physics turns the near-zero timer into READY next frame.
func _skip_ferment() -> bool:
	var b := _barrel_to_skip()
	if b == null:
		return false
	b.set("ferment_left", 0.0)
	GameState.say("Прошло %d ч: брожение закончено." % _skip_hours)
	return true


func _barrel_to_skip() -> Node:
	var p := _player()
	if p != null:
		var f: Variant = p.get("_focus")
		if f is Node and (f as Node).is_in_group("ferment_barrels"):
			return f as Node
	var best: Node = null
	var best_d := INF
	for b in get_tree().get_nodes_in_group("ferment_barrels"):
		var v: Variant = b.get("state")
		if v == null or int(v) != B_FERMENTING:
			continue
		if best == null:
			best = b
		if p is Node3D and b is Node3D:
			var d := (b as Node3D).global_position.distance_to((p as Node3D).global_position)
			if d < best_d and d <= SKIP_RADIUS:
				best_d = d
				best = b
	return best


# ---------- scripted guest ----------

## The prologue replaces random arrivals with one called guest at the mug step;
## if he loses patience before being served, another walks in.
func _ensure_guest() -> void:
	for c in get_tree().get_nodes_in_group("customers"):
		if c.has_method("in_queue") and bool(c.call("in_queue")):
			return
	var s := get_tree().get_first_node_in_group("spawner")
	if s != null and s.has_method("spawn_one"):
		s.call("spawn_one", true)


# ---------- world probes ----------

func _auction_seen() -> bool:
	for b in get_tree().get_nodes_in_group("auction_board"):
		var w: Variant = b.get("_win")
		if w is CanvasLayer and (w as CanvasLayer).visible:
			return true
	return false


func _kettle() -> Node:
	return get_tree().get_first_node_in_group("beer_kettle")


func _kval(key: String) -> Variant:
	var k := _kettle()
	return k.get(key) if k != null else null


func _kstate() -> int:
	var v: Variant = _kval("state")
	return int(v) if v != null else -1


func _knum(key: String) -> int:
	var v: Variant = _kval(key)
	return int(v) if v != null else 0


func _kbool(key: String) -> bool:
	var v: Variant = _kval(key)
	return bool(v) if v != null else false


func _barrel_state() -> int:
	var best := -1
	for b in get_tree().get_nodes_in_group("ferment_barrels"):
		var v: Variant = b.get("state")
		if v != null:
			best = maxi(best, int(v))
	return best


func _barrel_fills() -> int:
	var most := 0
	for b in get_tree().get_nodes_in_group("ferment_barrels"):
		var v: Variant = b.get("_fills_done")
		if v != null:
			most = maxi(most, int(v))
	return most


func _rack_servings() -> int:
	var rack := get_tree().get_first_node_in_group("keg_rack")
	if rack != null and rack.has_method("servings"):
		return int(rack.call("servings"))
	return 0


# ---------- step spotlight ----------

## Which world objects the current step wants. Groups keep this list free of
## node paths: the station, the well, the sacks and the racks can be moved or
## re-authored in the level without touching the prologue.
func _targets(id: String) -> Array:
	match id:
		"bucket", "water":
			return _group_nodes("well")
		"charge":
			return _charge_targets()
		"stir":
			return _group_nodes("beer_kettle") + _group_nodes("tool_shelf")
		"fire":
			return _group_nodes("beer_kettle") + _group_nodes("wood_pile")
		"foam":
			# the wort is already boiling: the ladle is the next move, the pot stays dark
			return _group_nodes("tool_shelf")
		"boil2":
			# nothing to do but wait — no gold on a boiling pot
			return []
		"drain":
			return _drain_targets()
		"barrel":
			return _group_nodes("ferment_barrels")
		"yeast":
			return _group_nodes("yeast_bin") + _group_nodes("ferment_barrels")
		"ferment":
			return _group_nodes("ferment_barrels")
		"keg":
			return _group_nodes("ferment_barrels") + _group_nodes("keg_rack")
		"mug":
			return _group_nodes("mug_tray") + _group_nodes("keg_rack")
		"serve":
			return _group_nodes("register") + _waiting_guests()
		"potion":
			return _group_nodes("alchemy_table") + _group_nodes("alchemy_pot") \
				+ _group_nodes("alchemy_props")
		"auction":
			return _group_nodes("auction_board")
	return []


func _group_nodes(g: String) -> Array:
	return get_tree().get_nodes_in_group(g) if is_inside_tree() else []


## Charging starts at the well, not at the pot: with empty hands the step asks
## for the bucket first (take it, fill it), and the kettle only glows once there
## is water or malt to carry over. Missing sacks glow while the malt is out.
func _charge_targets() -> Array:
	var carry := GameState.carry
	if carry == "water" or carry == "malt":
		return _group_nodes("beer_kettle")
	var out: Array = []
	if _knum("_water_added") < int(GameData.bp("water_per_kettle", 3.0)):
		out += _group_nodes("well")
	if not _kbool("_malt_added"):
		out += _group_nodes("malt_sack")
	return out if not out.is_empty() else _group_nodes("beer_kettle")


## The drain needs the empty bucket back in hand; the kettle is only the goal
## once you actually carry it.
func _drain_targets() -> Array:
	if GameState.carry == "bucket":
		return _group_nodes("beer_kettle")
	return _group_nodes("well")


func _waiting_guests() -> Array:
	var out := []
	for c in get_tree().get_nodes_in_group("customers"):
		if c.has_method("is_waiting") and bool(c.call("is_waiting")):
			out.append(c)
	return out


## Rebuild the spotlight when the step changes or, for the charge/drain rungs,
## when the hands change: taking the bucket has to move the gold from the well
## to the pot. The gold pulse itself runs every frame on the shared overlay
## material, which also re-asserts it over the aim wash the crosshair may have
## cleared this frame.
func _update_hl(delta: float) -> void:
	_hl_t += delta
	var id := _current_id()
	var key := id + "|" + GameState.carry
	if id == "charge":
		key += "|%d|%s" % [_knum("_water_added"), _kbool("_malt_added")]
	if key != _hl_key:
		_hl_key = key
		_set_targets(_targets(id))
	if _hl_meshes.is_empty():
		return
	_ensure_hl_mat()
	var pulse := 0.5 + 0.5 * sin(_hl_t * 3.5)
	_hl_mat.albedo_color = Color(1.0, 0.82, 0.30, 0.08 + 0.10 * pulse)
	for mi in _hl_meshes:
		if is_instance_valid(mi):
			(mi as MeshInstance3D).material_overlay = _hl_mat


func _set_targets(nodes: Array) -> void:
	_clear_hl()
	for n in nodes:
		if n is Node:
			_collect_meshes(n, _hl_meshes)


func _clear_hl() -> void:
	for mi in _hl_meshes:
		if is_instance_valid(mi) and (mi as MeshInstance3D).material_overlay == _hl_mat:
			(mi as MeshInstance3D).material_overlay = null
	_hl_meshes.clear()


func _collect_meshes(n: Node, out: Array) -> void:
	if n is MeshInstance3D:
		out.append(n)
	for c in n.get_children():
		_collect_meshes(c, out)


func _ensure_hl_mat() -> void:
	if _hl_mat != null:
		return
	_hl_mat = StandardMaterial3D.new()
	_hl_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_hl_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_hl_mat.albedo_color = Color(1.0, 0.82, 0.30, 0.14)
	_hl_mat.render_priority = 2
	_hl_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
