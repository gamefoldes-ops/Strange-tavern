extends Node3D
## A placeholder dwarf: colored rectangle that walks to the register, states what
## it wants, waits (patience), then either pays and goes to sit at a free table
## and drink, or storms off.
## States: WALK_IN -> WAIT -> (served_with_mug -> WALK_TO_TABLE -> SIT -> DRINK
##         | served | impatient) -> LEAVE -> freed.
## Every timing comes from data/tavern.json; seat heights are measured from the
## models at runtime (PropFit), never assumed.
## Elves (clients.json race "elf") come for a potion instead: they name it at
## the counter, pay its base_price and leave with the flask — no table.
## Regulars (clients.json "regular") remember the service: fast and in their
## favourite style earns a tip (scripts/tavern/regulars.gd). A guest you served
## can vouch for you at the counter (scripts/tavern/alibi.gd): the guard checks
## that alibi once. Guards in the hall silence the room, hurry the drinking and
## make waiting guests leave. A story
## visitor (data/story_guests.json) is a named elf whose corpus group and
## premium fee are set by the director; serving him completes his story.
## Two child nodes keep this file to the movement itself: guest_speech.gd picks
## the corpus lines, guest_witness.gd sees/hears/remembers; the public probes
## below (witness, hear_rumor, personal_suspicion, alert_text) forward to them.

const TableAvoid := preload("res://scripts/tavern/table_avoid.gd")

enum State { WALK_IN, WAIT, WALK_TO_TABLE, SIT, DRINK, LEAVE }

const WALK_SPEED := 1.6
const MugVisual := preload("res://scripts/tavern/mug_visual.gd")
const DIRTY_MUG_SCENE := "res://scenes/tavern/dirty_mug.tscn"
const SpeechWindow := preload("res://scripts/ui/speech_window.gd")
const SpeechScript := preload("res://scripts/tavern/guest_speech.gd")
const WitnessScript := preload("res://scripts/tavern/guest_witness.gd")
## Speech hangs above the shoulder, not on the face; the window sits behind it.
## It keeps one small size on screen whatever the distance (fixed_size, like the
## subtitles in KCD2) and fades out past bubble_max_distance.
const BUBBLE_SIDE := 0.42
const ELF_SCALE := Vector3(0.8, 1.3, 0.8)
## Dwarves walk in as textured pixel-art gnomes; elves are still placeholder
## blocks until their model arrives.
const GnomeActor := preload("res://scripts/tavern/gnome_actor.gd")
const Regulars := preload("res://scripts/tavern/regulars.gd")
const Story := preload("res://scripts/tavern/story.gd")
const Alibi := preload("res://scripts/tavern/alibi.gd")

var state := State.WALK_IN
var data := {}
var patience_left := 0.0
var chair: Node3D = null

var _target := Vector3.ZERO
var _leave_to := Vector3.ZERO
var _door_asked := false
var _bubble: Label3D
var _wait_hint := ""
var _body_color := Color(0.6, 0.5, 0.4)
var _mug: Node3D = null
var _mug_good := true
var _seat_top := 0.45
var _torso_h := 0.74
var _state_t := 0.0
var _drink_tw: Tween
var _thighs: MeshInstance3D
var _shin_l: MeshInstance3D
var _shin_r: MeshInstance3D
var _sips_left := 0
var _foam: MeshInstance3D = null
var _foam_top := 0.0
var _speech: Node = null
var _witness: Node = null
var _gnome: GnomeActor = null
var _walking := false

## What this guest came for: "beer" (or a beer style) or a potion id.
var order := "beer"
var witness_type := "worker"
var personal_suspicion := 0.0
## Arrival order in the line: the spawner stamps it, and the queue sorts by it,
## so a served guest leaves no hole and nobody stands in the slot of another.
var queue_no := 0
var _order_line := ""
var _client_id := ""
var _regular := false
var _fav_style := ""
var _patience_full := 40.0
var _story := {}
var _story_group := ""


