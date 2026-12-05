extends CharacterBody3D

const WALK_SPEED := 3.2
const MOUSE_SENSITIVITY := 0.0025
const PITCH_LIMIT := deg_to_rad(70.0)
const INTERACT_RANGE := 2.2
const CARRY_SPEED_MULT := 0.55   # KCD-style: hauling a sack/bucket slows you
const FLY_SPEED := 6.0
const BUCKET_MODEL := "res://assets/models/vedro.glb"
const MUG_MODEL := "res://assets/models/krushka.glb"
const KEG_MODEL := "res://assets/models/superboshka.glb"
const WOOD_MODEL := "res://assets/models/drova.glb"
const LADLE_MODEL := "res://assets/models/mernaia_loshka.glb"
const ROD_MODEL := "res://assets/models/UDOSHKA.glb"
## The bag the malt is carried in, by grain: the lager is the barley bag, the
## ale the hop bag. One bag per style, so the shoulder matches the pile.
const SACK_MODELS := {
	"lager": "res://assets/models/hmel2.glb",
	"dark_ale": "res://assets/models/hmel1.glb",
}
const SACK_MODEL := "res://assets/models/ALT_HMEL.glb"   # unknown grain fallback
const SACK_OLD := "res://assets/models/meshok.glb"       # untextured, fallback only
const HONEY_MODEL := "res://assets/models/openboshka.glb"  # медовуха: open cask, not a bag
const ARMS_MODEL := "res://assets/models/arms2.glb"
const MUG_VM_H := 0.12   # the mug held up to the keg tap, metres
const WOOD_VM := 0.5     # an armful of firewood
const LADLE_VM := 0.46   # a черпак held like a mug
const ROD_VM := 1.0      # двенадцать пядей удочки, held like the ladle
const SACK_VM := 0.5     # the malt sack slung over the shoulder
const Dropped := preload("res://scripts/dropped_prop.gd")
const DialogStyle := preload("res://scripts/ui/dialog_style.gd")
# A scoop of yeast or a mug is light; sacks, buckets, firewood and full kegs are not.
const HEAVY_CARRY := ["malt", "water", "wort", "keg", "wood"]
# Workshop tools belong on the rack, not on the tavern floor.
const NO_DROP := ["ladle", "rod"]

@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera3D


var _focus: Interactable = null
var _aim_point := Vector3.ZERO   # where the crosshair actually landed last frame
var _fly := false                # cheat free-fly: no gravity, but still collides
var _fly_vm_top := false         # viewmodel left standing in the world while flying
var _fly_vm_xform := Transform3D.IDENTITY
var _fly_prev_mode := Node.PROCESS_MODE_INHERIT

# first-person viewmodel: the player's arms from arms2.glb (two separate hand
# meshes, one holder each so the viewport and F3 tune them independently) plus
# a carried prop (sack on the shoulder, bucket in the hands, yeast scoop in the
# left hand). Camera sways/bobs while carrying, like walking heavy.
var _vm: Node3D
var _arms_root: Node3D = null
var _scene_hand_l: Node3D = null   # scene-authored hands; their transforms are the spec
var _scene_hand_r: Node3D = null
# Viewmodel hands press against the world instead of poking through it: the
# front corners of each arm are cast from the eye and the hand is pulled back
# toward the body until it rests on whatever is closer (walls, bench props).
const HAND_CLIP_MARGIN := 0.05
const HAND_CLIP_MIN := 0.3   # never vanish into the face completely
var _hand_clip := [1.0, 1.0]      # smoothed safe fraction per hand
var _hand_probe := [[], []]       # holder-local probe points (arm front face)
var _hand_home := [Vector3.ZERO, Vector3.ZERO]   # unclamped pose position
var _hand_base_l := Transform3D.IDENTITY   # scene pose: what untuned carry states show
var _hand_base_r := Transform3D.IDENTITY
var _hand_l: MeshInstance3D
var _hand_r: MeshInstance3D
var _hold_k := 1.0
## The reach-the-shelf animation moves this holder, so the whole arm extends
## rather than a held box sliding around. Size, depth and turn are exports: the
## glb's own proportions decide what looks right, and only you can see that.
@export var reach_forward := 0.26  # how far the arm shoots out when you take
@export var reach_side := 0.10
var _prop_sack: Node3D
var _sack_anchor: Node3D
var _sack_rest := Transform3D.IDENTITY
var _sack_model: Node3D
var _sack_box: MeshInstance3D
var _sack_style := ""
var _prop_honey: Node3D
var _honey_anchor: Node3D
var _prop_bucket: Node3D
var _bucket_rest := Transform3D.IDENTITY
## The sack rides ON THE SHOULDER by its grip, not in front of the chest: raise
## sack_pos.y until the burlap sits at the eye's right, and tilt sack_tilt to lean
## it into the neck. The bucket is held LOW and tipped toward the eye so you can
## see the water/wort inside it instead of the outside of the staves.
## Where each carried thing sits in front of the camera, in metres, relative to
## the viewmodel. Select the Player node in the hall, open the "Carry pose"
## group in the Inspector and drag the numbers: x = right, y = up, z = back
## (negative z is forward). Tilt is the holder's rotation, in radians.
@export_group("Carry pose")
@export var sack_pos := Vector3(0.40, 0.02, -0.42)
@export var sack_tilt := Vector3(-0.18, 0.0, -0.62)
## Мёд для медовухи носят открытой бочкой, а не мешком: её собственная посадка
## и размер, чтобы подогнать под руку. F3 при мёде в руках настраивает бочку.
@export var honey_pos := Vector3(0.20, -0.38, -0.52)
@export var honey_tilt := Vector3(-0.25, 0.0, 0.12)
@export var honey_size := 0.46
@export var bucket_pos := Vector3(0.0, -0.40, -0.52)
@export var bucket_tilt_x := -0.42   # tip the mouth toward the eye: contents visible
@export var pour_tilt_x := -1.15     # how far the bucket turns over the pot
@export var pour_seconds := 1.2
## Вода в ведре В РУКАХ (сам «кусок воды»): радиус — доля узкой стороны ведра,
## линия воды — доля высоты модели, толщина диска — метры. Меняются на лету и из
## Инспектора, и из тюнера колодца (H → Tab «ВОДА В ВЕДРЕ»).
@export var bucket_water_r_frac := 0.36: set = _set_water_r_frac
@export var bucket_water_top_frac := 0.82: set = _set_water_top_frac
@export var bucket_water_disc_h := 0.012: set = _set_water_disc_h
@export var wood_pos := Vector3(0.0, -0.36, -0.56)
@export var wood_tilt := Vector3(0.35, 0.0, 0.0)
## The cask is tipped onto its chime and rolled; the tilt keeps it off the floor.
@export var keg_pos := Vector3(0.04, -0.46, -0.60)
@export var keg_tilt := Vector3(-0.5, 0.0, 0.12)
@export var keg_roll_speed := 3.4
## A keg hugged in both arms, metres. In game the F3 tuner scales the carried
## prop with `-` / `=` on top of this.
@export var keg_size := 0.3
## Насколько игрок приседает, катая кег: глаза опускаются на столько метров.
@export var keg_crouch := 0.16
## Пока кег КАТИТСЯ (ты идёшь), взгляд заморожен: камера держит ровно наклон
## keg_view_pitch_deg (вверх и вниз не крутится), а вбок — не дальше
## keg_view_yaw_deg от направления, с которого начал катить. Стоишь на месте —
## камера свободная, чтобы целиться в верхние ярусы стеллажа. ОБЕ — В ГРАДУСАХ.
## В F3: «,»/«.» — наклон, Shift+«,»/«.» — сектор, «/» — вкл/выкл.
@export var keg_view_lock := false
@export_range(-70.0, 70.0, 1.0) var keg_view_pitch_deg := -11.0
@export_range(0.0, 180.0, 1.0) var keg_view_yaw_deg := 90.0
var _prop_yeast: MeshInstance3D
var _prop_ing: Node3D
var _ing_cache := {}
var _bucket_mesh: MeshInstance3D
var _bucket_fill: MeshInstance3D
var _fill_base := Vector2.ZERO
var _prop_mug: Node3D
var _mug_beer: MeshInstance3D
var _mug_foam: MeshInstance3D
var _mug_mat: StandardMaterial3D
var _mug_hidden := false   # the keg owns the mug while it pours
var _prop_keg: Node3D
var _prop_wood: Node3D
var _prop_ladle: Node3D
var _prop_rod: Node3D
## The flask the brew is drained into. The node and its model live in
## player.tscn (FlaskPour under the body) so the pour motion is drawn in the
## AnimationPlayer: the game only shows it and plays "flask_pour", never
## poses it by code.
var _prop_flask: Node3D
var _flask_rest := Transform3D.IDENTITY
var _flask_anim: AnimationPlayer
var _flask_tw: Tween
## Where the drain starts is tuned live at the alchemy pot (U → «СЛИВ»): the
## designer's clip plays unchanged, only its FlaskPour tracks shift by this
## offset in body space, so the glass begins exactly over the author's pot.
var flask_pour_offset := Vector3.ZERO
var _flask_lib: AnimationLibrary
const FLASK_TUNE_FILE := "user://alchemy_tune.cfg"
## While the designer's pour plays, the view belongs to the animation: mouse
## look, body turning and breathing sway are off, so keyed Player/Head/Camera
## tracks land exactly; the resting pose comes back when the pour ends.
var _pose_lock := false
var _pose_body := Transform3D.IDENTITY
var _pose_head := Transform3D.IDENTITY
var _pose_cam := Transform3D.IDENTITY
var _pose_nodes := {}    # every node the clip keys -> its transform at pose start
var _bob_t := 0.0
var _cam_base_y := 0.0   # высота глаз из сцены, покачивание пляшет вокруг неё
var _crouch := 0.0       # текущий присед: 0 — стоим, keg_crouch — с кегом
var _keg_yaw0 := 0.0     # куда смотрел, когда начал катить кег: середина сектора
var _keg_lock_was := false   # прошлый кадр: кег катился (фиксация взгляда)
var _sway_y := 0.0       # текущие амплитуды, плавно едут между режимами
var _sway_roll := 0.0
var _sway_x := 0.0

## Camera sway knobs (Inspector → Player → Camera sway). Idle is the calm
## breathing roll/side drift, walking is the step bob, and the heavy set is the
## old walking sway halved — the user asked for hauling to read "в 2 раза слабее".
@export_group("Camera sway")
@export var sway_idle_y := 0.015      # vertical breathing, metres
@export var sway_idle_roll := 0.018   # roll, radians
@export var sway_idle_x := 0.008      # side-to-side drift, metres
@export var sway_idle_speed := 0.5    # breathing pace
@export var sway_walk_y := 0.022
@export var sway_walk_roll := 0.012
@export var sway_heavy_y := 0.03      # was 0.06
@export var sway_heavy_roll := 0.03   # was 0.06
@export var sway_heavy_vm_x := 0.015  # was 0.03


