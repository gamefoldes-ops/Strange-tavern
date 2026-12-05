extends Interactable
## The mortar on the bench. Put a handful in, pound it, take it back crushed:
## crushed stuff gives up its juice faster, so the pot wants half the turns and
## the brew comes out stronger. Works whether the bowl was placed in the scene
## (the bench adopts its transform and builds a collider for it) or attached to
## a StaticBody3D by hand.

const PASTE_R := 0.26   # fraction of the bowl's width the paste fills
const PESTLE_MODEL := "res://assets/models/pestik.glb"

var _host: Node3D
var _id := ""
var _ground := false
var _grinding := false
var _t := 0.0
var _secs := 0.0
var _mouth := Vector3(0, 0.2, 0)
var _pestle_base := Vector3(0, 0.3, 0)
var _r := 0.09
var _paste: MeshInstance3D
var _paste_mat: StandardMaterial3D
var _pestle: Node3D
var _anim := true


func _init() -> void:
	add_to_group("alchemy_mortar")
	add_to_group("grab_target")
	prompt_text = "Ступка"


## Called by the bench for a bowl that was dropped into the scene without a
## script: the model stays where the designer left it.
func bind(host: Node3D) -> void:
	_host = host


func _ready() -> void:
	super._ready()
	if _host == null:
		_host = self
	# position and lean are adopted, the scale is not: the bowl model is usually
	# squashed non-uniformly, and the paste, pestle and collider are built in metres.
	global_transform = Transform3D(_host.global_transform.basis.orthonormalized(),
		_host.global_position)
	_build()


func _build() -> void:
	var bb := PropFit.aabb_of(_host)
	var lo := to_local(bb.position)
	var hi := to_local(bb.position + bb.size)
	var size := hi - lo
	var has_shape := false
	for c in get_children():
		if c is CollisionShape3D:
			has_shape = true
	# хитбокс, который он нарисовал на чаше, переезжает в тело как есть
	if not has_shape and _host != null:
		for c in _host.find_children("*", "CollisionShape3D", true, false):
			if c is CollisionShape3D and not is_ancestor_of(c):
				(c as CollisionShape3D).reparent(self, true)
				has_shape = true
				break
	if not has_shape:
		# ровно по чаше, без запаса: насколько легко попасть в ступку, решает её
		# форма. Своё тело он рисует в редакторе — тогда сюда вообще не заходим.
		var shape := CylinderShape3D.new()
		shape.height = maxf(0.05, absf(size.y))
		shape.radius = maxf(0.04, maxf(absf(size.x), absf(size.z)) * 0.5)
		var col := CollisionShape3D.new()
		col.name = "Shape"
		col.shape = shape
		col.position = (lo + hi) * 0.5
		add_child(col)
	_mouth = Vector3((lo.x + hi.x) * 0.5, hi.y - absf(size.y) * 0.22, (lo.z + hi.z) * 0.5)
	# the clamp is in world metres and the tavern plays at roughly half scale: a
	# 5 cm floor turned this 10 cm bowl into a paste cylinder as wide as the rim
	_r = maxf(0.02, absf(size.x) * PASTE_R)
	_paste = _cyl(_r, _r * 1.1)
	_paste.name = "Paste"
	# well below the rim: a lump inside the bowl, not a dish resting on it
	_paste.position = _mouth - Vector3(0, _r * 0.9, 0)
	_paste.visible = false
	add_child(_paste)
	_pestle = Node3D.new()
	_pestle.name = "Pestle"
	add_child(_pestle)
	# sized off the bowl itself, not the host AABB: the decorative pestle leaning
	# out of the rim adds its whole handle to the height, which used to make a
	# metre-tall stick standing over the bowl. 1.45 bowl heights reads as a pestle.
	var h := maxf(_bowl_aabb().size.y * 1.45, _r * 3.2)
	var model: Node3D = null
	if ResourceLoader.exists(PESTLE_MODEL):
		var scene: PackedScene = load(PESTLE_MODEL)
		if scene != null:
			model = scene.instantiate() as Node3D
	if model != null:
		# the real пестик from assets/models. fit() would treat the lean we set as
		# a hand-tuned transform and skip sizing, leaving the raw GLB (metres tall)
		# to swing around the bowl — refit always measures and scales.
		model.rotation_degrees = Vector3(24, 0, 0)
		_pestle.add_child(model)
		PropFit.refit(model, _pestle, h, true)
		# the head rests in the paste, not on the rim: the model's bottom IS the
		# pounding end, so hang it a little under the mouth
		_pestle_base = _mouth + Vector3(_r * 0.7, -_r * 0.55, 0.0)
	else:
		var rod := _cyl(_r * 0.26, h)
		rod.rotation_degrees = Vector3(24, 0, 0)
		rod.position = Vector3(0, _r * 1.4, 0)
		_pestle.add_child(rod)
		_pestle_base = _mouth + Vector3(_r * 0.7, _r * 1.2, 0.0)
	_pestle.position = _pestle_base
	_pestle.visible = false


func _cyl(r: float, h: float) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = r
	mesh.bottom_radius = r * 0.8
	mesh.height = h
	mesh.radial_segments = 10
	mesh.rings = 1
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.roughness = 1.0
	mat.albedo_color = Color(0.72, 0.7, 0.66)
	mi.material_override = mat
	if _paste_mat == null:
		_paste_mat = mat
	return mi


