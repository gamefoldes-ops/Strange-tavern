extends Interactable
## Каменный колодец с воротом. Ведро НЕ выдаётся из воздуха: оно лежит рядом на
## полу отдельным предметом (SpareBucket), его надо взять, донести и повесить на
## крюк. Повесил — ведро уходит из рук, руки свободны, и воду добываешь САМ:
## каждое нажатие E поворачивает ручку ворота, ведро опускается в шахту, там
## плещется и поднимается обратно уже полным. E у полного ведра — забрать его в
## руки. Ворот — его собственные Kranv/Kranh из сцены (вращается только барабан с
## ручкой), верёвку строит код. В шахте видна вода (`water_y`, `water_r` в
## Inspector), верёвка висит от барабана и заканчивается крюком, пока ведра нет.
## Центр и ось крана, а также вода в поднятом ведре правятся В ИГРЕ: наведись
## на колодец и нажми H (Tab — ворот/вода, Enter — сохранить в user://well_tune.cfg).


const WELL_H := 1.45        # kolodec.glb, metres
const BUCKET_MODEL := "res://assets/models/vedro.glb"
const BUCKET_H := 0.26
const DialogStyle := preload("res://scripts/ui/dialog_style.gd")
## Mesh children of the well that are not part of the winch.
const NOT_CRANK := ["Rope", "HookBucket", "Hook", "Water", "WaterDepth"]
# Everything that occupies the hands at the well's edge.
const IN_HAND := ["bucket", "water", "wort"]

@export var cooldown := 0.5
@export var crank_turns := 3.0       # full handle turns per full down+up cycle
@export var crank_presses := 6       # E presses for the whole cycle
@export var rope_top_y := 1.26       # where the rope leaves the drum
@export var bucket_rest_y := 0.98    # hanging at the hook
@export var bucket_down_y := 0.34    # down the shaft, under the water
@export var bucket_x := 0.0
## The water surface inside the shaft, in well-local metres. Measured against
## kolodec.glb: the inner wall runs at r 0.54..0.67 from y 0 up to the rim 1.45,
## so r 0.60 leaves no see-through gap. Tune here and press F5.
@export var water_y := 0.854
@export var water_r := 0.60
@export var water_visible := true
## Кран ворота: центр вращения и ось правятся В ИГРЕ — наведись на колодец и
## нажми H (панель «ВОРОТ / ВОДА»). Сдвиг — в местных метрах колодца от
## автоцентра барабана; ось 0 = авто (длинная ось самой ручки).
## Значения ниже — уже настроенные в игре, это дефолт для чистой установки.
@export var crank_pivot_offset := Vector3(-0.01, 0.12, 0.0)
@export var crank_axis_override := Vector3(1, 0, 0)
## Вода в поднятом ведре на крюке: радиус диска, толщина и высота в ведре.
@export var bucket_water_r := 0.186
@export var bucket_water_h := 0.022
@export var bucket_water_y := 0.272

var _left := 0.0
var hand_placed := false   # his kolodec model was placed/tuned by hand: viewport wins
var _hooked := false       # a bucket hangs on the rope right now
var _full := false         # ... and it has come back up with water
var _crank_k := 0.0        # 0..1 through the down+up cycle
var _crank_n := 0          # E presses so far (ints: 6*(1/6) float-sums short of 1)
var _splashed := false
var _crank_spin: Node3D    # the rotating part (drum + handle), not the frame
var _crank_basis := Basis.IDENTITY
var _crank_axis := Vector3.RIGHT
var _auto_axis := Vector3.RIGHT      # the axle the mesh itself suggests
var _spin_child: Node3D = null       # the drum mesh inside the pivot
var _spin_home := Transform3D()      # ... and the pose it keeps while the dot moves
var _pivot_centre := Vector3.ZERO   # auto centre, world: the tune offset rides on it
var _rope: MeshInstance3D
var _rope_basis := Basis.IDENTITY
var _hook: MeshInstance3D
var _water_surf: MeshInstance3D
var _water_depth: MeshInstance3D
var _ripple_t := 0.0
var _bucket: Node3D
var _bucket_fill: MeshInstance3D
var _splash: CPUParticles3D


func _init() -> void:
	add_to_group("well")
	prompt_text = "Колодец"
	highlight_enabled = false  # furniture: only small props flash


func _ready() -> void:
	super._ready()
	_load_tune()
	_build()
	_build_crank()
	_build_wind_rig()
	_splash = _make_splash()
	_splash.emitting = false
	GameState.carry_changed.connect(_on_carry)
	_on_carry(GameState.carry, "")
	_layout_rope(bucket_rest_y)
	if _hand_loaded:
		# the player may join the scene after the well: apply on the next frame
		_apply_hand_water.call_deferred()
	if _floor_loaded:
		_apply_floor_water.call_deferred()


## The hanging bucket is the only bucket this well draws; the one you are holding
## is somewhere else, so the hook shows nothing while it is in your hands.
func _on_carry(kind: String, _style: String) -> void:
	if _bucket != null:
		_bucket.visible = _hooked
	_sync_fill()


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


func _make_cyl(r: float, h: float, color: Color, seg: int = 10) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = r
	mesh.bottom_radius = r
	mesh.height = h
	mesh.radial_segments = seg
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 1.0
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	return mi


