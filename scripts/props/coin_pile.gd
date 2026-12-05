extends Interactable
## Coins a guest leaves on the counter. Three artist piles of different sizes
## pick the look by amount; E sweeps them into the purse. Money reaches
## GameState only now — that is what makes payment a physical thing on the
## counter instead of a number popping out of a guest's head.

const PILE_H := 0.06
const TIERS := [
	{"min": 1, "max": 3, "node": "Money1"},
	{"min": 4, "max": 8, "node": "Money2"},
	{"min": 9, "max": 9999, "node": "Money3"},
]

var amount := 1
var _tier := ""


func _init() -> void:
	add_to_group("coin_piles")
	prompt_text = "Монеты"


func _ready() -> void:
	super._ready()
	_apply()


func set_amount(n: int) -> void:
	amount = maxi(1, n)
	if is_inside_tree():
		_apply()


func add_amount(n: int) -> void:
	set_amount(amount + n)


func _apply() -> void:
	var pick := "Money1"
	for t in TIERS:
		if amount >= int(t["min"]) and amount <= int(t["max"]):
			pick = str(t["node"])
	for c in get_children():
		if c is Node3D:
			(c as Node3D).visible = c.name == pick
	var model := get_node_or_null(pick) as Node3D
	if model == null or _tier == pick:
		return
	_tier = pick
	PropFit.refit(model, self, PILE_H, true)
	PropFit.wrap(self, model, PropFit.collider_under(self), 1.35)


func get_prompt() -> String:
	return "Собрать %d монет (E)" % amount


func interact(_player: Node) -> void:
	if GameState.busy:
		return
	GameState.add_money(amount)
	Sfx.play("take_dry", global_position)
	GameState.say("Собрано: +%d монет" % amount)
	queue_free()
