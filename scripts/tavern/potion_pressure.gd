extends RefCounted
## Potion trade pressure: one flask sold is business, a steady stream inside a
## short window is what turns the room against you. Every successful sale stamps
## the clock; once `sales` stamps land inside `window_seconds`, the meter takes
## `suspicion` and the window starts over.
## Numbers: data/suspicion.json -> "potion_pressure".

static var _stamps: Array[int] = []


## Returns true when this sale was the one that tipped the window over.
static func note_sale() -> bool:
	var cfg: Dictionary = GameData.suspicion.get("potion_pressure", {})
	if cfg.is_empty():
		return false
	var window_ms := int(float(cfg.get("window_seconds", 300.0)) * 1000.0)
	var need := maxi(1, int(cfg.get("sales", 3)))
	var now := Time.get_ticks_msec()
	var keep: Array[int] = []
	for t in _stamps:
		if now - t <= window_ms:
			keep.append(t)
	keep.append(now)
	_stamps = keep
	if _stamps.size() < need:
		return false
	_stamps.clear()
	var bump := float(cfg.get("suspicion", 8.0))
	GameState.add_suspicion(bump)
	GameState.say("Зелья уходят одно за другим — по таверне поползли слухи (+%d к подозрению)" % int(bump))
	return true


static func reset() -> void:
	_stamps.clear()
