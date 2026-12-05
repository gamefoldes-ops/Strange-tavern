extends Node
## Watches the alchemy bench from the outside and voices it. Reads only the
## public debug_state() contract plus soft get() probes, so the alchemy lane
## can keep rewriting its internals without breaking (or even knowing about)
## the sound lane. Attached at runtime by the Sfx autoload; never saved into
## alchemy_table.tscn.
## One-shots fire at the PRESS, not at the end of the animation: the busy signal
## catches drain starts, carry_changed catches handfuls, and the hourglass
## flip counter catches H. The water pour is voiced by the bench itself.
## Loops are state-based and polled.

var _bench: Node = null
var _prev := {}
var _primed := false
var _fire_loop: AudioStreamPlayer3D = null
var _boil_loop: AudioStreamPlayer3D = null
var _carry_prev := ""
var _last_ing := ""
var _flips_prev := 0


func _ready() -> void:
	_bench = get_parent()
	_carry_prev = GameState.carry
	GameState.carry_changed.connect(_on_carry)
	GameState.busy_changed.connect(_on_busy)


func _process(_delta: float) -> void:
	if _bench == null or not _bench.has_method("debug_state"):
		return
	var s: Dictionary = _bench.debug_state()
	var hg: Node = _bench.get("_hg") as Node
	var flips := int(hg.get("flips")) if hg != null and hg.get("flips") != null else 0
	if not _primed:
		_primed = true
		_prev = s
		_flips_prev = flips
		_sync_loops(s)
		return
	if bool(s.get("fire", false)) and not bool(_prev.get("fire", false)):
		Sfx.play("ignite", _fire_pos())
	# the water pour is voiced by the bench itself (_pour_water calls Sfx.play
	# at the press, bucket-only contract since 2026-12-05) — no watcher pour here
	if bool(_prev.get("water", false)) and not bool(s.get("water", false)) \
			and (_prev.get("combo", []) as Array).is_empty():
		Sfx.play("drain", _pot_pos(), _pot_node())
	if bool(s.get("stewed", false)) and not bool(_prev.get("stewed", false)):
		Sfx.play("evaporate", _pot_pos(), _pot_node())
	# an ingredient dropped into a BOILING pot hisses at once
	var combo_now := (s.get("combo", []) as Array).size()
	var combo_prev := (_prev.get("combo", []) as Array).size()
	if combo_now > combo_prev and bool(s.get("fire", false)) \
			and bool(s.get("down", false)) and bool(s.get("water", false)):
		Sfx.play("evaporate", _pot_pos(), _pot_node())
	if flips > _flips_prev:
		var hg3 := hg as Node3D
		Sfx.play("shelf", hg3.global_position if hg3 != null else _pot_pos())
	_flips_prev = flips
	_sync_loops(s)
	_prev = s


## The moment an action commits (GameState.busy rises) the pot is still dry or
## the stream just started — that is when the noise belongs. Only react when the
## player is actually working THIS bench, and never mistake the mortar's grind
## or the pot's lift for a pour.
func _on_busy(is_busy: bool) -> void:
	if not is_busy or _bench == null or not _bench.has_method("debug_state"):
		return
	var player: Node = null
	for p in get_tree().get_nodes_in_group("player"):
		player = p
		break
	if player != null:
		var focus: Node = player.get("_focus") as Node
		if focus == null or not (focus == _bench or _bench.is_ancestor_of(focus)):
			return
	for m in get_tree().get_nodes_in_group("alchemy_mortar"):
		if _bench.is_ancestor_of(m) and bool(m.get("_grinding")):
			return
	var raw: Variant = _bench.get("_pour_idx")
	if raw != null and int(raw) >= 0:
		Sfx.play("drain", _pot_pos(), _pot_node())


func _is_boiling(s: Dictionary) -> bool:
	return bool(s.get("fire", false)) and bool(s.get("down", false)) \
		and bool(s.get("water", false))


func _sync_loops(s: Dictionary) -> void:
	var fire := bool(s.get("fire", false))
	if fire and (_fire_loop == null or not is_instance_valid(_fire_loop)):
		_fire_loop = Sfx.start_loop("fire", _fire_node())
	elif not fire and _fire_loop != null:
		Sfx.stop_loop(_fire_loop)
		_fire_loop = null
	var boiling := _is_boiling(s)
	if boiling and (_boil_loop == null or not is_instance_valid(_boil_loop)):
		_boil_loop = Sfx.start_loop("boiling", _pot_node())
	elif not boiling and _boil_loop != null:
		Sfx.stop_loop(_boil_loop)
		_boil_loop = null


## A handful left the hands: dry ingredients rattle into the pot or the mortar,
## the ant venom is a liquid and pours. Picking a handful up is the shelf sound.
func _on_carry(kind: String, style: String) -> void:
	if kind == "ing" and _carry_prev != "ing":
		_last_ing = style
		Sfx.play("take_dry", _player_pos())
	elif kind != "ing" and _carry_prev == "ing":
		Sfx.play("pour" if _last_ing == "venom" else "dump", _player_pos())
	_carry_prev = kind


func _pot_node() -> Node3D:
	var pot: Node3D = _bench.get("_pot") as Node3D
	return pot if pot != null else _bench as Node3D


func _pot_pos() -> Vector3:
	return _pot_node().global_position


func _fire_node() -> Node3D:
	var pit := _bench.find_child("FirePit", true, false) as Node3D
	return pit if pit != null else _bench as Node3D


func _fire_pos() -> Vector3:
	return _fire_node().global_position


func _player_pos() -> Vector3:
	for p in get_tree().get_nodes_in_group("player"):
		if p is Node3D:
			return (p as Node3D).global_position
	return _pot_pos()