func _make_torus(r: float, color: Color) -> MeshInstance3D:
	var mesh := TorusMesh.new()
	mesh.inner_radius = r * 0.6
	mesh.outer_radius = r
	mesh.rings = 12
	mesh.ring_segments = 8
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.45
	mat.metallic = 0.7
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.rotation.x = deg_to_rad(90)   # the ring hangs in a vertical plane
	return mi


func _build() -> void:
	if _build_model():
		_build_water()
	else:
		_build_boxes()
	_build_collision()


func _build_model() -> bool:
	var model: Node3D = get_node_or_null("Model")
	if model == null:
		return false
	hand_placed = PropFit.authored(model)
	PropFit.fit(model, self, WELL_H, true)
	return true


func _build_boxes() -> void:
	# stone curb (dark grey box) around an open water surface
	var curb := _make_box(1.1, 0.55, 1.1, Color(0.42, 0.42, 0.46))
	curb.position = Vector3(0, 0.27, 0)
	add_child(curb)
	var water := _make_box(0.82, 0.04, 0.82, Color(0.1, 0.2, 0.4))
	water.position = Vector3(0, 0.5, 0)
	add_child(water)


## The water surface inside the real stone ring. Two discs: an opaque dark one
## that seals the bottom of the shaft (no see-through gaps at the stone joints)
## and the shimmering surface on top of it, gently breathing in _ripple().
func _build_water() -> void:
	if not water_visible:
		return
	_water_depth = _make_cyl(water_r + 0.06, 0.02, Color(0.02, 0.05, 0.08), 24)
	_water_depth.name = "WaterDepth"
	_water_depth.position = Vector3(0, water_y - 0.03, 0)
	add_child(_water_depth)
	var mesh := CylinderMesh.new()
	mesh.top_radius = water_r
	mesh.bottom_radius = water_r
	mesh.height = well_water_h
	mesh.radial_segments = 24
	mesh.rings = 1
	_water_surf = MeshInstance3D.new()
	_water_surf.name = "Water"
	_water_surf.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.10, 0.26, 0.38, 0.9)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.06
	mat.metallic = 0.35
	_water_surf.material_override = mat
	_water_surf.position = Vector3(0, water_y, 0)
	add_child(_water_surf)


## The ворот is HIS: the Kranv/Kranh meshes placed under the well in the scene.
## The compact piece (the drum with the handle) turns about its own axle through
## a pivot at its centre; the frame stays still. Nothing is built when the well
## has no crank meshes — no substitute model, the rope just hangs from the knob.
func _build_crank() -> void:
	_crank_spin = _pick_spinning_part(_crank_meshes())
	if _crank_spin != null:
		_crank_basis = _crank_spin.transform.basis


## MeshInstance3D children of the well itself are the winch (his Kranv/Kranh).
## A "Crank" group node, if he ever makes one, wins over loose children.
func _crank_meshes() -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	var holder := get_node_or_null("Crank")
	if holder != null:
		for mi in holder.find_children("*", "MeshInstance3D", true, false):
			out.append(mi)
		return out
	for c in get_children():
		if c is MeshInstance3D and not (str(c.name) in NOT_CRANK):
			out.append(c)
	return out


## The frame is the big/tall piece, the drum+handle is the compact one: spin that
## one around its own long axis so the handle circles the axle.
func _pick_spinning_part(meshes: Array[MeshInstance3D]) -> Node3D:
	if meshes.size() < 2:
		return null   # a lone mesh is the whole winch: nothing turns on its own
	var body: MeshInstance3D = meshes[0]
	for mi in meshes:
		if PropFit.world_aabb(mi).get_volume() > PropFit.world_aabb(body).get_volume():
			body = mi
	var spin: MeshInstance3D = null
	var best_vol := INF
	for mi in meshes:
		if mi == body:
			continue
		var v: float = PropFit.world_aabb(mi).get_volume()
		if v < best_vol:
			best_vol = v
			spin = mi
	if spin == null:
		return null
	# a pivot at the drum's centre so it turns about the axle, not about the root;
	# crank_pivot_offset then nudges that centre if the auto pick misses the axle
	var box := PropFit.world_aabb(spin)
	_pivot_centre = box.get_center()
	# the axle is the mesh's OWN long axis: measured in the mesh's frame, then
	# carried into this node's frame (the pivot below sits unrotated)
	var s := spin.get_aabb().size
	var axle := Vector3.RIGHT
	if s.z >= s.x and s.z >= s.y:
		axle = Vector3.BACK
	elif s.y >= s.x:
		axle = Vector3.UP
	_auto_axis = (global_transform.basis.inverse()
		* (spin.global_transform.basis * axle).normalized()).normalized()
	_apply_axis()
	var pivot := Node3D.new()
	pivot.name = "CrankSpin"
	# into the tree FIRST: setting global_position on a node outside the tree
	# silently falls back to a parent-less transform and puts the axle metres away
	add_child(pivot)
	pivot.global_position = _pivot_world()
	spin.reparent(pivot, true)
	_spin_child = spin
	_spin_home = spin.global_transform   # the drum's authored pose, world
	_rope_from_pivot()
	return pivot


