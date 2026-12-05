extends Interactable
## In-world beer kettle — no GUI, no timing minigame. Models come from
## assets/models: kotel2.glb (pot), kotel_lid.glb (removable lid), koster.glb
## (fire pit under the pot), kostyor.glb (flame sprite stand), mernaia_loshka.glb
## (the paddle you stir with). Fixed script phases:
##   1 MALT sack + 3 WATER buckets (the bucket itself must be IN HANDS — you
##     take it off the well's hook, and it stays with you after every pour)
##   -> STIR with the paddle (stir_strokes presses) -> light the FIRE with WOOD
##   BOILING1 (~30s) -> FOAM (~10s: skim it with the черпак or the batch is ruined)
##   -> BOILING2 (~30s) -> scoop 3 WORT buckets into that same bucket -> barrel.
##   L toggles the lid.
## Steps REQUIRE the matching item in hand (no silent inventory fallback).
## Firewood and the skimming ladle are diegetic props (wood_pile / tool_shelf):
## their rules only switch on once such a prop actually stands in the level, so
## the kettle still works in a scene where the artist has not placed them yet.

enum S { IDLE, HAS_MALT, STIR, MASHED, BOILING1, FOAM, BOILING2, DRAIN }

const TARGET_H := 0.75
const FIRE_GAP := 0.14      # pot sits this high on the campfire
## The wort surface spans almost the whole bore of the pot. It used to be a 0.23
## coin floating at mid-height, which read as a sticker hovering in the kettle.
const LIQ_R := 0.34         # liquid surface radius as a fraction of pot width
const LIQ_SUNK := 0.09      # a full pot's surface sits this far under the rim
const RING_D := 1.2         # fire pit diameter under the pot, metres
const RING_SINK := 0.3      # how deep the pot drops into the pit
## The paddle is sized off the pot (~0.6 of its width, clamped): the station
## kettle is a metre-across, so a fixed length was either a toothpick or a mast.
const LADLE_MODEL := "res://assets/models/mernaia_loshka.glb"
const WOOD_MODEL := "res://assets/models/drova.glb"
# Fuel defaults: used until beer_process.json carries the keys (that file belongs
# to the keg pass right now, so nothing is written into it from here).
const FUEL_START := 40.0    # seconds one lighting buys you
const FUEL_PER_LOG := 50.0  # seconds per thrown log
## After the fire dies the delivered log ring stays in the pit, re-textured to
## these glowing coals (the whole FireRing swaps its wood albedo, no extra mesh).
const COAL_TEX := "res://assets/models/coal.png"

const C_MASH := Color(0.42, 0.36, 0.26)
const C_WORT := Color(0.75, 0.55, 0.18)
const C_WATER := Color(0.32, 0.46, 0.58)
const C_FOAM := Color(0.93, 0.9, 0.78)

const TUNE_FILE := "user://kettle_tune.cfg"
const DialogStyle := preload("res://scripts/ui/dialog_style.gd")

var state: int = S.IDLE
var boil_t := 0.0
var _brew_style := "lager"
var _malt_added := false
var _water_added := 0
var _need_water := 3
var _batches_left := 0
var _t := 0.0
var _lid_on := true
var _fit_factor := 1.0
var _stir_left := 0
var _stir_anim := 0.0
var _stir_angle := 0.0
var _batch_good := true
var _skim_left := 0        # skim strokes still needed before the foam is off
var _swing_kind := ""      # "stir" | "skim" while _stir_anim runs
var _lit := false          # is there fire under the pot right now
var _fuel := 0.0           # seconds of burning left on the pile
var _logs := 0             # how many bundles this batch has eaten
var _fill_frac := 0.0      # 0..1 of the pot's liquid level
var _fill_goal := 0.0      # where the pour is taking it
var _fill_col := C_WORT

var _pot: Node3D
var _lid: Node3D
var _campfire: Node3D
var _ring: Node3D
var _wood_pile: Node3D     # logs under the pot: how many show = how long it burns
var _ladle: Node3D
var _ladle_pivot: Node3D
## Code-made paddle: it only exists while a stroke runs, so the kettle itself
## stays untouched between stirs (a scene-authored Ladle keeps its rim lean).
var _ladle_built := false
var _liquid: MeshInstance3D
var _liq_basis := Basis.IDENTITY   # his whole turn/shear/scale: only X/Z are fitted
var _liq_k := 1.0            # taper fit: how much the disc is squeezed at this depth
var _liq_spin := 0.0         # the mash swirls while the paddle circles
var _bore_r := 0.3           # authored disc radius, metres
var _foam: MeshInstance3D
var liquid_placed := false   # authored "Liquid" disc: his size/spot, code moves y
var foam_placed := false     # authored "Foam" cap: his x/z/tilt, y rides the surface
var _liq_full_y := 0.0       # authored liquid height at a full pot
var _foam_basis := Basis.IDENTITY
## The foam sheet is mirrored left-right every foam_flip_seconds while it sits on
## the wort, so a static textured disc reads as a living, shifting head.
@export var foam_flip_seconds := 0.5
var _foam_k := 1.0       # skim shrink (1 = full, 0.45 = almost gone)
var _foam_flip := 1.0    # +1 / -1: which way the sheet is currently mirrored
var _foam_flip_t := 0.0
## Inner radius of the pot wall at the floor and at the full level, measured off
## kotel2.glb. The disc is squeezed to these so it never pokes through the taper.
@export var liquid_floor_r := 0.235
## Tuned live with U; these are the shipped values.
@export var liquid_full_r := 0.314
## Thickness multiplier of the authored liquid disc (1 = as imported). Live knob
## in the kettle tuner: aim at the pot, press U.
@export var liquid_thickness_k := 0.99
## Fuel at or below this many seconds lets you throw another bundle straight on
## the burning pile, extending the timer instead of waiting for it to go out.
@export var feed_threshold := 10.0
## One stroke lasts this long and the next is refused until it finishes, so five
## strokes are five deliberate movements instead of one held-down key.
@export var stir_seconds := 1.15
@export var skim_seconds := 0.8
## The fire catches first: for this long only the flames and the glow are alive,
## then the wort starts to bubble and steam. Ignition is a moment, not a switch.
@export var ignite_seconds := 1.2
var _fire: OmniLight3D
var _steam: CPUParticles3D
var _puff: CPUParticles3D
var _pour: CPUParticles3D
var _malt: CPUParticles3D
var _boil: CPUParticles3D
var _flame: CPUParticles3D
var _pot_mat: StandardMaterial3D
var _base_y := FIRE_GAP
var _rim_y := 0.6
var _coal_mat: StandardMaterial3D  # wood material of the ring with the coal albedo
var _ring_meshes: Array[MeshInstance3D] = []
var _coals_on := false      # the ring currently shows the coal texture
var _had_fire := false      # this batch has burned at least once: coals stay until reset
var _heat := 0.0
var _ignite := 0.0         # seconds of "catching fire" left before the wort bubbles
var _pot_h := TARGET_H
var _pot_w := TARGET_H
var hand_placed := false   # he set the pot's transform himself: the viewport wins
var _lid_thick := 0.06
var _lid_off := Vector3.ZERO


func _init() -> void:
	add_to_group("beer_kettle")
	highlight_enabled = false  # big furniture: only small props flash


func _ready() -> void:
	super._ready()
	_need_water = int(GameData.bp("water_per_kettle", 3.0))
	_fit_ring()
	_fit_pot()
	_fit_lid()
	_fit_fire()
	_build_visuals()
	_build_firewood()
	_fit_ladle()
	_apply_lid()
	_load_tune()


func get_prompt() -> String:
	match state:
		S.IDLE, S.HAS_MALT:
			return _charge_prompt()
		S.STIR:
			if _stir_anim > 0.0:
				return "Мешаю…"
			if _wants_ladle() and GameState.carry != "ladle":
				return "Мешать надо черпаком — возьми со стойки (E)"
			return "Мешай черпаком  %d/%d (E)" % [
				int(GameData.bp("stir_strokes", 5.0)) - _stir_left, int(GameData.bp("stir_strokes", 5.0))]
		S.MASHED:
			if _wants_wood():
				return "Развести огонь: подкинь дров (E, нужны в руках)"
			return "Развести под котлом огонь (E)"
		S.BOILING1:
			if not _lit:
				return _dry_prompt()
			return "Кипятится… %d с, потом пойдёт пена  ·  дров на %d с%s" % [
				ceili(GameData.bp("boil1_seconds", 30.0) - boil_t), ceili(_fuel), _fuel_hint()]
		S.FOAM:
			if not _lit:
				return _dry_prompt()
			if _wants_ladle() and GameState.carry != "ladle":
				return "Пена! Нужен черпак (стойка рядом) — %d с" % ceili(
					GameData.bp("foam_seconds", 10.0) - boil_t)
			return "Пена идёт! Снимай ещё %d× (E), осталось %d с" % [_skim_left,
				ceili(GameData.bp("foam_seconds", 10.0) - boil_t)]
		S.BOILING2:
			if not _lit:
				return _dry_prompt()
			if boil_t < GameData.bp("boil2_seconds", 30.0):
				return "Докипает… %d с  ·  дров на %d с%s" % [
					ceili(GameData.bp("boil2_seconds", 30.0) - boil_t), ceili(_fuel), _fuel_hint()]
			return "Готово — зачерпни ведро сусла (пустое ведро в руках) (E)"
		S.DRAIN:
			return "Зачерпнуть ведро сусла (E)  ·  осталось %d  ·  нужно пустое ведро" % _batches_left
		_:
			return ""


