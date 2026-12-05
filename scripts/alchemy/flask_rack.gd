extends Interactable
## Стойка со склянками, как её нарисовал дизайнер: один тело и один хитбокс на
## всю полку. Склянки в наборе крошечные, поэтому отдельно целиться в каждую не
## приходится — игра льёт в ту, что ближе к точке, куда пришёлся луч.

var bench: Node = null
var host: Node3D = null   # сама стойка: её мешки и подсвечиваем


func bind(host_bench: Node, rack: Node3D) -> void:
	bench = host_bench
	host = rack


func _init() -> void:
	add_to_group("alchemy_flask")
	prompt_text = "Склянки"


func get_prompt() -> String:
	if bench == null or not is_instance_valid(bench):
		return prompt_text
	var free := int(bench.call("flask_free_count"))
	var full := int(bench.call("flask_full_count"))
	if not bool(bench.call("drain_ready")) and full > 0:
		return "Забрать зелье со стойки (E) — полных склянок: %d" % full
	if free <= 0:
		return "Склянки все заняты — забери зелье (E)"
	return "Слить в склянку (E) — свободно %d из %d" % [free, int(bench.call("flask_total"))]


func interact(player: Node) -> void:
	if bench == null or not is_instance_valid(bench):
		return
	var at := Vector3(INF, INF, INF)
	if player != null and is_instance_valid(player):
		at = player.get("_aim_point")
	bench.call("flask_use_near", at)


## Свет на стекле стойки, а не на пустом узле-коллайдере.
func set_highlight(v: bool) -> void:
	highlight(host if host != null else self, v)
