extends Node
## In-game test for the brewery rules that live OUTSIDE the kettle: yeast may be
## pitched into a cask holding a single bucket (and the keg it yields is scaled
## down), an early pitch cannot be topped up, the bucket survives every pour and
## can be left on the floor, and the player's hands/put-down rules know about
## firewood and the черпак. Builds its own world — no main.tscn.
## Run: Godot --headless --path . res://tests/test_brewprops.tscn

const Barrel := preload("res://scripts/beer/beer_barrel.gd")
const PlayerScript := preload("res://scripts/player.gd")

var checks := 0
var fails := 0


func _expect(ok: bool, what: String) -> int:
	if not ok:
		push_warning("FAIL: " + what)
		return 1
	print("  ok  " + what)
	return 0


func _done() -> void:
	print("== test_brewprops: %d checks, %d failed ==" % [checks, fails])
	get_tree().quit(1 if fails > 0 else 0)


func _ready() -> void:
	GameData.beer_process["ferment_seconds"] = 0.3
	var floor_body := StaticBody3D.new()
	var fs := BoxShape3D.new()
	fs.size = Vector3(40.0, 1.0, 40.0)
	var fc := CollisionShape3D.new()
	fc.shape = fs
	fc.position = Vector3(0, -0.5, 0)
	floor_body.add_child(fc)
	add_child(floor_body)
	var barrel: Node = (load("res://scenes/beer/beer_barrel.tscn") as PackedScene).instantiate()
	add_child(barrel)
	var player: Node = (load("res://scenes/player.tscn") as PackedScene).instantiate()
	add_child(player)
	await get_tree().physics_frame
	await get_tree().physics_frame

	var cap: int = int(barrel.capacity)
	checks += 1; fails += _expect(cap >= 2, "cask capacity is %d buckets" % cap)
	var full_q: float = GameData.bp("wort_quality_good", 0.9)

	# --- empty cask refuses yeast, one bucket does not ---
	GameState.clear_carry()
	GameState.set_carry("yeast")
	barrel.interact(null)
	checks += 1; fails += _expect(barrel.state == Barrel.S.IDLE,
		"yeast into an empty cask is refused")
	GameState.set_carry("wort", "lager", full_q)
	barrel.interact(null)
	checks += 1; fails += _expect(barrel.state == Barrel.S.IDLE and int(barrel.fills_left) == cap - 1,
		"one bucket poured: %d/%d still wanted" % [cap - int(barrel.fills_left), cap])
	checks += 1; fails += _expect(GameState.carry == "bucket",
		"the cask drinks the wort and leaves you the bucket")
	GameState.set_carry("yeast")
	checks += 1; fails += _expect("Всыпать дрожжи в 1/%d" % cap in barrel.get_prompt(),
		"with yeast in hand the prompt offers the early pitch: %s" % barrel.get_prompt())
	GameState.clear_carry()
	GameState.set_carry("yeast")
	barrel.interact(null)
	checks += 1; fails += _expect(barrel.state == Barrel.S.FERMENTING,
		"yeast on a single bucket starts the fermentation")
	checks += 1; fails += _expect(absf(barrel.quality - full_q) < 0.01,
		"early run keeps that bucket's quality: %.2f" % barrel.quality)
	checks += 1; fails += _expect(int(barrel._batches_in) == 1, "run remembers 1 bucket")
	GameState.set_carry("wort", "lager", full_q)
	barrel.interact(null)
	checks += 1; fails += _expect(barrel.state == Barrel.S.FERMENTING and int(barrel.fills_left) == cap - 1,
		"a fermenting cask takes no more wort")

	# --- the small run taps a small keg ---
	for i in 40:
		await get_tree().physics_frame
		if barrel.state == Barrel.S.READY:
			break
	checks += 1; fails += _expect(barrel.state == Barrel.S.READY, "small run fermented")
	GameState.clear_carry()
	barrel.interact(null)
	var base := maxi(1, int(GameData.bp("keg_servings", 6.0)))
	var per_keg := maxi(1, int(GameData.bp("buckets_per_keg", 3.0)))
	var small := clampi(int(round(float(base) / float(per_keg))), 1, base)
	checks += 1; fails += _expect(GameState.carry == "keg" and int(GameState.carry_amount) == small,
		"one bucket yields %d serving(s), not a full keg of %d (got %d)" % [
			small, base, GameState.carry_amount])

	# --- a full cask still yields the whole keg ---
	barrel._reset()
	barrel.receive_wort("lager", full_q)
	checks += 1; fails += _expect(barrel.state == Barrel.S.NEEDS_YEAST, "cheat fill wants yeast too")
	GameState.set_carry("wort", "lager", full_q)
	barrel.interact(null)
	checks += 1; fails += _expect(barrel.state == Barrel.S.NEEDS_YEAST,
		"a full cask refuses another bucket of wort")
	GameState.clear_carry()
	GameState.set_carry("yeast")
	barrel.interact(null)
	checks += 1; fails += _expect(int(barrel._batches_in) == cap, "full run remembers %d buckets" % cap)
	for i in 40:
		await get_tree().physics_frame
		if barrel.state == Barrel.S.READY:
			break
	GameState.clear_carry()
	barrel.interact(null)
	checks += 1; fails += _expect(GameState.carry == "keg" and int(GameState.carry_amount) == base,
		"full cask still taps %d servings (got %d)" % [base, GameState.carry_amount])
	GameState.clear_carry()

	# --- the player's hands know the new carry kinds ---
	checks += 1; fails += _expect(PlayerScript.HEAVY_CARRY.has("wood"),
		"an armful of logs is heavy (walks slow)")
	checks += 1; fails += _expect(PlayerScript.NO_DROP.has("ladle"),
		"the черпак is on the no-drop list")
	GameState.set_carry("wood")
	await get_tree().physics_frame
	checks += 1; fails += _expect(player._prop_wood.visible and not player._prop_keg.visible,
		"armful shows in the hands")
	checks += 1; fails += _expect(player._keg_pivot != null
		and player._keg_pivot.get_child_count() > 0,
		"the cask rides a pivot in its own middle, so it turns in place")
	checks += 1; fails += _expect(GameState.carry_label("wood", "") == "охапка дров",
		"wood reads as firewood on the HUD")
	GameState.set_carry("ladle")
	await get_tree().physics_frame
	checks += 1; fails += _expect(player._prop_ladle.visible, "черпак shows in the hands")
	GameState.set_carry("bucket")
	await get_tree().physics_frame
	checks += 1; fails += _expect(player._prop_bucket.visible and not player._prop_keg.visible,
		"the empty bucket shows in the hands too")
	checks += 1; fails += _expect(GameState.carry_label("bucket", "") == "пустое ведро",
		"and reads as a bucket on the HUD")
	checks += 1; fails += _expect(not PlayerScript.HEAVY_CARRY.has("bucket"),
		"an empty bucket does not slow you down")
	GameState.set_carry("ladle")
	var before := get_tree().get_nodes_in_group("dropped").size()
	player._put_down()
	checks += 1; fails += _expect(GameState.carry == "ladle"
		and get_tree().get_nodes_in_group("dropped").size() == before,
		"G cannot throw the черпак on the floor")
	GameState.set_carry("wood")
	player._put_down()
	var drops := get_tree().get_nodes_in_group("dropped")
	checks += 1; fails += _expect(GameState.carry == "" and drops.size() == before + 1,
		"firewood may still be set down")
	if drops.size() > before:
		var d: Node = drops[drops.size() - 1]
		var bb: AABB = PropFit.aabb_of(d)
		checks += 1; fails += _expect(d.carry_kind == "wood" and bb.size.x > 0.3,
			"the dropped armful uses drova.glb: %.2f m" % bb.size.x)
		d.queue_free()
	GameState.clear_carry()

	# --- the bucket itself is a floor object: set it down, lift it again ---
	GameState.set_carry("bucket")
	player._put_down()
	GameState.set_busy(false)
	var drops2: Array = get_tree().get_nodes_in_group("dropped")
	checks += 1; fails += _expect(GameState.carry == "" and drops2.size() == before + 2,
		"an empty bucket can be left anywhere on the floor")
	if not drops2.is_empty():
		var b: Node = drops2[drops2.size() - 1]
		var vb: AABB = PropFit.aabb_of(b)
		checks += 1; fails += _expect(b.carry_kind == "bucket" and vb.size.x > 0.15,
			"a dropped bucket is vedro.glb, not a box: %.2f m" % vb.size.x)
		GameState.clear_carry()
		b.interact(null)
		checks += 1; fails += _expect(GameState.carry == "bucket",
			"and it comes back into the hands")
		b.queue_free()
	GameState.clear_carry()

	# --- spamming the reach gesture (E on every crank turn) must not walk the arms away ---
	if player != null and player._arms_root != null:
		GameState.set_busy(false)
		var arm0: Vector3 = player._arms_root.position
		for i in 6:
			player._reach()
		await get_tree().create_timer(0.9).timeout
		checks += 1; fails += _expect(player._arms_root.position.distance_to(arm0) < 0.001,
			"repeated reaches come back home (%.3f m off)" % player._arms_root.position.distance_to(arm0))

	# --- a drop at a wall backs off instead of sinking into it, and stands on
	# the floor (the bucket used to be put half a metre UNDER it) ---
	var wall := StaticBody3D.new()
	var ws := BoxShape3D.new()
	ws.size = Vector3(2.0, 1.2, 0.16)
	var wc := CollisionShape3D.new()
	wc.shape = ws
	wall.add_child(wc)
	add_child(wall)
	wall.global_position = player.global_position + Vector3(0, 0.4, -0.6)
	await get_tree().physics_frame
	await get_tree().physics_frame
	GameState.set_carry("bucket")
	player._put_down()
	GameState.set_busy(false)
	var drops3: Array = get_tree().get_nodes_in_group("dropped")
	var wd: Node = drops3[drops3.size() - 1]
	var wa: AABB = PropFit.aabb_of(wd)
	var wbox: AABB = wall.global_transform * AABB(-0.5 * ws.size, ws.size)
	checks += 1; fails += _expect(not wa.intersects(wbox),
		"a drop at a wall backs off: bucket z=%.2f, wall face z=%.2f" % [
			wa.end.z, wbox.position.z])
	checks += 1; fails += _expect(absf(wa.position.y - 0.01) < 0.05,
		"and it stands on the floor, not under it: bottom %.3f" % wa.position.y)
	wall.queue_free()
	wd.queue_free()
	GameState.clear_carry()

	# --- the F3 carry tuner nudges the held prop and can be undone ---
	GameState.set_carry("bucket")
	await get_tree().physics_frame
	player._toggle_tune()
	var holder: Node3D = player._holder_for("bucket")
	var before_pos: Vector3 = holder.position
	var before_rot: Vector3 = holder.rotation
	player._tune_key(KEY_LEFT, false)
	checks += 1; fails += _expect(absf(holder.position.x - (before_pos.x - 0.01)) < 0.0005,
		"F3 tuner slides the held bucket: x %.2f -> %.2f" % [before_pos.x, holder.position.x])
	player._tune_key(KEY_UP, true)
	checks += 1; fails += _expect(holder.rotation.x > before_rot.x + 0.05,
		"Shift+arrow tilts it: %.2f -> %.2f rad" % [before_rot.x, holder.rotation.x])
	player._tune_key(KEY_BACKSPACE, false)
	checks += 1; fails += _expect(holder.position == before_pos and holder.rotation == before_rot,
		"Backspace puts the pose back as it was")
	player._tune_off(false)
	checks += 1; fails += _expect(not player._tune_on and not player._tune_panel.visible,
		"F3 mode closes and shows no panel")
	GameState.clear_carry()

	# --- rolling a keg: no looking up, a slight crouch, and it lies down when dropped ---
	GameState.set_busy(false)
	await get_tree().physics_frame
	player.head.rotation.x = 0.6
	GameState.set_carry("keg")
	checks += 1; fails += _expect(absf(player.head.rotation.x - 0.6) < 0.001,
		"standing still with the cask keeps the look free, up included (%.2f)" % player.head.rotation.x)
	GameState.clear_carry()
	player.head.rotation.x = -0.6
	GameState.set_carry("keg")
	checks += 1; fails += _expect(player.head.rotation.x < -0.5,
		"looking down at the cask is still allowed (%.2f)" % player.head.rotation.x)
	# the F3 freeze only bites while the cask is rolled along
	player.keg_view_lock = true
	player.velocity = Vector3(1.0, 0.0, 0.0)
	player.head.rotation.x = 0.3
	player._clamp_pitch()
	checks += 1; fails += _expect(absf(player.head.rotation.x - deg_to_rad(-11.0)) < 0.001,
		"freeze holds the tilt exactly, up is refused (%.2f)" % player.head.rotation.x)
	player.head.rotation.x = -0.9
	player._clamp_pitch()
	checks += 1; fails += _expect(absf(player.head.rotation.x - deg_to_rad(-11.0)) < 0.001,
		"and down is refused too: gaze stays %.2f" % player.head.rotation.x)
	player.keg_view_pitch_deg = -7000.0
	checks += 1; fails += _expect(absf(player._keg_pitch() - deg_to_rad(-70.0)) < 0.001,
		"junk in the degrees field is clamped to the -70° limit")
	player.keg_view_pitch_deg = -11.0
	var yaw0: float = player.rotation.y
	player.rotation.y = yaw0 + 2.0
	player._clamp_keg_yaw()
	checks += 1; fails += _expect(absf(angle_difference(yaw0, player.rotation.y)
		- deg_to_rad(90.0)) < 0.001,
		"sideways: half a turn each way (%.0f°)" % rad_to_deg(
			angle_difference(yaw0, player.rotation.y)))
	player.rotation.y = yaw0 - 2.0
	player._clamp_keg_yaw()
	checks += 1; fails += _expect(absf(angle_difference(yaw0, player.rotation.y)
		+ deg_to_rad(90.0)) < 0.001, "and the same half-turn to the left")
	player.rotation.y = yaw0 + 0.4
	player._clamp_keg_yaw()
	checks += 1; fails += _expect(absf(angle_difference(yaw0, player.rotation.y) - 0.4) < 0.001,
		"turning less than half stays where you look")
	var tilt0: float = player.keg_view_pitch_deg
	player._tune_key(KEY_PERIOD, false)
	checks += 1; fails += _expect(player.keg_view_pitch_deg > tilt0,
		"F3 «.» raises the frozen tilt, in degrees: %.0f -> %.0f" % [tilt0, player.keg_view_pitch_deg])
	var yaw_lim0: float = player.keg_view_yaw_deg
	player._tune_key(KEY_COMMA, true)
	checks += 1; fails += _expect(player.keg_view_yaw_deg < yaw_lim0,
		"Shift+«,» narrows the sector: %.0f° -> %.0f°" % [yaw_lim0, player.keg_view_yaw_deg])
	player._tune_key(KEY_SLASH, false)
	checks += 1; fails += _expect(not player.keg_view_lock, "«/» turns the freeze off")
	player.head.rotation.x = 0.5
	player._clamp_pitch()
	checks += 1; fails += _expect(player.head.rotation.x <= 0.001,
		"rolling with the freeze off: the old rule returns (up refused)")
	# standing still: the upper rack tiers must be aimable, sector or not
	player.keg_view_lock = true
	player.velocity = Vector3.ZERO
	player.head.rotation.x = 0.7
	player._clamp_pitch()
	player.rotation.y = yaw0 + 2.0
	player._clamp_keg_yaw()
	checks += 1; fails += _expect(player.head.rotation.x > 0.6
		and absf(angle_difference(yaw0, player.rotation.y) - 2.0) < 0.001,
		"standing still frees the gaze: up allowed, the sector does not bite")
	player.rotation.y = yaw0
	player.head.rotation.x = 0.0
	player.keg_view_lock = false
	player.keg_view_pitch_deg = -11.0
	player.keg_view_yaw_deg = 90.0
	player.rotation.y = yaw0
	for i in 30:
		await get_tree().physics_frame
	checks += 1; fails += _expect(player._crouch > player.keg_crouch * 0.85,
		"rolling the cask puts you into a slight crouch: %.3f m" % player._crouch)
	checks += 1; fails += _expect(player.camera.position.y < player._cam_base_y
		- player.keg_crouch * 0.8,
		"the eyes drop with the crouch: %.3f -> %.3f" % [
			player._cam_base_y, player.camera.position.y])
	player._put_down()
	GameState.set_busy(false)
	var drops4: Array = get_tree().get_nodes_in_group("dropped")
	var kd: Node = drops4[drops4.size() - 1]
	checks += 1; fails += _expect(GameState.carry == "" and kd.carry_kind == "keg",
		"G sets the cask down")
	var kb: AABB = PropFit.aabb_of(kd)
	var klong := maxf(kb.size.x, kb.size.z)
	checks += 1; fails += _expect(kb.size.y < 0.43 and klong > 0.44,
		"it stays lying on its side: %.2f m tall, %.2f m long" % [kb.size.y, klong])
	checks += 1; fails += _expect(absf(kb.position.y - 0.01) < 0.06,
		"and rests on the floor, bottom %.3f" % kb.position.y)
	kd.queue_free()
	for i in 30:
		await get_tree().physics_frame
	checks += 1; fails += _expect(player._crouch < 0.02,
		"hands free — the player straightens up: %.3f m" % player._crouch)
	player.head.rotation.x = 0.4
	player._clamp_pitch()
	checks += 1; fails += _expect(player.head.rotation.x > 0.3,
		"without the cask the view may rise again (%.2f)" % player.head.rotation.x)
	player.head.rotation.x = 0.0
	GameState.clear_carry()
	_done()
