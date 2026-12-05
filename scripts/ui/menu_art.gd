extends RefCounted
## Shared pieces for the start menu and the pause menu: the hand-drawn wooden
## buttons (assets/ui/btn_*.png) and the two volume sliders.
## The button PNGs carry a wide transparent margin, so each one is cropped to the
## pixels actually drawn before it is shown; the files themselves stay untouched.
## Plain script (no class_name): callers preload it.

const AudioSettings := preload("res://scripts/ui/audio_settings.gd")
const DialogStyle := preload("res://scripts/ui/dialog_style.gd")

const BG := "res://assets/ui/menu_bg.png"
const BTN_PLAY := "res://assets/ui/btn_play.png"
const BTN_CONTINUE := "res://assets/ui/btn_continue.png"
const BTN_EXIT := "res://assets/ui/btn_exit.png"
const BTN_SOUND_ON := "res://assets/ui/sound_on.png"
const BTN_SOUND_OFF := "res://assets/ui/sound_off.png"
const STUDIO_LOGO := "res://assets/icons/MURBULGamesLogo.png"
const GAME_LOGO := "res://assets/ui/game_logo.png"

const BTN_H := 66.0          # on-screen height of a wooden button, px
const SOUND_H := 56.0        # the round sound on/off token
const HOVER_SCALE := 1.07
const PRESS_SCALE := 0.94
const HOVER_TINT := Color(1.12, 1.08, 1.0)
const DISABLED_TINT := Color(0.5, 0.5, 0.5, 0.75)

static var _crops := {}


## The drawn part of a button picture, as a texture of its own.
static func cropped(path: String) -> Texture2D:
	if _crops.has(path):
		return _crops[path]
	if not ResourceLoader.exists(path):
		return null
	var tex: Texture2D = load(path)
	var out: Texture2D = tex
	var img := tex.get_image() if tex != null else null
	if img != null:
		var used := img.get_used_rect()
		if used.size.x > 0 and used.size.y > 0:
			var at := AtlasTexture.new()
			at.atlas = tex
			at.region = Rect2(used)
			out = at
	_crops[path] = out
	return out


## A wooden button: grows a little and warms up under the mouse, squishes when
## pressed. `cb` empty = shown dimmed and inert.
static func art_button(path: String, node_name: String, cb := Callable(),
		height := BTN_H) -> TextureButton:
	var b := TextureButton.new()
	b.name = node_name
	var tex := cropped(path)
	b.texture_normal = tex
	b.ignore_texture_size = true
	b.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	var w := height * 3.0
	if tex != null and tex.get_height() > 0:
		w = height * float(tex.get_width()) / float(tex.get_height())
	b.custom_minimum_size = Vector2(w, height)
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	b.focus_mode = Control.FOCUS_NONE
	b.resized.connect(func() -> void: b.pivot_offset = b.size * 0.5)
	if cb.is_null():
		b.disabled = true
		b.modulate = DISABLED_TINT
		b.mouse_default_cursor_shape = Control.CURSOR_ARROW
		return b
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.pressed.connect(cb)
	b.mouse_entered.connect(func() -> void: _pose(b, HOVER_SCALE, HOVER_TINT, 0.12))
	b.mouse_exited.connect(func() -> void: _pose(b, 1.0, Color.WHITE, 0.15))
	b.button_down.connect(func() -> void: _pose(b, PRESS_SCALE, HOVER_TINT, 0.06))
	b.button_up.connect(func() -> void:
		var over := b.get_global_rect().has_point(b.get_global_mouse_position())
		_pose(b, HOVER_SCALE if over else 1.0, HOVER_TINT if over else Color.WHITE, 0.1))
	return b


## Switch a button between live and inert after it was built.
static func set_live(b: TextureButton, live: bool) -> void:
	b.disabled = not live
	b.modulate = Color.WHITE if live else DISABLED_TINT
	b.scale = Vector2.ONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if live else Control.CURSOR_ARROW


