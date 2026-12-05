extends CanvasLayer
## The overlay every story cutscene draws on: letterbox bars, KCD-style subtitles
## (speaker in gold over the line, in the shared dialog window), a black fader,
## centred cards (logos, «Конец», credits) and the skip hint.
##
## Skipping: Space, Esc or Enter. `skipped` flips, every wait() returns within a
## frame and the running script bails out at its next `if cs.skipped` check, so
## the owner can apply the outcome and tear the scene down cleanly. While the
## layer lives it swallows every key, so F1, Esc-pause, E… never reach the game.

signal skip_requested

const DialogStyle := preload("res://scripts/ui/dialog_style.gd")
const MenuArt := preload("res://scripts/ui/menu_art.gd")
const NAME_COLOR := Color(1.0, 0.84, 0.36)
const BAR := 0.1          # letterbox bar, fraction of the screen height
const SUB_EDGE := 18.0    # subtitle gap above the bottom bar, px

var skipped := false
var can_skip := true

var _root: Control
var _top: ColorRect
var _bottom: ColorRect
var _sub: PanelContainer
var _name: Label
var _text: Label
var _fade: ColorRect
var _tint: ColorRect
var _card_box: CenterContainer
var _hint: PanelContainer
var _tweens: Array[Tween] = []
var _faint_tw: Tween


func _ready() -> void:
	layer = 60
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP   # clicks never reach the level
	add_child(_root)

	_tint = ColorRect.new()
	_tint.set_anchors_preset(Control.PRESET_FULL_RECT)
	_tint.color = Color(0.6, 0.0, 0.0, 0.0)
	_tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_tint)

	_top = _bar(true)
	_bottom = _bar(false)

	_sub = PanelContainer.new()
	_sub.add_theme_stylebox_override("panel", DialogStyle.box())
	_sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sub.anchor_left = 0.5
	_sub.anchor_right = 0.5
	_sub.anchor_top = 1.0 - BAR
	_sub.anchor_bottom = 1.0 - BAR
	_sub.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_sub.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_sub.offset_bottom = -SUB_EDGE
	_root.add_child(_sub)
	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override("separation", 2)
	_sub.add_child(col)
	_name = Label.new()
	_name.add_theme_font_size_override("font_size", DialogStyle.FONT)
	_name.add_theme_color_override("font_color", NAME_COLOR)
	col.add_child(_name)
	_text = Label.new()
	_text.add_theme_font_size_override("font_size", DialogStyle.FONT + 2)
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_text)
	_sub.visible = false

	_card_box = CenterContainer.new()
	_card_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	_card_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_card_box)

	_fade = MenuArt.fader(_root, 0.0)

	var hint := Label.new()
	hint.text = str(GameData.cutscenes.get("skip_hint", "Пробел / Esc — пропустить"))
	hint.add_theme_font_size_override("font_size", DialogStyle.FONT - 1)
	hint.add_theme_color_override("font_color", Color(1, 1, 1, 0.8))
	_hint = DialogStyle.wrap(hint)
	_hint.anchor_left = 1.0
	_hint.anchor_right = 1.0
	_hint.anchor_top = 1.0
	_hint.anchor_bottom = 1.0
	_hint.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hint.offset_right = -14.0
	_hint.offset_bottom = -10.0
	_root.add_child(_hint)


func _bar(top: bool) -> ColorRect:
	var r := ColorRect.new()
	r.color = Color.BLACK
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.anchor_right = 1.0
	if top:
		r.anchor_bottom = BAR
	else:
		r.anchor_top = 1.0 - BAR
		r.anchor_bottom = 1.0
	_root.add_child(r)
	return r


func _input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	get_viewport().set_input_as_handled()
	if not event.pressed or event.echo:
		return
	if event.keycode in [KEY_SPACE, KEY_ESCAPE, KEY_ENTER, KEY_KP_ENTER]:
		skip()


func skip() -> void:
	if skipped or not can_skip:
		return
	skipped = true
	for tw in _tweens:
		if tw != null and tw.is_valid():
			tw.kill()
	_tweens.clear()
	_sub.visible = false
	skip_requested.emit()


func tween() -> Tween:
	var tw := create_tween()
	_tweens.append(tw)
	return tw


## Game time, so tests can run a cutscene at Engine.time_scale > 1. Returns at
## once (next frame) when the cutscene is skipped.
func wait(secs: float) -> void:
	var t := 0.0
	while t < secs and not skipped:
		await get_tree().process_frame
		t += get_process_delta_time()


## One subtitle. `who` is a key of "names" in data/cutscenes.json or a literal.
## Reading time grows with the line unless `secs` is given.
func say(who: String, text: String, secs := -1.0) -> void:
	if skipped:
		return
	show_line(who, text)
	if secs < 0.0:
		secs = clampf(1.4 + text.length() * 0.055, 2.2, 6.5)
	await wait(secs)
	hide_line()
	await wait(0.15)