func _ready() -> void:
	add_to_group("customers")
	_bubble = $Bubble
	# the scene still carries the old "billboard_mode" key, which 4.7 ignores,
	# so the speech would flip when seen from behind — set the real property
	_bubble.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_bubble.position.x = BUBBLE_SIDE
	_bubble.fixed_size = true
	_bubble.pixel_size = GameData.tv("bubble_screen_pixel", 0.0011)
	_bubble.visibility_range_end = GameData.tv("bubble_max_distance", 14.0)
	# corpus lines run to ~100 characters, so the window wraps instead of
	# stretching across the hall
	_bubble.font_size = GameData.tv_i("bubble_font_size", 20)
	_bubble.width = GameData.tv("bubble_width_px", 480.0)
	_bubble.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_bubble.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	# the scene's 12 px halo is sized for a 32 px font; at 20 it would eat the
	# glyphs
	_bubble.outline_size = 7
	SpeechWindow.attach(self, _bubble)
	_speech = SpeechScript.new()
	_speech.name = "Speech"
	_speech.setup(self, _bubble)
	add_child(_speech)
	_witness = WitnessScript.new()
	_witness.name = "Witness"
	_witness.setup(self)
	add_child(_witness)


func setup(client: Dictionary, slot: Vector3, door: Vector3, potion := false) -> void:
	data = client.duplicate()   # pay/line are per visit; the table stays untouched
	witness_type = str(client.get("witness", "worker"))
	_client_id = str(client.get("id", ""))
	_regular = Regulars.is_regular(client)
	_fav_style = str(client.get("fav_style", ""))
	var story_cfg: Variant = client.get("story", {})
	_story = story_cfg if story_cfg is Dictionary else {}
	_story_group = str(_story.get("group", ""))
	if not _story.is_empty():
		add_to_group("story_guests")
	order = str(client.get("wants", "beer"))
	if is_elf() or order == "potion" or potion:
		order = pick_potion("" if is_elf() else "drink")
		if not _story.is_empty():
			order = _story_order(order)
		data["pay"] = int(GameData.recipe_by_id(order).get("base_price", 10))
		if not _story.is_empty():
			data["pay"] = int(_story.get("pay", data["pay"]))
	# a dwarf names a style only when the tavern actually has it on tap; an
	# empty rack leaves him asking for "пива" and happy with whatever is poured
	elif order == "beer" and randf() < GameData.tv("style_ask_chance", 0.7):
		var tap := _tap_style()
		if tap != "":
			order = tap
	_target = slot
	_leave_to = door
	patience_left = float(client.get("patience", 40))
	_patience_full = maxf(1.0, patience_left)
	global_position = Vector3(door.x, 0.0, door.z)

	var arr: Array = client.get("color", [0.6, 0.5, 0.4])
	_body_color = Color(arr[0], arr[1], arr[2])
	var mat := StandardMaterial3D.new()
	mat.albedo_color = _body_color
	$Body.material_override = mat

	var wants_name := _product_name(order)
	_order_line = str(client.get("line", ""))
	if wants_potion():
		var ask := ""
		if not _story_group.is_empty():
			ask = _line(_story_group, "")
		if ask.is_empty() and is_elf():
			ask = _line(_elf_ask_group(), "")
		if ask.is_empty():
			ask = _line("potion_order", "")
		if ask.is_empty():
			ask = "Есть зелье? Только тихо."
		_order_line = "%s\nИщет: %s · %d пинт" % [ask, wants_name, int(data.get("pay", 10))]
	elif order != "beer":
		_order_line = "%s · хочет: %s" % [_order_line, wants_name]
	if _regular and _fav_style != "":
		_order_line += "\n(завсегдатай · любит: %s)" % _product_name(_fav_style)
	_bubble.text = "%s\n%s" % [client.get("name", "?"), _order_line]
	_bubble.visible = false
	_wait_hint = wants_name
	_spawn_gnome(client)
	if is_elf():
		if _gnome == null:
			# ELF.glb did not load: keep the old placeholder block, elf build
			var body: MeshInstance3D = $Body
			body.scale = ELF_SCALE
			body.position.y = 0.6 * ELF_SCALE.y
		var elf_h := _gnome.height if _gnome != null else 1.45
		_bubble.position.y = elf_h + 0.9
		_witness.place(elf_h + 0.6)
		var hello := ""
		if not _story_group.is_empty():
			hello = _line(_story_group, "")
		if hello.is_empty():
			hello = _line("elf_arrival", "")
		if not hello.is_empty():
			_say(hello)


