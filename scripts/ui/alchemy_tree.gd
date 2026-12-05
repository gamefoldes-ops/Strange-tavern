extends CanvasLayer
## Древо алхимии, как талант-дерево: в центре — вода (основа любого варева),
## от неё расходятся шесть корней-ингредиентов, на каждом висят кружки зелий,
## куда он входит. Клик по кружку показывает состав и цену справа. Открывается
## по B, клику по большой плашке инвентаря или кнопкой в чит-панели — та
## открывает древо «ростом»: узлы и ветки распускаются по одному.
## Всё берётся из data/recipes.json и data/ingredients.json.

const DialogStyle := preload("res://scripts/ui/dialog_style.gd")
const ICON_DIR := "res://assets/icons/"
const FADE := 0.15
const GROW_STEP := 0.16
const ROMAN := ["I", "II", "III"]
const HUB_D := 92.0
const ING_D := 44.0
const POT_D := 34.0
const ING_W := 84.0
const WATER := Color(0.45, 0.7, 0.95, 0.7)
const GOLD := Color(1.0, 0.85, 0.4, 0.95)
const RIM := Color(0.06, 0.05, 0.05, 0.9)
const SILVER := Color(0.8, 0.78, 0.72, 0.85)
const DEFAULT_DETAIL := "Пока тут только то, что ты нашёл и сварил: новый ингредиент прорастает корнем, изученное зелье появляется кружком.\n\nВода — основа любого зелья."

var _open := false
var _growing := false
var _root: Control
var _panel: PanelContainer
var _field: Control
var _canvas: TreeLines
var _detail: Label
var _hub: Control
var _hub_circle: Control
var _steps: Array = []            # {node: Control, links: Array[int]} — рост по одному
var _links: Array = []            # {a: Control, b: Control, c: Color, w: float, rid: String, t: float}
var _sectors: Array = []          # {ing: Control, pots: Array[Control]}
var _ing_nodes := {}              # ingredient id -> кружок
var _ing_potions := {}            # ingredient id -> Array[rid]
var _potion_nodes := {}           # recipe id -> Array[кружков]
var _potion_boxes := {}           # recipe id -> Array[StyleBoxFlat]
var _selected := ""
var _growth_tw: Tween
var _last_field := Vector2.ZERO


## Ветки: линии рисуются с прогрессом t, чтобы корень «вырастал» из центра.
class TreeLines extends Control:
	var links: Array = []

	func set_links(v: Array) -> void:
		links = v
		queue_redraw()

	func _draw() -> void:
		for l in links:
			var t: float = l["t"]
			if t <= 0.0:
				continue
			var a: Vector2 = l["a"]
			draw_line(a, a.lerp(l["b"], t), l["c"], l["w"], true)


## Капля в центре: вода — главный ингредиент, у неё нет PNG.
class Drop extends Control:
	var col := Color(0.55, 0.8, 1.0, 0.95)

	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.26
		draw_circle(c + Vector2(0.0, r * 0.5), r, col)
		var pts := PackedVector2Array()
		for i in 13:
			var a := PI * float(i) / 12.0
			pts.append(c + Vector2(cos(a) * r, sin(a) * r + r * 0.5))
		pts.append(c + Vector2(0.0, -r * 1.75))
		draw_colored_polygon(pts, col)


func _ready() -> void:
	add_to_group("alchemy_tree")
	layer = 8
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	_root.visible = false
	get_viewport().size_changed.connect(_layout)


func _build() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	var veil := ColorRect.new()
	veil.color = Color(0, 0, 0, 0.5)
	veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(veil)

	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", DialogStyle.box())
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_panel)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(col)

	var head := Label.new()
	head.text = "ДРЕВО АЛХИМИИ"
	head.add_theme_font_size_override("font_size", 20)
	head.modulate = Color(1.0, 0.9, 0.65)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(head)

	var sub := Label.new()
	sub.text = "Вода в центре → корни найденных ингредиентов → изученные зелья · ЛКМ — состав · B/Esc — закрыть"
	sub.add_theme_font_size_override("font_size", 11)
	sub.modulate = Color(0.82, 0.88, 1.0, 0.75)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(sub)

	# Поле занимает ВСЮ ширину панели, чтобы вода стояла в центре окна; колонка
	# «ЗЕЛЬЕ» ложится поверх правого края, а радиус кроны держится левее неё.
	_field = Control.new()
	_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_field.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_field.clip_contents = true
	_field.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_field)

	_canvas = TreeLines.new()
	_canvas.name = "Branches"
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_field.add_child(_canvas)

	_build_nodes()
	_build_side(_field)


