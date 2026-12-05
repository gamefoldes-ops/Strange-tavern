extends Node
## Gnome bodies: every FBX loads, its atlas binds with NEAREST filtering, the
## feet land on the origin at the requested height; dwarves get a gnome while
## elves keep the placeholder block.

const GnomeActor := preload("res://scripts/tavern/gnome_actor.gd")
const EXPECT_CHECKS := 36

const EXPECT_TEX := {
	"gnom3": "gnom3.png",
	"gnom4": "gnom44.png",
	"gnom6": "ATLL.png",
	"police": "altgnom_Police.png",
}

var _checks := 0
var _fails := 0


func _ready() -> void:
	await get_tree().process_frame
	for id in EXPECT_TEX:
		var a: GnomeActor = GnomeActor.new()
		add_child(a)
		_ok(a.build(id, 1.3), "%s builds" % id)
		var mi := _first_mesh(a)
		_ok(mi != null, "%s has a mesh" % id)
		var mat: Variant = null
		if mi != null:
			mat = mi.material_override
		_ok(mat is StandardMaterial3D, "%s material override" % id)
		if mat is StandardMaterial3D:
			var bm := mat as StandardMaterial3D
			_ok(bm.albedo_texture != null and bm.albedo_texture.resource_path.ends_with(EXPECT_TEX[id]),
				"%s texture" % id)
			_ok(bm.texture_filter == BaseMaterial3D.TEXTURE_FILTER_NEAREST, "%s nearest filter" % id)
		var box := a._local_aabb(a)
		_ok(absf(box.position.y) < 0.02, "%s feet on floor" % id)
		_ok(absf(box.size.y - 1.3) < 0.03, "%s scaled to 1.3 m" % id)
		a.set_walking(true)
		for i in 5:
			a.animate(0.1)
		_ok(absf(a._wrap.rotation.z) > 0.001, "%s gait sways" % id)
		a.queue_free()

	var ps: PackedScene = load("res://scenes/customer.tscn")
	var dwarf: Node3D = ps.instantiate()
	add_child(dwarf)
	dwarf.setup({"id": "bruno", "name": "Бруно", "race": "dwarf", "model": "gnom3",
		"wants": "beer", "pay": 2, "patience": 40}, Vector3(4, 0, 0), Vector3(8, 0, 8))
	_ok(dwarf.get_node("Body").visible == false, "dwarf cube hidden")
	_ok(dwarf.has_node("Gnome"), "dwarf carries a gnome")
	dwarf.queue_free()

	var elf: Node3D = ps.instantiate()
	add_child(elf)
	elf.setup({"id": "elf_merchant", "name": "Эльф", "race": "elf", "wants": "potion",
		"patience": 40}, Vector3(4, 0, 0), Vector3(8, 0, 8))
	_ok(elf.get_node("Body").visible == true, "elf keeps the block")
	_ok(not elf.has_node("Gnome"), "elf has no gnome")
	elf.queue_free()

	_finish()


func _first_mesh(n: Node) -> MeshInstance3D:
	for c in n.find_children("*", "MeshInstance3D", true, false):
		return c as MeshInstance3D
	return null


func _ok(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		return
	_fails += 1
	print("FAIL: ", what)


func _finish() -> void:
	print("GNOME TESTS: %d/%d passed" % [_checks - _fails, _checks])
	if _checks != EXPECT_CHECKS:
		print("COUNT MISMATCH: expected %d, ran %d" % [EXPECT_CHECKS, _checks])
	get_tree().quit()