func _ready() -> void:
	add_to_group("player")
	_cam_base_y = camera.position.y
	_set_captured(true)
	_build_viewmodel()
	_capture_hand_base()
	_load_carry_pose()
	call_deferred("_setup_hand_clip")
	GameState.carry_changed.connect(_on_carry_changed)
	_on_carry_changed(GameState.carry, GameState.carry_style)


func _make_vm_box(w: float, h: float, d: float, color: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(w, h, d)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	return mi


func _build_viewmodel() -> void:
	# VM / Arms / ArmsModel live in player.tscn so his transform is editable in
	# the editor viewport; the fallback nodes only exist for bare scenes.
	_vm = camera.get_node_or_null("VM")
	if _vm == null:
		_vm = Node3D.new()
		_vm.name = "VM"
		camera.add_child(_vm)
	# everything the eye sees of the body hangs off one holder so the reach
	# animation moves the arms and whatever they hold together
	_arms_root = _vm.get_node_or_null("Arms")
	if _arms_root == null:
		_arms_root = Node3D.new()
		_arms_root.name = "Arms"
		_vm.add_child(_arms_root)
	# two blocky forearms poking into the bottom of the view
	_hand_l = _make_vm_box(0.11, 0.13, 0.34, Color(0.45, 0.3, 0.2))
	_hand_l.position = Vector3(-0.26, -0.3, -0.5)
	_hand_l.rotation.x = -0.35
	_arms_root.add_child(_hand_l)
	_hand_r = _make_vm_box(0.11, 0.13, 0.34, Color(0.45, 0.3, 0.2))
	_hand_r.position = Vector3(0.26, -0.3, -0.5)
	_hand_r.rotation.x = -0.35
	_arms_root.add_child(_hand_r)
	# the real arms (HandL/HandR in player.tscn); the boxes stay for the pose
	# maths and are hidden the moment the model is there
	_attach_arms()
	# a malt sack slung over the right shoulder: the textured ALT_HMEL.glb in the
	# hand, the burlap box only a fallback when the model is missing
	_prop_sack = Node3D.new()
	_vm.add_child(_prop_sack)
	var sack_anchor := Node3D.new()
	sack_anchor.position = sack_pos
	sack_anchor.rotation = sack_tilt
	_prop_sack.add_child(sack_anchor)
	_sack_anchor = sack_anchor
	_sack_rest = sack_anchor.transform
	var sack := _make_vm_box(0.34, 0.44, 0.3, Color(0.5, 0.4, 0.24))
	sack_anchor.add_child(sack)
	_attach_sack_model(sack_anchor, sack)
	_prop_sack.visible = false
	# honey brew rides in an open cask of its own — separate holder, separate pose
	_prop_honey = Node3D.new()
	_vm.add_child(_prop_honey)
	_honey_anchor = Node3D.new()
	_honey_anchor.position = honey_pos
	_honey_anchor.rotation = honey_tilt
	_prop_honey.add_child(_honey_anchor)
	_attach_honey_model()
	_prop_honey.visible = false
	# a bucket held in both hands (water or wort)
	_prop_bucket = Node3D.new()
	_prop_bucket.position = bucket_pos
	_prop_bucket.rotation.x = bucket_tilt_x
	_vm.add_child(_prop_bucket)
	_attach_bucket_model()
	_bucket_rest = _prop_bucket.transform
	_prop_bucket.visible = false
	# the flask stands in player.tscn so its pour can be keyed in the editor;
	# until someone draws "flask_pour", flask_pose lifts it with a plain tween
	_prop_flask = get_node_or_null("FlaskPour") as Node3D
	if _prop_flask == null:
		_prop_flask = _vm.get_node_or_null("FlaskPour") as Node3D
	if _prop_flask != null:
		_flask_rest = _prop_flask.transform
		_prop_flask.visible = false
	_flask_anim = _vm.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if _flask_anim != null:
		_flask_anim.animation_finished.connect(_on_flask_anim_finished)
	_load_flask_offset()
	# the editor-only pour reference (kettle ghost + spout mark) must never
	# reach the game viewport
	var pour_ref := camera.get_node_or_null("PourRef") as Node3D
	if pour_ref != null:
		pour_ref.visible = false
	# a scoop of yeast in the right hand (light, so it does not slow you down)
	_prop_yeast = _make_vm_box(0.17, 0.13, 0.17, Color(0.86, 0.8, 0.55))
	_prop_yeast.position = Vector3(0.24, -0.28, -0.5)
	_prop_yeast.rotation = Vector3(0.3, 0.0, -0.4)
	_prop_yeast.visible = false
	_vm.add_child(_prop_yeast)
	# a bench ingredient pinched in the right hand (whatever the style id points at)
	_prop_ing = Node3D.new()
	_prop_ing.position = Vector3(0.24, -0.26, -0.5)
	_prop_ing.visible = false
	_arms_root.add_child(_prop_ing)   # rides along when the arm reaches out
	_attach_mug_prop()
	_attach_keg_prop()
	_attach_work_props()


## An armful of logs across both forearms and a черпак gripped like a mug — the
## two props the brewery rack and the wood pile hand you.
func _attach_work_props() -> void:
	_prop_wood = Node3D.new()
	_prop_wood.position = wood_pos
	_prop_wood.rotation = wood_tilt
	_prop_wood.visible = false
	_vm.add_child(_prop_wood)
	if ResourceLoader.exists(WOOD_MODEL):
		var scene: PackedScene = load(WOOD_MODEL)
		if scene != null:
			var m := scene.instantiate() as Node3D
			if m != null:
				_prop_wood.add_child(m)
				PropFit.fit(m, _prop_wood, WOOD_VM)
	_prop_ladle = Node3D.new()
	_prop_ladle.position = Vector3(0.26, -0.38, -0.5)
	_prop_ladle.visible = false
	_vm.add_child(_prop_ladle)
	if ResourceLoader.exists(LADLE_MODEL):
		var scene2: PackedScene = load(LADLE_MODEL)
		if scene2 != null:
			var m2 := scene2.instantiate() as Node3D
			if m2 != null:
				_prop_ladle.add_child(m2)
				PropFit.fit(m2, _prop_ladle, LADLE_VM)
				m2.rotation.x = deg_to_rad(-115.0)   # handle back toward the eye
	_prop_rod = Node3D.new()
	_prop_rod.position = Vector3(0.26, -0.38, -0.5)
	_prop_rod.visible = false
	_vm.add_child(_prop_rod)
	if ResourceLoader.exists(ROD_MODEL):
		var scene3: PackedScene = load(ROD_MODEL)
		if scene3 != null:
			var m3 := scene3.instantiate() as Node3D
			if m3 != null:
				_prop_rod.add_child(m3)
				PropFit.fit(m3, _prop_rod, ROD_VM)
				m3.rotation.x = deg_to_rad(-115.0)   # handle back toward the eye


## A mug hooked over the right forearm; when it holds beer an unshaded column
## and a foam head appear inside it, tinted by the batch quality.
func _attach_mug_prop() -> void:
	_prop_mug = Node3D.new()
	_prop_mug.position = Vector3(0.24, -0.4, -0.52)
	_prop_mug.visible = false
	_vm.add_child(_prop_mug)
	if ResourceLoader.exists(MUG_MODEL):
		var scene: PackedScene = load(MUG_MODEL)
		if scene != null:
			var m := scene.instantiate() as Node3D
			if m != null:
				_prop_mug.add_child(m)
				PropFit.fit(m, _prop_mug, MUG_VM_H, true)
	_mug_beer = _vm_cylinder(MUG_VM_H * 0.3, MUG_VM_H * 0.74, Color(0.84, 0.58, 0.16))
	_mug_beer.position = Vector3(0, MUG_VM_H * 0.56, 0)
	_mug_beer.visible = false
	_prop_mug.add_child(_mug_beer)
	_mug_foam = _vm_cylinder(MUG_VM_H * 0.34, 0.014, Color(0.95, 0.92, 0.8))
	_mug_foam.position = Vector3(0, MUG_VM_H * 0.94, 0)
	_mug_foam.visible = false
	_prop_mug.add_child(_mug_foam)


## A keg is not hugged like a sack: it is tipped onto its chime and ROLLED along
## in front of you, so the cask turns as you walk.
var _keg_roll := 0.0
var _keg_rest := Transform3D.IDENTITY
var _keg_pivot: Node3D = null   # the cask's own middle: it turns in place


func _attach_keg_prop() -> void:
	_prop_keg = Node3D.new()
	_prop_keg.position = keg_pos
	_prop_keg.rotation = keg_tilt
	_prop_keg.visible = false
	_vm.add_child(_prop_keg)
	_keg_rest = _prop_keg.transform
	if ResourceLoader.exists(KEG_MODEL):
		var scene: PackedScene = load(KEG_MODEL)
		if scene != null:
			var m := scene.instantiate() as Node3D
			if m != null:
				_prop_keg.add_child(m)
				PropFit.fit(m, _prop_keg, keg_size)
				# it was seated on its bottom; the roll must turn it about its
				# own middle or the cask sweeps around a point under it
				var bb := PropFit.aabb_of(m)
				_keg_pivot = Node3D.new()
				_keg_pivot.position = _prop_keg.to_local(bb.get_center())
				_prop_keg.add_child(_keg_pivot)
				m.reparent(_keg_pivot, true)


func _vm_cylinder(r: float, h: float, c: Color) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = r
	mesh.bottom_radius = r
	mesh.height = h
	mesh.radial_segments = 10
	mesh.rings = 1
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = c
	mi.material_override = mat
	return mi


## While a keg pours into the mug, the mug exists in world space under the tap;
## the hand shows an empty grip instead of a second mug.
func set_mug_hidden(v: bool) -> void:
	_mug_hidden = v
	var holding := GameState.carry == "mug" or GameState.carry == "beer_mug" \
		or GameState.carry == "dirty_mug"
	if _prop_mug != null:
		_prop_mug.visible = holding and not v
		_mug_beer.visible = GameState.carry == "beer_mug" and not v
		_mug_foam.visible = GameState.carry == "beer_mug" and not v


## The player's own hands. In player.tscn they are two real nodes
## (Head/Camera3D/VM/Arms/HandL, HandR), each holding one hand mesh of
## arms2.glb: their transforms in the editor ARE the look and are never
## refitted or moved from code. The exports below only place the model when a
## scene arrives without them.
@export_group("Arms viewmodel")
@export var arms_model_path := ARMS_MODEL
@export var arms_size := 0.7         # across the screen, metres
@export var arms_pos := Vector3(0.0, -0.15, -0.42)
@export var arms_rot_deg := Vector3(-12.0, 180.0, 0.0)


func _attach_arms() -> void:
	if _arms_root == null:
		return
	_hand_l.visible = false
	_hand_r.visible = false
	_attach_hand_holders()
	if _scene_hand_l != null and _scene_hand_r != null:
		return
	var m := _arms_root.get_node_or_null("ArmsModel") as Node3D
	if m == null:
		if not ResourceLoader.exists(arms_model_path):
			return
		var scene: PackedScene = load(arms_model_path)
		if scene == null:
			return
		m = scene.instantiate() as Node3D
		if m == null:
			return
		m.name = "ArmsModel"
		_arms_root.add_child(m)
		PropFit.fit(m, _arms_root, arms_size)
		m.rotation_degrees = arms_rot_deg
		m.position = arms_pos


## Scene hands arrive as two plain holders (HandL, HandR), each carrying its
## own single-arm mesh (assets/meshes/arm_left.tres / arm_right.tres), so the
## viewport shows exactly what the game shows and each hand has its own gizmo.
## A holder that still instances the whole arms2.glb pair falls back to the
## isolation below — otherwise the view holds two pairs of hands.
func _attach_hand_holders() -> void:
	_scene_hand_l = _arms_root.get_node_or_null("HandL") as Node3D
	_scene_hand_r = _arms_root.get_node_or_null("HandR") as Node3D
	_isolate_arm(_scene_hand_l, true)
	_isolate_arm(_scene_hand_r, false)


## arms2.glb holds both arms as two meshes: Cube at -x (left), Cube_001 at +x
## (right). A holder with a single mesh is already a per-hand model and is left
## untouched; a holder with the whole pair keeps only its own side.
func _isolate_arm(holder: Node3D, left_side: bool) -> void:
	if holder == null:
		return
	var meshes := holder.find_children("*", "MeshInstance3D", true, false)
	if meshes.size() < 2:
		return
	for mi in meshes:
		var c: Vector3 = holder.to_local(PropFit.world_aabb(mi).get_center())
		(mi as MeshInstance3D).visible = (c.x < 0.0) == left_side


## A short arm extension: the whole arm goes out toward the shelf and back, and
## whatever is in the hand rides along with it. Re-entrant on purpose: E is
## pressed every 0.12 s while cranking the well, and a fresh tween used to take
## the mid-flight position as "home", so each press pushed the arms further
## right and away. The home is captured once, and a new reach restarts from it.
var _reach_tw: Tween = null
var _arms_home := Vector3.ZERO
var _arms_home_set := false


func _reach() -> void:
	if _vm == null or GameState.busy:
		return
	if _reach_tw != null and _reach_tw.is_valid():
		_reach_tw.kill()
	var secs := GameData.al("lift_seconds", 0.55) * 0.5
	_reach_tw = create_tween()
	if _arms_root != null:
		if not _arms_home_set:
			_arms_home = _arms_root.position
			_arms_home_set = true
		_arms_root.position = _arms_home
		var out := _arms_home + Vector3(reach_side, -0.04, -reach_forward)
		_reach_tw.tween_property(_arms_root, "position", out, secs)
		_reach_tw.parallel().tween_property(_arms_root, "rotation:x", -0.22, secs)
		_reach_tw.tween_property(_arms_root, "position", _arms_home, secs)
		_reach_tw.parallel().tween_property(_arms_root, "rotation:x", 0.0, secs)
		return
	_reach_tw.tween_property(_hand_r, "rotation:x", -1.15, secs)
	_reach_tw.parallel().tween_property(_hand_r, "position", Vector3(0.16, -0.24, -0.66), secs)
	_reach_tw.tween_property(_hand_r, "rotation:x", -0.35, secs)
	_reach_tw.parallel().tween_property(_hand_r, "position", Vector3(0.26, -0.3, -0.5), secs)


## The pour: the bucket lifts over the pot, turns mouth-down, holds there while
## the kettle's disc rises, then comes back to the low carrying pose. The body
## and the gaze are pinned for the whole tilt: mid-pour walking (or a mouse
## flick) used to drag the bucket off the pot.
var _pour_lock := false
var _pour_left := 0.0


func pour_pose(secs := -1.0) -> void:
	if _vm == null or _prop_bucket == null:
		return
	var t := pour_seconds if secs < 0.0 else secs
	_pour_lock = true
	_pour_left = maxf(_pour_left, t)
	# the hands already report an empty bucket: keep the water drawn until the
	# bucket actually comes back upright, or the pour shows nothing leaving it
	var had_fill := _bucket_fill != null and _bucket_fill.visible
	if _bucket_fill != null:
		_bucket_fill.visible = true
	_prop_bucket.visible = true
	var up := _bucket_rest
	up.origin += Vector3(0.0, 0.16, -0.10)
	var over := up
	over.basis = Basis(Vector3.RIGHT, pour_tilt_x) * _bucket_rest.basis
	var tw := create_tween()
	tw.tween_property(_prop_bucket, "transform", over, t * 0.25)
	tw.tween_interval(t * 0.5)
	tw.tween_property(_prop_bucket, "transform", _bucket_rest, t * 0.25)
	tw.tween_callback(func() -> void:
		if _bucket_fill != null:
			_bucket_fill.visible = had_fill and GameState.carry == "water")


## The flask comes up to the kettle while the brew runs into it. The poses are
## the designer's: draw "flask_pour" on VM/AnimationPlayer and key FlaskPour.
## secs is the fallback duration for the plain lift until that animation exists.
## aim is the world point the pour belongs to (the kettle); body turns to it.
func flask_pose(secs := -1.0, aim := Vector3.INF) -> bool:
	if _prop_flask == null:
		return false
	var t := secs if secs > 0.0 else GameData.al("drain_seconds", 1.6)
	_prop_flask.visible = true
	if _flask_anim != null and _flask_anim.has_animation(&"flask_pour"):
		_take_pose_lock()
		_aim_pour(aim)
		# a preview may have frozen the clip at speed 0: the real pour runs
		_flask_anim.speed_scale = 1.0
		_flask_anim.play(_flask_clip())
		_flask_anim.seek(0.0, true)
		return true
	if _flask_tw != null:
		_flask_tw.kill()
	var over := _flask_rest
	over.origin += Vector3(-0.06, 0.30, -0.06)
	over.basis = Basis(Vector3.RIGHT, 2.4) * _flask_rest.basis
	_flask_tw = create_tween()
	_flask_tw.tween_property(_prop_flask, "transform", over, t * 0.3)
	_flask_tw.tween_interval(t * 0.4)
	_flask_tw.tween_property(_prop_flask, "transform", _flask_rest, t * 0.3)
	_flask_tw.tween_callback(func() -> void:
		if _prop_flask != null:
			_prop_flask.visible = false)
	return true


## The clip's name: with a tuned start the base clip is copied once and its
## FlaskPour position keys are shifted by the offset — the drawn motion is
## untouched, the whole pour just begins from a corrected spot.
func _flask_clip() -> StringName:
	if _flask_anim == null or flask_pour_offset.is_zero_approx():
		return &"flask_pour"
	if _flask_lib == null:
		var src := _flask_anim.get_animation(&"flask_pour")
		if src == null:
			return &"flask_pour"
		var a := src.duplicate() as Animation
		for t in a.get_track_count():
			var p := str(a.track_get_path(t))
			if not p.contains("FlaskPour:position:"):
				continue
			var d := flask_pour_offset.z
			if p.ends_with(":x"):
				d = flask_pour_offset.x
			elif p.ends_with(":y"):
				d = flask_pour_offset.y
			for k in a.track_get_key_count(t):
				# bezier keys read as [value, in-handles..., out-handles...]:
				# only the value moves, the handles keep the drawn timing
				var kv: PackedFloat32Array = a.track_get_key_value(t, k)
				kv[0] += d
				a.track_set_key_value(t, k, kv)
		_flask_lib = AnimationLibrary.new()
		_flask_lib.add_animation(&"flask_pour", a)
		if _flask_anim.has_animation_library(&"tuned"):
			_flask_anim.remove_animation_library(&"tuned")
		_flask_anim.add_animation_library(&"tuned", _flask_lib)
	return &"tuned/flask_pour"


## The alchemy tuner (U → «СЛИВ») moves the start of the drain; the next play
## and the held preview pick the change up immediately.
func set_flask_offset(v: Vector3) -> void:
	if v.is_equal_approx(flask_pour_offset):
		return
	flask_pour_offset = v
	_flask_lib = null


## Freeze the clip's first frame over the aim point so the start of the drain
## can be lined up with the pot while the knobs are turned.
func flask_preview(aim := Vector3.INF) -> bool:
	if _prop_flask == null:
		return false
	_prop_flask.visible = true
	if _flask_anim == null or not _flask_anim.has_animation(&"flask_pour"):
		var tr := _flask_rest
		tr.origin += flask_pour_offset
		_prop_flask.transform = tr
		return false
	_take_pose_lock()
	_aim_pour(aim)
	_flask_anim.play(_flask_clip())
	_flask_anim.seek(0.0, true)
	_flask_anim.speed_scale = 0.0   # hold the first frame while the knobs turn
	return true


func _load_flask_offset() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(FLASK_TUNE_FILE) != OK:
		return
	flask_pour_offset = Vector3(
		float(cfg.get_value("pour", "x", 0.0)),
		float(cfg.get_value("pour", "y", 0.0)),
		float(cfg.get_value("pour", "z", 0.0)))


## The pour is over: nothing of the flask may hang in the air, whatever the
## animation was doing, and the view goes back to where the player stood.
func flask_pose_end() -> void:
	_release_pose_lock()
	if _prop_flask == null:
		return
	if _flask_anim != null and str(_flask_anim.current_animation).ends_with("flask_pour"):
		_flask_anim.stop()
		_flask_anim.speed_scale = 1.0
	if _flask_tw != null:
		_flask_tw.kill()
		_flask_tw = null
	_prop_flask.visible = false
	_prop_flask.transform = _flask_rest


## The animation owns the gaze for the length of the pour. The collision body
## is already frozen by GameState.busy; here the mouse and the sway stop
## writing over the keyed tracks.
func _take_pose_lock() -> void:
	if _pose_lock:
		return
	_pose_lock = true
	_pose_body = transform
	_pose_head = head.transform if head != null else Transform3D.IDENTITY
	_pose_cam = camera.transform if camera != null else Transform3D.IDENTITY
	_pose_nodes.clear()
	if _flask_anim == null or _vm == null:
		return
	var anim := _flask_anim.get_animation("flask_pour")
	if anim == null:
		return
	for i in anim.get_track_count():
		var rel := str(anim.track_get_path(i)).split(":")[0]
		var n := _vm.get_node_or_null(NodePath(rel))
		if n is Node3D and not _pose_nodes.has(n):
			_pose_nodes[n] = (n as Node3D).transform


## The clip is drawn in body space: from any heading the hands and the camera
## play it the same. So the body only turns toward the kettle — the world
## anchor the designer drew the pour over — and the flask, being a child of
## this body, turns with it. The head goes level, as in the editor: the clip's
## camera keys assume it, otherwise a glance down at the pot tilts the pour.
func _aim_pour(aim := Vector3.INF) -> void:
	if head != null:
		head.rotation.x = 0.0
	if camera == null or aim == Vector3.INF:
		return
	var dir := aim - camera.global_position
	dir.y = 0.0
	if Vector2(dir.x, dir.z).length() < 0.001:
		return
	rotation.y = atan2(-dir.x, -dir.z)


func _release_pose_lock() -> void:
	if not _pose_lock:
		return
	_pose_lock = false
	transform = _pose_body
	if head != null:
		head.transform = _pose_head
	if camera != null:
		camera.transform = _pose_cam
	# hands and flask would otherwise freeze in the clip's last frame
	for n in _pose_nodes.keys():
		if is_instance_valid(n):
			(n as Node3D).transform = _pose_nodes[n]
	_pose_nodes.clear()


func _on_flask_anim_finished(anim: StringName) -> void:
	if str(anim).ends_with("flask_pour"):
		_release_pose_lock()
		if _prop_flask != null:
			_prop_flask.visible = false


## The dump: the sack comes off the shoulder and tips its mouth over the pot.
func dump_pose(secs := 1.0) -> void:
	if _vm == null:
		return
	# honey is tipped out of its open cask, every other grain out of the sack
	var honey := GameState.carry_style == "honey_brew" and _honey_anchor != null
	var holder := _honey_anchor if honey else _sack_anchor
	var prop := _prop_honey if honey else _prop_sack
	if holder == null or prop == null:
		return
	prop.visible = true   # the hands are already empty: the prop is mid-air
	var rest := holder.transform
	var over := rest
	over.origin += Vector3(-0.18, -0.10, -0.16)
	over.basis = Basis(Vector3.RIGHT, -1.5) * rest.basis
	var tw := create_tween()
	tw.tween_property(holder, "transform", over, secs * 0.3)
	tw.tween_interval(secs * 0.4)
	tw.tween_property(holder, "transform", rest, secs * 0.3)
	tw.tween_callback(func() -> void:
		prop.visible = GameState.carry == "malt")


func _show_ing(id: String) -> void:
	var ground := GameState.carry_ground
	var key := id + "|g" if ground else id
	var holder: Node3D = _ing_cache.get(key, null)
	if holder == null:
		holder = Node3D.new()
		_ing_cache[key] = holder
		_prop_ing.add_child(holder)
		var ing := GameData.ingredient(id)
		var path := str(ing.get("prop", ""))
		var built := false
		# pounded stuff rides as a smaller handful of the same thing: no bowl, no
		# mortar — the hands show the ingredient itself
		var size := 0.13 if ground else 0.21
		var authored := _authored_prop_model(id)
		if authored != null:
			holder.add_child(authored)
			PropFit.fit(authored, holder, size)
			built = true
		if not built and path != "" and ResourceLoader.exists(path):
			var scene: PackedScene = load(path)
			if scene != null:
				var m := scene.instantiate() as Node3D
				if m != null:
					holder.add_child(m)
					PropFit.fit(m, holder, size)
					built = true
		if not built:
			var box := BoxMesh.new()
			box.size = Vector3(0.17, 0.17, 0.17)
			var mat := StandardMaterial3D.new()
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.albedo_color = GameData.ingredient_color(id)
			var mi := MeshInstance3D.new()
			mi.mesh = box
			mi.material_override = mat
			holder.add_child(mi)
	for c in _prop_ing.get_children():
		c.visible = c == holder


## The pile on the shelf was placed by hand, so the hand should show that exact
## model rather than the placeholder from the data table.
func _authored_prop_model(id: String) -> Node3D:
	for p in get_tree().get_nodes_in_group("alchemy_props"):
		if str(p.get("ingredient_id")) != id:
			continue
		var src := (p as Node).get_node_or_null("Model") as Node3D
		if src == null:
			for c in (p as Node).get_children():
				if c is Node3D and not (c is CollisionShape3D) and not (c is Label3D):
					src = c
					break
		if src == null:
			continue
		var copy := src.duplicate() as Node3D
		# an empty pile hides its model; the handful in the hand is still real
		if copy != null:
			copy.visible = true
		return copy
	return null


func _attach_bucket_model() -> void:
	if ResourceLoader.exists(BUCKET_MODEL):
		var scene: PackedScene = load(BUCKET_MODEL)
		if scene != null:
			var m := scene.instantiate() as Node3D
			if m != null:
				_prop_bucket.add_child(m)
				PropFit.fit(m, _prop_bucket, 0.26, true)
				_bucket_mesh = _biggest_mesh(m)
				# fit seats the model's bottom on the holder floor and centres x/z,
				# so the water line is a fraction of its measured height
				var bb := PropFit.aabb_of(m)
				_fill_base = Vector2(bb.size.y, minf(bb.size.x, bb.size.z))
				_add_bucket_fill(_fill_base.x * bucket_water_top_frac,
					_fill_base.y * bucket_water_r_frac)
	if _bucket_mesh == null:
		_bucket_mesh = _make_vm_box(0.28, 0.24, 0.28, Color(0.5, 0.36, 0.2))
		_bucket_mesh.position = Vector3(0.0, -0.12, 0.0)
		_prop_bucket.add_child(_bucket_mesh)
		_fill_base = Vector2(-0.02, 0.1)
		_add_bucket_fill(-0.02, 0.1)


## A full bucket and an empty one used to look identical in the hand. The water
## surface is what tells them apart before the HUD line is read.
func _add_bucket_fill(top_y: float, radius: float) -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = bucket_water_disc_h
	mesh.radial_segments = 16
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.32, 0.46, 0.58)
	_bucket_fill = MeshInstance3D.new()
	_bucket_fill.mesh = mesh
	_bucket_fill.material_override = mat
	_bucket_fill.position = Vector3(0, top_y, 0)
	_bucket_fill.visible = false
	_prop_bucket.add_child(_bucket_fill)


