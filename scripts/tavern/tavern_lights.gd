extends Node3D
## Light for the hall: torches on the walls and a candle on every guest table.
## Torches sit at authored points along the hall walls (map units — the level
## world is the map ×0.75); a candle follows its table's measured plank top, so
## a table moved in the editor keeps its light. Flames breathe through Flicker.
## The kitchen shed and the cellar are lit by glowing mushroom clusters instead.

const Stage := preload("res://scripts/story/stage.gd")
const Flicker := preload("res://scripts/story/flicker.gd")
const PropFit := preload("res://scripts/prop_fit.gd")

const TORCH := "res://assets/models/fakel.glb"
const CANDLE := "res://assets/models/svecha.glb"
const MUSHROOM := "res://assets/models/gribilight.glb"
const SCALE := 0.75            # the World node's scale inside main.tscn
const TORCH_SIZE := 0.34       # world metres, flame head included
const TORCH_Y := 1.3           # map units: above a dwarf's head, below the eaves
const TORCH_OUT := 0.16        # map units the holder stands off the wall
const CANDLE_SIZE := 0.17

## Wall points in map space; yaw points into the room. fakel.glb is modelled
## with its holder arm along +x, not +z, so every torch gets an extra -90°.
## The east wall skips the auction board (z around -1.7) and the kitchen wall
## skips the rope racks (x around -0.5 world), so no flame lands on furniture.
const WALLS := [
	{"at": Vector3(-3.5, TORCH_Y, 1.6), "yaw": PI / 2.0},    # west wall
	{"at": Vector3(-3.5, TORCH_Y, -2.2), "yaw": PI / 2.0},
	{"at": Vector3(3.5, TORCH_Y, 1.6), "yaw": -PI / 2.0},    # east wall
	{"at": Vector3(3.5, TORCH_Y, -0.5), "yaw": -PI / 2.0},
	{"at": Vector3(-1.6, TORCH_Y, -4.44), "yaw": 0.0},       # kitchen wall
	{"at": Vector3(-2.9, TORCH_Y, -4.44), "yaw": 0.0},
	{"at": Vector3(-1.2, TORCH_Y, 3.5), "yaw": PI},          # front wall
	{"at": Vector3(3.0, TORCH_Y, 3.5), "yaw": PI},
]

## Mushroom lamps, already in WORLD metres (this node is not under the scaled
## World): "at" is the floor a cluster grows from, "c" the cap glow colour,
## "e" the light energy, "s" the footprint. Small clusters stand evenly along
## the walls so each room reads as lit by rows of little lamps.
## The kitchen shed floor is -0.645; the cellar steps fall 0.6 per metre west
## (floor y = -0.645 + (x + 3.3225) * 0.6) and the stone room floor is -1.461.
const MUSHROOMS := [
	# kitchen shed: west wall, stair foot, east wall
	{"at": Vector3(-2.38, -0.645, -4.1), "c": Color(0.45, 1.0, 0.35), "e": 1.25, "s": 0.34},
	{"at": Vector3(-2.38, -0.645, -6.3), "c": Color(0.25, 0.85, 1.0), "e": 1.25, "s": 0.32},
	{"at": Vector3(-2.38, -0.645, -7.9), "c": Color(0.8, 0.45, 1.0), "e": 1.25, "s": 0.34},
	{"at": Vector3(1.45, -0.645, -5.85), "c": Color(1.0, 0.8, 0.35), "e": 1.25, "s": 0.34},
	{"at": Vector3(2.38, -0.645, -6.7), "c": Color(1.0, 0.55, 0.2), "e": 1.25, "s": 0.34},
	{"at": Vector3(2.38, -0.645, -8.1), "c": Color(1.0, 0.45, 0.75), "e": 1.25, "s": 0.32},
	# cellar: steps then the stone room
	{"at": Vector3(-3.9, -0.98, -5.72), "c": Color(0.2, 1.0, 0.85), "e": 1.3, "s": 0.32},
	{"at": Vector3(-4.4, -1.28, -6.35), "c": Color(0.35, 0.55, 1.0), "e": 1.3, "s": 0.32},
	{"at": Vector3(-5.9, -1.461, -4.2), "c": Color(1.0, 0.35, 0.75), "e": 1.5, "s": 0.34},
	{"at": Vector3(-5.9, -1.461, -4.95), "c": Color(0.7, 0.4, 1.0), "e": 1.4, "s": 0.32},
	{"at": Vector3(-5.9, -1.461, -5.7), "c": Color(0.5, 1.0, 0.3), "e": 1.5, "s": 0.34},
]


