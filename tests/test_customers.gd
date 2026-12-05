extends Node
## In-game test for the seating loop: a sold customer takes the tankard, walks to
## a free table, sits, drinks, leaves the empty mug on the plank; the player
## collects it and trades it back at the mug tray for a clean one.
## Run: Godot --headless --path . res://tests/test_customers.tscn

const Customer := preload("res://scripts/customer.gd")
const DialogueBook := preload("res://scripts/tavern/dialogue_book.gd")
const Suspicion := preload("res://scripts/tavern/suspicion.gd")
const PotionPressure := preload("res://scripts/tavern/potion_pressure.gd")
const Regulars := preload("res://scripts/tavern/regulars.gd")
const Story := preload("res://scripts/tavern/story.gd")
const Alibi := preload("res://scripts/tavern/alibi.gd")
const CUSTOMER_SCENE := "res://scenes/customer.tscn"
## Lower bound on how many interactable props the assembled level must expose.
## 28 since the brewing lane removed BeerBarrel1/2 from beer_station.tscn; a drop
## below it means a zone script failed to parse, not a redesign.
const PROPS_FLOOR := 28

var checks := 0
var fails := 0


func _ready() -> void:
	# shrink the waiting phases so the whole flow runs in a few frames
	GameData.tavern["savor_seconds"] = 0.05
	GameData.tavern["drink_seconds"] = 0.05
	GameData.tavern["sip_raise_seconds"] = 0.02
	GameData.tavern["sip_lower_seconds"] = 0.02
	GameData.tavern["chat_line_seconds"] = 0.05
	GameData.tavern["drink_sips"] = 2

	var world: Node = load("res://scenes/main.tscn").instantiate()
	add_child(world)
	for i in 3:
		await get_tree().physics_frame

	var tables: Array = get_tree().get_nodes_in_group("tables")
	var chairs: Array = get_tree().get_nodes_in_group("chairs")
	var tray: Node = get_tree().get_first_node_in_group("mug_tray")
	# 2026-12-05: the sale lane pulled the tray out of the hall, so stage one
	# here — the take/return flow below still needs a tray to trade mugs at.
	if tray == null:
		tray = load("res://scenes/tavern/mug_tray.tscn").instantiate()
		tray.position = Vector3(3, 0, 2)
		world.add_child(tray)
		await get_tree().physics_frame
	var spawner: Node = get_tree().get_first_node_in_group("spawner")
	var player: Node = get_tree().get_first_node_in_group("player")

	checks += 1; fails += _expect(tables.size() >= 1, "tables placed in main.tscn (%d)" % tables.size())
	checks += 1; fails += _expect(chairs.size() >= 2, "chairs placed in main.tscn (%d)" % chairs.size())
	checks += 1; fails += _expect(tray != null, "mug tray available for the take/return flow")
	checks += 1; fails += _expect(spawner != null and player != null, "spawner + player present")
	if tables.is_empty() or chairs.is_empty() or tray == null or spawner == null or player == null:
		_done()
		return

	_check_seats(tables, chairs)
	_check_layout(tables, tray, spawner)

	# --- the tray starts stocked and is an interactable ---
	checks += 1; fails += _expect(tray.is_in_group("interactable"), "tray joins group 'interactable'")
	checks += 1
	# two tankards per table, so every seat can be drinking at once
	var start: int = maxi(1, tables.size()) * 2
	fails += _expect(tray.capacity == start, "tray holds tables × 2 = %d mugs" % start)
	checks += 1; fails += _expect(tray.clean == start, "tray starts full (%d)" % start)

	GameState.clear_carry()
	var start_clean: int = tray.clean

	# --- take a clean mug, then refuse a second one with busy hands ---
	tray.interact(player)
	checks += 1; fails += _expect(GameState.carry == "mug", "tray hands over a clean mug")
	checks += 1; fails += _expect(tray.clean == start_clean - 1, "tray stock dropped by one")
	tray.interact(player)
	checks += 1; fails += _expect(tray.clean == start_clean - 1, "full hands cannot take another mug")
	GameState.clear_carry()

	# --- spawn a customer and put it at the register ---
	checks += 1; fails += _expect(spawner.spawn_one(), "spawner produced a customer")
	await get_tree().physics_frame
	var cust: Node = get_tree().get_nodes_in_group("customers")[0]
	checks += 1; fails += _expect(cust.state == Customer.State.WALK_IN, "customer starts walking in")
	cust.global_position = Vector3(cust._target.x, 0.0, cust._target.z)
	await get_tree().physics_frame
	checks += 1; fails += _expect(cust.is_waiting(), "customer waits at the register")

	# --- the sale: he takes the mug and looks for a table ---
	cust.served(true)
	checks += 1; fails += _expect(cust.state == Customer.State.WALK_TO_TABLE, "sold customer goes to a table")
	var chair: Node = cust.chair
	checks += 1; fails += _expect(chair != null and not chair.is_free(), "a chair got claimed")
	if chair == null:
		_done()
		return
	# teleport onto the seat so the walk ends on the next frame
	cust.global_position = Vector3(chair.global_position.x, 0.0, chair.global_position.z)
	for i in 3:
		await get_tree().physics_frame
	checks += 1; fails += _expect(cust.state == Customer.State.SIT, "customer sat down")
	var body: MeshInstance3D = cust.get_node("Body")
	if cust._gnome == null:
		checks += 1; fails += _expect(body.scale.y < 0.95, "body squashed into a seated torso")
		checks += 1
		var expect_y: float = chair.top_y + body.scale.y * 0.6
		fails += _expect(absf(body.position.y - expect_y) < 0.06,
			"torso rests on the seat plank (y=%.2f, seat=%.2f)" % [body.position.y, chair.top_y])
		checks += 1; fails += _expect(cust._thighs != null, "folded legs appear when seated")
	else:
		# pixel gnomes (the models lane) sink their wrapper onto the plank
		checks += 1; fails += _expect(cust._gnome.is_seated(), "the gnome sits down")
		checks += 1
		var wrap_y: float = cust._gnome._wrap.position.y if cust._gnome._wrap != null else -99.0
		fails += _expect(absf(wrap_y - (chair.top_y - cust._gnome.height * 0.45)) < 0.06,
			"gnome hips rest on the seat plank (y=%.2f, seat=%.2f)" % [wrap_y, chair.top_y])
		checks += 1; fails += _expect(not body.visible, "the placeholder block stays hidden behind the gnome")
	checks += 1; fails += _expect(cust._mug != null, "he holds the tankard while seated")

	# --- finish the drink: mug on the table, chair free, dwarf out ---
	var wait_back: float = GameData.tv("mug_return_seconds", 4.0)
	GameData.tavern["mug_return_seconds"] = 0.5
	var spot: Vector3 = chair.mug_spot()
	for i in 300:
		if not get_tree().get_nodes_in_group("dirty_mugs").is_empty():
			break
		await get_tree().physics_frame
	var mugs: Array = get_tree().get_nodes_in_group("dirty_mugs")
	checks += 1; fails += _expect(mugs.size() == 1, "the empty tankard was left on the table")
	if mugs.is_empty():
		_done()
		return
	var left: Node = mugs[0]
	checks += 1; fails += _expect(left.is_in_group("interactable"), "left mug is pickable")
	checks += 1; fails += _expect(left.global_position.distance_to(spot) < 0.06, "mug left at the table spot")
	checks += 1; fails += _expect(left.global_position.y > 0.55, "mug rests on the tabletop (y=%.2f)" % left.global_position.y)
	checks += 1; fails += _expect(chair.is_free(), "the chair was released after drinking")
	checks += 1; fails += _expect(cust.chair == null, "customer dropped the chair reference")
	checks += 1; fails += _expect(cust.state == Customer.State.LEAVE, "customer is on his way out")
	checks += 1; fails += _expect(cust._mug == null, "no duplicate mug stuck in the dwarf's hand")

	# --- nobody has to collect it: the tankard files itself back ---
	for i in 300:
		if get_tree().get_nodes_in_group("dirty_mugs").is_empty():
			break
		await get_tree().physics_frame
	checks += 1; fails += _expect(get_tree().get_nodes_in_group("dirty_mugs").is_empty(),
		"the used mug returned to the tray by itself")
	checks += 1; fails += _expect(tray.clean == start_clean,
		"tray stock is whole again without a trip (clean=%d)" % tray.clean)
	GameData.tavern["mug_return_seconds"] = wait_back

	# --- a mug in hand can still be traded at the tray by hand ---
	tray.clean = tray.capacity - 1
	var extra: Node = (load("res://scenes/tavern/dirty_mug.tscn") as PackedScene).instantiate()
	world.add_child(extra)
	await get_tree().physics_frame
	extra.global_position = spot
	GameState.clear_carry()
	checks += 1; fails += _expect(GameState.carry == "", "hands empty before picking up")
	extra.interact(player)
	checks += 1; fails += _expect(GameState.carry == "dirty_mug", "used mug picked up")
	tray.interact(player)
	checks += 1; fails += _expect(GameState.carry == "", "tray took the mug back")
	checks += 1; fails += _expect(tray.clean == tray.capacity, "returned mug is clean stock again")
	await get_tree().physics_frame
	checks += 1; fails += _expect(get_tree().get_nodes_in_group("dirty_mugs").is_empty(), "mug gone from the table")
	tray.clean = start_clean

	# --- a wort bucket in hand must not touch the tray ---
	GameState.set_carry("wort", "lager", 0.8)
	tray.interact(player)
	checks += 1; fails += _expect(tray.clean == start_clean, "a wort bucket cannot use the tray")
	checks += 1; fails += _expect(GameState.carry == "wort", "carrying wort survives a tray refusal")
	GameState.clear_carry()

	# --- full tray refuses another mug ---
	tray.clean = tray.capacity
	GameState.set_carry("dirty_mug")
	tray.interact(player)
	checks += 1; fails += _expect(tray.clean == tray.capacity, "a full tray refuses another mug")
	checks += 1; fails += _expect(GameState.carry == "dirty_mug", "the mug stays in hand when the tray is full")
	GameState.clear_carry()
	tray.clean = start_clean

	# --- every seat taken: he still thanks the barkeep and leaves ---
	for c in chairs:
		c.occupant = self
	spawner.spawn_one()
	await get_tree().physics_frame
	var crowd: Array = get_tree().get_nodes_in_group("customers")
	checks += 1; fails += _expect(crowd.size() == 2, "second customer spawned")
	var c2: Node = crowd[1]
	c2.global_position = Vector3(c2._target.x, 0.0, c2._target.z)
	await get_tree().physics_frame
	c2.served(true)
	checks += 1; fails += _expect(c2.state == Customer.State.LEAVE, "no free chair -> leaves anyway")
	checks += 1; fails += _expect(c2.chair == null, "no phantom chair claim when the room is full")
	for c in chairs:
		c.occupant = null

	# --- queue slots follow the people still standing in line ---
	for n in get_tree().get_nodes_in_group("customers"):
		n.queue_free()
	for i in 2:
		await get_tree().physics_frame
	var step: Vector3 = spawner.queue_step
	spawner.spawn_one()
	await get_tree().physics_frame
	var a: Node = get_tree().get_nodes_in_group("customers")[0]
	var slot_a: Vector3 = a._target
	a.global_position = Vector3(slot_a.x, 0.0, slot_a.z)
	await get_tree().physics_frame
	checks += 1; fails += _expect(a.is_waiting(), "first customer waits at his slot")
	spawner.spawn_one()
	await get_tree().physics_frame
	var b: Node = get_tree().get_nodes_in_group("customers")[1]
	checks += 1; fails += _expect(b._target == slot_a + step, "the line packs the next slot behind him")
	a.served(true)
	checks += 1; fails += _expect(not a.in_queue(), "a served customer is out of the line")
	if a.chair != null:
		a.global_position = Vector3(a.chair.global_position.x, 0.0, a.chair.global_position.z)
	for i in 4:
		await get_tree().physics_frame
	spawner.spawn_one()
	await get_tree().physics_frame
	var line3: Array = get_tree().get_nodes_in_group("customers")
	var late: Node = line3[line3.size() - 1]
	checks += 1; fails += _expect(line3.size() == 3, "third customer spawned")
	checks += 1; fails += _expect(late._target == slot_a + step,
		"a seated guest no longer pushes the line a slot further back")

	# --- drag the whole zone like in the editor: the line must follow the counter ---
	var area: Node = world.get_node_or_null("SaleArea")
	checks += 1; fails += _expect(area != null, "SaleArea is in the level to measure the line off")
	if area != null:
		var back: Vector3 = area.position
		area.position = Vector3(2, 0, 1)
		var got: bool = spawner.spawn_one()
		await get_tree().physics_frame
		var line: Array = get_tree().get_nodes_in_group("customers")
		var last: Node = null
		if not line.is_empty():
			last = line[line.size() - 1]
		checks += 1; fails += _expect(got and last != null, "an arrival was placed at the moved counter")
		if last != null:
			# derive the expected origin from the register itself instead of a
			# hardcoded local spot: the sale lane moves it inside the zone from
			# time to time, and the queue is measured off the register.
			var zr: Node3D = area.get_node_or_null("Register") as Node3D
			checks += 1
			fails += _expect(zr != null, "the register rides inside the dragged zone")
			if zr != null:
				checks += 1
				fails += _expect(absf(spawner.queue_start.x - zr.global_position.x) < 0.01,
					"the queue follows the dragged counter (origin x=%.2f)" % spawner.queue_start.x)
				checks += 1
				fails += _expect(absf(spawner.queue_start.z - (zr.global_position.z + spawner.queue_gap)) < 0.01,
					"the standing gap to the counter stays %.2f m (origin z=%.2f)" % [
						spawner.queue_gap, spawner.queue_start.z])
		area.position = back

	# --- two guests never stand inside each other ---
	for n in get_tree().get_nodes_in_group("customers"):
		n.queue_free()
	for i in 2:
		await get_tree().physics_frame
	spawner.spawn_one()
	spawner.spawn_one()
	await get_tree().physics_frame
	var pair: Array = get_tree().get_nodes_in_group("customers")
	checks += 1; fails += _expect(pair.size() == 2, "two guests spawned for the overlap check")
	if pair.size() == 2:
		var same: Vector3 = spawner.queue_start
		pair[0].global_position = same
		pair[1].global_position = same
		for i in 45:
			await get_tree().physics_frame
		var apart: float = Vector2(pair[0].global_position.x - pair[1].global_position.x,
			pair[0].global_position.z - pair[1].global_position.z).length()
		checks += 1; fails += _expect(apart >= 0.35, "they stepped apart on their own (%.2f m)" % apart)
	for n in get_tree().get_nodes_in_group("customers"):
		n.queue_free()
	await get_tree().physics_frame

	# --- what the seated guests say, and how the tankard empties ---
	await _check_dialogue(spawner, chairs)

	await _check_regulars(spawner)
	await _check_police_reaction(spawner)
	await _check_story(spawner)

	_done()