func _set_water_r_frac(v: float) -> void:
	bucket_water_r_frac = v
	_apply_bucket_fill()


func _set_water_top_frac(v: float) -> void:
	bucket_water_top_frac = v
	_apply_bucket_fill()


func _set_water_disc_h(v: float) -> void:
	bucket_water_disc_h = v
	_apply_bucket_fill()


## Re-shape the water disc from the three exports. Until the bucket model has
## been measured (_fill_base is filled in _attach_bucket_model) there is nothing
## to scale against, so the values are simply kept for build time.
func _apply_bucket_fill() -> void:
	if _bucket_fill == null or _fill_base == Vector2.ZERO:
		return
	var mesh := _bucket_fill.mesh as CylinderMesh
	if mesh == null:
		return
	mesh.top_radius = _fill_base.y * bucket_water_r_frac
	mesh.bottom_radius = mesh.top_radius
	mesh.height = bucket_water_disc_h
	_bucket_fill.position.y = _fill_base.x * bucket_water_top_frac


## The textured sack; the old untextured meshok.glb is only a fallback.
func _attach_sack_model(holder: Node3D, box: MeshInstance3D) -> void:
	_sack_box = box
	_sack_style = ""
	if not _mount_sack(SACK_MODEL):
		_mount_sack(SACK_OLD)


