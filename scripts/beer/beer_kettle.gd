extends Interactable
## In-world beer kettle — no GUI, no timing minigame. Models come from
## assets/models: kotel2.glb (pot), kotel_lid.glb (removable lid), kostyor.glb
## (campfire with a flame sprite) — all exported at the same scene scale, so a
## single fit factor keeps them proportional. Fixed script phases:
##   1 MALT sack + 3 WATER buckets (must be IN HANDS) -> light fire
##   BOILING1 (~30s) -> FOAM (~10s, skim or auto) -> BOILING2 (~30s)
##   -> scoop 3 WORT buckets -> barrel.  L toggles the lid.
## Steps now REQUIRE the matching item in hand (no silent inventory fallback).

enum S { IDLE, HAS_MALT, MASHED, BOILING1, FOAM, BOILING2, DRAIN }

const TARGET_H := 0.75
const FIRE_GAP := 0.14      # pot sits this high on the campfire
const LIQ_R := 0.23         # liquid disc radius as a fraction of pot width

const C_MASH := Color(0.42, 0.36, 0.26)
const C_WORT := Color(0.75, 0.55, 0.18)
const C_FOAM := Color(0.93, 0.9, 0.78)

var state: int = S.IDLE
var boil_t := 0.0
var _brew_style := "lager"
var _malt_added := false
var _water_added := 0
var _need_water := 3
var _batches_left := 0
var _t := 0.0
var _lid_on := true
var _fit_factor := 1.0

var _pot: Node3D
var _lid: Node3D
var _campfire: Node3D
var _liquid: MeshInstance3D
var _foam: MeshInstance3D
var _fire: OmniLight3D
var _steam: CPUParticles3D
var _puff: CPUParticles3D
var _pour: CPUParticles3D
var _malt: CPUParticles3D
var _boil: CPUParticles3D
var _flame: CPUParticles3D
var _pot_mat: StandardMaterial3D
var _beer_tex: ImageTexture
var _base_y := FIRE_GAP
var _rim_y := 0.6
var _liquid_y := 0.4
var _heat := 0.0
var _pot_h := TARGET_H
var _pot_w := TARGET_H
var _lid_thick := 0.06


func _init() -> void:
	add_to_group("beer_kettle")


func _ready() -> void:
	_need_water = int(GameData.bp("water_per_kettle", 3.0))
	_fit_pot()
	_fit_lid()
	_fit_fire()
	_build_visuals()
	_apply_lid()


func get_prompt() -> String:
	match state:
		S.IDLE:
			return "Насыпать солод в котёл (нужен в руках) (E)"
		S.HAS_MALT:
			return "Налить воды  %d/%d (ведро в руках) (E)" % [_water_added, _need_water]
		S.MASHED:
			return "Развести под котлом огонь (E)"
		S.BOILING1:
			return "Кипятится… жди пену"
		S.FOAM:
			return "Пена пошла — СНИМИ её (E)"
		S.BOILING2:
			if boil_t < GameData.bp("boil2_seconds", 30.0):
				return "Докипает… %d с" % ceili(GameData.bp("boil2_seconds", 30.0) - boil_t)
			return "Готово — зачерпни ведро сусла (E)"
		S.DRAIN:
			return "Зачерпнуть ведро сусла (осталось %d) (E)" % _batches_left
		_:
			return ""


func interact(_player: Node) -> void:
	match state:
		S.IDLE:
			_dump_malt()
		S.HAS_MALT:
			_pour_water()
		S.MASHED:
			_light_fire()
		S.FOAM:
			_skim(false)
		S.DRAIN:
			_take_bucket()
		_:
			GameState.say("Подожди, идёт кипение.")


# ---------- steps ----------

func _dump_malt() -> void:
	if GameState.carry == "":
		GameState.say("Возьми мешок солода в руки и поднеси к котлу.")
		return
	if GameState.carry != "malt":
		GameState.say("В руках не солод (положи: G).")
		return
	var style: String = GameState.carry_style
	GameState.clear_carry()
	if style != "":
		_brew_style = style
	_malt_added = true
	_water_added = 0
	state = S.HAS_MALT
	_set_fill(0.12, C_MASH.darkened(0.12))
	_malt.restart()
	GameState.say("Солод засыпан (%s). Налей %d ведра воды." % [GameData.product_name(_brew_style), _need_water])


