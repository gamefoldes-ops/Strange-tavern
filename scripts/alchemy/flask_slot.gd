extends Interactable
## One glass in the rack, as a collider of its own. The bench is a big box, so
## without these the crosshair could never land on a single flask: now aiming at
## a glass highlights it, says whether it is empty, and E drains into it.
## The bench makes these at run time from wherever the flasks were placed.

var index := 0
var bench: Node = null


func bind(i: int, host: Node) -> void:
	index = i
	bench = host


func _init() -> void:
	add_to_group("alchemy_flask")
	prompt_text = "Склянка"


func get_prompt() -> String:
	if bench == null or not is_instance_valid(bench):
		return "Склянка"
	var free := int(bench.call("flask_free_at", index))
	if free == 1:
		return "Склянка %d пуста — слей в неё (E)" % (index + 1)
	var id := str(bench.call("flask_potion_at", index))
	var nm := GameData.product_name(id) if id != "" else "зелье"
	return "Склянка %d: %s — забрать (E)" % [index + 1, nm]


## E on an empty glass pours the pot into it; on a filled one takes the potion
## off the rack and frees the glass.
func interact(_player: Node) -> void:
	if bench == null or not is_instance_valid(bench):
		return
	if int(bench.call("flask_free_at", index)) == 0:
		bench.call("flask_take", index)
		return
	bench.call("flask_drain", index)


## Always worth aiming at: the glass is a thing you point at, whether or not it
## can take a pour right now — the prompt says which of the two it is.
func wants_carry() -> bool:
	return true
