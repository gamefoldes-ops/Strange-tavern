extends Interactable
## Alchemy bench, fully in-world (no modal, the tree is never paused). The loop
## is physical:
##   E — water from the jug (water is the liquid, never an ingredient)
##   E — dump whatever is in your hands into the pot
##   F — light / douse the fire      R — lower / raise the pot onto the fire
##   H — set the hourglass once: its 10 s countdown cooks the whole pot
##   T — drain the pot into a flask; the result lands in the grid inventory
## The four attributes are deduction hints only. They never gate
## an effect: `use: drink|sale` in data/recipes.json is the single source of truth.

const Prop := preload("res://scripts/alchemy/ingredient_prop.gd")
const Chasi := preload("res://scripts/alchemy/hourglass.gd")
const Bowl := preload("res://scripts/alchemy/mortar.gd")
const Slot := preload("res://scripts/alchemy/flask_slot.gd")
const PotBody := preload("res://scripts/alchemy/pot_body.gd")
const Rack := preload("res://scripts/alchemy/flask_rack.gd")
const HgBody := preload("res://scripts/alchemy/hg_body.gd")
const Suspicion := preload("res://scripts/tavern/suspicion.gd")
const DialogStyle := preload("res://scripts/ui/dialog_style.gd")
const BENCH_MODEL := "res://assets/models/alhimica.glb"
const TABLE_MODEL := "res://assets/models/stol.glb"
const POT_MODEL := "res://assets/models/kotel2.glb"
const FIRE_MODEL := "res://assets/models/koster.glb"
const JUG_MODEL := "res://assets/models/kuvshin.glb"
const FLASK_MODEL := "res://assets/models/sklanka.glb"
const MORTAR_MODEL := "res://assets/models/stupa.glb"
## The one glass in the set without a lid: it is what catches the stream.
const OPEN_FLASK_MODEL := "res://assets/models/kislota_bez_krishki.glb"

const POT_H := 0.42
const APEX_Y := 1.42
const LIQ_R := 0.19
const FLASKS := 3
const FIRE_X := 0.45      # the fire pit, and the pot hanging over it
const TOP_Y := 0.52       # tabletop height, where the jug/book/hourglass sit

## U at the pot: how the water looks and where the drain clip starts. The
## start is the player's flask offset, so the saved pour section is what the
## player script reads on boot as well.
const TUNE_FILE := "user://alchemy_tune.cfg"
const TUNE_WATER := 0
const TUNE_POUR := 1

var anim_enabled := true

## The bench builds its own props while these stay empty, which is what the
## headless tests do. scenes/alchemy/alchemy_table.tscn ships them as real
## nodes instead: then authored_in_scene is on, nothing is generated and
## every piece can be moved in the editor.
@export var authored_in_scene := false
@export var pot_root: Node3D
@export var pot_liquid: MeshInstance3D
@export var pot_rope: MeshInstance3D
@export var pot_steam: CPUParticles3D
@export var fire_flames: CPUParticles3D
@export var fire_glow: OmniLight3D
@export var hourglass_node: Node3D
@export var flask_root: Node3D
@export var props_root: Node3D
var _combo: Array = []
var _ratios: Array = []
var _need := 0          # turns the current step still wants
var _done := 0
var _has_water := false
var _fire := false
var _down := false
var _stewed := false
var _stew_t := 0.0
var _flask_filled := 0
var _last: BrewLogic.BrewResult = null
var _ground: Array = []      # per step: was it pounded in the mortar first
var _pot_rest_y := 0.0       # where the designer hung the pot
var _pot_bottom_dy := 0.0    # and how far its lowest point sits below that
var _liquid_rest_y := 0.0    # where the liquid disc sits inside it

var _pot: Node3D
var _liquid: MeshInstance3D
var _liquid_mat: StandardMaterial3D
var _rope: MeshInstance3D
var _flames: CPUParticles3D
var _glow: OmniLight3D
var _steam: CPUParticles3D
var _hg: Node3D
var _bowl: Node = null
var _flask_mats: Array = []
var _flask_slots: Array = []
var _flask_used: Array = []
var _flask_potion: Array = []   # product id standing in each glass, "" = empty
var _flask_bodies: Array = []   # one clickable collider per glass
var _flask_fills: Array = []    # and the brew you can see inside it
var _spout: Node3D = null       # the nose the brew runs out of
var _stream: MeshInstance3D = null
var _pour_prop: Node3D = null   # the open bottle held under the spout
var _prop_fill: Node3D = null
var _prop_fill_mat: StandardMaterial3D = null
var _pour_idx := -1
var _pour_pot_y := 0.0   # where the kettle hung before the drain lifted it
var _pour_pick := -1     # which glass this drain fills, -1 = the first free
## The glass on the rack steps aside while the PLAYER'S flask does the pour:
## the hands play the designer's "flask_pour", and the flask leaves with the
## player — nothing filled goes back on the shelf.
var _pour_by_hand := false
var _pour_home := Transform3D.IDENTITY
var _pour_target := Vector3.ZERO
var _bubbles: CPUParticles3D
var _evap: CPUParticles3D
var _spark: CPUParticles3D
var _smoke: CPUParticles3D
var _pot_base_basis := Basis.IDENTITY
var _puff_tex: Texture2D
var _tilt_axis := Vector3.BACK
var _tilt_deg := 0.0
var water_color := Color(0.16, 0.34, 0.42)
var pour_offset := Vector3.ZERO
var _tune_on := false
var _tune_page := TUNE_WATER
var _tune_layer: CanvasLayer
var _tune_panel
var _tune_label: Label
var _tune_before := {}


func _init() -> void:
	add_to_group("alchemy_table")
	prompt_text = "Алхимический стол"
	highlight_enabled = false  # furniture: only small props flash


func _ready() -> void:
	super._ready()
	if authored_in_scene:
		_link_scene()
	else:
		_build_station()
		_build_pot()
		_build_fire()
		_build_hourglass()
		_build_flasks()
		_build_props()
	_link_mortar()
	# Everything that moves is measured from where the scene put it, so the
	# bench works however it was assembled.
	if _pot != null:
		_pot_rest_y = _pot.position.y
		_pot_base_basis = _kettle_host().basis
		var bb := PropFit.aabb_of(_pot)
		var pp := _pot.get_parent() as Node3D
		_pot_bottom_dy = _pot.position.y - (pp.to_local(bb.position).y if pp != null
			else bb.position.y)
	if _liquid != null:
		_fit_liquid()
	_ensure_spout()
	_ensure_stream()
	_ensure_boil_fx()
	_ensure_pour_prop()
	_build_flask_fills()
	_ensure_flask_bodies()
	_ensure_flask_rack()
	_ensure_pot_body()
	_ensure_hg_body()
	_ensure_pot_aim()
	_load_tune()


## A low column of brew inside every glass. It sits near the bottom, not in the
## middle, so a filled flask reads as filled at a glance and an empty one shows
## nothing but glass.
func _build_flask_fills() -> void:
	var list := _collect_flasks()
	while _flask_fills.size() < list.size():
		_flask_fills.append(null)
	for i in list.size():
		if _flask_fills[i] != null and is_instance_valid(_flask_fills[i]):
			continue
		var c := list[i] as Node3D
		if c == null:
			continue
		var bb := PropFit.aabb_of(c)
		if bb.get_volume() <= 1e-7:
			continue
		var mesh := CylinderMesh.new()
		mesh.top_radius = maxf(0.018, minf(bb.size.x, bb.size.z) * 0.34)
		mesh.bottom_radius = mesh.top_radius * 0.88
		mesh.height = maxf(0.03, bb.size.y * 0.42)
		mesh.radial_segments = 8
		mesh.rings = 1
		var mi := MeshInstance3D.new()
		mi.name = "Fill%d" % (i + 1)
		mi.mesh = mesh
		var mat := StandardMaterial3D.new()
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(0.5, 0.45, 0.3, 0.0)
		mi.material_override = mat
		add_child(mi)
		mi.global_position = bb.position \
			+ Vector3(bb.size.x * 0.5, bb.size.y * 0.24, bb.size.z * 0.5)
		_flask_fills[i] = mi
	_set_pot(false, true)
	_fire_off_visuals()
	_refresh_liquid()
	_refresh_hg()


# ---------- build ----------

func _instance(path: String, parent: Node3D, target: float, by_height := false) -> Node3D:
	var holder := Node3D.new()
	parent.add_child(holder)
	if ResourceLoader.exists(path):
		var scene: PackedScene = load(path)
		if scene != null:
			var m := scene.instantiate() as Node3D
			if m != null:
				holder.add_child(m)
				PropFit.fit(m, holder, target, by_height)
	return holder