func _dry_prompt() -> String:
	return "Огонь погас! Подкинь дров (E, в руках должны быть дрова)"


## Under the threshold the fire can be topped up mid-boil: the timer extends
## instead of forcing the player to wait for the flames to die first.
func _fuel_hint() -> String:
	if _wants_wood() and _fuel <= feed_threshold:
		return "  ·  МАЛО ДРОВ — подкинь (E)"
	return ""


## Always-on status for the HUD. The boil timer, the fuel left and the foam
## countdown used to live only in the aim prompt, so a batch could spoil while
## the player was looking somewhere else.
func brew_status() -> String:
	match state:
		S.IDLE:
			# an untouched pot is not news: leave the panel to the route hint
			if _water_added <= 0 and not _malt_added:
				return ""
			return "Котёл: вода %d/%d · солод %s" % [
				_water_added, _need_water, "есть" if _malt_added else "нет"]
		S.HAS_MALT:
			return "Котёл: вода %d/%d · солод %s" % [
				_water_added, _need_water, "есть" if _malt_added else "нет"]
		S.STIR:
			var need := int(GameData.bp("stir_strokes", 5.0))
			return "Котёл: мешай %d/%d" % [need - _stir_left, need]
		S.MASHED:
			return "Котёл: затор вымешан — разведи огонь"
		S.BOILING1, S.BOILING2:
			if not _lit:
				return "Котёл: ОГОНЬ ПОГАС — подкинь дров"
			var first := state == S.BOILING1
			var total := GameData.bp("boil1_seconds", 30.0) if first else GameData.bp("boil2_seconds", 30.0)
			var s := "Котёл: %s %d с" % ["кипятится" if first else "докипает", ceili(total - boil_t)]
			if _wants_wood():
				s += " · дров на %d с" % ceili(_fuel)
				if _fuel <= feed_threshold:
					s += " — МАЛО ДРОВ"
			return s
		S.FOAM:
			if not _lit:
				return "Котёл: ОГОНЬ ПОГАС — подкинь дров"
			return "Котёл: ПЕНА! снимай черпаком %d× · %d с" % [
				_skim_left, ceili(GameData.bp("foam_seconds", 10.0) - boil_t)]
		S.DRAIN:
			return "Котёл: сусло готово — зачерпни пустым ведром (%d)" % _batches_left
	return ""


## Charging reads the hands, not the stage: malt and water go in ANY order, and
## the pot only asks for one sack and `water_per_kettle` buckets before the stir.
func _charge_prompt() -> String:
	var have := "вода %d/%d" % [_water_added, _need_water]
	if not _malt_added:
		have += "  ·  солода нет"
	match GameState.carry:
		"malt":
			if _malt_added:
				return "Солод уже всыпан — налей воду  ·  %s" % have
			return "Насыпать солод (E)  ·  %s" % have
		"water":
			if _water_added >= _need_water and not _malt_added:
				return "Воды хватает — всыпь солод  ·  %s" % have
			return "Налить воду (E)  ·  %s" % have
		"bucket":
			return "Ведро пустое — набери воды в колодце  ·  %s" % have
	return "Котлу нужно: 1 мешок солода + %d ведра воды, в любом порядке  ·  %s" % [
		_need_water, have]


## Both diegetic rules are opt-in by prop: with no wood pile in the level the
## fire never dies, with no tool shelf the pot's own paddle skims the foam.
func _wants_wood() -> bool:
	return get_tree().get_first_node_in_group("wood_pile") != null


func _wants_ladle() -> bool:
	return get_tree().get_first_node_in_group("tool_shelf") != null


## How many черпаком strokes one head of foam takes. One by default so the kettle
## still reads as a single timely action; raise "foam_skim_hits" in
## data/beer_process.json to make skimming a small flurry.
func _skim_need() -> int:
	return maxi(1, int(GameData.bp("foam_skim_hits", 1.0)))


func interact(player: Node) -> void:
	match state:
		S.IDLE, S.HAS_MALT:
			_charge(player)
		S.STIR:
			_stir()
		S.MASHED:
			_light_fire()
		S.FOAM:
			if not _lit or (GameState.carry == "wood" and _fuel <= feed_threshold):
				_feed_fire()
			else:
				_skim()
		S.DRAIN:
			_take_bucket()
		_:
			# BOILING1 / BOILING2: a dying fire is worth interrupting for, so the
			# bundle lands while there are still embers and the timer extends
			if not _lit or _fuel <= feed_threshold:
				_feed_fire()
			else:
				GameState.say("Подожди, идёт кипение.")


# ---------- steps ----------

## The hands animate too, when there is a player to animate: tests drive the pot
## with null, so every pose is optional and never required for the state machine.
func _pose(player: Node, method: String, secs: float) -> void:
	if player != null and player.has_method(method):
		player.call(method, secs)

## One E on the idle pot: whatever is in the hands goes in, and the pot never
## scolds you for bringing the water first.
func _charge(player: Node) -> void:
	match GameState.carry:
		"malt":
			_dump_malt(player)
		"water":
			if _water_added >= _need_water and not _malt_added:
				GameState.say("Воды уже %d/%d — всыпь солод." % [_water_added, _need_water])
				return
			_pour_water(player)
		"bucket":
			GameState.say("Ведро пустое — набери воды в колодце.")
		"":
			GameState.say("Котлу нужно: 1 мешок солода и %d ведра воды — порядок любой." % _need_water)
		_:
			GameState.say("В руках не солод и не вода (положи: G).")


func _dump_malt(player: Node) -> void:
	if _malt_added:
		GameState.say("Солод уже всыпан — неси воду.")
		return
	var style: String = GameState.carry_style
	GameState.clear_carry()
	if style != "":
		_brew_style = style
	_malt_added = true
	state = S.HAS_MALT
	_refresh_charge_fill()
	_malt.restart()
	_pose(player, "dump_pose", 1.0)
	if _water_added >= _need_water:
		_start_stir()
		return
	GameState.say("Солод засыпан (%s). Осталось воды: %d." % [
		GameData.product_name(_brew_style), _need_water - _water_added])


func _pour_water(player: Node) -> void:
	if GameState.carry == "bucket":
		GameState.say("Ведро пустое — набери воды в колодце.")
		return
	GameState.set_carry("bucket")
	_water_added += 1
	state = S.HAS_MALT
	_refresh_charge_fill()
	_pour.restart()
	_pose(player, "pour_pose", GameData.bp("fill_seconds", 1.2))
	if _water_added >= _need_water and _malt_added:
		_start_stir()
	elif _water_added >= _need_water:
		GameState.say("Вода %d/%d. Осталось всыпать солод." % [_need_water, _need_water])
	else:
		GameState.say("Вода %d/%d. Пустое ведро — с ним и ходи." % [_water_added, _need_water])


## The surface shows water alone as plain blue water and turns to mash once the
## malt is in. The pot narrows toward the floor, so the old 0.12 charge mark let
## the disc's rim poke through the wall. The charge surface is now a per-stage
## height in metres above the disc's lowest spot (base + 0.04): malt alone, then
## one and two water buckets; the last bucket is the full level from the SIZE
## page. All three are tuned on the FILL page of the U tuner.
const FILL_MIN := 0.12
const FILL_MIN_LIFT := 0.1

var charge_h := [0.0, 0.0, 0.0]
## The three charge levels (malt alone, 1 and 2 buckets) as tuned live on the
## FILL page of the U tuner for this pot.
const CHARGE_H := [0.2769, 0.2649, 0.4529]


func _default_charge_h() -> Array:
	return CHARGE_H.duplicate()


func _fill_span() -> float:
	var full := _liq_full_y if liquid_placed else _rim_y - LIQ_SUNK
	return maxf(0.001, full - (_base_y + 0.04))


## Stage 0 = malt alone (no water), 1..2 = after that many buckets, last = full.
func _charge_frac() -> float:
	if _water_added <= 0:
		if not _malt_added:
			return 0.0
		return clampf(charge_h[0] / _fill_span(), 0.0, 1.0)
	if _water_added >= _need_water:
		return 1.0
	return clampf(charge_h[mini(_water_added, charge_h.size() - 1)] / _fill_span(), 0.0, 1.0)


func _refresh_charge_fill() -> void:
	var col := water_color
	if _malt_added:
		col = C_MASH.lerp(C_WORT, 0.2)
	_set_fill(_charge_frac(), col, true)


