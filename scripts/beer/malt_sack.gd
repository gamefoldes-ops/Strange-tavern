extends Interactable
## Burlap malt sack pile by the well — the physical source of malt. Interact with
## free hands to heave a sack onto the shoulder (GameState.carry="malt"); its
## beer_style is what the kettle will brew. Then walk it to the kettle and dump.
## Sacks are bought, not grown: the pile starts with a couple and only the
## auction board restocks it (see props/supply.gd) — a won lot falls onto it.

const Supply := preload("res://scripts/props/supply.gd")

@export var beer_style := "lager"     # recipe id this grain produces
@export var sack_label := "Солод"
@export var grain := Vector3(0.72, 0.58, 0.3)
@export var stock := 2                # sacks on the pile when the run starts
@export var cooldown := 0.4
## Auction item this pile takes in. Empty = the lot that matches beer_style.
@export var supply_item := ""
## Sacks lie flat in a stack. The honey lot is not a sack: its open cask stands
## as one piece, and extra casks line up BESIDE it instead of piling on top.
@export var flat_stack := true

const SACK_H := 0.62        # one sack, metres
const MAX_STACK := 5        # a pile shows up to five sacks of its own malt
const STACK_SQUASH := 0.82  # each lying sack beds into the one below
const CHEAT_FILL := 10      # F1 "Пополнить мешки солода"
## The bag each grain arrives in: the lager pile wears the barley bag, the ale
## pile the hop bag. Unknown styles keep the authored scene look.
const MODEL_BY_STYLE := {
	"lager": "res://assets/models/hmel2.glb",
	"dark_ale": "res://assets/models/hmel1.glb",
}
const FALLBACK_MODEL := "res://assets/models/ALT_HMEL.glb"
## auction lot item -> beer style, so each lot lands on its own sack
const ITEM_BY_STYLE := {"lager": "malt", "dark_ale": "hops", "wheat_beer": "wheat",
	"honey_brew": "honey"}

var _left := 0.0
var hand_placed := false   # he dropped the burlap himself: viewport wins
var _stock_left := 0
var _dust: CPUParticles3D
var _slots: Array[Node3D] = []   # the lying sacks, slot 0 at the floor
var _step := 0.3                 # metres between two stacked sacks


func _init() -> void:
	add_to_group("malt_sack")
	add_to_group(Supply.GROUP)
	prompt_text = "Мешок солода"


func _ready() -> void:
	super._ready()
	_stock_left = maxi(0, stock)
	if supply_item == "":
		supply_item = str(ITEM_BY_STYLE.get(beer_style, beer_style))
	_build()
	_dust = _make_dust()
	_dust.emitting = false
	_show_stack()