## Swap the shoulder bag when the grain changes: lager is the barley bag, the
## ale the hop bag, so what you took off the pile is what you carry.
func _set_sack_style(style: String) -> void:
	if _sack_anchor == null or _sack_box == null or _sack_style == style:
		return
	_sack_style = style
	if _sack_model != null and is_instance_valid(_sack_model):
		_sack_model.queue_free()
	_sack_model = null
	var ok := _mount_sack(str(SACK_MODELS.get(style, SACK_MODEL)))
	if not ok:
		ok = _mount_sack(SACK_OLD)
	_sack_box.visible = not ok


## The honey cask in the hands: openboshka.glb if it is there, else a plain
## stave box so the carry still reads as a barrel.
func _attach_honey_model() -> void:
	if ResourceLoader.exists(HONEY_MODEL):
		var scene: PackedScene = load(HONEY_MODEL)
		if scene != null:
			var m := scene.instantiate() as Node3D
			if m != null:
				_honey_anchor.add_child(m)
				PropFit.fit(m, _honey_anchor, honey_size)
				return
	var box := _make_vm_box(0.3, 0.4, 0.3, Color(0.52, 0.38, 0.18))
	box.position = Vector3(0, 0.2, 0)
	_honey_anchor.add_child(box)


func _mount_sack(path: String) -> bool:
	if not ResourceLoader.exists(path):
		return false
	var scene: PackedScene = load(path)
	if scene == null:
		return false
	var m := scene.instantiate() as Node3D
	if m == null:
		return false
	_sack_anchor.add_child(m)
	PropFit.fit(m, _sack_anchor, SACK_VM)
	_sack_model = m
	return true


func _biggest_mesh(root: Node) -> MeshInstance3D:
	var best: MeshInstance3D = null
	var best_vol := 0.0
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var v: float = PropFit.world_aabb(mi).get_volume()
		if v > best_vol:
			best_vol = v
			best = mi
	return best


## Spoiled beer reads murky in the hand, so the batch mistake is visible before
## a guest points it out.
func _tint_mug() -> void:
	if _mug_beer == null:
		return
	if _mug_mat == null:
		_mug_mat = _mug_beer.material_override as StandardMaterial3D
	_mug_mat.albedo_color = Color(0.84, 0.58, 0.16) if GameState.mug_is_good() \
		else Color(0.46, 0.44, 0.26)