func _start_stir() -> void:
	state = S.STIR
	_stir_left = maxi(1, int(GameData.bp("stir_strokes", 5.0)))
	GameState.say("Всё залито. Мешай черпаком, пока затор не станет однородным.")


## One circular stroke of the paddle; the last one finishes the mash. With a tool
## rack in the room the черпак is the only paddle — bare hands and a bucket are
## refused, so the strokes are a real action with a real tool in them.
func _stir() -> void:
	if _stir_anim > 0.0:
		return
	if _wants_ladle():
		if GameState.carry != "ladle":
			GameState.say("Мешают черпаком — возьми его со стойки (E).")
			return
	elif GameState.carry != "" and GameState.carry != "bucket":
		GameState.say("Освободи руки, чтобы помешать (G).")
		return
	_stir_left -= 1
	_stir_anim = stir_seconds
	_swing_kind = "stir"
	_stir_angle = 0.0
	_dip_ladle()
	_pour.restart()
	if _stir_left <= 0:
		state = S.MASHED
		GameState.say("Затор вымешан — разводи огонь.")
	else:
		GameState.say("Мешаю… осталось %d." % _stir_left)


## A swing belongs to the phase that started it: never let a half-finished stir
## or skim block the first stroke of the next phase.
func _end_swing() -> void:
	_stir_anim = 0.0
	_swing_kind = ""
	if _ladle_pivot != null:
		_ladle_pivot.rotation.x = 0.0
	_park_ladle()


func _light_fire() -> void:
	_end_swing()
	if _wants_wood() and GameState.carry != "wood":
		GameState.say("Костёр разводят дровами — возьми охапку с поленницы.")
		return
	if not _wants_wood() and GameState.carry != "":
		GameState.say("Освободи руки, чтобы развести огонь.")
		return
	_lit = true
	_logs = 1
	_ignite = ignite_seconds
	_fuel = GameData.bp("fuel_start", FUEL_START) if _wants_wood() else 9999.0
	boil_t = 0.0
	_heat = 0.0
	_had_fire = true
	if _wants_wood():
		GameState.clear_carry()
		_toss_log()
		GameState.say("Дрова под котлом. Кипячение ~%d с, потом пена. Следи за огнём." % int(
			GameData.bp("boil1_seconds", 30.0)))
	else:
		GameState.say("Огонь! Кипятится ~%d с, потом пойдёт пена." % int(
			GameData.bp("boil1_seconds", 30.0)))
	state = S.BOILING1


## Throw another bundle on the embers: the boil only runs while there is fire.
func _feed_fire() -> void:
	if not _wants_wood():
		GameState.say("Подожди, идёт кипение.")
		return
	if GameState.carry != "wood":
		GameState.say("Нужны дрова в руках — возьми охапку с поленницы.")
		return
	GameState.clear_carry()
	_logs += 1
	_fuel += GameData.bp("fuel_per_log", FUEL_PER_LOG)
	if not _lit:
		_ignite = ignite_seconds   # relighting a dead fire catches again
	_lit = true
	_had_fire = true
	_toss_log()
	GameState.say("Подкинул дров — огня ещё на %d с (всего охапок: %d)." % [
		ceili(_fuel), _logs])


## Skimming is an action, not a timer: you have to be looking at the pot (that is
## what E aims at), hold the черпак, and land `foam_skim_hits` strokes before the
## foam runs over the rim. Every stroke dips the ladle and shrinks the ring.
func _skim() -> void:
	if _stir_anim > 0.0:
		return
	if _wants_ladle() and GameState.carry != "ladle":
		GameState.say("Пену снимают черпаком — возьми его со стойки (E).")
		return
	_skim_left -= 1
	_stir_anim = skim_seconds
	_swing_kind = "skim"
	_dip_ladle()
	_puff.restart()
	var done := float(_skim_need() - _skim_left) / float(_skim_need())
	_foam_k = lerpf(1.0, 0.45, done)
	_pose_foam()
	if _skim_left <= 0:
		_finish_skim(true)
	else:
		GameState.say("Снимаю пену… осталось %d." % _skim_left)


func _finish_skim(manual: bool) -> void:
	state = S.BOILING2
	boil_t = 0.0
	_skim_left = 0
	_foam.visible = false
	_reset_foam_pose()
	_puff.restart()
	_batch_good = manual
	if manual:
		GameState.say("Пена снята. Ещё немного покипит — потом сливай.")
	else:
		GameState.say("Пена убежала через край! Сусло испорчено, пиво выйдет плохим.")


## His foam sheet's authored basis plus two things the code owns: the skim
## shrink and the left-right mirror that flips on a timer.
func _pose_foam() -> void:
	if _foam == null:
		return
	_foam.transform.basis = _foam_basis * Basis.from_scale(
		Vector3(_foam_k * _foam_flip * foam_spread, foam_thick, _foam_k * foam_spread))


func _reset_foam_pose() -> void:
	_foam_k = 1.0
	_foam_flip = 1.0
	_foam_flip_t = 0.0
	_pose_foam()


## The wort goes into the bucket you brought, so the same bucket rides back and
## forth between the well, this pot and the cask all run long.
func _take_bucket() -> void:
	if GameState.carry == "":
		GameState.say("Сусло черпают в ведро — возьми пустое с крюка колодца.")
		return
	if GameState.carry != "bucket":
		GameState.say("В руках не пустое ведро (положи: G).")
		return
	var q: float = GameData.bp("wort_quality_good", 0.9) if _batch_good \
		else GameData.bp("wort_quality_bad", 0.4)
	GameState.set_carry("wort", _brew_style, q)
	_batches_left -= 1
	_pour.restart()
	var total := maxi(1, int(GameData.bp("buckets_per_kettle", 3.0)))
	_set_fill(lerpf(0.12, 1.0, float(_batches_left) / float(total)), C_WORT)
	if _batches_left <= 0:
		_reset()
		GameState.say("Котёл опустошён. Отнеси ведро сусла в бочку.")
	else:
		GameState.say("Ведро сусла набрано (осталось %d)." % _batches_left)


func _reset() -> void:
	state = S.IDLE
	_malt_added = false
	_water_added = 0
	_batches_left = 0
	_heat = 0.0
	boil_t = 0.0
	_brew_style = "lager"
	_batch_good = true
	_stir_left = 0
	_stir_anim = 0.0
	_swing_kind = ""
	_skim_left = 0
	_lit = false
	_fuel = 0.0
	_ignite = 0.0
	_logs = 0
	_had_fire = false
	_set_ring_coals(false)
	if _ring != null:
		_ring.visible = false
	_fill_frac = 0.0
	_fill_goal = 0.0
	_fire.visible = false
	_flame.emitting = false
	_steam.emitting = false
	_boil.emitting = false
	_pour.emitting = false
	_malt.emitting = false
	_liq_spin = 0.0
	_liq_k = 1.0
	if _liquid != null:
		_liquid.visible = false
		_apply_liq()
	if _foam != null:
		_foam.visible = false
		_reset_foam_pose()
	_park_ladle()


# ---------- dev helpers (cheat panel) ----------

## Skip the paddle strokes; the stir phase is busywork when testing other steps.
func set_stir_done() -> void:
	if state != S.STIR:
		return
	_stir_left = 0
	_end_swing()
	state = S.MASHED


## Force the ruined-wort flag, as if the foam had been missed.
func spoil_batch() -> void:
	_batch_good = false
	GameState.say("Партия помечена испорченной (чит).")


## Cheat: skim the whole head of foam in one go, keeping the batch good.
func skim_done() -> void:
	if state == S.FOAM:
		_finish_skim(true)


## Cheat: top the fire back up so a long test run does not stall on firewood.
func fill_fire(seconds: float = 9999.0) -> void:
	_fuel = maxf(_fuel, seconds)
	_lit = true
	_had_fire = true


# ---------- lid ----------

func toggle_lid() -> void:
	_lid_on = not _lid_on
	_apply_lid()
	# the open/closed state is the kettle's own, even when the scene carries no
	# lid model to draw — the cheat panel and the tests read is_lid_on()
	if _lid == null:
		GameState.say("Котёл %s." % ("закрыт" if _lid_on else "открыт"))
		return
	GameState.say("Крышка %s." % ("на котле." if _lid_on else "снята и лежит рядом."))


func is_lid_on() -> bool:
	return _lid_on


