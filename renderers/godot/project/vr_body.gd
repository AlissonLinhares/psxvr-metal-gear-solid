extends Node3D
## Snake's body in VR (launcher: VR, "Snake's body"; MGS_VR_BODY). Seen by the headset only, never by
## the game. The headset gives the neck, the visible gloves give the wrists, the game gives the
## stance and the floor; everything between them is solved here every frame:
## - scale: Snake's build at the player's own standing height above the game's floor;
## - torso under the neck, leaning as it goes down, flat on the floor when crawling;
## - elbows by two-bone IK from the shoulder to the glove, where a real wrist, forearm and shoulder
##   would have them, below or outside the arm, never above it or towards the chest (elbow_wrong);
##   the wrist keeps to WRIST_FLEX and WRIST_SIDE as far as such an elbow allows, the shoulder gives way;
## - feet planted in the world, stepping as the hips move away from them (no clock, so the steps
##   always match the real speed: walking, turning, side steps along a wall).
## The gloves are never moved: the arm reaches them, and the sleeve's cuff turns with them.
## Model: assets/vr_models/blender/body. Child of the XROrigin: its frame is level, Y up, and one
## unit is world_scale real metres.

const MODEL := "res://vr_models/body/vr_body.glb"
## Height of the model's eyes above its soles (metres).
const EYE_HEIGHT := 1.68
## Model space (Godot axes, metres): the base of the neck and the waist the torso turns about.
const NECK := Vector3(0.0, 1.53, 0.0)
const HIPS := Vector3(0.0, 0.9763, 0.0713)
## The base of the neck from the eyes, in the head's own frame: looking down leaves it in place.
const EYES_TO_NECK := Vector3(0.0, -0.15, 0.125)
## Player heights the body is fitted to (eyes above the floor); outside them the knees bend.
const MIN_EYES := 1.42
const MAX_EYES := 2.05
## The wrist in the glove node's frame (vr_hand_*.gltf): the middle of the glove's opening.
const GLOVE_WRIST := Vector3(0.0, 0.0, 0.1875)
## An empty hand bends in the middle of the sleeve's cuff, this far behind the glove's opening, and has a cuff of
## its own that bends in a curve (`_make_cuffs`). With something in the hand the arm stays as it is (`empty`).
const EMPTY_BACK := 0.012
const EMPTY_WRIST := Vector3(0.0, 0.0, 0.1875 + EMPTY_BACK)
const CHEST_WRIST := Vector3(0.0, 0.0, 0.172)
const EMPTY_TIME := 0.15
## The part of that cuff that bends, from the glove's opening (metres, back to front: clear of the watch's strap),
## where its rings begin, and their number.
const CURVE_FROM := -0.030
const CURVE_TO := 0.006
const CURVE_START := -0.042
const CURVE_RINGS := 17
## Towards the thumb at rest (right hand; the left one is its mirror image).
const THUMB := Vector3(-0.24, 0.28, -0.31)
## Part of the hand's roll the forearm takes (the cuff and the elbow share the rest).
const FOREARM_ROLL := 0.7
## What a joint can do (radians), by the normal ranges of motion of the American Academy of Orthopaedic
## Surgeons, as listed at physio-pedia.com/Range_of_Motion_Normative_Values: shoulder extension 60, rotation
## 70 in and 90 out, elbow 0 to 150, forearm 80 either way, wrist 80 towards the palm, 70 back, 20 towards the
## thumb, 30 away. Adduction (40) is not in that table: an upper arm lying across the chest. From the hanging
## arm, thumb forward. No shoulder or elbow is ever drawn past them. The bones never change their length: what
## is missing comes from the shoulder blade and the chest, then from the wrist, last from the glove's cuff.
const ARM_BACK := deg_to_rad(60.0)
const ARM_ASIDE_BACK := deg_to_rad(45.0)
const ARM_ACROSS := deg_to_rad(40.0)
const ARM_ACROSS_BACK := deg_to_rad(10.0)
const ARM_IN := deg_to_rad(70.0)
const ARM_OUT := deg_to_rad(90.0)
const ELBOW_BEND := deg_to_rad(150.0)
const FOREARM_TWIST := deg_to_rad(80.0)
const WRIST_PALM := deg_to_rad(80.0)
const WRIST_BACK := deg_to_rad(70.0)
const WRIST_THUMB := deg_to_rad(20.0)
const WRIST_LITTLE := deg_to_rad(30.0)
## How far the tip of a boot is under its ball when the heel is up (metres).
const TOES := 0.06
## A joint is at ease up to this far from its limit (radians); from there on it costs more and more.
const LIMIT_MARGIN := deg_to_rad(10.0)
## The arm gets straight little by little from this part of its length on: the shoulder blade goes with the
## hand, so far at most (metres; back and down less). It goes back as far for a hand close to the shoulder.
const REACH_EASY := 0.88
const BLADE_REACH := 0.09
const BLADE_REACH_BACK := 0.05
## The chest turns by itself, so far at most, to where both arms have it easier: at a slow pace (radians a
## second), only for what is worth it, and not back and forth.
const CHEST_EASE := deg_to_rad(30.0)
const CHEST_PACE := 0.9
const CHEST_TRY := deg_to_rad(8.0)
const CHEST_WORTH := 0.35
const CHEST_KEEP := 1.5
## An elbow goes round the line from shoulder to hand at this pace (radians a second), and stays where it
## is for a change smaller than ELBOW_REST: the tremor of a hand does not shake it.
const ELBOW_PACE := 9.0
const ELBOW_EASE := 14.0
const ELBOW_REST := deg_to_rad(2.5)
## The bottom of the watch's case from the left wrist (glove's axes): over the cuff, close to the hand
## (seen past a gun's handguard), just clear of the glove when the hand bends.
const WATCH_SPOT := Vector3(0.030, 0.0, 0.045)
## At a long gun the chest turns away from it (a short one, hands close together: BLADE_SHORT of it), goes
## with it up to BLADE_LIMIT from where the player faces, and stays LEAN_IN metres behind the head on the
## stock. The trigger hand is close to its shoulder: that one draws back up to DRAW_BACK metres.
const BLADE := deg_to_rad(35.0)
const BLADE_SHORT := 0.7
const BLADE_LIMIT := deg_to_rad(50.0)
const BLADE_SPEED := 1.2
## It turns and comes back at this pace (per second), slower once a hand lets go: a reload or a new grip
## does not swing it back and forth.
const BLADE_EASE := 3.0
const BLADE_EASE_BACK := 1.5
const BLADE_SLOWEST := 0.15
## A launcher's tube, TUBE_BACK metres back along the trigger hand, is on the shoulder this near to it, and
## the turn fades out up to the second distance: held lower it is watched from above, past a straight chest.
const TUBE_BACK := 0.45
const TUBE_NEAR := 0.12
const TUBE_FAR := 0.50
const LEAN_IN := 0.07
const DRAW_BACK := 0.08
const PRONE_SPEED := 3.5
## How fast a sleeve turns about its own bone (radians a second).
const ROLL_SPEED := 14.0
const FOOT_SPREAD := 0.115
const ANKLE_HEIGHT := 0.071
const STAND := 0
const CROUCH := 1
const PRONE := 2
## Shades over the model's textures (linear): a darker suit, and the gear in the gloves' own near black.
const SUIT_SHADE := Color(0.50, 0.50, 0.52)
const GEAR_SHADE := Color(0.50, 0.45, 0.47)
const CLOAK_TINT := Color(0.06, 0.065, 0.07)

