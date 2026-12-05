extends Node3D
## One guard walking the tavern because the meter rose: he crosses the room,
## stands beside the counter, says why he came (police_arrival, or police_search
## when the tier already means a search), asks his question (police_question)
## and looks around. A check tier (40) warns and, when nothing is in the bag,
## earns check_passed (−10); flasks cost a warning that still leaves a trace
## (flask_warning +5) — unless a guest you served vouches for the order, then
## the warning is dropped (alibi −15, alibi_check corpus line). The search tier
## (60+) checks the bag: flasks cost evidence_found (+50), an empty bag earns
## search_passed (−25). His lines show in the screen-bottom dialogue window,
## then he says how it ended (police_resolution) and leaves. Numbers:
## data/suspicion.json "police".

const TableAvoid := preload("res://scripts/tavern/table_avoid.gd")

const DialogueBook := preload("res://scripts/tavern/dialogue_book.gd")
const Suspicion := preload("res://scripts/tavern/suspicion.gd")
const Alibi := preload("res://scripts/tavern/alibi.gd")
const NpcDialog := preload("res://scripts/ui/npc_dialog.gd")
const GnomeActor := preload("res://scripts/tavern/gnome_actor.gd")

enum State { WALK_IN, TALK, LEAVE }

const WALK_SPEED := 1.5
const COAT := Color(0.24, 0.29, 0.40)
const TRIM := Color(0.62, 0.60, 0.52)

var state := State.WALK_IN
var mode := "check"      # "check" | "search" (watch tier is the next stage)
var door := Vector3.ZERO

var _target := Vector3.ZERO
var _step := 0
var _t := 0.0
var _verdict := ""
var _dialog: CanvasLayer
var _used: Array = []
var _gnome: GnomeActor = null
var _walking := false


func setup(door_point: Vector3, target_point: Vector3, visit_mode := "check") -> void:
	door = door_point
	_target = target_point
	mode = visit_mode
	global_position = Vector3(door.x, 0.0, door.z)


func _ready() -> void:
	add_to_group("police_officers")
	_build_body()
	_dialog = NpcDialog.new()
	_dialog.name = "Dialog"
	add_child(_dialog)


func _physics_process(delta: float) -> void:
	_walking = false
	match state:
		State.WALK_IN:
			if _walk_to(_target, WALK_SPEED, delta):
				_start_talk()
		State.TALK:
			_t -= delta
			if _t <= 0.0:
				_advance()
		State.LEAVE:
			if _walk_to(door, WALK_SPEED, delta):
				queue_free()
	if _gnome != null:
		_gnome.set_walking(_walking)
		_gnome.animate(delta)


func _start_talk() -> void:
	state = State.TALK
	_step = 0
	if mode == "search":
		_say_group("police_search", "Стража. Обыск по ордеру.")
	else:
		_say_group("police_arrival", "Стража. Проверяем, как тут у вас.")
	_t = _line_seconds()


func _advance() -> void:
	if _step == 0:
		_step = 1
		_say_group("police_question", "Чем торгуете, хозяин?")
		_t = _line_seconds()
		return
	if _step == 1 and _asks_alibi():
		_step = 2
		_say_group("alibi_check", "Кто подтвердит, что вы стояли за стойкой?")
		_t = _line_seconds()
		return
	if _step <= 2:
		_step = 3
		_verdict = judge()
		_speak_resolution()
		_t = _line_seconds()
		return
	if _dialog != null:
		_dialog.hide_now()
	state = State.LEAVE


## A check tier with flasks in the bag is exactly the moment the guard asks for
## an alibi: the served guest either covers the order or the warning stands.
func _asks_alibi() -> bool:
	return mode != "search" and evidence_in_bag() > 0


func _speak_resolution() -> void:
	match _verdict:
		"alibi":
			_say_group("police_resolution", "Свидетель подтверждает заказ. Предупреждение снимаю.")
		"dirty":
			_say_group("police_resolution", "Это я забираю. И запишу.")
		"clean":
			_say_group("police_resolution", "Пусто. В другой раз повезёт.")
		_:
			_say_group("police_resolution", "Пока это только предупреждение.")


