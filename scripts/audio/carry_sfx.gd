extends Node
## Voices whatever the hands pick up / put down, for every lane except the
## alchemy handfuls (the alchemy watcher owns "ing"). Tools clink, wet things
## slosh, dry things rattle. Runs off GameState.carry_changed only.

const TOOLS := ["ladle", "wood", "bucket", "rod"]
const WET := ["water", "wort", "beer_mug", "keg"]
const DRY := ["malt", "yeast"]

var _prev := ""


func _ready() -> void:
	_prev = GameState.carry
	GameState.carry_changed.connect(_on_carry)


func _on_carry(kind: String, _style: String) -> void:
	var prev := _prev
	_prev = kind
	if kind == "ing" or prev == "ing":
		return
	if kind != "" and kind != prev:
		if prev == "" or (prev == "bucket" and kind == "water"):
			if kind in TOOLS:
				Sfx.play("tool_up", _at())
			elif kind in WET:
				Sfx.play("take_wet", _at())
			elif kind in DRY:
				Sfx.play("take_dry", _at())
		return
	if kind == "" and prev != "":
		match prev:
			"ladle", "bucket", "rod":
				Sfx.play("tool_down", _at())
			"wood", "yeast":
				Sfx.play("dump", _at())
			"keg":
				Sfx.play("shelf_wet", _at())
			"beer_mug":
				Sfx.play("mug_table", _at())


func _at() -> Vector3:
	for p in get_tree().get_nodes_in_group("player"):
		if p is Node3D:
			return (p as Node3D).global_position
	return Vector3.ZERO