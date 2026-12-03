extends Control
## Phase 2 mini-game: keep the boiling bubble inside the drifting green zone.
## Hold Space / left mouse to blow (push bubble up), release to let it fall.
## Emits finished(score) where score = fraction of time spent in the zone.

signal finished(score: float)

@export var duration := 6.0
@export var zone_half := 0.14          # half-width of the target band (0..1)
@export var accel := 2.6

var running := false
var t := 0.0
var bubble := 0.5                       # 0 = bottom, 1 = top
var vel := 0.0
var time_in := 0.0
var zone_center := 0.5


func start() -> void:
	running = true
	t = 0.0
	bubble = 0.5
	vel = 0.0
	time_in = 0.0
	zone_center = 0.5
	queue_redraw()


func _process(delta: float) -> void:
	if not running:
		return
	t += delta
	zone_center = 0.5 + 0.32 * sin(t * 1.7)

	var pushing := Input.is_key_pressed(KEY_SPACE) or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	vel += (accel if pushing else -accel) * delta
	vel = clampf(vel * 0.98, -1.6, 1.6)
	bubble = clampf(bubble + vel * delta, 0.0, 1.0)

	if absf(bubble - zone_center) <= zone_half:
		time_in += delta

	queue_redraw()
	if t >= duration:
		running = false
		finished.emit(clampf(time_in / duration, 0.0, 1.0))


func _draw() -> void:
	var w := size.x
	var h := size.y
	draw_rect(Rect2(0, 0, w, h), Color(0.12, 0.1, 0.08))
	var zc := h * (1.0 - zone_center)
	var zh := h * zone_half
	draw_rect(Rect2(0, zc - zh, w, zh * 2.0), Color(0.2, 0.6, 0.25, 0.55))
	var by := h * (1.0 - bubble)
	draw_circle(Vector2(w * 0.5, by), min(w, h) * 0.12, Color(0.95, 0.72, 0.3))
	draw_rect(Rect2(0, 0, w, h), Color(0, 0, 0, 0), false, 3.0)
