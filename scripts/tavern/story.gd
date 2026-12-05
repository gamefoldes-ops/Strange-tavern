extends RefCounted
## What became of the scheduled story visitors (data/story_guests.json).
## The director marks the day a guest actually walked in, so he is never
## summoned twice that day; serving him marks the story done, walking out
## marks it missed. Per process, reset by GameState.new_run().

static var _arrived := {}
static var _done := {}
static var _missed := {}


static func reset() -> void:
	_arrived.clear()
	_done.clear()
	_missed.clear()


static func mark_arrived(id: String, day: int) -> void:
	_arrived["%s/%d" % [id, day]] = true


static func arrived(id: String, day: int) -> bool:
	return _arrived.has("%s/%d" % [id, day])


static func complete(id: String) -> void:
	if id != "":
		_done[id] = true


static func missed(id: String) -> void:
	if id != "" and not _done.has(id):
		_missed[id] = true


static func is_done(id: String) -> bool:
	return _done.has(id)


static func is_missed(id: String) -> bool:
	return _missed.has(id)


static func done_count() -> int:
	return _done.size()
