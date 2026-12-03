extends Node
## Autoload GameData — reads JSON content tables once at startup.
## All game numbers live in res://data, never hardcoded (GDD §14).

const INGREDIENTS_PATH := "res://data/ingredients.json"
const RECIPES_PATH := "res://data/recipes.json"
const CLIENTS_PATH := "res://data/clients.json"
const BEER_PROCESS_PATH := "res://data/beer_process.json"
const PRODUCTS_PATH := "res://data/products.json"

var ingredients := {}   # id -> ingredient dict
var recipes := []        # array of recipe dicts
var clients := []        # array of client dicts
var beer_process := {}   # beer brewing pipeline constants
var products := {}       # id -> {name}


func _ready() -> void:
	ingredients = _index_by_id(_load_json(INGREDIENTS_PATH))
	recipes = _load_json(RECIPES_PATH)
	clients = _load_json(CLIENTS_PATH)
	beer_process = _load_json(BEER_PROCESS_PATH)
	products = _load_json(PRODUCTS_PATH)


func bp(key: String, fallback: float = 0.0) -> float:
	return float(beer_process.get(key, fallback))


func product_name(id: String) -> String:
	if products.has(id):
		return products[id].get("name", id)
	return recipe_by_id(id).get("name", id)


func recipe_by_id(id: String) -> Dictionary:
	for r in recipes:
		if r.get("id", "") == id:
			return r
	return {}


func alchemy_recipes() -> Array:
	## Potion recipes (the alchemy tree), sorted by tier then name.
	var out := []
	for r in recipes:
		if r.get("type", "") == "potion":
			out.append(r)
	out.sort_custom(func(a, b):
		var ta := int(a.get("tier", 1))
		var tb := int(b.get("tier", 1))
		if ta != tb:
			return ta < tb
		return str(a.get("name", "")) < str(b.get("name", "")))
	return out


func ingredient(id: String) -> Dictionary:
	return ingredients.get(id, {})


func ingredient_color(id: String) -> Color:
	var arr: Array = ingredient(id).get("color", [0.5, 0.5, 0.5])
	return Color(arr[0], arr[1], arr[2])


func recipe_for(combo: Array) -> Dictionary:
	## Find a recipe whose combo matches the ordered (or unordered) ingredients.
	for r in recipes:
		var expected: Array = r.get("combo", [])
		if expected.size() != combo.size():
			continue
		if r.get("order_matters", true):
			if expected == combo:
				return r
		else:
			var a := expected.duplicate()
			var b := combo.duplicate()
			a.sort()
			b.sort()
			if a == b:
				return r
	return {}


func _load_json(path: String) -> Variant:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("GameData: cannot open %s" % path)
		return []
	var parsed = JSON.parse_string(f.get_as_text())
	if parsed == null:
		push_error("GameData: bad JSON in %s" % path)
		return []
	return parsed


func _index_by_id(arr: Array) -> Dictionary:
	var d := {}
	for item in arr:
		d[item.get("id", "")] = item
	return d