func _on_carry_changed(kind: String, style: String) -> void:
	if _vm == null:
		return
	var honey := kind == "malt" and style == "honey_brew"
	if kind == "malt" and not honey:
		_set_sack_style(style)
	_prop_sack.visible = kind == "malt" and not honey
	_prop_honey.visible = honey
	_prop_bucket.visible = kind == "water" or kind == "wort" or kind == "bucket"
	_prop_yeast.visible = kind == "yeast"
	_prop_ing.visible = kind == "ing"
	if kind == "ing" and style != "":
		_show_ing(style)
		_reach()
	var mug_hand := kind == "mug" or kind == "beer_mug" or kind == "dirty_mug"
	_prop_mug.visible = mug_hand and not _mug_hidden
	_mug_beer.visible = kind == "beer_mug" and not _mug_hidden
	_mug_foam.visible = kind == "beer_mug" and not _mug_hidden
	_prop_keg.visible = kind == "keg"
	if kind == "keg":
		# the sector starts on the heading the hands took it with; the gaze is
		# only pinned once you actually start rolling the cask
		_keg_yaw0 = rotation.y
		_clamp_pitch()
		_clamp_keg_yaw()
	_prop_wood.visible = kind == "wood"
	_prop_ladle.visible = kind == "ladle"
	_prop_rod.visible = kind == "rod"
	if kind == "beer_mug":
		_tint_mug()
	if _bucket_fill != null:
		_bucket_fill.visible = kind == "water" or kind == "wort"
		(_bucket_fill.material_override as StandardMaterial3D).albedo_color = \
			Color(0.62, 0.47, 0.2) if kind == "wort" else Color(0.32, 0.46, 0.58)
	_apply_hand_pose(_hand_state())


func _update_focus() -> void:
	if camera == null:
		return
	var from := camera.global_position
	var fwd := -camera.global_transform.basis.z.normalized()
	var to := from + fwd * INTERACT_RANGE
	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		_aim_point = hit.get("position")
	var target: Interactable = hit.get("collider") as Interactable
	# Nothing is aimed at by feel any more. A thing answers when the sight line
	# crosses its OWN collider, so how easy it is to hit equals the shape drawn for
	# it — make a small item's shape generous and the item becomes generous.
	# The bench box only stands in for the furniture, so it must not hide the piles
	# and bowls hanging inside it: behind that one, the ray stops counting.
	var blocked: float = INF
	if target != null:
		blocked = from.distance_to(hit["position"])
		if target.is_in_group("alchemy_table"):
			blocked = INF
	var grab := _nearest_grab(from, fwd, blocked)
	if grab != null:
		target = grab
	if target != _focus:
		# a light wash on whatever the crosshair moved off / onto, so it is obvious
		# which bowl, bottle or pile an E would act on. The bench itself is a whole
		# table of meshes — and the things that glow hang under it — so it is never
		# the one that gets the overlay.
		var benchy := target != null and target.is_in_group("alchemy_table")
		if _focus != null and is_instance_valid(_focus) and not benchy \
				and _focus.has_method("set_highlight"):
			_focus.set_highlight(false)
		_focus = target
		if _focus != null and not benchy and _focus.has_method("set_highlight"):
			_focus.set_highlight(true)
	if not is_instance_valid(_focus):
		_focus = null


## What the crosshair is on, for the corner key column. Null when nothing.
func focus_node() -> Node:
	return _focus if is_instance_valid(_focus) else null


## The closest thing in view, taken in this order: the bowl beats a glass, a
## glass beats the pot, the pot beats a pile — after pounding something you are
## meant to lift it out of the mortar, not out of the dish it came in.
const GRAB_PRIORITY := ["alchemy_mortar", "alchemy_flask", "alchemy_hourglass",
	"alchemy_pot", "alchemy_props", "grab_target"]
## Things you merely point at: they answer even idle, because the prompt can say
## what they need. The lift groups stay gated by the hands, so full hands fall
## through to whatever stands behind the pile.
const POINT_GROUPS := ["alchemy_mortar", "alchemy_flask", "alchemy_hourglass",
	"alchemy_pot"]


func _nearest_grab(from: Vector3, fwd: Vector3, blocked: float) -> Interactable:
	for g in GRAB_PRIORITY:
		var hit := _nearest_in_group(g, from, fwd, blocked, not (g in POINT_GROUPS))
		if hit != null:
			return hit
	return null


func _nearest_in_group(g: String, from: Vector3, fwd: Vector3, blocked: float,
		gated: bool) -> Interactable:
	var best: Interactable = null
	var best_at := INF
	for n in get_tree().get_nodes_in_group(g):
		if not (n is Interactable) or not (n as Node3D).is_visible_in_tree():
			continue
		if gated:
			if not n.has_method("wants_carry") or not bool(n.call("wants_carry")):
				continue
		var along := _box_entry(n, from, fwd)
		if along < 0.0 or along > blocked or along > INTERACT_RANGE:
			continue
		if along < best_at:
			best_at = along
			best = n
	return best


## Where the sight line first enters this body's colliders, in metres, or -1 when
## it misses them entirely. Physics shapes, never meshes: a wide shape around a
## tiny model is put there on purpose, so that is the box the aim is tested on.
func _box_entry(n: Node, from: Vector3, fwd: Vector3) -> float:
	var box := _collider_box(n)
	if box.size.x <= 0.0 or box.size.y <= 0.0 or box.size.z <= 0.0:
		return -1.0
	if box.has_point(from):
		return 0.0
	var lo := 0.0
	var hi := INTERACT_RANGE
	for axis in 3:
		var a: float = box.position[axis]
		var b: float = a + box.size[axis]
		var o: float = from[axis]
		var d: float = fwd[axis]
		if absf(d) < 1e-6:
			if o < a or o > b:
				return -1.0
			continue
		var t0 := (a - o) / d
		var t1 := (b - o) / d
		if t0 > t1:
			var tmp := t0
			t0 = t1
			t1 = tmp
		lo = maxf(lo, t0)
		hi = minf(hi, t1)
		if lo > hi:
			return -1.0
	return lo


func _collider_box(n: Node) -> AABB:
	var out := AABB()
	var first := true
	for c in n.find_children("*", "CollisionShape3D", true, false):
		var cs := c as CollisionShape3D
		if cs == null or cs.disabled or cs.shape == null:
			continue
		var b := _shape_box(cs.shape)
		if b.size.x <= 0.0 or b.size.y <= 0.0 or b.size.z <= 0.0:
			continue
		var a: AABB = cs.global_transform * b
		out = a if first else out.merge(a)
		first = false
	if first and n is Node3D:
		out = PropFit.aabb_of(n as Node3D)
	return out


## The local box of one shape: Godot has no generic extents getter, so the
## primitives are measured by type. Anything else comes out empty and the caller
## falls back to the model bounds.
func _shape_box(s: Shape3D) -> AABB:
	if s is BoxShape3D:
		var bs := (s as BoxShape3D).size
		return AABB(bs * -0.5, bs)
	if s is CylinderShape3D:
		var cy := s as CylinderShape3D
		var d := cy.radius * 2.0
		return AABB(Vector3(-cy.radius, -cy.height * 0.5, -cy.radius),
			Vector3(d, cy.height, d))
	if s is CapsuleShape3D:
		var ca := s as CapsuleShape3D
		var cd := ca.radius * 2.0
		return AABB(Vector3(-ca.radius, -ca.height * 0.5, -ca.radius),
			Vector3(cd, ca.height, cd))
	if s is SphereShape3D:
		var r := (s as SphereShape3D).radius
		return AABB(Vector3(-r, -r, -r), Vector3(r * 2.0, r * 2.0, r * 2.0))
	return AABB()


func _set_captured(captured: bool) -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if captured else Input.MOUSE_MODE_VISIBLE


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F2:
		toggle_fly()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F3:
		_toggle_tune()
		get_viewport().set_input_as_handled()
		return
	if _tune_on and event is InputEventKey and event.pressed and not event.echo:
		_sync_tune_target()
		if event.keycode == KEY_TAB:
			_cycle_tune(event.shift_pressed)
			get_viewport().set_input_as_handled()
			return
		if _tune_key(event.keycode, event.shift_pressed) \
		or _tune_key(event.physical_keycode, event.shift_pressed):
			# the physical fallback keeps «,»/«.»/«/» working on a Cyrillic
			# layout, where the same keys report letters instead
			get_viewport().set_input_as_handled()
			return
	if GameState.ui_open:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		_action_key(event.keycode)
	elif event.is_action_pressed("ui_cancel"):
		_set_captured(Input.mouse_mode != Input.MOUSE_MODE_CAPTURED)
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_set_captured(true)
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED \
			and not _pose_lock and not _pour_lock:
		rotate_y(-event.relative.x * MOUSE_SENSITIVITY)
		head.rotate_x(-event.relative.y * MOUSE_SENSITIVITY)
		_clamp_pitch()
		_clamp_keg_yaw()


## The cask only pins the gaze while it is being rolled. Standing still with it
## in your arms frees the look in every direction — that is how you aim at the
## upper tiers of the rack before shoving the keg home.
func _keg_lock_engaged() -> bool:
	return GameState.carry == "keg" and Vector2(velocity.x, velocity.z).length() > 0.2


## A rolled keg freezes the gaze: the tilt stays exactly where F3 put it, so
## looking neither up nor down is possible; with the freeze off the old rule
## stands (the horizon is the ceiling, looking down is free).
func _clamp_pitch() -> void:
	if _keg_lock_engaged():
		if keg_view_lock:
			head.rotation.x = _keg_pitch()
		else:
			head.rotation.x = clampf(head.rotation.x, -PITCH_LIMIT, 0.0)
		return
	head.rotation.x = clampf(head.rotation.x, -PITCH_LIMIT, PITCH_LIMIT)


## The cask pins the heading too while rolling: half a turn to either side of
## the direction you started rolling from, and no further.
func _clamp_keg_yaw() -> void:
	if not keg_view_lock or not _keg_lock_engaged():
		return
	var lim := _keg_yaw()
	var rel := angle_difference(_keg_yaw0, rotation.y)
	if absf(rel) > lim:
		rotation.y = _keg_yaw0 + signf(rel) * lim


func _keg_pitch() -> float:
	return clampf(deg_to_rad(keg_view_pitch_deg), -PITCH_LIMIT, PITCH_LIMIT)


func _keg_yaw() -> float:
	return clampf(deg_to_rad(keg_view_yaw_deg), 0.0, PI)


