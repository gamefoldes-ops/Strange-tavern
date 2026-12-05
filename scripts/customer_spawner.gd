extends Node3D
## Spawns placeholder clients that walk to the register. Controls how many are
## present at once and the gap between arrivals. All numbers exported.
## The timed arrivals of a real run also bring elves (they come for potions) and
## the odd dwarf who wants a potion instead of beer (clients.json potion_chance);
## spawn_one() on demand (cheat button, tests) stays a plain beer dwarf.
## Regulars (clients.json "regular") weigh more or sit out arrivals depending on
## how they were served; spawn_story() walks a scheduled story visitor in.

const Regulars := preload("res://scripts/tavern/regulars.gd")

@export var max_customers := 3
@export var first_delay := 2.0
@export var min_gap := 6.0
@export var max_gap := 12.0
@export var door := Vector3(8, 0, 8)
@export var queue_start := Vector3(-1.5, 0, -3.5)
@export var queue_step := Vector3(1.2, 0, 0)
## The whole SaleArea zone gets dragged around in the editor, and queue_start is a
## world coordinate, so the line would keep standing where the counter used to be.
## Measuring it off the counter itself costs one group walk per arrival.
@export var follow_register := true
@export var queue_gap := 1.5

@onready var _parent: Node = get_parent()

var _next_no := 0
var _door_node: Node3D = null


func _ready() -> void:
	add_to_group("spawner")
	_anchor_queue()
	_anchor_door()
	var watch: Node = preload("res://scripts/tavern/police_watch.gd").new()
	watch.name = "PoliceWatch"
	watch.door = door
	add_child(watch)
	var story: Node = preload("res://scripts/tavern/story_director.gd").new()
	story.name = "StoryDirector"
	story.setup(self)
	add_child(story)
	_schedule(first_delay)


## Re-measure the line against the counter. Skipped when no register is in the
## level, so single-scene tests keep the authored queue_start.
func _anchor_queue() -> void:
	if not follow_register:
		return
	var reg: Node3D = _find_register()
	if reg == null:
		return
	var p: Vector3 = reg.global_position
	queue_start = Vector3(p.x, 0.0, p.z + queue_gap)


func _find_register() -> Node3D:
	for n in get_tree().get_nodes_in_group("interactable"):
		if n is Node3D and n.name == "Register":
			return n as Node3D
	return null


## Where guests walk in and out is the tavern's own entrance, not a guessed
## corner: the door leaf hangs on its hinge, so the doorway is the middle of its
## measured envelope. The authored `door` export stays as the fallback for
## single-scene tests without a level door.
func _anchor_door() -> void:
	var level := get_tree().current_scene
	if level == null:
		return
	var d := level.find_child("DoorMain", true, false) as Node3D
	if d == null:
		return
	var c := PropFit.aabb_of(d).get_center()
	door = Vector3(c.x, 0.0, c.z)
	_door_node = d
	d.add_to_group("entrance_door")


## Swings the entrance for one guest walking through it, then shuts it.
func swing_door(open: bool) -> void:
	if _door_node != null and _door_node.has_method("set_open"):
		_door_node.set_open(open)


func _schedule(after: float) -> void:
	var tw := get_tree().create_timer(after)
	tw.timeout.connect(_try_spawn)


func _try_spawn() -> void:
	# Arrivals are off until enabled via the cheat panel (GameState flag).
	# Elves walk in on their own now and then; they come for potions only.
	if GameState.customers_enabled:
		# no elf walks into a tavern a guard is already standing in
		var guarded := not get_tree().get_nodes_in_group("police_officers").is_empty()
		if not guarded and randf() < GameData.tv("elf_chance", 0.1):
			spawn_elf()
		else:
			spawn_one(true)
	# crowd_gap_scale < 1 packs arrivals closer (busy evening), > 1 thins them
	var scale: float = maxf(0.1, GameData.tv("crowd_gap_scale", 1.0))
	_schedule(randf_range(min_gap, max_gap) * scale)


## Spawn one customer if there is room. Works regardless of the auto flag so
## the cheat panel can summon customers on demand. Returns true if spawned.
func spawn_one(special := false) -> bool:
	var pool := []
	for c in GameData.clients:
		if special or str(c.get("race", "")) != "elf":
			pool.append(c)
	if pool.is_empty():
		return false
	var client: Dictionary = _pick(pool)
	var potion := special and str(client.get("race", "")) != "elf" 		and randf() < float(client.get("potion_chance", 0.0))
	return _spawn(client, potion, special)


## A scheduled story visitor (data/story_guests.json): always an elf with his
## own corpus group and premium fee, put into the normal line. Quiet when the
## hall is full — the director simply tries again.
func spawn_story(g: Dictionary) -> bool:
	var client := {
		"id": "story_" + str(g.get("id", "")),
		"name": str(g.get("name", "Гость")),
		"race": "elf",
		"wants": "potion",
		"patience": float(g.get("patience", 90)),
		"color": g.get("color", [0.6, 0.7, 0.85]),
		"story": g,
	}
	return _spawn(client, true, false)


## An elf on demand (cheat panel): always comes for a potion.
func spawn_elf() -> bool:
	var pool := []
	for c in GameData.clients:
		if str(c.get("race", "")) == "elf":
			pool.append(c)
	return not pool.is_empty() and _spawn(_pick(pool), true, true)


func _spawn(client: Dictionary, potion: bool, announce := false) -> bool:
	Regulars.note_arrival()
	_anchor_queue()
	var present := _queue_count()
	var limit: int = GameData.tv_i("crowd_max", max_customers)
	if present >= limit:
		# the hall is full: a summoned guest turns around and tells the player,
		# a timed arrival is simply never seen
		if announce:
			GameState.say("%s развернулся на пороге: к стойке не пройти." % client.get("name", "Гость"))
		return false
	var slot := queue_start + queue_step * present
	var cust := preload("res://scenes/customer.tscn").instantiate()
	_parent.add_child(cust)  # ready runs synchronously, @onready vars are set
	cust.setup(client, slot, door, potion)
	cust.set_queue_no(_next_no)
	_next_no += 1
	Sfx.play("door_bell", door)
	swing_door(true)
	get_tree().create_timer(1.6).timeout.connect(swing_door.bind(false))
	return true


## Weighted pick: clients.json `weight` (default 1) makes a regular any likelier
## than a rare visitor without changing the list order. Regulars add their own
## memory on top (regulars.gd): 0 while offended, doubled when fond.
func _pick(pool: Array) -> Dictionary:
	var total := 0.0
	for c in pool:
		total += Regulars.weight_of(c)
	if total <= 0.0:
		return pool[0]
	var r := randf() * total
	for c in pool:
		r -= Regulars.weight_of(c)
		if r <= 0.0:
			return c
	return pool[pool.size() - 1]


## Only the ones still standing in line take up a queue slot. Counting the whole
## group made every new arrival walk past the customers who were already seated
## or leaving.
func _queue_count() -> int:
	var n := 0
	for c in get_tree().get_nodes_in_group("customers"):
		if c.in_queue():
			n += 1
	return n
