extends Interactable
## The cauldron in the basement. Interact opens the brewing modal.

@onready var cauldron_mesh: MeshInstance3D = $CauldronBody


func _init() -> void:
	prompt_text = "Варить (E)"


func interact(_player: Node) -> void:
	if get_tree().paused:
		return
	var ui := preload("res://scenes/brewing_ui.tscn").instantiate()
	ui.closed.connect(func(): _pulse())
	get_tree().root.add_child(ui)


func _pulse() -> void:
	if cauldron_mesh:
		var tw := create_tween()
		tw.tween_property(cauldron_mesh, "rotation:y", cauldron_mesh.rotation.y + TAU, 0.5)
