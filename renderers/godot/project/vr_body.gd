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
## Towards the thumb at rest (right hand; the left one is its mirror image).
const THUMB := Vector3(-0.24, 0.28, -0.31)
## Part of the hand's roll the forearm takes (the cuff and the elbow share the rest).
const FOREARM_ROLL := 0.7
## How far a wrist bends: towards the palm or the back of the hand, and towards the thumb or the little
## finger (both at once: an ellipse). FOREARM_TWIST: the palm turned up or down from thumb-up.
const WRIST_FLEX := deg_to_rad(90.0)
const WRIST_SIDE := deg_to_rad(35.0)
const FOREARM_TWIST := deg_to_rad(80.0)
## How far the supporting glove turns on a gun's handguard towards its forearm: vr_grips.json lays it
## square across the barrel, which no arm reaches from behind the gun.
const GRIP_TURN := deg_to_rad(25.0)
## How far the shoulder moves (metres) to keep the wrist within its limits.
const SHOULDER_GIVE := 0.07
## How far (metres) an elbow may be on the wrong side of the line from the shoulder to the wrist.
const ELBOW_SLACK := 0.004
## The upper arm is never drawn shorter than this part of its length.
const MIN_UPPER_ARM := 0.66
## Nor made longer than this part of it to spare the wrist.
const MAX_UPPER_ARM := 1.05
## The arm grows at most this much to stay on the glove (longer arms than Snake's).
const MAX_ARM_STRETCH := 1.45
## The bottom of the watch's case from the left wrist (glove's axes): over the cuff, close to the hand
## (seen past a gun's handguard), just clear of the glove when the hand bends.
const WATCH_SPOT := Vector3(0.030, 0.0, 0.045)
const PRONE_SPEED := 3.5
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
var poles := {}
var rolls := {}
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
	_solve_torso(head, ahead)
	_solve_legs(ahead, stance, delta, absf(prone - before) > 0.0)
	for side in ["R", "L"]:
		var glove = gloves.get("right" if side == "R" else "left")
		if glove != null: _solve_arm(side, to_body * (glove as Transform3D), delta)
		else: _rest_arm(side, delta)

## The next frame starts from its own stance and place.
func restart() -> void:
	feet.clear()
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