## Where the drum actually turns: the auto centre plus the in-game tune offset.
## The offset moves ONLY this axle point (the yellow circle), never the drum:
## the drum is re-anchored to its authored pose, so the arrows slide the dot
## across the mesh until it sits on the real axle, and the drum then turns
## about it.
func _pivot_world() -> Vector3:
	return _pivot_centre + global_transform.basis * crank_pivot_offset


## Put the drum back where it was authored while the axle dot moves around it.
func _anchor_spin() -> void:
	if _spin_child != null:
		_spin_child.global_transform = _spin_home


## The rope leaves the drum and hangs straight down from it — from wherever the
## tuned pivot ended up.
func _rope_from_pivot() -> void:
	var lc := to_local(_pivot_world())
	rope_top_y = lc.y
	bucket_x = lc.x


## A rope built by the code from the drum down to the bucket's bail: it pays out
## and reels in with the bucket, so it is never a fixed stub.
func _build_wind_rig() -> void:
	_rope = get_node_or_null("Rope") as MeshInstance3D
	if _rope == null:
		# thick enough to read as hemp rope from player height, not a wire
		_rope = _make_cyl(0.022, 1.0, Color(0.52, 0.42, 0.26), 8)
		_rope.name = "Rope"
		add_child(_rope)
	_rope_basis = _rope.transform.basis
	_hook = _make_torus(0.045, Color(0.33, 0.31, 0.28))
	_hook.name = "Hook"
	add_child(_hook)

	_bucket = get_node_or_null("HookBucket") as Node3D
	if _bucket == null:
		_bucket = Node3D.new()
		_bucket.name = "HookBucket"
		add_child(_bucket)
		var made := false
		if ResourceLoader.exists(BUCKET_MODEL):
			var scene := load(BUCKET_MODEL) as PackedScene
			if scene != null:
				var m := scene.instantiate() as Node3D
				if m != null:
					_bucket.add_child(m)
					PropFit.fit(m, _bucket, BUCKET_H)
					made = true
		if not made:
			_bucket.add_child(_make_box(0.24, 0.24, 0.24, Color(0.5, 0.36, 0.2)))
		_bucket_fill = _make_cyl(bucket_water_r, bucket_water_h, Color(0.32, 0.46, 0.58), 14)
		(_bucket_fill.material_override as StandardMaterial3D).shading_mode = \
			BaseMaterial3D.SHADING_MODE_UNSHADED
		_bucket_fill.position = Vector3(0, bucket_water_y, 0)
		_bucket_fill.visible = false
		_bucket.add_child(_bucket_fill)
	_bucket.position = Vector3(bucket_x, bucket_rest_y, 0.0)
	_bucket.visible = false


func _build_collision() -> void:
	var model: Node3D = get_node_or_null("Model")
	if model != null:
		var hand := PropFit.collider_under(self)
		PropFit.wrap(self, model, hand, 0.85)
		return
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.3, 1.6, 1.3)
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position = Vector3(0, 0.8, 0)
	add_child(col)


func _make_splash() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = 24
	p.lifetime = 0.5
	p.one_shot = true
	p.explosiveness = 1.0
	p.direction = Vector3(0, 1, 0)
	p.spread = 55.0
	p.gravity = Vector3(0, -3.0, 0)
	p.initial_velocity_min = 0.5
	p.initial_velocity_max = 1.3
	p.scale_amount_min = 0.02
	p.scale_amount_max = 0.05
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.55, 0.72, 0.95, 0.9)
	p.material_override = mat
	p.position = Vector3(bucket_x, water_y + 0.02, 0)
	add_child(p)
	return p


func _layer_rope_hook(bottom: float) -> void:
	if _hook != null:
		_hook.visible = not _hooked
		_hook.position = Vector3(bucket_x, bottom, 0.0)


func _layout_rope(bucket_y: float) -> void:
	if _rope == null:
		return
	var top := rope_top_y
	var bottom := bucket_y + BUCKET_H * 0.95
	var len := maxf(0.02, top - bottom)
	_rope.transform.basis = _rope_basis * Basis.from_scale(Vector3(1.0, len, 1.0))
	_rope.position = Vector3(bucket_x, bottom + len * 0.5, 0.0)
	_layer_rope_hook(bottom)


func get_prompt() -> String:
	if _left > 0.0:
		return "Ворот скрипит…" if _hooked else "Секунду…"
	if _hooked:
		if _full:
			return "Снять полное ведро с крюка (E)"
		return "Крутить ворот руками — ведро %d%% (E)" % int(100.0 * _crank_k)
	match GameState.carry:
		"bucket":
			return "Повесить ведро на крюк (E)"
		"water", "wort":
			return "Вылить ведро обратно в колодец (E)"
		"rod":
			return "Забросить удочку в колодец (E)"
		"":
			return "Нужна удочка — она висит на стойке с инструментом"
		_:
			return "Руки заняты (%s)" % GameState.carry_label()