func _box(w: float, h: float, d: float, c: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(w, h, d)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _mat(c)
	return mi


func _mat(c: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = c
	mat.roughness = 1.0
	return mat


func _cyl(r: float, h: float, c: Color) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = r
	mesh.bottom_radius = r
	mesh.height = h
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _mat(c)
	return mi


func _build_station() -> void:
	# shelf of stuff behind, work table beside the fire
	var shelf := _instance(BENCH_MODEL, self, 1.15, true)
	shelf.name = "Shelf"
	shelf.position = Vector3(-2.25, 0.0, -0.7)
	shelf.rotate_y(PI * 0.5)
	var table := _instance(TABLE_MODEL, self, TOP_Y, true)
	table.name = "Table"
	table.position = Vector3(-1.15, 0.0, 0.1)
	var jug := _instance(JUG_MODEL, self, 0.26)
	jug.name = "Jug"
	jug.position = Vector3(-0.8, TOP_Y, 0.35)
	var mor := _instance(MORTAR_MODEL, self, 0.24)
	mor.name = "Mortar"
	mor.position = Vector3(-1.5, TOP_Y, -0.15)
	var shape := BoxShape3D.new()
	shape.size = Vector3(3.6, 1.1, 1.7)
	var col := CollisionShape3D.new()
	col.name = "Shape"
	col.shape = shape
	col.position = Vector3(-0.5, 0.55, 0.0)
	add_child(col)


func _build_pot() -> void:
	_pot = Node3D.new()
	_pot.name = "Pot"
	_pot.position = Vector3(FIRE_X, 0.78, 0.0)
	add_child(_pot)
	_instance(POT_MODEL, _pot, POT_H, true)
	var mesh := CylinderMesh.new()
	mesh.top_radius = LIQ_R
	mesh.bottom_radius = LIQ_R * 0.9
	mesh.height = 0.05
	_liquid_mat = PsxTex.psx_material(PsxTex.liquid(7331), Color(0.55, 0.75, 0.9))
	_liquid = MeshInstance3D.new()
	_liquid.name = "Liquid"
	_liquid.mesh = mesh
	_liquid.material_override = _liquid_mat
	_liquid.position = Vector3(0, POT_H * 0.62, 0)
	_liquid.visible = false
	_pot.add_child(_liquid)
	for i in 3:
		var leg := _cyl(0.035, APEX_Y + 0.12, Color(0.32, 0.23, 0.14))
		leg.name = "Leg%d" % i
		var a := TAU * i / 3.0
		leg.position = Vector3(FIRE_X + cos(a) * 0.34, APEX_Y * 0.5, sin(a) * 0.34)
		leg.rotation = Vector3(-sin(a) * 0.26, 0.0, cos(a) * 0.26)
		add_child(leg)
	_rope = _cyl(0.015, 0.3, Color(0.25, 0.19, 0.12))
	_rope.name = "Rope"
	_rope.position = Vector3(FIRE_X, 1.0, 0)
	add_child(_rope)
	_steam = _particles(30, Color(0.9, 0.9, 0.92, 0.3), Vector3(FIRE_X, 1.1, 0), 0.6)
	_steam.name = "Steam"
	_steam.one_shot = false


func _build_fire() -> void:
	var pit := _instance(FIRE_MODEL, self, 0.9)
	pit.name = "FirePit"
	pit.position = Vector3(FIRE_X, 0.0, 0.0)
	_flames = _particles(48, Color(1.0, 0.55, 0.15, 0.95), Vector3(FIRE_X, 0.22, 0), 0.4)
	_flames.name = "Flames"
	_flames.one_shot = false
	_flames.gravity = Vector3(0, 1.8, 0)
	_flames.initial_velocity_min = 0.5
	_flames.initial_velocity_max = 1.1
	_flames.scale_amount_min = 0.03
	_flames.scale_amount_max = 0.09
	_glow = OmniLight3D.new()
	_glow.name = "Glow"
	_glow.light_color = Color(1.0, 0.6, 0.25)
	_glow.omni_range = 4.5
	_glow.position = Vector3(FIRE_X, 0.45, 0)
	_glow.visible = false
	add_child(_glow)


func _build_hourglass() -> void:
	_hg = Chasi.new()
	_hg.name = "Hourglass"
	_hg.position = Vector3(-0.45, TOP_Y, 0.45)
	add_child(_hg)
	_hg.run_seconds = float(GameData.al("turn_seconds", 5.0))
	_hg.turn_finished.connect(_on_turn_done)


func _build_flasks() -> void:
	var root := flask_root
	if root == null:
		root = Node3D.new()
		root.name = "Flasks"
		add_child(root)
		flask_root = root
	for i in FLASKS:
		var holder := _instance(FLASK_MODEL, root, 0.26)
		holder.name = "Flask%d" % (i + 1)
		holder.position = Vector3(-1.0 + i * 0.26, TOP_Y, -0.35)
		var mat := _flask_mat()
		for mi in holder.find_children("*", "MeshInstance3D", true, false):
			mi.material_override = mat
		_add_flask(mat)


func _flask_mat(src: Object = null) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.8, 0.88, 0.92, 0.5)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.emission_enabled = true
	mat.emission = Color(0.1, 0.1, 0.1)
	mat.emission_energy_multiplier = 0.0
	if src is MeshInstance3D:
		# keep the glass texture the author put on the mesh, if there is one
		var base: Material = (src as MeshInstance3D).get_active_material(0)
		if base is StandardMaterial3D and (base as StandardMaterial3D).albedo_texture != null:
			mat.albedo_texture = (base as StandardMaterial3D).albedo_texture
			mat.albedo_color = Color(1, 1, 1, 0.5)
	return mat


## The ingredient containers stand to the side of the bench, three by three.
func _build_props() -> void:
	var shelf := Node3D.new()
	shelf.name = "Props"
	add_child(shelf)
	var i := 0
	for ing in GameData.forage_ingredients():
		var p: Interactable = Prop.new()
		# the bench opens with empty shelves: the player stocks them from the bag
		p.setup(str(ing.get("id", "")), 0)
		p.set_anim(anim_enabled)
		shelf.add_child(p)
		p.position = Vector3(1.45 + (i % 3) * 0.5, 0.0, -0.95 + int(float(i) / 3.0) * 0.55)
		i += 1
	# the book is decor only: a plain model, no collider and no E prompt
	var book := Node3D.new()
	book.name = "Book"
	shelf.add_child(book)
	book.position = Vector3(-1.75, TOP_Y, 0.55)
	var bscene: PackedScene = load("res://assets/models/knigga.glb")
	var bm := bscene.instantiate() as Node3D
	if bm != null:
		book.add_child(bm)
		PropFit.fit(bm, book, 0.34)


func _particles(n: int, c: Color, up: Vector3, life: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = n
	p.lifetime = life
	p.explosiveness = 0.0
	p.direction = Vector3(0, 1, 0)
	p.spread = 22.0
	p.gravity = Vector3(0, 0.4, 0)
	p.initial_velocity_min = 0.3
	p.initial_velocity_max = 0.8
	p.scale_amount_min = 0.8
	p.scale_amount_max = 1.5
	p.position = up
	# without a draw mesh the emitter exists but paints nothing at all
	var quad := QuadMesh.new()
	quad.size = Vector2(0.02, 0.02)
	p.mesh = quad
	var mat := _mat(c)
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_texture = _puff_texture()
	p.material_override = mat
	p.visible = false
	add_child(p)
	return p


## Soft round puff: a bare quad reads as square confetti, not steam or smoke.
func _puff_texture() -> Texture2D:
	if _puff_tex != null:
		return _puff_tex
	var img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	for y in 32:
		for x in 32:
			var d := Vector2(x - 15.5, y - 15.5).length() / 15.5
			var a := clampf(1.0 - d, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a * a))
	_puff_tex = ImageTexture.create_from_image(img)
	return _puff_tex


## An authored bench ships no particle nodes, so boiling would be invisible.
## Steam hangs off the kettle itself (it travels when the pot is lowered) and
## flame sits in the fire pit under the raised pot.
func _make_steam() -> CPUParticles3D:
	var bb := _kettle_bb()
	var p := _particles(26, Color(0.88, 0.9, 0.92, 0.3), Vector3.ZERO, 1.6)
	p.spread = 16.0
	p.gravity = Vector3(0, 0.25, 0)
	p.initial_velocity_min = 0.12
	p.initial_velocity_max = 0.3
	p.scale_amount_min = 0.8
	p.scale_amount_max = 1.6
	var mat := p.material_override as StandardMaterial3D
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	p.reparent(_pot)
	p.global_position = Vector3(bb.get_center().x, bb.end.y + 0.02, bb.get_center().z)
	return p


func _make_flames() -> CPUParticles3D:
	var bb := _kettle_bb()
	var p := _particles(30, Color(1.0, 0.45, 0.1), Vector3.ZERO, 0.55)
	p.spread = 30.0
	p.gravity = Vector3(0, 0.6, 0)
	p.initial_velocity_min = 0.3
	p.initial_velocity_max = 0.7
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.0
	var mat := p.material_override as StandardMaterial3D
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.42, 0.08)
	mat.emission_energy_multiplier = 1.4
	mat.emission_texture = _puff_texture()
	p.global_position = Vector3(bb.get_center().x, bb.position.y - 0.38, bb.get_center().z)
	return p


## Bubbling at the surface while it boils, plus one-shot spark and smoke bursts
## for lighting and dousing the fire.
func _ensure_boil_fx() -> void:
	if _pot == null:
		return
	var bb := _kettle_bb()
	if _bubbles == null:
		_bubbles = _particles(20, Color(0.9, 0.92, 0.85, 0.5), Vector3.ZERO, 0.5)
		_bubbles.spread = 60.0
		_bubbles.gravity = Vector3.ZERO
		_bubbles.initial_velocity_min = 0.04
		_bubbles.initial_velocity_max = 0.1
		_bubbles.scale_amount_min = 0.3
		_bubbles.scale_amount_max = 0.7
		_bubbles.reparent(_pot)
		# world rim, not the disc's parent-local y: bubbles must pop at the mouth
		_bubbles.global_position = Vector3(bb.get_center().x,
			bb.end.y - 0.02, bb.get_center().z)
	if _spark == null:
		_spark = _particles(24, Color(1.0, 0.7, 0.2), Vector3.ZERO, 0.5)
		_spark.one_shot = true
		_spark.explosiveness = 1.0
		_spark.spread = 70.0
		_spark.gravity = Vector3(0, -1.2, 0)
		_spark.initial_velocity_min = 0.5
		_spark.initial_velocity_max = 1.1
		_spark.global_position = Vector3(bb.get_center().x,
			bb.position.y - 0.34, bb.get_center().z)
	if _smoke == null:
		_smoke = _particles(16, Color(0.4, 0.4, 0.42, 0.4), Vector3.ZERO, 1.2)
		_smoke.one_shot = true
		_smoke.explosiveness = 0.9
		_smoke.spread = 24.0
		_smoke.gravity = Vector3(0, 0.3, 0)
		_smoke.initial_velocity_min = 0.2
		_smoke.initial_velocity_max = 0.45
		_smoke.scale_amount_min = 0.8
		_smoke.scale_amount_max = 1.6
		_smoke.global_position = Vector3(bb.get_center().x,
			bb.position.y - 0.34, bb.get_center().z)
	if _evap == null:
		_evap = _particles(18, Color(0.9, 0.93, 0.95, 0.45), Vector3.ZERO, 0.9)
		_evap.one_shot = true
		_evap.explosiveness = 0.85
		_evap.spread = 30.0
		_evap.gravity = Vector3(0, 0.5, 0)
		_evap.initial_velocity_min = 0.25
		_evap.initial_velocity_max = 0.6
		_evap.scale_amount_min = 0.8
		_evap.scale_amount_max = 1.8
		_evap.reparent(_pot)
		_evap.global_position = Vector3(bb.get_center().x,
			bb.end.y - 0.02, bb.get_center().z)