func _pour_water() -> void:
	if GameState.carry == "":
		GameState.say("Нужно ведро воды (колодец) в руках.")
		return
	if GameState.carry != "water":
		GameState.say("В руках не вода (положи: G).")
		return
	GameState.clear_carry()
	_water_added += 1
	_set_fill(lerpf(0.12, 1.0, float(_water_added) / _need_water), C_MASH.lerp(C_WORT, 0.2))
	_pour.restart()
	if _water_added >= _need_water:
		state = S.MASHED
		GameState.say("Затор готов — разводи огонь.")
	else:
		GameState.say("Вода %d/%d." % [_water_added, _need_water])


func _light_fire() -> void:
	if GameState.carry != "":
		GameState.say("Освободи руки, чтобы развести огонь.")
		return
	state = S.BOILING1
	boil_t = 0.0
	_heat = 0.0
	GameState.say("Огонь! Кипятится ~%d с, потом пойдёт пена." % int(GameData.bp("boil1_seconds", 30.0)))


func _skim(auto: bool) -> void:
	state = S.BOILING2
	boil_t = 0.0
	_foam.visible = false
	_puff.restart()
	if not auto:
		GameState.say("Пена снята. Ещё немного покипит — потом сливай.")


func _take_bucket() -> void:
	if GameState.carry != "":
		GameState.say("Руки заняты — отнеси ведро в бочку.")
		return
	var q: float = GameData.bp("wort_quality", 0.85)
	GameState.set_carry("wort", _brew_style, q)
	_batches_left -= 1
	_pour.restart()
	if _batches_left <= 0:
		_reset()
		GameState.say("Котёл опустошён. Отнеси ведро сусла в бочку.")
	else:
		GameState.say("Ведро сусла набрано (осталось %d)." % _batches_left)


func _reset() -> void:
	state = S.IDLE
	_malt_added = false
	_water_added = 0
	_batches_left = 0
	_heat = 0.0
	boil_t = 0.0
	_brew_style = "lager"
	_fire.visible = false
	_flame.emitting = false
	_steam.emitting = false
	_boil.emitting = false
	_pour.emitting = false
	_malt.emitting = false
	_liquid.visible = false
	_foam.visible = false


# ---------- lid ----------

func toggle_lid() -> void:
	_lid_on = not _lid_on
	_apply_lid()
	GameState.say("Крышка %s." % ("на котле." if _lid_on else "снята и лежит рядом."))


func is_lid_on() -> bool:
	return _lid_on


func _apply_lid() -> void:
	if _lid == null:
		return
	_lid.rotation = Vector3.ZERO if _lid_on else Vector3(deg_to_rad(80.0), 0.0, 0.0)
	var center_local := Vector3(
		0.0 if _lid_on else _pot_w * 1.25,
		(_rim_y + _lid_thick * 0.5) if _lid_on else (_base_y + _lid_thick * 0.5),
		0.0)
	var cur := _aabb_of(_lid).get_center()
	_lid.global_position += to_global(center_local) - cur


# ---------- visuals ----------

func _fit_pot() -> void:
	_pot = get_node_or_null("Kotel")
	if _pot == null:
		return
	var cyl: MeshInstance3D = _biggest_mesh(_pot)
	if cyl == null:
		return
	# keep the model's own material (it already carries the metal texture);
	# only fall back to the project metal map if the model has none.
	var am = cyl.get_active_material(0)
	if am is StandardMaterial3D and (am as StandardMaterial3D).albedo_texture != null:
		_pot_mat = am
	else:
		var m := StandardMaterial3D.new()
		var tex := load("res://assets/textures/metal.png")
		if tex is Texture2D:
			m.albedo_texture = tex
		m.metallic = 0.4
		m.roughness = 0.55
		cyl.material_override = m
		_pot_mat = m
	# GLB bakes unit scale + axis rotation; measure the true WORLD AABB and
	# correct scale empirically, and reuse that factor for the lid + campfire.
	var wa := _world_aabb(cyl)
	if wa.size.y <= 0.001:
		return
	_fit_factor = TARGET_H / wa.size.y
	_pot.scale *= _fit_factor
	wa = _world_aabb(cyl)
	var kp := global_position
	_pot.global_position += Vector3(
		kp.x - wa.get_center().x, (kp.y + _base_y) - wa.position.y, kp.z - wa.get_center().z)
	_pot_h = wa.size.y
	_pot_w = wa.size.x
	_rim_y = _base_y + _pot_h * 0.92
	_liquid_y = _base_y + _pot_h * 0.55
	var shape := BoxShape3D.new()
	shape.size = wa.size
	var col := CollisionShape3D.new()
	col.shape = shape
	add_child(col)
	col.position = Vector3(0, _base_y + _pot_h * 0.5, 0)