## Dwarves walk in as textured pixel-art gnomes, elves as the robed ELF.glb
## with the visit's own cloak colour; $Body stays only as the no-model fallback.
func _spawn_gnome(client: Dictionary) -> void:
	var elf := is_elf()
	var id := "elf" if elf else GnomeActor.pick_id(str(client.get("model", "")), hash(str(client.get("id", ""))))
	var h := GameData.tv("elf_height", 1.46) if elf else GameData.tv("gnome_height", 1.3)
	_gnome = GnomeActor.new()
	_gnome.name = "Gnome"
	add_child(_gnome)
	if not _gnome.build(id, h, _body_color if elf else Color(0, 0, 0, 0)):
		_gnome.queue_free()
		_gnome = null
		return
	# the coloured block stays only as the no-model fallback
	$Body.visible = false


func _physics_process(delta: float) -> void:
	_witness.tick(delta)
	if not is_seated():
		_avoid_crowding(delta)
	_walking = false
	match state:
		State.WALK_IN:
			if _walk_to(_target, WALK_SPEED, delta):
				state = State.WAIT
				_bubble.visible = true
		State.WAIT:
			_queue_step(delta)
			var rate := 1.0
			if _police_present():
				if is_elf():
					# guards in the hall: elves lose their nerve fast and often bolt
					rate = GameData.tv("elf_scare_multiplier", 3.0)
					if randf() < GameData.tv("elf_flee_chance", 0.35) * delta * rate:
						_flee_police()
						return
				elif randf() < GameData.tv("police_leave_chance", 0.12) * delta:
					# a dwarf does not want to be seen buying while the law is here
					_leave_police()
					return
			patience_left -= delta * rate
			_bubble.text = "%s\n%s  [%.0f]" % [data.get("name", "?"), _order_line, maxf(0.0, patience_left)]
			if patience_left <= 0.0:
				impatient()
		State.WALK_TO_TABLE:
			if chair == null:
				state = State.LEAVE
			else:
				var speed: float = GameData.tv("walk_to_table_speed", 1.35)
				if _walk_to(chair.global_position, speed, delta):
					_sit_down()
		State.SIT:
			_state_t -= delta
			if _state_t <= 0.0:
				_start_drink()
		State.DRINK:
			pass  # the tween drives this phase
		State.LEAVE:
			if not _door_asked and flat_dist_to(_leave_to) < 1.4:
				_door_asked = true
				var dn := get_tree().get_first_node_in_group("entrance_door")
				if dn != null and dn.has_method("set_open"):
					dn.set_open(true)
			if _walk_to(_leave_to, WALK_SPEED, delta):
				Sfx.play("door", _leave_to)
				Sfx.play("door_bell", _leave_to)
				_shut_door_soon()
				queue_free()
	if _gnome != null:
		_gnome.set_walking(_walking and not is_seated())
		_gnome.animate(delta)


func is_waiting() -> bool:
	return state == State.WAIT


## Still standing in line at the register: the spawner counts these, not the
## ones already off drinking, or the queue drifts a slot further each sale.
func in_queue() -> bool:
	return state == State.WALK_IN or state == State.WAIT


func set_queue_no(n: int) -> void:
	queue_no = n


