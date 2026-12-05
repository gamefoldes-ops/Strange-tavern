extends Node
## Compiles every script in the project without starting the game, so a
## concurrent edit can be checked without running a whole test suite.
##   Godot --headless --quit-after 60 --path . res://tests/compile_check.tscn
## Prints one COMPILE line per broken file and "COMPILE CHECK: ok" otherwise.

const ROOTS := ["res://scripts", "res://tests"]


func _ready() -> void:
	var bad := 0
	var total := 0
	for root in ROOTS:
		for path in _gd_files(root):
			total += 1
			if ResourceLoader.exists(path) and load(path) == null:
				bad += 1
				print("COMPILE FAIL %s" % path)
	print("COMPILE CHECK: %s (%d scripts)" % ["ok" if bad == 0 else "%d broken" % bad, total])
	get_tree().quit(1 if bad > 0 else 0)


func _gd_files(dir: String) -> Array:
	var out := []
	var d := DirAccess.open(dir)
	if d == null:
		return out
	d.list_dir_begin()
	var f := d.get_next()
	while f != "":
		var p := dir.path_join(f)
		if d.current_is_dir():
			out.append_array(_gd_files(p))
		elif f.ends_with(".gd"):
			out.append(p)
		f = d.get_next()
	d.list_dir_end()
	return out
