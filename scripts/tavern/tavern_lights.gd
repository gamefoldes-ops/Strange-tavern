extends Node3D
## Light for the hall: torches on the walls and a candle on every guest table.
## Torches sit at authored points along the hall walls (map units — the level
## world is the map ×0.75); a candle follows its table's measured plank top, so
## a table moved in the editor keeps its light. Flames breathe through Flicker.

const Stage := preload("res://scripts/story/stage.gd")
const Flicker := preload("res://scripts/story/flicker.gd")
const PropFit := preload("res://scripts/prop_fit.gd")

const TORCH := "res://assets/models/fakel.glb"
const CANDLE := "res://assets/models/svecha.glb"
const SCALE := 0.75            # the World node's scale inside main.tscn
const TORCH_SIZE := 0.34       # world metres, flame head included
const TORCH_Y := 1.3           # map units: above a dwarf's head, below the eaves
const TORCH_OUT := 0.16        # map units the holder stands off the wall
const CANDLE_SIZE := 0.17

## Wall points in map space; yaw turns the model's front (+z) into the room.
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


func _ready() -> void:
	for w in WALLS:
		_torch(w.at as Vector3, float(w.yaw))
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
	holder.rotation.y = yaw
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