func _build_nodes() -> void:
	var by_ing := {}
	for rec in GameData.alchemy_recipes():
		var rid := str(rec.get("id", ""))
		for cid in rec.get("combo", []):
			var key := str(cid)
			if not by_ing.has(key):
				by_ing[key] = []
			(by_ing[key] as Array).append(rid)

	_hub = _hub_node()
	_field.add_child(_hub)
	_steps.append({"node": _hub, "links": []})

	for ing in GameData.forage_ingredients():
		var id := str(ing.get("id", ""))
		var node := _ing_node(ing)
		_field.add_child(node)
		var step := {"node": node, "links": []}
		_steps.append(step)
		var hub_link := _add_link(_hub_circle, _ing_nodes[id], WATER, 2.0, "")
		(step["links"] as Array).append(hub_link)
		var pots: Array = []
		var ids: Array = by_ing.get(id, [])
		_ing_potions[id] = ids
		var prev: Control = _ing_nodes[id]
		for rid in ids:
			var p := _potion_node(str(rid))
			_field.add_child(p)
			pots.append(p)
			var pstep := {"node": p, "links": []}
			_steps.append(pstep)
			(pstep["links"] as Array).append(
					_add_link(_ing_nodes[id], p, _recipe_color(GameData.recipe_by_id(str(rid))), 1.6, str(rid)))
			if prev != _ing_nodes[id]:
				# соседние зелья корня связаны тонкой веточкой — как в референсе
				(pstep["links"] as Array).append(
						_add_link(prev, p, _recipe_color(GameData.recipe_by_id(str(rid))), 1.0, str(rid)))
			prev = p
		_sectors.append({"ing": node, "circle": _ing_nodes[id], "pots": pots,
				"id": id, "rids": ids.duplicate()})


func _hub_node() -> Control:
	var node := Control.new()
	node.name = "WaterHub"
	node.custom_minimum_size = Vector2(100, 116)
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ring := _circle(HUB_D, Color(0.10, 0.09, 0.12, 0.95), 2, GOLD)
	ring.position = Vector2(4, 0)
	ring.mouse_filter = Control.MOUSE_FILTER_STOP
	ring.gui_input.connect(_on_hub_input)
	node.add_child(ring)
	_hub_circle = ring
	var inner := _circle(HUB_D * 0.72, Color(0.16, 0.26, 0.4, 0.55), 1,
			Color(0.5, 0.75, 1.0, 0.8))
	inner.position = Vector2(4.0 + (HUB_D - HUB_D * 0.72) * 0.5, (HUB_D - HUB_D * 0.72) * 0.5)
	ring.add_child(inner)
	var drop := Drop.new()
	drop.name = "Drop"
	drop.set_anchors_preset(Control.PRESET_FULL_RECT)
	drop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.add_child(drop)
	var lab := Label.new()
	lab.text = "Вода"
	lab.add_theme_font_size_override("font_size", 11)
	lab.add_theme_color_override("font_color", GOLD)
	lab.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lab.position = Vector2(0, HUB_D + 2)
	lab.size = Vector2(100, 18)
	lab.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.add_child(lab)
	return node


func _ing_node(ing: Dictionary) -> Control:
	var id := str(ing.get("id", ""))
	var node := Control.new()
	node.name = "Ing_" + id
	node.custom_minimum_size = Vector2(ING_W, 62)
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var circle := _circle(ING_D, Color(0.12, 0.11, 0.10, 0.92), 2, SILVER)
	circle.position = Vector2((ING_W - ING_D) * 0.5, 0)
	circle.mouse_filter = Control.MOUSE_FILTER_STOP
	circle.gui_input.connect(_on_ing_input.bind(id))
	node.add_child(circle)
	var icon := TextureRect.new()
	icon.set_anchors_preset(Control.PRESET_FULL_RECT)
	icon.offset_left = 4
	icon.offset_top = 4
	icon.offset_right = -4
	icon.offset_bottom = -4
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var art := _tex(id)
	if art != null:
		icon.texture = art
	circle.add_child(icon)
	var lab := Label.new()
	lab.text = str(ing.get("name", id))
	lab.add_theme_font_size_override("font_size", 9)
	lab.modulate = Color(1, 1, 1, 0.75)
	lab.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lab.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lab.max_lines_visible = 2
	lab.position = Vector2(0, ING_D + 2)
	lab.size = Vector2(ING_W, 16)
	lab.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.add_child(lab)
	_ing_nodes[id] = circle
	return node