static func _pose(b: TextureButton, s: float, tint: Color, secs: float) -> void:
	if b.disabled or not b.is_inside_tree():
		return
	var tw := b.create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(b, "scale", Vector2(s, s), secs)
	tw.tween_property(b, "modulate", tint, secs)


## The sound switch: waves = audible, crossed speaker = both buses muted.
## State is shared by the start menu and the pause menu via settings.cfg.
static func sound_toggle() -> TextureButton:
	var b := TextureButton.new()
	b.name = "SoundToggle"
	b.ignore_texture_size = true
	b.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	b.custom_minimum_size = Vector2(SOUND_H, SOUND_H)
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.resized.connect(func() -> void: b.pivot_offset = b.size * 0.5)
	sync_sound(b)
	b.pressed.connect(func() -> void:
		AudioSettings.set_muted(not AudioSettings.is_muted())
		sync_sound(b))
	b.mouse_entered.connect(func() -> void: _pose(b, HOVER_SCALE, HOVER_TINT, 0.12))
	b.mouse_exited.connect(func() -> void: _pose(b, 1.0, Color.WHITE, 0.15))
	b.button_down.connect(func() -> void: _pose(b, PRESS_SCALE, HOVER_TINT, 0.06))
	b.button_up.connect(func() -> void:
		var over := b.get_global_rect().has_point(b.get_global_mouse_position())
		_pose(b, HOVER_SCALE if over else 1.0, HOVER_TINT if over else Color.WHITE, 0.1))
	return b


static func sync_sound(b: TextureButton) -> void:
	b.texture_normal = cropped(BTN_SOUND_OFF if AudioSettings.is_muted() else BTN_SOUND_ON)


## Music and SFX sliders in one dialog window. `host` looks the sound autoload up
## by path, so a half-edited Sfx script can never break a menu.
static func volume_block(host: Node) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", DialogStyle.box())
	panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	# The round switch sits LEFT of the sliders: a row above them would push the
	# block past the bottom of a 648-high menu.
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	panel.add_child(row)
	var toggle := sound_toggle()
	row.add_child(toggle)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(box)
	box.add_child(_volume_row(host, "Музыка", "music", false, toggle))
	box.add_child(_volume_row(host, "Звуки (SFX)", "sfx", true, toggle))
	return panel


static func _volume_row(host: Node, caption: String, key: String, audible: bool,
		toggle: TextureButton) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var lab := Label.new()
	lab.text = caption
	lab.custom_minimum_size = Vector2(110, 0)
	lab.add_theme_font_size_override("font_size", DialogStyle.FONT)
	row.add_child(lab)
	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.05
	slider.value = AudioSettings.get_volume(key)
	slider.custom_minimum_size = Vector2(150, 0)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.focus_mode = Control.FOCUS_NONE
	row.add_child(slider)
	var pct := Label.new()
	pct.custom_minimum_size = Vector2(44, 0)
	pct.add_theme_font_size_override("font_size", DialogStyle.FONT)
	pct.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(pct)
	var show := func(v: float) -> void:
		pct.text = "%d%%" % int(roundf(v * 100.0))
	show.call(slider.value)
	slider.value_changed.connect(func(v: float) -> void:
		show.call(v)
		if AudioSettings.is_muted():
			# turning a knob means you want to hear it — release the global mute
			AudioSettings.set_muted(false)
			sync_sound(toggle)
		AudioSettings.set_volume(key, v))
	if audible:
		# let the ear check the knob: a short one-shot at the new volume
		slider.drag_ended.connect(func(_changed: bool) -> void:
			var sfx := host.get_node_or_null("/root/Sfx")
			if sfx != null and sfx.has_method("play"):
				sfx.play("shelf", Vector3.ZERO))
	return row


## A black sheet over everything, for fading between screens.
static func fader(parent: Node, start_alpha: float) -> ColorRect:
	var f := ColorRect.new()
	f.color = Color(0, 0, 0, start_alpha)
	f.set_anchors_preset(Control.PRESET_FULL_RECT)
	f.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(f)
	return f