func _make_box(w: float, h: float, d: float, color: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(w, h, d)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 1.0
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	return mi


func _build() -> void:
	var model := _visual()
	if model == null:
		model = _style_model()
	if model == null:
		_build_boxes()
		_build_collision(null)
		return
	_build_stack(model)
	_build_collision(model)


## No authored bag in the scene: the grain's own glb is the sack.
func _style_model() -> Node3D:
	var path := str(MODEL_BY_STYLE.get(beer_style, FALLBACK_MODEL))
	if not ResourceLoader.exists(path):
		return null
	var scene: PackedScene = load(path)
	if scene == null:
		return null
	var m := scene.instantiate() as Node3D
	if m != null:
		add_child(m)
	return m


## The sack's look is whatever visual child the scene carries: a "Model" scene
## (meshok.glb) or a plain MeshInstance3D with a hand-picked mesh. Only when the
## scene has neither does the code build burlap boxes.
func _visual() -> Node3D:
	var model := get_node_or_null("Model") as Node3D
	if model != null:
		return model
	for c in get_children():
		if c is MeshInstance3D:
			return c as Node3D
	return null


## A pile is up to five sacks of its one malt lying flat, one on another. How many
## are visible IS the stock, so the pile itself shows how much grain is left.
func _build_stack(model: Node3D) -> void:
	hand_placed = PropFit.authored(model)
	if hand_placed:
		# he placed the bag himself: where it lies locally it stays — no sizing,
		# no forced flat turn, no drop onto the floor. Only the copies stack on it.
		_slots = [model]
		if flat_stack:
			_stack_above(model)
		else:
			_stack_beside(model)
		return
	PropFit.fit(model, self, SACK_H)   # an authored bag keeps its viewport size
	if not flat_stack:
		_seat_floor(model)
		_stack_beside(model)
		return
	model.transform = Transform3D(
		model.transform.basis * Basis(Vector3.RIGHT, -PI * 0.5), model.transform.origin)
	_seat_floor(model)
	_stack_above(model)


## Copies the sack upward from the place the base sack occupies, keeping its
## turn as the template for every copy.
func _stack_above(model: Node3D) -> void:
	var lie := model.transform.basis
	_step = maxf(0.12, PropFit.aabb_of(model).size.y) * STACK_SQUASH
	_slots = [model]
	for i in range(1, MAX_STACK):
		var c := model.duplicate() as Node3D
		if c == null:
			continue
		c.name = "Sack%d" % i
		add_child(c)
		c.transform = Transform3D(
			Basis(Vector3.UP, 0.14 if i % 2 else -0.12) * lie,
			model.position + Vector3(0.03 if i % 2 else -0.035, _step * i,
				0.02 if i > 2 else -0.02))
		_slots.append(c)


## Casks stand beside each other: the next one lines up next to the base with a
## hand's gap, same height, never on top of it.
func _stack_beside(model: Node3D) -> void:
	var bb := PropFit.aabb_of(model)
	var gs := global_transform.basis.get_scale()
	var pitch := bb.size.x / maxf(0.01, absf(gs.x)) + 0.06
	_slots = [model]
	for i in range(1, MAX_STACK):
		var c := model.duplicate() as Node3D
		if c == null:
			continue
		c.name = "Cask%d" % i
		add_child(c)
		c.transform = Transform3D(model.transform.basis,
			model.position + Vector3(pitch * i, 0.0, 0.0))
		_slots.append(c)


## Drop the model's bottom onto the pile's floor (the root stands on it).
func _seat_floor(n: Node3D) -> void:
	var bb := PropFit.aabb_of(n)
	var gs := maxf(0.001, absf(global_transform.basis.get_scale().y))
	n.position.y -= (bb.position.y - global_position.y) / gs


## One visible sack per sack left, capped at MAX_STACK; the grab box follows.
func _show_stack() -> void:
	var shown := mini(_stock_left, MAX_STACK)
	for i in _slots.size():
		_slots[i].visible = i < shown
	if not _slots.is_empty():
		_seat_collision()


func _seat_collision() -> void:
	var col := PropFit.collider_under(self)
	var bb := _visible_aabb()
	if bb.size.length() <= 0.001:
		col.disabled = true
		return
	col.disabled = false
	var gs := global_transform.basis.get_scale()
	var shape := BoxShape3D.new()
	shape.size = Vector3(
		bb.size.x / maxf(0.01, absf(gs.x)),
		maxf(0.35, bb.size.y / maxf(0.01, absf(gs.y))),
		bb.size.z / maxf(0.01, absf(gs.z))) * 1.1
	col.shape = shape
	col.global_position = bb.get_center()


func _visible_aabb() -> AABB:
	var bb := AABB()
	var first := true
	for s in _slots:
		if not s.visible:
			continue
		var b := PropFit.aabb_of(s)
		bb = b if first else bb.merge(b)
		first = false
	return bb


func _build_boxes() -> void:
	var burlap := Color(0.5, 0.4, 0.24)
	var open := Color(grain.x, grain.y, grain.z)
	# two fat sacks lying down + one propped open showing grain
	var a := _make_box(0.5, 0.4, 0.75, burlap)
	a.position = Vector3(-0.18, 0.2, 0.0)
	a.rotation.y = 0.3
	add_child(a)
	var b := _make_box(0.45, 0.36, 0.7, burlap.darkened(0.12))
	b.position = Vector3(0.28, 0.18, 0.18)
	b.rotation.y = -0.5
	add_child(b)
	var c := _make_box(0.42, 0.5, 0.42, burlap.lightened(0.05))
	c.position = Vector3(0.05, 0.25, -0.42)
	add_child(c)
	var grain_top := _make_box(0.3, 0.06, 0.3, open)
	grain_top.position = Vector3(0.05, 0.5, -0.42)
	add_child(grain_top)


func _build_collision(model: Node3D) -> void:
	# the grab box follows the visible stack, not a fixed pedestal under the root
	if model != null:
		_seat_collision()
		return
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.1, 0.7, 1.7)
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position = Vector3(0, 0.35, -0.28)
	add_child(col)


