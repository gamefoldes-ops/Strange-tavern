extends Interactable
## A keg — the big ferment cask model shrunk down, with a working tap. The beer
## route is now: cask -> keg (in the hands) -> rack behind the counter -> mug ->
## guest at the register.
## Pouring is NOT instant: `pour_seconds` of visible stream into a mug held under
## the spout, the beer rising with a head of foam. GameState.busy locks the
## player in place for the duration (same convention as lifting a sack).

const MUG_MODEL := "res://assets/models/krushka.glb"
const MUG_H := 0.12          # the mug that hangs under the tap, metres
const POUR_DROP := 0.2       # spout mouth above the floor of that mug, metres
const MUG_CLEAR := 0.06      # how far the mug hangs out past the stave face
const LIQ_BOT := 0.022       # mug-local: where the beer starts / finishes
const LIQ_TOP := 0.098
const LIQ_R := 0.036
const C_BEER := Color(0.84, 0.58, 0.16)
const C_BEER_BAD := Color(0.46, 0.44, 0.26)
const C_FOAM := Color(0.95, 0.92, 0.8)
const C_EMPTY := Color(0.45, 0.44, 0.5)      # dry keg reads grey
const C_SOUR := Color(0.72, 0.8, 0.62)       # spoiled batch: greenish cast

@export var model_yaw := 0.0   # spin the keg so its tap faces the player

var style := "lager"
var quality := 0.0
var capacity := 4
var servings_left := 0
var placed := false
var _pouring := false

var _pour_left := 0.0
var _pour_total := 1.6
var _carrier: Node = null

var _model: Node3D
var _body: MeshInstance3D
var _tap: MeshInstance3D
var _keg_mat: StandardMaterial3D
var _col: CollisionShape3D

var _mug: Node3D
var _liquid: MeshInstance3D
var _foam: MeshInstance3D
var _jet: MeshInstance3D
var _splash: CPUParticles3D


func _init() -> void:
	add_to_group("kegs")
	prompt_text = "Кег"


func _ready() -> void:
	super._ready()
	capacity = maxi(1, int(GameData.bp("keg_servings", 6.0)))
	_model = get_node_or_null("Model")
	if _model != null:
		_model.rotation.y = deg_to_rad(model_yaw)
	_fit()
	_find_parts()
	_build_mat()
	_build_pour_props()
	_set_active(false)


## The same trick the cask uses: measure the world AABB, scale empirically (the
## GLB bakes its own units), drop the bottom onto this root's floor.
func _fit() -> void:
	if _model == null:
		return
	# refit, not fit: _ready spins this model for the tap, which reads as an
	# authored transform, while the keg's size is a game rule (keg_servings)
	PropFit.refit(_model, self, GameData.bp("keg_height", 0.46))
	var bb := PropFit.aabb_of(self)
	var shape := BoxShape3D.new()
	shape.size = Vector3(maxf(0.3, bb.size.x), maxf(0.3, bb.size.y), maxf(0.3, bb.size.z))
	_col = CollisionShape3D.new()
	_col.shape = shape
	add_child(_col)
	_col.global_position = bb.get_center()


## Node names from the importer are unreliable; the cask body is the mesh with
## the largest world volume, the rest is the spout.
func _find_parts() -> void:
	if _model == null:
		return
	var best_v := 0.0
	for mi in _model.find_children("*", "MeshInstance3D", true, false):
		var v: float = PropFit.world_aabb(mi).get_volume()
		if v > best_v:
			best_v = v
			_body = mi
	for mi in _model.find_children("*", "MeshInstance3D", true, false):
		if mi != _body:
			_tap = mi
			break


func _build_mat() -> void:
	if _body == null:
		return
	var am = _body.get_active_material(0)
	_keg_mat = (am as StandardMaterial3D).duplicate() if am is StandardMaterial3D \
		else StandardMaterial3D.new()
	_body.material_override = _keg_mat


