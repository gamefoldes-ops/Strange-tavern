extends RefCounted
## Menu volume knobs. The Music/Sfx buses are created at runtime when the
## project has no bus layout yet, so the sliders work before the sound lane
## ships any music. Values persist in user://settings.cfg.

const CFG := "user://settings.cfg"
const BUSES := {"music": "Music", "sfx": "Sfx"}
const DEFAULT := 0.8


static func ensure_buses() -> void:
	for key in BUSES:
		var bus_name: String = BUSES[key]
		if AudioServer.get_bus_index(bus_name) < 0:
			AudioServer.add_bus()
			AudioServer.set_bus_name(AudioServer.bus_count - 1, bus_name)


static func get_volume(key: String) -> float:
	var cf := ConfigFile.new()
	if cf.load(CFG) == OK:
		return clampf(float(cf.get_value("audio", key, DEFAULT)), 0.0, 1.0)
	return DEFAULT


## Global sound switch: mutes BOTH buses, whatever the sliders say; saved so the
## menus (start + pause) all show the same icon on the next launch.
static func is_muted() -> bool:
	var cf := ConfigFile.new()
	if cf.load(CFG) == OK:
		return bool(cf.get_value("audio", "muted", false))
	return false


static func set_muted(m: bool) -> void:
	ensure_buses()
	for key in BUSES:
		var idx := AudioServer.get_bus_index(str(BUSES[key]))
		AudioServer.set_bus_mute(idx, m)
	var cf := ConfigFile.new()
	cf.load(CFG)
	cf.set_value("audio", "muted", m)
	cf.save(CFG)


static func set_volume(key: String, v: float) -> void:
	ensure_buses()
	v = clampf(v, 0.0, 1.0)
	var idx := AudioServer.get_bus_index(str(BUSES[key]))
	AudioServer.set_bus_mute(idx, v <= 0.001)
	AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(v, 0.001)))
	var cf := ConfigFile.new()
	cf.load(CFG)
	cf.set_value("audio", key, v)
	cf.save(CFG)


static func apply_saved() -> void:
	for key in BUSES:
		set_volume(key, get_volume(key))
	set_muted(is_muted())
