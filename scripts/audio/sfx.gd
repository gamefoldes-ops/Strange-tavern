extends Node
## Sound lane autoload. Owns every audio asset and player; gameplay lanes never
## instantiate AudioStreamPlayers themselves. One-shots are positional and free
## themselves when done; loops are parented to the node that makes the noise so
## they follow it (a pot lowered onto the fire carries its boiling sound).
## Music is non-positional on the "Music" bus, sfx on the "Sfx" bus — the start
## menu sliders drive those buses through AudioServer.
## Volumes live in data/sounds.json, nothing is tuned in code.

const DIR := "res://assets/sounds/"
const MUSIC_DIR := "res://assets/music/"
const AlchemyWatcher := preload("res://scripts/audio/alchemy_sfx.gd")
const BeerWatcher := preload("res://scripts/audio/beer_sfx.gd")
const PlayerWatcher := preload("res://scripts/audio/player_sfx.gd")
const GuestsWatcher := preload("res://scripts/audio/guests_sfx.gd")
const CarryWatcher := preload("res://scripts/audio/carry_sfx.gd")

var _streams := {}
var _cfg := {}
var _scan_t := 0.0
var _music: AudioStreamPlayer = null
var _music_id := ""


func _ready() -> void:
	_cfg = _load_cfg()
	for id in _cfg.get("sounds", {}).keys():
		var path := DIR + str(id) + ".mp3"
		if ResourceLoader.exists(path):
			_streams[id] = load(path)
	var carry := CarryWatcher.new()
	carry.name = "CarrySfx"
	add_child(carry)
	var guests := GuestsWatcher.new()
	guests.name = "GuestsSfx"
	add_child(guests)


func _load_cfg() -> Dictionary:
	var f := FileAccess.open("res://data/sounds.json", FileAccess.READ)
	if f == null:
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	return parsed if parsed is Dictionary else {}


func _process(delta: float) -> void:
	_scan_t += delta
	if _scan_t < 0.25:
		return
	_scan_t = 0.0
	_attach("alchemy_table", AlchemyWatcher, "AlchemySfx")
	_attach("beer_kettle", BeerWatcher, "BeerSfx")
	_attach("player", PlayerWatcher, "PlayerSfx")
	# in-game music starts by itself once the level is up, unless the menu (or
	# anyone else) already asked for a track
	var cs := get_tree().current_scene
	if cs != null and str(cs.name) == "Main" and _music_id == "":
		play_music("ingame")


func _attach(group: String, script: Script, node_name: String) -> void:
	for host in get_tree().get_nodes_in_group(group):
		if host.get_node_or_null(node_name) != null:
			continue
		var w := Node.new()
		w.set_script(script)
		w.name = node_name
		host.add_child(w)


func volume_db(id: String) -> float:
	var per: Dictionary = _cfg.get("sounds", {}).get(id, {})
	return float(per.get("volume_db", -3.0)) + float(_cfg.get("master_db", 0.0))


## One positional shot at a world point. `parent` keeps it attached to a moving
## source instead of the point in space where the action started.
func play(id: String, at: Vector3, parent: Node3D = null) -> void:
	var stream: AudioStream = _streams.get(id)
	if stream == null:
		return
	var p := _make_player(id, stream)
	var host := parent if parent != null else get_tree().current_scene
	if host == null:
		host = self
	host.add_child(p)
	p.global_position = at
	var jitter := float(_cfg.get("pitch_jitter", 0.06))
	p.pitch_scale = randf_range(1.0 - jitter, 1.0 + jitter)
	p.finished.connect(p.queue_free)
	p.play()


## A looping sound hung on `host`. Returns the player so the caller can stop it.
func start_loop(id: String, host: Node3D) -> AudioStreamPlayer3D:
	var stream: AudioStream = _streams.get(id)
	if stream == null or host == null:
		return null
	var copy := stream.duplicate() as AudioStreamMP3
	if copy != null:
		copy.loop = true
		stream = copy
	var p := _make_player(id, stream)
	host.add_child(p)
	var target := volume_db(id)
	p.volume_db = -40.0
	p.play()
	var tw := p.create_tween()
	tw.tween_property(p, "volume_db", target, float(_cfg.get("loop_fade", 0.4)))
	return p


func stop_loop(p: AudioStreamPlayer3D) -> void:
	if p == null or not is_instance_valid(p):
		return
	var tw := p.create_tween()
	tw.tween_property(p, "volume_db", -40.0, float(_cfg.get("loop_fade", 0.4)))
	tw.tween_callback(p.queue_free)


## Music on the Music bus: "ingame" / "menu" (assets/music/<id>.mp3). Fades the
## previous track out and the new one in. play_music("") stops everything.
func play_music(id: String) -> void:
	if id == _music_id:
		return
	_music_id = id
	var fade := float(_cfg.get("music_fade", 0.8))
	if _music != null and is_instance_valid(_music):
		var old := _music
		var tw := old.create_tween()
		tw.tween_property(old, "volume_db", -40.0, fade)
		tw.tween_callback(old.queue_free)
		_music = null
	if id == "":
		return
	var path := MUSIC_DIR + id + ".mp3"
	if not ResourceLoader.exists(path):
		return
	var stream := (load(path) as AudioStream).duplicate() as AudioStreamMP3
	if stream != null:
		stream.loop = true
	var p := AudioStreamPlayer.new()
	p.name = "Music_" + id
	p.bus = &"Music"
	p.stream = stream
	# music lives over a paused tree: the start menu can overlay a frozen run
	# (Esc → Выйти), and a pausable player would stick at the fade-in floor
	p.process_mode = Node.PROCESS_MODE_ALWAYS
	var target := float(_cfg.get("music_db", -8.0))
	p.volume_db = -40.0
	add_child(p)
	p.play()
	var tw2 := p.create_tween()
	tw2.tween_property(p, "volume_db", target, fade)
	_music = p


func _make_player(id: String, stream: AudioStream) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.name = "Sfx_" + id
	p.bus = &"Sfx"
	p.stream = stream
	p.volume_db = volume_db(id)
	p.unit_size = float(_cfg.get("unit_size", 2.5))
	p.max_distance = float(_cfg.get("max_distance", 14.0))
	return p