func _solve_torso(head: Transform3D, ahead: Vector3) -> void:
	var neck := head * EYES_TO_NECK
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
	# Never out of the leg's reach: the heel comes up first, then the foot follows.
	var way := ankle - hip
	if way.length() > (upper + lower) * 0.998: ankle = hip + way.normalized() * (upper + lower) * 0.998
	var pole := ahead * lerpf(1.0, 0.35, flat) + right * sign * lerpf(0.10, 0.28, low) + right * sign * flat * 0.9 + Vector3.DOWN * flat * 0.2
	var solved := bend(hip, ankle, upper, lower, pole)
	var knee: Vector3 = solved[0]
	# A knee never goes through the floor.
	if knee.y < 0.075:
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
	var wrist := glove * GLOVE_WRIST
	var shoulder_rest := _at("arm" + side)
	var elbow_rest := _at("fore" + side)
	var wrist_rest := _at("hand" + side)
	var upper := shoulder_rest.distance_to(elbow_rest)
	var lower := elbow_rest.distance_to(wrist_rest)
	# The shoulder goes with a far or a high hand.
	var collar := torso * _at("clav" + side)
	var shoulder := torso * shoulder_rest
	var way := wrist - shoulder
	var pull := smooth((way.length() / (upper + lower) - 0.80) / 0.25)
	shoulder += way.normalized() * 0.045 * pull + torso.basis.y * 0.035 * smooth((wrist.y - shoulder.y) / 0.35)
	var clav_turn := Basis(Quaternion((torso.basis * (shoulder_rest - _at("clav" + side))).normalized(), (shoulder - collar).normalized())) * torso.basis
	_put("clav" + side, clav_turn, collar)
	# The arm always arrives at the glove: longer arms than Snake's stretch his.
	var stretch := clampf(shoulder.distance_to(wrist) / ((upper + lower) * 0.995), 1.0, MAX_ARM_STRETCH)
	upper *= stretch
	lower *= stretch
	var pole := _elbow_pole(side, sign, shoulder, wrist, hand, upper, lower, delta)
	var solved := bend(shoulder, wrist, upper, lower, pole)
	# The hand is where the player has it: past the wrist's limits the forearm moves, not the hand.
	var elbow := wrist + hand * wrist_limit(hand.inverse() * (solved[0] as Vector3 - wrist).normalized()) * lower
	for attempt in 4:
		var local := torso.affine_inverse() * elbow
		if local.y > 1.46 or absf(local.z) > 0.13 or local.x * sign > 0.19: break
		local.x = 0.30 * sign
		elbow = wrist + hand * wrist_limit(hand.inverse() * (torso * local - wrist).normalized()) * lower
	# But no wrist turns the elbow up or in, or folds the upper arm into the shoulder: the elbow comes
	# back towards the arm's own bend as far as it takes, and the wrist bends more.
	var outward := _outward(sign)
	if not _elbow_fits(elbow, shoulder, wrist, upper, outward):
		var wanted := (elbow - wrist).normalized()
		var sound := (solved[0] as Vector3 - wrist).normalized()
		var from := 0.0
		var to := 1.0
		for attempt in 7:
			var part := (from + to) * 0.5
			if _elbow_fits(wrist + wanted.slerp(sound, part) * lower, shoulder, wrist, upper, outward): to = part
			else: from = part
		elbow = wrist + _ease_wrist(wanted.slerp(sound, to), hand, shoulder, wrist, upper, lower, outward) * lower
	shoulder = _shoulder_for(elbow, shoulder, upper)
	# The side the elbow really is on; a straight arm keeps the one it was given.
	var line := (wrist - shoulder).normalized()
	var out: Vector3 = ((solved[2] as Vector3) * 0.03 + (elbow - shoulder) - line * line.dot(elbow - shoulder)).normalized()
	# The hinge: the elbow pad is always on the outside of the bend.
	var back := elbow_rest - (shoulder_rest + wrist_rest) * 0.5
	var size := Vector3.ONE * stretch
	var arm_size := Vector3.ONE * clampf(elbow.distance_to(shoulder) / shoulder_rest.distance_to(elbow_rest), 0.5, 2.0)
	var arm_turn := (frame(elbow - shoulder, out) * frame(elbow_rest - shoulder_rest, back).inverse())
	var fore_turn := (frame(wrist - elbow, out) * frame(wrist_rest - elbow_rest, back).inverse())
	# The hand's roll about the forearm goes to the forearm, the elbow and the cuff.
	var hand_turn := hand * _hand_rest(side).inverse()
	var axis := (wrist_rest - elbow_rest).normalized()
	var rest_turn := (fore_turn.inverse() * hand_turn).get_rotation_quaternion()
	var roll := 2.0 * atan2(Vector3(rest_turn.x, rest_turn.y, rest_turn.z).dot(axis), rest_turn.w)
	roll = wrapf(roll, -PI, PI)
	# Past half a turn it keeps going the way it went, instead of flipping over.
	var last: float = rolls.get(side, 0.0)
	if absf(roll - last) > PI: roll += TAU * signf(last - roll)
	roll = clampf(roll, -3.6, 3.6)
	rolls[side] = roll
	fore_turn = fore_turn * Basis(axis, roll * FOREARM_ROLL)
	# The glove keeps its own size whatever the body's scale.
	var hand_size := glove.basis.get_scale().x
	_put("arm" + side, arm_turn.scaled(arm_size), shoulder)
	_put("fore" + side, fore_turn.scaled(size), elbow)
	_put("elbow" + side, _between(arm_turn.scaled(arm_size), fore_turn.scaled(size)), elbow)
	_put("wrist" + side, _between(fore_turn.scaled(size), hand_turn.scaled(Vector3.ONE * hand_size)), wrist)
	_put("hand" + side, hand_turn.scaled(Vector3.ONE * hand_size), wrist)
	joints["shoulder" + side] = shoulder
	joints["elbow" + side] = elbow
	joints["wrist" + side] = elbow + fore_turn * axis * lower
	joints["stretch" + side] = stretch