## Smoke test for the room layout: guests furniture must not end up inside a
## brewing or sale prop. Other agents edit this scene, so the check pays off the
## moment somebody drops a shelf onto a table.
func _check_layout(tables: Array, tray: Node, spawner: Node) -> void:
	var props := []
	for n in get_tree().get_nodes_in_group("interactable"):
		if n.is_in_group("mug_tray") or n.is_in_group("tables") or n.is_in_group("dirty_mugs"):
			continue
		if n is Node3D:
			props.append(n)
	# A zone whose script stops parsing still loads, just without its groups, so its
	# props fall out of this loop and every check below quietly disappears. The floor
	# turns that into a loud failure; it is a floor on purpose, other chats keep adding
	# props and the count only has to go up.
	checks += 1
	fails += _expect(props.size() >= PROPS_FLOOR,
		"%d interactable props in the level (floor %d) — below it a zone script failed to parse" % [
			props.size(), PROPS_FLOOR])
	for t in tables:
		for p in props:
			var d: float = Vector2(t.global_position.x - p.global_position.x,
				t.global_position.z - p.global_position.z).length()
			var need: float = _radius(t) + _radius(p) - 0.2
			checks += 1
			fails += _expect(d >= need, "%s clear of %s (%.2f m, need %.2f)" % [t.name, p.name, d, need])
	for p in props:
		var d2: float = Vector2(tray.global_position.x - p.global_position.x,
			tray.global_position.z - p.global_position.z).length()
		checks += 1
		fails += _expect(d2 >= 0.7, "mug tray %.2f m from %s" % [d2, p.name])
	var step: Vector3 = spawner.queue_step
	for k in 3:
		var slot: Vector3 = spawner.queue_start + step * k
		for p in props:
			var d3: Vector3 = slot - p.global_position
			checks += 1
			fails += _expect(Vector2(d3.x, d3.z).length() >= 0.6,
				"queue slot %d clear of %s (%.2f m)" % [k, p.name, Vector2(d3.x, d3.z).length()])