var skeleton: Skeleton3D
var meshes: Array = []
var harness: MeshInstance3D
## Rest transform of every bone in model space, and its index.
var rest := {}
var index := {}
## Eyes above the floor of the player standing (real metres), learned while Snake stands.
var standing_eyes := EYE_HEIGHT
var measured := false
var low_time := 0.0
## On the cinema screen (vr_rig.gd): players sit down there, so a known height is not learned again.
var cinema := false
## 0 on the feet .. 1 flat on the floor.
var prone := 0.0
## Last solved pose in body metres (the tests and the vest read it).
var torso := Transform3D.IDENTITY
var joints := {}
## Each elbow: {"way" = the line from the shoulder to the wrist, "out" = the side of it the elbow is on,
## "goal" = how far round it still goes (radians)}.
var elbows := {}
## How far each upper arm and forearm is turned about itself.
var rolls := {}
var twists := {}
## A long gun in both hands: from the trigger hand to the supporting one (origin's frame, vr_rig.gd;
## ZERO = none), and the trigger hand's side (1 right, -1 left).
var long_gun := Vector3.ZERO
var gun_side := 1.0
## The gun is a launcher that is also used off the shoulder (Nikita).
var shoulder_tube := false
## How far the chest is turned for it (radians, left positive), and 0 .. 1 how much it is braced.
var blade := 0.0
var braced := 0.0
## The part of the turn that the arms ask for, its speed, which way it goes, and what the arms would have to
## bear with the chest a little to the right, as it is, and a little to the left (_chest_costs).
var eased := 0.0
var ease_speed := 0.0
var ease_way := 0.0
var chest_costs := Vector3.ZERO
## Planted feet: {"at", "forward", "from", "from_forward", "to", "to_forward", "time", "length"} (global).
var feet := {}
var last_hips := Vector3.INF
var velocity := Vector3.ZERO
var cloak := 0.0
var cloak_material: ShaderMaterial

static func enabled() -> bool:
	return OS.get_environment("MGS_VR_BODY") != "0"

func setup(layer: int) -> String:
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	if document.append_from_file(MODEL, state) != OK: return "Cannot load VR body model " + MODEL
	var model := document.generate_scene(state) as Node3D
	if model == null: return "Cannot build VR body model " + MODEL
	name = "Body"
	add_child(model)
	var skeletons := model.find_children("*", "Skeleton3D", true, false)
	if skeletons.is_empty(): return "VR body model has no skeleton"
	skeleton = skeletons[0]
	for bone in skeleton.get_bone_count():
		rest[skeleton.get_bone_name(bone)] = skeleton.get_bone_global_rest(bone)
		index[skeleton.get_bone_name(bone)] = bone
	for bone in ["torso", "clavR", "armR", "foreR", "elbowR", "wristR", "handR", "thighR", "shinR", "kneeR", "footR",
			"clavL", "armL", "foreL", "elbowL", "wristL", "handL", "thighL", "shinL", "kneeL", "footL"]:
		if not index.has(bone): return "VR body model lost its bone " + bone
	# Every bone is placed in the body's frame each time: a longer arm bone must not skew the next one.
	for side in ["R", "L"]:
		for bone in ["arm", "fore", "elbow", "wrist", "hand"]: skeleton.set_bone_parent(index[bone + side], -1)
	for mesh in model.find_children("*", "MeshInstance3D", true, false):
		var view := mesh as MeshInstance3D
		view.layers = layer
		view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Always around the player's own eyes: never culled by its rest pose.
		view.custom_aabb = AABB(Vector3.ONE * -3.0, Vector3.ONE * 6.0)
		var material := view.mesh.surface_get_material(0) as StandardMaterial3D
		if material != null: material.albedo_color = (SUIT_SHADE if view.name.begins_with("Suit") else GEAR_SHADE).linear_to_srgb()
		meshes.append(view)
		if view.name.begins_with("Harness"): harness = view
	var trouble := _make_cuffs()
	if trouble != "": return trouble
	visible = false
	return ""

## Metres of the player -> metres of the model.
func body_scale() -> float:
	return standing_eyes / EYE_HEIGHT

## One frame. `eyes`: the headset, `forward`: where the torso faces (level), `floor_y`: Snake's floor;
## all in the origin's frame. `gloves`: side -> the glove node's transform there (none = no glove shown).
func update(shown: bool, eyes: Transform3D, forward: Vector3, floor_y: float, stance: int,
		gloves: Dictionary, world_scale: float, delta: float) -> void:
	visible = shown
	if not shown:
		restart()
		return
	_measure(eyes, floor_y, stance, world_scale, delta)
	var unit := world_scale * body_scale()
	transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * unit), Vector3(0, floor_y, 0))
	# From here on: metres of the model, the floor at y = 0.
	var to_body := transform.affine_inverse()
	var head := Transform3D(eyes.basis.orthonormalized(), to_body * eyes.origin)
	var ahead := Vector3(forward.x, 0, forward.z)
	ahead = ahead.normalized() if ahead.length_squared() > 1e-6 else Vector3.FORWARD
	var before := prone
	prone = move_toward(prone, 1.0 if stance == PRONE else 0.0, delta * PRONE_SPEED) if last_hips != Vector3.INF \
		else (1.0 if stance == PRONE else 0.0)
	var on_shoulder := 1.0
	if shoulder_tube:
		var grip := to_body * (gloves.get("right" if gun_side > 0.0 else "left", eyes) as Transform3D)
		var straight := Basis.looking_at(ahead, Vector3.UP)
		var arm := _at("armR" if gun_side > 0.0 else "armL") - NECK
		var joint := head * EYES_TO_NECK + straight * arm
		var tube := Geometry3D.get_closest_point_to_segment(joint, grip.origin, grip.origin + grip.basis.z.normalized() * TUBE_BACK)
		on_shoulder = smooth((TUBE_FAR - tube.distance_to(joint)) / (TUBE_FAR - TUBE_NEAR))
	_turn_chest(ahead, to_body.basis * long_gun, on_shoulder * (1.0 - smooth(prone)), delta)
	_ease_chest(1.0 - smooth(prone), delta)
	_solve_torso(head, ahead.rotated(Vector3.UP, clampf(blade + eased, -BLADE_LIMIT, BLADE_LIMIT)))
	_solve_legs(ahead, stance, delta, absf(prone - before) > 0.0)
	for side in ["R", "L"]:
		var glove = gloves.get("right" if side == "R" else "left")
		if glove != null: _solve_arm(side, to_body * (glove as Transform3D), delta)
		else: _rest_arm(side, delta)

## The next frame starts from its own stance and place.
func restart() -> void:
	feet.clear()
	rolls.clear()
	elbows.clear()
	twists.clear()
	blade = 0.0
	eased = 0.0
	ease_speed = 0.0
	ease_way = 0.0
	chest_costs = Vector3.ZERO
	braced = 0.0
	last_hips = Vector3.INF

func _measure(eyes: Transform3D, floor_y: float, stance: int, world_scale: float, delta: float) -> void:
	if stance != STAND or (cinema and measured): return
	var height := clampf((eyes.origin.y - floor_y) / maxf(world_scale, 1e-3), MIN_EYES, MAX_EYES)
	if not measured:
		measured = true
		low_time = 0.0
		standing_eyes = height
	elif height > standing_eyes:
		low_time = 0.0
		standing_eyes = lerpf(standing_eyes, height, clampf(delta * 4.0, 0.0, 1.0))
	else:
		# Lower for long: another player, or one who sat down. A look at the floor changes nothing.
		low_time = low_time + delta if height < standing_eyes - 0.05 else 0.0
		if low_time > 20.0: standing_eyes = lerpf(standing_eyes, height, clampf(delta * 0.5, 0.0, 1.0))

# ---- helpers ----

static func smooth(value: float) -> float:
	var x := clampf(value, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)

## The frame with Y along `along` and Z as close to `side` as it gets.
static func frame(along: Vector3, side: Vector3) -> Basis:
	var y := along.normalized()
	var z := side - y * side.dot(y)
	if z.length_squared() < 1e-8: z = y.cross(Vector3.RIGHT if absf(y.x) < 0.9 else Vector3.UP)
	z = z.normalized()
	return Basis(y.cross(z), y, z)

