extends Interactable
## The register. You sell what you are physically holding: a full mug handed to
## the nearest waiting guest. No mug in hand, no sale — the beer never lives in
## an abstract stock pile. Potions go the other way: an elf (or the odd dwarf)
## waiting at the counter buys the flask it named straight out of the bag.

const Suspicion := preload("res://scripts/tavern/suspicion.gd")
const PotionPressure := preload("res://scripts/tavern/potion_pressure.gd")
const CoinPile := preload("res://scenes/props/coin_pile.tscn")

@export var max_dist := 6.0


func _init() -> void:
	prompt_text = "Касса"
	highlight_enabled = false  # furniture: only small props flash
	add_to_group("register")   # the prologue spotlights the counter at the sale step


func _ready() -> void:
	super()
	_dress_counter()


## The counter is a modelled wooden bar now. It is measured and dropped on the
## floor at the old counter's height (the register is scaled in the level), so
## coins keep landing on the same top. A Counter the author moved or resized in
## the editor wins: PropFit.fit defers to any authored transform.
func _dress_counter() -> void:
	var c := get_node_or_null("Counter") as Node3D
	if c == null:
		return
	if not PropFit.authored(c):
		var gs := global_transform.basis.get_scale()
		PropFit.fit(c, self, absf(gs.y), true)
		# The bar is deeper than the old box and would eat the walkway to the
		# keg rack behind the counter: slide it towards the guests so its back
		# face keeps the old counter's plane (box half depth 0.4 x register scale).
		var bb := PropFit.aabb_of(c)
		var want_back := global_position.z - 0.4 * absf(gs.z)
		c.global_position.z += want_back - bb.position.z
	PropFit.wrap(self, c, PropFit.collider_under(self))


func get_prompt() -> String:
	if GameState.carry == "beer_mug":
		var c := _nearest_waiting(false)
		if c == null:
			return "Гостей у стойки нет"
		if c.order != "beer" and c.order != GameState.carry_style:
			return "%s просит «%s», а в кружке «%s»" 			% [c.data.get("name", "гость"), _pname(c.order), _pname(GameState.carry_style)]
		return "Отдать кружку: %s (E)  ·  +%d пинт" 			% [c.data.get("name", "гость"), int(c.data.get("pay", 5))]
	var p := _nearest_waiting(true)
	if p != null:
		var nm := _pname(p.order)
		if GameState.has_item(p.order):
			return "Продать «%s»: %s (E)  ·  +%d пинт" 				% [nm, p.data.get("name", "гость"), int(p.data.get("pay", 10))]
		return "%s ждёт зелье «%s» — в сумке нет" % [p.data.get("name", "гость"), nm]
	return "Касса: нужна полная кружка"


func interact(_player: Node) -> void:
	if GameState.busy:
		return
	if GameState.carry != "beer_mug":
		var p := _nearest_waiting(true)
		if p != null:
			_sell_potion(p)
			return
		GameState.say("Продаётся только полная кружка — набери её из кега на стеллаже.")
		return
	var c := _nearest_waiting(false)
	if c == null:
		GameState.say("У кассы пока некого обслуживать")
		return
	var cname: String = c.data.get("name", "Клиент")
	var wants: String = c.order
	# "beer" means anything off the taps; a guest may also name a style directly.
	if wants != "beer" and wants != GameState.carry_style:
		GameState.say("%s просит другое: %s" % [cname, _pname(wants)])
		return
	if not GameState.mug_is_good():
		GameState.say("%s отодвигает кружку: «Кислятина!»" % cname)
		return
	# the style in hand is what the guest actually gets: a regular tips when it
	# is his favourite, so it has to survive clear_carry()
	var poured := GameState.carry_style
	GameState.clear_carry()
	var pay := int(c.data.get("pay", 5))
	_pay_on_counter(pay)
	# a beer sale is legal and calms the room: quick service is "отличное
	# обслуживание" (−3), an ordinary but clean order eases the meter too (−2).
	# One sale fires one calming event, never both.
	var full := maxf(1.0, float(c.data.get("patience", 40)))
	if c.patience_left / full >= GameData.sp("great_service_patience", 0.5):
		Suspicion.direct("great_service")
	else:
		Suspicion.direct("good_beer")
	GameState.say("%s кладёт %d монет на стойку" % [cname, pay])
	c.served(true, poured)


## A potion leaves the bag for the buyer at the counter. The dwarves who see it
## remember: a sale to an elf is the worst thing they can see (saw_elf_sale), and
## serving an elf while a dwarf waits for beer is noticed too (ignored_for_elf).
func _sell_potion(c: Node) -> void:
	var cname: String = c.data.get("name", "Клиент")
	var id: String = c.order
	var nm := _pname(id)
	if not GameState.has_item(id):
		GameState.say("%s ждёт «%s» — в сумке такого нет. Свари на алхимическом столе." % [cname, nm])
		return
	GameState.remove_item(id, 1)
	var pay := int(c.data.get("pay", 10))
	_pay_on_counter(pay)
	var at := global_position + Vector3(0.0, 1.1, 0.0)
	Suspicion.report("saw_elf_sale" if c.is_elf() else "saw_potion", at)
	if c.is_elf() and _nearest_waiting(false) != null:
		Suspicion.direct("ignored_for_elf")
	Sfx.play("take_wet", global_position)
	GameState.say("%s: «%s» продано, %d монет на стойке" % [cname, nm, pay])
	PotionPressure.note_sale()
	c.served_with_potion()


## The buyer does not hand over numbers: coins land on the counter and stay
## there until the keeper sweeps them (E on the pile). One heap per spot —
## pay into a pile that already sits within reach instead of stacking meshes.
func _pay_on_counter(pay: int) -> void:
	var at := Vector3(global_position.x + 0.15, _counter_top(), global_position.z - 0.05)
	for n in get_tree().get_nodes_in_group("coin_piles"):
		if n is Node3D and (n as Node3D).global_position.distance_to(at) < 0.8:
			n.add_amount(pay)
			return
	var p := CoinPile.instantiate()
	p.amount = pay
	add_child(p)
	p.global_position = at


## Top face of the counter, measured — any Node3D works (the bar is a glb
## instance now), and the register is scaled (0.575), so a hardcoded height
## would float the coins or sink them into the wood.
func _counter_top() -> float:
	var c := get_node_or_null("Counter") as Node3D
	if c != null:
		var bb := PropFit.aabb_of(c)
		return bb.position.y + bb.size.y
	return global_position.y + 0.575


func _nearest_waiting(potion: bool) -> Node:
	var best: Node = null
	var best_d := max_dist
	for n in get_tree().get_nodes_in_group("customers"):
		if not n.is_waiting():
			continue
		if n.has_method("wants_potion") and n.wants_potion() != potion:
			continue
		var d := global_position.distance_to(n.global_position)
		if d < best_d:
			best_d = d
			best = n
	return best


func _pname(id: String) -> String:
	return GameData.product_name(id)
