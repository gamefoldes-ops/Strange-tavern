extends RefCounted
## Supplies are bought, never conjured. A lot won at the auction board is
## delivered to the prop that stocks it — malt sacks, the yeast tub, the wood
## pile, the herb piles on the alchemy table — and nothing refills on a timer.
##
## A stocking prop joins the "supply" group, names what it takes in
## `supply_item` (the item id of data/auction.json lots) and implements
## `add_supply(n)`; `supply_where()` says where the cart left it.
## With no such prop in the level (single-scene tests, an item nothing stocks)
## the goods land in the bag instead.

const GROUP := "supply"


## Hands `qty` of `item` to the first prop that stocks it. Returns where it went
## ("к пивоварне"…), or "" when it fell back to the bag.
static func deliver(item: String, qty: int) -> String:
	if item == "" or qty <= 0:
		return ""
	var n := find(item)
	if n != null:
		n.add_supply(qty)
		return str(n.supply_where()) if n.has_method("supply_where") else "на место"
	GameState.add_item(item, qty)
	return ""


static func find(item: String) -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return null
	for n in tree.get_nodes_in_group(GROUP):
		if is_instance_valid(n) and n.is_inside_tree() and n.has_method("add_supply") \
				and str(n.get("supply_item")) == item:
			return n
	return null


## The look of a prop without its machinery: what a delivery squashes.
static func visuals(host: Node) -> Array:
	var out := []
	for c in host.get_children():
		if not (c is Node3D) or c is CollisionShape3D or c is CPUParticles3D \
				or c is GPUParticles3D or c is AudioStreamPlayer3D or c is Label3D:
			continue
		if c.has_meta("supply_ghost") or not (c as Node3D).visible:
			continue
		out.append(c)
	return out


## One squash-and-settle under a fresh load. Scales the visual nodes only — a
## physics body must never be scaled.
static func bump(nodes: Array, amount := 0.12, secs := 0.32) -> void:
	for v in nodes:
		var n := v as Node3D
		if n == null or not n.is_inside_tree():
			continue
		if not n.has_meta("supply_scale"):
			n.set_meta("supply_scale", n.scale)
		var base: Vector3 = n.get_meta("supply_scale")
		if n.has_meta("supply_tw"):
			var old: Variant = n.get_meta("supply_tw")
			if old is Tween and (old as Tween).is_valid():
				(old as Tween).kill()
		n.scale = base
		var tw := n.create_tween()
		tw.tween_property(n, "scale", base * Vector3(1.0 + amount, 1.0 - amount, 1.0 + amount), secs * 0.35) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(n, "scale", base, secs * 0.65) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		n.set_meta("supply_tw", tw)


## A delivered load falls onto the prop: `ghost` (a throwaway copy of its look)
## drops `height` metres, lands, the pile squashes, and `on_land` runs (dust,
## sound). The ghost frees itself.
static func drop_in(host: Node3D, ghost: Node3D, height := 1.4, secs := 0.42,
		on_land := Callable()) -> void:
	if host == null or ghost == null or not host.is_inside_tree():
		return
	ghost.name = "SupplyGhost"
	ghost.set_meta("supply_ghost", true)
	var land := ghost.position
	host.add_child(ghost)
	ghost.position = land + Vector3(0.0, height, 0.0)
	ghost.visible = true
	var tw := host.create_tween()
	tw.tween_property(ghost, "position", land, secs) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(func() -> void:
		bump(visuals(host))
		if on_land.is_valid():
			on_land.call()
		ghost.queue_free())
