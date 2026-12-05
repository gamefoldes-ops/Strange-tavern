extends RefCounted
## The hall's regulars remember how they were served (clients.json "regular").
## Fast service in their favourite style earns a tip and brings them back more
## often; an unpaid wait hurts them — they skip a few arrivals, and a second
## insult keeps them away for the rest of the run. State is per process, keyed
## by client id, and reset by GameState.new_run().

## Arrivals seen this run: the sulk counter is measured in arrivals, not
## seconds, so a regular comes back after a few new faces, not a timer.
static var _arrivals := 0
static var _mem := {}


static func reset() -> void:
	_arrivals = 0
	_mem.clear()


## Every spawn attempt counts, so a sulk runs down even when the hall is full.
static func note_arrival() -> void:
	_arrivals += 1


static func is_regular(c: Dictionary) -> bool:
	return bool(c.get("regular", false))


## Weight for the spawner's pick: 0 while sulking or after the last strike,
## doubled for a guest whose last pint was exactly what he wanted.
static func weight_of(c: Dictionary) -> float:
	var base := maxf(0.0, float(c.get("weight", 1.0)))
	if not is_regular(c):
		return base
	var m: Dictionary = _mem.get(str(c.get("id", "")), {})
	if int(m.get("strikes", 0)) >= GameData.tv_i("regular_strikes_out", 2):
		return 0.0
	if _arrivals < int(m.get("return_at", 0)):
		return 0.0
	return base * (2.0 if bool(m.get("fond", false)) else 1.0)


## The sale is done: fast (patience kept) and his favourite on tap → tip.
## Returns the coins the guest leaves; 0 for an ordinary pour.
static func on_served(c: Dictionary, fast: bool, fav_ok: bool) -> int:
	if not is_regular(c):
		return 0
	var m := _entry(c)
	if fast and fav_ok:
		m["fond"] = true
		return GameData.tv_i("regular_tip", 4)
	return 0


## The player left him standing: a strike, and he skips the next arrivals.
static func on_offended(c: Dictionary) -> void:
	if not is_regular(c):
		return
	var m := _entry(c)
	m["strikes"] = int(m.get("strikes", 0)) + 1
	m["return_at"] = _arrivals + GameData.tv_i("regular_sulk_arrivals", 3)
	m["fond"] = false


static func is_fond(c: Dictionary) -> bool:
	return bool(_mem.get(str(c.get("id", "")), {}).get("fond", false))


static func strikes(c: Dictionary) -> int:
	return int(_mem.get(str(c.get("id", "")), {}).get("strikes", 0))


static func _entry(c: Dictionary) -> Dictionary:
	var id := str(c.get("id", ""))
	if not _mem.has(id):
		_mem[id] = {"strikes": 0, "return_at": 0, "fond": false}
	return _mem[id]
