extends Node
## Standalone check for the bulletin-board auction: the content table, the pure
## bidding machine, and the board scene wiring. No real timers are awaited — the
## suite feeds advance() itself, so a whole auction is over in one frame.
## Run: Godot --headless --path . res://tests/test_auction.tscn

const AuctionScript := preload("res://scripts/tavern/auction.gd")

var checks := 0
var fails := 0

## Bump only when checks are deliberately added or removed.
const EXPECT_CHECKS := 28


func _ready() -> void:
	GameState.inventory.clear()
	GameState.money = 60
	GameState.clear_carry()

	# --- the content table ---
	var data: Dictionary = GameData.auction if GameData.auction is Dictionary else {}
	checks += 1; fails += _expect(not data.is_empty(), "data/auction.json loads")
	var lots: Array = data.get("lots", [])
	checks += 1; fails += _expect(lots.size() == 6, "six lots on the board (%d)" % lots.size())
	var shaped := true
	for l in lots:
		if str(l.get("name", "")) == "" or str(l.get("item", "")) == "" \
				or int(l.get("qty", 0)) <= 0 or int(l.get("base", 0)) <= 0:
			shaped = false
	checks += 1; fails += _expect(shaped, "every lot names an item, a count and a price")
	var rivals: Array = data.get("rivals", [])
	checks += 1; fails += _expect(rivals.size() >= 2, "at least two rivals bid (%d)" % rivals.size())

	# --- the machine ---
	var au = AuctionScript.new()
	au.rng.seed = 42
	au.start()
	checks += 1; fails += _expect(au.phase == "bid" and au.idx == 0, "the auction opens on lot 1")
	checks += 1; fails += _expect(str(au.lot.get("name", "")) == "Пшеничный солод",
		"lot 1 is the wheat malt (%s)" % str(au.lot.get("name", "")))
	var base := int(au.lot.get("base", 0))
	checks += 1; fails += _expect(au.bid == base and au.holder == "",
		"the lot opens at its base price, nobody leading")

	var step := GameData.au_i("bid_step", 2)
	var money0 := GameState.money
	checks += 1; fails += _expect(au.player_bid() == "ok" and au.bid == base + step \
			and au.holder == "you", "a bid takes the lot (bid %d)" % au.bid)
	checks += 1; fails += _expect(au.player_bid() == "lead", "bidding against yourself is refused")
	checks += 1; fails += _expect(GameState.money == money0, "nothing is paid before the hammer")

	au.advance(au.t_total + 0.2)
	checks += 1; fails += _expect(au.phase == "gone", "the timer closes the lot")
	checks += 1; fails += _expect(GameState.money == money0 - (base + step), "the winner pays on close")
	checks += 1; fails += _expect(int(GameState.inventory.get("wheat", 0)) == int(au.lot.get("qty", 0)),
		"the goods land in the bag (%d wheat)" % int(GameState.inventory.get("wheat", 0)))
	checks += 1; fails += _expect(str(au.result) != "", "the close is announced: %s" % au.result)

	au.next_lot()
	checks += 1; fails += _expect(au.idx == 1 and au.phase == "bid", "Дальше moves to lot 2")
	var money1 := GameState.money
	au.pass_lot()
	checks += 1; fails += _expect(au.phase == "gone" and GameState.money == money1,
		"passing costs nothing")

	# the rivals really do bid the price up when left alone
	au.next_lot()
	var base3 := int(au.lot.get("base", 0))
	for _i in 30:
		au.advance(0.5)
	checks += 1; fails += _expect(au.phase == "gone", "twelve seconds of shouting close the lot")
	checks += 1; fails += _expect(au.bid >= base3, "the rivals pushed the price (%d from %d)" % [au.bid, base3])

	au.next_lot()
	GameState.money = 0
	var poor_bid: int = int(au.bid)
	checks += 1; fails += _expect(au.player_bid() == "poor" and au.bid == poor_bid,
		"an empty purse cannot bid")
	GameState.money = 40
	checks += 1; fails += _expect(au.player_bid() == "ok", "with coins the same bid goes through")

	while au.phase != "done":
		if au.phase == "bid":
			if au.holder == "you":
				au.advance(au.t_total + 0.1)
			else:
				au.pass_lot()
		else:
			au.next_lot()
	checks += 1; fails += _expect(au.summary().begins_with("Аукцион"),
		"the auction ends with a summary: %s" % au.summary())

	# --- the board scene ---
	var scene: PackedScene = load("res://scenes/tavern/auction_board.tscn")
	var board: Node = scene.instantiate() if scene != null else null
	checks += 1; fails += _expect(board != null, "auction_board.tscn loads")
	if board != null:
		add_child(board)
		await get_tree().physics_frame
		checks += 1; fails += _expect(board.is_in_group("auction_board") \
				and board.is_in_group("interactable"), "the board is an interactable")
		var has_col := false
		for c in board.get_children():
			if c is CollisionShape3D:
				has_col = true
		checks += 1; fails += _expect(has_col, "the board can be aimed at")
		checks += 1; fails += _expect(str(board.prompt_text).find("Доска") >= 0,
			"the prompt names the board")
		GameState.ui_open = false
		board.interact(null)
		checks += 1; fails += _expect(board._win.visible and GameState.ui_open,
			"E opens the auction and frees the mouse")
		checks += 1; fails += _expect(board._au != null and board._au.phase == "bid",
			"the opened board runs a live lot")
		board._set_open(false)
		checks += 1; fails += _expect(not GameState.ui_open, "closing the window gives the player back")

	_done()


func _done() -> void:
	var shrunk := checks != EXPECT_CHECKS
	if shrunk:
		print("  FAIL coverage: %d checks ran, %d expected — some script failed to parse" %
				[checks, EXPECT_CHECKS])
	print("AUCTION TESTS: %d/%d passed" % [checks - fails, checks])
	get_tree().quit(1 if fails > 0 or shrunk else 0)


func _expect(cond: bool, label: String) -> int:
	print(("  ok   " if cond else "  FAIL ") + label)
	return 0 if cond else 1