## Two-bone IK: [the middle joint, the end, the unit direction the joint bends to].
static func bend(start: Vector3, target: Vector3, upper: float, lower: float, pole: Vector3) -> Array:
	var way := target - start
	var along := way.normalized() if way.length_squared() > 1e-10 else Vector3.DOWN
	var length := clampf(way.length(), absf(upper - lower) + 0.01, (upper + lower) * 0.9995)
	var out := pole - along * pole.dot(along)
	if out.length_squared() < 1e-8: out = along.cross(Vector3.RIGHT)
	out = out.normalized()
	var x := (upper * upper - lower * lower + length * length) / (2.0 * length)
	return [start + along * x + out * sqrt(maxf(upper * upper - x * x, 0.0)), start + along * length, out]

func _at(bone: String) -> Vector3:
	return (rest[bone] as Transform3D).origin

## Turns a bone's rest by `turn` about its own joint and puts that joint at `at`.
func _put(bone: String, turn: Basis, at: Vector3) -> void:
	var from: Transform3D = rest[bone]
	skeleton.set_bone_global_pose(index[bone], Transform3D(turn * from.basis, at))

static func _between(a: Basis, b: Basis) -> Basis:
	var size := (a.get_scale().x + b.get_scale().x) * 0.5
	return Basis(a.get_rotation_quaternion().slerp(b.get_rotation_quaternion(), 0.5)).scaled(Vector3.ONE * size)

# ---- torso ----

## 0 standing up .. 1 as low as the squat goes, from the height of the neck.
static func squat(neck_height: float) -> float:
	return clampf((NECK.y - neck_height) / (NECK.y - 0.72), 0.0, 1.0)

## A long gun is held with the chest turned away from it and the trigger hand's shoulder drawn back: only
## there has that arm room for a wrist at ease. The feet stay, empty hands and pistols change nothing.
func _turn_chest(ahead: Vector3, gun: Vector3, part: float, delta: float) -> void:
	var level := Vector3(gun.x, 0, gun.z)
	var wanted := 0.0
	if gun != Vector3.ZERO:
		var turn := ahead.signed_angle_to(level, Vector3.UP) * smooth(level.length() / gun.length() / 0.4) if level.length_squared() > 1e-6 else 0.0
		turn -= BLADE * lerpf(BLADE_SHORT, 1.0, smooth((gun.length() - 0.20) / 0.15)) * gun_side
		wanted = clampf(turn, -BLADE_LIMIT, BLADE_LIMIT) * part
	braced = move_toward(braced, 0.0 if gun == Vector3.ZERO else part, 2.0 * delta)
	var pace := absf(wanted - blade) * (BLADE_EASE_BACK if gun == Vector3.ZERO else BLADE_EASE)
	blade = move_toward(blade, wanted, clampf(pace, BLADE_SLOWEST, BLADE_SPEED) * delta)

## The chest starts to turn only for a real gain, goes on while it still gets easier, and then stays there.
func _ease_chest(part: float, delta: float) -> void:
	var here := chest_costs.y + CHEST_KEEP * eased * eased
	var gain_left := here - chest_costs.z - CHEST_KEEP * pow(eased + CHEST_TRY, 2.0)
	var gain_right := here - chest_costs.x - CHEST_KEEP * pow(eased - CHEST_TRY, 2.0)
	chest_costs = Vector3.ZERO
	if ease_way > 0.0 and gain_left < 0.0 or ease_way < 0.0 and gain_right < 0.0: ease_way = 0.0
	if ease_way == 0.0 and maxf(gain_left, gain_right) > CHEST_WORTH: ease_way = 1.0 if gain_left > gain_right else -1.0
	var gain := gain_left if ease_way > 0.0 else gain_right
	ease_speed = lerpf(ease_speed, ease_way * CHEST_PACE * smooth(gain / (2.0 * CHEST_WORTH)) * part, 1.0 - exp(-8.0 * delta))
	eased = clampf(eased + ease_speed * delta, -CHEST_EASE, CHEST_EASE)
	if part < 1.0: eased = move_toward(eased, 0.0, (1.0 - part) * delta)

func _solve_torso(head: Transform3D, ahead: Vector3) -> void:
	var neck := head * EYES_TO_NECK - ahead * LEAN_IN * braced
	# Lying down the chest rests on the floor.
	neck.y = maxf(neck.y, lerpf(0.42, 0.17, prone))
	var low := squat(neck.y)
	# Crawling with the head higher raises the chest and leaves the belly on the floor.
	var crawl := acos(clampf((neck.y - 0.15) / (NECK.y - HIPS.y), 0.06, 0.8))
	var lean := lerpf(deg_to_rad(40.0) * smooth(low), crawl, smooth(prone))
	var right := ahead.cross(Vector3.UP)
	var turn := Basis(right, -lean) * Basis.looking_at(ahead, Vector3.UP)
	torso = Transform3D(turn, neck - turn * NECK)
	var hips := torso * HIPS
	# The seat never goes through the floor (sitting or kneeling very low).
	var lift := lerpf(0.27, 0.115, smooth(prone)) - hips.y
	if lift > 0.0: torso.origin.y += lift
	joints["neck"] = torso * NECK
	joints["hips"] = torso * HIPS
	_put("torso", turn, torso * _at("torso"))

# ---- legs ----

func _solve_legs(ahead: Vector3, stance: int, delta: float, changing: bool) -> void:
	var hips: Vector3 = joints.hips
	var body := global_transform if is_inside_tree() else transform
	var hips_world := body * Vector3(hips.x, 0, hips.z)
	var unit := body.basis.get_scale().x
	# The hips' speed over the ground decides how far ahead a foot lands. A jump is no speed.
	if last_hips == Vector3.INF or hips_world.distance_to(last_hips) > 0.8 * unit:
		feet.clear()
		velocity = Vector3.ZERO
	elif delta > 0.0:
		var now := (hips_world - last_hips) / delta
		velocity = velocity.lerp(now, clampf(delta * 10.0, 0.0, 1.0))
	last_hips = hips_world
	var right := ahead.cross(Vector3.UP)
	var low := squat((joints.neck as Vector3).y)
	var speed := velocity.length() / unit
	var moving := smooth((speed - 0.1) / 0.5)
	# Below the middle of the body when it leans; the squat has one foot in front of the other.
	var middle := hips.lerp(joints.neck, 0.45 * (1.0 - smooth(prone)))
	var straight := lerpf(1.0, 0.0, moving)
	for side in ["R", "L"]:
		var sign := 1.0 if side == "R" else -1.0
		var stagger := lerpf(0.0, 0.17, smooth(low)) * straight * -sign
		var standing := Vector3(middle.x, 0, middle.z) + right * sign * lerpf(FOOT_SPREAD, 0.15, low) + ahead * (stagger - 0.03)
		var lying := Vector3(hips.x, 0, hips.z) - ahead * 0.80 + right * sign * 0.17
		_step(side, body, standing.lerp(lying, smooth(prone)), ahead, speed, delta, changing)
	for side in ["R", "L"]: _solve_leg(side, body.affine_inverse(), ahead, right, low)

