extends Interactable
## Часы на столе. Навёл прицел — E переворачивает их так же, как H с клавиатуры;
## остальные клавиши стола проходят насквозь, чтобы прицел на часах не отнимал
## у рук привычные R/F/H. Коллизию можно нарисовать в сцене — она переносится
## как есть; без неё коробка строится по самой модели часов.

var bench: Node = null
var model: Node3D = null


func bind(host: Node, hg: Node3D) -> void:
	bench = host
	model = hg


func _init() -> void:
	add_to_group("alchemy_hourglass")
	prompt_text = "Часы"


func get_prompt() -> String:
	if model != null and is_instance_valid(model) and bool(model.get("running")):
		return "Часы идут…"
	return "Перевернуть часы (E)"


func interact(_player: Node) -> void:
	key_action(KEY_H)


func key_action(keycode: int) -> bool:
	if bench == null or not is_instance_valid(bench):
		return false
	var ok := bool(bench.key_action(keycode))
	if model != null and is_instance_valid(model) and bool(model.get("running")):
		highlight(model, false)
	return ok


## Свет на самих часах, а не на пустом теле-коллайдере. Пока песок идёт,
## переворачивать нечего — и белая заливка с прицела снимается.
func set_highlight(v: bool) -> void:
	if v and model != null and is_instance_valid(model) and bool(model.get("running")):
		return
	highlight(model if model != null else self, v)
