extends Node
## The guest as a witness (data/suspicion.json): sight inside a cone with a clear
## line, hearing in a radius, and a memory of what was seen (host.personal_suspicion)
## shown over the head: ? noticed, ! saw something illegal, !! goes to the police,
## … gossips to the hall, ◉ (undercover) keeps watching you. A child of Customer,
## so the movement FSM stays readable.

const Suspicion := preload("res://scripts/tavern/suspicion.gd")
const TextBackdrop := preload("res://scripts/ui/text_backdrop.gd")
## The mark sits over the head, on the side away from the speech.
const ALERT_PIXEL := 0.0011   # fixed_size: screen-relative, like the speech
const ALERT_GLYPH := {"question": "?", "alarm": "!", "report": "!!", "talk": "…", "eye": "◉"}
const ALERT_COLOR := {
	"question": Color(1.0, 0.9, 0.45), "alarm": Color(1.0, 0.45, 0.35),
	"report": Color(1.0, 0.3, 0.25), "talk": Color(0.95, 0.95, 0.95), "eye": Color(0.6, 0.85, 1.0),
}

var host: Node3D
var _alert: Label3D
var _alert_tw: Tween
var _alert_kind := ""
var _forget_t := 0.0
var _gossip_t := -1.0
var _gossip_delta := 0.0


func setup(h: Node3D) -> void:
	host = h


func _ready() -> void:
	_alert = Label3D.new()
	_alert.name = "Alert"
	_alert.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_alert.font_size = 40
	_alert.outline_size = 10
	_alert.outline_modulate = Color(0, 0, 0, 0.7)
	_alert.pixel_size = ALERT_PIXEL
	_alert.fixed_size = true
	_alert.visibility_range_end = GameData.tv("bubble_max_distance", 14.0)
	_alert.visible = false
	# hangs on the guest, like the speech bubble: the old layered rewrite kept
	# it under this node and the witness suites walk the guest's direct children
	host.add_child(_alert)
	TextBackdrop.attach(host, _alert)
	place(1.45)


## Called by Suspicion.report for every guest. Returns this witness's weight
## (how much of it reaches the police) or -1 when it saw/heard nothing.
func witness(_event: String, at: Vector3, delta: float, sense := "see") -> float:
	if host.is_elf() or not can_perceive(at, sense):
		return -1.0
	var t := Suspicion.witness_type(host.witness_type)
	if Suspicion.rng.randf() >= float(t.get("notice", 0.5)):
		return -1.0
	remember(delta, t)
	var kind := "alarm" if delta >= GameData.sp("alarm_from", 15.0) else "question"
	if bool(t.get("reports", false)):
		kind = "report"
	show_alert(kind)
	if bool(t.get("spreads", false)):
		_gossip_t = GameData.sp("gossip_delay", 2.0)
		_gossip_delta = delta * GameData.sp("gossip_share", 0.5)
	# the mark alone is easy to miss: a seated guest sometimes says it out loud
	if host.is_seated() and randf() < GameData.tv("speak_on_witness", 0.5):
		host.react_aloud()
	return float(t.get("weight", 1.0))


## Sight: inside view_distance, inside the view cone, nothing solid in between.
## Hearing: inside hear_distance, any direction, through anything.
func can_perceive(at: Vector3, sense := "see") -> bool:
	var eye: Vector3 = host.eye_position()
	var flat := Vector3(at.x - eye.x, 0.0, at.z - eye.z)
	if sense == "hear":
		return flat.length() <= GameData.sp("hear_distance", 4.5)
	if flat.length() > GameData.sp("view_distance", 9.0):
		return false
	var fwd: Vector3 = host.global_transform.basis.z
	fwd.y = 0.0
	if flat.length() > 0.3 and fwd.length() > 0.01:
		var half := GameData.sp("view_angle_deg", 120.0) * 0.5
		if rad_to_deg(fwd.normalized().angle_to(flat.normalized())) > half:
			return false
	return _clear_line(eye, at)


## Another guest's gossip: remembered, half as strong, without the original sight.
func hear_rumor(delta: float) -> void:
	if host.is_elf():
		return
	remember(delta, Suspicion.witness_type(host.witness_type))
	show_alert("question")


func remember(delta: float, t: Dictionary) -> void:
	host.personal_suspicion = clampf(host.personal_suspicion + delta, 0.0, 100.0)
	if t.has("forget_seconds"):
		_forget_t = float(t["forget_seconds"])
	host.on_memory_changed()


func tick(dt: float) -> void:
	if _forget_t > 0.0:
		_forget_t -= dt
		if _forget_t <= 0.0:
			host.personal_suspicion = 0.0   # the drunk forgets
			host.on_memory_changed()
			if _alert_kind == "eye":
				_hide_alert()
	if _gossip_t >= 0.0:
		_gossip_t -= dt
		if _gossip_t < 0.0:
			_spread_gossip()


## Pop the mark in (the window grows with the text), hold, shrink away. The
## undercover policeman keeps an eye open afterwards while he remembers.
func show_alert(kind: String) -> void:
	if _alert == null:
		return
	if _alert_tw != null and _alert_tw.is_valid():
		_alert_tw.kill()
	_alert_kind = kind
	_alert.text = ALERT_GLYPH.get(kind, "?")
	_alert.modulate = ALERT_COLOR.get(kind, Color.WHITE)
	_alert.visible = true
	if kind == "eye":
		_alert.pixel_size = ALERT_PIXEL * 0.8
		return
	_alert.pixel_size = ALERT_PIXEL * 0.1
	var tw := create_tween()
	_alert_tw = tw
	tw.tween_property(_alert, "pixel_size", ALERT_PIXEL * 1.35, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(_alert, "pixel_size", ALERT_PIXEL, 0.1)
	tw.tween_interval(GameData.sp("indicator_seconds", 3.0))
	tw.tween_property(_alert, "pixel_size", ALERT_PIXEL * 0.1, 0.18)
	tw.tween_callback(_after_alert)


func alert_text() -> String:
	return _alert.text if _alert != null and _alert.visible else ""


func place(y: float) -> void:
	if _alert != null:
		_alert.position = Vector3(-0.18, y, 0.0)


func _after_alert() -> void:
	if bool(Suspicion.witness_type(host.witness_type).get("watches", false)) \
			and host.personal_suspicion > 0.0:
		show_alert("eye")
	else:
		_hide_alert()


func _hide_alert() -> void:
	_alert_kind = ""
	if _alert != null:
		_alert.visible = false


func _clear_line(from: Vector3, to: Vector3) -> bool:
	if not host.is_inside_tree():
		return true
	var space := host.get_world_3d().direct_space_state
	if space == null:
		return true
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to))
	# hitting the thing itself (the bench, the player's body) still counts as seen
	return hit.is_empty() or (hit["position"] as Vector3).distance_to(to) < 1.0


func _spread_gossip() -> void:
	show_alert("talk")
	var r := GameData.sp("gossip_radius", 7.0)
	for c in get_tree().get_nodes_in_group("customers"):
		if c != host and c.has_method("hear_rumor") \
				and c.global_position.distance_to(host.global_position) <= r:
			c.hear_rumor(_gossip_delta)