func _radius(n: Node3D) -> float:
	var bb: AABB = PropFit.aabb_of(n)
	return maxf(bb.size.x, bb.size.z) * 0.5


func _check_seats(tables: Array, chairs: Array) -> void:
	for c in chairs:
		checks += 1; fails += _expect(c.table != null, "%s bound to its table" % c.name)
		if c.table == null:
			continue
		checks += 1
		fails += _expect(c.top_y > 0.25 and c.top_y < 0.7, "%s seat at sane height (%.2f m)" % [c.name, c.top_y])
		var tc: Vector3 = c.pair_centre
		if tc == Vector3.INF:
			tc = c.table.center_point() if c.table.has_method("center_point") else c.table.global_position
		var d: float = Vector2(c.global_position.x - tc.x, c.global_position.z - tc.z).length()
		var model: Node3D = c.table.get_node_or_null("Model")
		var widest := 0.0
		if model != null:
			var tbl: AABB = PropFit.aabb_of(model)
			widest = maxf(tbl.size.x, tbl.size.z)
		checks += 1
		fails += _expect(widest <= 0.0 or d > widest * 0.46,
			"%s clears the tabletop edge (d=%.2f, table %.2f m)" % [c.name, d, widest])
		checks += 1
		var away: Vector3 = tc - c.global_position
		away.y = 0.0
		away = away.normalized()
		fails += _expect(away.dot(c.facing) > 0.9, "%s faces the table" % c.name)
	var t0: Node = tables[0]
	var m0: Node3D = t0.get_node_or_null("Model")
	if m0 == null:
		return
	var tb: AABB = PropFit.aabb_of(m0)
	checks += 1; fails += _expect(absf(tb.size.y - 0.74) < 0.25, "table ~0.74 m tall (%.2f)" % tb.size.y)
	# the tables are hand-placed models now, so the exact width is the author's
	# call; the guard is against a broken fit (a 2.7 m banquet table)
	checks += 1; fails += _expect(tb.size.x > 0.8 and tb.size.x < 1.8,
		"table footprint sane (%.2f m wide)" % tb.size.x)
	checks += 1; fails += _expect(absf(t0.top_y - (tb.position.y + tb.size.y)) < 0.05,
		"table top_y matches the fitted model")


