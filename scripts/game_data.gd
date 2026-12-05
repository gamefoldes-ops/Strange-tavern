extends Node
## Autoload GameData — reads JSON content tables once at startup.
## All game numbers live in res://data, never hardcoded (GDD §14).

const INGREDIENTS_PATH := "res://data/ingredients.json"
const RECIPES_PATH := "res://data/recipes.json"
const CLIENTS_PATH := "res://data/clients.json"
const BEER_PROCESS_PATH := "res://data/beer_process.json"
const PRODUCTS_PATH := "res://data/products.json"
const ALCHEMY_PATH := "res://data/alchemy.json"
const TAVERN_PATH := "res://data/tavern.json"
const AUCTION_PATH := "res://data/auction.json"
const SUSPICION_PATH := "res://data/suspicion.json"
const CUTSCENES_PATH := "res://data/cutscenes.json"
const TUTORIAL_PATH := "res://data/tutorial.json"
const WEEK_PATH := "res://data/week.json"
const FISHING_PATH := "res://data/fishing.json"
const DAYCLOCK_PATH := "res://data/dayclock.json"
const STORY_GUESTS_PATH := "res://data/story_guests.json"

## The four folk attributes. They are NOT effect gates — only deduction hints
## telling the player which ingredient a recipe probably wants (GDD alchemy).
const ATTR_KEYS := ["life", "fog", "form", "solvent"]
const ATTR_NAMES := {
	"life": "ЖИВОЕ", "fog": "ТУМАН", "form": "ФОРМА", "solvent": "РАСТВОР",
}

var ingredients := {}   # id -> ingredient dict
var recipes := []        # array of recipe dicts
var clients := []        # array of client dicts
var beer_process := {}   # beer brewing pipeline constants
var alchemy := {}        # alchemy bench tuning + interaction timings
var tavern := {}         # seating, drinking and the mug tray timings
var auction := {}        # bulletin board: lots, rival purses, bid timings
var products := {}       # id -> {name}
var suspicion := {}      # police attention: tiers, event deltas, witness types
var cutscenes := {}      # story cutscenes: lines, names, the debt deadline (scripts/story/)
var tutorial := {}       # onboarding step chain (scripts/ui/tutorial.gd)
var week := {}           # the seven days and their events (scripts/ui/week_schedule.gd)
var fishing := {}        # well fishing: the d20 bands and their loot (scripts/beer/well.gd)
var dayclock := {}       # shift hours, time rate and the daily pint quests (scripts/day_clock.gd)
var story_guests := {}   # scheduled story visitors (scripts/tavern/story_director.gd)


func _ready() -> void:
	ingredients = _index_by_id(_load_json(INGREDIENTS_PATH))
	recipes = _load_json(RECIPES_PATH)
	clients = _load_json(CLIENTS_PATH)
	beer_process = _load_json(BEER_PROCESS_PATH)
	alchemy = _load_json(ALCHEMY_PATH)
	tavern = _load_json(TAVERN_PATH)
	auction = _load_json(AUCTION_PATH)
	products = _load_json(PRODUCTS_PATH)
	suspicion = _load_json(SUSPICION_PATH)
	cutscenes = _load_json(CUTSCENES_PATH)
	tutorial = _load_json(TUTORIAL_PATH)
	week = _load_json(WEEK_PATH)
	fishing = _load_json(FISHING_PATH)
	dayclock = _load_json(DAYCLOCK_PATH)
	story_guests = _load_json(STORY_GUESTS_PATH)


func bp(key: String, fallback: float = 0.0) -> float:
	return float(beer_process.get(key, fallback))


## Alchemy bench knob, same contract as bp() but from data/alchemy.json.
func al(key: String, fallback: float = 0.0) -> float:
	return float(alchemy.get(key, fallback))


func al_i(key: String, fallback: int = 0) -> int:
	return int(alchemy.get(key, fallback))


## Tavern knob (seats, drinking, mug tray), same contract as bp() but from
## data/tavern.json.
func tv(key: String, fallback: float = 0.0) -> float:
	return float(tavern.get(key, fallback))


func tv_i(key: String, fallback: int = 0) -> int:
	return int(tavern.get(key, fallback))


## Auction knob (bids, rival timings), same contract as bp() but from
## data/auction.json. The lots and rivals themselves are read off `auction`.
func au(key: String, fallback: float = 0.0) -> float:
	if auction is Dictionary:
		return float(auction.get(key, fallback))
	return fallback


func au_i(key: String, fallback: int = 0) -> int:
	return int(au(key, float(fallback)))


## Suspicion knob (witness ranges, timings), same contract as bp() but from
## data/suspicion.json. Tiers, events and witness types are read off `suspicion`.
func sp(key: String, fallback: float = 0.0) -> float:
	if suspicion is Dictionary:
		return float(suspicion.get(key, fallback))
	return fallback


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


func forage_ingredients() -> Array:
	## The six bench ingredients (water is the liquid, not an ingredient).
	var out := []
	for id in ingredients:
		var ing: Dictionary = ingredients[id]
		if ing.get("category", "") == "forage":
			out.append(ing)
	out.sort_custom(func(a, b): return str(a.get("id", "")) < str(b.get("id", "")))
	return out


func ingredient_boils(id: String) -> int:
	return int(ingredient(id).get("boils", 0))


func attrs_of(combo: Array) -> Dictionary:
	## How many times each attribute appears across a combo -> the signature
	## used for deduction hints. Counts, so triple-vs-single reads differently.
	var out := {}
	for k in ATTR_KEYS:
		out[k] = 0
	for id in combo:
		for a in ingredient(id).get("attrs", []):
			if out.has(a):
				out[a] = int(out[a]) + 1
	return out


func sig_of(combo: Array) -> String:
	## Stable signature string "life2-fog0-form1-solvent0" for a combo.
	var a := attrs_of(combo)
	var parts := []
	for k in ATTR_KEYS:
		parts.append("%s%d" % [k, int(a.get(k, 0))])
	return "-".join(parts)


func recipes_by_sig(sig: String) -> Array:
	## Every potion whose ingredient signature matches — the basis for
	## "which ingredient is probably needed" hints. Never a hard gate.
	var out := []
	for r in alchemy_recipes():
		if sig_of(r.get("combo", [])) == sig:
			out.append(r)
	return out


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
