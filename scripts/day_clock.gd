extends Node
## The workweek: 10:00–22:00, Monday to Sunday. One in-game minute passes per
## `minute_seconds` real seconds (data/dayclock.json). The clock is frozen while
## a full-screen window owns the game and never runs outside a run.
## Each day carries one pint-sum quest; positive money changes count toward it.
## The HUD reads this node directly; nothing else owns a second copy of the time.

signal day_changed(day: int)
signal quest_completed(day: int)

var day := 0
var minute := 600
var running := true
var earned := 0
var quest_done := false

var _acc := 0.0
var _prev_money := 0


func _ready() -> void:
	_prev_money = GameState.money
	GameState.money_changed.connect(_on_money_changed)
	reset()


func reset() -> void:
	day = 0
	minute = _start_minute()
	running = true
	earned = 0
	quest_done = false
	_acc = 0.0
	_prev_money = GameState.money
	day_changed.emit(day)


func _process(delta: float) -> void:
	if not running or not GameState.in_game or GameState.ui_open:
		return
	var step := _cfg_float("minute_seconds", 1.0)
	if step <= 0.0:
		return
	_acc += delta
	while _acc >= step:
		_acc -= step
		advance(1)


## Advance the clock by whole minutes; every minute is a real tick, so a long
## skip rolls days exactly like live time does.
func advance(minutes: int) -> void:
	for i in minutes:
		if not running:
			return
		_tick()


func hour() -> int:
	return minute / 60


func minute_of_hour() -> int:
	return minute % 60


func day_name() -> String:
	var d := _days()
	if day >= 0 and day < d.size():
		return str(d[day].get("name", "День %d" % (day + 1)))
	return "День %d" % (day + 1)


func day_count() -> int:
	return maxi(1, _days().size())


func quest_target() -> int:
	var d := _days()
	if day >= 0 and day < d.size():
		return int(d[day].get("quest", 0))
	return 0


func quest_text() -> String:
	return "Собрать %d пинт за смену" % quest_target()


func _tick() -> void:
	minute += 1
	if minute >= _end_minute():
		_end_shift()


func _end_shift() -> void:
	if day >= day_count() - 1:
		running = false
		minute = _end_minute()
		GameState.say("Неделя отработана. До встречи в понедельник.")
		return
	day += 1
	minute = _start_minute()
	earned = 0
	quest_done = false
	GameState.say("Смена окончена. %s, %02d:00." % [day_name(), minute / 60])
	day_changed.emit(day)


func _on_money_changed(total: int) -> void:
	var d := total - _prev_money
	_prev_money = total
	if d <= 0 or not running or not GameState.in_game:
		return
	earned += d
	if not quest_done and quest_target() > 0 and earned >= quest_target():
		quest_done = true
		GameState.say("Задание дня выполнено: %s" % quest_text())
		quest_completed.emit(day)


func _start_minute() -> int:
	return int(_cfg_float("start_hour", 12.0) * 60.0)


func _end_minute() -> int:
	return int(_cfg_float("end_hour", 18.0) * 60.0)


func _days() -> Array:
	var dc: Variant = GameData.dayclock
	if dc is Dictionary:
		var d: Variant = dc.get("days", [])
		if d is Array:
			return d
	return []


func _cfg_float(key: String, fallback: float) -> float:
	var dc: Variant = GameData.dayclock
	if dc is Dictionary:
		return float(dc.get(key, fallback))
	return fallback
