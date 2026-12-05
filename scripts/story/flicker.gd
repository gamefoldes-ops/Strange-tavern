extends OmniLight3D
## A torch or candle flame: the light breathes and jitters around its energy.

var base := 1.5
var _t := 0.0
var _next := 0.0
var _target := 1.0


func _ready() -> void:
	base = light_energy
	_t = randf() * 10.0


func _process(delta: float) -> void:
	_t += delta
	_next -= delta
	if _next <= 0.0:
		_next = randf_range(0.06, 0.16)
		_target = randf_range(0.78, 1.08)
	var k := lerpf(light_energy / maxf(base, 0.001), _target, minf(1.0, delta * 14.0))
	light_energy = base * k * (1.0 + sin(_t * 2.3) * 0.04)