func _make_dust() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = 22
	p.lifetime = 0.6
	p.one_shot = true
	p.explosiveness = 1.0
	p.direction = Vector3(0, 1, 0)
	p.spread = 45.0
	p.gravity = Vector3(0, -1.2, 0)
	p.initial_velocity_min = 0.4
	p.initial_velocity_max = 1.0
	p.scale_amount_min = 0.02
	p.scale_amount_max = 0.06
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(grain.x, grain.y, grain.z, 0.9)
	p.material_override = mat
	p.position = Vector3(0.05, 0.6, -0.42)
	add_child(p)
	return p


func get_prompt() -> String:
	if _left > 0.0:
		return "Беру мешок…"
	if GameState.carry == "malt":
		if GameState.carry_style == beer_style:
			return "Положить обратно: %s (E)  ·  осталось: %d" % [sack_label, _stock_left]
		return "Тут стопка: %s — мешок другого солода не сюда (G — положить)" % sack_label
	if GameState.carry != "":
		return "Руки заняты (%s)" % GameState.carry_label()
	if _stock_left <= 0:
		return "%s кончился — купи на аукционе (доска у стойки)" % sack_label
	if not flat_stack:
		return "Взять бочку: %s (E)  ·  осталось: %d" % [sack_label, _stock_left]
	return "Взять мешок: %s (E)  ·  осталось: %d" % [sack_label, _stock_left]


func interact(_player: Node) -> void:
	if _left > 0.0:
		return
	if GameState.carry == "malt":
		_put_back()
		return
	if _stock_left <= 0:
		GameState.say("%s кончился. Новые мешки — только с аукциона на доске у стойки." % sack_label)
		return
	if GameState.carry != "":
		GameState.say("Сначала освободи руки (G).")
		return
	_left = cooldown
	_stock_left -= 1
	_show_stack()
	GameState.set_carry("malt", beer_style)
	_dust.restart()
	if flat_stack:
		GameState.say("Мешок на плече: %s. Тащи к котлу." % sack_label)
	else:
		GameState.say("Бочка с мёдом в руках. Неси к котлу.")


## A sack (or the honey cask) taken by mistake goes straight back onto its own
## stack — the pile is one grain only, so another style is turned away.
func _put_back() -> void:
	if GameState.carry_style != beer_style:
		GameState.say("Здесь стопка «%s». Мешок другого солода положи в его стопку." % sack_label)
		return
	_stock_left += 1
	_show_stack()
	GameState.clear_carry()
	_dust.restart()
	if flat_stack:
		GameState.say("%s — обратно на стопку. В стопке: %d." % [sack_label, _stock_left])
	else:
		GameState.say("Бочка с мёдом обратно на место. Всего: %d." % _stock_left)


func _physics_process(delta: float) -> void:
	if _left > 0.0:
		_left = maxf(0.0, _left - delta)


# ---------- supply (props/supply.gd) ----------

func stock_left() -> int:
	return _stock_left


## A won auction lot arrives: the sacks count up at once, and one sack falls
## onto the pile so the delivery is seen, not just read.
func add_supply(n: int) -> void:
	if n <= 0:
		return
	_stock_left += n
	_show_stack()
	var look := _visual()
	var ghost: Node3D = look.duplicate() as Node3D if look != null \
		else _make_box(0.5, 0.4, 0.75, Color(0.5, 0.4, 0.24))
	if look == null:
		ghost.position = Vector3(0.05, 0.2, -0.1)
	Supply.drop_in(self, ghost, 1.5, 0.42, func() -> void:
		_dust.restart()
		Sfx.play("dump", global_position))


func supply_where() -> String:
	return "к пивоварне (%s)" % sack_label


## F1 cheat: a full pile without the auction.
func refill() -> void:
	_stock_left = maxi(_stock_left, CHEAT_FILL)
	_show_stack()