## --- live kettle-liquid tuner (aim at the pot, press U) ----------------------
## Tab picks a page: SIZE (←/→ surface radius at a full pot, ↑/↓ full level,
## PgUp/PgDn disc thickness), LOOK (←/→ red, ↑/↓ green, PgUp/PgDn blue,
## [/] opacity — how the plain water reads), FILL (↑/↓ pick the charge stage,
## ←/→ its height: malt alone, 1 and 2 buckets), FOAM (←/→ the sheet's spread,
## ↑/↓ its lift above the wort, PgUp/PgDn its thickness) and FOAM LOOK (the same
## RGB + [/] as the water, for the foam cap). Shift = finer steps. The disc and
## the foam are previewed as you tune, even in an empty pot;
## U/Enter saves to user://kettle_tune.cfg (wins over the Inspector), Backspace
## undoes, Shift+Backspace deletes the file.
## H is the alchemy hourglass and T its drain, so the tuner keeps to U.
const TUNE_SIZE := 0
const TUNE_LOOK := 1
const TUNE_FILL := 2
const TUNE_FOAM := 3
const TUNE_FOAM_LOOK := 4
var _tune_on := false
var _tune_mode := TUNE_SIZE
var _tune_layer: CanvasLayer
var _tune_panel: PanelContainer
var _tune_label: Label
var _tune_before := {}
var _fill_sel := 0
var water_color := C_WATER    # plain water in the pot; tuned live with U
## The foam cap: spread and thickness multiply his authored sheet, lift is metres
## above the wort surface. Foam look is its own colour, same RGB + [/] as water.
var foam_spread := 1.014   # tuned live; shipped values
var foam_thick := 1.0
var foam_lift := -0.15
var foam_color := C_FOAM
var _foam_mat: StandardMaterial3D


func key_action(k: int) -> bool:
	if k != KEY_U:
		return false
	if _tune_on:
		tune_end(true)
	else:
		tune_begin()
	get_viewport().set_input_as_handled()
	return true


func _unhandled_input(event: InputEvent) -> void:
	if not _tune_on:
		return
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var key: int = event.keycode
	var phys: int = event.physical_keycode
	if key == KEY_U or phys == KEY_U:
		tune_end(true)
		get_viewport().set_input_as_handled()
		return
	# letters arrive as Cyrillic keycodes on a Russian layout: use the physical key
	if tune_key(phys if phys != 0 else key, event.shift_pressed):
		get_viewport().set_input_as_handled()


func tune_begin() -> bool:
	_tune_on = true
	_tune_mode = TUNE_SIZE
	_fill_sel = 0
	_tune_before = {"r": liquid_full_r, "y": _liq_full_y, "t": liquid_thickness_k,
		"col": water_color, "ch": charge_h.duplicate(),
		"fs": foam_spread, "ft": foam_thick, "fl": foam_lift, "fc": foam_color}
	_build_tune_panel()
	_tune_panel.visible = true
	_refresh_tune_panel()
	_apply_tune_preview()
	GameState.say("Котёл: Tab — размер/вид/высоты/пена, ←/→/↑/↓/PgUp/PgDn — крутить, Enter — сохранить, U — выход.")
	return true


func tune_end(save: bool) -> void:
	if save:
		_save_tune()
	_tune_on = false
	if _tune_panel != null:
		_tune_panel.visible = false
	_place_liquid(_fill_col)
	# the tuner's foam preview ends with the panel; during a real head of foam
	# the pot is left exactly as it was
	if _foam != null and state != S.FOAM:
		_foam.visible = false


func tune_key(k: int, shift: bool) -> bool:
	var step := 0.04 if shift else 0.01
	var fine := 0.01 if shift else 0.002
	match k:
		KEY_TAB:
			_tune_mode = (_tune_mode + 1) % 5
			_apply_tune_preview()
			_refresh_tune_panel()
			return true
		KEY_ENTER, KEY_KP_ENTER:
			_save_tune()
			GameState.say("Котёл сохранён (%s)." % ProjectSettings.globalize_path(TUNE_FILE))
			return true
		KEY_BACKSPACE:
			if shift:
				DirAccess.remove_absolute(ProjectSettings.globalize_path(TUNE_FILE))
				GameState.say("Файл котла удалён — F5 вернёт значения из сцены.")
			else:
				liquid_full_r = _tune_before["r"]
				_liq_full_y = _tune_before["y"]
				liquid_thickness_k = _tune_before["t"]
				water_color = _tune_before["col"]
				charge_h = (_tune_before["ch"] as Array).duplicate()
				foam_spread = _tune_before["fs"]
				foam_thick = _tune_before["ft"]
				foam_lift = _tune_before["fl"]
				foam_color = _tune_before["fc"]
				_fill_sel = 0
				_apply_tune_preview()
			_refresh_tune_panel()
			return true
	if _tune_mode == TUNE_FILL:
		match k:
			KEY_UP:
				_fill_sel = maxi(0, _fill_sel - 1)
			KEY_DOWN:
				_fill_sel = mini(2, _fill_sel + 1)
			KEY_LEFT:
				charge_h[_fill_sel] -= step
			KEY_RIGHT:
				charge_h[_fill_sel] += step
			_:
				return false
		charge_h[_fill_sel] = clampf(charge_h[_fill_sel], 0.0, _fill_span())
		_apply_tune_preview()
		_refresh_tune_panel()
		return true
	if _tune_mode == TUNE_FOAM:
		match k:
			KEY_LEFT:
				foam_spread -= fine
			KEY_RIGHT:
				foam_spread += fine
			KEY_UP:
				foam_lift += fine * 2.0
			KEY_DOWN:
				foam_lift -= fine * 2.0
			KEY_PAGEUP:
				foam_thick += step
			KEY_PAGEDOWN:
				foam_thick -= step
			_:
				return false
		foam_spread = clampf(foam_spread, 0.2, 2.0)
		foam_thick = clampf(foam_thick, 0.1, 4.0)
		foam_lift = clampf(foam_lift, -0.15, 0.35)
		_apply_tune_preview()
		_refresh_tune_panel()
		return true
	if _tune_mode == TUNE_FOAM_LOOK:
		var fc := foam_color
		match k:
			KEY_LEFT:
				fc.r -= step
			KEY_RIGHT:
				fc.r += step
			KEY_UP:
				fc.g += step
			KEY_DOWN:
				fc.g -= step
			KEY_PAGEUP:
				fc.b += step
			KEY_PAGEDOWN:
				fc.b -= step
			KEY_BRACKETLEFT:
				fc.a -= step * 2.5
			KEY_BRACKETRIGHT:
				fc.a += step * 2.5
			_:
				return false
		foam_color = Color(clampf(fc.r, 0.0, 1.0), clampf(fc.g, 0.0, 1.0),
			clampf(fc.b, 0.0, 1.0), clampf(fc.a, 0.02, 1.0))
		_apply_tune_preview()
		_refresh_tune_panel()
		return true
	if _tune_mode == TUNE_LOOK:
		var c := water_color
		match k:
			KEY_LEFT:
				c.r -= step
			KEY_RIGHT:
				c.r += step
			KEY_UP:
				c.g += step
			KEY_DOWN:
				c.g -= step
			KEY_PAGEUP:
				c.b += step
			KEY_PAGEDOWN:
				c.b -= step
			KEY_BRACKETLEFT:
				c.a -= step * 2.5
			KEY_BRACKETRIGHT:
				c.a += step * 2.5
			_:
				return false
		water_color = Color(clampf(c.r, 0.0, 1.0), clampf(c.g, 0.0, 1.0),
			clampf(c.b, 0.0, 1.0), clampf(c.a, 0.02, 1.0))
		_apply_tune_preview()
		_refresh_tune_panel()
		return true
	match k:
		KEY_LEFT:
			liquid_full_r -= fine
		KEY_RIGHT:
			liquid_full_r += fine
		KEY_UP:
			_liq_full_y += fine * 2.0
		KEY_DOWN:
			_liq_full_y -= fine * 2.0
		KEY_PAGEUP:
			liquid_thickness_k += step
		KEY_PAGEDOWN:
			liquid_thickness_k -= step
		_:
			return false
	liquid_full_r = clampf(liquid_full_r, 0.05, 0.6)
	liquid_thickness_k = clampf(liquid_thickness_k, 0.1, 4.0)
	_apply_tune_preview()
	_refresh_tune_panel()
	return true


func _apply_tune_preview() -> void:
	if _liquid == null:
		return
	if _tune_mode == TUNE_FILL:
		_preview_fill()
		return
	if _tune_mode == TUNE_FOAM or _tune_mode == TUNE_FOAM_LOOK:
		_preview_foam()
		return
	_liquid.visible = true
	_liq_k = clampf(liquid_full_r / maxf(0.001, _bore_r), 0.2, 1.5)
	_apply_liq()
	_liquid.position.y = _liq_full_y
	_tint_liq(water_color)


## FOAM pages: the cap on the full-pot water, so spread, lift and colour read
## live even when the pot is empty and never boils during tuning.
func _preview_foam() -> void:
	if _foam == null:
		return
	_liquid.visible = true
	_liq_k = clampf(liquid_full_r / maxf(0.001, _bore_r), 0.2, 1.5)
	_apply_liq()
	_liquid.position.y = _liq_full_y
	_tint_liq(water_color)
	_foam.visible = true
	_pose_foam()
	_foam.position.y = _liq_full_y - 0.006 + foam_lift
	_apply_foam_look()


