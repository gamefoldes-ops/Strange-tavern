extends RefCounted
## The suspicion "Algorithm" from the design doc (Система подозрений, Downloads).
## Two layers:
##   * every guest keeps their own memory of what they saw (customer.gd:
##     personal_suspicion, the ? / ! / … / !! / ◉ marks over the head);
##   * the tavern has one police-attention meter, GameState.suspicion 0..100,
##     read through tier_name(): Спокойно / Слухи / Доносы / Обыск / Наблюдение.
## Something illegal costs attention only when a guest actually witnesses it:
##   report(event, at) — each guest checks sight (range + view cone + nothing in
##   between) or hearing (radius), then rolls its type's notice chance. The meter
##   rises by the strongest witness's delta × weight, plus a share of every other
##   witness. A mafioso sees everything and tells no one (weight 0).
##   direct(event) — things that need no witness: great service, a free mug, a
##   lie to the inspector, found evidence.
## Every number lives in data/suspicion.json.

static var rng := RandomNumberGenerator.new()


static func delta_of(event: String) -> float:
	var ev: Dictionary = GameData.suspicion.get("events", {})
	return float(ev.get(event, 0.0))


static func sense_of(event: String) -> String:
	var s: Dictionary = GameData.suspicion.get("event_sense", {})
	return str(s.get(event, "see"))


static func witness_type(id: String) -> Dictionary:
	var types: Dictionary = GameData.suspicion.get("witness_types", {})
	return types.get(id, types.get("worker", {}))


static func tier_name(value: float) -> String:
	var name := ""
	for t in GameData.suspicion.get("tiers", []):
		if value >= float(t.get("from", 0)):
			name = str(t.get("name", ""))
	return name


## A suspicious thing happened at `at` (world point, chest height). Returns how
## many guests witnessed it. `delta` overrides the event's table value.
static func report(event: String, at: Vector3, delta := NAN) -> int:
	if is_nan(delta):
		delta = delta_of(event)
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or delta <= 0.0:
		return 0
	var gains: Array[float] = []
	var sense := sense_of(event)
	for c in tree.get_nodes_in_group("customers"):
		if not c.has_method("witness"):
			continue
		var w: float = c.witness(event, at, delta, sense)
		if w >= 0.0:
			gains.append(delta * w)
	if gains.is_empty():
		return 0
	gains.sort()
	var total: float = gains.pop_back()
	var share := GameData.sp("extra_witness_share", 0.25)
	for g in gains:
		total += g * share
	GameState.note_incident()
	GameState.add_suspicion(total)
	return gains.size() + 1


## No witness needed: the inspector heard the lie, the guest got a free mug.
static func direct(event: String) -> void:
	var d := delta_of(event)
	if d > 0.0:
		GameState.note_incident()
	GameState.add_suspicion(d)


## "День без подозрительных происшествий −10%": called when a day closes.
## Returns true when the day was quiet and the meter dropped.
static func end_day() -> bool:
	var quiet := GameState.incidents_today == 0
	if quiet:
		GameState.add_suspicion(delta_of("quiet_day"))
	GameState.incidents_today = 0
	return quiet


## Guests who currently remember something (cheat panel readout).
static func witnesses_now() -> int:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return 0
	var n := 0
	for c in tree.get_nodes_in_group("customers"):
		if float(c.get("personal_suspicion")) > 0.0:
			n += 1
	return n
