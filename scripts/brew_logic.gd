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


static func alchemy_turns(combo: Array) -> int:
	## How many hourglass turns a whole combo wants: sum of ingredient boils.
	## Water has none — it is the liquid, not an ingredient.
	var n := 0
	for id in combo:
		n += int(GameData.ingredient(id).get("boils", 0))
	return n


static func brew_alchemy(combo: Array, step_ratios: Array, over_stewed: bool,
		ground: Array = []) -> BrewResult:
	## In-world bench result. step_ratios[i] = turns_done/turns_needed for the
	## i-th ingredient (1.0 when it needs no boiling). Dumping the next thing
	## early drags the mean down; a pot left on the fire adds a purity penalty.
	## ground[i] marks the ingredients crushed in the mortar first: their juice
	## comes out easier, so a half-done step reads closer to a finished one.
	var r := BrewResult.new()
	var total := 0.0
	var n := 0
	for i in step_ratios.size():
		var x := clampf(float(step_ratios[i]), 0.0, 1.0)
		if i < ground.size() and bool(ground[i]):
			x = clampf(x + float(GameData.al("ground_bonus", 0.25)), 0.0, 1.0)
		total += x
		n += 1
	r.strength = total / n if n > 0 else 1.0
	r.purity = 1.0 - (GameData.al("over_stew_penalty", 0.35) if over_stewed else 0.0)
	r.quality = _quality_label(r.strength, r.purity)

	if combo.is_empty():
		return _slop(r, "Пустая склянка", "Там была только вода.")

	var recipe: Dictionary = GameData.recipe_for(combo)
	if recipe.is_empty():
		r.matched = false
		return _slop(r, "Бурда", "Годится только вонять.")

	r.matched = true
	r.type = recipe.get("type", "potion")
	r.product_id = recipe.get("id", "")
	r.product_name = recipe.get("name", "Странное")
	r.effect_text = recipe.get("effect_text", "")

	# Under-boiled or stewed to death: the potion collapses into slop.
	var gate: float = GameData.al("quality_gate", 0.6)
	if r.strength < gate or r.purity < gate:
		r.matched = false
		return _slop(r, "Переваренная бурда", "Не то, но выбросить жалко.")

	var base: int = int(recipe.get("base_price", 15))
	r.price = int(round(base * (0.6 + 0.4 * r.strength) * (0.7 + 0.3 * r.purity)))
	r.ok = true
	return r


static func _slop(r: BrewResult, pname: String, text: String) -> BrewResult:
	r.ok = true
	r.product_id = "slop"
	r.product_name = pname
	r.type = "slop"
	r.price = 1
	r.effect_text = text
	return r


static func closest_recipe(combo: Array) -> Dictionary:
	## Deduction, not gating: given a combo that matches nothing, name the known
	## potion it is closest to and what is still missing. Powers "почти-зелье".
	var best := {}
	var best_score := -1
	var have := {}
	for id in combo:
		have[id] = true
	for rec in GameData.alchemy_recipes():
		var wanted: Array = rec.get("combo", [])
		var common := 0
		for id in wanted:
			if have.has(id):
				common += 1
		var extra := []
		for id in wanted:
			if not have.has(id):
				extra.append(id)
		var score := 0
		if common == combo.size() and extra.size() > 0:
			# combo is a strict subset -> exactly the missing-ingredient case
			score = 1000 - extra.size()
		elif common > 0:
			score = common * 10 - abs(wanted.size() - combo.size())
		if score > best_score:
			best_score = score
			best = {"recipe": rec, "added": extra, "partial": common}
	return best


static func _quality_label(strength: float, purity: float) -> String:
	var score := (strength + purity) * 0.5
	if score >= 0.85:
		return "отличное"
	if score >= 0.6:
		return "чистое"
	if score >= 0.35:
		return "среднее"
	return "мутное"


static func combo_stench(combo: Array, ground: Array = []) -> float:
	## Average stench of ingredients — drives how much suspicion a brew adds.
	## Work done in the mortar smells far less, so it is halved per ground step.
	var total := 0.0
	var n := 0
	for i in combo.size():
		var ing: Dictionary = GameData.ingredient(combo[i])
		if ing.is_empty():
			continue
		var s := float(ing.get("stench", 0.0))
		if i < ground.size() and bool(ground[i]):
			s *= GameData.al("ground_stench_mult", 0.5)
		total += s
		n += 1
	return total / n if n > 0 else 0.0