## Every world action, gated by the carry animation: while a sack or a handful
## is mid-heave you can look around, but you can't grab or brew anything else.
func _action_key(k: int) -> void:
	var focused := _focus != null and is_instance_valid(_focus)
	if GameState.busy:
		return
	match k:
		KEY_E:
			if focused:
				_focus.interact(self)
		KEY_G:
			_put_down()
		KEY_Q:
			_take_from_bag()
		KEY_L:
			if focused and _focus.is_in_group("beer_kettle"):
				_focus.toggle_lid()
		KEY_R, KEY_F, KEY_H, KEY_T, KEY_U:
			if focused and _focus.has_method("key_action"):
				if _focus.key_action(k):
					get_viewport().set_input_as_handled()
					return
			# Fire, rope, hourglass and drain belong to the station, not to the one
			# pot, glass or pile the crosshair happens to be resting on.
			var host := _bench_host()
			if host != null and host.has_method("key_action") and bool(host.key_action(k)):
				get_viewport().set_input_as_handled()


## The alchemy bench a focused pot, glass, bowl or pile hangs under, or null when
## the thing in view belongs to something else (the beer kettle keeps its own keys).
func _bench_host() -> Node:
	if _focus == null or not is_instance_valid(_focus):
		return null
	var n: Node = _focus
	while n != null:
		if n.is_in_group("alchemy_table"):
			return n
		n = n.get_parent()
	return null


## Put the whole carry into the world instead of deleting it: the prop keeps its
## position and can be lifted again.
func _put_down() -> void:
	if GameState.carry == "":
		GameState.say("Руки пусты.")
		return
	var kind := GameState.carry
	if kind in NO_DROP:
		GameState.say("%s на пол не бросают — верни на стойку (E)." % GameState.carry_label(kind, ""))
		return
	var style := GameState.carry_style
	var quality := GameState.carry_quality
	var text := GameState.carry_label(kind, style)
	var at := _drop_point(kind)
	var lvl := get_tree().current_scene if get_tree() != null else null
	if lvl == null:
		GameState.clear_carry()
		return
	var d := Dropped.drop(lvl, kind, style, quality, at, text, GameState.carry_amount,
		GameState.carry_ground)
	if d != null:
		# nowhere free at all (a corner): the prop lands under our feet, and its
		# collider would shove the capsule through the wall — leave it on a layer
		# the player does not collide with; E (a ray) still finds it
		if Vector2(at.x - global_position.x, at.z - global_position.z).length() < 0.35:
			d.collision_layer = 2
	if d != null and kind == "keg":
		# the cask keeps the way it was rolled: lying across your path, not stood
		# up on its chime by the random yaw every other drop gets
		d.rotation.y = rotation.y
	GameState.clear_carry()
	GameState.say("Положил %s. Лежит там же (E)." % text)


## Where the thing will actually, visibly land: a step ahead, but pulled back
## until the prop's OWN footprint fits beside the furniture — a bucket dropped
## while facing the well used to end up inside its stone, invisible and out of
## reach — then set down on the floor found under that spot, not a guessed height.
## A wall right under the crosshair blocks every step ahead, so the sides and
## then the back are tried too: putting the prop into the player's own capsule
## made the physics push him through the wall and off the map.
func _drop_point(kind: String) -> Vector3:
	var fwd := -global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var space := get_world_3d().direct_space_state
	var base := global_position
	var half := clampf(0.5 * float(Dropped.SIZES.get(kind, 0.3)) + 0.08, 0.15, 0.36)
	var foot := BoxShape3D.new()
	foot.size = Vector3(half * 2.0, 0.32, half * 2.0)
	var spot := base
	var floor_y := base.y   # the capsule's feet sit ON the root: its y is the floor
	var dirs := [fwd, Vector3(-fwd.z, 0.0, fwd.x), Vector3(fwd.z, 0.0, -fwd.x), -fwd]
	var found := false
	for dist in [0.7, 0.52, 0.36, 0.22]:
		for dir in dirs:
			var cand: Vector3 = base + dir * dist
			var y := base.y
			var down := PhysicsRayQueryParameters3D.create(
				cand + Vector3(0.0, base.y + 0.4, 0.0), cand + Vector3(0.0, base.y - 2.0, 0.0))
			down.exclude = [get_rid()]
			var f := space.intersect_ray(down)
			if not f.is_empty():
				y = float(f["position"].y)
			spot = cand
			floor_y = y
			var probe := PhysicsShapeQueryParameters3D.new()
			probe.shape = foot
			probe.transform = Transform3D(Basis.IDENTITY,
				Vector3(cand.x, y + 0.05 + foot.size.y * 0.5, cand.z))
			probe.exclude = [get_rid()]
			probe.collide_with_bodies = true
			probe.collide_with_areas = false
			if space.intersect_shape(probe, 1).is_empty():
				found = true
				break
		if found:
			break
	return Vector3(spot.x, floor_y + 0.01, spot.z)


## --- in-game pose tuner (F3) -------------------------------------------------
## Tunes the held prop AND each hand separately: the Inspector/scene numbers
## stay the truth, this is a live handle on the same holders, because a
## viewmodel pose cannot be judged from a list of numbers. Tab cycles the
## targets (prop when carried, then left hand, then right hand). Arrows slide,
## Shift+arrows tilt, PgUp/PgDn depth. Enter saves the pose into
## user://carry_pose.cfg (re-applied on every start) and prints ready-made
## Vector3(...) lines for the scene; leaving the mode with F3 also saves.
## Shift+Backspace deletes the file and F5 returns the scene values. The file
## wins over the scene, so bake the numbers and delete it.
## res://data/carry_pose.cfg ships the common defaults for everyone; the local
## user:// file is only an override on top of it.
const TUNE_FILE := "user://carry_pose.cfg"
const TUNE_BASE := "res://data/carry_pose.cfg"
const TUNE_SLOTS := {
	"malt": "sack", "water": "bucket", "wort": "bucket", "bucket": "bucket",
	"keg": "keg", "wood": "wood", "ladle": "ladle", "rod": "rod", "yeast": "yeast",
	"mug": "mug", "beer_mug": "mug", "dirty_mug": "mug", "ing": "ing",
}
const TUNE_ALL := ["sack", "honey", "bucket", "keg", "wood", "ladle", "rod", "yeast", "mug", "ing"]
const TUNE_HANDS := ["hand_l", "hand_r"]

var _tune_on := false
var _tune_target := ""
var _tune_prop_slot := ""
var _tune_cycle: Array[String] = []
var _tune_before := Transform3D.IDENTITY
var _tune_layer: CanvasLayer
var _tune_panel: PanelContainer
var _tune_label: Label


func _holder_for(slot: String) -> Node3D:
	match slot:
		"hand_l":
			if _scene_hand_l != null:
				return _scene_hand_l
			return null if _scene_model_arms() else _hand_l
		"hand_r":
			if _scene_hand_r != null:
				return _scene_hand_r
			return null if _scene_model_arms() else _hand_r
		"sack":
			return _sack_anchor
		"honey":
			return _honey_anchor
		"bucket":
			return _prop_bucket
		"keg":
			return _prop_keg
		"wood":
			return _prop_wood
		"ladle":
			return _prop_ladle
		"rod":
			return _prop_rod
		"yeast":
			return _prop_yeast
		"mug":
			return _prop_mug
		"ing":
			return _prop_ing
	return null


## A bare-scene fallback loads the whole arms model as one node; the hands
## cannot move independently then, so the tuner offers only the prop.
func _scene_model_arms() -> bool:
	return _arms_root != null and _arms_root.get_node_or_null("ArmsModel") != null


## The lift/pour tweens end on the captured rest pose, so a tuned pose must also
## become the new "rest" or the bucket would jump back after every pour.
func _sync_rest(slot: String) -> void:
	match slot:
		"sack":
			_sack_rest = _sack_anchor.transform
		"bucket":
			_bucket_rest = _prop_bucket.transform
		"keg":
			_keg_rest = _prop_keg.transform


func _load_carry_pose() -> void:
	_apply_pose_file(TUNE_BASE)
	_apply_pose_file(TUNE_FILE)


func _apply_pose_file(path: String) -> void:
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return
	for slot in TUNE_ALL:
		var n := _holder_for(slot)
		if n == null or not cfg.has_section(slot):
			continue
		n.position = cfg.get_value(slot, "pos", n.position)
		n.rotation = cfg.get_value(slot, "rot", n.rotation)
		n.scale = cfg.get_value(slot, "scale", n.scale)
		_sync_rest(slot)
	if cfg.has_section("view"):
		keg_view_lock = bool(cfg.get_value("view", "lock", keg_view_lock))
		keg_view_pitch_deg = clampf(float(cfg.get_value("view", "pitch_deg", keg_view_pitch_deg)),
			-70.0, 70.0)
		keg_view_yaw_deg = clampf(float(cfg.get_value("view", "yaw_deg", keg_view_yaw_deg)),
			0.0, 180.0)


## Hands are posed per carry state: "hand_l" = empty hands, "hand_l.sack" = the
## pose while a malt sack is in them, and so on — every prop keeps its own hand
## position, the user asked for exactly that. States never tuned show the scene
## pose captured at start.
func _apply_hand_pose(state: String) -> void:
	var base_cfg := ConfigFile.new()
	var have_base := base_cfg.load(TUNE_BASE) == OK
	var cfg := ConfigFile.new()
	var have := cfg.load(TUNE_FILE) == OK
	for which in TUNE_HANDS:
		var n := _holder_for(which)
		if n == null:
			continue
		var base := _hand_base_l if which == "hand_l" else _hand_base_r
		n.position = base.origin
		n.rotation = base.basis.get_euler()
		n.scale = base.basis.get_scale()
		var sec := _hand_section(state, which)
		if have_base and base_cfg.has_section(sec):
			n.position = base_cfg.get_value(sec, "pos", n.position)
			n.rotation = base_cfg.get_value(sec, "rot", n.rotation)
			n.scale = base_cfg.get_value(sec, "scale", n.scale)
		if have and cfg.has_section(sec):
			n.position = cfg.get_value(sec, "pos", n.position)
			n.rotation = cfg.get_value(sec, "rot", n.rotation)
			n.scale = cfg.get_value(sec, "scale", n.scale)
		_hand_home[0 if which == "hand_l" else 1] = n.position


func _capture_hand_base() -> void:
	var l := _holder_for("hand_l")
	var r := _holder_for("hand_r")
	if l != null:
		_hand_base_l = l.transform
	if r != null:
		_hand_base_r = r.transform


func _hand_state() -> String:
	return _carried_prop_slot()


func _hand_section(state: String, which: String) -> String:
	return which if state == "" else "%s.%s" % [which, state]


