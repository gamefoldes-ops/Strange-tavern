extends Interactable
## Yeast tub by the ferment casks — the physical source of "yeast". A full cask
## does not start fermenting until you pitch yeast into it, so this is the gate
## between brewing and waiting. Drop any model in as a "Model" child and it wins;
## without one the code builds a round stave tub.
## Yeast is bought: the tub starts with a few scoops and only an auction lot
## tops it up again (see props/supply.gd).

const Supply := preload("res://scripts/props/supply.gd")
const DialogStyle := preload("res://scripts/ui/dialog_style.gd")
const CHEAT_FILL := 12      # F1 "Пополнить кадки дрожжей"

@export var label_text := "Дрожжевая кадка"
@export var stock := 3                 # scoops in the tub when the run starts
@export var cooldown := 0.4
@export var supply_item := "yeast"     # auction lot item that refills the tub
## Diameter of the yeast heap in his taz, metres. 0 = sized from the tub itself.
## The live R tuner writes it and the saved file wins over the Inspector.
@export var heap_d := 0.484   # tuned live with R; 0 = auto from the tub

var _left := 0.0
var _stock_left := 0
var _puff: CPUParticles3D
var _heap: Node3D
var _heap_r0 := 0.1
static var _yeast_tex: ImageTexture


func _init() -> void:
	add_to_group("yeast_bin")
	add_to_group(Supply.GROUP)
	prompt_text = "Кадка дрожжей"


func _ready() -> void:
	super._ready()
	_stock_left = maxi(0, stock)
	_load_tune()
	_build()
	_puff = _make_puff()
	_puff.emitting = false


func _visual() -> Node3D:
	var model := get_node_or_null("Model") as Node3D
	if model != null:
		return model
	for c in get_children():
		if c is MeshInstance3D:
			return c as Node3D
	return null


func _cyl(r_top: float, r_bot: float, h: float, color: Color, seg: int = 16) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = r_top
	mesh.bottom_radius = r_bot
	mesh.height = h
	mesh.radial_segments = seg
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.95
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	return mi


func _build() -> void:
	var model := _visual()
	if model != null:
		# his tub stays exactly where the viewport shows it
		PropFit.wrap(self, model, PropFit.collider_under(self), 1.05)
		_add_yeast_heap(model)
		return
	var tub := Node3D.new()
	add_child(tub)
	var body := _cyl(0.34, 0.29, 0.5, Color(0.42, 0.29, 0.16))
	body.position = Vector3(0, 0.25, 0)
	tub.add_child(body)
	for y in [0.11, 0.40]:
		var band := _cyl(0.345, 0.335, 0.05, Color(0.28, 0.28, 0.31))
		band.position = Vector3(0, y, 0)
		tub.add_child(band)
	var yeast := _cyl(0.30, 0.30, 0.05, Color(0.88, 0.83, 0.58))
	yeast.position = Vector3(0, 0.49, 0)
	tub.add_child(yeast)
	var lid := _cyl(0.32, 0.32, 0.04, Color(0.46, 0.33, 0.18))
	lid.position = Vector3(0.46, 0.17, 0.2)
	lid.rotation.z = deg_to_rad(66.0)
	tub.add_child(lid)
	PropFit.wrap(self, tub, PropFit.collider_under(self), 1.05)


## A handful of yeast heaved into his taz: a lumpy beige heap with mottled grain
## so it reads as live yeast, not a flat disc.
func _add_yeast_heap(model: Node3D) -> void:
	var bb := PropFit.aabb_of(model)
	if bb.size.length() <= 0.001:
		return
	var r := maxf(0.08, minf(bb.size.x, bb.size.z) * 0.26)
	var heap := Node3D.new()
	add_child(heap)
	_heap = heap
	_heap_r0 = r
	var dome := SphereMesh.new()
	dome.radius = r
	dome.height = r * 1.2
	dome.radial_segments = 20
	dome.rings = 8
	var mi := MeshInstance3D.new()
	mi.mesh = dome
	mi.material_override = _yeast_material()
	mi.scale = Vector3(1.0, 0.45, 1.0)
	heap.add_child(mi)
	for i in 3:
		var lump := SphereMesh.new()
		lump.radius = r * (0.34 - i * 0.05)
		lump.height = lump.radius * 1.5
		var li := MeshInstance3D.new()
		li.mesh = lump
		li.material_override = mi.material_override
		li.position = Vector3(cos(i * 2.2) * r * 0.55, r * 0.06, sin(i * 2.2) * r * 0.55)
		heap.add_child(li)
	heap.global_position = Vector3(bb.get_center().x,
		bb.position.y + bb.size.y * 0.8, bb.get_center().z)
	_apply_heap()


## Footprint of the heap: his R-tuned diameter when one was set, the tub-sized
## one otherwise. Only the circle widens — the heap keeps its thickness.
func _heap_radius() -> float:
	return heap_d * 0.5 if heap_d > 0.0 else _heap_r0


func _apply_heap() -> void:
	if _heap == null:
		return
	var k := maxf(0.1, _heap_radius() / maxf(0.001, _heap_r0))
	_heap.scale = Vector3(k, 1.0, k)


func _yeast_material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.92, 0.87, 0.62)
	mat.albedo_texture = _yeast_texture()
	mat.uv1_scale = Vector3(3.0, 3.0, 1.0)
	mat.roughness = 1.0
	return mat


## One mottled cream texture, generated once: coarser than a plain colour and
## cheaper than a painted one.
static func _yeast_texture() -> ImageTexture:
	if _yeast_tex != null:
		return _yeast_tex
	var noise := FastNoiseLite.new()
	noise.seed = 11
	noise.frequency = 0.14
	var img := Image.create(64, 64, false, Image.FORMAT_RGB8)
	for y in 64:
		for x in 64:
			var n := (noise.get_noise_2d(float(x), float(y)) + 1.0) * 0.5
			img.set_pixel(x, y, Color(0.85, 0.79, 0.54).lerp(Color(0.98, 0.94, 0.76), n))
	_yeast_tex = ImageTexture.create_from_image(img)
	return _yeast_tex


