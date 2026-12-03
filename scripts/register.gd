extends Interactable
## The register. Interact serves the nearest waiting customer if you have
## what they want. Front (beer) = cheap money, lowers nothing yet; hooks for
## suspicion land here (GDD §5.4).

@export var max_dist := 6.0


func _init() -> void:
	prompt_text = "Налить (E)"


func interact(_player: Node) -> void:
	var c := _nearest_waiting()
	if c == null:
		GameState.say("У кассы пока некого обслуживать")
		return
	var wants: String = c.data.get("wants", "")
	if not GameState.has_item(wants):
		var pname := _pname(wants)
		GameState.say("Нет в наличии: %s — свари в котле" % pname)
		return
	GameState.remove_item(wants)
	var pay := int(c.data.get("pay", 5))
	GameState.add_money(pay)
	GameState.add_suspicion(2.0)  # a sale is a loud transaction
	GameState.say("%s: +%d монет" % [c.data.get("name", "Клиент"), pay])
	c.served()


func _nearest_waiting() -> Node:
	var best: Node = null
	var best_d := max_dist
	for n in get_tree().get_nodes_in_group("customers"):
		if not n.is_waiting():
			continue
		var d := global_position.distance_to(n.global_position)
		if d < best_d:
			best_d = d
			best = n
	return best


func _pname(id: String) -> String:
	return GameData.recipe_by_id(id).get("name", id)