## The bowl takes the player's aim only when it is the useful thing to look at:
## empty while carrying an ingredient, full while empty-handed.
func wants_carry() -> bool:
	if _grinding:
		return false
	if _id == "":
		return GameState.carry == "ing" and grindable(GameState.carry_style)
	return GameState.carry == ""


## Свет на самой чаше, а не на пустом теле-коллайдере.
func set_highlight(v: bool) -> void:
	highlight(_host if _host != null else self, v)


## Some things are already liquid or powder — the bowl agrees.
static func grindable(id: String) -> bool:
	return bool(GameData.ingredient(id).get("grindable", true))


func get_prompt() -> String:
	if _grinding:
		return "Толочь…"
	if _id == "":
		if GameState.carry == "ing" and not grindable(GameState.carry_style):
			var nm0 := str(GameData.ingredient(GameState.carry_style).get("name", ""))
			return "%s в ступке не толкут" % nm0
		return "Ступка пуста — положи ингредиент (E)"
	var nm := str(GameData.ingredient(_id).get("name", _id))
	if GameState.carry != "":
		return "Освободи руки (G), чтобы забрать из ступки"
	return "Взять из ступки: %s (E)" % nm


func interact(_player: Node) -> void:
	if GameState.busy or _grinding:
		return
	if GameState.carry == "ing" and _id == "":
		if not grindable(GameState.carry_style):
			GameState.say("%s в ступке не толкут — оно и так мелкое."
				% str(GameData.ingredient(GameState.carry_style).get("name", "")))
			return
		_id = GameState.carry_style
		_ground = bool(GameState.carry_ground)
		GameState.clear_carry()
		_show_paste()
		if _ground:
			GameState.say("Уже растёртое — кладёшь обратно?")
		_start()
		return
	if _id == "":
		GameState.say("В ступке пусто. Возьми ингредиент со стола (E).")
		return
	if GameState.carry != "":
		GameState.say("Сначала освободи руки (G).")
		return
	var nm := str(GameData.ingredient(_id).get("name", _id))
	GameState.set_carry("ing", _id, 0.0, 0, _ground)
	_id = ""
	_ground = false
	_paste.visible = false
	_pestle.visible = false
	GameState.say("В руках: %s, растёртое в ступке. Котёл ждёт (E)." % nm)


## The bowl's own meshes (the stupa glb names them Sphere*), without the
## decorative pestle leaning out of it: that handle reaches a bowl-height above
## the rim and must never feed the mouth or the pestle-size measurements.
func _bowl_aabb() -> AABB:
	var out := AABB()
	var first := true
	if _host != null:
		for mi in _host.find_children("*", "MeshInstance3D", true, false):
			if not str(mi.name).begins_with("Sphere"):
				continue
			var a := PropFit.world_aabb(mi)
			if first:
				out = a
				first = false
			else:
				out = out.merge(a)
	if first:
		return PropFit.aabb_of(_host if _host != null else self)
	return out


## The scene model carries its own pestle resting in the bowl; while ours pounds,
## the decorative one hides so two handles never fight inside the paste.
func _decor_pestles() -> Array:
	var out: Array = []
	if _host == null or _host == self:
		return out
	for mi in _host.find_children("*", "MeshInstance3D", true, false):
		if not str(mi.name).begins_with("Sphere"):
			out.append(mi)
	return out


func _start() -> void:
	_grinding = true
	if not _anim:
		_finish()
		return
	_secs = float(GameData.al("grind_seconds", 2.2))
	_t = 0.0
	for mi in _decor_pestles():
		mi.visible = false
	_pestle.visible = true
	GameState.set_busy(true)


func _finish() -> void:
	_grinding = false
	_ground = true
	_pestle.visible = false
	_pestle.rotation = Vector3.ZERO
	for mi in _decor_pestles():
		mi.visible = true
	_paste.visible = true
	_refresh_paste()


func _refresh_paste() -> void:
	if _paste == null or _paste_mat == null:
		return
	var c: Color = GameData.ingredient_color(_id)
	_paste_mat.albedo_color = Color(c.r, c.g, c.b, 1.0).lightened(0.1)


func _show_paste() -> void:
	if _paste == null:
		return
	_paste.visible = _id != ""
	_refresh_paste()


func _process(delta: float) -> void:
	if _grinding:
		_t += delta
		# a slow lap around the bowl with quick jabs on the paste: the lean of the
		# pestle stays pointed outward, so it reads as crushing, not stirring
		var a := _t * 5.5
		var pound := absf(sin(_t * 8.0))
		_pestle.position = _pestle_base + Vector3(
			cos(a) * _r * 0.55, -_r * 0.45 * pound, sin(a) * _r * 0.55)
		_pestle.rotation = Vector3(0.0, -a - PI * 0.5, 0.0)
		_paste.visible = true
		_refresh_paste()
		if _t >= _secs:
			_grinding = false
			GameState.set_busy(false)
			_finish()
			GameState.say("Готово: %s в ступке растёрто (E)."
				% str(GameData.ingredient(_id).get("name", _id)))
		return
	if _paste != null and _id != "" and not _grinding:
		_paste.visible = true


## Test / cheat hook: skip the pestle animation.
func set_anim(v: bool) -> void:
	_anim = v


func mortar_put(id: String) -> void:
	_id = id
	_show_paste()
	_start()
	GameState.set_busy(false)


func mortar_finish() -> void:
	_grinding = false
	_finish()


func debug_state() -> Dictionary:
	return {"id": _id, "ground": _ground, "grinding": _grinding}