## Seated chatter: only triggers the game can gate on may speak, the tier follows
## GameState.suspicion live, and the tankard empties gulp by gulp.
func _check_dialogue(spawner: Node, chairs: Array) -> void:
	for g in ["order_success", "order_delivered", "service_failed", "suspicion_rising", "suspicion_high",
			"elf_secret_contact", "elf_investigation",
			"police_arrival", "police_question", "police_resolution", "police_search", "alibi_check",
			"heir_quest", "incubator_quest", "decode_auction_quest", "trade_negotiation"]:
		checks += 1
		fails += _expect(not DialogueBook.pool(g).is_empty(), "dialogue pool '%s' loaded from data" % g)
	for g in ["quest_context"]:
		checks += 1
		fails += _expect(DialogueBook.pool(g).is_empty(), "unimplemented trigger '%s' stays silent" % g)
	checks += 1; fails += _expect(DialogueBook.chatter_group(0.0) == "order_success", "calm town: guests praise the beer")
	checks += 1; fails += _expect(DialogueBook.chatter_group(30.0) == "suspicion_rising", "mid suspicion: rumors")
	checks += 1; fails += _expect(DialogueBook.chatter_group(80.0) == "suspicion_high", "high suspicion: accusations")

	for n in get_tree().get_nodes_in_group("customers"):
		n.queue_free()
	for c in chairs:
		c.occupant = null
	for i in 2:
		await get_tree().physics_frame
	# hold the guest at the table long enough to drive the tiers by hand
	var chat_back: float = GameData.tv("chat_line_seconds", 2.6)
	var sip_back: float = GameData.tv("drink_seconds", 1.0)
	GameData.tavern["chat_line_seconds"] = 60.0
	GameData.tavern["drink_seconds"] = 60.0
	GameState.set_suspicion(0.0)
	spawner.spawn_one()
	await get_tree().physics_frame
	var g: Node = get_tree().get_nodes_in_group("customers")[0]
	g.global_position = Vector3(g._target.x, 0.0, g._target.z)
	await get_tree().physics_frame
	g.served(true)
	if g.chair != null:
		g.global_position = Vector3(g.chair.global_position.x, 0.0, g.chair.global_position.z)
	for i in 4:
		await get_tree().physics_frame
	checks += 1
	fails += _expect(g.state == Customer.State.SIT or g.state == Customer.State.DRINK,
		"guest stays seated for the dialogue check")
	checks += 1; fails += _expect(_said_in(g, "order_success"), "a calm guest speaks a line from the joy pool")
	checks += 1
	fails += _expect(g._bubble.width > 0.0 and g._bubble.autowrap_mode != 0,
		"the dialogue window wraps long lines instead of stretching")

	GameState.set_suspicion(30.0)
	await get_tree().physics_frame
	checks += 1; fails += _expect(g._speech != null and g._witness != null,
		"speech and witness live in their own child nodes")
	checks += 1; fails += _expect(g._speech.tier_group == "suspicion_rising", "rising suspicion switches the seated chatter")
	checks += 1; fails += _expect(_said_in(g, "suspicion_rising"), "he now speaks a rumor line")
	GameState.set_suspicion(85.0)
	await get_tree().physics_frame
	checks += 1; fails += _expect(_said_in(g, "suspicion_high"), "high suspicion makes him accuse the barkeep")

	# what the guest saw himself counts as much as the town's meter
	GameState.set_suspicion(0.0)
	g.personal_suspicion = 30.0
	g.on_memory_changed()
	await get_tree().physics_frame
	checks += 1; fails += _expect(g._speech.memory() >= 30.0, "a guest's own memory feeds the chatter tier")
	checks += 1; fails += _expect(_said_in(g, "suspicion_rising"), "a witness whispers rumors at a calm counter")
	g.personal_suspicion = 0.0
	g.on_memory_changed()
	# the mark over the head is the witness node's glyph
	g.show_alert("question")
	await get_tree().physics_frame
	checks += 1; fails += _expect(g.alert_text() == "?", "the witness mark pops over the head")
	g._witness.set("_alert_kind", "")
	# the path the register and the bench use: a witness call lands in the child
	g.witness_type = "undercover"   # notice 1.0, so the check is deterministic
	g.personal_suspicion = 0.0
	var w: float = g.witness("saw_potion", g.global_position + Vector3(0.0, 1.5, 0.0), 5.0)
	checks += 1; fails += _expect(w > 0.0 and g.personal_suspicion > 0.0,
		"a witness call is recorded through the forwarder (w=%.2f)" % w)
	GameState.set_suspicion(85.0)
	await get_tree().physics_frame

	if g._foam != null:
		var total: int = GameData.tv_i("drink_sips", 3)
		g._sips_left = total
		g._gulp()
		var y_full: float = g._foam.position.y
		g._sips_left = total - 1
		g._gulp()
		var y_half: float = g._foam.position.y
		g._sips_left = 0
		g._gulp()
		checks += 1
		fails += _expect(y_half < y_full, "the beer level drops with a gulp (%.3f -> %.3f)" % [y_full, y_half])
		checks += 1; fails += _expect(not g._foam.visible, "an empty tankard shows no beer left")
	var said: Array = g._speech.used.duplicate()
	checks += 1; fails += _expect(said.size() >= 3, "several lines over one visit (%d)" % said.size())
	var uniq := {}
	for id in said:
		uniq[id] = true
	checks += 1; fails += _expect(uniq.size() == said.size(), "no line repeated within one visit")

	GameState.set_suspicion(0.0)
	GameData.tavern["chat_line_seconds"] = chat_back
	GameData.tavern["drink_seconds"] = sip_back
	g.queue_free()

	# --- the threshold lives in one place: data/suspicion.json ---
	var tiers: Array = GameData.suspicion.get("tiers", [])
	checks += 1; fails += _expect(tiers.size() >= 3, "suspicion tiers exist in data/suspicion.json")
	if tiers.size() >= 3:
		checks += 1
		fails += _expect(DialogueBook.chatter_group(float(tiers[1]["from"])) == "suspicion_rising"
				and DialogueBook.chatter_group(float(tiers[2]["from"])) == "suspicion_high",
			"chatter tiers follow the suspicion tier table")
	checks += 1; fails += _expect(not GameData.tavern.has("suspicion_rising"),
		"no duplicate suspicion thresholds left in tavern.json")

	# --- client weights steer the pick; a full hall turns an arrival away ---
	var w_pool := [{"name": "never", "weight": 0.0}, {"name": "always", "weight": 1.0}]
	var w_ok := true
	for i in 20:
		if str(spawner._pick(w_pool)["name"]) != "always":
			w_ok = false
	checks += 1; fails += _expect(w_ok, "client weights steer the pick (zero weight never wins)")

	for n in get_tree().get_nodes_in_group("customers"):
		n.queue_free()
	for i in 2:
		await get_tree().physics_frame
	var limit: int = GameData.tv_i("crowd_max", 3)
	var filled := 0
	for i in limit:
		if spawner.spawn_one():
			filled += 1
	checks += 1; fails += _expect(filled == limit, "the hall takes crowd_max guests (%d)" % limit)
	checks += 1; fails += _expect(not spawner.spawn_one(), "a full hall refuses another arrival")
	for n in get_tree().get_nodes_in_group("customers"):
		n.queue_free()
	await get_tree().physics_frame

	# --- a guest names a style only when the tavern actually has it on tap ---
	var rack: Node = get_tree().get_first_node_in_group("keg_rack")
	checks += 1; fails += _expect(rack != null, "keg rack in the level for the tap check")
	if rack != null:
		var style_back: float = GameData.tv("style_ask_chance", 0.7)
		checks += 1; fails += _expect(rack.cheat_place("honey_brew", 0.9),
			"a keg of honey_brew stands on the rack")
		GameData.tavern["style_ask_chance"] = 1.0
		var known := {}
		for n in get_tree().get_nodes_in_group("customers"):
			known[n.get_instance_id()] = true
		var spawned: bool = spawner.spawn_one()
		var fresh: Node = null
		for n in get_tree().get_nodes_in_group("customers"):
			if not known.has(n.get_instance_id()):
				fresh = n
		checks += 1; fails += _expect(spawned and fresh != null, "a guest walks in with beer on tap")
		if fresh != null:
			checks += 1; fails += _expect(fresh.order == "honey_brew",
				"he orders the style that is on tap (%s)" % fresh.order)
			checks += 1; fails += _expect(fresh._bubble.text.contains("Медовуха"),
				"the bubble names the style he wants")
			fresh.queue_free()
		# empty rack: he falls back to plain beer, any style will do
		for k in rack.placed_kegs():
			k.servings_left = 0
		GameData.tavern["style_ask_chance"] = 0.0
		await get_tree().physics_frame
		known.clear()
		for n in get_tree().get_nodes_in_group("customers"):
			known[n.get_instance_id()] = true
		spawner.spawn_one()
		fresh = null
		for n in get_tree().get_nodes_in_group("customers"):
			if not known.has(n.get_instance_id()):
				fresh = n
		checks += 1; fails += _expect(fresh != null and fresh.order == "beer",
			"with the rack empty he just asks for beer")
		if fresh != null:
			fresh.queue_free()
		GameData.tavern["style_ask_chance"] = style_back
		await get_tree().physics_frame

	# --- frequent potion sales raise the meter; a beer sale eases it ---
	checks += 1; fails += _expect(GameData.suspicion.has("potion_pressure"),
		"potion pressure numbers live in data/suspicion.json")
	PotionPressure.reset()
	GameState.set_suspicion(10.0)
	checks += 1; fails += _expect(not PotionPressure.note_sale(), "one potion sale is still business as usual")
	checks += 1; fails += _expect(not PotionPressure.note_sale(), "a second one does not start rumors yet")
	checks += 1; fails += _expect(PotionPressure.note_sale(), "the sale that fills the window tips the meter")
	var step: float = float(GameData.suspicion["potion_pressure"]["suspicion"])
	checks += 1; fails += _expect(absf(GameState.suspicion - (10.0 + step)) < 0.01,
		"the meter took exactly the configured step (%.0f now)" % GameState.suspicion)
	checks += 1; fails += _expect(Suspicion.delta_of("good_beer") < 0.0,
		"a clean beer sale is a calming event in the table")
	GameState.set_suspicion(20.0)
	Suspicion.direct("good_beer")
	checks += 1; fails += _expect(GameState.suspicion < 20.0, "a beer sale lowers the bar")
	GameState.set_suspicion(0.0)
	Suspicion.direct("good_beer")
	checks += 1; fails += _expect(GameState.suspicion == 0.0, "the bar never dips below zero")
	PotionPressure.reset()

	# --- the bar on screen reads the same meter ---
	var MeterScript := preload("res://scripts/ui/suspicion_meter.gd")
	var meter: CanvasLayer = MeterScript.new()
	add_child(meter)
	await get_tree().process_frame
	GameState.set_suspicion(45.0)
	checks += 1; fails += _expect(meter._label.text.contains("Доносы"),
		"the meter names the tier at 45%% (%s)" % meter._label.text)
	checks += 1; fails += _expect(absf(meter._bar.value - 45.0) < 0.01, "the bar fills to the meter value")
	GameState.set_suspicion(85.0)
	checks += 1; fails += _expect(meter._fill.bg_color == MeterScript.TIER_COLORS[4],
		"the bar colour follows the tier")
	GameState.set_suspicion(0.0)
	meter.queue_free()

	# --- elves walk in on their own; they whisper or get nervous by tier ---
	for n in get_tree().get_nodes_in_group("customers"):
		n.queue_free()
	await get_tree().physics_frame
	checks += 1; fails += _expect(GameData.tv("elf_chance", 0.0) > 0.0,
		"elf_chance lets elves join the timed arrivals")
	GameState.set_suspicion(0.0)
	spawner.spawn_elf()
	await get_tree().physics_frame
	var elf: Node = null
	for n in get_tree().get_nodes_in_group("customers"):
		if n.has_method("is_elf") and n.is_elf():
			elf = n
	checks += 1; fails += _expect(elf != null, "spawn_elf puts an elf in the hall")
	if elf != null:
		var elf_skin: Node = elf.get_node_or_null("Gnome")
		var elf_ok: bool = elf_skin != null and elf_skin.has_method("has_body") \
			and bool(elf_skin.call("has_body")) and str(elf_skin.get("model_id")) == "elf"
		checks += 1; fails += _expect(elf_ok,
			"the elf wears the robed ELF model, not the placeholder block")
		checks += 1; fails += _expect(elf._elf_ask_group() == "elf_secret_contact",
			"a calm room: the elf asks quietly (%s)" % elf._elf_ask_group())
		checks += 1; fails += _expect(_text_from(elf._order_line, "elf_secret_contact"),
			"the ask line comes from the secret-contact pool")
		GameState.set_suspicion(65.0)
		await get_tree().physics_frame
		checks += 1; fails += _expect(elf._elf_ask_group() == "elf_investigation",
			"a watched tavern makes the elf nervous")
		GameState.set_suspicion(0.0)
		# a guard in the hall scares the elf off the counter
		elf.global_position = Vector3(elf._target.x, 0.0, elf._target.z)
		await get_tree().physics_frame
		var stub := Node3D.new()
		stub.add_to_group("police_officers")
		add_child(stub)
		var flee_back: float = GameData.tv("elf_flee_chance", 0.35)
		GameData.tavern["elf_flee_chance"] = 100.0
		await get_tree().physics_frame
		await get_tree().physics_frame
		checks += 1; fails += _expect(elf.state == Customer.State.LEAVE,
			"an elf bolts while a guard stands in the hall")
		GameData.tavern["elf_flee_chance"] = flee_back
		stub.queue_free()
		elf.queue_free()
		await get_tree().physics_frame

	# --- crossing a police tier sends exactly one guard per crossing ---
	# the spawner's own watch listens to the meter, like in a real run
	var live_back: bool = GameState.customers_enabled
	GameState.customers_enabled = true
	GameState.set_suspicion(0.0)
	await get_tree().physics_frame
	GameState.set_suspicion(45.0)
	await get_tree().physics_frame
	var guards: Array = get_tree().get_nodes_in_group("police_officers")
	checks += 1; fails += _expect(guards.size() >= 1, "crossing 40%% sends a guard (%d)" % guards.size())
	for off in guards:
		off.queue_free()
	await get_tree().physics_frame
	GameState.set_suspicion(50.0)
	await get_tree().physics_frame
	checks += 1; fails += _expect(get_tree().get_nodes_in_group("police_officers").is_empty(),
		"a further rise inside the same tier sends no second guard")

	# --- the watch: a queued visit re-reads the meter, repeats follow the tier ---
	var watch: Node = get_tree().get_first_node_in_group("police_watch")
	checks += 1; fails += _expect(watch != null, "the spawner runs its own police watch")
	if watch != null:
		GameState.set_suspicion(65.0)
		await get_tree().physics_frame
		var first: Array = get_tree().get_nodes_in_group("police_officers")
		checks += 1; fails += _expect(first.size() == 1 and str(first[0].mode) == "search",
			"crossing 60 sends a search")
		GameState.set_suspicion(85.0)          # a higher tier while he is inside
		await get_tree().physics_frame
		GameState.set_suspicion(45.0)          # the tavern calmed while he talked
		await get_tree().physics_frame
		for off in get_tree().get_nodes_in_group("police_officers"):
			off.queue_free()
		await get_tree().physics_frame
		await get_tree().physics_frame
		var next_guard: Array = get_tree().get_nodes_in_group("police_officers")
		checks += 1; fails += _expect(next_guard.size() == 1 and str(next_guard[0].mode) == "check",
			"the queued visit re-reads the calmed meter (check, not search)")
		for off in next_guard:
			off.queue_free()
		await get_tree().physics_frame
		GameState.customers_enabled = false
		var cfg: Dictionary = GameData.suspicion.get("police", {})
		GameState.set_suspicion(45.0)
		checks += 1; fails += _expect(watch._repeat_seconds(cfg) == 45.0,
			"a plain check tier repeats every 45 s")
		GameState.set_suspicion(85.0)
		checks += 1; fails += _expect(watch._repeat_seconds(cfg) == 25.0,
			"the watch tier repeats every 25 s")
		GameState.set_suspicion(100.0)
		checks += 1; fails += _expect(watch._repeat_seconds(cfg) == 15.0,
			"the urgent tier repeats every 15 s")
		watch._repeats = 0
		var allowed_at_0: bool = watch._repeat_allowed(cfg)
		watch._repeats = 99
		checks += 1; fails += _expect(allowed_at_0 and not watch._repeat_allowed(cfg),
			"repeat visits stop at the repeat_limit")
		GameState.customers_enabled = true
		GameState.set_suspicion(0.0)
		await get_tree().physics_frame
	GameState.customers_enabled = live_back
	GameState.set_suspicion(0.0)
	await get_tree().physics_frame

	# --- the search verdict: flasks in the bag are evidence ---
	var guard: Node3D = preload("res://scripts/tavern/police_officer.gd").new()
	add_child(guard)
	guard.setup(Vector3(2, 0, 2), Vector3(3, 0, 3), "search")
	await get_tree().physics_frame
	checks += 1; fails += _expect(guard._gnome != null and str(guard._gnome.model_id) == "police",
		"the guard walks in as the police gnome model")
	GameState.inventory.clear()
	GameState.set_suspicion(50.0)
	var clean_verdict: String = guard.judge()
	checks += 1; fails += _expect(clean_verdict == "clean" and absf(GameState.suspicion - 25.0) < 0.01,
		"an empty bag: the search finds nothing and the meter drops (%.0f)" % GameState.suspicion)
	var potion_id := ""
	for r in GameData.alchemy_recipes():
		if str(r.get("type", "")) == "potion":
			potion_id = str(r.get("id", ""))
			break
	GameState.add_item(potion_id, 2)
	GameState.set_suspicion(10.0)
	var dirty_verdict: String = guard.judge()
	checks += 1; fails += _expect(dirty_verdict == "dirty" and absf(GameState.suspicion - 60.0) < 0.01,
		"two flasks: evidence found, +50 (%.0f)" % GameState.suspicion)
	checks += 1; fails += _expect(guard.evidence_in_bag() == 2, "the bag count sees both flasks")
	GameState.remove_item(potion_id, 2)
	GameState.set_suspicion(0.0)
	guard.queue_free()

	# --- the 40 tier is a check: a clean look calms, a flask only warns ---
	var checker: Node3D = preload("res://scripts/tavern/police_officer.gd").new()
	add_child(checker)
	checker.setup(Vector3(2, 0, 2), Vector3(3, 0, 3), "check")
	await get_tree().physics_frame
	GameState.inventory.clear()
	GameState.set_suspicion(40.0)
	Alibi.reset()
	var v1: String = checker.judge()
	checks += 1; fails += _expect(v1 == "clean" and absf(GameState.suspicion - 30.0) < 0.01,
		"a clean check at 40 calms the meter (%.0f)" % GameState.suspicion)
	GameState.add_item(potion_id, 1)
	GameState.set_suspicion(40.0)
	var v2: String = checker.judge()
	checks += 1; fails += _expect(v2 == "warning" and absf(GameState.suspicion - 45.0) < 0.01,
		"a flask earns a warning that still leaves a trace (+5)")
	# a guest served at the counter vouches for that order: the warning is dropped
	var buddy: Node = (load(CUSTOMER_SCENE) as PackedScene).instantiate()
	add_child(buddy)
	buddy.setup(_client("bruno"), Vector3(5, 0, 5), Vector3(5, 0, 5))
	await get_tree().physics_frame
	buddy.served(true, "lager")
	checks += 1; fails += _expect(Alibi.voucher() == buddy, "a served guest becomes the alibi voucher")
	GameState.set_suspicion(40.0)
	var v3: String = checker.judge()
	checks += 1; fails += _expect(v3 == "alibi" and absf(GameState.suspicion - 25.0) < 0.01,
		"the alibi clears the warning (−15)")
	GameState.set_suspicion(40.0)
	var v4: String = checker.judge()
	checks += 1; fails += _expect(v4 == "warning", "one service buys one alibi, the voucher is spent")
	buddy.personal_suspicion = 15.0
	Alibi.note_service(buddy)
	GameState.set_suspicion(40.0)
	var v5: String = checker.judge()
	checks += 1; fails += _expect(v5 == "warning",
		"a guest who remembers something illegal cannot vouch")
	buddy.queue_free()
	GameState.remove_item(potion_id, 1)
	GameState.set_suspicion(0.0)
	checker.queue_free()
	await get_tree().physics_frame


