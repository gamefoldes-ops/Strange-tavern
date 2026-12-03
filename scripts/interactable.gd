extends StaticBody3D
class_name Interactable
## Base for anything the player can activate with E (cauldron, register, barrel).
## Player raycasts forward, finds a node in group "interactable", calls interact().

@export var prompt_text := "Взаимодействовать (E)"


func _ready() -> void:
	add_to_group("interactable")


func get_prompt() -> String:
	return prompt_text


func interact(_player: Node) -> void:
	pass
