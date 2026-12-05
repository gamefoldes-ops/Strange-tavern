extends Node
## Brings the scheduled story visitors (data/story_guests.json) into the hall:
## on his day, once the shift clock passes his hour, the guest walks in through
## the normal spawner (the line, the register and the payment are the usual
## ones). The day is read from the DayClock autoload; without it, or outside a
## live run, nobody comes.

const Story := preload("res://scripts/tavern/story.gd")

var spawner: Node
var poll_seconds := 1.0

var _t := 0.0


func setup(sp: Node) -> void:
	spawner = sp
	poll_seconds = maxf(0.1, float(_cfg().get("poll_seconds", 1.0)))


func _process(delta: float) -> void:
	if spawner == null or not GameState.in_game or GameState.ui_open:
		return
	if not GameState.customers_enabled:
		return
	var dc := get_node_or_null("/root/DayClock")
	if dc == null or not dc.running:
		return
	_t -= delta
	if _t > 0.0:
		return
	_t = poll_seconds
	check(dc)


## One pass over the schedule; call it by hand in tests.
func check(dc: Node) -> void:
	for g in _guests():
		if int(g.get("day", -1)) != int(dc.day):
			continue
		if int(dc.minute) < int(g.get("hour", 0)) * 60:
			continue
		var id := str(g.get("id", ""))
		if id == "" or Story.arrived(id, int(dc.day)):
			continue
		# a full hall is not a lost guest: the next pass tries again
		if not spawner.spawn_story(g):
			continue
		Story.mark_arrived(id, int(dc.day))
		GameState.say("В дверях показался %s." % g.get("name", "гость"))


func _guests() -> Array:
	var sg: Variant = GameData.story_guests
	if sg is Dictionary:
		var arr: Variant = sg.get("guests", [])
		if arr is Array:
			return arr
	return []


func _cfg() -> Dictionary:
	var sg: Variant = GameData.story_guests
	return sg if sg is Dictionary else {}