## Regulars (clients.json): the hall remembers the service — a fast pour in the
## favourite style pays a tip, an unpaid wait costs him a few arrivals.
func _check_regulars(spawner: Node) -> void:
	Regulars.reset()
	GameState.set_suspicion(0.0)
	for n in get_tree().get_nodes_in_group("customers"):
		n.queue_free()
	for i in 2:
		await get_tree().physics_frame

	var bruno := _client("bruno")
	checks += 1; fails += _expect(not bruno.is_empty() and bool(bruno.get("regular", false)),
		"bruno is a regular in data/clients.json")
	checks += 1; fails += _expect(str(bruno.get("fav_style", "")) == "lager",
		"bruno's favourite is the lager")
	checks += 1; fails += _expect(GameData.tv_i("regular_tip", 0) > 0,
		"the tip lives in data/tavern.json")
	checks += 1; fails += _expect(Regulars.weight_of(bruno) >= 1.0, "a fresh regular walks in as usual")

	Regulars.on_offended(bruno)
	checks += 1; fails += _expect(Regulars.weight_of(bruno) == 0.0,
		"an offended regular sits out the next arrivals")
	var plain := {"id": "plain", "weight": 1.0}
	var picked_bruno := false
	for i in 20:
		if str(spawner._pick([bruno, plain]).get("id", "")) == "bruno":
			picked_bruno = true
	checks += 1; fails += _expect(not picked_bruno, "the spawner never picks a sulking regular")
	for i in GameData.tv_i("regular_sulk_arrivals", 3):
		Regulars.note_arrival()
	checks += 1; fails += _expect(Regulars.weight_of(bruno) >= 1.0,
		"after a few new faces he comes back")
	Regulars.on_offended(bruno)
	for i in GameData.tv_i("regular_sulk_arrivals", 3):
		Regulars.note_arrival()
	Regulars.on_offended(bruno)
	for i in GameData.tv_i("regular_sulk_arrivals", 3):
		Regulars.note_arrival()
	checks += 1; fails += _expect(Regulars.weight_of(bruno) == 0.0,
		"the second insult keeps him away for good")
	Regulars.reset()
	checks += 1; fails += _expect(Regulars.weight_of(bruno) >= 1.0, "a new run forgets the old grudge")

	# a fast pour of his favourite: coins on top of the price
	checks += 1; fails += _expect(spawner._spawn(bruno.duplicate(), false, false),
		"the regular walks up to the counter")
	await get_tree().physics_frame
	var reg: Node = _last_customer()
	if reg == null:
		return
	checks += 1; fails += _expect(reg._order_line.contains("любит"),
		"the bubble names the regular's favourite style")
	reg.global_position = Vector3(reg._target.x, 0.0, reg._target.z)
	await get_tree().physics_frame
	var money_before: int = GameState.money
	reg.served(true, "lager")
	var tip: int = GameData.tv_i("regular_tip", 4)
	checks += 1; fails += _expect(GameState.money == money_before + tip,
		"fast service in his style pays a tip (%d -> %d)" % [money_before, GameState.money])
	checks += 1; fails += _expect(Regulars.is_fond(bruno), "the regular remembers the good pour")
	reg.queue_free()
	await get_tree().physics_frame

	# slow service in the wrong style: no coins for that
	spawner._spawn(bruno.duplicate(), false, false)
	await get_tree().physics_frame
	var slow: Node = _last_customer()
	if slow != null:
		slow.global_position = Vector3(slow._target.x, 0.0, slow._target.z)
		await get_tree().physics_frame
		money_before = GameState.money
		slow.patience_left = slow._patience_full * 0.1
		slow.served(true, "dark_ale")
		checks += 1; fails += _expect(GameState.money == money_before,
			"a slow pour in the wrong style earns no tip")
		slow.queue_free()
		await get_tree().physics_frame

	# the real offence path: leaving him in line costs him a few arrivals
	spawner._spawn(bruno.duplicate(), false, false)
	await get_tree().physics_frame
	var off: Node = _last_customer()
	if off != null:
		off.global_position = Vector3(off._target.x, 0.0, off._target.z)
		await get_tree().physics_frame
		off.impatient()
		checks += 1; fails += _expect(Regulars.weight_of(bruno) == 0.0,
			"a walked-out regular sulks through the customer path")
		off.queue_free()
	for n in get_tree().get_nodes_in_group("customers"):
		n.queue_free()
	Regulars.reset()
	await get_tree().physics_frame