func interact(player: Node) -> void:
	if _left > 0.0:
		return
	if _hooked:
		if _full:
			_left = cooldown
			_hooked = false
			_full = false
			GameState.set_carry("water")
			_on_carry(GameState.carry, "")
			_layout_rope(bucket_rest_y)
			_gesture(player)
			GameState.say("Полное ведро в руках. Неси к котлу.")
		else:
			_left = 0.12
			_turn_crank(player)
		return
	match GameState.carry:
		"bucket":
			_left = cooldown
			_hang_bucket(player)
		"water", "wort":
			_left = cooldown
			GameState.set_carry("bucket")
			_splash.restart()
			_gesture(player)
			GameState.say("Вылил в колодец, ведро осталось в руках.")
		"rod":
			_cast_rod(player)
		"":
			GameState.say("Удочку берут на стойке с инструментом.")


## Рыбалка — просто бросок d20: забросил удочку, и сразу кубик. Полосы кубика
## и добыча лежат в data/fishing.json (чем выше бросок, тем лучше ингредиент).
## Добыча сразу падает в сумку, удочка остаётся в руках — её возвращают на стойку.
func _cast_rod(player: Node) -> void:
	_left = cooldown
	_gesture(player)
	Sfx.play("pour", global_position)
	_splash.restart()
	var die := maxi(1, int(GameData.fishing.get("die", 20)))
	var roll := randi_range(1, die)
	var band := _loot_band(roll)
	var pool := _loot_pool(band)
	var count := int(band.get("count", 0))
	var got := {}
	for i in count:
		if pool.is_empty():
			break
		var id := str(pool[randi_range(0, pool.size() - 1)])
		got[id] = got.get(id, 0) + 1
	if got.is_empty():
		GameState.say("Бросок d%d: %d — %s." % [die, roll, str(band.get("text", "ничего"))])
		return
	var parts: Array[String] = []
	for id in got:
		GameState.add_item(id, int(got[id]))
		var nm := str(GameData.ingredient(id).get("name", id))
		parts.append("%s ×%d" % [nm, int(got[id])] if int(got[id]) > 1 else nm)
	GameState.say("Бросок d%d: %d. Из колодца: %s." % [die, roll, ", ".join(parts)])


func _loot_band(roll: int) -> Dictionary:
	for band in GameData.fishing.get("loot", []):
		if roll >= int(band.get("min", 0)) and roll <= int(band.get("max", 0)):
			return band
	return {}


## Список видов колодца на сегодня: в fishing.json "species" — накопительный
## список по дням (0 = Пн): в понедельник один вид, каждый день +1, с субботы все.
func _unlocked_species() -> Array:
	var days: Variant = GameData.fishing.get("species", [])
	if not (days is Array) or (days as Array).is_empty():
		return []
	var dc := get_node_or_null("/root/DayClock")
	var d := 0 if dc == null else int(dc.day)
	return (days as Array)[clampi(d, 0, (days as Array).size() - 1)]


## Добыча полосы, урезанная до открытых видов. Если полоса целиком закрыта
## (например, «волос» во вторник), достаётся лучший по тиру из открытых видов —
## высокий бросок и в начале недели даёт лучшее, что сегодня есть.
func _loot_pool(band: Dictionary) -> Array:
	var unlocked := _unlocked_species()
	if unlocked.is_empty():
		return band.get("items", [])
	var pool: Array = []
	for id in band.get("items", []):
		if str(id) in unlocked:
			pool.append(str(id))
	if not pool.is_empty():
		return pool
	var best := 0
	for id in unlocked:
		best = maxi(best, int(GameData.ingredient(str(id)).get("tier", 1)))
	var top: Array = []
	for id in unlocked:
		if int(GameData.ingredient(str(id)).get("tier", 1)) == best:
			top.append(str(id))
	return top


func _hang_bucket(player: Node) -> void:
	_hooked = true
	_full = false
	_crank_k = 0.0
	_crank_n = 0
	_splashed = false
	GameState.clear_carry()
	_bucket.visible = true
	_bucket.position = Vector3(bucket_x, bucket_rest_y, 0.0)
	_sync_fill()
	_layout_rope(bucket_rest_y)
	_gesture(player)
	GameState.say("Ведро на крюке. Крути ворот — каждое нажатие поворачивает ручку.")


## One E = one pull of the crank. Half the cycle the bucket sinks, then it comes
## back up; when the whole cycle is done the bucket is full and can be taken.
func _turn_crank(player: Node) -> void:
	_crank_n = mini(_crank_n + 1, maxi(1, crank_presses))
	_crank_k = float(_crank_n) / float(maxi(1, crank_presses))
	_gesture(player)
	_sync_fill()
	if _crank_n >= maxi(1, crank_presses):
		_full = true
		GameState.say("Ведро поднято полным. Забери его с крюка (E).")


## Water shows as soon as the bucket starts coming back up — the halfway turn —
## so the rise already reads as "bringing up water", not a dry bucket until the end.
func _sync_fill() -> void:
	if _bucket_fill != null:
		_bucket_fill.visible = _hooked and _crank_k >= 0.5


func _gesture(player: Node) -> void:
	if player != null and player.has_method("_reach"):
		player._reach()


