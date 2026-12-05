extends Interactable
## Хитбокс самого котла. Стол — одна большая коробка-подставка, поэтому без этой
## коллизии нельзя было попасть прицелом именно в котёл: фокус всегда доставался
## столу. Узел вешается внутрь узла котла (следом за ним на цепочке вниз и вверх)
## и только пересказывает столу то, что умеет сам стол.

var bench: Node = null
var model: Node3D = null   # что подсвечивать, когда прицел на котле
var mask_glow := false     # подсвечивать только то, что накрывает его коробка


func bind(host: Node, pot: Node3D) -> void:
	bench = host
	model = pot


func _init() -> void:
	add_to_group("alchemy_pot")
	prompt_text = "Котёл"
	highlight_enabled = false  # a whole cauldron fogged by the wash reads as a bug


func get_prompt() -> String:
	if bench == null or not is_instance_valid(bench):
		return prompt_text
	return str(bench.get_prompt())


func interact(player: Node) -> void:
	if bench != null and is_instance_valid(bench):
		bench.interact(player)


func key_action(keycode: int) -> bool:
	if bench == null or not is_instance_valid(bench):
		return false
	return bool(bench.key_action(keycode))


## Свет не на пустом узле-коллайдере, а на модели котла, которую он обнимает.
## Коробка, нарисованная в сцене, решает, что именно белеет: цепи и прочая
## свисающая оснастка остаются тёмными.
func set_highlight(v: bool) -> void:
	if not highlight_enabled and v:
		return
	highlight(model if model != null else self, v, _hit_box() if mask_glow else AABB())


func _hit_box() -> AABB:
	for c in get_children():
		if c is CollisionShape3D:
			var cs := c as CollisionShape3D
			if cs.shape is BoxShape3D:
				var t: Transform3D = cs.global_transform
				return t * AABB(-cs.shape.size * 0.5, cs.shape.size)
	return AABB()