## Everyone still in line keeps the slot their arrival order earns: when the
## front guest is served the rest step forward, and a newcomer takes the free
## slot instead of standing inside whoever is already there.
func _queue_step(delta: float) -> void:
	var sp := get_tree().get_first_node_in_group("spawner")
	if sp == null:
		return
	var ahead := 0
	for c in get_tree().get_nodes_in_group("customers"):
		if c != self and c.in_queue() and int(c.queue_no) < queue_no:
			ahead += 1
	var slot: Vector3 = sp.queue_start + sp.queue_step * ahead
	_walk_to(slot, GameData.tv("queue_walk_speed", 1.1), delta)


## Guests never stand inside each other: each one slides away from a neighbour
## closer than a body width. Seated guests stay put (they are on chairs).
func _avoid_crowding(delta: float) -> void:
	var gap := 0.5
	for c in get_tree().get_nodes_in_group("customers"):
		if c == self or c.is_seated():
			continue
		_push_away(c, gap, delta)
	# the guard is scenery without a collider: step around him like around a guest
	for c in get_tree().get_nodes_in_group("police_officers"):
		if c is Node3D:
			_push_away(c, gap, delta)


func _push_away(c: Node3D, gap: float, delta: float) -> void:
	var d := Vector2(global_position.x - c.global_position.x,
		global_position.z - c.global_position.z)
	var l := d.length()
	if l < gap and l > 0.001:
		var push := minf(gap - l, 2.0 * delta)
		global_position += Vector3(d.x / l, 0.0, d.y / l) * push


func _police_present() -> bool:
	return not get_tree().get_nodes_in_group("police_officers").is_empty()


## The room reads the same law in the hall: speech is hushed while it lasts.
func police_present() -> bool:
	return _police_present()


## Guards hurry the pint: sips and table talk run at this multiplier.
func _police_haste() -> float:
	return GameData.tv("police_haste", 2.0) if _police_present() else 1.0


## Guards walked in: an elf abandons the counter rather than be seen buying.
func _flee_police() -> void:
	_release_chair()
	state = State.LEAVE
	_say("Стража! Я лучше в другой раз.")
	GameState.say("%s испугался стражи и ушёл" % data.get("name", "Эльф"))


## A dwarf in the line slips out the door too rather than be written down.
func _leave_police() -> void:
	_release_chair()
	state = State.LEAVE
	_say("Стража… я лучше зайду в другой раз.")


## The sale path the register is supposed to call once a filled tankard changes
## hands: the dwarf takes it, looks for a free chair, sits, drinks it slowly and
## leaves the empty mug on the table for the player to collect.
func served_with_mug(good := true, poured := "") -> void:
	if state == State.LEAVE or state == State.DRINK:
		return
	Alibi.note_service(self)
	_mug_good = good
	chair = _claim_chair()
	if chair == null:
		GameState.say("%s: мест за столом нет — уносит кружку с собой" % data.get("name", "?"))
		_mug = null
		_leave_happy()
		return
	_put_mug_in_hand()
	_stand_up_pose()
	if _gnome != null:
		_gnome.hop()
	state = State.WALK_TO_TABLE
	_say(_line("order_delivered", "Благодарю, друг!"))
	_tip_if_regular(poured)


## What the register calls after a sale. Selling a drink now always means the
## dwarf takes it to a table, so this delegates to the seated path; the quality
## argument exists so the pour side can pass GameState.mug_is_good() when it
## starts caring about spoilage.
func served(good := true, poured := "") -> void:
	served_with_mug(good, poured)


## Fast service in the regular's own style: he leaves coins and remembers it.
func _tip_if_regular(poured: String) -> void:
	if not _regular:
		return
	var fast := patience_left / _patience_full >= GameData.sp("great_service_patience", 0.5)
	var fav_ok := _fav_style == "" or poured == _fav_style
	var tip := Regulars.on_served(data, fast, fav_ok)
	if tip <= 0:
		return
	GameState.add_money(tip)
	_say("Вот ещё %d монет — за расторопность и моё пиво." % tip)
	GameState.say("%s оставил %d монет чаевых" % [data.get("name", "Завсегдатай"), tip])


