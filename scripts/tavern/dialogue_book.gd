extends RefCounted
## What a guest says, picked out of data/tavern_dialogues.json (600 lines).
## The file's integration_note is a contract: a line may only be spoken when its
## trigger maps to state the game actually has. Implemented today are a served
## order (joy/thanks), a failed one (anger), the suspicion value (rumor /
## accusation), the elf potion trade (arrival, order, thanks, anger) plus the
## elves' secret contact (calm room) and nervous variant (guards already
## watching), a guard's visit: why he came (plain check or a search), his
## question, the alibi check when the bag holds flasks, how it ended, and the
## scheduled story visitors: the heir's envoy, the incubator keeper, the auction
## decoder and the trade broker (data/story_guests.json).
## The investigation groups (search, evidence) stay silent until those systems
## exist, and lines tagged with a secret word (heir, auction, incubator,
## alibi…) are skipped — except inside a story visitor's own group, where the
## tagged words are the very thing he came to discuss.

const PATH := "res://data/tavern_dialogues.json"
## The only triggers the game can gate on today, each with the speaker whose
## lines it takes.
const LIVE_GROUPS := {
	"order_success": "tavern", "order_delivered": "tavern", "service_failed": "tavern",
	"suspicion_rising": "tavern", "suspicion_high": "tavern",
	"elf_arrival": "elf", "potion_order": "elf",
	"elf_service_success": "elf", "elf_service_failed": "elf",
	"elf_secret_contact": "elf", "elf_investigation": "elf",
	"police_arrival": "police", "police_question": "police", "police_resolution": "police",
	"police_search": "police", "alibi_check": "police",
	"heir_quest": "elf", "incubator_quest": "elf",
	"decode_auction_quest": "elf", "trade_negotiation": "elf",
}
## These groups belong to a story visitor who knows his own secret words.
const STORY_GROUPS := ["heir_quest", "incubator_quest", "decode_auction_quest", "trade_negotiation"]

static var _pools: Dictionary = {}


static func pool(group: String) -> Array:
	_load()
	return _pools.get(group, [])


## The tier a seated guest chats from: pleased with the beer, then rumors, then
## open accusations. Thresholds are data/suspicion.json `tiers` — the one place
## the town's attention is defined — not a second copy in tavern.json.
static func chatter_group(suspicion: float) -> String:
	var tiers: Array = GameData.suspicion.get("tiers", [])
	var rumor_from := 20.0
	var alarm_from := 40.0
	if tiers.size() >= 3:
		rumor_from = float(tiers[1].get("from", rumor_from))
		alarm_from = float(tiers[2].get("from", alarm_from))
	if suspicion >= alarm_from:
		return "suspicion_high"
	if suspicion >= rumor_from:
		return "suspicion_rising"
	return "order_success"


## One line this guest has not said yet; "" when the pool runs dry. `used` is
## appended to, so each customer keeps its own memory across sips.
static func pick(group: String, used: Array) -> String:
	var fresh: Array = []
	for l in pool(group):
		if not used.has(l["id"]):
			fresh.append(l)
	if fresh.is_empty():
		return ""
	var line: Dictionary = fresh[randi() % fresh.size()]
	used.append(line["id"])
	return line["text"]


static func _load() -> void:
	if not _pools.is_empty():
		return
	var f := FileAccess.open(PATH, FileAccess.READ)
	if f == null:
		return
	var parsed = JSON.parse_string(f.get_as_text())
	if not (parsed is Dictionary):
		return
	for l in parsed.get("dialogues", []):
		if not (l is Dictionary):
			continue
		var g: String = l.get("trigger_group", "")
		if not LIVE_GROUPS.has(g) or l.get("speaker", "") != LIVE_GROUPS[g]:
			continue
		if not (l.get("secret_word_tags", []) as Array).is_empty() and not STORY_GROUPS.has(g):
			continue
		if not _pools.has(g):
			_pools[g] = []
		_pools[g].append({"id": l.get("id", ""), "text": l.get("text", "")})