## FILL page: show the disc at the selected charge height even in an empty pot.
func _preview_fill() -> void:
	if _liquid == null:
		return
	var frac := clampf(charge_h[_fill_sel] / _fill_span(), 0.0, 1.0)
	var top := _surface_y_at(frac)
	var t := clampf((top - _base_y) / maxf(0.001, _liq_full_y - _base_y), 0.0, 1.0)
	_liquid.visible = true
	_liq_k = clampf(lerpf(minf(liquid_floor_r, liquid_full_r), liquid_full_r, t)
		/ maxf(0.001, _bore_r), 0.2, 1.0)
	_apply_liq()
	_liquid.position.y = top
	_tint_liq(water_color)


func _build_tune_panel() -> void:
	if _tune_panel != null:
		return
	_tune_layer = CanvasLayer.new()
	_tune_layer.layer = 6
	add_child(_tune_layer)
	_tune_label = Label.new()
	_tune_label.add_theme_font_size_override("font_size", DialogStyle.FONT)
	_tune_panel = DialogStyle.wrap(_tune_label)
	_tune_layer.add_child(_tune_panel)


func _refresh_tune_panel() -> void:
	if _tune_panel == null:
		return
	var size_mark := "▶ " if _tune_mode == TUNE_SIZE else "   "
	var look_mark := "▶ " if _tune_mode == TUNE_LOOK else "   "
	var fill_mark := "▶ " if _tune_mode == TUNE_FILL else "   "
	var foam_mark := "▶ " if _tune_mode == TUNE_FOAM else "   "
	var flook_mark := "▶ " if _tune_mode == TUNE_FOAM_LOOK else "   "
	var h_marks := ["  ", "  ", "  "]
	if _tune_mode == TUNE_FILL:
		h_marks[_fill_sel] = "▸ "
	_tune_label.text = "КОТЁЛ · ЖИДКОСТЬ И ПЕНА\n\n%sразмер: радиус %.3f · линия %.2f · толщина ×%.2f\n%sвид воды: R %.2f G %.2f B %.2f A %.2f\n%sвысоты: %sсолод %.3f · %s1 ведро %.3f · %s2 ведра %.3f м\n%sпена: размах ×%.2f · подъём %+.3f · толщина ×%.2f\n%sвид пены: R %.2f G %.2f B %.2f A %.2f\n\nTab — страница · Shift — точнее\n↑/↓ — выбрать · ←/→ — высота (на «высотах»)\nEnter — сохранить · U — выход\nBackspace — откатить\nShift+Backspace — удалить файл" % [
		size_mark, liquid_full_r, _liq_full_y, liquid_thickness_k,
		look_mark, water_color.r, water_color.g, water_color.b, water_color.a,
		fill_mark, h_marks[0], charge_h[0], h_marks[1], charge_h[1], h_marks[2], charge_h[2],
		foam_mark, foam_spread, foam_lift, foam_thick,
		flook_mark, foam_color.r, foam_color.g, foam_color.b, foam_color.a]
	var vp := _tune_panel.get_viewport_rect().size
	var box := _tune_panel.get_combined_minimum_size()
	_tune_panel.position = Vector2(16.0, vp.y - box.y - 16.0)


func _load_tune() -> void:
	charge_h = _default_charge_h()
	var cfg := ConfigFile.new()
	if cfg.load(TUNE_FILE) == OK:
		liquid_full_r = float(cfg.get_value("liquid", "full_r", liquid_full_r))
		_liq_full_y = float(cfg.get_value("liquid", "full_y", _liq_full_y))
		liquid_thickness_k = float(cfg.get_value("liquid", "thickness", liquid_thickness_k))
		water_color = Color(
			float(cfg.get_value("liquid", "color_r", water_color.r)),
			float(cfg.get_value("liquid", "color_g", water_color.g)),
			float(cfg.get_value("liquid", "color_b", water_color.b)),
			float(cfg.get_value("liquid", "color_a", water_color.a)))
		charge_h[0] = float(cfg.get_value("charge", "h0", charge_h[0]))
		charge_h[1] = float(cfg.get_value("charge", "h1", charge_h[1]))
		charge_h[2] = float(cfg.get_value("charge", "h2", charge_h[2]))
		foam_spread = float(cfg.get_value("foam", "spread", foam_spread))
		foam_thick = float(cfg.get_value("foam", "thick", foam_thick))
		foam_lift = float(cfg.get_value("foam", "lift", foam_lift))
		foam_color = Color(
			float(cfg.get_value("foam", "color_r", foam_color.r)),
			float(cfg.get_value("foam", "color_g", foam_color.g)),
			float(cfg.get_value("foam", "color_b", foam_color.b)),
			float(cfg.get_value("foam", "color_a", foam_color.a)))
	_apply_foam_look()
	_pose_foam()


func _save_tune() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("liquid", "full_r", liquid_full_r)
	cfg.set_value("liquid", "full_y", _liq_full_y)
	cfg.set_value("liquid", "thickness", liquid_thickness_k)
	cfg.set_value("liquid", "color_r", water_color.r)
	cfg.set_value("liquid", "color_g", water_color.g)
	cfg.set_value("liquid", "color_b", water_color.b)
	cfg.set_value("liquid", "color_a", water_color.a)
	cfg.set_value("charge", "h0", charge_h[0])
	cfg.set_value("charge", "h1", charge_h[1])
	cfg.set_value("charge", "h2", charge_h[2])
	cfg.set_value("foam", "spread", foam_spread)
	cfg.set_value("foam", "thick", foam_thick)
	cfg.set_value("foam", "lift", foam_lift)
	cfg.set_value("foam", "color_r", foam_color.r)
	cfg.set_value("foam", "color_g", foam_color.g)
	cfg.set_value("foam", "color_b", foam_color.b)
	cfg.set_value("foam", "color_a", foam_color.a)
	cfg.save(TUNE_FILE)
	print("kettle: liquid_full_r = %.3f, _liq_full_y = %.3f, liquid_thickness_k = %.2f, water = %s, charge h0/h1/h2 = %.3f/%.3f/%.3f, foam spread/thick/lift = %.2f/%.2f/%+.3f, foam = %s" % [
		liquid_full_r, _liq_full_y, liquid_thickness_k, water_color,
		charge_h[0], charge_h[1], charge_h[2], foam_spread, foam_thick, foam_lift,
		foam_color])


func has_lid() -> bool:
	return _lid != null


func _apply_lid() -> void:
	if _lid == null:
		return
	_lid.rotation = Vector3.ZERO if _lid_on else Vector3(deg_to_rad(80.0), 0.0, 0.0)
	var center_local := Vector3(
		0.0 if _lid_on else _pot_w * 1.25,
		(_rim_y + _lid_thick * 0.5) if _lid_on else (_base_y + _lid_thick * 0.5),
		0.0)
	var cur := _aabb_of(_lid).get_center()
	# centre_local is kettle-local, and so is the authored nudge, so they add here
	# (adding it to _lid.position instead would stack up on every toggle).
	_lid.global_position += to_global(center_local + _lid_off) - cur


# ---------- visuals ----------

func _fit_pot() -> void:
	_pot = get_node_or_null("Kotel")
	if _pot == null:
		return
	var cyl: MeshInstance3D = _biggest_mesh(_pot)
	if cyl == null:
		return
	# keep the model's own material (it already carries the metal texture);
	# only fall back to the project metal map if the model has none.
	var am = cyl.get_active_material(0)
	if am is StandardMaterial3D and (am as StandardMaterial3D).albedo_texture != null:
		_pot_mat = am
	else:
		var m := StandardMaterial3D.new()
		var tex := load("res://assets/textures/metal.png")
		if tex is Texture2D:
			m.albedo_texture = tex
		m.metallic = 0.4
		m.roughness = 0.55
		cyl.material_override = m
		_pot_mat = m
	# GLB bakes unit scale + axis rotation; measure the true WORLD AABB and
	# correct scale empirically, and reuse that factor for the lid + campfire.
	# When he has hand-placed the pot, its authored transform is the look: only
	# measure it, never resize or slide it (that is what made the game disagree
	# with the editor viewport).
	var wa := _world_aabb(cyl)
	if wa.size.y <= 0.001:
		return
	var hand := PropFit.authored(_pot)
	hand_placed = hand
	_fit_factor = 1.0 if hand else TARGET_H / wa.size.y
	if not hand:
		_pot.scale *= _fit_factor
		# re-measure: the AABB above is from the raw glb, and anchoring with those
		# numbers threw the scaled pot a couple of metres up into the air
		wa = _world_aabb(cyl)
		var kp := global_position
		_pot.global_position += Vector3(
			kp.x - wa.get_center().x, (kp.y + _base_y) - wa.position.y, kp.z - wa.get_center().z)
	# Width/height come from the WHOLE pot node: the belly mesh alone under-reads
	# the bore, and the wort was sized from it (a 0.15 m puddle in a 0.6 m pot).
	var na := _aabb_of(_pot)
	if hand:
		# his placement stands. Only the model's off-centre pivot is lined up with
		# the kettle axis, otherwise the wort, foam and lid would sit beside a pot
		# that was authored with its origin in the rim instead of its middle.
		var pc := na.get_center()
		_pot.global_position += Vector3(global_position.x - pc.x, 0.0, global_position.z - pc.z)
		na = _aabb_of(_pot)
		# the floor of the pot is wherever he set it, not a guessed pit height
		_base_y = maxf(0.0, na.position.y - global_position.y)
	_pot_h = na.size.y
	_pot_w = maxf(na.size.x, na.size.z)
	_rim_y = _base_y + _pot_h * 0.92
	var col := PropFit.collider_under(self)
	var shape := BoxShape3D.new()
	# na is measured in WORLD metres but the body hangs under this node, so undo the
	# root's own scale — a scaled BeerKettle in the editor would otherwise get a
	# collider that no longer matches the pot it wraps.
	var gs := global_transform.basis.get_scale()
	shape.size = Vector3(
		na.size.x / maxf(0.01, absf(gs.x)), na.size.y / maxf(0.01, absf(gs.y)),
		na.size.z / maxf(0.01, absf(gs.z)))
	col.shape = shape
	col.global_position = na.get_center()