func _potion_node(rid: String) -> Control:
	var rec := GameData.recipe_by_id(rid)
	var circle := _circle(POT_D, _recipe_color(rec), 1, RIM)
	circle.name = "Potion_" + rid
	circle.mouse_filter = Control.MOUSE_FILTER_STOP
	circle.gui_input.connect(_on_potion_input.bind(rid))
	var tier := Label.new()
	tier.text = ROMAN[clampi(int(rec.get("tier", 1)) - 1, 0, ROMAN.size() - 1)]
	tier.add_theme_font_size_override("font_size", 12)
	tier.add_theme_constant_override("outline_size", 3)
	tier.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	tier.set_anchors_preset(Control.PRESET_FULL_RECT)
	tier.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tier.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	tier.mouse_filter = Control.MOUSE_FILTER_IGNORE
	circle.add_child(tier)
	if not _potion_nodes.has(rid):
		_potion_nodes[rid] = []
		_potion_boxes[rid] = []
	(_potion_nodes[rid] as Array).append(circle)
	(_potion_boxes[rid] as Array).append(circle.get_theme_stylebox("panel"))
	return circle


func _build_side(host: Control) -> void:
	var side := PanelContainer.new()
	side.add_theme_stylebox_override("panel", DialogStyle.box())
	side.anchor_left = 1.0
	side.anchor_right = 1.0
	side.anchor_top = 0.0
	side.anchor_bottom = 1.0
	side.offset_left = -250.0
	side.offset_right = 0.0
	side.offset_top = 0.0
	side.offset_bottom = 0.0
	side.mouse_filter = Control.MOUSE_FILTER_IGNORE
	host.add_child(side)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	side.add_child(col)

	var t := Label.new()
	t.text = "ЗЕЛЬЕ"
	t.add_theme_font_size_override("font_size", 17)
	t.modulate = Color(1.0, 0.9, 0.65)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(t)

	_detail = Label.new()
	_detail.name = "Detail"
	_detail.add_theme_font_size_override("font_size", 12)
	_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_detail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_detail.text = DEFAULT_DETAIL
	col.add_child(_detail)


func _circle(px: float, bg: Color, rim_w: int, rim_col: Color) -> Panel:
	var p := Panel.new()
	p.custom_minimum_size = Vector2(px, px)
	p.size = Vector2(px, px)
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = rim_col
	sb.set_border_width_all(rim_w)
	sb.set_corner_radius_all(int(px * 0.5))
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


func _add_link(a: Control, b: Control, c: Color, w: float, rid: String) -> int:
	_links.append({"a": a, "b": b, "c": c, "w": w, "rid": rid, "t": 1.0})
	return _links.size() - 1


# ---------- layout ----------

func _layout() -> void:
	if _panel == null:
		return
	var vp := get_viewport().get_visible_rect().size
	var w := vp.x - 32.0
	var h := vp.y - 24.0
	_panel.offset_left = -w * 0.5
	_panel.offset_right = w * 0.5
	_panel.offset_top = -h * 0.5
	_panel.offset_bottom = h * 0.5
	call_deferred("_layout_tree")


func _layout_tree() -> void:
	if _field == null or _hub == null:
		return
	var sz := _field.size
	if sz.x < 10.0 or sz.y < 10.0:
		return
	_last_field = sz
	var c := sz * 0.5
	# Правее 250-пиксельной колонки крона не растёт, иначе кружки уйдут под неё.
	var rb := minf(sz.y * 0.5, sz.x * 0.5 - 262.0) - POT_D * 0.5 - 10.0
	rb = maxf(rb, 70.0)
	var r1 := rb * 0.46
	var r2 := rb * 0.74
	var dr := rb * 0.17
	_place(_hub, c - Vector2(50.0, HUB_D * 0.5))
	for i in _sectors.size():
		var sec: Dictionary = _sectors[i]
		var theta := -PI * 0.5 + TAU * float(i) / float(maxi(1, _sectors.size()))
		var ing_c: Vector2 = c + Vector2(cos(theta), sin(theta)) * r1
		_place(sec["ing"], ing_c - Vector2(ING_W * 0.5, ING_D * 0.5))
		var pots: Array = sec["pots"]
		var n := pots.size()
		var fan := clampf(0.16 + 0.035 * float(n), 0.16, 0.4)
		for k in n:
			var off := 0.0 if n <= 1 else lerpf(-fan, fan, float(k) / float(n - 1))
			var r := r2 + (dr if k % 2 == 1 else 0.0)
			var pt: Vector2 = c + Vector2(cos(theta + off), sin(theta + off)) * r
			_place(pots[k], pt - Vector2(POT_D, POT_D) * 0.5)
	_refresh_links()