func _burst(p: CPUParticles3D) -> void:
	if p == null:
		return
	p.visible = true
	p.restart()
	var tw := create_tween()
	tw.tween_interval(p.lifetime + 0.2)
	tw.tween_callback(func() -> void: p.visible = false)


# ---------- player actions ----------

func get_prompt() -> String:
	if GameState.busy:
		return "…"
	if GameState.carry == "ing" and GameState.carry_style != "":
		if not _has_water:
			return "Сначала вода — налей из полного ведра (E)"
		if _combo.size() >= int(GameData.al("pot_slots", 3.0)):
			return "В котле тесно — слей (T)"
		return "Высыпать в котёл (E)  ·  сначала перемели (E у ступки), кроме яда"
	match _stage():
		"dry":
			if GameState.carry == "water":
				return "Налить воды (E)"
			if GameState.carry == "bucket":
				return "Ведро пусто — зачерпни воды у колодца"
			if GameState.carry != "":
				return "%s — не вода. Нужно полное ведро" % GameState.carry_label()
			return "Котёл пуст — нужна вода: зачерпни ведро у колодца (E)"
		"watered":
			return "Возьми со стола (E)  ·  перемели в ступке (E)  ·  яд можно целиком"
		"boiling":
			if not _down:
				return "Опусти котёл на огонь (R)"
			if not _fire:
				return "Разожги костёр (F)"
			if _hg != null and _hg.running:
				return "Часы идут — дождись песка"
			return "Поставь часы (H)  ·  %d с, потом снять" \
				% int(GameData.al("turn_seconds", 10.0))
		"stewed":
			return "Переварено — уже бурда. Слей (T)"
		"next":
			return "Кинь ещё один (E)  ·  или слей в склянку (T)"
	return "Слей в склянку (T)"


func interact(_player: Node) -> void:
	if GameState.busy:
		return
	if GameState.carry == "ing" and GameState.carry_style != "":
		if not _has_water:
			# water comes only from a full bucket now, so a dry pot cannot
			# swallow a handful out of politeness
			GameState.say("Сначала вода: принеси полное ведро (E нальёт), потом бросай горсть.")
			return
		if not GameState.carry_ground and Bowl.grindable(GameState.carry_style):
			GameState.say("Сначала перемели в ступке (E у ступки). Целиком кладётся только яд.")
			return
		_dump(GameState.carry_style, GameState.carry_ground)
		return
	if GameState.carry == "water":
		if _has_water:
			GameState.say("В котле уже вода — не переливай.")
			return
		_pour_water(_player)
		return
	if not _has_water:
		if GameState.carry == "bucket":
			GameState.say("Ведро пусто — зачерпни воды у колодца.")
		elif GameState.carry != "":
			GameState.say("%s — не вода, в котёл не нальёшь. Нужно ведро воды."
				% GameState.carry_label())
		else:
			GameState.say("Котёл пуст. Вода — только из ведра: зачерпни у колодца.")
		return
	match _stage():
		"boiling":
			GameState.say("Довари: котёл на огонь (R), костёр (F) и поставь часы (H).")
		"next", "drain", "stewed":
			GameState.say("Хватит. Добавь ещё один (E у кучки) или слей (T).")
		_:
			GameState.say("Возьми ингредиент со стола (E у кучки).")


## Water only ever leaves a full bucket: the hands keep the bucket, now empty,
## while the player tips it over the pot, and the level rises as it pours.
func _pour_water(player: Node) -> void:
	GameState.set_carry("bucket")
	if player != null and player.has_method("pour_pose"):
		player.call("pour_pose", 1.2)
	if get_tree() != null:
		Sfx.play("pour", global_position)
	_add_water()


func key_action(keycode: int) -> bool:
	if GameState.busy:
		return false
	match keycode:
		KEY_R:
			_set_pot(not _down)
			if _down:
				_say_boil_state()
			return true
		KEY_F:
			_toggle_fire()
			return true
		KEY_H:
			_flip_hourglass()
			return true
		KEY_T:
			_drain()
			return true
		KEY_U:
			if _tune_on:
				tune_end(true)
			else:
				tune_begin()
			return true
	return false


## The hanging pot sits above the table box and, aimed at directly, used to hit
## nothing at all — so E/R/F/H/T/U only answered when the crosshair rested on a
## prop. Its own ball of sight makes the pot itself the target.
func _ensure_pot_aim() -> void:
	if _pot == null or get_node_or_null("PotAim") != null:
		return
	var sp := SphereShape3D.new()
	sp.radius = 0.3
	var col := CollisionShape3D.new()
	col.name = "PotAim"
	col.shape = sp
	col.position = to_local(_pot.global_position + Vector3(0, 0.18, 0))
	add_child(col)


## While the tuner is open the bench eats its keys itself — the player routes U
## here, and Tab/arrows must not also wiggle the camera.
func _unhandled_input(event: InputEvent) -> void:
	if not _tune_on:
		return
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var key: int = event.keycode
	var phys: int = event.physical_keycode
	if key == KEY_U or phys == KEY_U:
		tune_end(true)
		get_viewport().set_input_as_handled()
		return
	# letters arrive as Cyrillic keycodes on a Russian layout: use the physical key
	if tune_key(phys if phys != 0 else key, event.shift_pressed):
		get_viewport().set_input_as_handled()


func tune_begin() -> bool:
	_tune_on = true
	_tune_page = TUNE_WATER
	_tune_before = {"col": water_color, "pour": pour_offset}
	_build_tune_panel()
	_tune_panel.visible = true
	_refresh_tune_panel()
	_apply_tune_preview()
	GameState.say("Котёл: Tab — вода/слив, стрелки и PgUp/PgDn — крутить, Enter — сохранить, U — выход.")
	return true


func tune_end(save: bool) -> void:
	if save:
		_save_tune()
	_tune_on = false
	if _tune_panel != null:
		_tune_panel.visible = false
	var hand := _player_node()
	if hand != null and hand.has_method("flask_pose_end"):
		hand.call("flask_pose_end")
	if _liquid != null and _liquid_mat != null:
		_refresh_liquid()


func tune_key(k: int, shift: bool) -> bool:
	var step := 0.04 if shift else 0.01
	var move := 0.01 if shift else 0.001
	match k:
		KEY_TAB:
			_tune_page = (_tune_page + 1) % 2
			_apply_tune_preview()
			_refresh_tune_panel()
			return true
		KEY_ENTER, KEY_KP_ENTER:
			_save_tune()
			GameState.say("Котёл сохранён (%s)." % ProjectSettings.globalize_path(TUNE_FILE))
			return true
		KEY_BACKSPACE:
			if shift:
				DirAccess.remove_absolute(ProjectSettings.globalize_path(TUNE_FILE))
				GameState.say("Файл котла удалён — F5 вернёт исходные значения.")
			else:
				water_color = _tune_before["col"]
				pour_offset = _tune_before["pour"]
				_apply_tune_preview()
			_refresh_tune_panel()
			return true
	if _tune_page == TUNE_POUR:
		match k:
			KEY_LEFT:
				pour_offset.x -= move
			KEY_RIGHT:
				pour_offset.x += move
			KEY_UP:
				pour_offset.y += move
			KEY_DOWN:
				pour_offset.y -= move
			KEY_PAGEUP:
				pour_offset.z += move
			KEY_PAGEDOWN:
				pour_offset.z -= move
			_:
				return false
		pour_offset = pour_offset.clamp(Vector3(-0.6, -0.6, -0.6), Vector3(0.6, 0.6, 0.6))
		_apply_tune_preview()
		_refresh_tune_panel()
		return true
	var c := water_color
	match k:
		KEY_LEFT:
			c.r -= step
		KEY_RIGHT:
			c.r += step
		KEY_UP:
			c.g += step
		KEY_DOWN:
			c.g -= step
		KEY_PAGEUP:
			c.b += step
		KEY_PAGEDOWN:
			c.b -= step
		KEY_BRACKETLEFT:
			c.a -= step * 2.5
		KEY_BRACKETRIGHT:
			c.a += step * 2.5
		_:
			return false
	water_color = Color(clampf(c.r, 0.0, 1.0), clampf(c.g, 0.0, 1.0),
		clampf(c.b, 0.0, 1.0), clampf(c.a, 0.02, 1.0))
	_apply_tune_preview()
	_refresh_tune_panel()
	return true