func _physics_process(delta: float) -> void:
	if _left > 0.0:
		_left = maxf(0.0, _left - delta)
	_ripple(delta)
	if not _hooked:
		return
	# the handle turns with the crank progress; the bucket rides the rope
	if _crank_spin != null:
		_crank_spin.transform.basis = _crank_basis * Basis(
			_crank_axis, deg_to_rad(360.0 * crank_turns * _crank_k))
	var t := _crank_k
	var y := bucket_rest_y
	if t < 0.5:
		y = lerpf(bucket_rest_y, bucket_down_y, t / 0.5)
	else:
		y = lerpf(bucket_down_y, bucket_rest_y, (t - 0.5) / 0.5)
	_bucket.position = Vector3(bucket_x, y, 0.0)
	_layout_rope(y)
	if not _splashed and t >= 0.5:
		_splashed = true
		_splash.restart()


## A barely-there breath on the surface, so the water does not read as a flat
## blue coin. Scale/height only: the disc stays inside the shaft walls.
func _ripple(delta: float) -> void:
	if _water_surf == null:
		return
	_ripple_t += delta
	var s := 1.0 + 0.006 * sin(_ripple_t * 1.9)
	_water_surf.scale = Vector3(s, 1.0, s)
	_water_surf.position.y = water_y + 0.0025 * sin(_ripple_t * 2.6)


## --- live tuner (aim at the well, press H) -----------------------------------
## Tune the crank's pivot and axle and the water disc inside the hanging bucket
## without leaving the game. Tab switches ВОРОТ / ВОДА; Enter (or H) saves to
## user://well_tune.cfg, which wins over the Inspector on every start.
## Backspace undoes this session, Shift+Backspace deletes the file (F5 returns
## the scene values). Arrows also slide the player while aiming — that is the
## same trade the keg-row tuner took.
const TUNE_FILE := "user://well_tune.cfg"
const DroppedPropScript := preload("res://scripts/dropped_prop.gd")

var _tune_on := false
var _tune_mode := 0          # 0 = crank, 1 = water in the hands bucket, 2 = water in the well bucket
var _tune_layer: CanvasLayer
var _tune_panel: PanelContainer
var _tune_label: Label
var _marker: MeshInstance3D
var _preview_t := 0.0
var _tune_before := {}
# water in the HANDS bucket: fractions of the player's bucket model (mirrors
# player.gd bucket_water_*; the setters there re-shape the disc live)
var hand_water_r := 0.478
var hand_water_top := 0.68
var hand_water_h := 0.012
var _hand_loaded := false
# liquid in any bucket standing on the floor: same fractions, one tuning shared
# with props/bucket.gd and dropped_prop.gd through dropped_prop.floor_liquid()
var floor_water_r := 0.34
var floor_water_top := 0.72
var floor_water_h := 0.012
var _floor_loaded := false
# the water surface inside the well shaft itself (metres, mirrors water_r/y)
var well_water_r := 0.60
var well_water_y := 0.854
var well_water_h := 0.015


func key_action(k: int) -> bool:
	if k != KEY_H:
		return false
	if _tune_on:
		tune_end(true)
	else:
		tune_begin()
	get_viewport().set_input_as_handled()
	return true


func _unhandled_input(event: InputEvent) -> void:
	if not _tune_on:
		return
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var key: int = event.keycode
	var phys: int = event.physical_keycode
	if key == KEY_H or phys == KEY_H:
		tune_end(true)
		get_viewport().set_input_as_handled()
		return
	if key == KEY_TAB:
		_tune_mode = (_tune_mode + 1) % 5
		if _tune_mode == 1:
			_seed_hand()
			_apply_hand_water()
		elif _tune_mode == 3:
			_seed_floor()
			_apply_floor_water()
		elif _tune_mode == 4:
			_seed_shaft()
			_apply_shaft_water()
		_refresh_tune_panel()
		get_viewport().set_input_as_handled()
		return
	if key == KEY_P or phys == KEY_P:
		_preview_spin()
		get_viewport().set_input_as_handled()
		return
	# letters arrive as Cyrillic keycodes on a Russian layout: use the physical key
	if tune_key(phys if phys != 0 else key, event.shift_pressed):
		get_viewport().set_input_as_handled()


func tune_begin() -> bool:
	_tune_on = true
	_preview_t = 0.0
	_seed_hand()
	_seed_shaft()
	_tune_before = {
		"pivot": crank_pivot_offset, "axis": crank_axis_override,
		"r": bucket_water_r, "h": bucket_water_h, "y": bucket_water_y,
		"hr": hand_water_r, "ht": hand_water_top, "hh": hand_water_h,
		"fr": floor_water_r, "ft": floor_water_top, "fh": floor_water_h,
		"wr": well_water_r, "wy": well_water_y, "wh": well_water_h}
	_build_tune_panel()
	_build_marker()
	_tune_panel.visible = true
	_refresh_tune_panel()
	_apply_crank_tune()
	GameState.say("Ворот: Tab — ворот → вода в руках → в ведре на колодце → на полу → в шахте. H — выход.")
	return true


func tune_end(save: bool) -> void:
	if save:
		_save_tune()
	_tune_on = false
	if _tune_panel != null:
		_tune_panel.visible = false
	if _marker != null:
		_marker.visible = false
	if _crank_spin != null:
		_anchor_spin()
		_crank_spin.transform.basis = _crank_basis * Basis(
			_crank_axis, deg_to_rad(360.0 * crank_turns * _crank_k))


