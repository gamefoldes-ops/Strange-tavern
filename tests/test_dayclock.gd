extends Node
## Workweek clock: 10:00 start, one minute per tick, day rolls at 22:00, the
## week ends after Sunday; the daily pint quest counts earnings only and the
## HUD reads its lines off the autoload.

const EXPECT_CHECKS := 19

var _checks := 0
var _fails := 0


func _ready() -> void:
	await get_tree().process_frame
	var dc: Node = get_node_or_null("/root/DayClock")
	_ok(dc != null, "DayClock autoload")
	if dc == null:
		_finish()
		return
	_ok(GameData.dayclock is Dictionary and GameData.dayclock.get("days", []).size() == 7,
		"seven days in data, Monday to Sunday")
	GameState.in_game = true
	dc.reset()
	_ok(dc.day == 0 and dc.minute == 600 and dc.running, "Monday 10:00")
	_ok(dc.day_name() == "Понедельник", "day name")
	_ok(dc.quest_target() == 15, "Monday quest is 15")
	dc.advance(1)
	_ok(dc.minute == 601, "10:01")
	dc.advance(59)
	_ok(dc.minute == 660 and dc.hour() == 11 and dc.minute_of_hour() == 0, "11:00")

	dc.reset()
	var target: int = dc.quest_target()
	GameState.add_money(target)
	_ok(dc.earned == target, "earnings count toward the quest")
	_ok(dc.quest_done, "quest completes at the target")
	GameState.add_money(-5)
	_ok(dc.earned == target, "spending does not count")

	dc.reset()
	dc.advance(720)
	_ok(dc.day == 1, "Tuesday after the 22:00 bell")
	_ok(dc.minute == 600, "Tuesday starts at 10:00")
	_ok(dc.earned == 0 and not dc.quest_done, "quest resets with the day")

	dc.reset()
	dc.day = 6
	dc.minute = dc._end_minute() - 1
	dc.advance(1)
	_ok(not dc.running, "week stops after Sunday")
	_ok(dc.minute == dc._end_minute(), "clock parks at 22:00")
	dc.advance(10)
	_ok(dc.day == 6, "no rollover past Sunday")

	dc.reset()
	GameState.in_game = false
	var before: int = dc.minute
	dc._process(5.0)
	_ok(dc.minute == before, "clock frozen outside a run")
	GameState.in_game = true

	var hud := CanvasLayer.new()
	hud.set_script(load("res://scripts/hud.gd"))
	add_child(hud)
	await get_tree().process_frame
	_ok(hud._clock != null and hud._clock.text.contains("·"), "hud prints day and time")
	_ok(hud._top.text.begins_with("Пинты:"), "hud purse says pints")
	_finish()


func _ok(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		return
	_fails += 1
	print("FAIL: ", what)


func _finish() -> void:
	print("DAYCLOCK TESTS: %d/%d passed" % [_checks - _fails, _checks])
	if _checks != EXPECT_CHECKS:
		print("COUNT MISMATCH: expected %d, ran %d" % [EXPECT_CHECKS, _checks])
	get_tree().quit()