func _fit_lid() -> void:
	_lid = get_node_or_null("Lid")
	if _lid == null:
		return
	_lid.scale *= _fit_factor  # same authored scale as the pot
	var bb := _aabb_of(_lid)
	_lid_thick = maxf(0.05, bb.size.y)


func _fit_fire() -> void:
	_campfire = get_node_or_null("Fire")
	if _campfire == null:
		return
	_campfire.scale *= _fit_factor
	_campfire.rotation = Vector3.ZERO
	# drop it onto the floor, centred under the pot
	var bb := _aabb_of(_campfire)
	var cur := bb.get_center()
	_campfire.global_position += to_global(Vector3(0, bb.size.y * 0.5, 0)) - cur
	_campfire.visible = false


func _aabb_of(root: Node) -> AABB:
	var out := AABB()
	var first := true
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var a := _world_aabb(mi)
		if first:
			out = a
			first = false
		else:
			out = out.merge(a)
	if first:
		out = AABB(global_position, Vector3.ONE * 0.1)
	return out


func _world_aabb(mi: MeshInstance3D) -> AABB:
	var a := mi.get_aabb()
	var gt := mi.global_transform
	var out := AABB(gt * a.position, Vector3.ZERO)
	for i in 8:
		out = out.expand(gt * a.get_endpoint(i))
	return out


func _biggest_mesh(root: Node) -> MeshInstance3D:
	var best: MeshInstance3D = null
	var best_vol := 0.0
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var v: float = _world_aabb(mi).get_volume()
		if v > best_vol:
			best_vol = v
			best = mi
	return best


func _build_visuals() -> void:
	_beer_tex = PsxTex.liquid(1337, 32, 0.14, 14)
	var r := _pot_w * LIQ_R

	_liquid = _make_disc(r, C_MASH, _beer_tex)
	_liquid.visible = false

	_foam = _make_foam_ring(r * 0.92)
	_foam.position = Vector3(0, _rim_y, 0)
	_foam.visible = false

	_fire = OmniLight3D.new()
	_fire.position = Vector3(0, _base_y * 0.6, 0)
	_fire.light_color = Color(1.0, 0.5, 0.18)
	_fire.omni_range = 2.2
	_fire.light_energy = 0.0
	_fire.visible = false
	add_child(_fire)

	_flame = _make_flame()
	_steam = _make_particles(10, Color(0.9, 0.9, 0.9, 0.35), 1.6, false)
	_steam.position = Vector3(0, _rim_y + 0.05, 0)
	_puff = _make_particles(24, Color(1.0, 0.9, 0.5, 0.8), 0.5, true)
	_puff.position = Vector3(0, _rim_y, 0)
	_boil = _make_boil_bubbles(r * 0.7)
	_pour = _make_pour()
	_malt = _make_malt_burst()


func _set_fill(frac: float, color: Color) -> void:
	_liquid.visible = true
	_liquid.material_override.albedo_color = color
	var bottom := _base_y + 0.02
	_liquid.position.y = lerpf(bottom, _liquid_y, clampf(frac, 0.0, 1.0))
	_liquid.scale = Vector3.ONE * lerpf(0.5, 1.0, clampf(frac, 0.0, 1.0))


## Foam cap: a single thin ring ("линия") at the rim, not a bubble cluster.
func _make_foam_ring(radius: float) -> MeshInstance3D:
	var mesh := TorusMesh.new()
	mesh.inner_radius = radius
	mesh.outer_radius = radius + _pot_h * 0.035
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = C_FOAM
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	add_child(mi)
	return mi


func _make_flame() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = 28
	p.lifetime = 0.55
	p.preprocess = 0.3
	p.one_shot = false
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = _pot_w * 0.30
	p.direction = Vector3(0, 1, 0)
	p.spread = 9.0
	p.gravity = Vector3(0, -0.5, 0)
	p.initial_velocity_min = 0.5
	p.initial_velocity_max = 1.1
	p.scale_amount_min = 0.05
	p.scale_amount_max = 0.14
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = Color(1.0, 0.55, 0.16, 0.85)
	p.material_override = mat
	p.position = Vector3(0, _base_y * 0.5, 0)
	p.emitting = false
	add_child(p)
	return p


