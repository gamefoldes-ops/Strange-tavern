extends Control
## The corner inventory: a big detail plate with five slots wrapped around its
## right and bottom edges, one slot always selected.
## Nothing stacks: one owned unit is one cell, and no cell prints a caption;
## the plate beside the slots names the selected item. The wheel or 1..5 walk
## the selection. Art is by convention, not by table — drop
## res://assets/icons/<id>.png in and that cell uses it, `slot.png` is the
## frame behind every cell, and anything still without a file gets a hatched
## tile in its own colour so it looks unfinished rather than empty.

## 0 = read inventory_cells from data/alchemy.json.
@export var cells := 0
@export var cell_px := 60.0

## Which of the corner slots the plate describes. Always valid: empty slots too.
var selected := 0

const RANK := {"potion": 0, "beer": 1, "slop": 2}
## While the hands are full the bag is shut, so the plate describes the load.
## Only the sack has a purpose line for now; the rest just name themselves.
## The sack name leaves the beer style out: the plate is two slots wide.
const CARRY_NAME := {
	"malt": "Мешок солода",
}
const CARRY_USE := {
	"malt": "Для пива: отнеси к котлу и высыпь (E)",
}
const ICON_DIR := "res://assets/icons/"
const TreeScript := preload("res://scripts/ui/alchemy_tree.gd")
const GAP := 6.0
const EDGE := 10.0
const DIGITS := {KEY_1: 0, KEY_2: 1, KEY_3: 2, KEY_4: 3, KEY_5: 4}
const SEL_COLOR := Color(1.0, 0.85, 0.4, 0.95)
## Element colours for the plate: the word is printed, the bar under it is this.
const ATTR_COLORS := {
	"life": Color(0.36, 0.74, 0.3),      # ЖИВОЕ — green
	"fog": Color(0.55, 0.63, 0.74),      # ТУМАН — grey-blue
	"form": Color(0.8, 0.62, 0.3),       # ФОРМА — ochre
	"solvent": Color(0.35, 0.62, 0.88),  # РАСТВОР — blue
}

var _cells: Array = []
var _tree: CanvasLayer
var _plate: PanelContainer
var _plate_name: Label
var _plate_attrs: VBoxContainer
var _sel: Panel
var _slot: StyleBoxTexture
var _tex_cache := {}
var _ph_cache := {}


func _ready() -> void:
	add_to_group("inventory_grid")
	if cells <= 0:
		cells = maxi(1, GameData.al_i("inventory_cells", 5))
	_build()
	_tree = TreeScript.new()
	_tree.name = "AlchemyTree"
	add_child(_tree)
	GameState.item_added.connect(func(_i, _c): _refresh())
	GameState.item_removed.connect(func(_i, _c): _refresh())
	GameState.carry_changed.connect(func(_k, _s): _refresh())
	_refresh()


func _build() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var s := cell_px
	var b := s * 2.0 + GAP
	var total := s * 3.0 + GAP * 2.0
	set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	offset_left = -total - EDGE
	offset_right = -EDGE
	offset_top = -total - EDGE
	offset_bottom = -EDGE

	# The detail plate: the same frame as a slot, four times the area.
	_plate = PanelContainer.new()
	if _tex("slot") != null:
		_plate.add_theme_stylebox_override("panel", _frame(b))
	_plate.position = Vector2.ZERO
	_plate.size = Vector2(b, b)
	_plate.mouse_filter = Control.MOUSE_FILTER_STOP
	_plate.gui_input.connect(_on_plate_input)
	add_child(_plate)
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 4)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_plate.add_child(box)
	_plate_name = Label.new()
	_plate_name.add_theme_font_size_override("font_size", 12)
	_plate_name.add_theme_constant_override("outline_size", 3)
	_plate_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_plate_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_plate_name.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_plate_name)
	_plate_attrs = VBoxContainer.new()
	_plate_attrs.add_theme_constant_override("separation", 3)
	_plate_attrs.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_plate_attrs)

	# the plate is also the alchemy tree's door: it unfolds over the corner
	var tree_hint := Label.new()
	tree_hint.text = "древо алхимии · ЛКМ"
	tree_hint.add_theme_font_size_override("font_size", 9)
	tree_hint.modulate = Color(1.0, 0.85, 0.4, 0.7)
	tree_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tree_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(tree_hint)

	# Five slots counted from the bottom-left: right along the bottom row,
	# then up the plate's right side.
	var spots := [
		Vector2(0.0, b + GAP),
		Vector2(s + GAP, b + GAP),
		Vector2((s + GAP) * 2.0, b + GAP),
		Vector2(b + GAP, s + GAP),
		Vector2(b + GAP, 0.0),
	]
	var frame := _slot_style()
	for i in cells:
		var cell := _make_cell(frame)
		cell.position = spots[mini(i, spots.size() - 1)]
		cell.size = Vector2(s, s)
		add_child(cell)

	_sel = Panel.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0)
	sb.set_border_width_all(2)
	sb.border_color = SEL_COLOR
	sb.set_corner_radius_all(3)
	_sel.add_theme_stylebox_override("panel", sb)
	_sel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sel.visible = false
	_apply_selection()
	_update_plate()