func _leave_happy() -> void:
	_release_chair()
	state = State.LEAVE
	_say(_line("order_delivered", "Спасибо, друг!"))


## The register sold this guest its potion: the flask goes into a pocket and the
## guest heads for the door (an elf never sits down in a dwarf tavern).
func served_with_potion() -> void:
	if state == State.LEAVE:
		return
	Alibi.note_service(self)
	_release_chair()
	state = State.LEAVE
	if not _story.is_empty():
		Story.complete(str(_story.get("id", "")))
		GameState.say(str(_story.get("done", "История получила продолжение.")))
		_say(_line(_story_group, "Благодарю. Дело сделано."))
	elif is_elf():
		_say(_line("elf_service_success", "Благодарю."))
	else:
		_say(_line("order_delivered", "Спасибо… и никому ни слова."))


func impatient() -> void:
	_release_chair()
	state = State.LEAVE
	if _regular:
		Regulars.on_offended(data)
	if not _story.is_empty():
		Story.missed(str(_story.get("id", "")))
		GameState.say("%s ушёл, не дождавшись заказа. История отложена." % guest_name())
		_say(_line(_story_group, "В другой раз."))
		return
	if is_elf():
		_say(_line("elf_service_failed", "Я пришёл за товаром, а не ждать."))
	else:
		_say(_line("service_failed", "Да всё, я ушёл!"))
	GameState.say("%s ушёл недовольный (ждал %s)" % [data.get("name", "?"), _wait_hint])


## The potion a story visitor names: his own if the bag has it, otherwise any
## potion in the bag (fallback), otherwise he still names his and waits.
func _story_order(picked: String) -> String:
	var want := str(_story.get("wants", ""))
	if want == "":
		return picked
	if GameState.has_item(want):
		return want
	if bool(_story.get("fallback", true)):
		return picked if picked != "" else want
	return want


func guest_name() -> String:
	return str(data.get("name", "?"))


func is_seated() -> bool:
	return state == State.SIT or state == State.DRINK


func _say(text: String) -> void:
	_speech.say(text)


## A corpus line for this trigger, or the short fallback once the pool runs dry.
func _line(group: String, fallback: String) -> String:
	return _speech.line(group, fallback)


func _say_chatter() -> void:
	_speech.chatter()


## The witness node remembered something: the discussion may need a new tier.
func on_memory_changed() -> void:
	if _speech != null:
		_speech.refresh_tier()


## Said out loud when this guest notices something while seated (the "!" mark
## alone is easy to miss).
func react_aloud() -> void:
	_speech.chatter()


func _claim_chair() -> Node3D:
	## Nearest free chair that belongs to a table; the queue line is the reference
	## point so a customer takes the closest seat instead of the far table.
	var best: Node3D = null
	var best_d := INF
	for c in get_tree().get_nodes_in_group("chairs"):
		if not c.is_free():
			continue
		var d := global_position.distance_to(c.global_position)
		if d < best_d:
			best_d = d
			best = c
	if best != null:
		best.claim(self)
	return best


func _release_chair() -> void:
	if chair != null:
		chair.release(self)
		chair = null


func flat_dist_to(p: Vector3) -> float:
	return Vector2(global_position.x - p.x, global_position.z - p.z).length()


## One guest has just vanished through the entrance: let the leaf fall back shut.
func _shut_door_soon() -> void:
	var dn := get_tree().get_first_node_in_group("entrance_door")
	if dn == null:
		return
	var t := get_tree().create_timer(1.0)
	t.timeout.connect(func() -> void:
		if is_instance_valid(dn) and dn.has_method("set_open"):
			dn.set_open(false))


