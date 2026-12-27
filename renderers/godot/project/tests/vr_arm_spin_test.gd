extends SceneTree
## Snake's sleeves in VR (vr_body.gd) must not spin about the elbow while the player moves smoothly:
## in one frame a sleeve never turns about its own bone much more than the hand did. Slow, continuous
## movements at 90 frames a second, both arms. Nor does an elbow leap from one place to another, and
## its pad stays on the outside of the bend.

const VrBody = preload("res://vr_body.gd")
const Person = preload("res://tests/vr_body_limits_test.gd")
const STEP := 1.0 / 90.0
## Degrees in one frame (1800 a second). The hands here turn less than 5.
const LIMIT := 20.0
## Metres an elbow moves in one frame beyond twice the way of its hand.
const LEAP := 0.05
const SIDES := {"R": 1.0, "L": -1.0}

var failures := 0
var body: VrBody
var before := {}
var spins: Array = []
var leaps: Array = []
var loose := 0
var frames := 0
var wound := 0.0

func check(condition: bool, message: String) -> void:
	if condition: return
	push_error(message)
	failures += 1

func turned(yaw: float, pitch: float, roll: float) -> Basis:
	return Basis.from_euler(Vector3(deg_to_rad(pitch), deg_to_rad(yaw), deg_to_rad(roll)))

func turn_of(bone: String) -> Basis:
	return body.skeleton.get_bone_global_pose(body.index[bone]).basis.orthonormalized() * (body.rest[bone] as Transform3D).basis.orthonormalized().inverse()

## Degrees from `a` to `b` about `axis`, the short way.
static func twist(a: Basis, b: Basis, axis: Vector3) -> float:
	var step := (a.inverse() * b).get_rotation_quaternion()
	return rad_to_deg(wrapf(2.0 * atan2(Vector3(step.x, step.y, step.z).dot(axis), step.w), -PI, PI))

## Another player: nothing left from the last movement.
func fresh() -> void:
	if body != null: body.free()
	body = VrBody.new()
	body.setup(1)
	root.add_child(body)
	before.clear()
	spins.clear()
	leaps.clear()
	loose = 0
	frames = 0
	wound = 0.0

func frame(hands: Dictionary, yaw := 0.0, watched := true) -> void:
	var head := Basis(Vector3.UP, deg_to_rad(yaw))
	body.update(true, Transform3D(head, Vector3(0, 1.7, 0)), head * Vector3.FORWARD, 0.0, 0, {"right": hands.R, "left": hands.L}, 1.0, STEP)
	for side in SIDES:
		var hand := (hands[side] as Transform3D).basis.orthonormalized()
		var now := {"hand": hand, "roll": rad_to_deg(body.rolls[side])}
		for part in [["fore", "hand"], ["arm", "fore"]]:
			var bone: String = part[0] + side
			now[part[0]] = turn_of(bone)
			if not watched or not before.has(side): continue
			var axis := ((body.rest[part[1] + side] as Transform3D).origin - (body.rest[bone] as Transform3D).origin).normalized()
			var spin := twist(before[side][part[0]], now[part[0]], axis)
			frames += 1
			if absf(spin) > LIMIT:
				spins.append([absf(spin), "%s %.0f degrees in one frame, the hand %.1f, roll %.0f -> %.0f" % [bone, spin,
					rad_to_deg((before[side].hand as Basis).get_rotation_quaternion().angle_to(hand.get_rotation_quaternion())), before[side].roll, now.roll]])
		var shoulder: Vector3 = body.joints["shoulder" + side]
		var elbow: Vector3 = body.joints["elbow" + side]
		var wrist: Vector3 = body.joints["wrist" + side]
		now.elbow = elbow
		now.wrist = wrist
		now.shoulder = shoulder
		if watched and before.has(side):
			var own := maxf(wrist.distance_to(before[side].wrist), shoulder.distance_to(before[side].shoulder) if yaw != 0.0 else 0.0)
			var leap := elbow.distance_to(before[side].elbow)
			# No elbow folds so far that the wrist comes this close to the shoulder: such hands do not count.
			if leap - 2.0 * own > LEAP and wrist.distance_to(shoulder) > 0.17: leaps.append(leap)
			# The elbow pad on the outside of the bend.
			var bend := (elbow - shoulder).normalized() - (wrist - elbow).normalized()
			var pad := (now.arm as Basis) * ((body._at("fore" + side) - (body._at("arm" + side) + body._at("hand" + side)) * 0.5).normalized())
			var along := (elbow - shoulder).normalized()
			pad = (pad - along * along.dot(pad)).normalized()
			if bend.length() > 0.35 and pad.dot(bend) < 0.0: loose += 1
		if watched: wound = maxf(wound, absf(now.roll))
		before[side] = now