## Каждый узел — Control с ПАНЕЛЬЮ-кружком не в нуле: ставим узел так, чтобы
## центр кружка попал в точку, и запоминаем pivot для роста из центра узла.
func _place(node: Control, at: Vector2) -> void:
	if node == null:
		return
	if node.size.x <= 0.0:
		node.size = node.custom_minimum_size
	node.position = at
	node.pivot_offset = node.size * 0.5


func _process(_dt: float) -> void:
	if _open and _field != null and _field.size != _last_field:
		_layout_tree()


func _refresh_links() -> void:
	if _canvas == null:
		return
	var inv := _canvas.get_global_transform().affine_inverse()
	var out: Array = []
	for l in _links:
		var a: Control = l["a"]
		var b: Control = l["b"]
		if not is_instance_valid(a) or not is_instance_valid(b):
			continue
		if not a.is_visible_in_tree() or not b.is_visible_in_tree():
			continue
		var sel := str(l["rid"]) != "" and str(l["rid"]) == _selected
		var c: Color = l["c"]
		c.a = 0.85 if sel else (l["c"] as Color).a
		out.append({
			"a": inv * a.get_global_rect().get_center(),
			"b": inv * b.get_global_rect().get_center(),
			"c": c,
			"w": 2.0 if sel else float(l["w"]),
			"t": float(l["t"]),
		})
	_canvas.set_links(out)


## Древо знает только то, что игрок уже видел: корень — если ингредиент хоть раз
## попадал в сумку, кружок зелья — если рецепт изучен. Забытые рецепты и
## невиданные (например, дневные) находки не рисуются вовсе.
func _refresh_visibility() -> void:
	for sec in _sectors:
		var seen := GameState.has_seen(str(sec["id"]))
		(sec["ing"] as Control).visible = seen
		var pots: Array = sec["pots"]
		var rids: Array = sec["rids"]
		for i in pots.size():
			(pots[i] as Control).visible = seen and GameState.is_recipe_known(str(rids[i]))
	_refresh_links()


# ---------- interaction ----------

func _on_hub_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT):
		return
	if _growing:
		_finish_growth()
	_detail.text = "Вода — основа любого зелья.\n\nКорни расходятся по ингредиентам, которые ты уже находил: выбирай кружки на ветках."
	get_viewport().set_input_as_handled()


func _on_ing_input(event: InputEvent, id: String) -> void:
	if not (event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT):
		return
	if _growing:
		_finish_growth()
	var ing := GameData.ingredient(id)
	var names: Array[String] = []
	for rid in _ing_potions.get(id, []):
		if GameState.is_recipe_known(str(rid)):
			names.append(str(GameData.recipe_by_id(str(rid)).get("name", rid)))
	if names.is_empty():
		_detail.text = "%s\n\nПока ни одно изученное зелье его не использует." % str(ing.get("name", id))
	else:
		_detail.text = "%s\n\nВходит в %d зелий:\n%s" % [
				str(ing.get("name", id)), names.size(), "\n".join(names)]
	_selected = ""
	_style_selection()
	get_viewport().set_input_as_handled()


func _on_potion_input(event: InputEvent, rid: String) -> void:
	if not (event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT):
		return
	if _growing:
		_finish_growth()
	_select(rid)
	get_viewport().set_input_as_handled()


func _select(rid: String) -> void:
	_selected = rid
	_style_selection()
	var rec := GameData.recipe_by_id(rid)
	if rec.is_empty():
		return
	var combo: Array[String] = []
	for cid in rec.get("combo", []):
		combo.append(str(GameData.ingredient(str(cid)).get("name", cid)))
	var lines: Array[String] = []
	lines.append(str(rec.get("name", rid)))
	lines.append("%s · %d пинт" % [
			ROMAN[clampi(int(rec.get("tier", 1)) - 1, 0, ROMAN.size() - 1)],
			int(rec.get("base_price", 0))])
	lines.append("")
	lines.append(" + ".join(combo))
	lines.append("")
	lines.append(str(rec.get("effect_text", "")))
	var target := str(rec.get("target", ""))
	if target != "":
		lines.append("")
		lines.append("Куда: " + target)
	_detail.text = "\n".join(lines)
	_refresh_links()


