extends Node
## Voices the player: footsteps by walked distance, jump on liftoff and the
## same jump clip on touchdown (user: the old fall clip did not fit). Polls
## the CharacterBody3D from outside — player.gd is never edited.
## Surface is a knob in data/sounds.json (stone/grass/mud) until the level has
## real surface zones.

var _p: CharacterBody3D = null
var _was_floor := true
var _air_t := 0.0
var _walked := 0.0
var _prev_pos := Vector3.ZERO


func _ready() -> void:
	_p = get_parent() as CharacterBody3D
	if _p != null:
		_prev_pos = _p.global_position


func _physics_process(delta: float) -> void:
	if _p == null:
		return
	var floor_now := _p.is_on_floor()
	var flying := bool(_p.get("_fly"))
	if flying:
		_was_floor = floor_now
		_prev_pos = _p.global_position
		return
	if _was_floor and not floor_now and _p.velocity.y > 0.5:
		Sfx.play("jump", _p.global_position)
	if not _was_floor:
		_air_t += delta
		if floor_now and _air_t > 0.12:
			Sfx.play("jump", _p.global_position)
	else:
		_air_t = 0.0
	if floor_now:
		var d := _p.global_position - _prev_pos
		_walked += Vector2(d.x, d.z).length()
		var step_m: float = float(Sfx._cfg.get("footstep_step_m", 0.85))
		if _walked >= step_m and Vector2(_p.velocity.x, _p.velocity.z).length() > 0.3:
			_walked = 0.0
			var surf := str(Sfx._cfg.get("footstep_surface", "stone"))
			Sfx.play("step_" + surf, _p.global_position)
	_was_floor = floor_now
	_prev_pos = _p.global_position