## «Вода» tints the disc even in an empty pot; «слив» holds the clip's first
## frame over the pot and pushes the offset into the player's flask.
func _apply_tune_preview() -> void:
	var hand := _player_node()
	if _tune_page == TUNE_POUR:
		if hand != null and hand.has_method("set_flask_offset"):
			hand.call("set_flask_offset", pour_offset)
			if hand.has_method("flask_preview"):
				var aim := _pot.global_position if _pot != null else Vector3.INF
				hand.call("flask_preview", aim)
		return
	if _tune_on and hand != null and hand.has_method("flask_pose_end"):
		hand.call("flask_pose_end")
	if _liquid != null and _liquid_mat != null:
		_liquid_mat.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED if water_color.a >= 0.999 \
			else BaseMaterial3D.TRANSPARENCY_ALPHA
		_liquid_mat.albedo_color = water_color
		_liquid.visible = true


func _build_tune_panel() -> void:
	if _tune_panel != null:
		return
	_tune_layer = CanvasLayer.new()
	_tune_layer.layer = 6
	add_child(_tune_layer)
	_tune_label = Label.new()
	_tune_label.add_theme_font_size_override("font_size", DialogStyle.FONT)
	_tune_panel = DialogStyle.wrap(_tune_label)
	_tune_layer.add_child(_tune_panel)


func _refresh_tune_panel() -> void:
	if _tune_panel == null:
		return
	var w_mark := "▶ " if _tune_page == TUNE_WATER else "   "
	var p_mark := "▶ " if _tune_page == TUNE_POUR else "   "
	_tune_label.text = "КОТЁЛ · ЖИДКОСТЬ И СЛИВ\n\n%sвода: R %.2f G %.2f B %.2f A %.2f\n%sслив, старт: X %.3f Y %.3f Z %.3f м\n\nTab — страница · Shift — крупный шаг\nвода: ←/→ красный · ↑/↓ зелёный · PgUp/PgDn синий · [ ] прозрачность\nслив: ←/→ влево-вправо · ↑/↓ ниже-выше · PgUp/PgDn ближе-дальше\nEnter — сохранить · U — выход\nBackspace — откатить · Shift+Backspace — удалить файл" % [
		w_mark, water_color.r, water_color.g, water_color.b, water_color.a,
		p_mark, pour_offset.x, pour_offset.y, pour_offset.z]
	var vp: Vector2 = _tune_panel.get_viewport_rect().size
	var box: Vector2 = _tune_panel.get_combined_minimum_size()
	_tune_panel.position = Vector2(16.0, vp.y - box.y - 16.0)


func _load_tune() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(TUNE_FILE) != OK:
		return
	water_color = Color(
		float(cfg.get_value("water", "r", water_color.r)),
		float(cfg.get_value("water", "g", water_color.g)),
		float(cfg.get_value("water", "b", water_color.b)),
		float(cfg.get_value("water", "a", water_color.a)))
	pour_offset = Vector3(
		float(cfg.get_value("pour", "x", 0.0)),
		float(cfg.get_value("pour", "y", 0.0)),
		float(cfg.get_value("pour", "z", 0.0)))


func _save_tune() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("water", "r", water_color.r)
	cfg.set_value("water", "g", water_color.g)
	cfg.set_value("water", "b", water_color.b)
	cfg.set_value("water", "a", water_color.a)
	cfg.set_value("pour", "x", pour_offset.x)
	cfg.set_value("pour", "y", pour_offset.y)
	cfg.set_value("pour", "z", pour_offset.z)
	cfg.save(TUNE_FILE)


## R explains itself: a lowered pot that stays quiet (no water, cold hearth, no
## ingredients) read as the game doing nothing, so name the missing piece.
func _say_boil_state() -> void:
	if not _has_water and not _fire:
		GameState.say("Котёл пуст, очаг холодный — налей воды (E) и разожги костёр (F).")
	elif not _has_water:
		GameState.say("Котёл пуст — налей воды (E).")
	elif not _fire:
		GameState.say("Очаг холодный — разожги костёр (F).")
	elif _combo.is_empty():
		GameState.say("Вода кипит — брось ингредиент (E), затем поставь часы (H).")
	elif _need > _done:
		GameState.say("Кипит — поставь часы (H): один отсчёт на зелье.")
	else:
		GameState.say("Зелье готово — сними котёл (R) и слей в склянку (T).")


func _add_water() -> void:
	_run(GameData.al("water_seconds", 0.9), func() -> void:
		_has_water = true
		_refresh_liquid()
		GameState.say("В котле вода. Дальше — один ингредиент."))


## `ground` = it was pounded in the mortar first: the boil count halves and the
## step reads as stronger, because the good stuff is already out of the fibres.
func _dump(id: String, ground := false) -> void:
	if not _has_water:
		GameState.say("Сначала вода.")
		return
	if _combo.size() >= int(GameData.al("pot_slots", 3.0)):
		GameState.say("В котле не помещается больше — слей (T).")
		return
	var ing := GameData.ingredient(id)
	if ing.is_empty() or ing.get("category", "") != "forage":
		GameState.say("Не для алхимии.")
		return
	GameState.clear_carry()
	_run(GameData.al("dump_seconds", 0.7), func() -> void:
		_combo.append(id)
		_ground.append(ground)
		_ratios.append(0.0)
		# one pot, one countdown: whatever went in cooks together, so a potion
		# is exactly one run of the glass, not a turn per leaf
		_need = 1
		_done = 0
		_refresh_liquid()
		_refresh_hg()
		if _boiling():
			_burst(_evap)
		var nm := str(ing.get("name", id))
		if ground:
			nm = "Растёртое: " + nm
		GameState.say("%s внутри. Опусти котёл (R), разожги костёр (F) и поставь часы (H) — %d с."
			% [nm, int(GameData.al("turn_seconds", 10.0))]))


func _set_pot(down: bool, instant := false) -> void:
	_down = down
	if _pot == null:
		return
	var to := _pot_rest_y - GameData.al("pot_drop", 0.5) if down else _pot_rest_y
	if down:
		# half a metre toward the fire, but the kettle never goes under the floor
		to = maxf(to, GameData.al("pot_floor", 0.12) + _pot_bottom_dy)
	if instant or not anim_enabled:
		_ease_pot_y(to)
		return
	GameState.set_busy(true)
	var tw := create_tween()
	tw.tween_method(_ease_pot_y, _pot.position.y, to, GameData.al("raise_seconds", 1.1))
	tw.tween_callback(func() -> void: GameState.set_busy(false))


## The hanging rope only exists in the code-built bench; a scene that hangs the
## pot on chains simply has no rope and nothing is drawn for it.
func _ease_pot_y(y: float) -> void:
	if _pot == null:
		return
	_pot.position.y = y
	if _rope == null or _rope.mesh == null:
		return
	var top := y + POT_H
	var len := maxf(0.04, APEX_Y - top)
	_rope.mesh.height = len
	_rope.position = Vector3(FIRE_X, top + len * 0.5, 0)


## ---------- pouring ----------

## The nose the brew runs out of. A scene can author its own "Spout"/"Носик" node
## under the pot; otherwise a short copper stub is fitted to the kettle's front
## so the stream has somewhere honest to come from.
func _ensure_spout() -> void:
	if _pot == null:
		return
	for c in _pot.find_children("*", "Node3D", true, false):
		var nm := str(c.name).to_lower()
		if nm == "spout" or nm == "носик" or nm.contains("spout") or nm.contains("носик"):
			_spout = c as Node3D
			return
	var bb := _kettle_bb()
	var host := _kettle_host()
	var r := minf(bb.size.x, bb.size.z) * 0.5
	_spout = _cyl(0.022, 0.15, Color(0.42, 0.34, 0.22))
	_spout.name = "Spout"
	_spout.rotation_degrees = Vector3(52, 0, 0)   # muzzle points down and out
	_spout.position = Vector3(0, (bb.end.y - 0.06) - host.global_position.y, r * 0.95)
	host.add_child(_spout)


## Where the brew leaves the pot, in the bench's own space.
func _spout_tip() -> Vector3:
	if _spout == null:
		return Vector3(FIRE_X, POT_H * 0.5, LIQ_R)
	var t := _spout.global_transform
	return to_local(t.origin + t.basis.y * 0.07)


func _ensure_stream() -> void:
	if _stream != null:
		return
	_stream = _cyl(0.013, 0.1, Color(0.72, 0.82, 0.6))
	_stream.name = "Stream"
	var m := _stream.material_override as StandardMaterial3D
	if m != null:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.emission_enabled = true
		m.emission = Color(0.6, 0.72, 0.5)
		m.emission_energy_multiplier = 0.7
	_stream.visible = false
	add_child(_stream)


func _refresh_stream() -> void:
	if _stream == null or not _stream.visible:
		return
	var a := _spout_tip()
	var b := _pour_target
	var d := b - a
	if d.length_squared() < 1e-6:
		return
	var mesh := _stream.mesh as CylinderMesh
	if mesh == null:
		mesh = CylinderMesh.new()
		_stream.mesh = mesh
	mesh.height = d.length()
	mesh.top_radius = GameData.al("stream_r", 0.013)
	mesh.bottom_radius = GameData.al("stream_r", 0.013) * 0.7
	_stream.position = a + d * 0.5
	_stream.basis = Basis(Quaternion(Vector3.UP, d.normalized()))


