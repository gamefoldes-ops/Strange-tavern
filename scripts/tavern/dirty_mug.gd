extends Interactable
## The tankard a finished customer leaves on the table. After a few seconds it
## files itself back to the mug tray, so the player never has to collect; it can
## still be picked up by hand before then. Reuses the same krushka visual.

const MugVisual := preload("res://scripts/tavern/mug_visual.gd")

var _holder: Node3D
var _taken := false
var _return_t := -1.0
var _returning := false


func _init() -> void:
	add_to_group("dirty_mugs")
	prompt_text = "Взять кружку (E)"


func _ready() -> void:
	super._ready()
	var size: float = GameData.tv("mug_size", 0.14)
	_holder = MugVisual.build(self, size)
	_holder.position = Vector3(0, size * 0.5, 0)
	var shape := BoxShape3D.new()
	shape.size = Vector3(size * 1.8, size * 1.8, size * 1.8)
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position = Vector3(0, size * 0.7, 0)
	add_child(col)
	var wait: float = GameData.tv("mug_return_seconds", 4.0)
	if wait > 0.0:
		_return_t = wait


func _process(delta: float) -> void:
	if _taken or _returning or _return_t < 0.0:
		return
	_return_t -= delta
	if _return_t <= 0.0:
		_fly_back()


func _fly_back() -> void:
	var tray: Node3D = get_tree().get_first_node_in_group("mug_tray") as Node3D
	if tray == null or not tray.has_method("return_mug"):
		_return_t = -1.0
		return
	_returning = true
	var tw := create_tween()
	tw.tween_property(self, "global_position", tray.global_position + Vector3(0, 1.15, 0), 0.7)
	tw.tween_callback(_arrive)


func _arrive() -> void:
	if _taken:
		return
	var tray = get_tree().get_first_node_in_group("mug_tray")
	if tray != null and tray.return_mug():
		queue_free()
	else:
		_returning = false
		_return_t = -1.0


func get_prompt() -> String:
	if GameState.carry != "":
		return "Руки заняты (%s)" % GameState.carry_label()
	return "Взять кружку (E)"


func interact(_player: Node) -> void:
	if _taken:
		return
	if GameState.carry != "":
		GameState.say("Руки заняты: %s. Освободи (G)." % GameState.carry_label())
		return
	_taken = true
	GameState.set_carry("dirty_mug")
	GameState.say("Кружка в руках. Отнеси на поднос.")
	queue_free()