func _fit_lid() -> void:
	_lid = get_node_or_null("Lid")
	if _lid == null:
		return
	var hand := PropFit.authored(_lid)
	# The lid has to close over the rim, so a hand-placed lid only lends its
	# sideways nudge; its vertical offset would float the lid off the pot.
	_lid_off = Vector3(_lid.position.x, 0.0, _lid.position.z) if hand else _lid.position
	if not hand:
		_lid.scale *= _fit_factor  # same authored scale as the pot
	var bb := _aabb_of(_lid)
	_lid_thick = maxf(0.05, bb.size.y)


func _fit_fire() -> void:
	_campfire = get_node_or_null("Fire")
	if _campfire == null:
		return
	if not PropFit.authored(_campfire):
		_campfire.scale *= _fit_factor
		# drop it onto the floor, centred under the pot
		var bb := _aabb_of(_campfire)
		var cur := bb.get_center()
		_campfire.global_position += to_global(Vector3(0, bb.size.y * 0.5, 0)) - cur
	_campfire.visible = false


## The coals after the fire ARE the delivered log ring: when the flame dies the
## same koster.glb pile stays in the pit and its wood albedo is swapped for the
## coal image. Relighting swaps the wood back. No extra mesh is built.
func _set_ring_coals(on: bool) -> void:
	if _ring == null or on == _coals_on:
		return
	if on and _coal_mat == null:
		for mi: MeshInstance3D in _ring.find_children("*", "MeshInstance3D", true, false):
			_ring_meshes.append(mi)
		if _ring_meshes.is_empty():
			return
		var src: Material = _ring_meshes[0].mesh.surface_get_material(0)
		var mat := StandardMaterial3D.new()
		if src is StandardMaterial3D:
			mat = (src as StandardMaterial3D).duplicate()
		if ResourceLoader.exists(COAL_TEX):
			mat.albedo_texture = load(COAL_TEX)
			mat.texture_repeat = true
		else:
			mat.albedo_texture = null
			mat.albedo_color = Color(0.22, 0.1, 0.06)
		_coal_mat = mat
	_coals_on = on
	for mi in _ring_meshes:
		mi.material_override = _coal_mat if on else null


## The stone/wood fire pit (koster.glb) goes down first: the pot is sunk into it
## by RING_SINK, so _base_y comes from the model instead of a guessed pad height.
## A hand-placed pit is measured where it stands; a hand-placed pot then overrides
## _base_y with its own floor, because his pot is what the wort has to fill.
func _fit_ring() -> void:
	_ring = get_node_or_null("FireRing")
	if _ring == null:
		return
	if not PropFit.authored(_ring):
		var rb := _aabb_of(_ring)
		var wide: float = maxf(rb.size.x, rb.size.z)
		if wide <= 0.001:
			return
		_ring.scale *= RING_D / wide
		rb = _aabb_of(_ring)
		var cur := rb.get_center()
		_ring.global_position += to_global(Vector3(0, rb.size.y * 0.5, 0)) - cur
	var bb := _aabb_of(_ring)
	_base_y = clampf(bb.end.y - global_position.y - RING_SINK, FIRE_GAP, 0.3)
	# the ring of logs is not there yet: it appears when the first armful is
	# actually delivered, so an unlit pot stands on bare ground
	_ring.visible = false


## The log pile under the pot (drova.glb). Its size IS the fuel gauge: it shrinks
## as the fire eats it and pops back up when the player throws another bundle.
## A child named "Logs" in the scene replaces the loaded glb: whatever he placed
## there is the bundle the fire eats.
func _build_firewood() -> void:
	_wood_pile = Node3D.new()
	_wood_pile.position = Vector3(0, 0.03, 0)
	add_child(_wood_pile)
	# The koster.glb ring in the scene IS the delivered firewood. The bundle in
	# your hands is a viewmodel only: it is never dumped under the pot as well.
	if get_node_or_null("FireRing") != null:
		return
	var m: Node3D = null
	var authored := get_node_or_null("Logs") as Node3D
	if authored != null:
		m = authored.duplicate() as Node3D
		if m != null:
			m.visible = true
			# the fire eats it under the pot, so the code owns the spot he placed
			# this copy in — only its size and tilt stay as authored
			m.position = Vector3.ZERO
		authored.visible = false
	elif ResourceLoader.exists(WOOD_MODEL):
		var scene: PackedScene = load(WOOD_MODEL)
		if scene != null:
			m = scene.instantiate() as Node3D
	if m != null:
		_wood_pile.add_child(m)
		PropFit.fit(m, _wood_pile, RING_D * 0.72)
		_show_logs()
		return
	# no model imported yet: three stacked cylinders read as logs well enough
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.33, 0.21, 0.12)
	for i in 3:
		var mesh := CylinderMesh.new()
		mesh.top_radius = 0.055
		mesh.bottom_radius = 0.05
		mesh.height = RING_D * 0.6
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = mat
		mi.rotation.z = deg_to_rad(90.0)
		mi.rotation.y = i * (PI / 3.0)
		mi.position = Vector3(cos(i * 2.1) * RING_D * 0.1, 0.05 + i * 0.06, sin(i * 2.1) * RING_D * 0.1)
		_wood_pile.add_child(mi)
	_show_logs()


## The player just threw a bundle on the embers: the pile pops back to full and
## the flame bursts. _show_logs() owns the scale every frame, so no tween here.
func _toss_log() -> void:
	_lit = true
	if _flame != null:
		_flame.restart()
	_show_logs()


func _wood_scale() -> Vector3:
	if not _lit:
		return Vector3.ONE
	var span := maxf(1.0, GameData.bp("fuel_start", FUEL_START))
	var f := clampf(_fuel / span, 0.0, 1.0)
	return Vector3.ONE.lerp(Vector3(0.55, 0.4, 0.55), 1.0 - f)


func _show_logs() -> void:
	# the ring under the pot is the firewood he threw in; a scene without one
	# falls back to the code-built drova pile, whose size is the fuel gauge.
	# Once a batch has burned the ring stays — as coals — until the kettle is emptied.
	if _ring != null:
		_ring.visible = _lit or _had_fire
	if _wood_pile != null and _wood_pile.get_child_count() > 0:
		_wood_pile.visible = _lit
		_wood_pile.scale = _wood_scale()


# ---------- ladle ----------

func _fit_ladle() -> void:
	_ladle = get_node_or_null("Ladle")
	_ladle_built = _ladle == null
	if _ladle == null:
		# beer_station carries no Ladle node, which left every stroke invisible:
		# build the paddle from the same model the shelf and dropped props use
		if not ResourceLoader.exists(LADLE_MODEL):
			return
		var scene := load(LADLE_MODEL) as PackedScene
		if scene == null:
			return
		_ladle = scene.instantiate() as Node3D
		if _ladle == null:
			return
		_ladle.name = "Ladle"
		add_child(_ladle)
	# orbit the ladle around the pot axis from a code-made pivot. The kettle root
	# can be scaled unevenly (the station: 2.54 x/z vs 1.14 y), which used to
	# squash the paddle out of sight — top_level keeps it in honest world metres.
	_ladle_pivot = Node3D.new()
	_ladle_pivot.top_level = true
	add_child(_ladle_pivot)
	_ladle_pivot.global_transform = Transform3D(Basis(), global_transform * Vector3.ZERO)
	# a code-made paddle starts clean in world metres; an authored one keeps the
	# pose the designer gave it (reparent with the global transform preserved)
	_ladle.reparent(_ladle_pivot, not _ladle_built)
	if not PropFit.authored(_ladle):
		# he posed the черпак himself: only the length/tilt are skipped, the pivot
		# still swings it in and out of the wort
		var plen := clampf(_pot_w * 0.45, 0.5, 1.1)
		var bb := _aabb_of(_ladle)
		var longest: float = maxf(bb.size.x, maxf(bb.size.y, bb.size.z))
		if longest > 0.001:
			_ladle.scale *= plen / longest
		# scoop down, handle up at 18° off vertical (checked against the raw model:
		# at +90 the scoop lands on TOP and hangs over the rim). The x offset is
		# the orbit radius: the pivot's Y-turn walks the scoop around the pot.
		_ladle.rotation = Vector3(deg_to_rad(-72.0), 0.0, 0.0)
		_ladle.position = Vector3(_bore_r * 0.5, 0.0, 0.0)
		bb = _aabb_of(_ladle)
		# hang the lowest point 5 cm under the pivot plane, whatever the model's
		# own origin: the bowl dips into the wort while the handle clears the rim
		_ladle.position.y = -0.05 - (bb.position.y - _ladle_pivot.global_position.y)
	_park_ladle()