func _build_pour_props() -> void:
	_mug = Node3D.new()
	_mug.visible = false
	add_child(_mug)
	if ResourceLoader.exists(MUG_MODEL):
		var scene: PackedScene = load(MUG_MODEL)
		if scene != null:
			var m := scene.instantiate() as Node3D
			if m != null:
				_mug.add_child(m)
				PropFit.fit(m, _mug, MUG_H, true)
	_liquid = _cylinder(LIQ_R, 1.0, _beer_color(), false)
	_liquid.position = Vector3(0, LIQ_BOT, 0)
	_liquid.visible = false
	_mug.add_child(_liquid)
	_foam = _cylinder(LIQ_R * 1.1, 0.014, C_FOAM, false)
	_foam.position = Vector3(0, LIQ_TOP, 0)
	_foam.visible = false
	_mug.add_child(_foam)
	_jet = _cylinder(0.007, 1.0, _beer_color().lightened(0.1), true)
	_jet.position = Vector3(0, POUR_DROP * 0.5, 0)
	_jet.visible = false
	_mug.add_child(_jet)
	_splash = _particles()
	_splash.position = Vector3(0, LIQ_TOP, 0)
	_mug.add_child(_splash)


func _cylinder(r: float, h: float, c: Color, alpha: bool) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = r
	mesh.bottom_radius = r
	mesh.height = h
	mesh.radial_segments = 10
	mesh.rings = 1
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = c
	if alpha:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = mat
	return mi


func _particles() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = 18
	p.lifetime = 0.35
	p.one_shot = false
	p.direction = Vector3(0, 1, 0)
	p.spread = 70.0
	p.gravity = Vector3(0, -3.0, 0)
	p.initial_velocity_min = 0.15
	p.initial_velocity_max = 0.45
	p.scale_amount_min = 0.008
	p.scale_amount_max = 0.02
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.9, 0.72, 0.3, 0.85)
	p.material_override = mat
	p.emitting = false
	return p


func _beer_color() -> Color:
	return C_BEER if good() else C_BEER_BAD


func good() -> bool:
	return quality >= GameData.bp("good_beer_quality", 0.7)


func is_pouring() -> bool:
	return _pouring


# ---------- rack <-> hands ----------

func fill(s: String, q: float, n: int) -> void:
	style = s if s != "" else "lager"
	quality = clampf(q, 0.0, 1.0)
	servings_left = maxi(1, n if n > 0 else capacity)
	placed = true
	_set_active(true)
	_apply_look()


func _set_active(v: bool) -> void:
	visible = v
	if _col != null:
		_col.disabled = not v


## Slight stave tint per beer, so a rack full of kegs reads at a glance:
## a dark ale cask is darker, wheat paler, honey warmer. The albedo multiplies
## the wood texture, so the staves keep their grain.
func _style_tint() -> Color:
	match style:
		"dark_ale":
			return Color(0.66, 0.5, 0.4)
		"wheat_beer":
			return Color(1.0, 0.96, 0.84)
		"honey_brew":
			return Color(1.0, 0.85, 0.6)
		_:
			return Color(1, 1, 1)   # lager: plain wood, texture shows


func _apply_look() -> void:
	if _keg_mat == null:
		return
	if servings_left <= 0:
		_keg_mat.albedo_color = C_EMPTY
	elif good():
		_keg_mat.albedo_color = _style_tint()
	else:
		_keg_mat.albedo_color = C_SOUR


func eject() -> void:
	_abort_pour()
	servings_left = 0
	placed = false
	_set_active(false)
	_apply_look()


# ---------- interaction ----------

func get_prompt() -> String:
	if _pouring:
		return "Лью…"
	if servings_left <= 0:
		return "Кег пуст"
	var nm := GameData.product_name(style)
	match GameState.carry:
		"":
			return "Снять кег со стеллажа (E)  ·  %s, %d круж." % [nm, servings_left]
		"mug":
			return "Налить %s (E)  ·  в кеге %d круж." % [nm, servings_left]
		"beer_mug":
			return "Кружка полна — неси к кассе"
		"keg":
			return "Руки заняты кегом — поставь на стеллаж"
		_:
			return "Кег: %s (%d круж.) — нужна пустая кружка" % [nm, servings_left]


func interact(player: Node) -> void:
	if GameState.busy or _pouring:
		return
	if servings_left <= 0:
		GameState.say("Кег пуст.")
		return
	if GameState.carry == "":
		# a sour or unwanted keg used to hold its slot forever: empty hands lift it
		# back out, so the rack can be cleared without pouring four refused mugs
		var nm := GameData.product_name(style)
		var left := servings_left
		GameState.set_carry("keg", style, quality, left)
		eject()
		GameState.say("Кег снят со стеллажа (%s, %d круж.). Гнездо свободно." % [nm, left])
		return
	if GameState.carry != "mug":
		GameState.say("Нужна пустая кружка — возьми со стопки за стойкой.")
		return
	_pouring = true
	_pour_total = maxf(0.2, GameData.bp("pour_seconds", 1.6))
	_pour_left = _pour_total
	_carrier = player
	if player != null and player.has_method("set_mug_hidden"):
		player.set_mug_hidden(true)
	GameState.set_busy(true)
	_show_mug()
	_liquid.visible = true
	_jet.visible = true
	_splash.emitting = true
	_set_fill(0.0)


