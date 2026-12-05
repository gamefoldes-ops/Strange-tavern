extends RefCounted
## The other half of the witness system: a guest you served can vouch for you
## when the guard asks where you were. The voucher is a live customer served
## within `alibi_seconds` (data/suspicion.json) whose own memory is clean — if
## he saw you do something illegal he is a witness for the town, not for you.
## One service buys one alibi: the guard checks the story once and the voucher
## is spent. Static state like Regulars/Story, reset per run.

static var _until: Dictionary = {}   # customer instance_id -> deadline ms
static var _names: Dictionary = {}   # customer instance_id -> guest name


static func reset() -> void:
	_until.clear()
	_names.clear()


static func note_service(c: Node) -> void:
	if c == null or not c.has_method("guest_name"):
		return
	var secs := float(GameData.sp("alibi_seconds", 120.0))
	var till := Time.get_ticks_msec() + int(secs * 1000.0)
	_until[c.get_instance_id()] = till
	_names[c.get_instance_id()] = str(c.guest_name())


## The guest the guard can ask, or null. Picks a served customer still in the
## hall who remembers nothing against you.
static func voucher() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return null
	var now := Time.get_ticks_msec()
	for c in tree.get_nodes_in_group("customers"):
		if not (c is Node):
			continue
		var id: int = c.get_instance_id()
		if not _until.has(id):
			continue
		if int(_until[id]) < now:
			_until.erase(id)
			_names.erase(id)
			continue
		if float(c.personal_suspicion) > 0.0:
			continue
		return c
	return null


static func consume(c: Node) -> void:
	if c == null:
		return
	_until.erase(c.get_instance_id())
	_names.erase(c.get_instance_id())


static func name_of(c: Node) -> String:
	if c == null:
		return ""
	return str(_names.get(c.get_instance_id(), ""))