## A world point on the pot's axis: `depth` metres above the kettle's base
## (world metres — _pot_w/_rim_y/_surface_y are all measured that way), `side`
## metres along the kettle's own x.
func _pot_point(depth: float, side := 0.0) -> Vector3:
	var b := global_transform.basis
	return global_position + b.y.normalized() * depth + b.x.normalized() * side


func _dip_ladle() -> void:
	if _ladle_pivot == null:
		return
	_ladle_pivot.global_position = _pot_point(_surface_y() + 0.02)
	if _ladle_built:
		_ladle.visible = true


func _park_ladle() -> void:
	if _ladle_pivot == null:
		return
	# leaning on the rim, out of the wort
	_ladle_pivot.global_position = _pot_point(_rim_y - 0.05, _pot_w * 0.42)
	_ladle_pivot.rotation = Vector3.ZERO
	if _ladle_built:
		_ladle.visible = false


func _aabb_of(root: Node) -> AABB:
	var out := AABB()
	var first := true
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var a := _world_aabb(mi)
		if first:
			out = a
			first = false
		else:
			out = out.merge(a)
	if first:
		out = AABB(global_position, Vector3.ONE * 0.1)
	return out


func _world_aabb(mi: MeshInstance3D) -> AABB:
	var a := mi.get_aabb()
	var gt := mi.global_transform
	var out := AABB(gt * a.position, Vector3.ZERO)
	for i in 8:
		out = out.expand(gt * a.get_endpoint(i))
	return out


func _biggest_mesh(root: Node) -> MeshInstance3D:
	var best: MeshInstance3D = null
	var best_vol := 0.0
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var v: float = _world_aabb(mi).get_volume()
		if v > best_vol:
			best_vol = v
			best = mi
	return best


func _build_visuals() -> void:
	_bore_r = _pot_w * LIQ_R

	# The ONLY liquid is the authored "Liquid" disc: a 3D object he tunes in the
	# editor. The code moves it up and down and nothing else — no script-built
	# column, no stretched block (that used to poke out through the pot's taper).
	_liquid = get_node_or_null("Liquid") as MeshInstance3D
	if _liquid != null:
		liquid_placed = true
		# a disc left at the origin means "use the default full level": the pot
		# was auto-fitted, so its rim is the only sensible reference
		_liq_full_y = _liquid.position.y if _liquid.position.y > 0.01 else _rim_y - LIQ_SUNK
		_liq_basis = _liquid.transform.basis
		var la := PropFit.aabb_of(_liquid)
		_bore_r = maxf(0.05, maxf(la.size.x, la.size.z) * 0.5)
		_liquid.visible = false

	# Same for an authored "Foam" cap: his circle, his tilt; y always the surface.
	var authored_foam := get_node_or_null("Foam") as MeshInstance3D
	if authored_foam != null:
		_foam = authored_foam
		foam_placed = true
		_foam_basis = _foam.transform.basis
	else:
		_foam = _make_foam_ring(_bore_r * 0.94)
		_foam.position = Vector3(0, _rim_y, 0)
	_build_foam_mat()
	_foam.visible = false
	var r := _bore_r

	_fire = OmniLight3D.new()
	_fire.position = Vector3(0, _base_y * 0.6, 0)
	_fire.light_color = Color(1.0, 0.5, 0.18)
	_fire.omni_range = 2.2
	_fire.light_energy = 0.0
	_fire.visible = false
	add_child(_fire)

	_flame = _make_flame()
	_steam = _make_particles(10, Color(0.9, 0.9, 0.9, 0.35), 1.6, false)
	_steam.position = Vector3(0, _rim_y + 0.05, 0)
	_puff = _make_particles(24, Color(1.0, 0.9, 0.5, 0.8), 0.5, true)
	_puff.position = Vector3(0, _rim_y, 0)
	_boil = _make_boil_bubbles(r * 0.7)
	_pour = _make_pour()
	_malt = _make_malt_burst()


## frac: 0..1 of the pot's depth. The authored disc is the whole liquid: it keeps
## its thickness and tilt and only travels in Y, so nothing is generated here.
## `animate` parks the level as a goal and lets _physics_process walk the disc up
## to it over fill_seconds — that is the pour, not a teleport.
func _set_fill(frac: float, color: Color, animate := false) -> void:
	_fill_col = color
	_fill_goal = clampf(frac, 0.0, 1.0)
	if animate:
		if _fill_frac <= 0.001:
			_fill_frac = 0.001   # a first splash appears at once, then rises
		return
	_fill_frac = _fill_goal
	_place_liquid(color)


func _place_liquid(color: Color) -> void:
	var top := _surface_y()
	if _liquid != null:
		_liquid.visible = _fill_frac > 0.001
		# The pot narrows toward the floor (0.247 m inner radius at the base vs a
		# 0.263 m disc), so a constant radius poked through the wall. Shrink X/Z
		# with depth; his full-level size is reached exactly at the top.
		var t := clampf((top - _base_y) / maxf(0.001, _liq_full_y - _base_y), 0.0, 1.0)
		# a tuned full radius below the floor radius must not invert the taper:
		# the disc is never wider at the bottom than at the brim
		_liq_k = clampf(lerpf(minf(liquid_floor_r, liquid_full_r), liquid_full_r, t)
			/ maxf(0.001, _bore_r), 0.2, 1.0)
		_apply_liq()
		_liquid.position.y = top
		_set_liq_color(color)
	# everything that rides the surface follows it
	if _foam != null:
		_foam.position.y = top - 0.006 + foam_lift
	_boil.position.y = top
	_puff.position.y = top
	_steam.position.y = top + 0.05
	_malt.position.y = top + 0.08


## His basis is never overwritten: the taper fit and the stir swirl are composed
## on top of it, so a disc he turned or sheared in the viewport stays that way.
func _apply_liq() -> void:
	if _liquid == null:
		return
	_liquid.transform.basis = _liq_basis * Basis(Vector3.UP, _liq_spin) \
		* Basis.from_scale(Vector3(_liq_k, liquid_thickness_k, _liq_k))


func _tint_liq(c: Color) -> void:
	_set_liq_color(c)


## Opacity is a real look knob: alpha below 1 needs the transparent pipeline.
func _set_liq_color(c: Color) -> void:
	if _liquid == null:
		return
	var mat := _liquid.material_override as StandardMaterial3D
	if mat == null:
		return
	mat.albedo_color = c
	mat.transparency = StandardMaterial3D.TRANSPARENCY_DISABLED if c.a >= 0.999 \
		else StandardMaterial3D.TRANSPARENCY_ALPHA


func _surface_y() -> float:
	return _surface_y_at(_fill_frac)


func _surface_y_at(frac: float) -> float:
	var full := _liq_full_y if liquid_placed else _rim_y - LIQ_SUNK
	return lerpf(_base_y + 0.04, full, frac)


## The foam's own material, duplicated off his foam_slant.tres so the tuner can
## recolour and soften it without editing the artist's mesh. Authored node has no
## override (the material lives on the mesh); the code ring already sets one.
func _build_foam_mat() -> void:
	if _foam == null:
		return
	var src := _foam.material_override
	if src == null:
		src = _foam.get_active_material(0)
	if src is StandardMaterial3D:
		_foam_mat = (src as StandardMaterial3D).duplicate()
	else:
		_foam_mat = StandardMaterial3D.new()
		_foam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_foam_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_foam.material_override = _foam_mat


## Opacity is a real look knob here too: alpha below 1 needs the transparent
## pipeline, exactly like the water disc.
func _apply_foam_look() -> void:
	if _foam_mat == null:
		return
	_foam_mat.albedo_color = foam_color
	_foam_mat.transparency = StandardMaterial3D.TRANSPARENCY_DISABLED \
		if foam_color.a >= 0.999 else StandardMaterial3D.TRANSPARENCY_ALPHA


## Foam head: a filled circle whose top face is cut at an angle, so it reads as a
## mound leaning to one side rather than a flat coin.
func _make_foam_ring(radius: float) -> MeshInstance3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = C_FOAM
	var mi := MeshInstance3D.new()
	mi.mesh = foam_cap_mesh(radius, _pot_h * 0.09, 0.35)
	mi.material_override = mat
	add_child(mi)
	return mi


