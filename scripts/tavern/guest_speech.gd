extends Node
## What a guest says: corpus lines picked by the suspicion tier, thanks and anger
## at the counter. A child of Customer so the speech rules can be read and tested
## without the movement code.

const DialogueBook := preload("res://scripts/tavern/dialogue_book.gd")

var host: Node3D
var bubble: Label3D
## Corpus ids already spoken this visit — a guest never repeats a line.
var used: Array = []
var tier_group := ""


func setup(h: Node3D, l: Label3D) -> void:
	host = h
	bubble = l
	GameState.suspicion_changed.connect(_on_suspicion)


## The window shows the name on its own line, then what was said.
func say(text: String) -> void:
	bubble.text = "%s\n%s" % [host.guest_name(), text]
	bubble.visible = true


## A line from the corpus for this trigger, or the fallback when the pool is
## exhausted.
func line(group: String, fallback: String) -> String:
	var t := DialogueBook.pick(group, used)
	return t if not t.is_empty() else fallback


## What a seated guest discusses depends on the town's attention: joy about the
## beer, then rumors, then accusations. His own memory counts as much as the
## meter — a guest who saw something will not play innocent at a calm counter.
## While a guard stands in the hall the room goes quiet: no chatter at all.
func chatter() -> void:
	if host.has_method("police_present") and host.police_present():
		bubble.visible = false
		return
	tier_group = DialogueBook.chatter_group(memory())
	var t := DialogueBook.pick(tier_group, used)
	if not t.is_empty():
		say(t)


## Re-pick only when the tier actually changed, so a line is not cut off
## mid-read while the meter crawls.
func refresh_tier() -> void:
	if DialogueBook.chatter_group(memory()) != tier_group:
		chatter()


func memory() -> float:
	return maxf(GameState.suspicion, float(host.personal_suspicion))


func _on_suspicion(_value: float) -> void:
	if host.is_seated():
		refresh_tier()