func _make_boil_bubbles(radius: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = 22
	p.lifetime = 0.7
	p.one_shot = false
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = radius
	p.direction = Vector3(0, 1, 0)
	p.spread = 6.0
	p.gravity = Vector3(0, 1.2, 0)
	p.initial_velocity_min = 0.2
	p.initial_velocity_max = 0.6
	p.scale_amount_min = 0.015
	p.scale_amount_max = 0.04
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.98, 0.9, 0.9)
	p.material_override = mat
	p.position = Vector3(0, _liquid_y, 0)
	p.emitting = false
	add_child(p)
	return p


func _make_disc(radius: float, color: Color, tex: Texture2D) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = 0.02
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = PsxTex.psx_material(tex, color)
	add_child(mi)
	return mi


func _make_pour() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = 40
	p.lifetime = GameData.bp("fill_seconds", 1.2)
	p.preprocess = 0.0
	p.one_shot = true
	p.explosiveness = 0.0
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = _pot_w * 0.06
	p.direction = Vector3(0, -1, 0)
	p.spread = 4.0
	p.gravity = Vector3(0, -4.0, 0)
	p.initial_velocity_min = 0.4
	p.initial_velocity_max = 0.9
	p.scale_amount_min = 0.02
	p.scale_amount_max = 0.05
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.55, 0.72, 0.95, 0.85)
	p.material_override = mat
	p.position = Vector3(0, _rim_y + 0.15, 0)
	p.emitting = false
	add_child(p)
	return p


func _make_malt_burst() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = 30
	p.lifetime = 1.1
	p.preprocess = 0.2
	p.one_shot = true
	p.explosiveness = 0.85
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = _pot_w * 0.10
	p.direction = Vector3(0, -1, 0)
	p.spread = 40.0
	p.gravity = Vector3(0, -2.2, 0)
	p.initial_velocity_min = 0.2
	p.initial_velocity_max = 0.7
	p.scale_amount_min = 0.02
	p.scale_amount_max = 0.05
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.66, 0.52, 0.28, 1.0)
	p.material_override = mat
	p.position = Vector3(0, _rim_y + 0.08, 0)
	p.emitting = false
	add_child(p)
	return p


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
	var boiling: bool = state == S.BOILING1 or state == S.FOAM or state == S.BOILING2
	# fire glow ramps up/down; the pot is NOT tinted red (artist adds heat later)
	var heat_target := 1.0 if boiling else 0.0
	_heat = move_toward(_heat, heat_target, delta * (1.6 if boiling else 0.7))
	_fire.visible = _heat > 0.02
	_fire.light_energy = _heat * (1.3 + 0.5 * sin(_t * 11.0) + 0.2 * sin(_t * 23.0))
	_flame.emitting = boiling
	_steam.emitting = boiling
	_boil.emitting = boiling
	if _campfire != null:
		_campfire.visible = boiling

	match state:
		S.BOILING1:
			boil_t += delta
			if boil_t >= GameData.bp("boil1_seconds", 30.0):
				state = S.FOAM
				boil_t = 0.0
				_foam.visible = true
				GameState.say("Пошла пена — снимай, как постоит немного.")
		S.FOAM:
			boil_t += delta
			_foam.position.y = _rim_y - 0.02 + 0.02 * sin(_t * 3.0)
			_liquid.material_override.albedo_color = C_MASH.lerp(C_WORT, 0.5 + 0.5 * (boil_t / maxf(0.1, GameData.bp("foam_seconds", 10.0))))
			if boil_t >= GameData.bp("foam_seconds", 10.0):
				_skim(true)
		S.BOILING2:
			boil_t += delta
			var prog := clampf(boil_t / maxf(0.001, GameData.bp("boil2_seconds", 30.0)), 0.0, 1.0)
			_liquid.material_override.albedo_color = C_MASH.lerp(C_WORT, prog)
			if boil_t >= GameData.bp("boil2_seconds", 30.0):
				state = S.DRAIN
				_batches_left = int(GameData.bp("buckets_per_kettle", 3.0))
				GameState.say("Сусло готово. Зачерпни %d ведра." % _batches_left)