## Keeps a foot where it stands and swings it to its new place once the body has left it.
func _step(side: String, body: Transform3D, home: Vector3, ahead: Vector3, speed: float, delta: float, changing: bool) -> void:
	var unit := body.basis.get_scale().x
	var place := body * home
	var facing := body.basis.orthonormalized() * ahead
	if not feet.has(side):
		feet[side] = {"at": place, "forward": facing, "from": place, "from_forward": facing, "to": place, "to_forward": facing, "time": 1.0, "length": 0.3}
	var foot: Dictionary = feet[side]
	var length := lerpf(0.34, 0.20, clampf(speed / 3.0, 0.0, 1.0))
	if foot.time < 1.0:
		foot.time = minf(foot.time + delta / float(foot.length), 1.0)
		# The landing place follows the body, half a stance ahead of it.
		foot.to = place + velocity * (length * 0.55)
		foot.to_forward = facing
		var part := smooth(foot.time)
		foot.at = (foot.from as Vector3).lerp(foot.to, part)
		foot.forward = (foot.from_forward as Vector3).slerp(foot.to_forward, part) if (foot.from_forward as Vector3).dot(facing) > -0.95 else facing
		return
	var gap := (foot.at as Vector3) - place
	# Landed ahead of a walking body: it stands until the body has passed over it.
	if speed > 0.3: gap -= velocity.normalized() * maxf(gap.dot(velocity.normalized()), 0.0)
	var away := gap.length() / unit
	var other: Dictionary = feet.get("L" if side == "R" else "R", {})
	var other_down: bool = other.is_empty() or float(other.time) >= (1.0 if speed < 1.6 else 0.6)
	var turned := (foot.forward as Vector3).angle_to(facing)
	var allowed := lerpf(0.10, 0.26, clampf(speed / 2.5, 0.0, 1.0))
	if (away > allowed or turned > deg_to_rad(32.0) or (changing and away > 0.05)) and (other_down or away > 0.9):
		foot.from = foot.at
		foot.from_forward = foot.forward
		foot.to = place
		foot.to_forward = facing
		foot.time = 0.0
		foot.length = length

func _solve_leg(side: String, to_body: Transform3D, ahead: Vector3, right: Vector3, low: float) -> void:
	var sign := 1.0 if side == "R" else -1.0
	var foot: Dictionary = feet[side]
	var flat := smooth(prone)
	var hip := torso * _at("thigh" + side)
	var knee_rest := _at("shin" + side)
	var ankle_rest := _at("foot" + side)
	var upper := _at("thigh" + side).distance_to(knee_rest)
	var lower := knee_rest.distance_to(ankle_rest)
	var ground := to_body * (foot.at as Vector3)
	var facing := (to_body.basis.orthonormalized() * (foot.forward as Vector3)).normalized()
	var swing: float = sin(PI * foot.time) if foot.time < 1.0 else 0.0
	var moved: float = (foot.to as Vector3).distance_to(foot.from) * to_body.basis.get_scale().x
	var ankle := Vector3(ground.x, ANKLE_HEIGHT, ground.z)
	# Heel up: the back foot of a squat, a foot the hips have left behind, the toes when lying.
	var behind := (Vector3(hip.x, 0, hip.z) - Vector3(ground.x, 0, ground.z)).dot(facing)
	var pitch := lerpf(0.0, deg_to_rad(42.0), smooth(low) * smooth((behind - 0.0) / 0.22))
	pitch = maxf(pitch, deg_to_rad(38.0) * smooth((behind - 0.10) / 0.35) * (1.0 - flat))
	pitch = lerpf(pitch, deg_to_rad(62.0), flat)
	# The foot turns about the ball, 13 cm in front of the ankle: raising the heel raises the ankle.
	ankle += Vector3.UP * (0.13 * sin(pitch) + ANKLE_HEIGHT * (cos(pitch) - 1.0)) + facing * 0.13 * (1.0 - cos(pitch))
	ankle.y += swing * clampf(moved * 0.18, 0.015, 0.11) * lerpf(1.0, 0.5, flat)
	# Lying, the foot stands on its toes, not on the ball.
	ankle.y += TOES * flat
	# Never out of the leg's reach: the heel comes up first, then the foot follows.
	var way := ankle - hip
	if way.length() > (upper + lower) * 0.998: ankle = hip + way.normalized() * (upper + lower) * 0.998
	var pole := ahead * lerpf(1.0, 0.35, flat) + right * sign * lerpf(0.10, 0.28, low) + right * sign * flat * 0.9 + Vector3.DOWN * flat * 0.2
	var solved := bend(hip, ankle, upper, lower, pole)
	var knee: Vector3 = solved[0]
	# A knee never goes through the floor.
	if knee.y < lerpf(0.075, 0.11, flat):
		pole += Vector3.UP * 1.2 + right * sign * 0.4
		solved = bend(hip, ankle, upper, lower, pole)
		knee = solved[0]
	var front := Vector3.FORWARD
	var thigh_turn := frame(knee - hip, solved[2]) * frame(knee_rest - _at("thigh" + side), front).inverse()
	var shin_turn := frame(solved[1] - knee, solved[2]) * frame(ankle_rest - knee_rest, front).inverse()
	var foot_turn := Basis(facing.cross(Vector3.UP), -pitch) * Basis.looking_at(facing, Vector3.UP)
	_put("thigh" + side, thigh_turn, hip)
	_put("shin" + side, shin_turn, knee)
	_put("knee" + side, _between(thigh_turn, shin_turn), knee)
	_put("foot" + side, foot_turn, solved[1])
	joints["hip" + side] = hip
	joints["knee" + side] = knee
	joints["ankle" + side] = solved[1]
	# The lowest point of the sole: the ball of the foot, or the heel.
	joints["sole" + side] = minf((solved[1] + foot_turn * Vector3(0, -ANKLE_HEIGHT, -0.13)).y, (solved[1] + foot_turn * Vector3(0, -ANKLE_HEIGHT, 0.05)).y)

# ---- arms ----

## The hand's rest turned to the glove: the model's hand bone in the glove's own axes.
func _hand_rest(side: String) -> Basis:
	var z := (_at("fore" + side) - _at("hand" + side)).normalized()
	var thumb := Vector3(THUMB.x * (1.0 if side == "R" else -1.0), THUMB.y, THUMB.z)
	var y := (thumb - z * thumb.dot(z)).normalized()
	return Basis(y.cross(z), y, z)