## The turn of a supporting glove (its visible frame in the origin's frame) about the line through its
## palm, that spares the wrist: 0 while the forearm reaches it at ease.
func grip_turn(side: String, glove: Transform3D) -> float:
	if not visible or not joints.has("shoulder" + side): return 0.0
	# The elbow at ease hangs under the shoulder.
	var elbow: Vector3 = joints["shoulder" + side] + Vector3.DOWN * 0.25
	var back := glove.basis.orthonormalized().inverse() * (transform * elbow - glove * GLOVE_WRIST).normalized()
	var aside := atan2(back.y, back.z)
	return -signf(aside) * clampf(absf(aside) - WRIST_SIDE * 0.5, 0.0, GRIP_TURN)

## The bend of a wrist, from the direction of its forearm in the glove's axes: x = towards the palm or
## the back of the hand, y = towards the thumb or the little finger (radians).
static func wrist_bend(back: Vector3) -> Vector2:
	return Vector2(atan2(back.x, back.z), asin(clampf(back.y, -1.0, 1.0)))

## The nearest direction (glove's axes) a forearm can have.
static func wrist_limit(back: Vector3) -> Vector3:
	var at := wrist_bend(back)
	var over := Vector2(at.x / WRIST_FLEX, at.y / WRIST_SIDE).length()
	if over <= 1.0: return back
	at /= over
	return Vector3(sin(at.x) * cos(at.y), sin(at.y), cos(at.x) * cos(at.y))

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

## The shoulder gives way to an elbow the upper arm is too long or too short for.
static func _shoulder_for(elbow: Vector3, shoulder: Vector3, upper: float) -> Vector3:
	var reach := elbow - shoulder
	return shoulder + reach.normalized() * clampf(reach.length() - upper, -SHOULDER_GIVE, SHOULDER_GIVE)

## The length of the upper arm that reaches an elbow, once the shoulder has given way.
static func _upper_arm(elbow: Vector3, shoulder: Vector3, upper: float) -> float:
	return elbow.distance_to(_shoulder_for(elbow, shoulder, upper))

## Below or outside the arm, out of the chest, and not too close to the shoulder.
func _elbow_fits(elbow: Vector3, shoulder: Vector3, wrist: Vector3, upper: float, outward: Vector3) -> bool:
	var local := torso.affine_inverse() * elbow
	if local.y < 1.44 and absf(local.z) < 0.12 and local.x * signf(outward.dot(torso.basis.x)) < 0.18: return false
	var from := _shoulder_for(elbow, shoulder, upper)
	return elbow.distance_to(from) > upper * MIN_UPPER_ARM and elbow_wrong(elbow - from, wrist - from, outward, smooth(prone)) <= ELBOW_SLACK

## How bent a wrist is, 1 = at its limits. `back`: the forearm's direction in the glove's axes.
static func wrist_strain(back: Vector3) -> float:
	var bent := wrist_bend(back)
	return Vector2(bent.x / WRIST_FLEX, bent.y / WRIST_SIDE).length()

## From a forearm (`back`, from the wrist) whose elbow fits, to the one near it that fits and bends the
## wrist past its limits the least: a walk in ever smaller steps, over once the wrist is within them.
## The upper arm does not grow for it: past MAX_UPPER_ARM it only gets shorter.
func _ease_wrist(back: Vector3, hand: Basis, shoulder: Vector3, wrist: Vector3, upper: float, lower: float, outward: Vector3) -> Vector3:
	var into := hand.inverse()
	var least := wrist_strain(into * back)
	var longest := maxf(_upper_arm(wrist + back * lower, shoulder, upper), upper * MAX_UPPER_ARM)
	var step := 0.32
	for attempt in 14:
		if least <= 1.0 or step < 0.008: break
		var across := back.cross(hand.y if absf(back.dot(hand.y)) < 0.9 else hand.x).normalized()
		var best := back
		for spoke in 8:
			var way := back.rotated(back.cross(across.rotated(back, TAU * spoke / 8.0)).normalized(), step)
			var strain := wrist_strain(into * way)
			if strain < least and _upper_arm(wrist + way * lower, shoulder, upper) <= longest and _elbow_fits(wrist + way * lower, shoulder, wrist, upper, outward):
				least = strain
				best = way
		if best == back: step *= 0.5
		back = best
	return back