func tune_key(k: int, shift: bool) -> bool:
	var step := 0.04 if shift else 0.01
	var fine := 0.01 if shift else 0.002
	match k:
		KEY_ENTER, KEY_KP_ENTER:
			_save_tune()
			GameState.say("Колодец сохранён (%s)." % ProjectSettings.globalize_path(TUNE_FILE))
			return true
		KEY_BACKSPACE:
			if shift:
				DirAccess.remove_absolute(ProjectSettings.globalize_path(TUNE_FILE))
				GameState.say("Файл колодца удалён — F5 вернёт значения из сцены.")
			else:
				crank_pivot_offset = _tune_before["pivot"]
				crank_axis_override = _tune_before["axis"]
				bucket_water_r = _tune_before["r"]
				bucket_water_h = _tune_before["h"]
				bucket_water_y = _tune_before["y"]
				hand_water_r = _tune_before["hr"]
				hand_water_top = _tune_before["ht"]
				hand_water_h = _tune_before["hh"]
				floor_water_r = _tune_before["fr"]
				floor_water_top = _tune_before["ft"]
				floor_water_h = _tune_before["fh"]
				well_water_r = _tune_before["wr"]
				well_water_y = _tune_before["wy"]
				well_water_h = _tune_before["wh"]
				_apply_crank_tune()
				_apply_well_water()
				_apply_hand_water()
				_apply_floor_water()
				_apply_shaft_water()
			_refresh_tune_panel()
			return true
	if _tune_mode == 0:
		match k:
			KEY_X:
				crank_axis_override = Vector3(1, 0, 0)
			KEY_Y:
				crank_axis_override = Vector3(0, 1, 0)
			KEY_Z:
				crank_axis_override = Vector3(0, 0, 1)
			KEY_0:
				crank_axis_override = Vector3.ZERO
			KEY_MINUS:
				# flip whatever turns right now: the override, or the auto axle
				crank_axis_override = -_crank_axis
			KEY_LEFT:
				crank_pivot_offset.x -= step
			KEY_RIGHT:
				crank_pivot_offset.x += step
			KEY_UP:
				crank_pivot_offset.y += step
			KEY_DOWN:
				crank_pivot_offset.y -= step
			KEY_PAGEUP:
				crank_pivot_offset.z -= step
			KEY_PAGEDOWN:
				crank_pivot_offset.z += step
			_:
				return false
		_apply_crank_tune()
	elif _tune_mode == 1:
		match k:
			KEY_LEFT:
				hand_water_r -= fine
			KEY_RIGHT:
				hand_water_r += fine
			KEY_UP:
				hand_water_top += fine * 2.0
			KEY_DOWN:
				hand_water_top -= fine * 2.0
			KEY_PAGEUP:
				hand_water_h += fine
			KEY_PAGEDOWN:
				hand_water_h -= fine
			_:
				return false
		hand_water_r = clampf(hand_water_r, 0.02, 1.0)
		hand_water_top = clampf(hand_water_top, -0.5, 2.0)
		hand_water_h = clampf(hand_water_h, 0.002, 0.2)
		_apply_hand_water()
	elif _tune_mode == 2:
		match k:
			KEY_LEFT:
				bucket_water_r -= fine
			KEY_RIGHT:
				bucket_water_r += fine
			KEY_UP:
				bucket_water_y += fine * 2.0
			KEY_DOWN:
				bucket_water_y -= fine * 2.0
			KEY_PAGEUP:
				bucket_water_h += fine
			KEY_PAGEDOWN:
				bucket_water_h -= fine
			_:
				return false
		bucket_water_r = maxf(0.01, bucket_water_r)
		bucket_water_h = maxf(0.002, bucket_water_h)
		_apply_well_water()
	elif _tune_mode == 3:
		match k:
			KEY_LEFT:
				floor_water_r -= fine
			KEY_RIGHT:
				floor_water_r += fine
			KEY_UP:
				floor_water_top += fine * 2.0
			KEY_DOWN:
				floor_water_top -= fine * 2.0
			KEY_PAGEUP:
				floor_water_h += fine
			KEY_PAGEDOWN:
				floor_water_h -= fine
			_:
				return false
		floor_water_r = clampf(floor_water_r, 0.02, 1.0)
		floor_water_top = clampf(floor_water_top, -0.5, 2.0)
		floor_water_h = clampf(floor_water_h, 0.002, 0.2)
		_apply_floor_water()
	else:
		match k:
			KEY_LEFT:
				well_water_r -= fine
			KEY_RIGHT:
				well_water_r += fine
			KEY_UP:
				well_water_y += fine * 2.0
			KEY_DOWN:
				well_water_y -= fine * 2.0
			KEY_PAGEUP:
				well_water_h += fine
			KEY_PAGEDOWN:
				well_water_h -= fine
			_:
				return false
		well_water_r = clampf(well_water_r, 0.1, 1.2)
		well_water_h = clampf(well_water_h, 0.002, 0.2)
		_apply_shaft_water()
	_refresh_tune_panel()
	return true


func _apply_axis() -> void:
	_crank_axis = crank_axis_override.normalized() \
		if crank_axis_override.length_squared() > 1e-6 else _auto_axis


