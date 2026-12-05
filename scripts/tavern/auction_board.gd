extends Interactable
## Bulletin board by the counter: E opens the auction. The whole mini-game lives
## in this scene — logic in auction.gd, the window built here — so the level only
## has to instance res://scenes/tavern/auction_board.tscn and drag it where the
## board should stand.
##
## Look: the project's one dialog window (DialogStyle) scaled up — dark plate,
## thin gold rim — because every text in this game sits on a window, never bare.

const AuctionScript := preload("res://scripts/tavern/auction.gd")
const DialogStyle := preload("res://scripts/ui/dialog_style.gd")
const ICON_DIR := "res://assets/icons/"

const GOLD := Color(0.93, 0.86, 0.66)
const DIM := Color(0.69, 0.65, 0.57)
const MINE := Color(1.0, 0.85, 0.4)
const LOG_ROWS := 4

var _au = null
var _win: CanvasLayer
var _panel: PanelContainer
var _lot_no: Label
var _purse: Label
var _icon: TextureRect
var _lot_name: Label
var _lot_qty: Label
var _lot_base: Label
var _bid_line: Label
var _timer: ProgressBar
var _timer_lbl: Label
var _bid2: Button
var _bid5: Button
var _pass: Button
var _next: Button
var _result: Label
var _log_rows: Array = []
var _shown_lot := -1
var _icon_cache := {}


func _init() -> void:
	prompt_text = "Доска объявлений (E)"


func _ready() -> void:
	super._ready()
	add_to_group("auction_board")
	_build()
	_set_open(false)


func interact(_player: Node) -> void:
	if _win.visible:
		return
	_au = AuctionScript.new()
	_au.start()
	_shown_lot = -1
	_set_open(true)
	_refresh()


func _process(delta: float) -> void:
	if _au == null or not _win.visible:
		return
	if _au.phase == "bid":
		_au.advance(delta)
	_refresh()


func _unhandled_input(event: InputEvent) -> void:
	if not _win.visible:
		return
	if event is InputEventKey and event.pressed and not event.echo \
			and event.keycode == KEY_ESCAPE:
		_set_open(false)
		get_viewport().set_input_as_handled()


# ---------- window ----------

func _build() -> void:
	_win = CanvasLayer.new()
	_win.layer = 15
	_win.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_win)

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.45)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_win.add_child(dim)

	_panel = PanelContainer.new()
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	_panel.custom_minimum_size = Vector2(620, 0)
	_panel.add_theme_stylebox_override("panel", _window_style())
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_win.add_child(_panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	_panel.add_child(box)

	var head := HBoxContainer.new()
	box.add_child(head)
	var title := Label.new()
	title.text = "ДОСКА ОБЪЯВЛЕНИЙ"
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var esc := Label.new()
	esc.text = "Esc — уйти"
	esc.add_theme_font_size_override("font_size", 13)
	esc.add_theme_color_override("font_color", DIM)
	esc.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	head.add_child(esc)

	box.add_child(HSeparator.new())

	var sub := HBoxContainer.new()
	box.add_child(sub)
	_lot_no = Label.new()
	_lot_no.add_theme_font_size_override("font_size", 14)
	_lot_no.add_theme_color_override("font_color", DIM)
	_lot_no.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sub.add_child(_lot_no)
	_purse = Label.new()
	_purse.add_theme_font_size_override("font_size", 14)
	_purse.add_theme_color_override("font_color", GOLD)
	sub.add_child(_purse)

	var card := HBoxContainer.new()
	card.add_theme_constant_override("separation", 14)
	box.add_child(card)
	_icon = TextureRect.new()
	_icon.custom_minimum_size = Vector2(72, 72)
	_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	card.add_child(_icon)
	var mid := VBoxContainer.new()
	mid.add_theme_constant_override("separation", 2)
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_child(mid)
	_lot_name = Label.new()
	_lot_name.add_theme_font_size_override("font_size", 22)
	mid.add_child(_lot_name)
	_lot_qty = Label.new()
	_lot_qty.add_theme_font_size_override("font_size", 14)
	_lot_qty.add_theme_color_override("font_color", DIM)
	mid.add_child(_lot_qty)
	_lot_base = Label.new()
	_lot_base.add_theme_font_size_override("font_size", 13)
	_lot_base.add_theme_color_override("font_color", DIM)
	mid.add_child(_lot_base)

	_bid_line = Label.new()
	_bid_line.add_theme_font_size_override("font_size", 19)
	box.add_child(_bid_line)

	_timer = ProgressBar.new()
	_timer.show_percentage = false
	_timer.custom_minimum_size = Vector2(0, 8)
	_timer.add_theme_stylebox_override("background", _bar_style(Color(0.16, 0.13, 0.1, 0.9)))
	_timer.add_theme_stylebox_override("fill", _bar_style(GOLD))
	box.add_child(_timer)
	_timer_lbl = Label.new()
	_timer_lbl.add_theme_font_size_override("font_size", 12)
	_timer_lbl.add_theme_color_override("font_color", DIM)
	box.add_child(_timer_lbl)

	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 10)
	box.add_child(btns)
	_bid2 = _button(btns, "Перебить +%d" % GameData.au_i("bid_step", 2), _on_bid.bind(false))
	_bid5 = _button(btns, "Перебить +%d" % GameData.au_i("jump_step", 5), _on_bid.bind(true))
	_pass = _button(btns, "Пас", _on_pass)
	_next = _button(btns, "Дальше", _on_next)

	_result = Label.new()
	_result.add_theme_font_size_override("font_size", 16)
	_result.add_theme_color_override("font_color", GOLD)
	_result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_result.visible = false
	box.add_child(_result)

	box.add_child(HSeparator.new())
	var log_box := VBoxContainer.new()
	log_box.add_theme_constant_override("separation", 1)
	box.add_child(log_box)
	for i in LOG_ROWS:
		var l := Label.new()
		l.add_theme_font_size_override("font_size", 12)
		l.add_theme_color_override("font_color", DIM)
		l.visible = false
		log_box.add_child(l)
		_log_rows.append(l)

	# the panel is centred on its own content, so it survives any window size
	var s := _panel.get_combined_minimum_size()
	_panel.offset_left = -s.x * 0.5
	_panel.offset_top = -s.y * 0.5
	_panel.offset_right = s.x * 0.5
	_panel.offset_bottom = s.y * 0.5