## Shared with the editor asset (assets/meshes/foam_slant.tres) so the scene node
## and the code fallback are the same shape. Bottom flat at y=0, top plane tilted
## by `slant` (fraction of the radius) along X.
static func foam_cap_mesh(radius: float, height: float, slant: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var seg := 24
	var tilt := slant * radius
	var centre := Vector3(0.0, height, 0.0)
	for i in seg:
		var a0 := TAU * float(i) / float(seg)
		var a1 := TAU * float(i + 1) / float(seg)
		var b0 := Vector3(cos(a0) * radius, 0.0, sin(a0) * radius)
		var b1 := Vector3(cos(a1) * radius, 0.0, sin(a1) * radius)
		var t0 := Vector3(b0.x, height + tilt * cos(a0), b0.z)
		var t1 := Vector3(b1.x, height + tilt * cos(a1), b1.z)
		st.add_vertex(b0)
		st.add_vertex(t0)
		st.add_vertex(t1)
		st.add_vertex(b0)
		st.add_vertex(t1)
		st.add_vertex(b1)
		st.add_vertex(Vector3.ZERO)
		st.add_vertex(b1)
		st.add_vertex(b0)
		st.add_vertex(centre)
		st.add_vertex(t0)
		st.add_vertex(t1)
	st.generate_normals()
	return st.commit()


func _make_flame() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = 28
	p.lifetime = 0.55
	p.preprocess = 0.3
	p.one_shot = false
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = _pot_w * 0.30
	p.direction = Vector3(0, 1, 0)
	p.spread = 9.0
	p.gravity = Vector3(0, -0.5, 0)
	p.initial_velocity_min = 0.5
	p.initial_velocity_max = 1.1
	p.scale_amount_min = 0.05
	p.scale_amount_max = 0.14
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = Color(1.0, 0.55, 0.16, 0.85)
	p.material_override = mat
	p.position = Vector3(0, _base_y * 0.5, 0)
	p.emitting = false
	add_child(p)
	return p


func _make_boil_bubbles(radius: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = 22
	p.lifetime = 0.7
	p.one_shot = false
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = radius
	p.direction = Vector3(0, 1, 0)
	p.spread = 6.0
	p.gravity = Vector3(0, 1.2, 0)
	p.initial_velocity_min = 0.2
	p.initial_velocity_max = 0.6
	p.scale_amount_min = 0.015
	p.scale_amount_max = 0.04
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.98, 0.9, 0.9)
	p.material_override = mat
	p.position = Vector3(0, _surface_y(), 0)
	p.emitting = false
	add_child(p)
	return p


func _make_pour() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = 40
	p.lifetime = GameData.bp("fill_seconds", 1.2)
	p.preprocess = 0.0
	p.one_shot = true
	p.explosiveness = 0.0
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = _pot_w * 0.06
	p.direction = Vector3(0, -1, 0)
	p.spread = 4.0
	p.gravity = Vector3(0, -4.0, 0)
	p.initial_velocity_min = 0.4
	p.initial_velocity_max = 0.9
	p.scale_amount_min = 0.02
	p.scale_amount_max = 0.05
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.55, 0.72, 0.95, 0.85)
	p.material_override = mat
	p.position = Vector3(0, _rim_y + 0.15, 0)
	p.emitting = false
	add_child(p)
	return p


func _make_malt_burst() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = 30
	p.lifetime = 1.1
	p.preprocess = 0.2
	p.one_shot = true
	p.explosiveness = 0.85
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = _pot_w * 0.10
	p.direction = Vector3(0, -1, 0)
	p.spread = 40.0
	p.gravity = Vector3(0, -2.2, 0)
	p.initial_velocity_min = 0.2
	p.initial_velocity_max = 0.7
	p.scale_amount_min = 0.02
	p.scale_amount_max = 0.05
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.66, 0.52, 0.28, 1.0)
	p.material_override = mat
	p.position = Vector3(0, _rim_y + 0.08, 0)
	p.emitting = false
	add_child(p)
	return p


func _make_particles(amount: int, color: Color, life: float, burst: bool) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	p.one_shot = burst
	p.explosiveness = 1.0 if burst else 0.0
	p.direction = Vector3(0, 1, 0)
	p.spread = 12.0 if burst else 25.0
	p.gravity = Vector3(0, 0.4, 0)
	p.initial_velocity_min = 0.3
	p.initial_velocity_max = 0.8 if burst else 0.5
	p.scale_amount_min = 0.03
	p.scale_amount_max = 0.08
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	p.material_override = mat
	add_child(p)
	return p


func _physics_process(delta: float) -> void:
	_t += delta
	var boiling: bool = state == S.BOILING1 or state == S.FOAM or state == S.BOILING2
	# Nothing cooks without fire under it, and the fire eats the logs.
	if boiling and _lit and _wants_wood():
		_fuel -= delta
		if _fuel <= 0.0:
			_fuel = 0.0
			_lit = false
			GameState.say("Дрова догорели — огонь под котлом погас. Подкинь ещё (E).")
	_show_logs()
	var hot := boiling and _lit
	if hot and _ignite > 0.0:
		_ignite = maxf(0.0, _ignite - delta)
	var caught := hot and _ignite <= 0.0
	# fire glow ramps up/down; the pot is NOT tinted red (artist adds heat later)
	var heat_target := 1.0 if hot else 0.0
	_heat = move_toward(_heat, heat_target, delta * (1.6 if hot else 0.7))
	# the log ring turns into coals once this batch has burned and the flame is out
	if _lit:
		_set_ring_coals(false)
	elif _had_fire:
		_set_ring_coals(true)
	_fire.visible = _heat > 0.02
	_fire.light_energy = _heat * (1.3 + 0.5 * sin(_t * 11.0) + 0.2 * sin(_t * 23.0))
	_flame.emitting = hot
	# ignition first, bubbling and steam only once the fire has caught
	_steam.emitting = caught
	_boil.emitting = caught
	if _campfire != null:
		_campfire.visible = hot or _heat > 0.02

	_update_swing(delta)
	# the pour: the disc walks up to the new level instead of jumping to it
	if absf(_fill_goal - _fill_frac) > 0.0005:
		var rate := delta / maxf(0.05, GameData.bp("fill_seconds", 1.2))
		_fill_frac = move_toward(_fill_frac, _fill_goal, rate)
		_place_liquid(_fill_col)
	if not hot:
		return

	match state:
		S.BOILING1:
			boil_t += delta
			if boil_t >= GameData.bp("boil1_seconds", 30.0):
				state = S.FOAM
				boil_t = 0.0
				_skim_left = _skim_need()
				_foam.visible = true
				_reset_foam_pose()
				GameState.say("Пошла пена! Снимай черпаком, %d раза за %d с — иначе сусло испортится." % [
					_skim_left, int(GameData.bp("foam_seconds", 10.0))])
		S.FOAM:
			boil_t += delta
			_foam_flip_t += delta
			if _foam_flip_t >= foam_flip_seconds:
				_foam_flip_t = 0.0
				_foam_flip = -_foam_flip
				_pose_foam()
			_foam.position.y = _surface_y() - 0.006 + foam_lift + 0.02 * sin(_t * 3.0)
			_tint_liq(C_MASH.lerp(C_WORT, 0.5 + 0.5 * (boil_t / maxf(0.1, GameData.bp("foam_seconds", 10.0)))))
			if boil_t >= GameData.bp("foam_seconds", 10.0):
				_finish_skim(false)
		S.BOILING2:
			boil_t += delta
			var prog := clampf(boil_t / maxf(0.001, GameData.bp("boil2_seconds", 30.0)), 0.0, 1.0)
			_tint_liq(C_MASH.lerp(C_WORT, prog))
			if boil_t >= GameData.bp("boil2_seconds", 30.0):
				state = S.DRAIN
				_batches_left = int(GameData.bp("buckets_per_kettle", 3.0))
				GameState.say("Сусло готово. Зачерпни %d ведра." % _batches_left)


## One paddle movement in progress. Stirring circles the mash; skimming is a dip
## and lift, so the two read differently from the same model.
func _update_swing(delta: float) -> void:
	if _stir_anim <= 0.0:
		return
	_stir_anim = maxf(0.0, _stir_anim - delta)
	var span := stir_seconds if _swing_kind == "stir" else skim_seconds
	var done := 1.0 - clampf(_stir_anim / maxf(0.01, span), 0.0, 1.0)
	if _ladle_pivot != null:
		if _swing_kind == "skim":
			_ladle_pivot.rotation.x = -0.9 * sin(PI * done)
		else:
			# exactly one lap of the pot per stroke, whatever the stroke length
			_stir_angle += delta * TAU / maxf(0.05, stir_seconds)
			_ladle_pivot.rotation.y = _stir_angle
			# dig the bowl into the mash mid-stroke and lift it on the way round:
			# a flat spin reads as a turntable, not as someone working a paddle
			_ladle_pivot.global_position = _pot_point(_surface_y() + 0.02 - 0.06 * sin(PI * done))
	if _swing_kind == "stir":
		_liq_spin += delta * 5.0
		_apply_liq()
	if _stir_anim <= 0.0:
		_end_swing()
