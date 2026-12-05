extends Node
## Voices the player: a walking loop while he actually moves, jump on liftoff
## and the same jump clip on touchdown (user: the old fall clip did not fit).
## Polls the CharacterBody3D from outside — player.gd is never edited.
## The step samples are whole walking sequences (step_stone is 5.3 s), so they
## play as a loop that starts and stops with real movement; distance-triggered
## one-shots kept "footsteps" going for seconds after the player stood still.
## Surface is a knob in data/sounds.json (stone/grass/mud) until the level has
## real surface zones.

var _p: CharacterBody3D = null
var _was_floor := true
var _air_t := 0.0
var _prev_pos := Vector3.ZERO
var _step_loop: AudioStreamPlayer3D = null
var _step_id := ""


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
		_stop_steps()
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
	var d := _p.global_position - _prev_pos
	# walking is judged by real displacement, not the input velocity: leaning
	# into a counter or a paused UI keeps `velocity` up while the body stands
	var spd := Vector2(d.x, d.z).length() / maxf(delta, 0.001)
	var surf := str(Sfx._cfg.get("footstep_surface", "stone"))
	if floor_now and spd > 0.3:
		if _step_loop == null or _step_id != surf:
			_stop_steps()
			_step_id = surf
			_step_loop = Sfx.start_loop("step_" + surf, _p)
	else:
		_stop_steps()
	_was_floor = floor_now
	_prev_pos = _p.global_position


func _stop_steps() -> void:
	if _step_loop != null:
		Sfx.stop_loop(_step_loop)
		_step_loop = null
		_step_id = ""