func _solve_arm(side: String, glove: Transform3D, delta: float) -> void:
	var sign := 1.0 if side == "R" else -1.0
	var hand := glove.basis.orthonormalized()
	var goal := 1.0 if empty.get(side, false) else 0.0
	emptied[side] = move_toward(emptied.get(side, goal), goal, delta / EMPTY_TIME)
	var bare: float = emptied[side]
	var wrist := glove * GLOVE_WRIST.lerp(EMPTY_WRIST, bare)
	var shoulder_rest := _at("arm" + side)
	var elbow_rest := _at("fore" + side)
	var wrist_rest := _at("hand" + side)
	arm_upper = shoulder_rest.distance_to(elbow_rest)
	var axis := (wrist_rest - elbow_rest).normalized()
	# Where the empty wrist bends, along the same forearm.
	var bend_rest := wrist_rest - axis * EMPTY_BACK * bare
	arm_lower = elbow_rest.distance_to(bend_rest)
	arm_sign = sign
	arm_wrist = wrist
	arm_hand = hand
	arm_trunk = torso
	var collar := torso * _at("clav" + side)
	var shoulder := _shoulder_for(torso, torso * shoulder_rest)
	var clav_turn := Basis(Quaternion((torso.basis * (shoulder_rest - _at("clav" + side))).normalized(), (shoulder - collar).normalized())) * torso.basis
	_put("clav" + side, clav_turn, collar)
	arm_shoulder = shoulder
	var out := _elbow_side(side, delta)
	# The last word: whatever hand it is, shoulder and elbow stay within a person's range.
	var held := _held(_elbow_at(out))
	var elbow: Vector3 = held[0]
	var cuff: Vector3 = held[1]
	# The chest goes by the glove itself, wherever its wrist bends.
	arm_wrist = glove * GLOVE_WRIST.lerp(CHEST_WRIST, bare)
	arm_lower = elbow_rest.distance_to(wrist_rest)
	chest_costs += _chest_costs(out, torso * shoulder_rest)
	arm_lower = elbow_rest.distance_to(bend_rest)
	arm_trunk = torso
	arm_shoulder = shoulder
	# The turn of the drawn upper arm about itself.
	arm_wrist = cuff
	_strain(elbow)
	var up := (elbow - shoulder).normalized()
	var fore := (cuff - elbow).normalized()
	var firm := smooth(arm_hinge / 0.35)
	var roll := lerpf(rolls.get(side, clampf(arm_roll, -ARM_OUT, ARM_IN)), clampf(arm_roll, -ARM_OUT, ARM_IN), lerpf(minf(delta * 6.0, 1.0), 1.0, firm))
	if rolls.has(side): roll = move_toward(float(rolls[side]), roll, ROLL_SPEED * delta)
	rolls[side] = roll
	# The outside of the bend: the elbow pad's side.
	var pad := -_ahead_of(up).rotated(up, -roll * sign)
	var hinge := up.cross(pad)
	var fore_pad := hinge.cross(fore).normalized()
	var back := elbow_rest - (shoulder_rest + wrist_rest) * 0.5
	var arm_turn := frame(up, pad) * frame(elbow_rest - shoulder_rest, back).inverse()
	var fore_turn := frame(fore, fore_pad) * frame(wrist_rest - elbow_rest, back).inverse()
	# The hand's roll about the forearm goes to the forearm, the elbow and the cuff.
	var hand_turn := hand * _hand_rest(side).inverse()
	var rest_turn := (fore_turn.inverse() * hand_turn).get_rotation_quaternion()
	var twist := wrapf(2.0 * atan2(Vector3(rest_turn.x, rest_turn.y, rest_turn.z).dot(axis), rest_turn.w), -PI, PI)
	twist = clampf(move_toward(twists.get(side, twist), twist, ROLL_SPEED * delta), -FOREARM_TWIST, FOREARM_TWIST)
	twists[side] = twist
	fore_turn = fore_turn * Basis(axis, twist * FOREARM_ROLL)
	var hand_size := glove.basis.get_scale().x
	_put("arm" + side, arm_turn, shoulder)
	_put("fore" + side, fore_turn, elbow)
	_put("elbow" + side, _between(arm_turn, fore_turn), elbow)
	# The glove keeps its own size whatever the body's scale.
	_put("wrist" + side, _between(fore_turn, hand_turn.scaled(Vector3.ONE * hand_size)), glove * GLOVE_WRIST)
	_put("hand" + side, hand_turn.scaled(Vector3.ONE * hand_size), glove * GLOVE_WRIST)
	_bend_cuff(side, bare, fore_turn, hand_turn, cuff, wrist, glove * GLOVE_WRIST, hand_size)
	joints["shoulder" + side] = shoulder
	joints["elbow" + side] = elbow
	joints["wrist" + side] = wrist
	joints["cuff" + side] = cuff
	joints["stretch" + side] = maxf(elbow.distance_to(shoulder) / arm_upper, cuff.distance_to(elbow) / arm_lower)
	joints["sleeve" + side] = Transform3D(fore_turn, cuff - fore_turn * bend_rest)

# ---- the empty hand's cuff ----

## side -> {"held" = the model's own cuff, "bare" = the empty hand's, "bones" = its rings, "at" = their rest
## places from the glove's opening, "shares" = how much of the forearm's, the wrist's and the hand's movement the
## model's own cuff has there}.
var cuffs := {}

## Takes both cuffs out of the gear's mesh, and makes from each the one an empty hand wears: the same shape and
## texture, cut into more rings, each on its own bone. What holds something keeps the model's cuff.
func _make_cuffs() -> String:
	var gear: MeshInstance3D = null
	for view in meshes: if (view as Node).name.contains("Gear") and (view as Node).name.contains("Upper"): gear = view
	if gear == null or gear.skin == null: return "VR body model lost its gear"
	var source := gear.mesh
	var arrays := source.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var order: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var skin_bones = arrays[Mesh.ARRAY_BONES]
	var weights = arrays[Mesh.ARRAY_WEIGHTS]
	var per: int = skin_bones.size() / points.size()
	# Which corners are one piece.
	var places := {}
	var piece := PackedInt32Array()
	for i in points.size():
		var key := Vector3i((points[i] * 100000.0).round())
		if not places.has(key): places[key] = i
		piece.append(places[key])
	var root := func(i: int) -> int:
		while piece[i] != i:
			piece[i] = piece[piece[i]]
			i = piece[i]
		return i
	for t in range(0, order.size(), 3):
		var a: int = root.call(order[t])
		for k in [1, 2]:
			var b: int = root.call(order[t + k])
			if a != b: piece[b] = a
	var left_over := order
	for side in ["R", "L"]:
		var mine := -1
		for i in points.size():
			for k in per:
				var bind := int(skin_bones[i * per + k])
				var bone := gear.skin.get_bind_bone(bind)
				if bone < 0: bone = skeleton.find_bone(gear.skin.get_bind_name(bind))
				if bone == index["hand" + side] and weights[i * per + k] > 0.9: mine = root.call(i)
			if mine >= 0: break
		if mine < 0: return "VR body model lost its cuff"
		var tube := PackedInt32Array()
		var others := PackedInt32Array()
		for t in range(0, left_over.size(), 3):
			var to := tube if root.call(left_over[t]) == mine else others
			for k in 3: to.append(left_over[t + k])
		left_over = others
		var held := _worn(gear, _part(source, arrays, tube), "CuffHeld" + side, gear.skin)
		var rings := PackedFloat32Array()
		for k in CURVE_RINGS: rings.append(lerpf(CURVE_START, CURVE_TO, float(k) / (CURVE_RINGS - 1)))
		var skin := Skin.new()
		var bones := PackedInt32Array()
		var axis := (_at("hand" + side) - _at("fore" + side)).normalized()
		for k in CURVE_RINGS:
			bones.append(skeleton.add_bone("cuff%s%d" % [side, k]))
			var place := Transform3D(Basis.IDENTITY, _at("hand" + side) + axis * rings[k])
			skeleton.set_bone_rest(bones[k], place)
			skin.add_bind(bones[k], place.affine_inverse())
		var bare := _worn(gear, _ringed(source, arrays, tube, _at("hand" + side), axis, rings), "CuffBare" + side, skin)
		bare.visible = false
		cuffs[side] = {"held": held, "bare": bare, "bones": bones, "at": rings, "shares": _shares(gear, arrays, tube, side, axis, rings)}
	gear.mesh = _part(source, arrays, left_over)
	return ""

## The weights of the model's cuff at these rings: the mean of its corners just behind and just before each.
func _shares(gear: MeshInstance3D, arrays: Array, tube: PackedInt32Array, side: String, axis: Vector3, rings: PackedFloat32Array) -> PackedVector3Array:
	var binds := {}
	for i in gear.skin.get_bind_count():
		var bone := gear.skin.get_bind_bone(i)
		if bone < 0: bone = skeleton.find_bone(gear.skin.get_bind_name(i))
		for k in 3: if bone == index[["fore", "wrist", "hand"][k] + side]: binds[i] = k
	var per: int = arrays[Mesh.ARRAY_BONES].size() / arrays[Mesh.ARRAY_VERTEX].size()
	# Millimetre along the cuff -> [the sum of the weights, how many].
	var sums := {}
	for i in tube:
		var key := roundi(((arrays[Mesh.ARRAY_VERTEX][i] as Vector3) - _at("hand" + side)).dot(axis) * 1000.0)
		if not sums.has(key): sums[key] = [Vector3.ZERO, 0]
		for k in per:
			var part: int = binds.get(int(arrays[Mesh.ARRAY_BONES][i * per + k]), -1)
			if part >= 0: sums[key][0][part] += arrays[Mesh.ARRAY_WEIGHTS][i * per + k]
		sums[key][1] += 1
	var places := sums.keys()
	places.sort()
	var out := PackedVector3Array()
	for at in rings:
		var before: int = places[0]
		var after: int = places[-1]
		for key in places:
			if key <= at * 1000.0: before = key
			elif key < after: after = key
		var a: Vector3 = sums[before][0] / sums[before][1]
		var b: Vector3 = sums[after][0] / sums[after][1]
		out.append(a.lerp(b, clampf((at * 1000.0 - before) / maxf(after - before, 1.0), 0.0, 1.0)))
	return out

