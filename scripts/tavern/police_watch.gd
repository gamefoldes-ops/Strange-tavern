extends Node
## Listens to the town's suspicion meter and sends a guard whenever the meter
## climbs past a police threshold — 40 "Доносы" is a check, 60 "Обыск", 80 and
## 100 (the undercover/urgent stage) send a search. A higher tier always wins
## over the cooldown, and if a guard is still in the hall the new visit waits in
## `_pending` and comes in the moment he leaves — re-read against the meter as
## it is then, so a tavern that calmed down is not searched on an old panic.
## While the meter stays high, repeat visits arrive on a tier cadence: 45 s
## normally, 25 s from 80, 15 s from 100, and at most `repeat_limit` of them
## until the meter falls below 40. Visits only run while the day is live
## (GameState.customers_enabled), so tests and F1 probing stay quiet.
## Numbers: data/suspicion.json -> "police".

const Officer := preload("res://scripts/tavern/police_officer.gd")

@export var door := Vector3(8, 0, 8)

var _last_value := 0.0
var _last_visit_ms := -1000000
var _pending := ""
var _repeats := 0
var _tick := 0.0


func _ready() -> void:
	add_to_group("police_watch")
	_last_value = GameState.suspicion
	GameState.suspicion_changed.connect(_on_suspicion)


func _process(delta: float) -> void:
	var cfg: Dictionary = GameData.suspicion.get("police", {})
	if cfg.is_empty():
		return
	if _pending != "":
		if not get_tree().get_nodes_in_group("police_officers").is_empty():
			return
		_pending = ""
		# the hall calmed down while the last guard was inside: no visit
		if GameState.suspicion < float(cfg.get("visit_from", 40.0)):
			return
		_visit(_mode_for(GameState.suspicion, cfg))
		return
	if not GameState.customers_enabled:
		return
	if GameState.suspicion < float(cfg.get("visit_from", 40.0)):
		_repeats = 0
		return
	_tick += delta
	if _tick < 0.5:
		return
	_tick = 0.0
	if not get_tree().get_nodes_in_group("police_officers").is_empty():
		return
	if not _repeat_allowed(cfg):
		return
	var now := Time.get_ticks_msec()
	if now - _last_visit_ms < int(_repeat_seconds(cfg) * 1000.0):
		return
	_repeats += 1
	_visit(_mode_for(GameState.suspicion, cfg))


## Repeats come quicker the higher the meter stands: 45 s while it is a plain
## 40s check, 25 s from the watch tier (80), 15 s from the urgent one (100).
func _repeat_seconds(cfg: Dictionary) -> float:
	if GameState.suspicion >= 100.0:
		return float(cfg.get("urgent_repeat_seconds", 15.0))
	if GameState.suspicion >= float(cfg.get("watch_from", 80.0)):
		return float(cfg.get("watch_repeat_seconds", 25.0))
	return float(cfg.get("cooldown_seconds", 45.0))


## A permanent 100% meter no longer fills the hall with guards forever.
func _repeat_allowed(cfg: Dictionary) -> bool:
	return _repeats < int(cfg.get("repeat_limit", 2))


func _on_suspicion(value: float) -> void:
	var prev := _last_value
	_last_value = value
	if not GameState.customers_enabled or value <= prev:
		return
	var cfg: Dictionary = GameData.suspicion.get("police", {})
	if cfg.is_empty():
		return
	if _tier(value, cfg) <= _tier(prev, cfg):
		return
	# a new, higher tier is the guard's priority: only repeats wait for the
	# cooldown, and the repeat budget starts over at the new tier
	_repeats = 0
	var mode := _mode_for(value, cfg)
	if not get_tree().get_nodes_in_group("police_officers").is_empty():
		_pending = mode
		return
	_visit(mode)


## How many police thresholds the value is above: 0 quiet, 1 check, 2 search,
## 3 watch, 4 urgent search. Every upward step is a new reason to knock.
func _tier(value: float, cfg: Dictionary) -> int:
	var marks := [float(cfg.get("visit_from", 40.0)), float(cfg.get("search_from", 60.0)),
		float(cfg.get("watch_from", 80.0)), 100.0]
	var n := 0
	for m in marks:
		if value >= m:
			n += 1
	return n


func _mode_for(value: float, cfg: Dictionary) -> String:
	return "check" if value < float(cfg.get("search_from", 60.0)) else "search"


func _visit(mode: String) -> void:
	_last_visit_ms = Time.get_ticks_msec()
	_send_officer(mode)


func _send_officer(mode: String) -> void:
	var officer: Node3D = Officer.new()
	officer.name = "PoliceOfficer"
	# into the level next to the guests, so he walks the same floor they do
	get_parent().add_child(officer)
	officer.setup(door, _counter_point(), mode)
	GameState.say("В дверях стража — направляется к стойке.")


## A spot beside the counter, right of the register — off the queue lane, so he
## does not stand inside the first waiting guest. Falls back to the spawner's
## own queue anchor when the level has no register (standalone scenes).
func _counter_point() -> Vector3:
	for n in get_tree().get_nodes_in_group("interactable"):
		if n is Node3D and n.name == "Register":
			var p: Vector3 = n.global_position
			return Vector3(p.x + 1.6, 0.0, p.z + 0.2)
	for n in get_tree().get_nodes_in_group("spawner"):
		return n.queue_start + Vector3(0.8, 0.0, 0.4)
	return Vector3.ZERO
