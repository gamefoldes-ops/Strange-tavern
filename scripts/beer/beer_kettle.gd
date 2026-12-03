extends Interactable
## In-world beer kettle — no GUI. Everything is told by visuals:
## liquid color/level, foam cap rising to the rim, fire light, steam.
## Flow: malt+water -> fire -> hop throws at foam peak -> take off -> wort
## transfers into a free ferment vat.

enum S { IDLE, MASHED, BOILING }

const TARGET_H := 0.75

const C_MASH := Color(0.42, 0.36, 0.26)
const C_WORT := Color(0.75, 0.55, 0.18)
const C_FOAM := Color(0.93, 0.9, 0.78)

var state: int = S.IDLE
var boil_left := 0.0
var grace_left := 0.0
var boiled_ready := false
var burnt := false
var hops_left := 0
var hop_total := 0.0
var _phase := 0.0
var _foam_level := 0.0
var _t := 0.0

var _pot: Node3D
var _liquid: MeshInstance3D
var _foam: MeshInstance3D
var _fire: OmniLight3D
var _steam: CPUParticles3D
var _puff: CPUParticles3D
var _rim_y := 0.6
var _pot_h := TARGET_H


func _init() -> void:
	add_to_group("beer_kettle")


func _ready() -> void:
	_fit_pot()
	_build_visuals()


func get_prompt() -> String:
	match state:
		S.MASHED:
			return "Развести под котлом огонь (E)"
		S.BOILING:
			if hops_left > 0:
				return "Брось хмель на пике пены! (E)  осталось: %d" % hops_left
			if not boiled_ready:
				return "Кипятится…"
			return "Снять с огня! (E)" + ("  уже убежало…" if burnt else "")
		_:
			return "Насыпать солода в котёл (E)"


func interact(_player: Node) -> void:
	match state:
		S.IDLE:
			_start_mash()
		S.MASHED:
			_start_boil()
		S.BOILING:
			if hops_left > 0:
				_throw_hop()
			elif boiled_ready:
				_transfer_to_vat()


# ---------- states ----------

func _start_mash() -> void:
	var needs: Dictionary = GameData.beer_process.get("needs", {"water": 1, "malt": 1})
	for id in needs:
		if not GameState.has_item(id, int(needs[id])):
			GameState.say("Для затора нужно: %s" % ", ".join(needs.keys()))
			return
	for id in needs:
		GameState.remove_item(id, int(needs[id]))
	state = S.MASHED
	_liquid.visible = true
	_liquid.material_override.albedo_color = C_MASH
	_foam.visible = false
	_puff.restart()
	GameState.say("Солод затёрт. Теперь бы огонь…")


func _start_boil() -> void:
	state = S.BOILING
	boil_left = GameData.bp("boil_seconds", 18.0)
	grace_left = GameData.bp("overcook_grace", 12.0)
	boiled_ready = false
	burnt = false
	_phase = 0.0
	hops_left = int(GameData.bp("hop_additions", 2.0))
	hop_total = 0.0
	_fire.visible = true
	_steam.emitting = true
	_liquid.material_override.albedo_color = C_WORT.lerp(C_MASH, 0.5)
	GameState.say("Огонь разведён! Кидь хмель, когда пена доходит до краёв.")


func _throw_hop() -> void:
	if not GameState.has_item("hops"):
		hops_left = 0  # no more hops in stock — finish the boil unhopped
		GameState.say("Хмель кончился — варим без дальнейших бросков.")
		return
	GameState.remove_item("hops")
	hops_left -= 1
	# foam near the rim = aromatic late hop; early throw = bitter & mediocre
	hop_total += _foam_level
	_puff.restart()
	if _foam_level > 0.8:
		GameState.say("Поздний хмель в шапку — аромат будет!")
	elif _foam_level > 0.45:
		GameState.say("Средненько, уйдёт в горечь.")
	else:
		GameState.say("Рановато… горечь забьёт всё.")


func _transfer_to_vat() -> void:
	var hop_avg := hop_total / maxf(1.0, GameData.bp("hop_additions", 2.0))
	var timing := 0.4 if burnt else 1.0
	var quality := clampf(0.6 * hop_avg + 0.4 * timing, 0.0, 1.0)
	for v in get_tree().get_nodes_in_group("ferment_vats"):
		if v.state == 0:  # vat S.IDLE
			v.receive_wort(quality)
			_reset()
			GameState.say("Сусло перелито в чан. Пузыри пойдут — жди.")
			return
	GameState.say("Чан занят! Пиво остаётся в котле.")