func _worn(like: MeshInstance3D, mesh: Mesh, called: String, skin: Skin) -> MeshInstance3D:
	var view := MeshInstance3D.new()
	view.name = called
	view.mesh = mesh
	view.skin = skin
	view.layers = like.layers
	view.cast_shadow = like.cast_shadow
	view.custom_aabb = like.custom_aabb
	view.transform = like.transform
	like.get_parent().add_child(view)
	view.skeleton = view.get_path_to(skeleton) if view.is_inside_tree() else like.skeleton
	meshes.append(view)
	return view

static func _part(source: Mesh, arrays: Array, order: PackedInt32Array) -> ArrayMesh:
	var taken := arrays.duplicate()
	taken[Mesh.ARRAY_INDEX] = order
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, taken, [], {}, source.surface_get_format(0) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS)
	mesh.surface_set_material(0, source.surface_get_material(0))
	return mesh

## These triangles cut at every ring, and hung on the rings: a corner between two rings goes with both.
static func _ringed(source: Mesh, arrays: Array, order: PackedInt32Array, from: Vector3, axis: Vector3, rings: PackedFloat32Array) -> ArrayMesh:
	var corners := []
	for i in order:
		corners.append([arrays[Mesh.ARRAY_VERTEX][i], arrays[Mesh.ARRAY_NORMAL][i], arrays[Mesh.ARRAY_TEX_UV][i]])
	for at in rings:
		var cut := []
		for t in range(0, corners.size(), 3):
			var far := []
			for k in 3:
				var d := ((corners[t + k][0] as Vector3) - from).dot(axis) - at
				far.append(0.0 if absf(d) < 0.0002 else d)
			if maxf(maxf(far[0], far[1]), far[2]) <= 0.0 or minf(minf(far[0], far[1]), far[2]) >= 0.0:
				cut.append_array(corners.slice(t, t + 3))
				continue
			# Each side of the ring keeps its polygon.
			for part in [1.0, -1.0]:
				var shape := []
				for k in 3:
					var a: Array = corners[t + k]
					var b: Array = corners[t + (k + 1) % 3]
					var da: float = far[k] * part
					var db: float = far[(k + 1) % 3] * part
					if da >= 0.0: shape.append(a)
					if da * db < 0.0:
						# The same corner from both of the edge's triangles.
						var w := da / (da - db)
						shape.append([(a[0] as Vector3).lerp(b[0], w), (a[1] as Vector3).lerp(b[1], w).normalized(), (a[2] as Vector2).lerp(b[2], w)])
				for k in range(1, shape.size() - 1): cut.append_array([shape[0], shape[k], shape[k + 1]])
		corners = cut
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for corner in corners:
		var along := clampf((((corner[0] as Vector3) - from).dot(axis) - rings[0]) / (rings[1] - rings[0]), 0.0, rings.size() - 1.0)
		var ring := mini(int(along), rings.size() - 2)
		tool.set_normal(corner[1])
		tool.set_uv(corner[2])
		tool.set_bones(PackedInt32Array([ring, ring + 1, 0, 0]))
		tool.set_weights(PackedFloat32Array([1.0 - along + ring, along - ring, 0.0, 0.0]))
		tool.add_vertex(corner[0])
	tool.index()
	tool.generate_tangents()
	var mesh := tool.commit()
	mesh.surface_set_material(0, source.surface_get_material(0))
	return mesh

## The empty hand's cuff from the sleeve to the glove, along an arc that starts with the one's direction and ends
## with the other's; the hand's roll that is left is spread along it. While a hand takes something or lets go
## (`bare` between 0 and 1) it goes over from the shape of the model's own cuff.
func _bend_cuff(side: String, bare: float, fore_turn: Basis, hand_turn: Basis, sleeve: Vector3, wrist: Vector3, opening: Vector3, hand_size: float) -> void:
	var cuff: Dictionary = cuffs[side]
	(cuff.held as Node3D).visible = bare <= 0.0
	(cuff.bare as Node3D).visible = bare > 0.0
	if bare <= 0.0: return
	var axis := (_at("hand" + side) - _at("fore" + side)).normalized()
	var back := EMPTY_BACK * bare
	var from := fore_turn.orthonormalized()
	var to := hand_turn.orthonormalized()
	var half := _between(from, to.scaled(Vector3.ONE * hand_size))
	var f := from * axis
	var h := to * axis
	var angle := f.angle_to(h)
	var hinge := f.cross(h).normalized() if angle > 0.001 else from.x
	var rest_turn := ((Basis(hinge, angle) * from).inverse() * to).get_rotation_quaternion()
	var roll := wrapf(2.0 * atan2(Vector3(rest_turn.x, rest_turn.y, rest_turn.z).dot(axis), rest_turn.w), -PI, PI)
	var start := f * (CURVE_FROM + back)
	var end := h * (CURVE_TO + back) * hand_size
	# An arc, as long as both ends are as far from the bend.
	var pull := cos(angle * 0.5)
	var over := smooth(bare)
	for k in CURVE_RINGS:
		var along: float = cuff.at[k]
		var turn := from
		var at := sleeve + f * (along + back)
		var size := 1.0
		if along > CURVE_FROM:
			var u := (along - CURVE_FROM) / (CURVE_TO - CURVE_FROM)
			var v := 1.0 - u
			var sum := v * v + 2.0 * u * v * pull + u * u
			var place := start * v * v + end * u * u
			# Its direction there (the curve's derivative).
			var way := ((end * u - start * v) * sum - place * ((u - v) + (v - u) * pull)).normalized()
			turn = Basis(hinge, clampf(f.signed_angle_to(way, hinge), 0.0, angle)) * Basis(f, roll * smooth(u)) * from
			at = sleeve.lerp(wrist, smooth(u)) + place / sum
			size = lerpf(1.0, hand_size, u)
		turn = turn.scaled(Vector3.ONE * size)
		if over < 1.0:
			# Where the model's cuff has this ring.
			var share: Vector3 = cuff.shares[k]
			var spot := (sleeve + f * (along + back)) * share.x + (opening + half * axis * along) * share.y + (opening + h * along * hand_size) * share.z
			var held := from.scaled(Vector3.ONE * share.x)
			for axis_of in 3: held[axis_of] += half[axis_of] * share.y + to[axis_of] * hand_size * share.z
			var held_size := lerpf(lerpf(1.0, half.get_scale().x, share.y), hand_size, share.z)
			at = spot.lerp(at, over)
			turn = Basis(held.orthonormalized().get_rotation_quaternion().slerp(turn.get_rotation_quaternion(), over)).scaled(Vector3.ONE * lerpf(held_size, size, over))
		skeleton.set_bone_global_pose(cuff.bones[k], Transform3D(turn, at))

## The shoulder that goes with this hand: the blade slides towards a far or a high one, away from a near one.
func _shoulder_for(trunk: Transform3D, at: Vector3) -> Vector3:
	var place := at + trunk.basis.y * 0.035 * smooth((arm_wrist.y - at.y) / 0.35)
	if arm_sign == gun_side: place += trunk.basis.z * DRAW_BACK * braced * smooth((0.40 - place.distance_to(arm_wrist)) / 0.20)
	var way := arm_wrist - place
	var far := way.length()
	if far < 0.001: return place
	way /= far
	var most := arm_upper + arm_lower
	var easy := most * REACH_EASY
	var room := most - easy
	var slide := 0.0
	if far > easy: slide = far - (most - room * exp(-(far - easy) / room))
	# As near as a bent elbow lets the hand get.
	var nearest := bent_reach() * 1.35
	if far < nearest: slide = -(nearest - far) * 0.6
	var limit := lerpf(BLADE_REACH, BLADE_REACH_BACK, smooth(way.dot(trunk.basis.z) + maxf(-way.y, 0.0) * 0.5 + (0.6 if slide < 0.0 else 0.0)))
	return place + way * limit * tanh(slide / limit)

