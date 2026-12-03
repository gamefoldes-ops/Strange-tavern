extends Control
## Phase 3 mini-game: steam cycles through hues. Take it off the fire when the
## moving steam hue matches the fixed target swatch. Emits resolved(purity).

signal resolved(purity: float)

@export var speed := 0.35   # hue cycles per second
@export var tolerance := 0.30

var running := false
var t := 0.0
var target_hue := 0.5
var current_hue := 0.5


func start(target: Color) -> void:
	target_hue = target.h
	running = true
	t = 0.0
	current_hue = 0.0
	queue_redraw()


func stop() -> void:
	if not running:
		return
	running = false
	var d := absf(current_hue - target_hue)
	d = minf(d, 1.0 - d)                 # wrap-around hue distance
	var purity := clampf(1.0 - d / tolerance, 0.0, 1.0)
	resolved.emit(purity)


func _process(delta: float) -> void:
	if not running:
		return
	t += delta
	current_hue = fposmod(t * speed, 1.0)
	queue_redraw()


func _draw() -> void:
	var w := size.x
	var h := size.y
	var steam := Color.from_hsv(current_hue, 0.6, 0.9)
	draw_rect(Rect2(0, 0, w, h * 0.7), steam)                         # moving steam
	var target := Color.from_hsv(target_hue, 0.6, 0.9)
	draw_rect(Rect2(0, h * 0.75, w, h * 0.25), target)               # target swatch
	draw_rect(Rect2(0, 0, w, h), Color(0, 0, 0, 0), false, 3.0)