func _apply_crank_tune() -> void:
	if _crank_spin != null:
		_apply_axis()
		_crank_spin.global_position = _pivot_world()
		_crank_spin.transform.basis = _crank_basis * Basis(
			_crank_axis, deg_to_rad(360.0 * crank_turns * _crank_k))
		# the dot slides, the drum stays authored: rotating it about the moved
		# axle happens live (P) or when you actually crank
		_anchor_spin()
		_rope_from_pivot()
		_layout_rope(_bucket.position.y if _hooked else bucket_rest_y)
		if not _hooked and _bucket != null:
			_bucket.position = Vector3(bucket_x, bucket_rest_y, 0.0)
	if _splash != null:
		_splash.position = Vector3(bucket_x, water_y + 0.02, 0)
	if _marker != null:
		_marker.global_position = _pivot_world()
		_marker.visible = _tune_mode == 0


## Mode 2: the disc drawn in the bucket that hangs on the hook.
func _apply_well_water() -> void:
	if _bucket_fill == null:
		return
	var mesh := _bucket_fill.mesh as CylinderMesh
	if mesh != null:
		mesh.top_radius = bucket_water_r
		mesh.bottom_radius = bucket_water_r
		mesh.height = bucket_water_h
	_bucket_fill.position = Vector3(0, bucket_water_y, 0)


## Panel values -> the bucket in the player's hands. player.gd re-shapes the
## water disc from these exports on assignment, so the change is live.
func _apply_hand_water() -> void:
	var p := get_tree().get_first_node_in_group("player")
	if p == null:
		return
	p.bucket_water_r_frac = hand_water_r
	p.bucket_water_top_frac = hand_water_top
	p.bucket_water_disc_h = hand_water_h


## Start the panel from what the player actually uses, so opening the tuner
## never shows made-up numbers.
func _seed_hand() -> void:
	var p := get_tree().get_first_node_in_group("player")
	if p == null:
		return
	hand_water_r = p.bucket_water_r_frac
	hand_water_top = p.bucket_water_top_frac
	hand_water_h = p.bucket_water_disc_h


## Mode 3: every bucket standing on the floor shares one liquid tuning.
func _apply_floor_water() -> void:
	var v := Vector3(floor_water_r, floor_water_top, floor_water_h)
	DroppedPropScript.set_floor_live(v)
	for n in get_tree().get_nodes_in_group("dropped"):
		if n.has_method("set_liquid"):
			n.set_liquid(v)
	for n in get_tree().get_nodes_in_group("spare_bucket"):
		if n.has_method("set_liquid"):
			n.set_liquid(v)


func _seed_floor() -> void:
	for group in ["dropped", "spare_bucket"]:
		for n in get_tree().get_nodes_in_group(group):
			if n.has_method("get_liquid"):
				var v: Vector3 = n.get_liquid()
				if v != Vector3.ZERO:
					floor_water_r = v.x
					floor_water_top = v.y
					floor_water_h = v.z
					return


## Mode 4: the shimmering surface inside the well shaft.
func _apply_shaft_water() -> void:
	water_r = well_water_r
	water_y = well_water_y
	if _water_surf != null:
		var mesh := _water_surf.mesh as CylinderMesh
		if mesh != null:
			mesh.top_radius = well_water_r
			mesh.bottom_radius = well_water_r
			mesh.height = well_water_h
		_water_surf.position = Vector3(0, well_water_y, 0)
	if _water_depth != null:
		var dm := _water_depth.mesh as CylinderMesh
		if dm != null:
			dm.top_radius = well_water_r + 0.06
			dm.bottom_radius = well_water_r + 0.06
		_water_depth.position = Vector3(0, well_water_y - 0.03, 0)


func _seed_shaft() -> void:
	well_water_r = water_r
	well_water_y = water_y
	if _water_surf != null and _water_surf.mesh is CylinderMesh:
		well_water_h = (_water_surf.mesh as CylinderMesh).height


## A quarter/half turn per Space press: proves which way and about what it turns.
func _preview_spin() -> void:
	if _crank_spin == null or _tune_mode != 0:
		return
	_preview_t += 0.25
	_crank_spin.transform.basis = _crank_basis * Basis(_crank_axis, TAU * _preview_t)