func _ready() -> void:
	for w in WALLS:
		_torch(w.at as Vector3, float(w.yaw))
	for m in MUSHROOMS:
		_mushroom(m.at as Vector3, m.c as Color, float(m.e), float(m.s))
	# a table measures its plank top in its own _ready, so the candles wait one
	# frame for every table to finish fitting before they sit down on it
	_candles.call_deferred()


func _candles() -> void:
	for t in get_tree().get_nodes_in_group("tables"):
		_candle(t)


func _torch(at_map: Vector3, yaw: float) -> void:
	var out := Vector3(sin(yaw), 0.0, cos(yaw)) * TORCH_OUT + Vector3(0.0, 0.0, 0.0)
	var at: Vector3 = (at_map + out) * SCALE
	var holder := Stage.prop(self, TORCH, at, TORCH_SIZE)
	holder.rotation.y = yaw - PI / 2.0
	_light(at + Vector3(0.0, TORCH_SIZE * 1.05, 0.0), Color(1.0, 0.58, 0.25), 1.9, 3.6, true)


func _candle(table: Node) -> void:
	var pos := (table as Node3D).global_position
	var top: float = table.get("top_y") if table.get("top_y") != null else 0.56
	# the plank is offset from the table root, so centre on the model's own box
	var model := (table as Node3D).get_node_or_null("Model") as Node3D
	if model != null:
		var c := PropFit.aabb_of(model).get_center()
		pos = Vector3(c.x, pos.y, c.z)
	var at := Vector3(pos.x, top, pos.z)
	var holder := Stage.prop(self, CANDLE, at, CANDLE_SIZE)
	holder.rotation.y = randf() * TAU
	_light(at + Vector3(0.0, CANDLE_SIZE * 1.1, 0.0), Color(1.0, 0.66, 0.32), 0.42, 2.1, false)


func _light(at: Vector3, color: Color, energy: float, reach: float, shadows: bool) -> void:
	var l: OmniLight3D = Flicker.new()
	l.light_color = color
	l.light_energy = energy
	l.omni_range = reach
	l.omni_attenuation = 1.4
	l.shadow_enabled = shadows
	add_child(l)
	l.global_position = at


func _mushroom(at: Vector3, color: Color, energy: float, size: float) -> void:
	# sized by footprint: the cluster is twice as wide as it is tall, and the
	# cellar room is barely a metre wide
	var holder := Stage.prop(self, MUSHROOM, at, size, false)
	holder.rotation.y = randf() * TAU
	_tint(holder, color)
	_glow(at + Vector3(0.0, size * 0.75, 0.0), color, energy, 2.6)


## The GLB is one baked-texture cluster, so per-cluster colour must go through a
## duplicated material: caps keep their texture but pick up the hue and emit it.
func _tint(holder: Node3D, color: Color) -> void:
	for n in holder.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		var src := mi.get_active_material(0) as StandardMaterial3D
		if src == null:
			continue
		var m := src.duplicate() as StandardMaterial3D
		m.albedo_color = Color(1, 1, 1).lerp(color, 0.55)
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = 1.3
		mi.material_override = m


## A steady glow with a slow organic breath — no flicker, mushrooms are not fire.
func _glow(at: Vector3, color: Color, energy: float, reach: float) -> void:
	var l := OmniLight3D.new()
	l.light_color = color
	l.light_energy = energy
	l.omni_range = reach
	l.omni_attenuation = 1.1
	add_child(l)
	l.global_position = at
	var tw := l.create_tween()
	tw.set_loops()
	tw.tween_property(l, "light_energy", energy * 0.72, randf_range(1.4, 2.2))
	tw.tween_property(l, "light_energy", energy, randf_range(1.4, 2.2))