## Which way the elbow goes: of the places it can have between the shoulder and the hand, the one
## with the least strain. The hand decides most of it, as on a real arm: only a few elbows leave
## the wrist and the forearm at ease.
func _elbow_pole(side: String, sign: float, shoulder: Vector3, wrist: Vector3, hand: Basis, upper: float, lower: float, delta: float) -> Vector3:
	var flat := smooth(prone)
	var level := torso.basis
	if flat > 0.0: level = Basis.looking_at(-Vector3(torso.basis.z.x, 0, torso.basis.z.z).normalized() if absf(torso.basis.z.y) < 0.95 else Vector3(torso.basis.y.x, 0, torso.basis.y.z).normalized(), Vector3.UP)
	var right := _outward(sign)
	# At rest: down and a little out.
	var ease := (Vector3.DOWN * lerpf(1.0, 0.35, flat) + right * lerpf(0.40, 1.1, flat) + level.z * 0.30).normalized()
	var last: Vector3 = poles.get(side, Vector3.ZERO)
	var along := (wrist - shoulder).normalized()
	var first := along.cross(ease if along.cross(ease).length_squared() > 1e-4 else level.z).normalized().cross(along)
	var into := hand.inverse()
	var trunk := torso.affine_inverse()
	var best := INF
	var angle := 0.0
	var step := TAU / 16.0
	for attempt in 22:
		# Sixteen places around the arm, then closer and closer to the best one.
		var turn := step * attempt
		if attempt >= 16:
			if attempt % 2 == 0: step *= 0.5
			turn = angle + (step if attempt % 2 == 0 else -step)
		var pole := first.rotated(along, turn)
		var elbow: Vector3 = bend(shoulder, wrist, upper, lower, pole)[0]
		var back := (elbow - wrist).normalized()
		var bent := wrist_bend(into * back)
		var strain := Vector2(bent.x / WRIST_FLEX, bent.y / WRIST_SIDE).length()
		var cost := strain * strain + 6.0 * maxf(strain - 0.9, 0.0)
		# Thumb-up is the forearm's middle: the thumb away from the point of the elbow.
		var thumb := hand.y - back * hand.y.dot(back)
		var twist := absf((-pole).signed_angle_to(thumb, back)) if thumb.length_squared() > 1e-4 else 0.0
		cost += 0.25 * twist * twist + 4.0 * maxf(twist - FOREARM_TWIST, 0.0)
		cost += 0.7 * (1.0 - pole.dot(ease))
		if last != Vector3.ZERO: cost += 0.35 * (1.0 - pole.dot(last))
		# Down or out, whatever the hand does.
		var wrong := elbow_wrong(pole, along, right, flat)
		if wrong > 0.0: cost += 4.0 + 60.0 * wrong
		# A low hand has its elbow behind the arm, not in front.
		cost += 12.0 * maxf(-pole.dot(level.z) - 0.10, 0.0) * smooth(-along.y * 2.0) * (1.0 - flat)
		# The trunk, about 19 cm to each side and 13 deep, and the floor.
		var local := trunk * elbow
		if local.y < 1.46 and absf(local.z) < 0.16: cost += 40.0 * maxf(0.225 - local.x * sign, 0.0)
		cost += 60.0 * maxf(0.055 - elbow.y, 0.0)
		if cost < best:
			best = cost
			angle = turn
	var pole := first.rotated(along, angle)
	# No jumps: the elbow swings to its new side.
	if last != Vector3.ZERO and last.dot(pole) > -0.99:
		var slow := last.slerp(pole, 1.0 - exp(-25.0 * delta)).normalized()
		# Nor a swing through a wrong side.
		for attempt in 6:
			if elbow_wrong(slow, along, right, flat) <= 0.02: break
			slow = slow.slerp(pole, 0.5).normalized()
		pole = slow
	poles[side] = pole
	return pole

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
	return transform * skeleton.get_bone_global_pose(index["foreL"]) * (rest["foreL"] as Transform3D).affine_inverse() * place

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