## The glass that does the catching: kislotabezrishki.glb, the one model in the
## set without a lid, so the stream visibly goes into it. With the glb missing
## the real rack flask is lifted instead.
func _ensure_pour_prop() -> void:
	if _pour_prop != null:
		return
	var path := OPEN_FLASK_MODEL
	if path == "" or not ResourceLoader.exists(path):
		return
	var holder := Node3D.new()
	holder.name = "PourFlask"
	add_child(holder)
	var scene: PackedScene = load(path)
	if scene != null:
		var m := scene.instantiate() as Node3D
		if m != null:
			holder.add_child(m)
			PropFit.fit(m, holder, GameData.al("flask_open_size", 0.2), true)
			# the glb ships opaque green glass: it reads as a crate, not a glass
			for mi in m.find_children("*", "MeshInstance3D", true, false):
				var gm := StandardMaterial3D.new()
				gm.albedo_color = Color(0.8, 0.88, 0.92, 0.3)
				gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				gm.roughness = 0.15
				mi.material_override = gm
			var mb := PropFit.aabb_of(m)
			var pivot := Node3D.new()
			pivot.name = "PropFill"
			holder.add_child(pivot)
			pivot.position = holder.to_local(Vector3(mb.get_center().x,
				mb.position.y + mb.size.y * 0.1, mb.get_center().z))
			var h := mb.size.y * 0.55
			var fm := StandardMaterial3D.new()
			fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			fm.albedo_color = Color(1, 1, 1, 0.95)
			var col := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = minf(mb.size.x, mb.size.z) * 0.28
			cm.bottom_radius = cm.top_radius
			cm.height = h
			col.mesh = cm
			col.material_override = fm
			col.position = Vector3(0, h * 0.5, 0)
			pivot.add_child(col)
			pivot.scale = Vector3(1, 0.01, 1)
			_prop_fill = pivot
			_prop_fill_mat = fm
		else:
			holder.queue_free()
			return
	holder.visible = false
	_pour_prop = holder


func _pour_flask_node(idx: int) -> Node3D:
	var list := _collect_flasks()
	if idx < 0 or idx >= list.size():
		return null
	return list[idx] as Node3D


## Lift a glass under the nose, run the stream, put it back. Everything is
## measured from where the scene left the flask, so a moved rack still works.
## The brew waits `hand_lead` seconds: the hands take the flask first, and only
## then does the kettle lean and the stream run.
func _pour_start(idx: int) -> void:
	_pour_idx = idx
	var node := _pour_flask_node(idx)
	if node == null:
		_pour_idx = -1
		return
	_pour_home = node.global_transform
	# the glass goes to the nose, not straight up: otherwise the stream misses it
	var lift := 0.0
	if _pot != null and _pot_rest_y > _pot.position.y + 0.04:
		lift = _pot_rest_y - _pot.position.y
	# the stream is caught by the MOUTH of the glass, so its body hangs below
	var mouth := _spout_tip() + Vector3(0, lift + GameData.al("pour_gap", -0.16), 0)
	_pour_target = mouth
	var catch := mouth - Vector3(0, PropFit.aabb_of(node).size.y * 0.92, 0)
	# tilt the kettle toward its own nose: the brew runs out, it does not teleport
	var dir := _spout_tip() - _pot.position
	dir.y = 0.0
	if dir.length_squared() < 1e-4:
		dir = Vector3.BACK
	_tilt_axis = dir.normalized().cross(Vector3.UP)
	var secs: float = GameData.al("pour_lead", 0.25)
	var lead: float = GameData.al("hand_lead", 0.8) if anim_enabled else 0.0
	# the pour is in the player's hands: the designer's "flask_pour" is the
	# visual, so the rack glass steps aside and only reappears, filled, after
	var hand := _player_node()
	var aim := _pot.global_position if _pot != null else _pour_target
	var by_hand := hand != null and hand.has_method("flask_pose") \
		and bool(hand.call("flask_pose", lead + secs + GameData.al("drain_seconds", 1.6), aim))
	if by_hand:
		_pour_by_hand = true
		node.visible = false
		if _pour_prop != null:
			_pour_prop.visible = false
	elif _pour_prop != null:
		_pour_prop.global_position = _pour_home.origin
		_pour_prop.visible = true
		node.visible = false
	if lead > 0.01:
		var wait := create_tween()
		wait.tween_interval(lead)
		wait.tween_callback(_pour_flow.bind(node, catch, secs, by_hand))
	else:
		_pour_flow(node, catch, secs, by_hand)


## Everything that makes the brew run: stream, kettle lean, rising level.
func _pour_flow(node: Node3D, catch: Vector3, secs: float, by_hand: bool) -> void:
	if _stream != null:
		_stream.visible = true
		_refresh_stream()
	# the disc would hang outside the leaning kettle: empty it as the brew runs out
	var fade := create_tween()
	fade.tween_property(_liquid_mat, "albedo_color:a", 0.0, secs)
	var brew := Color(0.45, 0.42, 0.25)
	if _last != null:
		var arr: Array = GameData.recipe_by_id(_last.product_id).get("color", [])
		if arr.size() >= 3:
			brew = Color(arr[0], arr[1], arr[2])
	if _stream != null:
		var sm := _stream.material_override as StandardMaterial3D
		if sm != null:
			sm.albedo_color = Color(brew.r, brew.g, brew.b, 0.9)
			sm.emission = brew
	if _prop_fill != null:
		_prop_fill_mat.albedo_color = Color(brew.r, brew.g, brew.b, 0.95)
		_prop_fill_mat.emission_enabled = true
		_prop_fill_mat.emission = brew
		_prop_fill_mat.emission_energy_multiplier = 0.35
		_prop_fill.scale = Vector3(1, 0.01, 1)
		var grow := create_tween()
		grow.tween_property(_prop_fill, "scale:y", 1.0,
			GameData.al("drain_seconds", 1.6) * 0.85)
	_pour_pot_y = _pot.position.y
	if _pot_rest_y > _pour_pot_y + 0.04:
		# you lift the kettle off the fire to drain it, and the glass comes up to it
		var up := create_tween()
		up.tween_method(_ease_pot_y, _pot.position.y, _pot_rest_y, secs)
	var tilt := create_tween()
	tilt.tween_method(_set_tilt, _tilt_deg, -38.0, secs)
	if not by_hand:
		var tw := create_tween()
		tw.tween_property(_pour_prop if _pour_prop != null else node, "global_position",
			to_global(catch), secs)


## The body that presses the keys; the flask pose lives on it.
func _player_node() -> Node:
	if get_tree() == null:
		return null
	return get_tree().get_first_node_in_group("player")



## The kettle leans on its nose while draining; chains and liquid surface stay put.
func _set_tilt(deg: float) -> void:
	_tilt_deg = deg
	var host := _kettle_host()
	if host == null:
		return
	host.basis = Basis(_tilt_axis, deg_to_rad(deg)) * _pot_base_basis


func _pour_finish() -> void:
	var by_hand := _pour_by_hand
	if by_hand:
		_pour_by_hand = false
		var hand := _player_node()
		if hand != null and hand.has_method("flask_pose_end"):
			hand.call("flask_pose_end")
	if _stream != null:
		_stream.visible = false
	if _prop_fill != null:
		_prop_fill.scale = Vector3(1, 0.01, 1)
	var untilt := create_tween()
	untilt.tween_method(_set_tilt, _tilt_deg, 0.0, GameData.al("pour_lead", 0.25))
	if _pot != null and absf(_pot.position.y - _pour_pot_y) > 0.02:
		var back_y := create_tween()
		back_y.tween_method(_ease_pot_y, _pot.position.y, _pour_pot_y,
			GameData.al("pour_lead", 0.25))
	var node := _pour_flask_node(_pour_idx)
	_pour_idx = -1
	if node == null:
		if _pour_prop != null:
			_pour_prop.visible = false
		return
	if by_hand:
		# the clip ends with the flask taken: it does not fly back to its spot,
		# the bare glass just reappears where it stood (the potion went to the bag)
		if _pour_prop != null:
			_pour_prop.visible = false
		node.visible = true
		return
	if _pour_prop == null:
		node.visible = true
		var tw := create_tween()
		tw.tween_property(node, "global_position", _pour_home.origin,
			GameData.al("pour_lead", 0.25))
		return
	var back := create_tween()
	back.tween_property(_pour_prop, "global_position", _pour_home.origin,
		GameData.al("pour_lead", 0.25))
	back.tween_callback(func() -> void:
		if _pour_prop != null:
			_pour_prop.visible = false
		node.visible = true)


func _toggle_fire() -> void:
	_fire = not _fire
	if _flames != null:
		_flames.visible = _fire
		_flames.emitting = _fire
	if _glow != null:
		_glow.visible = _fire
	if _fire:
		_burst(_spark)
	else:
		_burst(_smoke)
	GameState.say("Костёр: %s" % ("горит" if _fire else "погас"))


func _fire_off_visuals() -> void:
	if _flames != null:
		_flames.emitting = false
		_flames.visible = false
	if _glow != null:
		_glow.visible = false


## Visible boil: fire + lowered pot + water. Whether a turn counts is a separate
## question — an empty kettle boils too, it just has nothing to cook yet.
func _boiling() -> bool:
	return _fire and _down and _has_water


## H — flip the hourglass. The turn is NOT granted here: it lands when the sand
## has run through, so the hourglass itself is the timer. The glass flips
## whether or not anything is brewing — only a real boil counts the turn.
func _flip_hourglass() -> bool:
	if not _hg.flip():
		GameState.say("Часы ещё идут.")
		return false
	_stew_t = 0.0
	if _boiling() and _need > _done:
		GameState.say("Поставил часы — %d с, потом снимай котёл."
			% int(GameData.al("turn_seconds", 10.0)))
	elif _boiling():
		if _combo.is_empty():
			GameState.say("Котёл кипит. Клади ингредиент — тогда часы пойдут в зачёт.")
		else:
			GameState.say("Зелье уже готово — сними котёл (R) и слей (T).")
	elif _has_water and _need > 0 and _need <= _done:
		GameState.say("Зелье уже готово — слей (T).")
	else:
		GameState.say("Поставил часы.")
	return true


