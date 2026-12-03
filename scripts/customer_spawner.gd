extends Node3D
## Spawns placeholder dwarf clients that walk to the register. Controls how
## many are present at once and the gap between arrivals. All numbers exported.

@export var max_customers := 3
@export var first_delay := 2.0
@export var min_gap := 6.0
@export var max_gap := 12.0
@export var door := Vector3(8, 0, 8)
@export var queue_start := Vector3(-1.5, 0, -3.5)
@export var queue_step := Vector3(1.4, 0, 0)

@onready var _parent: Node = get_parent()


func _ready() -> void:
	add_to_group("spawner")
	_schedule(first_delay)


func _schedule(after: float) -> void:
	var tw := get_tree().create_timer(after)
	tw.timeout.connect(_try_spawn)


func _try_spawn() -> void:
	# Arrivals are off until enabled via the cheat panel (GameState flag).
	if GameState.customers_enabled:
		spawn_one()
	_schedule(randf_range(min_gap, max_gap))


## Spawn one customer if there is room. Works regardless of the auto flag so
## the cheat panel can summon customers on demand. Returns true if spawned.
func spawn_one() -> bool:
	var present := get_tree().get_nodes_in_group("customers").size()
	if present >= max_customers or GameData.clients.is_empty():
		return false
	var client: Dictionary = GameData.clients.pick_random()
	var slot := queue_start + queue_step * present
	var cust := preload("res://scenes/customer.tscn").instantiate()
	_parent.add_child(cust)  # ready runs synchronously, @onready vars are set
	cust.setup(client, slot, door)
	return true