## Guards in the hall: the room goes quiet, the pints go down faster and a
## waiting dwarf slips out of the line instead of being written down.
func _check_police_reaction(spawner: Node) -> void:
	GameState.set_suspicion(0.0)
	for n in get_tree().get_nodes_in_group("customers"):
		n.queue_free()
	for i in 2:
		await get_tree().physics_frame
	checks += 1; fails += _expect(GameData.tv("police_haste", 0.0) > 1.0,
		"the hall's haste factor is tuned in data")
	var cop := Node3D.new()
	cop.add_to_group("police_officers")
	add_child(cop)
	spawner.spawn_one()
	await get_tree().physics_frame
	var dw: Node = null
	for n in get_tree().get_nodes_in_group("customers"):
		if not (n.has_method("is_elf") and n.is_elf()):
			dw = n
	checks += 1; fails += _expect(dw != null, "a dwarf waits at the counter")
	if dw == null:
		cop.queue_free()
		return
	dw.global_position = Vector3(dw._target.x, 0.0, dw._target.z)
	await get_tree().physics_frame
	checks += 1; fails += _expect(dw.police_present(), "the guest reads the guard in the hall")
	checks += 1; fails += _expect(absf(dw._police_haste() - GameData.tv("police_haste", 2.0)) < 0.01,
		"a guard hurries the pint")
	dw._bubble.visible = true
	dw._speech.chatter()
	checks += 1; fails += _expect(not dw._bubble.visible,
		"the room falls silent while the guard stands there")
	var leave_back: float = GameData.tv("police_leave_chance", 0.12)
	GameData.tavern["police_leave_chance"] = 100.0
	await get_tree().physics_frame
	checks += 1; fails += _expect(dw.state == Customer.State.LEAVE,
		"a waiting dwarf slips out rather than be written down")
	GameData.tavern["police_leave_chance"] = leave_back
	cop.queue_free()
	await get_tree().physics_frame
	checks += 1; fails += _expect(dw._police_haste() == 1.0, "the room relaxes once the guard is gone")
	dw.queue_free()
	await get_tree().physics_frame