func _on_turn_done() -> void:
	_stew_t = 0.0
	if _boiling() and _need > _done:
		# the sand landing is the whole potion: one glass, one countdown
		_done = _need
		for i in _ratios.size():
			_ratios[i] = 1.0
		GameState.say("Песок лёг — зелье готово. Сними котёл (R) и слей в склянку (T).")
	elif _boiling():
		if _combo.is_empty():
			GameState.say("Песок пересыпался — в котле пока только вода.")
		else:
			GameState.say("Зелье уже готово — сними котёл (R) и слей (T).")
	else:
		GameState.say("Песок пересыпался — котёл не варился.")
	_refresh_hg()


## One small body per glass, sitting exactly where the glass is. Without them
## the whole bench is a single clickable box, so you could never aim at a flask
## or see which one an action would fill. Sizes come from the meshes, so moving
## or scaling a glass in the editor moves its collider with it.
## A hitbox he drew around the whole rack replaces all of them (see below).
func _ensure_flask_bodies() -> void:
	if _authored_shape(flask_root) != null:
		return
	var list := _collect_flasks()
	for i in list.size():
		if i < _flask_bodies.size() and _flask_bodies[i] != null \
				and is_instance_valid(_flask_bodies[i]):
			(_flask_bodies[i] as Node).set_meta("slot", i)
			continue
		var c := list[i] as Node3D
		if c == null:
			continue
		var bb := PropFit.aabb_of(c)
		if bb.get_volume() <= 1e-6:
			bb = AABB(c.global_position - Vector3(0.06, 0.06, 0.06),
				Vector3(0.12, 0.16, 0.12))
		var body: Interactable = Slot.new()
		body.name = "FlaskBody%d" % (i + 1)
		body.bind(i, self)
		var col := CollisionShape3D.new()
		col.name = "Shape"
		var shape := CylinderShape3D.new()
		# the glass itself, not a padded bubble around it: a bigger hit area is
		# what the shape says, never what the code guesses on top
		shape.height = maxf(0.04, bb.size.y)
		shape.radius = maxf(0.03, minf(bb.size.x, bb.size.z) * 0.5)
		col.shape = shape
		body.add_child(col)
		add_child(body)
		body.global_position = bb.position + bb.size * 0.5
		while _flask_bodies.size() <= i:
			_flask_bodies.append(null)
		_flask_bodies[i] = body


## Котёл — отдельный кликабельный предмет, а не часть стола: тело вешается внутрь
## узла котла, поэтому наверх по цепочке и вниз оно едет само. Хитбокс, который
## он нарисовал в сцене, переносится сюда как есть.
func _ensure_pot_body() -> void:
	if _pot == null or _pot.get_node_or_null("PotBody") != null:
		return
	var body: Interactable = PotBody.new()
	body.name = "PotBody"
	body.bind(self, _pot)
	_pot.add_child(body)
	var shaped := _authored_shape(_pot)
	if shaped != null:
		body.global_position = shaped.global_position
		shaped.reparent(body, true)
		body.mask_glow = true
		return
	var bb := PropFit.aabb_of(_pot)
	var col := CollisionShape3D.new()
	col.name = "Shape"
	var shape := BoxShape3D.new()
	# world metres of model, with the pot node's own scale undone: the body hangs
	# under that node and would inherit it a second time
	var gs := _pot.global_transform.basis.get_scale()
	shape.size = Vector3(maxf(0.05, bb.size.x / maxf(0.01, absf(gs.x))),
		maxf(0.05, bb.size.y / maxf(0.01, absf(gs.y))),
		maxf(0.05, bb.size.z / maxf(0.01, absf(gs.z))))
	col.shape = shape
	body.add_child(col)
	body.global_position = bb.position + bb.size * 0.5


## Часы отвечают прицелу так же, как котёл: тело висит на самом узле часов, а
## коробка — либо та, что нарисована в сцене, либо снятая с модели часов.
func _ensure_hg_body() -> void:
	if _hg == null or _hg.get_node_or_null("HourglassBody") != null:
		return
	var body: Interactable = HgBody.new()
	body.name = "HourglassBody"
	body.bind(self, _hg)
	_hg.add_child(body)
	var shaped := _authored_shape(_hg)
	if shaped != null:
		body.global_position = shaped.global_position
		shaped.reparent(body, true)
		return
	var bb := PropFit.aabb_of(_hg)
	body.global_position = bb.get_center()
	var col := CollisionShape3D.new()
	col.name = "Shape"
	body.add_child(col)
	PropFit.wrap(body, _hg, col)


## Один хитбокс на всю стойку со склянками: пока его не было, луч бился в
## безымянное тело и фокус уходил столу. Его форма переносится как есть.
func _ensure_flask_rack() -> void:
	if flask_root == null or flask_root.get_node_or_null("FlaskRackBody") != null:
		return
	var shaped := _authored_shape(flask_root)
	if shaped == null:
		return
	var body: Interactable = Rack.new()
	body.name = "FlaskRackBody"
	body.bind(self, flask_root)
	add_child(body)
	body.global_position = shaped.global_position
	shaped.reparent(body, true)


## The first collision shape anywhere under a node — the one the designer drew.
func _authored_shape(root: Node) -> CollisionShape3D:
	if root == null:
		return null
	for c in root.find_children("*", "CollisionShape3D", true, false):
		if c is CollisionShape3D:
			return c
	return null


## 1 = free, 0 = already holds something, -1 = no such glass.
func flask_free_at(i: int) -> int:
	if i < 0 or i >= _flask_used.size():
		return -1
	return 1 if bool(_flask_used[i]) == false else 0


## E on a single glass: drain into that one, or say why it will not take more.
func flask_drain(i: int) -> void:
	if GameState.busy:
		return
	if flask_free_at(i) == 0:
		GameState.say("Склянка %d уже занята." % (i + 1))
		return
	_drain(i)


## E on the whole rack: the pour goes into the glass closest to the crosshair,
## so pointing at the left of the stand fills the left glass.
func flask_drain_near(at: Vector3) -> void:
	flask_drain(_nearest_flask(at, false))


## E on the rack as the player means it: with a finished brew in the pot and a
## free glass it pours; otherwise it takes the filled glass nearest the
## crosshair off the rack (a full rack has to be emptied before the next pour).
func flask_use_near(at: Vector3) -> void:
	if GameState.busy:
		return
	if not drain_ready() or _free_flasks() == 0:
		var full := _nearest_flask(at, true)
		if full >= 0:
			flask_take(full)
			return
	flask_drain_near(at)


## The pot holds a brew whose step is fully boiled: T / E on a glass pours it.
func drain_ready() -> bool:
	return _has_water and not _combo.is_empty() and _need <= _done


## Index of the glass nearest `at` that is filled (`filled`) or empty; -1 = none.
func _nearest_flask(at: Vector3, filled: bool) -> int:
	var list := _collect_flasks()
	var best := -1
	var best_d := INF
	for i in mini(list.size(), _flask_used.size()):
		if bool(_flask_used[i]) != filled:
			continue
		var d := (list[i] as Node3D).global_position.distance_to(at)
		if best < 0 or d < best_d:
			best_d = d
			best = i
	return best


func flask_potion_at(i: int) -> String:
	if i < 0 or i >= _flask_potion.size():
		return ""
	return str(_flask_potion[i])


func flask_full_count() -> int:
	return _flask_used.count(true)


## A brewed potion stands in its glass until you take it: E on a filled flask
## lifts it off and the glass is empty for the next brew. The potion went into
## the bag when it was poured, so taking it only frees the glass.
func flask_take(i: int) -> void:
	if GameState.busy:
		return
	if flask_free_at(i) != 0:
		GameState.say("Склянка %d пуста." % (i + 1))
		return
	if GameState.carry != "":
		GameState.say("Сначала освободи руки (G).")
		return
	var id := flask_potion_at(i)
	var nm := GameData.product_name(id) if id != "" else "зелье"
	_flask_used[i] = false
	if i < _flask_potion.size():
		_flask_potion[i] = ""
	GameState.say("Забрал со стойки: %s. Склянка %d свободна." % [nm, i + 1])
	var list := _collect_flasks()
	var node: Node3D = list[i] as Node3D if i < list.size() else null
	Suspicion.report("saw_potion", (node.global_position if node != null else global_position) + Vector3(0, 0.3, 0))
	if node != null and node.is_inside_tree():
		Sfx.play("take_wet", node.global_position)
	if not anim_enabled or node == null:
		_clear_flask_look(i)
		return
	# the glass lifts off the rack and settles back empty
	var y0 := node.position.y
	var lift := GameData.al("lift_seconds", 0.55)
	var tw := create_tween()
	tw.tween_property(node, "position:y", y0 + 0.08, lift * 0.4) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func() -> void:
		if not bool(_flask_used[i]):   # a pour may already have filled it again
			_clear_flask_look(i))
	tw.tween_property(node, "position:y", y0, lift * 0.6) \
		.set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)


## Back to bare glass: no tint on the flask, no brew column inside it.
func _clear_flask_look(i: int) -> void:
	if i >= 0 and i < _flask_mats.size():
		var mat: StandardMaterial3D = _flask_mats[i]
		mat.albedo_color = Color(1, 1, 1, 0.5) if mat.albedo_texture != null \
			else Color(0.8, 0.88, 0.92, 0.5)
		mat.emission = Color(0.1, 0.1, 0.1)
		mat.emission_energy_multiplier = 0.0
	if i >= 0 and i < _flask_fills.size() and _flask_fills[i] != null \
			and is_instance_valid(_flask_fills[i]):
		var fm := (_flask_fills[i] as MeshInstance3D).material_override as StandardMaterial3D
		if fm != null:
			fm.albedo_color = Color(0.5, 0.45, 0.3, 0.0)
			fm.emission_enabled = false


