extends Node
## Voices the beer kettle from outside (beer_kettle.gd is never edited): fire
## ignite + loop, boiling loop, malt dump, water pours by fill level, wort
## scoops by the batch counter, foam hiss. Soft get() probes only, so a kettle
## rewrite degrades the sound silently instead of crashing.

var _k: Node = null
var _lit_prev := false
var _state_prev := -1
var _fill_prev := 0.0
var _batches_prev := -1
var _malt_prev := false
var _fire_loop: AudioStreamPlayer3D = null
var _boil_loop: AudioStreamPlayer3D = null
var _primed := false


func _ready() -> void:
	_k = get_parent()


func _process(_delta: float) -> void:
	if _k == null:
		return
	var lit := bool(_k.get("_lit"))
	var state := int(_k.get("state")) if _k.get("state") != null else -1
	var fill := float(_k.get("_fill_frac")) if _k.get("_fill_frac") != null else 0.0
	var batches := int(_k.get("_batches_left")) if _k.get("_batches_left") != null else -1
	var malt := bool(_k.get("_malt_added"))
	if not _primed:
		_primed = true
		_lit_prev = lit
		_state_prev = state
		_fill_prev = fill
		_batches_prev = batches
		_malt_prev = malt
		_sync_loops(lit, state)
		return
	if lit and not _lit_prev:
		Sfx.play("ignite", _k_pos())
	# malt went in: _malt_added rises once per brew. The state edge is NOT a
	# signal — water poured before the malt also sets HAS_MALT (order-free brew).
	if malt and not _malt_prev:
		Sfx.play("dump", _k_pos())
	# water poured: the level rises in IDLE too (water may come before the malt)
	if (state == _k.S.IDLE or state == _k.S.HAS_MALT) and fill > _fill_prev + 0.01:
		Sfx.play("pour", _k_pos())
	# foam phase starts: the hiss of evaporation
	if state == _k.S.FOAM and _state_prev != _k.S.FOAM:
		Sfx.play("evaporate", _k_pos())
	# a wort bucket was scooped out
	if batches >= 0 and _batches_prev >= 0 and batches < _batches_prev:
		Sfx.play("drain", _k_pos())
	_sync_loops(lit, state)
	_lit_prev = lit
	_state_prev = state
	_fill_prev = fill
	_batches_prev = batches
	_malt_prev = malt


func _sync_loops(lit: bool, state: int) -> void:
	if lit and (_fire_loop == null or not is_instance_valid(_fire_loop)):
		_fire_loop = Sfx.start_loop("fire", _fire_host())
	elif not lit and _fire_loop != null:
		Sfx.stop_loop(_fire_loop)
		_fire_loop = null
	var boiling: bool = lit and (state == _k.S.BOILING1 or state == _k.S.FOAM
		or state == _k.S.BOILING2)
	if boiling and (_boil_loop == null or not is_instance_valid(_boil_loop)):
		_boil_loop = Sfx.start_loop("boiling", _k as Node3D)
	elif not boiling and _boil_loop != null:
		Sfx.stop_loop(_boil_loop)
		_boil_loop = null


func _fire_host() -> Node3D:
	var ring := _k.find_child("FireRing", true, false) as Node3D
	return ring if ring != null else _k as Node3D


func _k_pos() -> Vector3:
	return (_k as Node3D).global_position