func _save_carry_pose() -> void:
	# a previous file is someone's hours of tuning: keep a copy before the
	# rewrite so a bad save can never be the only one left
	if FileAccess.file_exists(TUNE_FILE):
		var old := ProjectSettings.globalize_path(TUNE_FILE)
		DirAccess.copy_absolute(old, old + ".bak")
	# merge: hand poses of every OTHER carry state must survive the save
	var cfg := ConfigFile.new()
	cfg.load(TUNE_FILE)
	for slot in TUNE_ALL:
		var n := _holder_for(slot)
		if n == null:
			continue
		cfg.set_value(slot, "pos", n.position)
		cfg.set_value(slot, "rot", n.rotation)
		cfg.set_value(slot, "scale", n.scale)
	var state := _hand_state()
	for which in TUNE_HANDS:
		var h := _holder_for(which)
		if h == null:
			continue
		cfg.set_value(_hand_section(state, which), "pos", h.position)
		cfg.set_value(_hand_section(state, which), "rot", h.rotation)
		cfg.set_value(_hand_section(state, which), "scale", h.scale)
	cfg.set_value("view", "lock", keg_view_lock)
	cfg.set_value("view", "pitch_deg", keg_view_pitch_deg)
	cfg.set_value("view", "yaw_deg", keg_view_yaw_deg)
	# the first cut stored radians under these names: drop them so the file
	# cannot trick anyone reading it
	for old_key in ["pitch", "yaw"]:
		if cfg.has_section_key("view", old_key):
			cfg.erase_section_key("view", old_key)
	cfg.save(TUNE_FILE)
	var n2 := _holder_for(_tune_target)
	if n2 != null:
		print("tune %s: pos = Vector3(%.3f, %.3f, %.3f), rot = Vector3(%.3f, %.3f, %.3f), scale = %.3f" % [
			_tune_target, n2.position.x, n2.position.y, n2.position.z,
			n2.rotation.x, n2.rotation.y, n2.rotation.z, n2.scale.x])


func _toggle_tune() -> void:
	if _tune_on:
		_tune_off(true)
		return
	_tune_cycle = _cycle_for_carry()
	if _tune_cycle.is_empty():
		GameState.say("Нечего настраивать: нет рук и предмета.")
		return
	_tune_on = true
	_tune_prop_slot = _carried_prop_slot()
	_build_tune_panel()
	_select_tune_target(_tune_cycle[0])
	_tune_panel.visible = true


func _tune_off(save: bool) -> void:
	if save:
		_save_carry_pose()
	_tune_on = false
	# the tuner writes the holders directly: take its fresh pose as the new home
	# or the hand-clip would snap the arms back on the next physics tick
	var lh := _holder_for("hand_l")
	if lh != null and lh == _scene_hand_l:
		_hand_home[0] = lh.position
	var rh := _holder_for("hand_r")
	if rh != null and rh == _scene_hand_r:
		_hand_home[1] = rh.position
	if _tune_panel != null:
		_tune_panel.visible = false
	if save:
		GameState.say("Посадка сохранена (%s). F5 — проверить." %
			ProjectSettings.globalize_path(TUNE_FILE))


func _carried_prop_slot() -> String:
	var slot := str(TUNE_SLOTS.get(GameState.carry, ""))
	if GameState.carry == "malt" and GameState.carry_style == "honey_brew":
		slot = "honey"
	return slot if _holder_for(slot) != null else ""


## The targets offered right now: the carried prop first, then each hand. Bare
## scenes that live with one merged arms model only get the prop.
func _cycle_for_carry() -> Array[String]:
	var out: Array[String] = []
	var slot := _carried_prop_slot()
	if slot != "":
		out.append(slot)
	for h in TUNE_HANDS:
		if _holder_for(h) != null:
			out.append(h)
	return out


## Follows the hands: pick up another thing while F3 is on and the panel
## switches to that prop, so every pose can be tuned in one session.
func _sync_tune_target() -> void:
	if not _tune_on:
		return
	_tune_cycle = _cycle_for_carry()
	if _tune_cycle.is_empty():
		_tune_off(false)
		return
	var slot := _carried_prop_slot()
	var state_changed := slot != _tune_prop_slot
	if slot != "" and state_changed:
		_select_tune_target(slot)
	elif not _tune_cycle.has(_tune_target) or _holder_for(_tune_target) == null:
		_select_tune_target(_tune_cycle[0])
	elif state_changed and _tune_target in TUNE_HANDS:
		_select_tune_target(_tune_target)   # new carry state = new base pose to roll back to
	else:
		_refresh_tune_panel()
	_tune_prop_slot = slot


func _select_tune_target(t: String) -> void:
	var n := _holder_for(t)
	if n == null:
		return
	_tune_target = t
	_tune_before = n.transform
	_refresh_tune_panel()


## Tab steps through the targets, Shift+Tab back.
func _cycle_tune(back: bool) -> void:
	if _tune_cycle.is_empty():
		return
	var i := _tune_cycle.find(_tune_target)
	if i < 0:
		i = 0
	i = posmod(i + (-1 if back else 1), _tune_cycle.size())
	_select_tune_target(_tune_cycle[i])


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
	_tune_panel.visible = false


func _refresh_tune_panel() -> void:
	if _tune_panel == null:
		return
	var n := _holder_for(_tune_target)
	if n == null:
		return
	var p := n.position
	var r := n.rotation
	var base_s: float = maxf(0.0001, _tune_before.basis.get_scale().x)
	var pct := int(round(100.0 * n.scale.x / base_s))
	_tune_label.text = "ТЮНИНГ: %s\npos    x %.2f   y %.2f   z %.2f\nнаклон  x %d°   y %d°   z %d°\nразмер  %d%%\nкамера кега: наклон %d° · вбок ±%d° · %s\n\nTab — предмет/левая/правая (Shift+Tab назад)\nСтрелки — сдвиг x/y · PgUp/PgDn — вперёд/назад\nShift+стрелки — наклон · «-»/«=» — размер\n«,»/«.» — наклон камеры · Shift — сектор · «/» — фикс\nEnter — сохранить · Shift+Backspace — удалить файл\nBackspace — откатить · F3 — выход (сохраняет)" % [
		_tune_name(_tune_target), p.x, p.y, p.z,
		int(rad_to_deg(r.x)), int(rad_to_deg(r.y)), int(rad_to_deg(r.z)), pct,
		int(round(keg_view_pitch_deg)), int(round(keg_view_yaw_deg)),
		"фикс" if keg_view_lock else "свободно"]
	var vp := _tune_panel.get_viewport_rect().size
	var box := _tune_panel.get_combined_minimum_size()
	_tune_panel.position = Vector2(16.0, vp.y - box.y - 16.0)


func _tune_name(t: String) -> String:
	match t:
		"hand_l":
			return "левая рука (%s)" % _state_label(_hand_state())
		"hand_r":
			return "правая рука (%s)" % _state_label(_hand_state())
	return "предмет: %s" % _state_label(t)


## How a carry state reads in the tuner: what the hands are holding.
func _state_label(state: String) -> String:
	match state:
		"":
			return "пусто"
		"sack":
			return "мешок"
		"honey":
			return "мёд"
		"bucket":
			return "ведро"
		"keg":
			return "бочка"
		"wood":
			return "дрова"
		"ladle":
			return "черпак"
		"rod":
			return "удочка"
		"yeast":
			return "дрожжи"
		"mug":
			return "кружка"
		"ing":
			return "сырьё"
	return state


## One tuner key press. False means the key is not the tuner's.
func _tune_key(k: int, shift: bool) -> bool:
	# the keg's frozen gaze: the same keys in every target, so it can be dialled
	# in while looking at the cask itself
	if k in [KEY_COMMA, KEY_LESS, KEY_PERIOD, KEY_GREATER]:
		var step_d := 5.0 if shift else 1.0
		var more := k in [KEY_PERIOD, KEY_GREATER]
		if shift:
			keg_view_yaw_deg = clampf(keg_view_yaw_deg + (step_d if more else -step_d), 0.0, 180.0)
		else:
			keg_view_pitch_deg = clampf(keg_view_pitch_deg + (step_d if more else -step_d),
				-70.0, 70.0)
		_clamp_pitch()
		_refresh_tune_panel()
		return true
	if k == KEY_SLASH or k == KEY_QUESTION:
		keg_view_lock = not keg_view_lock
		_clamp_pitch()
		_clamp_keg_yaw()
		_refresh_tune_panel()
		return true
	var n := _holder_for(_tune_target)
	if n == null:
		return false
	var step := 0.05 if shift else 0.01
	var turn := 0.10 if shift else 0.02
	var grow := 0.16 if shift else 0.04
	match k:
		KEY_ENTER, KEY_KP_ENTER:
			_save_carry_pose()
			GameState.say("Сохранено (%s)." % ProjectSettings.globalize_path(TUNE_FILE))
			return true
		KEY_BACKSPACE:
			if shift:
				DirAccess.remove_absolute(ProjectSettings.globalize_path(TUNE_FILE))
				GameState.say("Файл носки удалён — F5 вернёт значения из сцены.")
			else:
				n.transform = _tune_before
				_sync_rest(_tune_target)
				_refresh_tune_panel()
			return true
		# the size of the thing in hand: the same keys the panel shows
		KEY_MINUS, KEY_KP_SUBTRACT, KEY_BRACKETLEFT:
			n.scale *= Vector3.ONE * (1.0 - grow)
			_sync_rest(_tune_target)
			_refresh_tune_panel()
			return true
		KEY_EQUAL, KEY_KP_ADD, KEY_BRACKETRIGHT:
			n.scale *= Vector3.ONE * (1.0 + grow)
			_sync_rest(_tune_target)
			_refresh_tune_panel()
			return true
	var dpos := Vector3.ZERO
	var drot := Vector3.ZERO
	match k:
		KEY_LEFT:
			if shift:
				drot.y += turn
			else:
				dpos.x -= step
		KEY_RIGHT:
			if shift:
				drot.y -= turn
			else:
				dpos.x += step
		KEY_UP:
			if shift:
				drot.x += turn
			else:
				dpos.y += step
		KEY_DOWN:
			if shift:
				drot.x -= turn
			else:
				dpos.y -= step
		KEY_PAGEUP:
			if shift:
				drot.z += turn
			else:
				dpos.z -= step
		KEY_PAGEDOWN:
			if shift:
				drot.z -= turn
			else:
				dpos.z += step
		_:
			return false
	n.position += dpos
	n.rotation += drot
	_sync_rest(_tune_target)
	_refresh_tune_panel()
	return true


## Q: pull one alchemy ingredient out of the bag into the hands (grid -> hands).
func _take_from_bag() -> void:
	if GameState.carry != "":
		GameState.say("Руки заняты (G — положить).")
		return
	for ing in GameData.forage_ingredients():
		var id := str(ing.get("id", ""))
		if GameState.has_item(id):
			GameState.remove_item(id)
			GameState.set_carry("ing", id)
			GameState.say("Достал: %s." % str(ing.get("name", id)))
			return
	GameState.say("В сумке нет алхимического сырья.")


