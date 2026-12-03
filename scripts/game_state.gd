extends Node
## Autoload GameState — the run's spine: money, inventory, suspicion, event bus.
## Other systems emit here; suspicion subscribes to events (GDD §5.2).

signal money_changed(amount: int)
signal item_added(item_id: String, count: int)
signal item_removed(item_id: String, count: int)
signal suspicion_changed(value: float)
signal message(text: String)

var money: int = 20
var suspicion: float = 0.0  # 0..100, no number on HUD in final (read via world)

# id -> count. Covers raw ingredients and finished products (beer/potion/slop).
var inventory := {}


func _ready() -> void:
	# Starter stock so the brew loop is testable immediately.
	for id in ["water", "malt", "yeast", "hops", "berries", "wheat", "honey"]:
		add_item(id, 3)


func add_item(id: String, count: int = 1) -> void:
	inventory[id] = inventory.get(id, 0) + count
	item_added.emit(id, count)


func remove_item(id: String, count: int = 1) -> bool:
	if inventory.get(id, 0) < count:
		return false
	inventory[id] = inventory.get(id, 0) - count
	if inventory[id] <= 0:
		inventory.erase(id)
	item_removed.emit(id, count)
	return true


func has_item(id: String, count: int = 1) -> bool:
	return inventory.get(id, 0) >= count


func add_money(delta: int) -> void:
	money = max(0, money + delta)
	money_changed.emit(money)


func add_suspicion(delta: float) -> void:
	suspicion = clampf(suspicion + delta, 0.0, 100.0)
	suspicion_changed.emit(suspicion)


func say(text: String) -> void:
	message.emit(text)