## Story visitors (data/story_guests.json): scheduled once a day, they speak
## their own corpus group, ask for a named potion and pay a premium.
func _check_story(spawner: Node) -> void:
	Story.reset()
	GameState.set_suspicion(0.0)
	GameState.inventory.clear()
	for n in get_tree().get_nodes_in_group("customers"):
		n.queue_free()
	for i in 2:
		await get_tree().physics_frame
	var guests: Array = []
	var cfg: Variant = GameData.story_guests
	if cfg is Dictionary:
		guests = cfg.get("guests", [])
	checks += 1; fails += _expect(guests.size() >= 4, "the story schedule lives in data/story_guests.json")
	if guests.is_empty():
		return
	var g0: Dictionary = guests[0]
	checks += 1
	fails += _expect(str(g0.get("group", "")) == "heir_quest" and str(g0.get("wants", "")) == "growth",
		"the heir's envoy comes for the growth potion")
	GameState.add_item("growth", 1)
	checks += 1; fails += _expect(spawner.spawn_story(g0), "the story visitor walks in")
	await get_tree().physics_frame
	var st: Node = null
	for n in get_tree().get_nodes_in_group("story_guests"):
		st = n
	checks += 1; fails += _expect(st != null and st.is_elf(), "the story visitor is an elf guest")
	if st == null:
		return
	checks += 1; fails += _expect(st.order == "growth",
		"he asks for the potion the bag holds (%s)" % st.order)
	checks += 1; fails += _expect(int(st.data.get("pay", 0)) == int(g0.get("pay", 45)),
		"he pays the story fee, not the base price (%d)" % int(st.data.get("pay", 0)))
	checks += 1; fails += _expect(_text_from(st._bubble.text, "heir_quest"),
		"his words come from the heir_quest corpus group")
	checks += 1; fails += _expect(st.patience_left >= 90.0, "he waits longer than the hall regulars")
	st.served_with_potion()
	checks += 1; fails += _expect(Story.is_done("heir_envoy"), "serving him completes the story")
	checks += 1; fails += _expect(st.state == Customer.State.LEAVE, "and he leaves with the flask")
	st.queue_free()
	await get_tree().physics_frame

	# his potion is missing: he takes any potion the player did bring
	GameState.inventory.clear()
	GameState.add_item("sleep", 1)
	spawner.spawn_story(guests[1])
	await get_tree().physics_frame
	var st2: Node = null
	for n in get_tree().get_nodes_in_group("story_guests"):
		st2 = n
	checks += 1; fails += _expect(st2 != null and st2.order == "sleep",
		"without his potion he accepts one from the bag (%s)" % (st2.order if st2 != null else "-"))
	if st2 != null:
		st2.impatient()
		checks += 1; fails += _expect(Story.is_missed("incubator_keeper"),
			"walking out without the order marks the story missed")
		st2.queue_free()
	await get_tree().physics_frame

	# the director reads the DayClock: at his day and hour, once
	Story.reset()
	GameState.inventory.clear()
	for n in get_tree().get_nodes_in_group("customers"):
		n.queue_free()
	for i in 2:
		await get_tree().physics_frame
	var dc := get_node_or_null("/root/DayClock")
	checks += 1; fails += _expect(dc != null, "the day clock is there to schedule against")
	var director: Node = spawner.get_node_or_null("StoryDirector")
	checks += 1; fails += _expect(director != null, "the spawner owns a story director")
	if dc != null and director != null:
		var day_back: int = dc.day
		var min_back: int = dc.minute
		dc.day = int(g0.get("day", 1))
		dc.minute = int(g0.get("hour", 13)) * 60
		director.check(dc)
		await get_tree().physics_frame
		checks += 1; fails += _expect(Story.arrived("heir_envoy", dc.day),
			"his day and hour summon the envoy")
		checks += 1; fails += _expect(not get_tree().get_nodes_in_group("story_guests").is_empty(),
			"the envoy stands in the hall")
		director.check(dc)
		await get_tree().physics_frame
		checks += 1; fails += _expect(get_tree().get_nodes_in_group("story_guests").size() == 1,
			"he is summoned only once that day")
		dc.day = day_back
		dc.minute = min_back
	for n in get_tree().get_nodes_in_group("customers"):
		n.queue_free()
	Story.reset()
	GameState.inventory.clear()
	await get_tree().physics_frame


func _client(id: String) -> Dictionary:
	for c in GameData.clients:
		if str(c.get("id", "")) == id:
			return c
	return {}


func _last_customer() -> Node:
	var arr := get_tree().get_nodes_in_group("customers")
	return arr[arr.size() - 1] if not arr.is_empty() else null


func _said_in(g: Node, group: String) -> bool:
	var t: String = g._bubble.text
	var i := t.find("\n")
	var line := t.substr(i + 1) if i >= 0 else t
	for l in DialogueBook.pool(group):
		if l["text"] == line:
			return true
	return false


func _text_from(text: String, group: String) -> bool:
	for l in DialogueBook.pool(group):
		if text.find(l["text"]) >= 0:
			return true
	return false


func _done() -> void:
	print("CUSTOMER TESTS: %d/%d passed" % [checks - fails, checks])
	get_tree().quit(1 if fails > 0 else 0)


func _expect(cond: bool, label: String) -> int:
	print(("  ok   " if cond else "  FAIL ") + label)
	return 0 if cond else 1