## A line straight from data/cutscenes.json: entry = [speaker_key, text].
func say_entry(entry: Variant, secs := -1.0) -> void:
	if entry is Array and entry.size() >= 2:
		await say(str(entry[0]), str(entry[1]), secs)


func show_line(who: String, text: String) -> void:
	var names: Dictionary = GameData.cutscenes.get("names", {})
	_name.text = str(names.get(who, who))
	_name.visible = _name.text != ""
	_text.text = text
	var w := clampf(text.length() * 8.5, 160.0, 560.0)
	_text.custom_minimum_size = Vector2(w, 0.0)
	_sub.visible = true
	# an autowrapped label measures itself one frame late: shrink-wrap the window
	# now and again once the label knows its width, or it stays sky-high
	_fit_sub()
	_fit_sub.call_deferred()
	get_tree().process_frame.connect(_fit_sub, CONNECT_ONE_SHOT)


func _fit_sub() -> void:
	if is_instance_valid(_text):
		_text.size = Vector2(_text.custom_minimum_size.x, 0.0)
	if is_instance_valid(_sub):
		# pinned by hand above the bottom bar, centred: a container that once grew
		# tall keeps its old top edge after reset_size()
		var ms := _sub.get_combined_minimum_size()
		_sub.offset_left = -ms.x * 0.5
		_sub.offset_right = ms.x * 0.5
		_sub.offset_bottom = -SUB_EDGE
		_sub.offset_top = -SUB_EDGE - ms.y


## A line heard through ringing ears: the subtitle fades in and out of reach.
func faint(on: bool) -> void:
	if _faint_tw != null and _faint_tw.is_valid():
		_faint_tw.kill()
	_sub.modulate.a = 1.0
	if not on:
		return
	_sub.modulate.a = 0.45
	_faint_tw = create_tween().set_loops()
	_faint_tw.tween_property(_sub, "modulate:a", 0.75, 0.45).set_trans(Tween.TRANS_SINE)
	_faint_tw.tween_property(_sub, "modulate:a", 0.3, 0.6).set_trans(Tween.TRANS_SINE)


func hide_line() -> void:
	_sub.visible = false


func subtitle_text() -> String:
	return _text.text if _sub.visible else ""


func subtitle_panel() -> PanelContainer:
	return _sub


func set_black(a: float) -> void:
	_fade.color.a = a


func black() -> float:
	return _fade.color.a


func fade(to_alpha: float, secs: float) -> void:
	if skipped:
		return
	var tw := tween()
	tw.tween_property(_fade, "color:a", to_alpha, maxf(0.01, secs))
	await wait(secs)


## Red wash over the picture (a blow lands): flashes to `peak`, settles to `rest`.
func flash_red(peak: float, rest: float, secs: float) -> void:
	_tint.color.a = peak
	var tw := tween()
	tw.tween_property(_tint, "color:a", rest, maxf(0.01, secs))


func letterbox(on: bool) -> void:
	_top.visible = on
	_bottom.visible = on


func show_hint(on: bool) -> void:
	_hint.visible = on


## A centred card: a logo picture or a line of text in the dialog window.
## Fades in, holds, fades out. Returns at once when skipped.
func card(texture_path: String, text: String, hold: float, width := 520.0) -> void:
	if skipped:
		return
	# cards roll on black: the fader was drawn after this box, so a card left
	# behind it was simply invisible — «Конец» and the credits never showed
	_card_box.move_to_front()
	var node: Control
	if texture_path != "":
		var tr := TextureRect.new()
		tr.texture = MenuArt.cropped(texture_path)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		var h := width * 0.5
		if tr.texture != null and tr.texture.get_width() > 0:
			h = width * float(tr.texture.get_height()) / float(tr.texture.get_width())
		tr.custom_minimum_size = Vector2(width, h)
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		node = tr
	else:
		var l := Label.new()
		l.text = text
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_font_size_override("font_size", DialogStyle.FONT + 3)
		node = DialogStyle.wrap(l)
	node.name = "Card"
	node.modulate.a = 0.0
	_card_box.add_child(node)
	var tw := tween()
	tw.tween_property(node, "modulate:a", 1.0, 0.6)
	await wait(0.6 + hold)
	if not skipped:
		var out := tween()
		out.tween_property(node, "modulate:a", 0.0, 0.5)
		await wait(0.55)
	node.queue_free()


## «Конец» and the credit cards from data/cutscenes.json, on black.
func credits() -> void:
	var cr: Dictionary = GameData.cutscenes.get("credits", {})
	set_black(1.0)
	letterbox(false)
	hide_line()
	await wait(0.8)
	await card("", str(cr.get("end_title", "Конец")), 2.0)
	await card(MenuArt.GAME_LOGO, "", 2.2, 420.0)
	await card(MenuArt.STUDIO_LOGO, "", 1.8, 300.0)
	for line in cr.get("lines", []):
		await card("", str(line), 2.0)
	await wait(0.4)