func _make_cell(frame: StyleBoxTexture) -> PanelContainer:
	var cell := PanelContainer.new()
	cell.custom_minimum_size = Vector2(cell_px, cell_px)
	cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if frame != null:
		cell.add_theme_stylebox_override("panel", frame)
	var icon := TextureRect.new()
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cell.add_child(icon)
	_cells.append({"cell": cell, "icon": icon})
	return cell


func _unhandled_input(event: InputEvent) -> void:
	if GameState.ui_open:
		return
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_select(selected - 1)
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_select(selected + 1)
			get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo:
		if DIGITS.has(event.keycode):
			_select(int(DIGITS[event.keycode]))
			get_viewport().set_input_as_handled()


func _select(i: int) -> void:
	selected = posmod(i, cells)
	_apply_selection()
	_update_plate()


## The item id under the gold frame, or "" when the cell is empty. Props read
## this to know what E would put down (ingredient piles, ingredient_prop.gd).
func selected_item() -> String:
	var units := _units()
	if selected >= 0 and selected < units.size():
		return str(units[selected])
	return ""


## A click on the big plate unfolds the alchemy tree; the same click closes it.
func _on_plate_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT):
		return
	_tree.toggle()
	accept_event()


## The gold frame rides inside the selected cell (containers keep it fitted).
func _apply_selection() -> void:
	if _sel == null or _cells.is_empty():
		return
	var cell: Control = _cells[clampi(selected, 0, _cells.size() - 1)]["cell"]
	if _sel.get_parent() != null:
		_sel.get_parent().remove_child(_sel)
	cell.add_child(_sel)
	_sel.visible = true


## The plate names the selected item and, for an ingredient, lists each element
## with a colour bar under the word. Full hands win: while something blocks the
## bag, the plate says what you carry instead.
func _update_plate() -> void:
	if _plate_name == null:
		return
	for c in _plate_attrs.get_children():
		_plate_attrs.remove_child(c)
		c.queue_free()
	if GameState.carry != "":
		var nm: String = str(CARRY_NAME.get(GameState.carry, ""))
		if nm == "":
			nm = GameState.carry_label()
		_plate_name.text = nm.substr(0, 1).to_upper() + nm.substr(1)
		var why: String = str(CARRY_USE.get(GameState.carry, ""))
		if why != "":
			_plate_attrs.add_child(_why_label(why))
		return
	var units := _units()
	if selected >= units.size():
		_plate_name.text = ""
		return
	var id := str(units[selected])
	_plate_name.text = _name(id)
	for a in GameData.ingredient(id).get("attrs", []):
		_plate_attrs.add_child(_attr_row(str(a)))


## The "what is it for" line under a carried item's name.
func _why_label(text: String) -> Label:
	var lab := Label.new()
	lab.text = text
	lab.add_theme_font_size_override("font_size", 10)
	lab.add_theme_constant_override("outline_size", 2)
	lab.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lab.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lab.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lab.modulate = Color(0.86, 0.82, 0.68, 0.95)
	return lab


func _attr_row(key: String) -> VBoxContainer:
	var row := VBoxContainer.new()
	row.add_theme_constant_override("separation", 0)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lab := Label.new()
	lab.text = str(GameData.ATTR_NAMES.get(key, key))
	lab.add_theme_font_size_override("font_size", 10)
	lab.add_theme_constant_override("outline_size", 2)
	lab.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lab.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(lab)
	var bar := ColorRect.new()
	bar.color = ATTR_COLORS.get(key, Color(0.72, 0.72, 0.72))
	bar.custom_minimum_size = Vector2(0, 3)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(bar)
	return row