## The visit's verdict. A check (the 40 tier) only looks around: flasks earn a
## warning that still leaves a trace (flask_warning), an empty bag calms the
## meter (check_passed). With flasks the guard first hears the alibi: a served
## guest with a clean memory vouches, check passed and the meter drops (alibi).
## A search (60+) checks the bag: evidence costs +50, an empty bag earns
## search_passed (−25). Returns "dirty"/"clean"/"warning"/"alibi".
func judge() -> String:
	var flasks := evidence_in_bag()
	if mode != "search":
		if flasks == 0:
			Suspicion.direct("check_passed")
			GameState.say("Стража ушла ни с чем — подозрение спало")
			return "clean"
		var v := Alibi.voucher()
		if v != null:
			var who := Alibi.name_of(v)
			if who == "":
				who = "Гость"
			Alibi.consume(v)
			Suspicion.direct("alibi")
			GameState.say("%s подтвердил заказ — предупреждение снято" % who)
			return "alibi"
		Suspicion.direct("flask_warning")
		GameState.say("Стражник заметил зелья в сумке (%d) и запомнил — след остался" % flasks)
		return "warning"
	if flasks > 0:
		Suspicion.direct("evidence_found")
		GameState.say("Стражник нашёл в сумке зелья (%d) — подозрение выросло" % flasks)
		return "dirty"
	Suspicion.direct("search_passed")
	GameState.say("Обыск ничего не дал — подозрение спало")
	return "clean"


## Flasks in the bag, any potion recipe. Ingredients and beer are legal.
static func evidence_in_bag() -> int:
	var n := 0
	for id in GameState.inventory:
		if int(GameState.inventory.get(id, 0)) <= 0:
			continue
		if str(GameData.recipe_by_id(str(id)).get("type", "")) == "potion":
			n += int(GameState.inventory[id])
	return n


func _say_group(group: String, fallback: String) -> void:
	var text := DialogueBook.pick(group, _used)
	if not text.is_empty():
		fallback = text
	_dialog.show_line("Стражник", fallback, _line_seconds())


func _line_seconds() -> float:
	return float(GameData.suspicion.get("police", {}).get("line_seconds", 3.0))


func _walk_to(point: Vector3, speed: float, delta: float) -> bool:
	var flat := Vector3(global_position.x, 0.0, global_position.z)
	var to := point - flat
	if to.length() < 0.2:
		return true
	var dir := TableAvoid.heading(get_tree(), flat, point)
	if dir == Vector3.ZERO:
		dir = Vector3(to.x, 0.0, to.z).normalized()
	_walking = true
	global_position = flat + dir * speed * delta
	rotation.y = atan2(dir.x, dir.z)
	return false


## The guard walks in as the police gnome (texture altgnom_Police). The block
## build stays as the fallback when the model is missing. No collider — he is
## scenery with a voice, not an obstacle.
func _build_body() -> void:
	_gnome = GnomeActor.new()
	_gnome.name = "Guard"
	add_child(_gnome)
	if _gnome.build("police", GameData.tv("police_height", 1.5)):
		return
	_gnome.queue_free()
	_gnome = null
	var legs := _box(Vector3(0.42, 0.55, 0.3), COAT.darkened(0.25), Vector3(0.0, 0.28, 0.0))
	legs.name = "Legs"
	var torso := _box(Vector3(0.5, 0.8, 0.34), COAT, Vector3(0.0, 0.95, 0.0))
	torso.name = "Body"
	var head := _box(Vector3(0.26, 0.3, 0.26), Color(0.82, 0.7, 0.6), Vector3(0.0, 1.52, 0.0))
	head.name = "Head"
	var helmet := _box(Vector3(0.32, 0.12, 0.32), TRIM, Vector3(0.0, 1.7, 0.0))
	helmet.name = "Helmet"


func _box(size: Vector3, color: Color, at: Vector3) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 1.0
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = at
	add_child(mi)
	return mi
