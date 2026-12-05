extends Node
## Autoload GameState — the run's spine: money, inventory, suspicion, event bus.
## Other systems emit here; suspicion subscribes to events (GDD §5.2).

signal money_changed(amount: int)
signal item_added(item_id: String, count: int)
signal item_removed(item_id: String, count: int)
signal suspicion_changed(value: float)
signal message(text: String)
signal carry_changed(kind: String, style: String)
signal busy_changed(is_busy: bool)

const START_MONEY := 20

const Regulars := preload("res://scripts/tavern/regulars.gd")
const Story := preload("res://scripts/tavern/story.gd")
const Alibi := preload("res://scripts/tavern/alibi.gd")

var money: int = START_MONEY
var suspicion: float = 0.0  # 0..100, shown by the bottom-left bar (ui/suspicion_meter.gd)

# Dev toggles (cheat panel / GDD §14 cheat-first build).
var ui_open := false            # cheat panel open -> player input frozen
var suspicion_enabled := true   # witnesses + police attention (tavern/suspicion.gd)
var customers_enabled := false  # off for tests; the start menu's Play switches it on
var tutorial_requested := false # fresh run: the staged prologue owns the first shift
var in_game := false            # a run is live: the workweek clock may tick

# Physical carry animation in progress (sack, bucket, handful of ingredients).
# While true the player can't move actions: no interact, no pickup, no second
# carry. Systems set it around their tween and clear it on completion.
var busy := false

# Suspicious things witnessed since the day began: a quiet day lowers the meter.
var incidents_today := 0


func set_busy(v: bool) -> void:
	if busy == v:
		return
	busy = v
	busy_changed.emit(v)

# id -> count. Covers raw ingredients and finished products (beer/potion/slop).
# The run starts with an EMPTY bag: everything comes from the world props, and
# the F1 panel is the shortcut for testing (see ui/cheat_panel.gd).
var inventory := {}

# recipe id -> true. Drives the alchemy tree (GDD §5.1): what you have discovered.
var known_recipes := {}

# item id -> true. Everything that has EVER been in the bag this run, even if the
# stack was later spent. The alchemy tree only grows roots for items you have met;
# day-gated fishing finds stay invisible until the first one is picked up.
var seen_items := {}

# Physical carrying (GDD beer loop): the player's hands hold exactly one thing
# at a time, which gates movement (KCD-style) and drives the viewmodel prop.
# kind: "" | "bucket" | "water" | "wort" | "malt" | "yeast" | "mug" | "beer_mug"
# | "dirty_mug" | "keg" | "wood" | "ladle" | "ing" (bench ingredient, whose
# ingredient id is in carry_style).  style: the beer recipe id it will make.
# The bucket is the vessel: lifted off the well's hook, it is filled with water,
# emptied into the kettle (and comes back empty), then carries wort to the cask.
# quality: 0..1 wort quality carried from the kettle into a barrel.
# Only HEAVY_CARRY kinds slow the player down (see player.gd).
var carry: String = ""
var carry_style: String = ""
var carry_quality: float = 0.0
var carry_amount: int = 0
var carry_ground: bool = false   # this handful was crushed in the mortar first


func set_carry(kind: String, style: String = "", quality: float = 0.0, amount: int = 0,
		ground: bool = false) -> void:
	carry = kind
	carry_style = style
	carry_quality = quality
	carry_amount = amount
	carry_ground = ground
	carry_changed.emit(kind, style)


func clear_carry() -> void:
	set_carry("", "", 0.0, 0, false)


## Играть in the start menu: everything the autoload carried over from a previous
## run (the level itself is rebuilt by the scene change) goes back to the start.
func new_run() -> void:
	money = START_MONEY
	suspicion = 0.0
	incidents_today = 0
	inventory.clear()
	known_recipes.clear()
	seen_items.clear()
	ui_open = false
	busy = false
	tutorial_requested = true
	in_game = true
	var clock := get_node_or_null("/root/DayClock")
	if clock != null and clock.has_method("reset"):
		clock.reset()
	Regulars.reset()
	Story.reset()
	Alibi.reset()
	clear_carry()
	money_changed.emit(money)
	suspicion_changed.emit(suspicion)
	busy_changed.emit(false)


## Russian name for whatever is in hand. Shared by the HUD, the drop message and
## every prop prompt so none of them print the internal id ("ladle", "wort").
func carry_label(kind: String = "", style: String = "") -> String:
	if kind == "":
		kind = carry
	if style == "":
		style = carry_style
	match kind:
		"malt":
			if style != "":
				return "мешок солода (%s)" % GameData.product_name(style)
			return "мешок солода"
		"water":
			return "ведро воды"
		"bucket":
			return "пустое ведро"
		"wort":
			return "ведро сусла"
		"yeast":
			return "дрожжи"
		"ing":
			var nm := str(GameData.ingredient(style).get("name", "ингредиент"))
			return "%s (растёртое)" % nm if carry_ground else nm
		"mug":
			return "пустая кружка"
		"beer_mug":
			return "кружка пива"
		"dirty_mug":
			return "использованная кружка"
		"keg":
			return "кег (%s)" % GameData.product_name(style)
		"wood":
			return "охапка дров"
		"ladle":
			return "черпак"
		"rod":
			return "удочка"
	return "вещь"


## Is the beer in hand drinkable? A mug poured from a cask whose average wort
## quality fell under the threshold is spoilage, and the guests refuse it.
func mug_is_good() -> bool:
	return carry_quality >= GameData.bp("good_beer_quality", 0.7)


func learn_recipe(id: String) -> void:
	if id != "" and not known_recipes.get(id, false):
		known_recipes[id] = true


func is_recipe_known(id: String) -> bool:
	return known_recipes.get(id, false)


func is_recipe_unlocked(recipe: Dictionary) -> bool:
	var req: String = recipe.get("requires", "")
	return req == "" or known_recipes.get(req, false)


func add_item(id: String, count: int = 1) -> void:
	inventory[id] = inventory.get(id, 0) + count
	seen_items[id] = true
	item_added.emit(id, count)


func has_seen(id: String) -> bool:
	return seen_items.get(id, false)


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


func note_incident() -> void:
	incidents_today += 1


func set_suspicion(value: float) -> void:
	suspicion = clampf(value, 0.0, 100.0)
	suspicion_changed.emit(suspicion)


func say(text: String) -> void:
	message.emit(text)
