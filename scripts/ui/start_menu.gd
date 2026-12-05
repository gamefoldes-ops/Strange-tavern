extends Node
## Start menu: the hand-painted tavern (assets/ui/menu_bg.png) with the three
## wooden buttons drawn for it — Играть, Продолжить, Выйти — and the volume
## sliders. Music and one-shots come from the sound lane's Sfx autoload; this
## file only asks for tracks and bus levels.
##
## Two ways in:
##  - as the project's main scene at launch: Продолжить is inert (no run yet);
##  - as an overlay over a paused level (`overlay = true`, opened by Выйти in the
##    pause menu): the run is still alive underneath, so Продолжить goes back to
##    it, and Играть throws it away for a fresh one.

const MenuArt := preload("res://scripts/ui/menu_art.gd")
const AudioSettings := preload("res://scripts/ui/audio_settings.gd")
const GAME_SCENE := "res://scenes/main.tscn"
## Играть opens the story first (Сюжет.docx «Начало»); it hands over to the level.
const INTRO_SCENE := "res://scenes/cutscenes/intro.tscn"
const FADE_IN := 0.6
const FADE_OUT := 0.4
const DRIFT := 1.05          # the painting slowly breathes between 1.0 and this
const DRIFT_SECONDS := 14.0
const LOGO_FADE := 0.5
const STUDIO_HOLD := 1.2
const GAME_HOLD := 1.7

## Set by the pause menu before the node enters the tree.
var overlay := false

var _root: Control
var _bg: TextureRect
var _col: VBoxContainer
var _fade: ColorRect
var _continue_btn: TextureButton
var _leaving := false
var _splash: CanvasLayer
var _splash_root: Control
var _splash_tw: Tween
var _splash_on := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS   # works over a paused level too
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	AudioSettings.apply_saved()
	_music("menu")
	var layer := CanvasLayer.new()
	layer.layer = 30
	add_child(layer)
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(_root)
	_build_background()
	_build_column()
	_fade = MenuArt.fader(_root, 1.0)
	# the logo reel belongs to a cold launch only: over a paused level it would
	# replay the intro every time Esc opens the menu
	if overlay:
		_intro()
	else:
		_build_splash()


func _build_background() -> void:
	var under := ColorRect.new()
	under.color = Color(0.05, 0.05, 0.09)
	under.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(under)
	_bg = TextureRect.new()
	_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_bg.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST   # pixel art stays crisp
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if ResourceLoader.exists(MenuArt.BG):
		_bg.texture = load(MenuArt.BG)
	_root.add_child(_bg)
	_bg.resized.connect(func() -> void: _bg.pivot_offset = _bg.size * 0.5)
	# a soft shade down the left edge so the buttons read over the bushes
	var shade := TextureRect.new()
	var grad := Gradient.new()
	grad.set_color(0, Color(0, 0, 0, 0.55))
	grad.set_color(1, Color(0, 0, 0, 0.0))
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.fill_from = Vector2(0, 0)
	gt.fill_to = Vector2(1, 0)
	shade.texture = gt
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.anchor_bottom = 1.0
	shade.offset_right = 460
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(shade)


func _build_column() -> void:
	_col = VBoxContainer.new()
	_col.anchor_top = 0.5
	_col.anchor_bottom = 0.5
	_col.offset_left = 60
	_col.grow_vertical = Control.GROW_DIRECTION_BOTH
	_col.add_theme_constant_override("separation", 12)
	_root.add_child(_col)

	var logo := TextureRect.new()
	logo.texture = MenuArt.cropped(MenuArt.GAME_LOGO)
	logo.ignore_texture_size = true
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lw := 320.0
	var lh := lw
	if logo.texture != null and logo.texture.get_width() > 0:
		lh = lw * float(logo.texture.get_height()) / float(logo.texture.get_width())
	logo.custom_minimum_size = Vector2(lw, lh)
	logo.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_col.add_child(logo)
	_col.add_child(_spacer(4))

	_col.add_child(MenuArt.art_button(MenuArt.BTN_PLAY, "Play", _play))
	_continue_btn = MenuArt.art_button(MenuArt.BTN_CONTINUE, "Continue",
		_continue if overlay else Callable())
	_col.add_child(_continue_btn)
	_col.add_child(MenuArt.art_button(MenuArt.BTN_EXIT, "Exit", _quit))
	_col.add_child(_spacer(8))
	_col.add_child(MenuArt.volume_block(self))


