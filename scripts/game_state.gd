extends Node
## Autoload GameState — the run's spine: money, inventory, suspicion, event bus.
## Other systems emit here; suspicion subscribes to events (GDD §5.2).

signal money_changed(amount: int)
signal item_added(item_id: String, count: int)
signal item_removed(item_id: String, count: int)
signal suspicion_changed(value: float)
signal message(text: String)
signal carry_changed(kind: String, style: String)

var money: int = 20
var suspicion: float = 0.0  # 0..100, no number on HUD in final (read via world)

# Dev toggles (cheat panel / GDD §14 cheat-first build).
var ui_open := false            # cheat panel open -> player input frozen
var suspicion_enabled := false  # suspicion system is buggy; off until tuned
var customers_enabled := false  # no NPC arrivals until called via cheat panel

# id -> count. Covers raw ingredients and finished products (beer/potion/slop).
var inventory := {}

# recipe id -> true. Drives the alchemy tree (GDD §5.1): what you have discovered.
var known_recipes := {}

# Physical carrying (GDD beer loop): the player's hands hold exactly one thing
# at a time, which gates movement (KCD-style) and drives the viewmodel prop.
# kind: "" | "malt" | "water" | "wort".  style: the beer recipe id it will make.
# quality: 0..1 wort quality carried from the kettle into a barrel.
var carry: String = ""
var carry_style: String = ""
var carry_quality: float = 0.0


func set_carry(kind: String, style: String = "", quality: float = 0.0) -> void:
	carry = kind
	carry_style = style
	carry_quality = quality
	carry_changed.emit(kind, style)


func clear_carry() -> void:
	set_carry("", "", 0.0)


func learn_recipe(id: String) -> void:
	if id != "" and not known_recipes.get(id, false):
		known_recipes[id] = true


func is_recipe_known(id: String) -> bool:
	return known_recipes.get(id, false)


func is_recipe_unlocked(recipe: Dictionary) -> bool:
	var req: String = recipe.get("requires", "")
	return req == "" or known_recipes.get(req, false)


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
	if not suspicion_enabled:
		return
	suspicion = clampf(suspicion + delta, 0.0, 100.0)
	suspicion_changed.emit(suspicion)


func set_suspicion(value: float) -> void:
	suspicion = clampf(value, 0.0, 100.0)
	suspicion_changed.emit(suspicion)


func say(text: String) -> void:
	message.emit(text)
