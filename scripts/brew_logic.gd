class_name BrewLogic
## Pure brewing math — no scene dependencies, easy to tune/test.
## Turns a brew attempt (combo + mini-game scores) into a BrewResult.
## Three quality axes (GDD §5.1):
##   combination -> effect (recipe match)
##   hold 0..1   -> strength  (реакция)
##   timing 0..1 -> purity     (отгон); miss -> slop byproduct, never empty.


class BrewResult:
	var ok := false
	var product_id := ""      # "slop" or a recipe id
	var product_name := ""
	var type := "slop"        # beer | potion | slop
	var strength := 0.0       # 0..1
	var purity := 0.0         # 0..1
	var quality := ""         # label: "бурда" | "чистое" ...
	var price := 0
	var effect_text := ""
	var matched := false      # did combo hit a known recipe


static func brew(combo: Array, hold: float, timing: float) -> BrewResult:
	var r := BrewResult.new()
	r.strength = clampf(hold, 0.0, 1.0)
	r.purity = clampf(timing, 0.0, 1.0)

	var recipe: Dictionary = GameData.recipe_for(combo)
	if recipe.is_empty():
		# Unknown combination -> always slop, but never a wasted run.
		r.ok = true
		r.matched = false
		r.product_id = "slop"
		r.product_name = "Бурда"
		r.type = "slop"
		r.price = 1
		r.quality = _quality_label(r.strength, r.purity)
		r.effect_text = "Годится только вонять."
		return r

	r.matched = true
	r.type = recipe.get("type", "beer")
	r.product_id = recipe.get("id", "")
	r.product_name = recipe.get("name", "Странное")
	r.effect_text = recipe.get("effect_text", "")
	r.quality = _quality_label(r.strength, r.purity)

	# Purity gates whether it's the real product or a spoiled batch.
	# <0.25 purity => botched, becomes slop. Otherwise price scales with quality.
	if r.purity < 0.25:
		r.ok = true
		r.product_id = "slop"
		r.product_name = "Передержанная бурда"
		r.type = "slop"
		r.price = 1
		r.effect_text = "Не то, но выбросить жалко."
		return r

	var base: int = int(recipe.get("base_price", 5))
	var quality_mult := 0.5 + 0.5 * r.purity + 0.5 * r.strength
	r.price = int(round(base * quality_mult))
	r.ok = true
	return r


static func brew_sequence(combo: Array, step_scores: Array, drain_timing: float) -> BrewResult:
	## KCD-style run: each ingredient was boiled to some quality (step_scores ->
	## strength = mean reaction), then a final draw sets purity (drain_timing).
	## A weak draw (<0.25) or wrong order still yields slop, never an empty run.
	var s := 0.0
	for x in step_scores:
		s += float(x)
	var strength := s / step_scores.size() if not step_scores.is_empty() else 0.5
	return brew(combo, strength, drain_timing)


static func _quality_label(strength: float, purity: float) -> String:
	var score := (strength + purity) * 0.5
	if score >= 0.85:
		return "отличное"
	if score >= 0.6:
		return "чистое"
	if score >= 0.35:
		return "среднее"
	return "мутное"


static func combo_stench(combo: Array) -> float:
	## Average stench of ingredients — drives how much suspicion a brew adds.
	var total := 0.0
	var n := 0
	for id in combo:
		var ing: Dictionary = GameData.ingredient(id)
		if not ing.is_empty():
			total += float(ing.get("stench", 0.0))
			n += 1
	return total / n if n > 0 else 0.0
