extends RefCounted
## Bidding logic for the bulletin board. A pure state machine fed by
## data/auction.json: the window calls advance(dt), its buttons call
## bid()/pass()/next_lot(), and nothing here touches the scene tree — the suite
## can play a whole auction in one frame.
##
## One lot at a time. Every rival starts with a private purse drawn from their
## cap range (a multiple of the base price); they raise until the next bid
## would break it, then drop out. Money moves only when a lot closes, so a bid
## you cancel with "Пас" never costs anything.
## A won lot is carted to the prop that stocks it (props/supply.gd): malt onto
## its sack, yeast into the tub, firewood onto the pile. Only goods no prop in
## the level takes in go into the bag.

const Supply := preload("res://scripts/props/supply.gd")

var rng := RandomNumberGenerator.new()

var lots: Array = []
var rivals: Array = []

var idx := -1
var phase := "idle"      # idle | bid | gone | done
var lot: Dictionary = {}
var bid := 0
var holder := ""         # "" = no bids yet, "you", or a rival's name
var t_left := 0.0
var t_total := 12.0
var result := ""
var log_lines: Array = []
var spent := 0
var won: Array = []

var _caps := {}
var _passed := {}
var _next_rival := 0.0


func _init() -> void:
	var d: Dictionary = GameData.auction if GameData.auction is Dictionary else {}
	lots = d.get("lots", [])
	rivals = d.get("rivals", [])
	t_total = GameData.au("seconds_per_lot", 12.0)


func start() -> void:
	if lots.is_empty():
		return
	idx = 0
	spent = 0
	won.clear()
	log_lines.clear()
	_open()


func advance(dt: float) -> void:
	if phase != "bid":
		return
	t_left -= dt
	_next_rival -= dt
	if t_left <= 0.0:
		t_left = 0.0
		_close()
		return
	if _next_rival <= 0.0:
		_rival_turn()
		_schedule()


## "ok" | "poor" | "lead" (you already hold it) | "closed"
func player_bid(jump := false) -> String:
	if phase != "bid":
		return "closed"
	if holder == "you":
		return "lead"
	var offer := bid + GameData.au_i("jump_step" if jump else "bid_step", 2)
	if GameState.money < offer:
		return "poor"
	bid = offer
	holder = "you"
	_push("Вы: %d" % bid)
	return "ok"


## Give the lot up. The window only offers this while a rival leads.
func pass_lot() -> void:
	if phase != "bid" or holder == "you":
		return
	_close()


func next_lot() -> void:
	if phase != "gone":
		return
	idx += 1
	if idx >= lots.size():
		idx = lots.size() - 1
		phase = "done"
		result = summary()
		return
	_open()


func summary() -> String:
	if won.is_empty():
		return "Аукцион закрыт. Ни одной покупки."
	return "Аукцион закрыт. Куплено: %s. Потрачено %d пинт." % [", ".join(won), spent]


# ---------- internals ----------

func _open() -> void:
	lot = lots[idx]
	bid = int(lot.get("base", 1))
	holder = ""
	phase = "bid"
	t_left = t_total
	result = ""
	_caps.clear()
	_passed.clear()
	for r in rivals:
		var n := str(r.get("name", "?"))
		_caps[n] = int(ceil(float(lot.get("base", 1)) * rng.randf_range(
				float(r.get("cap_min", 1.4)), float(r.get("cap_max", 2.4)))))
	_schedule()
	_push("Лот %d: %s, %d шт. · старт %d пинт" % [
			idx + 1, lot.get("name", ""), int(lot.get("qty", 1)), bid])


func _schedule() -> void:
	_next_rival = rng.randf_range(
			GameData.au("rival_delay_min", 0.9), GameData.au("rival_delay_max", 1.8))


func _rival_turn() -> void:
	var names := _alive(holder)
	if names.is_empty():
		return
	var n: String = names[rng.randi_range(0, names.size() - 1)]
	var step := GameData.au_i("bid_step", 2)
	if rng.randf() < _temper(n):
		step = GameData.au_i("jump_step", 5)
	var offer := bid + step
	if offer > int(_caps.get(n, 0)):
		_passed[n] = true
		_push("%s пасует" % n)
		return
	bid = offer
	holder = n
	_push("%s: %d" % [n, bid])


func _close() -> void:
	phase = "gone"
	if holder == "you":
		if GameState.money >= bid:
			GameState.add_money(-bid)
			var where := Supply.deliver(str(lot.get("item", "")), int(lot.get("qty", 1)))
			spent += bid
			won.append("%s ×%d" % [lot.get("name", ""), int(lot.get("qty", 1))])
			if where != "":
				result = "Лот ваш за %d. %s ×%d привезли %s." % [bid, lot.get("name", ""),
						int(lot.get("qty", 1)), where]
			else:
				result = "Лот ваш за %d. %s — в сумке." % [bid, lot.get("name", "")]
		else:
			result = "Монет не хватило — лот уходит."
	else:
		var who := holder
		holder = ""
		if who != "":
			result = "Ушло: %s за %d." % [who, bid]
		else:
			result = "Лот не продан: ставок не было."
	_push(result)


func _alive(except_name: String) -> Array:
	var out := []
	for r in rivals:
		var n := str(r.get("name", "?"))
		if n == except_name or _passed.get(n, false):
			continue
		if bid >= int(_caps.get(n, 0)):
			continue
		out.append(n)
	return out


func _temper(name: String) -> float:
	for r in rivals:
		if str(r.get("name", "?")) == name:
			return float(r.get("temper", 0.5))
	return 0.5


func _push(s: String) -> void:
	log_lines.append(s)
	while log_lines.size() > 5:
		log_lines.pop_front()