func report(label: String) -> void:
	spins.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	for spin in spins.slice(0, 5): print("    ", spin[1])
	print("  %s: %d spins in %d bone frames, sleeve wound up to %.0f degrees" % [label, spins.size(), frames, wound])
	print("    %d leaps of an elbow, the worst %.3f m; pad off the bend in %d frames" % [leaps.size(), leaps.max() if not leaps.is_empty() else 0.0, loose])
	check(leaps.is_empty(), "%s: an elbow leaps %d times" % [label, leaps.size()])
	check(loose == 0, "%s: the elbow pad is inside the bend in %d frames" % [label, loose])
	check(spins.is_empty(), "%s: a sleeve spins %d times, the worst: %s" % [label, spins.size(), "" if spins.is_empty() else spins[0][1]])

func at(turn: Basis, wrist: Vector3) -> Transform3D:
	return Transform3D(turn, wrist - turn * VrBody.GLOVE_WRIST)

## The hands stay still, palms down in front of the chest or at the hips; the player looks around.
func test_look_around() -> void:
	for place in [["palms down at the chest", Vector3(0.05, 1.3, -0.25), 80.0], ["hands at the hips", Vector3(0.28, 1.0, -0.05), 0.0]]:
		fresh()
		var hands := {}
		for side in SIDES:
			var wrist: Vector3 = place[1]
			hands[side] = at(turned(0, 0, float(place[2]) * SIDES[side]), Vector3(wrist.x * SIDES[side], wrist.y, wrist.z))
		for i in 60: frame(hands, -70.0, false)
		for i in 241: frame(hands, lerpf(-70.0, 70.0, smoothstep(0.0, 1.0, 1.0 - absf(i / 120.0 - 1.0))))
		report("Looking around, " + place[0])

## Both arms of a person go from one pose to the next, joint by joint, 0.67 s each. (A hand led in a straight
## line between two such places passes where no arm can hold it: there an elbow has to give way at once.)
func test_moving_hands() -> void:
	fresh()
	var random := RandomNumberGenerator.new()
	random.seed = 9
	var last := {}
	for i in 250:
		var next := {}
		for side in SIDES: next[side] = Person.pose(random)
		for f in 60:
			var hands := {}
			for side in SIDES:
				var now: Array = []
				for k in 7: now.append(lerpf((last if not last.is_empty() else next)[side][k], next[side][k], smoothstep(0.0, 1.0, (f + 1) / 60.0)))
				var arm := Person.glove_of(now, SIDES[side], Vector2(0.27, 0.26))
				hands[side] = at(arm.turn, Vector3(0.18 * SIDES[side], 1.43, 0.08) + arm.wrist)
			frame(hands, 0.0, not last.is_empty())
		last = next
	report("Moving hands")
	check(wound <= 180.0, "The sleeve winds up past half a turn: %.0f degrees" % wound)

func _initialize() -> void:
	await process_frame
	for test in [test_look_around, test_moving_hands]: (test as Callable).call()
	if failures == 0: print("PASS: vr_arm_spin_test")
	quit(1 if failures > 0 else 0)