func _put_mug_in_hand() -> void:
	if _mug != null:
		return
	var size: float = GameData.tv("mug_size", 0.14)
	_mug = MugVisual.build(self, size, _mug_good)
	if _gnome != null:
		# The rigid arms cannot bend, so the right one is parked in a "carry"
		# pose and the tankard sits in that hand instead of at the old T-pose
		# shoulder height.
		_gnome.hold_mug(true)
		_mug.position = Vector3(0.33, _gnome.height * 0.35, 0.22)
	else:
		_mug.position = Vector3(0.22, size * 0.5, 0.3)


func _sit_down() -> void:
	state = State.SIT
	_state_t = GameData.tv("savor_seconds", 1.4) / _police_haste()
	_release_walk_pose()
	# the walk stops within 15 cm of the chair; seating him from there left the
	# gnome perched on the edge/back of the stool, so he lands on its middle
	if chair != null:
		global_position = Vector3(chair.global_position.x, global_position.y,
			chair.global_position.z)
	_seat_top = chair.top_y
	rotation.y = atan2(chair.facing.x, chair.facing.z)
	if _gnome != null:
		_gnome.seat(_seat_top)
		_torso_h = _gnome.height
		_bubble.position = Vector3(BUBBLE_SIDE, _seat_top + _gnome.height + 0.5, 0.0)
		_witness.place(_seat_top + _gnome.height + 0.2)
		if _mug != null:
			_mug.position = Vector3(0.36, _seat_top - _gnome.height * 0.115, 0.16)
	else:
		var torso: float = GameData.tv("sit_torso", 0.74)
		_torso_h = torso
		var body: MeshInstance3D = $Body
		body.scale = Vector3(1.0, torso / 1.2, 1.0)
		body.position = Vector3(0.0, _seat_top + torso * 0.5, 0.0)
		_bubble.position = Vector3(BUBBLE_SIDE, _seat_top + torso + 0.62, 0.0)
		_witness.place(_seat_top + torso + 0.2)
		# folded legs: thighs forward onto the seat edge, shins down to the floor
		_thighs = _limb(0.5, 0.16, 0.42, Vector3(0.0, _seat_top + 0.1, 0.3))
		_shin_l = _limb(0.15, _seat_top, 0.15, Vector3(-0.16, _seat_top * 0.5, 0.48))
		_shin_r = _limb(0.15, _seat_top, 0.15, Vector3(0.16, _seat_top * 0.5, 0.48))
		if _mug != null:
			_mug.position = Vector3(0.24, _seat_top + torso * 0.62, 0.3)
	_say_chatter()


## Drinking is several visible sips, not one long hold: raise the tankard, tip it
## (further each time, as it gets lighter), gulp, lower it, talk, repeat. The
## foam surface drops with every gulp so the mug visibly empties.
func _start_drink() -> void:
	state = State.DRINK
	_sips_left = GameData.tv_i("drink_sips", 3)
	_grab_foam()
	if _mug == null:
		_finish_drink()
		return
	_mug.rotation = Vector3.ZERO
	if _mug_good:
		GameState.say("%s доволен пивом" % data.get("name", "?"))
	else:
		_say(_line("service_failed", "Скисшее!…"))
		GameState.say("%s кривится: пиво испорчено" % data.get("name", "?"))
	_next_sip()