func flask_free_count() -> int:
	return _free_flasks()


func flask_total() -> int:
	return _flask_used.size()


func _drain(idx := -1) -> void:
	if not _has_water:
		GameState.say("Сливать нечего — котёл пуст.")
		return
	if _combo.is_empty():
		_has_water = false
		_refresh_liquid()
		GameState.say("Там была только вода. Выплеснул.")
		return
	if _need > _done:
		GameState.say("Ещё не готово — поставь часы (H) и дождись песка.")
		return
	if idx < 0 or flask_free_at(idx) != 1:
		idx = _flask_used.find(false)
		if idx < 0:
			idx = _flask_filled % maxi(1, _flask_mats.size())
	_pour_pick = idx
	# the hand needs its lead-in before the brew starts running
	var lead: float = GameData.al("hand_lead", 0.8) if anim_enabled else 0.0
	if anim_enabled:
		_pour_start(idx)
	_run(lead + GameData.al("drain_seconds", 1.6), _finish_drain)


func _finish_drain() -> void:
	var res := BrewLogic.brew_alchemy(_combo, _ratios, _stewed, _ground)
	_last = res
	var by_hand := _pour_by_hand
	_pour_finish()
	GameState.add_item(res.product_id, 1)
	if res.matched:
		GameState.learn_recipe(res.product_id)
	# a fresh potion in the glass: any dwarf who sees the bench remembers it, and
	# a smelly brew is noticed by everyone close enough, wherever they look
	var at := global_position + Vector3(0.0, 1.0, 0.0)
	Suspicion.report("saw_potion", at)
	var stench := BrewLogic.combo_stench(_combo, _ground)
	if stench > 0.0:
		Suspicion.report("stench", at, GameData.al("suspicion_per_stench", 8.0) * stench)
	if by_hand:
		# the flask left with the player: the slot's glass stays bare
		_pour_pick = -1
	else:
		_tint_flask(res)
	_has_water = false
	_combo.clear()
	_ratios.clear()
	_ground.clear()
	_need = 0
	_done = 0
	_stewed = false
	_stew_t = 0.0
	_refresh_liquid()
	_refresh_hg()
	GameState.say("%s: %s — в сумке. %s" % [
		"Готово" if res.matched else "Бурда", res.product_name, res.effect_text])


func _tint_flask(res: BrewLogic.BrewResult) -> void:
	if _flask_mats.is_empty():
		return
	var idx := _pour_pick if _pour_pick >= 0 and _pour_pick < _flask_used.size() \
		and bool(_flask_used[_pour_pick]) == false else -1
	if idx < 0:
		idx = _flask_used.find(false)
	if idx < 0:
		# the rack is full: recycle the oldest instead of losing the effect
		idx = _flask_filled % _flask_mats.size()
	_pour_pick = -1
	_flask_used[idx] = true
	while _flask_potion.size() < _flask_used.size():
		_flask_potion.append("")
	_flask_potion[idx] = res.product_id
	_flask_filled += 1
	var c := Color(0.45, 0.42, 0.25)
	var arr: Array = GameData.recipe_by_id(res.product_id).get("color", [])
	if arr.size() >= 3:
		c = Color(arr[0], arr[1], arr[2])
	var mat: StandardMaterial3D = _flask_mats[idx]
	# the glass only takes a hint of the brew: the column inside is what reads as
	# "filled", a fully tinted glass looks like a different object
	mat.albedo_color = Color(c.r, c.g, c.b, 0.3)
	mat.emission = c
	mat.emission_energy_multiplier = 0.12
	if idx < _flask_fills.size() and _flask_fills[idx] != null \
			and is_instance_valid(_flask_fills[idx]):
		var fm := (_flask_fills[idx] as MeshInstance3D).material_override as StandardMaterial3D
		if fm != null:
			fm.albedo_color = Color(c.r, c.g, c.b, 0.95)
			fm.emission_enabled = true
			fm.emission = c
			fm.emission_energy_multiplier = 0.35


## How many flasks still show nothing.
func _free_flasks() -> int:
	return _flask_used.count(false)


func _refresh_liquid() -> void:
	if _liquid == null:
		return
	_liquid.visible = _has_water
	if not _has_water:
		return
	var mix := water_color   # plain water before anything is dumped
	if not _combo.is_empty():
		mix = Color(0.0, 0.0, 0.0)
		for id in _combo:
			var ic := GameData.ingredient_color(id)
			mix += Color(ic.r, ic.g, ic.b, 0.0)
		var n := float(_combo.size())
		mix = Color(mix.r / n, mix.g / n, mix.b / n)
		# averaged handfuls read as muddy grey: keep the brew's own hue loud so
		# venom-green and orchid-red stay recognisable in the pot
		mix.s = clampf(mix.s * 1.7 + 0.12, 0.0, 1.0)
		mix.v = clampf(mix.v * 1.15 + 0.05, 0.0, 1.0)
		# a full match reads as the potion itself, not as the average of its parts
		var rec := GameData.recipe_for(_combo)
		var rc: Array = rec.get("color", [])
		if rc.size() >= 3:
			mix = mix.lerp(Color(rc[0], rc[1], rc[2]), 0.8)
		if _stewed:
			mix = mix.lerp(Color(0.35, 0.32, 0.24), 0.55)
	# while the kettle leans the disc is faded out; a refresh must not un-fade it
	var a := 0.0 if _pour_idx >= 0 else mix.a
	mix.a = a
	_liquid_mat.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED if a >= 0.999 \
		else BaseMaterial3D.TRANSPARENCY_ALPHA
	_liquid_mat.albedo_color = mix


## The level disc belongs just under the kettle rim and narrow enough to stay
## inside the wall. An authored disc wider than the kettle reads as a blue band
## around the pot instead of water in it, and one sunk to the floor hides entirely.
func _fit_liquid() -> void:
	if _pot == null:
		return
	var bb := _kettle_bb()
	var lb := PropFit.aabb_of(_liquid)
	var cur := maxf(0.001, minf(lb.size.x, lb.size.z) * 0.5)
	var f := minf(bb.size.x, bb.size.z) * 0.5 * 0.82 / cur
	_liquid.scale = _liquid.scale * Vector3(f, 1.0, f)
	# the disc rides the kettle axis: an authored off-centre disc pokes through
	# the wall on one side and reads as a band around the pot
	var rim := Vector3(bb.get_center().x, bb.end.y - 0.02, bb.get_center().z)
	var parent := _liquid.get_parent() as Node3D
	var local := parent.to_local(rim) if parent != null else rim
	_liquid_rest_y = local.y - GameData.al("liquid_sink", 0.06)
	_liquid.position = Vector3(local.x, _liquid_rest_y, local.z)


## The kettle body alone: chains, rope and spout must not stretch the measure the
## water level and the steam are hung from.
func _kettle_bb() -> AABB:
	return PropFit.aabb_of(_kettle_host())


## The node that tilts when pouring: the kettle body, not the chains above it.
## An empty "PotModel" wrapper does not count: the body is the biggest mesh
## hanging straight off the pot node.
func _kettle_host() -> Node3D:
	if _pot == null:
		return null
	for c in _pot.find_children("PotModel", "Node3D", true, false):
		for mi in (c as Node3D).find_children("*", "MeshInstance3D", true, false):
			if str(mi.name) != "Spout":
				return c as Node3D
	var best: Node3D = null
	var best_v := 0.0
	for c in _pot.get_children():
		if c is MeshInstance3D:
			var v := PropFit.aabb_of(c).get_volume()
			if v > best_v:
				best_v = v
				best = c as Node3D
	return best if best != null else _pot


func _refresh_hg() -> void:
	if _hg != null:
		_hg.set_counts(_done, _need)


## Everything the player does takes a moment, and during that moment the whole
## body is committed: no other action can start (GameState.busy).
func _run(secs: float, fn: Callable) -> void:
	if not anim_enabled or secs <= 0.0:
		fn.call()
		return
	GameState.set_busy(true)
	var tw := create_tween()
	tw.tween_interval(secs)
	tw.tween_callback(func() -> void:
		GameState.set_busy(false)
		fn.call())


# ---------- readouts / cheat / tests ----------

func _stage() -> String:
	if not _has_water:
		return "dry"
	if _combo.is_empty():
		return "watered"
	if _stewed:
		return "stewed"
	if _need > _done:
		return "boiling"
	if _combo.size() < int(GameData.al("pot_slots", 3.0)):
		return "next"
	return "drain"


func _process(delta: float) -> void:
	var boiling := _boiling()
	if _stream != null and _stream.visible:
		_refresh_stream()
	if _liquid != null and _liquid.visible and boiling:
		_liquid.position.y = _liquid_rest_y + sin(Time.get_ticks_msec() * 0.008) * 0.006
	if _glow != null and _glow.visible:
		_glow.light_energy = 0.9 + sin(Time.get_ticks_msec() * 0.013) * 0.18
	if _steam != null:
		_steam.visible = boiling
		_steam.emitting = boiling
	if _bubbles != null:
		_bubbles.visible = boiling
		_bubbles.emitting = boiling
	if boiling and _need > _done:
		_stew_t = 0.0
	elif _fire and _down and _has_water and not _combo.is_empty():
		# the countdown has landed: the pot is ready and only the hand taking it
		# off the fire stops the clock on the good window
		_stew_t += delta
		if not _stewed and _stew_t > GameData.al("over_stew_seconds", 5.0):
			_stewed = true
			_refresh_liquid()
			_burst(_evap)
			GameState.say("Варево переварилось — бурда.")