func _refresh() -> void:
	var units := _units()
	var framed := {}
	for i in _cells.size():
		var c: Dictionary = _cells[i]
		if i >= units.size():
			c["icon"].texture = null
			c["cell"].modulate = Color(1, 1, 1, 0.5)
			continue
		var id: String = units[i]
		var art := _tex(id)
		c["icon"].texture = art if art != null else _placeholder(_color_of(id))
		# the handful in the hands left the bag: frame the first of its cells
		var in_hand := GameState.carry == "ing" and GameState.carry_style == id \
				and not framed.has(id)
		framed[id] = true
		c["cell"].modulate = Color(1, 0.85, 0.4) if in_hand else Color(1, 1, 1, 1)
	_update_plate()


## One entry per owned unit, in display order, cut off at the cell count.
func _units() -> Array:
	var out: Array = []
	for id in _sorted_ids():
		var n: int = mini(int(GameState.inventory.get(id, 0)), cells - out.size())
		for k in n:
			out.append(id)
		if out.size() >= cells:
			break
	return out


func _sorted_ids() -> Array:
	var ids: Array = GameState.inventory.keys()
	ids.sort_custom(func(a, b):
		var ra := _rank(a)
		var rb := _rank(b)
		if ra != rb:
			return ra < rb
		return _short(str(a)) < _short(str(b)))
	var out := []
	for id in ids:
		if int(GameState.inventory.get(id, 0)) > 0:
			out.append(str(id))
	return out


func _rank(id: String) -> int:
	var rec := GameData.recipe_by_id(id)
	if not rec.is_empty():
		return int(RANK.get(str(rec.get("type", "beer")), 3))
	if not GameData.ingredient(id).is_empty():
		return 4
	return 5


# ---------- art ----------

func _slot_style() -> StyleBoxTexture:
	if _slot == null:
		_slot = _frame(cell_px)
	return _slot


## A frame measured for a control `for_px` wide, so the plate keeps the same
## proportions as the 60px slots instead of a razor-thin border.
func _frame(for_px: float) -> StyleBoxTexture:
	var tex := _tex("slot")
	if tex == null:
		return null
	var sb := StyleBoxTexture.new()
	sb.texture = tex
	var m := for_px * 0.14
	sb.content_margin_left = m
	sb.content_margin_right = m
	sb.content_margin_top = m
	sb.content_margin_bottom = m
	sb.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_STRETCH
	sb.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_STRETCH
	return sb


func _tex(name: String) -> Texture2D:
	if _tex_cache.has(name):
		return _tex_cache[name]
	var path := ICON_DIR + name + ".png"
	var t: Texture2D = load(path) if FileAccess.file_exists(path) else null
	_tex_cache[name] = t
	return t


## Hatched swatch for an item that has no icon file yet.
func _placeholder(c: Color) -> Texture2D:
	var key := c.to_html()
	if _ph_cache.has(key):
		return _ph_cache[key]
	var n := 24
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			img.set_pixel(x, y, c * (1.0 if (x + y) % 8 < 4 else 0.5))
	var t := ImageTexture.create_from_image(img)
	_ph_cache[key] = t
	return t


## Products have no entry in ingredients.json, so pull the colour off the recipe.
func _color_of(id: String) -> Color:
	var rec := GameData.recipe_by_id(id)
	if not rec.is_empty():
		var arr: Array = rec.get("color", rec.get("target_steam_color", []))
		if arr.size() >= 3:
			return Color(arr[0], arr[1], arr[2])
		return Color(0.75, 0.55, 0.2)  # malt-ish: beer
	if id == "slop":
		return Color(0.35, 0.32, 0.24)
	return GameData.ingredient_color(id)


func _short(id: String) -> String:
	var n := _name(id)
	var cut := n.find(" ")
	if cut > 3:
		return n.substr(0, mini(6, cut))
	return n.substr(0, 6)


func _name(id: String) -> String:
	var ing := GameData.ingredient(id)
	if not ing.is_empty():
		return str(ing.get("name", id))
	var rec := GameData.recipe_by_id(id)
	if not rec.is_empty():
		return str(rec.get("name", id))
	return str(GameData.products.get(id, {}).get("name", id))