func _make_puff() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = 26
	p.lifetime = 0.7
	p.one_shot = true
	p.explosiveness = 1.0
	p.direction = Vector3(0, 1, 0)
	p.spread = 40.0
	p.gravity = Vector3(0, -1.1, 0)
	p.initial_velocity_min = 0.3
	p.initial_velocity_max = 0.9
	p.scale_amount_min = 0.02
	p.scale_amount_max = 0.06
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.88, 0.83, 0.58, 0.9)
	p.material_override = mat
	p.position = Vector3(0, 0.6, 0)
	add_child(p)
	return p


func get_prompt() -> String:
	if _left > 0.0:
		return "Зачерпываю…"
	if GameState.carry != "":
		return "Руки заняты (%s)" % GameState.carry_label()
	if _stock_left <= 0:
		return "Дрожжи кончились — купи на аукционе (доска у стойки)"
	return "Взять ковш дрожжей (E)  ·  осталось: %d  ·  R — круг" % _stock_left


func interact(_player: Node) -> void:
	if _left > 0.0:
		return
	if _stock_left <= 0:
		GameState.say("Дрожжи кончились. Новые — только с аукциона на доске у стойки.")
		return
	if GameState.carry != "":
		GameState.say("Сначала освободи руки (G).")
		return
	_left = cooldown
	_stock_left -= 1
	GameState.set_carry("yeast")
	_puff.restart()
	GameState.say("%s в руках. Неси к бочке с суслом." % label_text)


func _physics_process(delta: float) -> void:
	if _left > 0.0:
		_left = maxf(0.0, _left - delta)


# ---------- supply (props/supply.gd) ----------

func stock_left() -> int:
	return _stock_left


## A won yeast lot: the scoops count up, the tub settles under the new load
## and breathes out a cloud.
func add_supply(n: int) -> void:
	if n <= 0:
		return
	_stock_left += n
	Supply.bump(Supply.visuals(self), 0.1, 0.4)
	if _puff != null:
		_puff.restart()
	if is_inside_tree():
		Sfx.play("take_wet", global_position)


func supply_where() -> String:
	return "к бочкам (%s)" % label_text.to_lower()


## F1 cheat: a full tub without the auction.
func refill() -> void:
	_stock_left = maxi(_stock_left, CHEAT_FILL)


## --- live yeast-circle tuner (aim at the tub, press R) ----------------------
## The heap on his taz is spawned by code, so its circle is tuned live. ↑/↓
## changes the diameter by 0.01 m (Shift 0.05), Enter saves to
## user://yeast_bin.cfg (re-applied on every start, wins over the Inspector),
## Shift+Backspace deletes the file, Backspace undoes this session, R exits.
const TUNE_FILE := "user://yeast_bin.cfg"

var _tune_on := false
var _tune_layer: CanvasLayer
var _tune_panel: PanelContainer
var _tune_label: Label
var _tune_before := 0.0


func _load_tune() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(TUNE_FILE) == OK:
		heap_d = float(cfg.get_value("heap", "d", heap_d))


func _save_tune() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("heap", "d", heap_d)
	cfg.save(TUNE_FILE)
	print("yeast heap: heap_d = %.3f" % heap_d)


func key_action(k: int) -> bool:
	if k != KEY_R:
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
	if key == KEY_R or phys == KEY_R:
		tune_end(true)
		get_viewport().set_input_as_handled()
		return
	if tune_key(phys if phys != 0 else key, event.shift_pressed):
		get_viewport().set_input_as_handled()


func tune_begin() -> bool:
	_tune_on = true
	_tune_before = heap_d
	_build_tune_panel()
	_tune_panel.visible = true
	_refresh_tune_panel()
	GameState.say("Дрожжи: ↑/↓ — размер круга, Enter — сохранить, R — выход.")
	return true


func tune_end(save: bool) -> void:
	if save:
		_save_tune()
	_tune_on = false
	if _tune_panel != null:
		_tune_panel.visible = false


func tune_key(k: int, shift: bool) -> bool:
	match k:
		KEY_ENTER, KEY_KP_ENTER:
			_save_tune()
			GameState.say("Круг дрожжей сохранён (%s)." % ProjectSettings.globalize_path(TUNE_FILE))
			return true
		KEY_BACKSPACE:
			if shift:
				DirAccess.remove_absolute(ProjectSettings.globalize_path(TUNE_FILE))
				GameState.say("Файл дрожжей удалён — F5 вернёт значения из сцены.")
			else:
				heap_d = _tune_before
				_apply_heap()
				_refresh_tune_panel()
			return true
		KEY_UP, KEY_DOWN:
			var d := 0.05 if shift else 0.01
			if k == KEY_DOWN:
				d = -d
			heap_d = maxf(0.06, _heap_radius() * 2.0 + d)
			_apply_heap()
			_refresh_tune_panel()
			return true
		_:
			return false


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
	_tune_label.text = "ДРОЖЖИ\nкруг %.2f м %s\n\n↑/↓ — размер ±0.01 м (Shift ±0.05)\nEnter — сохранить · Shift+Backspace — удалить файл\nBackspace — откатить · R — выход (сохраняет)" % [
		_heap_radius() * 2.0, "(авто от кадки)" if heap_d <= 0.0 else ""]
	var vp := _tune_panel.get_viewport_rect().size
	var box := _tune_panel.get_combined_minimum_size()
	_tune_panel.position = Vector2(16.0, vp.y - box.y - 16.0)