## From the shoulder to the wrist with the elbow bent as far as it goes.
func bent_reach() -> float:
	return sqrt(arm_upper * arm_upper + arm_lower * arm_lower + 2.0 * arm_upper * arm_lower * cos(ELBOW_BEND))

## The elbow on that side of the line from the shoulder to the wrist.
func _elbow_at(out: Vector3) -> Vector3:
	return bend(arm_shoulder, arm_wrist, arm_upper, arm_lower, out)[0]

## This elbow and the end of its sleeve, within what a person's shoulder and elbow allow. The end is the wrist
## itself wherever such an arm gets there; the bones keep their length.
func _held(elbow: Vector3) -> Array:
	var at := arm_trunk.basis.inverse() * (elbow - arm_shoulder).normalized()
	at.x *= arm_sign
	var free := at
	at.z = minf(at.z, sin(lerpf(ARM_BACK, ARM_ASIDE_BACK, absf(at.x))))
	at.x = maxf(at.x, -sin(lerpf(ARM_ACROSS, ARM_ACROSS_BACK, clampf(at.z * 2.0, 0.0, 1.0))))
	# What the limits take away goes up or down.
	if at != free: at.y = sqrt(maxf(1.0 - at.x * at.x - at.z * at.z, 0.0)) * (1.0 if at.y > 0.0 else -1.0)
	at.x *= arm_sign
	var up := (arm_trunk.basis * at).normalized()
	var place := arm_shoulder + up * arm_upper
	var fore := (arm_wrist - place).normalized()
	var ahead := _ahead_of(up)
	var bend_by := up.angle_to(fore)
	var aside := fore - up * up.dot(fore)
	var turn := atan2(ahead.cross(aside).dot(up), ahead.dot(aside)) * -arm_sign
	# Nearly straight, any side is the hinge's; from there on it is held harder and harder.
	var room := deg_to_rad(0.5) / maxf(sin(bend_by), 0.01) if bend_by < deg_to_rad(20.0) else 0.0
	var held_turn := clampf(turn, -ARM_OUT - room, ARM_IN + room)
	if held_turn != turn or bend_by > ELBOW_BEND:
		fore = up * cos(minf(bend_by, ELBOW_BEND)) + ahead.rotated(up, -held_turn * arm_sign) * sin(minf(bend_by, ELBOW_BEND))
	return [place, place + fore * arm_lower]

## What this arm would have to bear with the chest a little to the right, as it is, a little to the left.
func _chest_costs(out: Vector3, rest_shoulder: Vector3) -> Vector3:
	var neck: Vector3 = joints.neck
	var costs := Vector3.ZERO
	for k in 3:
		var turn := Basis(Vector3.UP, (k - 1) * CHEST_TRY)
		arm_trunk = Transform3D(turn * torso.basis, neck + turn * (torso.origin - neck))
		arm_shoulder = _shoulder_for(arm_trunk, neck + turn * (rest_shoulder - neck))
		var along := (arm_wrist - arm_shoulder).normalized()
		var best := INF
		# The elbow goes along.
		for aside in [-0.35, 0.0, 0.35]: best = minf(best, _strain(_elbow_at(out.rotated(along, aside))) + _missing() + 0.3 * absf(aside))
		costs[k] = best
	return costs

## What it costs that the hand is out of this arm's reach.
func _missing() -> float:
	return 60.0 * maxf(arm_shoulder.distance_to(arm_wrist) - (arm_upper + arm_lower) * 0.985, 0.0)

## The arm being solved (_strain reads it at every try): body metres.
var arm_sign := 1.0
## Which gloves hold nothing ("R", "L"; vr_rig.gd), and how far each arm has gone over to that (0 to 1).
var empty := {}
var emptied := {}
var arm_trunk := Transform3D.IDENTITY
var arm_shoulder := Vector3.ZERO
var arm_wrist := Vector3.ZERO
var arm_hand := Basis.IDENTITY
var arm_upper := 0.27
## 1 = the elbow stays down or out.
var arm_low := 1.0
var arm_lower := 0.27
## Of the last elbow tried: how much of a hinge the bend leaves (0 = a straight arm), and how far the upper
## arm is turned about itself (inwards positive).
var arm_hinge := 0.0
var arm_roll := 0.0

## Where the forearm of a bent elbow points when the upper arm goes from hanging straight to `up`, unturned.
func _ahead_of(up: Vector3) -> Vector3:
	var x := up.dot(arm_trunk.basis.x)
	var y := up.dot(arm_trunk.basis.y)
	var z := up.dot(arm_trunk.basis.z)
	var part := z / maxf(1.0 - y, 0.0005)
	return (arm_trunk.basis * Vector3(x * part, -z, -1.0 + z * part)).normalized()

## The cost of a joint `past` its easy range (radians): it grows from nothing, so no elbow hangs on an edge.
static func _tight(past: float) -> float:
	var x := maxf(past + LIMIT_MARGIN, 0.0) / LIMIT_MARGIN
	return x * x if x < 2.0 else 4.0 * x - 4.0

## What an elbow costs: a shoulder past its limits first, an elbow up or in, in the trunk or the floor next,
## then a wrist or a forearm past theirs, then a tired arm. Smooth all round, so a small move of the hand is a small move of the elbow.
func _strain(elbow: Vector3) -> float:
	var up := (elbow - arm_shoulder).normalized()
	var fore := (arm_wrist - elbow).normalized()
	# The shoulder, in the trunk's axes.
	var out := up.dot(arm_trunk.basis.x) * arm_sign
	var behind := up.dot(arm_trunk.basis.z)
	var hard := _tight(asin(clampf(behind, -1.0, 1.0)) - lerpf(ARM_BACK, ARM_ASIDE_BACK, absf(out)))
	hard += _tight(asin(clampf(-out, -1.0, 1.0)) - lerpf(ARM_ACROSS, ARM_ACROSS_BACK, clampf(behind * 2.0, 0.0, 1.0)))
	# The hinge.
	var straight := clampf(up.dot(fore), -1.0, 1.0)
	arm_hinge = sqrt(1.0 - straight * straight)
	var firm := smooth(arm_hinge / 0.35)
	var ahead := _ahead_of(up)
	var bent := fore - up * straight
	arm_roll = atan2(ahead.cross(bent).dot(up), ahead.dot(bent)) * -arm_sign
	hard += (_tight(arm_roll - ARM_IN) + _tight(-ARM_OUT - arm_roll)) * firm
	# The forearm: the thumb against the inside of the elbow.
	var inside := fore * straight - up
	var twist := atan2(inside.cross(arm_hand.y).dot(fore), inside.dot(arm_hand.y) - inside.dot(fore) * fore.dot(arm_hand.y))
	var soft := _tight(absf(twist) - FOREARM_TWIST) * firm
	# The wrist.
	var palm := -arm_sign * atan2(-fore.dot(arm_hand.x), -fore.dot(arm_hand.z))
	var thumb := asin(clampf(-fore.dot(arm_hand.y), -1.0, 1.0))
	soft += _tight(palm - WRIST_PALM) + _tight(-WRIST_BACK - palm) + _tight(thumb - WRIST_THUMB) + _tight(-WRIST_LITTLE - thumb)
	var cost := 14.0 * hard + 1.6 * soft
	# Down or out, whatever the hand does.
	var line := arm_wrist - arm_shoulder
	var side := elbow - arm_shoulder
	side -= line * (side.dot(line) / maxf(line.length_squared(), 1e-4))
	var flat := smooth(prone)
	var wrong := maxf(side.y * (1.0 - flat), -side.dot(Vector3(arm_trunk.basis.x.x, 0, arm_trunk.basis.x.z).normalized() * arm_sign))
	if wrong > 0.0: cost += arm_low * (40.0 * wrong + 3000.0 * wrong * wrong)
	var into := arm_trunk.affine_inverse()
	var local := into * elbow
	if local.y < 1.46 and absf(local.z) < 0.16: cost += 40.0 * maxf(0.215 - local.x * arm_sign, 0.0)
	cost += 60.0 * maxf(0.055 - elbow.y, 0.0)
	# Nor the forearm through the trunk.
	var middle := into * (elbow + (arm_wrist - elbow) * 0.45)
	if middle.y < 1.46 and middle.y > 0.95: cost += 40.0 * maxf(minf(0.21 - absf(middle.x), 0.15 - absf(middle.z)), 0.0)
	cost += 0.25 * (palm * palm + 4.0 * thumb * thumb) + 0.10 * twist * twist * firm + 0.10 * arm_roll * arm_roll * firm
	cost += 0.5 * (1.0 - out * 0.35) + 0.8 * up.y * (1.0 - flat)
	return cost