func _button(parent: Node, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 34)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size", 15)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _window_style() -> StyleBoxFlat:
	var sb := DialogStyle.box().duplicate() as StyleBoxFlat
	if sb == null:
		sb = StyleBoxFlat.new()
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 22
	sb.content_margin_right = 22
	sb.content_margin_top = 16
	sb.content_margin_bottom = 18
	return sb


func _bar_style(c: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = c
	sb.set_corner_radius_all(2)
	return sb


# ---------- state -> labels ----------

func _refresh() -> void:
	if _au == null:
		return
	_lot_no.text = "АУКЦИОН · ЛОТ %d ИЗ %d" % [_au.idx + 1, _au.lots.size()]
	_purse.text = "В кошеле: %d" % GameState.money
	if _shown_lot != _au.idx:
		_shown_lot = _au.idx
		_lot_name.text = str(_au.lot.get("name", "Лот"))
		_lot_qty.text = "в лоте: %d шт." % int(_au.lot.get("qty", 1))
		_lot_base.text = "стартовая цена: %d пинт" % int(_au.lot.get("base", 1))
		_icon.texture = _icon_for(str(_au.lot.get("item", "")))

	match _au.holder:
		"you":
			_bid_line.text = "Сейчас %d — держите вы" % _au.bid
			_bid_line.add_theme_color_override("font_color", MINE)
		"":
			_bid_line.text = "Сейчас %d — ставок пока нет" % _au.bid
			_bid_line.add_theme_color_override("font_color", GOLD)
		_:
			_bid_line.text = "Сейчас %d — держит %s" % [_au.bid, _au.holder]
			_bid_line.add_theme_color_override("font_color", GOLD)

	_timer.max_value = maxf(0.1, _au.t_total)
	_timer.value = float(_au.t_left)
	_timer_lbl.text = ("торг идёт: %.1f с" % _au.t_left) if _au.phase == "bid" \
			else "молоток опущен"

	var live: bool = _au.phase == "bid"
	var step := GameData.au_i("bid_step", 2)
	var jump := GameData.au_i("jump_step", 5)
	_bid2.visible = live
	_bid5.visible = live
	_pass.visible = live
	_next.visible = not live
	_bid2.disabled = GameState.money < _au.bid + step
	_bid5.disabled = GameState.money < _au.bid + jump
	_pass.disabled = _au.holder == "you"
	_next.text = "Закрыть" if _au.phase == "done" else "Дальше"
	_result.visible = _au.result != ""
	_result.text = str(_au.result)

	var n: int = _au.log_lines.size()
	for i in _log_rows.size():
		var l: Label = _log_rows[i]
		var src := n - _log_rows.size() + i
		l.visible = src >= 0 and src < n
		if l.visible:
			l.text = str(_au.log_lines[src])


func _on_bid(jump: bool) -> void:
	if _au == null:
		return
	if _au.player_bid(jump) == "poor":
		GameState.say("Не хватает пинт — в кошеле %d." % GameState.money)
	_refresh()


func _on_pass() -> void:
	if _au != null:
		_au.pass_lot()
		_refresh()


func _on_next() -> void:
	if _au == null:
		return
	if _au.phase == "done":
		var text: String = _au.summary()
		_set_open(false)
		GameState.say(text)
		return
	_au.next_lot()
	_refresh()


func _set_open(v: bool) -> void:
	_win.visible = v
	GameState.ui_open = v
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if v else Input.MOUSE_MODE_CAPTURED


# ---------- art ----------

func _icon_for(id: String) -> Texture2D:
	if _icon_cache.has(id):
		return _icon_cache[id]
	var path := ICON_DIR + id + ".png"
	var t: Texture2D = load(path) if FileAccess.file_exists(path) else null
	if t == null:
		t = _placeholder(id)
	_icon_cache[id] = t
	return t


## Same hatched swatch the bag uses for an item that has no icon file yet.
func _placeholder(id: String) -> Texture2D:
	var c := Color(0.72, 0.6, 0.38)
	if not GameData.ingredient(id).is_empty():
		c = GameData.ingredient_color(id)
	var n := 32
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			img.set_pixel(x, y, c * (1.0 if (x + y) % 8 < 4 else 0.55))
	return ImageTexture.create_from_image(img)