func _spacer(h: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


## The cold-boot reel: studio logo, then the game logo, both on a dark sheet
## over the still-black menu. Space or any mouse click skips the rest.
func _build_splash() -> void:
	_splash_on = true
	# the menu underneath must not take clicks meant for the skip
	_root.visible = false
	_splash = CanvasLayer.new()
	_splash.layer = 40
	add_child(_splash)
	_splash_root = Control.new()
	_splash_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_splash_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_splash.add_child(_splash_root)
	var bg := ColorRect.new()
	bg.color = Color(0.02, 0.02, 0.035)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_splash_root.add_child(bg)
	var studio := _logo(MenuArt.STUDIO_LOGO)
	var game := _logo(MenuArt.GAME_LOGO)
	studio.modulate.a = 0.0
	game.modulate.a = 0.0
	studio.scale = Vector2(0.96, 0.96)
	_splash_tw = create_tween()
	_splash_tw.tween_interval(0.2)
	_splash_tw.tween_property(studio, "modulate:a", 1.0, LOGO_FADE)
	_splash_tw.parallel().tween_property(studio, "scale", Vector2.ONE, LOGO_FADE * 1.8) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_splash_tw.tween_interval(STUDIO_HOLD)
	_splash_tw.tween_property(studio, "modulate:a", 0.0, 0.35)
	_splash_tw.tween_property(game, "modulate:a", 1.0, LOGO_FADE)
	_splash_tw.tween_interval(GAME_HOLD)
	_splash_tw.tween_callback(_end_splash)


## A logo that keeps its aspect inside a box covering the middle of the screen.
func _logo(path: String) -> TextureRect:
	var tr := TextureRect.new()
	tr.texture = MenuArt.cropped(path)
	tr.ignore_texture_size = true
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.anchor_left = 0.16
	tr.anchor_top = 0.18
	tr.anchor_right = 0.84
	tr.anchor_bottom = 0.82
	tr.offset_left = 0.0
	tr.offset_top = 0.0
	tr.offset_right = 0.0
	tr.offset_bottom = 0.0
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_splash_root.add_child(tr)
	tr.resized.connect(func() -> void: tr.pivot_offset = tr.size * 0.5)
	return tr


func _end_splash() -> void:
	if not _splash_on:
		return
	_splash_on = false
	if _splash_tw != null and _splash_tw.is_valid():
		_splash_tw.kill()
	var tw := create_tween()
	tw.tween_property(_splash_root, "modulate:a", 0.0, 0.3)
	tw.tween_callback(func() -> void:
		_splash.queue_free()
		_root.visible = true
		_intro())


## Fade up from black, slide the column in, start the slow drift of the painting.
func _intro() -> void:
	var secs := FADE_IN * (0.5 if overlay else 1.0)
	var tw := create_tween()
	tw.tween_property(_fade, "color:a", 0.0, secs)
	_col.modulate.a = 0.0
	var home := _col.offset_left
	_col.offset_left = home - 50.0
	var slide := create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	slide.tween_interval(secs * 0.4)
	slide.tween_property(_col, "offset_left", home, 0.5)
	slide.parallel().tween_property(_col, "modulate:a", 1.0, 0.5)
	var drift := create_tween().set_loops().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	drift.tween_property(_bg, "scale", Vector2(DRIFT, DRIFT), DRIFT_SECONDS * 0.5)
	drift.tween_property(_bg, "scale", Vector2.ONE, DRIFT_SECONDS * 0.5)


func _unhandled_input(event: InputEvent) -> void:
	if _splash_on:
		var skip := false
		if event is InputEventKey and event.pressed and not event.echo \
				and event.keycode == KEY_SPACE:
			skip = true
		elif event is InputEventMouseButton and event.pressed:
			skip = true
		if skip:
			get_viewport().set_input_as_handled()
			_end_splash()
			return
	if overlay and event is InputEventKey and event.pressed and not event.echo \
			and event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_continue()


## A fresh run: money, bag and recipes reset, guests on, then the opening
## cutscene, which loads the level when it ends or is skipped.
func _play() -> void:
	if _leaving:
		return
	_leaving = true
	# hand the mix to the level track before the scene swap; the sound autoload
	# only auto-starts "ingame" when nobody has requested a track yet
	_music("ingame")
	var tw := create_tween()
	tw.tween_property(_fade, "color:a", 1.0, FADE_OUT)
	tw.tween_callback(func() -> void:
		get_tree().paused = false
		GameState.new_run()
		# tests load the level directly and keep this off, so random arrivals
		# never disturb them; F1 can still switch it off in a run
		GameState.customers_enabled = true
		var first := INTRO_SCENE if ResourceLoader.exists(INTRO_SCENE) else GAME_SCENE
		get_tree().change_scene_to_file(first)
		if overlay:
			queue_free())


## Back to the paused run underneath (overlay only).
func _continue() -> void:
	if not overlay or _leaving:
		return
	_leaving = true
	_music("ingame")
	var tw := create_tween()
	tw.tween_property(_root, "modulate:a", 0.0, 0.25)
	tw.tween_callback(func() -> void:
		get_tree().call_group("pause_menu", "resume_from_menu")
		queue_free())


func _quit() -> void:
	if _leaving:
		return
	_leaving = true
	var tw := create_tween()
	tw.tween_property(_fade, "color:a", 1.0, FADE_OUT * 0.75)
	tw.tween_callback(func() -> void: get_tree().quit())


## Music goes through the sound lane's crossfading API, never our own player.
func _music(id: String) -> void:
	var sfx := get_node_or_null("/root/Sfx")
	if sfx != null and sfx.has_method("play_music"):
		sfx.play_music(id)