func _physics_process(delta: float) -> void:
	if not _pouring or GameState.ui_open:
		return
	_pour_left = maxf(0.0, _pour_left - delta)
	_set_fill(1.0 - _pour_left / _pour_total)
	if _pour_left <= 0.0:
		_finish_pour()


## Cheat/test hook: cut the pour animation short without faking the result.
func skip_pour() -> void:
	if _pouring:
		_pour_left = 0.0001


func _show_mug() -> void:
	var spout := _spout_pos()
	# the spout sits half inside the staves; drop the mug in front of the face so
	# the stream never runs down the wood
	var out := Vector3(spout.x - global_position.x, 0.0, spout.z - global_position.z)
	if out.length_squared() > 0.0004:
		spout += out.normalized() * MUG_CLEAR
	_mug.global_position = spout - Vector3(0, POUR_DROP, 0)
	if _carrier != null and _carrier is Node3D:
		var d: Vector3 = (_carrier as Node3D).global_position - global_position
		if d.length_squared() > 0.001:
			_mug.rotation.y = atan2(d.x, d.z)
	_mug.visible = true


func _spout_pos() -> Vector3:
	if _tap != null:
		return _tap.global_position + Vector3(0, -0.02, 0)
	return global_position + Vector3(0, GameData.bp("keg_height", 0.46) * 0.35, 0.16)


## t: 0..1 of the pour. The beer climbs, the head forms in the last stretch and
## the stream shortens as the level rises toward it.
func _set_fill(t: float) -> void:
	var h: float = lerpf(0.006, LIQ_TOP - LIQ_BOT, clampf(t, 0.0, 1.0))
	_liquid.scale = Vector3(1, h, 1)
	_liquid.position = Vector3(0, LIQ_BOT + h * 0.5, 0)
	var surf: float = LIQ_BOT + h
	_foam.visible = t > 0.5
	if _foam.visible:
		var ft: float = clampf((t - 0.5) / 0.5, 0.0, 1.0)
		_foam.scale = Vector3(lerpf(0.5, 1.0, ft), 1, lerpf(0.5, 1.0, ft))
		_foam.position.y = surf + 0.008
	_jet.scale = Vector3(1, maxf(0.02, POUR_DROP - surf), 1)
	_jet.position.y = surf + (POUR_DROP - surf) * 0.5
	_splash.position.y = surf + 0.01


func _finish_pour() -> void:
	_pouring = false
	servings_left -= 1
	_hide_pour()
	GameState.set_busy(false)
	if _carrier != null and _carrier.has_method("set_mug_hidden"):
		(_carrier as Node).set_mug_hidden(false)
	_carrier = null
	GameState.set_carry("beer_mug", style, quality, 1)
	_apply_look()
	var nm := GameData.product_name(style)
	if servings_left <= 0:
		GameState.say("Кег «%s» опустел — место на стеллаже свободно." % nm)
		eject()
	elif good():
		GameState.say("Кружка полна (%s, %d%%). В кеге ещё %d." % [nm, int(100.0 * quality), servings_left])
	else:
		GameState.say("Налил кислятину (%s). Гости такое не пьют." % nm)


func _abort_pour() -> void:
	if not _pouring:
		return
	_pouring = false
	_hide_pour()
	GameState.set_busy(false)
	if _carrier != null and _carrier.has_method("set_mug_hidden"):
		(_carrier as Node).set_mug_hidden(false)
	_carrier = null


func _hide_pour() -> void:
	_splash.emitting = false
	_jet.visible = false
	_foam.visible = false
	_liquid.visible = false
	_mug.visible = false


# The pour is scripted, so nothing can free the keg mid-animation except a
# scene teardown — hand the player their movement back.
func _exit_tree() -> void:
	if _pouring:
		_pouring = false
		if GameState.busy:
			GameState.set_busy(false)