func debug_state() -> Dictionary:
	return {
		"stage": _stage(), "water": _has_water, "combo": _combo.duplicate(),
		"ratios": _ratios.duplicate(), "ground": _ground.duplicate(),
		"need": _need, "done": _done,
		"fire": _fire, "down": _down, "stewed": _stewed,
		"flasks": _flask_mats.size(), "free": _free_flasks(),
	}


func last_result() -> BrewLogic.BrewResult:
	return _last


## Test / cheat hook: skip the animations so a headless run needs no frames.
func bench_no_anim() -> void:
	anim_enabled = false
	if get_tree() == null:
		return
	for p in get_tree().get_nodes_in_group("alchemy_props"):
		if p.has_method("set_anim"):
			p.set_anim(false)
	if _bowl != null and _bowl.has_method("set_anim"):
		_bowl.set_anim(false)


## Test / cheat hook: drop an ingredient in without carrying it.
func bench_add_ingredient(id: String, ground := false) -> void:
	_dump(id, ground)


## Test / cheat hook: fill the pot without walking a bucket from the well.
func bench_add_water() -> void:
	_has_water = true
	_refresh_liquid()


func bench_turn() -> void:
	if _flip_hourglass():
		_hg.complete_now()


func bench_set_fire(v: bool) -> void:
	var changed := v != _fire
	_fire = v
	if _flames != null:
		_flames.visible = v
		_flames.emitting = v
	if _glow != null:
		_glow.visible = v
	if changed:
		_burst(_spark if v else _smoke)


func bench_set_pot(v: bool) -> void:
	_set_pot(v, true)


func bench_drain() -> void:
	_drain()


func bench_reset() -> void:
	_has_water = false
	_combo.clear()
	_ratios.clear()
	_ground.clear()
	_need = 0
	_done = 0
	_stewed = false
	_stew_t = 0.0
	_flask_filled = 0
	for i in _flask_used.size():
		_flask_used[i] = false
		if i < _flask_potion.size():
			_flask_potion[i] = ""
		_clear_flask_look(i)
	_last = null
	_set_tilt(0.0)
	if _prop_fill != null:
		_prop_fill.scale = Vector3(1, 0.01, 1)
	bench_set_fire(false)
	_set_pot(false, true)
	_refresh_liquid()
	_refresh_hg()


# ---------- authored scene ----------

## Everything the builders above make by hand, taken from the scene instead.
## Only references are resolved here: no scaling, no moving, so the bench can be
## rearranged in the editor and the logic still points at the right nodes.
func _link_scene() -> void:
	_pot = pot_root if pot_root != null else _find_node("Node3D", "Pot") as Node3D
	_liquid = (pot_liquid if pot_liquid != null
		else _find_node("MeshInstance3D", "Liquid") as MeshInstance3D)
	_rope = pot_rope
	_steam = (pot_steam if pot_steam != null
		else _find_node("CPUParticles3D", "Steam") as CPUParticles3D)
	_flames = (fire_flames if fire_flames != null
		else _find_node("CPUParticles3D", "Flame") as CPUParticles3D)
	_glow = fire_glow if fire_glow != null else _find_node("OmniLight3D", "Glow") as OmniLight3D
	if _steam == null and _pot != null:
		_steam = _make_steam()
	if _flames == null and _pot != null:
		_flames = _make_flames()
	_hg = hourglass_node if hourglass_node != null else _find_node("Node3D", "Hourglass") as Node3D
	if props_root == null:
		props_root = _find_node("Node3D", "Props") as Node3D
	if flask_root == null:
		flask_root = _find_node("Node3D", "Flask") as Node3D
	if _liquid != null:
		# a scene material may be shared by several meshes: own a copy before
		# mixing colours into it
		var shared := _liquid.material_override as StandardMaterial3D
		_liquid_mat = shared.duplicate() as StandardMaterial3D if shared != null else null
		if _liquid_mat == null:
			_liquid_mat = PsxTex.psx_material(PsxTex.liquid(7331), Color(0.55, 0.75, 0.9))
		_liquid.material_override = _liquid_mat
	if _rope != null and _rope.mesh == null:
		_rope.mesh = CylinderMesh.new()
	if _hg != null:
		_hg.run_seconds = float(GameData.al("turn_seconds", 5.0))
		if not _hg.turn_finished.is_connected(_on_turn_done):
			_hg.turn_finished.connect(_on_turn_done)
	if props_root != null:
		for c in props_root.get_children():
			if c.has_method("set_anim"):
				c.set_anim(anim_enabled)
		_sync_props()
	for c in _collect_flasks():
		var meshes := _flask_meshes(c)
		var mat := _flask_mat(meshes[0] if not meshes.is_empty() else null)
		for mi in meshes:
			(mi as MeshInstance3D).material_override = mat
		_add_flask(mat)
	if _flask_mats.is_empty():
		_build_flasks()


## A mortar dropped into the scene is only a model, so the bench hangs its own
## interactable body on it: the bowl keeps the designer's transform and gets a
## collider, paste and pestle at run time. If the scene already carries a scripted
## bowl (group `alchemy_mortar`), that one is used instead.
func _link_mortar() -> void:
	for c in get_tree().get_nodes_in_group("alchemy_mortar"):
		if is_ancestor_of(c):
			_bowl = c
			return
	var host := _find_node("Node3D", "Mortar") as Node3D
	if host == null:
		return
	var b: Node = Bowl.new()
	b.name = "MortarBody"
	b.bind(host)
	add_child(b)
	_bowl = b


## Name-based lookup for the optional scene references: "Glow" finds the light,
## "Liquid" the disc, and so on, so a bench rebuilt from meshes still works.
func _find_node(type_name: String, hint: String) -> Node:
	var low := hint.to_lower()
	var best: Node = null
	for c in find_children("*", type_name, true, false):
		var nm := str(c.name).to_lower()
		if nm == low:
			return c
		if best == null and nm.contains(low):
			best = c
	return best


## Which meshes make up one flask slot: a Flask* node owns all its meshes, a
## rack that is a single model is one mesh per glass.
func _flask_meshes(c: Node) -> Array:
	if c is MeshInstance3D:
		return [c]
	return c.find_children("*", "MeshInstance3D", true, false)


## Props are matched by their `ingredient_id`, never by node name: rename,
## move, duplicate or delete any of them in the editor and the bench still
## works. Only an ingredient that lost every one of its props gets a stand-in,
## so deleting a node can never brick a recipe.
func _sync_props() -> void:
	var have := {}
	for c in props_root.get_children():
		var id := str(c.get("ingredient_id"))
		if id != "":
			have[id] = true
	var i := props_root.get_child_count()
	for ing in GameData.forage_ingredients():
		var id := str(ing.get("id", ""))
		if id == "" or have.has(id):
			continue
		var p: Interactable = Prop.new()
		p.name = "Prop_" + id
		p.setup(id, int(GameData.al("prop_stock", 9.0)))
		p.set_anim(anim_enabled)
		p.position = Vector3(1.45 + (i % 3) * 0.5, 0.0, -0.95 + int(float(i) / 3.0) * 0.55)
		props_root.add_child(p)
		i += 1


## Flasks are matched by NAME, not by where they sit: move a Flask* node
## anywhere under the bench, duplicate it, or delete the ones you do not
## want, and the rack follows. Numbered names keep the fill order stable.
## A rack that is one model with several glasses in it works too: then every
## mesh under `Flasks` is a glass, filled left to right.
func _collect_flasks() -> Array:
	var out: Array = []
	for c in find_children("Flask*", "Node3D", true, false):
		if _is_flask(c):
			out.append(c)
	if out.is_empty() and flask_root != null:
		for mi in flask_root.find_children("*", "MeshInstance3D", true, false):
			# a rack GLB can carry a leftover duplicate of a glass at the same
			# spot: two slots in one place would fill a flask nobody aimed at
			var bb := PropFit.aabb_of(mi)
			var dup := false
			for kept in out:
				if PropFit.aabb_of(kept).get_center().distance_to(bb.get_center()) < 0.02:
					dup = true
					break
			if dup:
				mi.visible = false
			else:
				out.append(mi)
	# A glass seen once stays a glass: dragging a mesh out of the rack model, or
	# duplicating it somewhere else on the bench, must not silently drop a slot.
	var seen := {}
	for c in out:
		seen[c.get_instance_id()] = true
	for c in _flask_slots:
		if is_instance_valid(c) and (c as Node).is_inside_tree() \
				and not seen.has(c.get_instance_id()):
			seen[c.get_instance_id()] = true
			out.append(c)
	out.sort_custom(_flask_before)
	_flask_slots = out
	return out


func _flask_before(a: Node, b: Node) -> bool:
	if _is_flask(a) and _is_flask(b):
		return _flask_no(a) < _flask_no(b)
	return _flask_lane(a) < _flask_lane(b)


## Left-to-right, then back-to-front, in the bench's own space.
func _flask_lane(c: Node) -> float:
	var p := to_local(c.global_position)
	return p.x * 8.0 + p.z


## "Flask7" is a flask; the "Flasks" container that used to hold them is not.
func _is_flask(c: Node) -> bool:
	if c == flask_root:
		return false
	var nm := str(c.name)
	if nm.length() < 6 or not nm.begins_with("Flask"):
		return false
	for i in range(5, nm.length()):
		if nm[i] < "0" or nm[i] > "9":
			return false
	return true


func _flask_no(c: Node) -> int:
	var digits := ""
	for ch in str(c.name):
		if ch >= "0" and ch <= "9":
			digits += ch
	return int(digits) if digits != "" else 0


func _add_flask(mat: StandardMaterial3D) -> void:
	_flask_mats.append(mat)
	_flask_used.append(false)
	_flask_potion.append("")
