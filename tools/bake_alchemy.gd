extends Node
## One-shot baker: runs the bench's own code build once, then writes the result
## into scenes/alchemy/alchemy_table.tscn so the station becomes an editable
## scene instead of something assembled at runtime.
## Run: Godot --headless --path . res://tools/bake_alchemy.tscn

const TABLE_SCENE := "res://scenes/alchemy/alchemy_table.tscn"


func _ready() -> void:
	await get_tree().physics_frame
	var bench: Node = load(TABLE_SCENE).instantiate()
	add_child(bench)
	for i in 4:
		await get_tree().physics_frame
	var hg := bench.get_node_or_null("Hourglass")
	if hg != null:
		hg.glass = hg.get_node_or_null("Glass")
		var body := hg.get_node_or_null("Glass/Sand")
		if body != null:
			for c in body.find_children("*", "MeshInstance3D", true, false):
				hg.sand = c as MeshInstance3D
				break
	bench.authored_in_scene = true
	bench.pot_root = bench.get_node_or_null("Pot")
	bench.pot_liquid = bench.get_node_or_null("Pot/Liquid")
	bench.pot_rope = bench.get_node_or_null("Rope")
	bench.pot_steam = bench.get_node_or_null("Steam")
	bench.fire_flames = bench.get_node_or_null("Flames")
	bench.fire_glow = bench.get_node_or_null("Glow")
	bench.hourglass_node = hg
	bench.flask_root = bench.get_node_or_null("Flasks")
	bench.props_root = bench.get_node_or_null("Props")
	own(bench, bench)
	var ps := PackedScene.new()
	var err := ps.pack(bench)
	print("pack: ", err)
	if err == OK:
		err = ResourceSaver.save(ps, TABLE_SCENE)
		print("save: ", err)
	var nodes := 0
	for c in bench.get_children():
		nodes += 1
	print("bench children: ", nodes)
	bench.queue_free()
	get_tree().quit(0 if err == OK else 1)


## Nodes without an owner cannot be edited in the parent scene.
func own(node: Node, root: Node) -> void:
	for c in node.get_children():
		c.owner = root
		own(c, root)