func _physics_process(delta: float) -> void:
	if GameState.ui_open:
		return
	if _pour_lock:
		_pour_left -= delta
		if _pour_left <= 0.0:
			_pour_lock = false
	if _fly:
		_fly_physics()
		_update_focus()
		return
	if not is_on_floor():
		velocity += get_gravity() * delta

	# mid-heave you plant your feet: the animation owns the body
	var frozen := GameState.busy or _pour_lock

	var input_dir := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if frozen:
		input_dir = Vector2.ZERO
	var direction := transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)
	var carrying: bool = GameState.carry in HEAVY_CARRY
	var speed := WALK_SPEED * CARRY_SPEED_MULT if carrying else WALK_SPEED
	var moving := direction != Vector3.ZERO

	if moving:
		velocity.x = direction.x * speed
		velocity.z = direction.z * speed
	else:
		velocity.x = move_toward(velocity.x, 0.0, speed)
		velocity.z = move_toward(velocity.z, 0.0, speed)

	move_and_slide()
	_update_sway(delta, moving, carrying)
	_update_hold_clip()
	_update_hand_clip()
	_update_focus()


## The held thing stays in front of whatever the eye is close to: at a stove the
## fixed half-metre hold point lands inside the bricks and the grab reads as
## "did I even take it". Pull the whole hold rig toward the eye on a hit.
func _update_hold_clip() -> void:
	if camera == null or _vm == null:
		return
	# whatever is visible in the hands is the thing to protect: every prop kind
	# hangs off the viewmodel, so no new carry can be forgotten here
	var probe: Node3D = null
	for c in _vm.get_children():
		if c is Node3D and c != _arms_root and (c as Node3D).visible:
			probe = c as Node3D
			break
	if probe == null and _prop_ing != null and _prop_ing.visible:
		probe = _prop_ing   # rides on the reaching arm, not on the viewmodel root
	var from := camera.global_position
	# measure at the UNPULLED base point, else the pull feeds itself and oscillates
	var local := Vector3(0.26, -0.3, -0.5) if probe == null else _hold_base(probe)
	var to := camera.global_transform * local
	var d := from.distance_to(to)
	var k := 1.0
	if d > 0.001:
		var q := PhysicsRayQueryParameters3D.create(from, to)
		q.exclude = [get_rid()]
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			var hd := from.distance_to(hit["position"])
			k = clampf((hd - 0.10) / d, 0.3, 1.0)
	_hold_k = lerpf(_hold_k, k, 0.4)
	# one wrapper above arms and props: the reach tween keeps owning arms_root
	if _vm != null:
		_vm.position.z = (1.0 - _hold_k) * 0.5


## Probe points for the hand-clip: the four corners of each arm's front face
## (the part that pokes through a wall first), measured once on the real meshes.
## Deferred, because the scene hands attach during _ready.
func _setup_hand_clip() -> void:
	var hands := [_scene_hand_l, _scene_hand_r]
	for i in 2:
		var h: Node3D = hands[i]
		if h == null:
			continue
		_hand_home[i] = h.position
		var bb := PropFit.aabb_of(h)
		if bb.size.x <= 0.0:
			continue
		var local := AABB()
		var first := true
		for c in 8:
			var p := h.to_local(bb.get_endpoint(c))
			if first:
				local = AABB(p, Vector3.ZERO)
				first = false
			else:
				local = local.expand(p)
		var pts: Array = []
		for x in [local.position.x, local.end.x]:
			for y in [local.position.y, local.end.y]:
				pts.append(Vector3(x, y, local.position.z))
		_hand_probe[i] = pts


## The viewmodel never pokes through the world: every front corner of a hand is
## cast from the eye, and a surface closer than the corner pulls that hand back
## along the eye→hand line until it rests on the surface — pressing against the
## wall, VR-style, instead of clipping through it.
func _update_hand_clip() -> void:
	if camera == null or _arms_root == null or _tune_on:
		return
	var hands := [_scene_hand_l, _scene_hand_r]
	for i in 2:
		var h: Node3D = hands[i]
		var probes: Array = _hand_probe[i]
		if h == null or probes.is_empty():
			continue
		var cam := camera.global_position
		var xf := _arms_root.global_transform * Transform3D(h.basis, _hand_home[i])
		var f := 1.0
		for p in probes:
			var target: Vector3 = xf * (p as Vector3)
			var d := cam.distance_to(target)
			if d < 0.01:
				continue
			var q := PhysicsRayQueryParameters3D.create(cam, target)
			q.exclude = [get_rid()]
			var hit := get_world_3d().direct_space_state.intersect_ray(q)
			if not hit.is_empty():
				var hd: float = cam.distance_to(hit["position"])
				f = minf(f, clampf((hd - HAND_CLIP_MARGIN) / d, HAND_CLIP_MIN, 1.0))
		_hand_clip[i] = lerpf(_hand_clip[i], f, 0.35)
		if _hand_clip[i] > 0.995:
			h.position = _hand_home[i]
			continue
		# pull toward the eye in Arms space (metres), so the hand slides back
		# while keeping its place on screen
		var cam_arms: Vector3 = _arms_root.to_local(cam)
		var to_cam: Vector3 = cam_arms - _hand_home[i]
		var reach := to_cam.length()
		if reach > 0.001:
			h.position = _hand_home[i] + to_cam / reach * reach * (1.0 - _hand_clip[i])


## Where the held thing sits relative to the eye with the clip-pull undone.
## Measured on the visible meshes: some props (the sack) keep all geometry on an
## offset child, so their own origin sits at the eye and a ray toward it is zero.
func _hold_base(prop: Node3D) -> Vector3:
	var bb := PropFit.aabb_of(prop)
	if bb.get_volume() > 1e-6:
		var local := camera.to_local(bb.get_center())
		local.z -= _vm.position.z
		if local.length() > 0.05:
			return local
	var fallback := camera.to_local(prop.global_position)
	fallback.z -= _vm.position.z
	return fallback


func _update_sway(delta: float, moving: bool, carrying: bool) -> void:
	if camera == null:
		return
	# the pose keys the view: sway would fight them every physics tick
	if _pose_lock:
		return
	var hspeed := Vector2(velocity.x, velocity.z).length()
	var walking := moving and hspeed > 0.2
	if walking:
		_bob_t += delta * hspeed * (0.55 if carrying else 0.45)
	else:
		_bob_t += delta * sway_idle_speed   # idle breathing
	# idle breathing / walking step / the 2× softer heavy haul
	var ty := sway_idle_y
	var tr := sway_idle_roll
	var tx := sway_idle_x
	if walking:
		ty = sway_walk_y
		tr = sway_walk_roll
		tx = 0.0
	if carrying:
		ty = sway_heavy_y
		tr = sway_heavy_roll
		tx = 0.0
	_sway_y = lerpf(_sway_y, ty, 0.2)
	_sway_roll = lerpf(_sway_roll, tr, 0.2)
	_sway_x = lerpf(_sway_x, tx, 0.2)
	var crouch_to := keg_crouch if GameState.carry == "keg" else 0.0
	_crouch = lerpf(_crouch, crouch_to, minf(1.0, delta * 6.0))
	camera.position.y = _cam_base_y - _crouch + sin(_bob_t * TAU) * _sway_y
	camera.position.x = sin(_bob_t * PI) * _sway_x
	camera.rotation.z = sin(_bob_t * PI) * _sway_roll
	if _vm:
		_vm.rotation.z = -camera.rotation.z * 0.6
		_vm.position.x = sin(_bob_t * PI) * (sway_heavy_vm_x if carrying else 0.0)
	_update_keg_roll(delta, hspeed)


## The cask turns as it is rolled: walking spins it, and stopping leaves it
## exactly where it stopped — a barrel on its side does not unwind by itself.
## Only the basis is composed — his authored model child keeps whatever
## turn/scale he gave it in the viewport.
func _update_keg_roll(delta: float, hspeed: float) -> void:
	if _prop_keg == null or not _prop_keg.visible:
		return
	var rolling := hspeed > 0.2
	if rolling and not _keg_lock_was:
		_keg_yaw0 = rotation.y   # the sector opens from where you start rolling
	_keg_lock_was = rolling
	if rolling:
		# walking forward rolls the cask forward: the top of the barrel moves
		# away from the eye, i.e. a NEGATIVE turn about the camera's +X
		_keg_roll -= delta * hspeed * keg_roll_speed
	if _keg_pivot != null:
		_keg_pivot.basis = Basis(Vector3.RIGHT, _keg_roll)
	else:
		_prop_keg.transform.basis = _keg_rest.basis * Basis(Vector3.RIGHT, _keg_roll)


# ---------- cheat free-fly ----------

func toggle_fly() -> void:
	set_fly(not _fly)


func set_fly(v: bool) -> void:
	_fly = v
	velocity = Vector3.ZERO
	if _vm != null:
		if v and not _fly_vm_top:
			# the hands stop riding the camera and are left standing in the world
			# where they were, so they can be looked at — and tuned in F3 — from
			# the side while the debug cam flies around them
			_fly_vm_xform = _vm.transform
			var gt := _vm.global_transform
			_vm.top_level = true
			_vm.global_transform = gt
			_fly_vm_top = true
		elif not v and _fly_vm_top:
			_vm.top_level = false
			_vm.transform = _fly_vm_xform
			_fly_vm_top = false
	if v:
		# the whole world holds still: guests, tweens, animators — only the
		# player keeps processing, so the debug cam can circle the scene
		_fly_prev_mode = process_mode
		process_mode = Node.PROCESS_MODE_ALWAYS
		get_tree().paused = true
		GameState.say("Свободный полёт: ВКЛ · мир замер (F2 — вернуть)")
	else:
		get_tree().paused = false
		process_mode = _fly_prev_mode
		GameState.say("Свободный полёт: ВЫКЛ · мир снова живёт")


func _fly_physics() -> void:
	var iv := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var dir := transform.basis * Vector3(iv.x, 0.0, iv.y)
	if dir != Vector3.ZERO:
		dir = dir.normalized()
	var vert := 0.0
	if Input.is_key_pressed(KEY_SPACE):
		vert += 1.0
	if Input.is_key_pressed(KEY_CTRL):
		vert -= 1.0
	velocity = dir * FLY_SPEED + Vector3(0.0, vert * FLY_SPEED, 0.0)
	# move_and_slide keeps collisions on, so the fly cam can't clip into geometry
	move_and_slide()