func _style_selection() -> void:
	for key in _potion_boxes:
		var gold := str(key) == _selected
		for sb in _potion_boxes[key]:
			(sb as StyleBoxFlat).border_color = GOLD if gold else RIM
			(sb as StyleBoxFlat).set_border_width_all(2 if gold else 1)


# ---------- growth (cheat) ----------

func is_growing() -> bool:
	return _growing


func _start_growth() -> void:
	_growing = true
	if _growth_tw != null and _growth_tw.is_valid():
		_growth_tw.kill()
	for st in _steps:
		var n: Control = st["node"]
		if not n.visible:
			continue
		n.scale = Vector2(0.05, 0.05)
		n.modulate.a = 0.0
	for l in _links:
		l["t"] = 0.0
	_refresh_links()
	_growth_tw = create_tween()
	for st in _steps:
		if not (st["node"] as Control).visible:
			continue
		_growth_tw.tween_callback(_reveal.bind(st))
		_growth_tw.tween_interval(GROW_STEP)
	_growth_tw.tween_callback(func() -> void: _growing = false)


func _reveal(st: Dictionary) -> void:
	var node: Control = st["node"]
	if not is_instance_valid(node) or not node.visible:
		return
	var tw := create_tween()
	tw.tween_property(node, "scale", Vector2.ONE, 0.22) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(node, "modulate:a", 1.0, 0.12)
	for idx in st["links"]:
		create_tween().tween_method(_set_link_t.bind(int(idx)), 0.0, 1.0, 0.22)


func _set_link_t(idx: int, t: float) -> void:
	if idx < 0 or idx >= _links.size():
		return
	_links[idx]["t"] = t
	_refresh_links()


func _finish_growth() -> void:
	_growing = false
	if _growth_tw != null and _growth_tw.is_valid():
		_growth_tw.kill()
	for st in _steps:
		var n: Control = st["node"]
		if is_instance_valid(n):
			n.scale = Vector2.ONE
			n.modulate.a = 1.0
	for l in _links:
		l["t"] = 1.0
	_refresh_links()


# ---------- open / close ----------

func is_open() -> bool:
	return _open


func toggle() -> void:
	if _open:
		close()
	else:
		open()


func open() -> void:
	_open_full(false)


## Чит-панель: древо раскрывается по одному узлу, видно, как расходятся корни.
func open_grow() -> void:
	_open_full(true)


func _open_full(grow: bool) -> void:
	if _open or (GameState.ui_open and not grow):
		return
	_open = true
	GameState.ui_open = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_selected = ""
	_style_selection()
	_detail.text = DEFAULT_DETAIL
	_layout()
	_root.visible = true
	_root.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(_root, "modulate:a", 1.0, FADE)
	await get_tree().process_frame
	await get_tree().process_frame
	if not _open:
		return
	_refresh_visibility()
	_layout_tree()
	if grow and not _growing:
		_start_growth()
	else:
		_finish_growth()


func close() -> void:
	if not _open:
		return
	_open = false
	_growing = false
	if _growth_tw != null and _growth_tw.is_valid():
		_growth_tw.kill()
	GameState.ui_open = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	var tw := create_tween()
	tw.tween_property(_root, "modulate:a", 0.0, FADE)
	tw.tween_callback(func() -> void:
		if not _open:
			_root.visible = false)


func _unhandled_input(event: InputEvent) -> void:
	if _open or GameState.ui_open:
		return
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var key: int = event.physical_keycode if event.physical_keycode != 0 else event.keycode
	if key == KEY_B:
		_open_full(false)
		get_viewport().set_input_as_handled()


## Пока древо открыто, клавиши принадлежат ему. B/Esc закрывают, а на росте
## Space (или клик по любому кружку) сразу доращивает всё дерево.
func _input(event: InputEvent) -> void:
	if not _open:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var key: int = event.physical_keycode if event.physical_keycode != 0 else event.keycode
		if key == KEY_B or key == KEY_ESCAPE:
			close()
		elif key == KEY_SPACE and _growing:
			_finish_growth()
	if event is InputEventKey:
		get_viewport().set_input_as_handled()


func _recipe_color(rec: Dictionary) -> Color:
	var arr: Array = rec.get("color", rec.get("target_steam_color", []))
	if arr.size() >= 3:
		return Color(arr[0], arr[1], arr[2])
	return Color(0.55, 0.5, 0.35)


func _tex(id: String) -> Texture2D:
	var path := ICON_DIR + id + ".png"
	return load(path) if FileAccess.file_exists(path) else null