func _build_marker() -> void:
	if _marker != null:
		return
	var mesh := SphereMesh.new()
	mesh.radius = 0.03
	mesh.height = 0.06
	mesh.radial_segments = 8
	mesh.rings = 4
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.85, 0.2)
	mat.no_depth_test = true
	mat.render_priority = 2
	_marker = MeshInstance3D.new()
	_marker.name = "TunePivotMarker"
	_marker.mesh = mesh
	_marker.material_override = mat
	_marker.visible = false
	add_child(_marker)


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
	if _marker != null:
		_marker.visible = _tune_mode == 0
	var axis := "авто" if crank_axis_override.length_squared() <= 1e-6 else \
		"(%.0f, %.0f, %.0f)" % [crank_axis_override.x, crank_axis_override.y, crank_axis_override.z]
	var mode := "ВОРОТ" if _tune_mode == 0 else (
		"ВОДА В ВЕДРЕ В РУКАХ" if _tune_mode == 1 else (
			"ВОДА В ВЕДРЕ НА КОЛОДЦЕ" if _tune_mode == 2 else (
				"ВОДА В ВЕДРЕ НА ПОЛУ" if _tune_mode == 3 else "ВОДА В КОЛОДЦЕ")))
	var body := "центр x %.2f  y %.2f  z %.2f\nось %s\n←/→ x · ↑/↓ y · PgUp/PgDn z — едет ТОЛЬКО точка,\nбарабан остаётся на месте\nX / Y / Z — ось · 0 — авто · «-» — перевернуть\nP — прокрутить точку на четверть" % [
		crank_pivot_offset.x, crank_pivot_offset.y, crank_pivot_offset.z, axis]
	if _tune_mode == 1:
		body = "радиус %.2f  линия %.2f  толщина %.3f м\n←/→ радиус · ↑/↓ линия · PgUp/PgDn толщина\nвозьми полное ведро в руки, чтобы видеть воду" % [
			hand_water_r, hand_water_top, hand_water_h]
	elif _tune_mode == 2:
		body = "радиус %.3f  линия %.3f  толщина %.3f\n←/→ радиус · ↑/↓ линия · PgUp/PgDn толщина\nвода видна, когда ведро висит на крюке (с 3-го оборота)" % [
			bucket_water_r, bucket_water_y, bucket_water_h]
	elif _tune_mode == 3:
		body = "радиус %.2f  линия %.2f  толщина %.3f м\n←/→ радиус · ↑/↓ линия · PgUp/PgDn толщина\nвода и сусло в ведре на полу (запасное и поставленное G)" % [
			floor_water_r, floor_water_top, floor_water_h]
	else:
		body = "радиус %.3f  уровень %.3f  толщина %.3f м\n←/→ радиус · ↑/↓ уровень · PgUp/PgDn толщина\nвода, что видна в шахте колодца" % [
			well_water_r, well_water_y, well_water_h]
	_tune_label.text = "КОЛОДЕЦ · %s\n\n%s\n\n[Tab] режим · Enter — сохранить\nH — выход · Backspace — откатить\nShift+Backspace — удалить файл" % [mode, body]
	var vp := _tune_panel.get_viewport_rect().size
	var box := _tune_panel.get_combined_minimum_size()
	_tune_panel.position = Vector2(16.0, vp.y - box.y - 16.0)


func _load_tune() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(TUNE_FILE) != OK:
		return
	crank_pivot_offset = cfg.get_value("crank", "pivot", crank_pivot_offset)
	crank_axis_override = cfg.get_value("crank", "axis", crank_axis_override)
	bucket_water_r = float(cfg.get_value("water", "r", bucket_water_r))
	bucket_water_h = float(cfg.get_value("water", "h", bucket_water_h))
	bucket_water_y = float(cfg.get_value("water", "y", bucket_water_y))
	if cfg.has_section_key("hand", "r"):
		hand_water_r = float(cfg.get_value("hand", "r", hand_water_r))
		hand_water_top = float(cfg.get_value("hand", "top", hand_water_top))
		hand_water_h = float(cfg.get_value("hand", "h", hand_water_h))
		_hand_loaded = true
	if cfg.has_section_key("floor", "r"):
		floor_water_r = float(cfg.get_value("floor", "r", floor_water_r))
		floor_water_top = float(cfg.get_value("floor", "top", floor_water_top))
		floor_water_h = float(cfg.get_value("floor", "h", floor_water_h))
		_floor_loaded = true
	if cfg.has_section_key("shaft", "r"):
		well_water_r = float(cfg.get_value("shaft", "r", well_water_r))
		well_water_y = float(cfg.get_value("shaft", "y", well_water_y))
		well_water_h = float(cfg.get_value("shaft", "h", well_water_h))
		water_r = well_water_r
		water_y = well_water_y


func _save_tune() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("crank", "pivot", crank_pivot_offset)
	cfg.set_value("crank", "axis", crank_axis_override)
	cfg.set_value("water", "r", bucket_water_r)
	cfg.set_value("water", "h", bucket_water_h)
	cfg.set_value("water", "y", bucket_water_y)
	cfg.set_value("hand", "r", hand_water_r)
	cfg.set_value("hand", "top", hand_water_top)
	cfg.set_value("hand", "h", hand_water_h)
	cfg.set_value("floor", "r", floor_water_r)
	cfg.set_value("floor", "top", floor_water_top)
	cfg.set_value("floor", "h", floor_water_h)
	cfg.set_value("shaft", "r", well_water_r)
	cfg.set_value("shaft", "y", well_water_y)
	cfg.set_value("shaft", "h", well_water_h)
	cfg.save(TUNE_FILE)
	print("well: crank_pivot_offset = Vector3(%.3f, %.3f, %.3f), crank_axis_override = Vector3(%.3f, %.3f, %.3f), bucket_water_r = %.3f, bucket_water_h = %.3f, bucket_water_y = %.3f, hand r/top/h = %.3f/%.3f/%.3f, floor r/top/h = %.3f/%.3f/%.3f, shaft r/y/h = %.3f/%.3f/%.3f" % [
		crank_pivot_offset.x, crank_pivot_offset.y, crank_pivot_offset.z,
		crank_axis_override.x, crank_axis_override.y, crank_axis_override.z,
		bucket_water_r, bucket_water_h, bucket_water_y,
		hand_water_r, hand_water_top, hand_water_h,
		floor_water_r, floor_water_top, floor_water_h,
		well_water_r, well_water_y, well_water_h])