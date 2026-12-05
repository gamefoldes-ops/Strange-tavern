extends RefCounted
## One look for every bit of floating text: a small dark window with a thin gold
## rim sits behind it, so speech and timers read as dialogue, not loose letters.
## Plain script (no class_name) because the project is run without an editor
## scan; callers preload it.

const BG := Color(0.05, 0.04, 0.07, 0.84)
const RIM := Color(0.86, 0.78, 0.58, 0.65)
const FONT := 13


static func box() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = BG
	sb.border_color = RIM
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 9
	sb.content_margin_right = 9
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	return sb


static func wrap(label: Label) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", box())
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(label)
	return panel


static var _tex_cache := {}


## The same window as a texture for 3D labels. Drawn at the exact pixel aspect
## of the text so the rim stays an even 2 px and the corners keep their radius
## instead of stretching with the quad.
static func window_tex(w: int, h: int) -> ImageTexture:
	w = maxi(8, w)
	h = maxi(8, h)
	var key := Vector2i(w, h)
	if _tex_cache.has(key):
		return _tex_cache[key]
	var r := minf(10.0, minf(w, h) * 0.5 - 1.0)
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			var p := Vector2(x + 0.5, y + 0.5) - Vector2(w, h) * 0.5
			var q := Vector2(absf(p.x), absf(p.y)) - Vector2(w, h) * 0.5 + Vector2(r, r)
			var d := Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length() \
					+ minf(maxf(q.x, q.y), 0.0) - r
			var a := clampf(0.5 - d, 0.0, 1.0)
			var col := RIM if d > -2.5 else BG
			col.a *= a
			img.set_pixel(x, y, col)
	var tex := ImageTexture.create_from_image(img)
	_tex_cache[key] = tex
	return tex