func _reset() -> void:
	state = S.IDLE
	_fire.visible = false
	_steam.emitting = false
	_liquid.visible = false
	_foam.visible = false


# ---------- visuals ----------

func _fit_pot() -> void:
	_pot = $Kotel
	var cyl: MeshInstance3D = _pot.get_node("Cylinder")
	var aabb := cyl.get_aabb()
	if aabb.size.y <= 0.001:
		return
	var s := TARGET_H / aabb.size.y
	_pot.scale = Vector3.ONE * s
	_pot.position = Vector3(-aabb.get_center().x * s, -aabb.position.y * s, -aabb.get_center().z * s)
	_pot_h = aabb.size.y * s
	_rim_y = _pot_h * 0.94
	var shape := BoxShape3D.new()
	shape.size = Vector3(aabb.size.x * s, _pot_h, aabb.size.z * s)
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position = Vector3(0, _pot_h * 0.5, 0)
	add_child(col)


func _build_visuals() -> void:
	var r := _pot_h * 0.42
	_liquid = _make_disc(r, C_MASH)
	_liquid.position = Vector3(0, _rim_y * 0.72, 0)
	_liquid.visible = false

	_foam = _make_disc(r * 1.02, C_FOAM)
	_foam.position = Vector3(0, _rim_y, 0)
	_foam.visible = false

	_fire = OmniLight3D.new()
	_fire.position = Vector3(0, 0.08, 0)
	_fire.light_color = Color(1.0, 0.55, 0.2)
	_fire.omni_range = 2.6
	_fire.light_energy = 1.4
	_fire.visible = false
	add_child(_fire)

	_steam = _make_particles(10, Color(0.9, 0.9, 0.9, 0.35), 1.6, false)
	_steam.position = Vector3(0, _rim_y + 0.05, 0)
	_puff = _make_particles(24, Color(1.0, 0.9, 0.5, 0.8), 0.5, true)
	_puff.position = Vector3(0, _rim_y, 0)


func _make_disc(radius: float, color: Color) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = 0.02
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	add_child(mi)
	return mi


func _make_particles(amount: int, color: Color, life: float, burst: bool) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	p.one_shot = burst
	p.explosiveness = 1.0 if burst else 0.0
	p.direction = Vector3(0, 1, 0)
	p.spread = 12.0 if burst else 25.0
	p.gravity = Vector3(0, 0.4, 0)
	p.initial_velocity_min = 0.3
	p.initial_velocity_max = 0.8 if burst else 0.5
	p.scale_amount_min = 0.03
	p.scale_amount_max = 0.08
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	p.material_override = mat
	add_child(p)
	return p


func _physics_process(delta: float) -> void:
	_t += delta
	if state == S.BOILING:
		var period := maxf(0.5, GameData.bp("foam_period", 2.6))
		_phase += delta / period
		# foam breathes from half-cap to the rim
		_foam_level = 0.5 + 0.5 * sin(_phase * TAU - PI * 0.5)
		_foam.visible = true
		_foam.position.y = lerpf(_rim_y * 0.78, _rim_y + 0.025, _foam_level)
		_fire.light_energy = 1.2 + 0.5 * sin(_t * 11.0) + 0.2 * sin(_t * 23.0)
		# wort clears up as boiling progresses
		var prog := 1.0 - clampf(boil_left / maxf(0.001, GameData.bp("boil_seconds", 18.0)), 0.0, 1.0)
		_liquid.material_override.albedo_color = C_MASH.lerp(C_WORT, clampf(0.5 + prog * 0.5, 0.0, 1.0))
		if not boiled_ready:
			boil_left -= delta
			if boil_left <= 0.0:
				boiled_ready = true
		elif not burnt:
			grace_left -= delta
			if grace_left <= 0.0:
				burnt = true
				GameState.say("Пена убежала через край! Качество пострадало…")
	elif state == S.MASHED:
		# mash settles: slowly lighten
		_foam_level = 0.0
		_foam.visible = false