func _next_sip() -> void:
	if _mug == null or _sips_left <= 0:
		_finish_drink()
		return
	var total := maxi(1, GameData.tv_i("drink_sips", 3))
	var done := total - _sips_left
	_sips_left -= 1
	var size: float = GameData.tv("mug_size", 0.14)
	var chest := Vector3(0.24, _seat_top + _torso_h * 0.62, 0.3)
	var mouth := Vector3(0.06, _seat_top + _torso_h + size * 0.7, 0.14)
	if _gnome != null:
		chest = Vector3(0.36, _seat_top - _gnome.height * 0.115, 0.16)
		mouth = Vector3(0.12, _seat_top + _gnome.height * 0.255, 0.28)
	var tilt := -deg_to_rad(62.0 + 9.0 * done)
	var haste := _police_haste()
	var raise: float = GameData.tv("sip_raise_seconds", 0.45) / haste
	var lower: float = GameData.tv("sip_lower_seconds", 0.4) / haste
	var tw := create_tween()
	_drink_tw = tw
	if _gnome != null:
		_gnome.sip_nod()
	tw.tween_property(_mug, "position", mouth, raise)
	tw.parallel().tween_property(_mug, "rotation:x", tilt, raise)
	tw.tween_callback(_gulp)
	tw.tween_interval(GameData.tv("drink_seconds", 1.0) / haste)
	tw.tween_property(_mug, "position", chest, lower)
	tw.parallel().tween_property(_mug, "rotation:x", 0.0, lower)
	tw.tween_callback(_say_chatter)
	tw.tween_interval(GameData.tv("chat_line_seconds", 2.6) / haste)
	tw.tween_callback(_next_sip)


func _grab_foam() -> void:
	_foam = null
	if _mug == null:
		return
	var n := _mug.get_node_or_null("Foam")
	if n is MeshInstance3D:
		_foam = n
		_foam_top = _foam.position.y


func _gulp() -> void:
	var left := float(_sips_left) / float(maxi(1, GameData.tv_i("drink_sips", 3)))
	if _foam != null:
		_foam.position.y = lerpf(_foam_top * 0.25, _foam_top, left)
		_foam.visible = left > 0.05
	if _gnome != null:
		_gnome.sip_nod()
		return
	var body: MeshInstance3D = $Body
	var base := _torso_h / 1.2
	var bob: float = GameData.tv("gulp_bob", 0.05)
	var tw := create_tween()
	tw.tween_property(body, "scale:y", base * (1.0 - bob), 0.12)
	tw.tween_property(body, "scale:y", base, 0.18)


func _finish_drink() -> void:
	_drink_tw = null
	if _gnome != null:
		_gnome.hold_mug(false)
	_leave_mug_on_table()
	_release_walk_pose()
	_stand_up_pose()
	_release_chair()
	state = State.LEAVE
	_say(_line("order_delivered", "Ещё по одной?"))


## The empty tankard becomes a real world prop: the player has to walk around and
## collect it, which is what feeds the mug tray.
func _leave_mug_on_table() -> void:
	if _mug != null:
		_mug.queue_free()
		_mug = null
	if chair == null:
		return
	var spot: Vector3 = chair.mug_spot()
	var res = load(DIRTY_MUG_SCENE)
	if res == null or not (res is PackedScene):
		return
	var mug := (res as PackedScene).instantiate()
	get_parent().add_child(mug)
	mug.global_position = spot


func _stand_up_pose() -> void:
	if _gnome != null:
		_gnome.stand()
		_bubble.position = Vector3(BUBBLE_SIDE, _gnome.height + 0.62, 0.0)
		_witness.place(_gnome.height + 0.25)
		return
	var body: MeshInstance3D = $Body
	body.scale = Vector3.ONE
	body.position = Vector3(0.0, 0.6, 0.0)
	_bubble.position = Vector3(BUBBLE_SIDE, 1.9, 0.0)
	_witness.place(1.45)


func _release_walk_pose() -> void:
	for n in [_thighs, _shin_l, _shin_r]:
		if n != null:
			n.queue_free()
	_thighs = null
	_shin_l = null
	_shin_r = null


func _limb(w: float, h: float, d: float, at: Vector3) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(w, h, d)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = _body_color.darkened(0.25)
	mat.roughness = 1.0
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = at
	add_child(mi)
	return mi