## The side of the line from shoulder to hand the elbow is on: the easiest place on its way round, kept while it is good
## enough, reached at an elbow's pace.
func _elbow_side(side: String, delta: float) -> Vector3:
	# Over the shoulder to the back the elbow has to go up.
	var there := torso.affine_inverse() * arm_wrist
	arm_low = 1.0 - 0.95 * smooth((there.z + 0.08) / 0.16) * smooth((there.y - 1.25) / 0.2)
	var line := arm_wrist - arm_shoulder
	var along := line.normalized()
	var last: Dictionary = elbows.get(side, {})
	var out: Vector3
	var goal := 0.0
	if last.is_empty():
		out = (Vector3.DOWN - along * along.dot(Vector3.DOWN))
		out = out.normalized() if out.length_squared() > 0.01 else (torso.basis.z - along * along.dot(torso.basis.z)).normalized()
	else:
		# Turned with the arm.
		out = last.out
		if (last.way as Vector3).dot(along) > -0.98: out = Basis(Quaternion(last.way, along)) * out
		out = (out - along * along.dot(out)).normalized()
		goal = last.goal
	# All around, from the place it is going to.
	var costs := []
	var best := 0
	for k in SPOTS:
		costs.append(_strain(_elbow_at(out.rotated(along, goal + TAU * k / SPOTS))))
		if costs[k] < costs[best]: best = k
	var near := 0
	var way := 1 if costs[1] < costs[SPOTS - 1] else -1
	while costs[posmod(near + way, SPOTS)] < costs[posmod(near, SPOTS)] and absi(near) < SPOTS: near += way
	var here := _refined(out, along, goal, near, costs)
	# Another way for the elbow has to be worth the trip.
	if last.is_empty() or posmod(near, SPOTS) != best:
		var other := _refined(out, along, goal, best if best <= SPOTS / 2 else best - SPOTS, costs)
		if last.is_empty() or other.y < here.y - ELBOW_WORTH: here = other
	goal = here.x
	if last.is_empty(): goal = wrapf(goal, -PI, PI)
	elif absf(goal) > PI * 1.2: goal = wrapf(goal, -PI, PI)
	var step := goal
	if not last.is_empty():
		step = signf(goal) * maxf(absf(goal) - ELBOW_REST, 0.0)
		step = clampf(step * (1.0 - exp(-ELBOW_EASE * delta)), -ELBOW_PACE * delta, ELBOW_PACE * delta)
	out = out.rotated(along, step)
	elbows[side] = {"way": along, "out": out, "goal": goal - step}
	return out

## [how far round, its cost] of the lowest point about spot `k`.
func _refined(out: Vector3, along: Vector3, goal: float, k: int, costs: Array) -> Vector2:
	var at := goal + TAU * k / SPOTS
	var least: float = costs[posmod(k, SPOTS)]
	var size := TAU / SPOTS
	for turn in 5:
		size *= 0.5
		for sign in [1.0, -1.0]:
			var cost := _strain(_elbow_at(out.rotated(along, at + size * sign)))
			if cost < least:
				least = cost
				at += size * sign
				break
	return Vector2(at, least)

const SPOTS := 20
const ELBOW_WORTH := 0.8

## The bend of a wrist, from the direction of its forearm in the glove's axes: x = towards the palm or
## the back of the hand, y = towards the thumb or the little finger (radians).
static func wrist_bend(back: Vector3) -> Vector2:
	return Vector2(atan2(back.x, back.z), asin(clampf(back.y, -1.0, 1.0)))

## Away from the chest, level (`sign`: 1 right arm, -1 left arm).
func _outward(sign: float) -> Vector3:
	return Vector3(torso.basis.x.x, 0, torso.basis.x.z).normalized() * sign

## How far an elbow is where no arm bends to: above the line from the shoulder to the wrist, or on
## its inner side. Both from the shoulder; `offset` may be a unit direction (a pole).
## On the floor (`flat` = 1) the elbows rest on it, beside the chest.
static func elbow_wrong(offset: Vector3, way: Vector3, outward: Vector3, flat: float) -> float:
	var along := way.normalized()
	var side := offset - along * along.dot(offset)
	return maxf(maxf(side.y * (1.0 - flat), -side.dot(outward)), 0.0)

## No glove to reach (tracking lost, hand hidden): the arm hangs.
func _rest_arm(side: String, delta: float) -> void:
	var sign := 1.0 if side == "R" else -1.0
	var from := torso * _at("arm" + side)
	var down := from + Vector3.DOWN * 0.46 + torso.basis.x * sign * 0.07 - torso.basis.z * 0.12
	down.y = maxf(down.y, 0.05)
	var z := (from - down).normalized()
	var y := (-torso.basis.z - z * (-torso.basis.z).dot(z)).normalized()
	var hand := Basis(y.cross(z), y, z)
	_solve_arm(side, Transform3D(hand, down - hand * GLOVE_WRIST), delta)

# ---- what is worn ----

## The bulletproof vest on this body (origin's frame): it replaces the harness.
func vest_frame() -> Transform3D:
	return transform * torso * Transform3D(Basis.from_scale(Vector3(1.0, 1.0, 1.17)), Vector3(0.0, 0.96, -0.006))

## The watch over the left sleeve's cuff (origin's frame), its case on the palm side as on the bare glove:
## X towards the fingers, Y out of the arm, Z away from the thumb (vr_watch.gd). It goes with the
## forearm, as the cuff does under it, and has the sleeve's size.
func watch_frame() -> Transform3D:
	var hand := _hand_rest("L")
	var place := Transform3D(Basis(-hand.z, hand.x, -hand.y), _at("handL") + hand * WATCH_SPOT)
	return transform * (joints.get("sleeveL", Transform3D.IDENTITY) as Transform3D) * place

func wear_vest(on: bool) -> void:
	if harness != null: harness.visible = not on

## Only the arms and the chest (inside a cardboard box, at the jeep's gun).
func show_legs(on: bool) -> void:
	for mesh in meshes:
		if (mesh as Node).name.contains("Lower"): (mesh as MeshInstance3D).visible = on

## Stealth camouflage, with the gloves (vr_hand.gd).
func set_cloak(on: bool, delta: float) -> void:
	var target := 1.0 if on else 0.0
	if cloak == target: return
	cloak = move_toward(cloak, target, maxf(delta, 0.0) / 0.4)
	if cloak_material == null:
		cloak_material = ShaderMaterial.new()
		cloak_material.shader = preload("res://camouflage.gdshader")
		cloak_material.set_shader_parameter("base_color", CLOAK_TINT)
		cloak_material.set_shader_parameter("distortion", 0.04)
		cloak_material.set_shader_parameter("tint_color", Color(0.75, 0.9, 1.0))
		cloak_material.set_shader_parameter("tint_strength", 0.35)
		cloak_material.set_shader_parameter("rim_energy", 0.5)
		cloak_material.set_shader_parameter("rim_power", 2.5)
	cloak_material.set_shader_parameter("camouflage_amount", cloak)
	for mesh in meshes: (mesh as MeshInstance3D).material_override = cloak_material if cloak > 0.0 else null