func _walk_to(point: Vector3, speed: float, delta: float) -> bool:
	var flat := Vector3(global_position.x, 0.0, global_position.z)
	# xz only: a chair lifted onto a raised floor would otherwise keep its seat
	# height as "remaining distance" and the guest would never arrive.
	var to := Vector3(point.x - flat.x, 0.0, point.z - flat.z)
	if to.length() < 0.15:
		return true
	# round the tables, never through them (the centre table above all) — but the
	# last step to a seat is straight: the detour keeps circling a chair that
	# sits on the rim of the table's avoidance circle and he never arrives
	var dir := Vector3.ZERO
	if to.length() < 0.9:
		dir = to.normalized()
	else:
		dir = TableAvoid.heading(get_tree(), flat, point)
		if dir == Vector3.ZERO:
			dir = to.normalized()
	_walking = true
	global_position = flat + dir * speed * delta
	rotation.y = atan2(dir.x, dir.z)
	return false


func _exit_tree() -> void:
	# a customer deleted mid-meal (scene change, cheat wipe) must not keep the seat
	if chair != null:
		chair.release(self)


## Elves whisper when the room is calm and get nervous once the guards already
## pay attention — the corpus has a group for each mood. Thresholds come from
## the tier table, so there is no second copy of the numbers.
func _elf_ask_group() -> String:
	var tiers: Array = GameData.suspicion.get("tiers", [])
	var tense_from := 60.0
	if tiers.size() >= 4:
		tense_from = float(tiers[3].get("from", tense_from))
	return "elf_investigation" if GameState.suspicion >= tense_from else "elf_secret_contact"


## A style the tavern can actually pour right now: a keg on the rack still holds
## servings. "" means nothing is on tap, so the guest just asks for beer.
func _tap_style() -> String:
	var styles: Array[String] = []
	for k in get_tree().get_nodes_in_group("kegs"):
		if int(k.get("servings_left")) > 0:
			var s := str(k.get("style"))
			if s != "" and not styles.has(s):
				styles.append(s)
	return styles.pick_random() if not styles.is_empty() else ""


func _product_name(id: String) -> String:
	return GameData.product_name(id)


func is_elf() -> bool:
	return str(data.get("race", "")) == "elf"


func wants_potion() -> bool:
	return GameData.recipe_by_id(order).get("type", "") == "potion"


## The potion a buyer asks for: one already in the bag if any fits, else one
## the player has learned, else the simplest the bench can make. `use` "" = any
## potion (elves), "drink" = one a dwarf can drink.
static func pick_potion(use: String) -> String:
	var fits := []
	for r in GameData.alchemy_recipes():
		if use == "" or str(r.get("use", "")) == use:
			fits.append(r)
	if fits.is_empty():
		return ""
	for pass_no in 2:
		var pool := []
		for r in fits:
			var id := str(r.get("id", ""))
			if (pass_no == 0 and GameState.has_item(id)) \
					or (pass_no == 1 and GameState.is_recipe_known(id)):
				pool.append(id)
		if not pool.is_empty():
			return pool.pick_random()
	var low := int(fits[0].get("tier", 1))
	var easy := fits.filter(func(r): return int(r.get("tier", 1)) == low)
	return str(easy.pick_random().get("id", ""))


# ---------- witness (behaviour lives in guest_witness.gd) ----------

## Called by Suspicion.report for every guest. Returns this witness's weight
## (how much of it reaches the police) or -1 when it saw/heard nothing.
func witness(event: String, at: Vector3, delta: float, sense := "see") -> float:
	return _witness.witness(event, at, delta, sense)


func hear_rumor(delta: float) -> void:
	_witness.hear_rumor(delta)


func can_perceive(at: Vector3, sense := "see") -> bool:
	return _witness.can_perceive(at, sense)


func show_alert(kind: String) -> void:
	_witness.show_alert(kind)


func alert_text() -> String:
	return _witness.alert_text()


## Where this guest's eyes are: standing height, or the seated torso.
func eye_position() -> Vector3:
	var h: float = GameData.sp("eye_height", 1.5)
	if is_seated():
		h = _seat_top + _torso_h * 0.9
		if _gnome != null:
			h = _seat_top + _gnome.height * 0.52
	return global_position + Vector3(0.0, h, 0.0)
