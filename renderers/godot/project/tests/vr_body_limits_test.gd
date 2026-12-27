extends SceneTree
## No joint of Snake's arms passes what a person's does (vr_body.gd): a person of another size moves both
## arms at random, every joint inside its range, and the body gets only the gloves and the eyes, as in the game.
## The angles are measured here from the drawn joints, apart from the solver's own code.

const VrBody = preload("res://vr_body.gd")
const VrHand = preload("res://vr_hand.gd")
const STEP := 1.0 / 72.0
const EYES := 1.70

var failures := 0
var gloves := {}
var body: VrBody
var chance := RandomNumberGenerator.new()

func check(condition: bool, message: String) -> void:
	if condition: return
	push_error(message)
	failures += 1

static func mirrored(v: Vector3, sign: float) -> Vector3: return Vector3(v.x * sign, v.y, v.z)

## The swing of a hanging arm to `up`, without a turn about itself (right arm's axes).
static func ahead_of(up: Vector3) -> Vector3:
	return (Quaternion(Vector3.DOWN, up) if up.y < 0.9999 else Quaternion.IDENTITY) * Vector3.FORWARD

## A pose of an arm, degrees: raised, towards the side (0 in front), turned out, bent, thumb out, wrist to
## the palm, wrist to the thumb. All of it a person's, some of it near the limits.
static func pose(chance: RandomNumberGenerator) -> Array:
	return [chance.randf_range(5, 105), chance.randf_range(-25, 110), chance.randf_range(-55, 75),
		chance.randf_range(15, 135), chance.randf_range(-70, 70), chance.randf_range(-60, 60), chance.randf_range(-25, 15)]

## The glove of that arm, in the person's axes, from the shoulder.
static func glove_of(a: Array, sign: float, bones: Vector2) -> Dictionary:
	var up := Vector3.DOWN.rotated(Vector3.RIGHT, deg_to_rad(a[0])).rotated(Vector3.UP, -deg_to_rad(a[1]))
	var bent := ahead_of(up).rotated(up, -deg_to_rad(a[2]))
	var fore := up * cos(deg_to_rad(a[3])) + bent * sin(deg_to_rad(a[3]))
	var inside := (fore * fore.dot(up) - up).normalized()
	var thumb := inside.rotated(fore, deg_to_rad(a[4]))
	var hand := Basis(thumb.cross(-fore), thumb, -fore)
	hand = hand * Basis(Vector3.UP, deg_to_rad(a[5])) * Basis(Vector3.RIGHT, deg_to_rad(a[6]))
	var y := mirrored(hand.y, sign)
	var z := mirrored(hand.z, sign)
	return {"wrist": mirrored(up * bones.x + fore * bones.y, sign), "turn": Basis(y.cross(z), y, z), "elbow": mirrored(up * bones.x, sign)}

## Degrees past the ranges of the American Academy of Orthopaedic Surgeons, joint by joint (`glove_hand`: the
## seen hand in the body's frame).
static func past(body: VrBody, side: String, glove_hand: Basis) -> Dictionary:
	return angles(body.torso.basis.orthonormalized(), body.joints["shoulder" + side], body.joints["elbow" + side], body.joints["wrist" + side], glove_hand, 1.0 if side == "R" else -1.0)

static func most(found: Dictionary) -> float:
	return found.values().max()

## The least that any arm from 0.65 to 1.55 times its length passes its worst joint there (every elbow, 7 degrees and 0.15 apart).
static func least(body: VrBody, side: String, glove_hand: Basis) -> float:
	var shoulder: Vector3 = body.arm_shoulder if body.arm_sign == (1.0 if side == "R" else -1.0) else body.torso * body._at("arm" + side)
	var wrist: Vector3 = body.joints["wrist" + side]
	var line := wrist - shoulder
	var along := line.normalized()
	var first := along.cross(Vector3.UP if absf(along.y) < 0.9 else Vector3.RIGHT).normalized()
	var best := INF
	for a in 7:
		for b in 7:
			var u := body.arm_upper * (0.65 + a * 0.15)
			var f := body.arm_lower * (0.65 + b * 0.15)
			if line.length() >= u + f or line.length() <= absf(u - f): continue
			for k in 52:
				var elbow: Vector3 = VrBody.bend(shoulder, wrist, u, f, first.rotated(along, TAU * k / 52.0))[0]
				best = minf(best, most(angles(body.torso.basis.orthonormalized(), shoulder, elbow, wrist, glove_hand, 1.0 if side == "R" else -1.0)))
	return best

static func angles(trunk: Basis, shoulder: Vector3, elbow: Vector3, wrist: Vector3, glove_hand: Basis, sign: float) -> Dictionary:
	var into := func(v: Vector3) -> Vector3: return mirrored(trunk.inverse() * v, sign)
	var up: Vector3 = into.call((elbow - shoulder).normalized())
	var fore: Vector3 = into.call((wrist - elbow).normalized())
	var hand := glove_hand.orthonormalized()
	var flex := rad_to_deg(up.angle_to(fore))
	var found := {"behind": rad_to_deg(asin(clampf(up.z, -1, 1))) - 60.0, "across": rad_to_deg(asin(clampf(-up.x, -1, 1))) - 40.0, "bend": flex - 150.0}
	# An almost straight arm has no hinge to read the turns from.
	if flex > 21.0:
		var turn := -rad_to_deg(ahead_of(up).signed_angle_to(fore.slide(up), up))
		found.turned_in = turn - 70.0
		found.turned_out = -turn - 90.0
		found.forearm = rad_to_deg((-up).slide(fore).angle_to((into.call(hand.y) as Vector3).slide(fore))) - 80.0
	var back: Vector3 = hand.inverse() * (elbow - wrist).normalized()
	var palm := -sign * rad_to_deg(atan2(back.x, back.z))
	var thumb := rad_to_deg(asin(clampf(back.y, -1, 1)))
	found.merge({"palm": palm - 80.0, "back": -70.0 - palm, "thumb": thumb - 20.0, "little": -30.0 - thumb})
	return found

func _init() -> void:
	OS.set_environment("MGS_VR_BODY", "1")
	run.call_deferred()

func run() -> void:
	var origin := Node3D.new()
	root.add_child(origin)
	body = VrBody.new()
	origin.add_child(body)
	check(body.setup(1 << 16) == "", "The body did not load")
	for side in ["right", "left"]:
		var hand := VrHand.new()
		hand.load_hand(side, 1 << 16)
		origin.add_child(hand)
		gloves[side] = hand
	var frames := 0
	var worst := {}
	var over := {}
	var jumps := 0
	var steps: Array = []
	var highest := 0.0
	var gaps := 0.0
	var long: Array = []
	for person in 24:
		chance.seed = 1000 + person
		var bones := Vector2(0.27, 0.26) * chance.randf_range(0.92, 1.08)
		var from := {}
		var to := {}
		var at := {}
		var time := {}
		for side in ["R", "L"]:
			from[side] = pose(chance); to[side] = pose(chance); at[side] = 0.0; time[side] = chance.randf_range(0.5, 1.4)
		var last := {}
		body.measured = false
		body.update(false, Transform3D.IDENTITY, Vector3.FORWARD, 0.0, 0, {}, 1.0, STEP)
		for frame in 360:
			for side in ["R", "L"]:
				var sign := 1.0 if side == "R" else -1.0
				at[side] += STEP / float(time[side])
				if at[side] >= 1.0:
					from[side] = to[side]; to[side] = pose(chance); at[side] = 0.0; time[side] = chance.randf_range(0.5, 1.4)
				var now: Array = []
				for k in 7: now.append(lerpf(from[side][k], to[side][k], smoothstep(0.0, 1.0, at[side])))
				var arm := glove_of(now, sign, bones)
				var turn: Basis = arm.turn
				var wrist: Vector3 = Vector3(0.18 * sign, EYES - 0.27, 0.08) + arm.wrist
				gloves["right" if side == "R" else "left"].transform = Transform3D(turn, wrist - turn * VrBody.GLOVE_WRIST)
			body.update(true, Transform3D(Basis.IDENTITY, Vector3(0, EYES, 0)), Vector3.FORWARD, 0.0, 0, {"right": gloves.right.transform, "left": gloves.left.transform}, 1.0, STEP)
			if frame < 30: continue
			for side in ["R", "L"]:
				frames += 1
				var angles := past(body, side, (body.transform.affine_inverse() * (gloves["right" if side == "R" else "left"].transform as Transform3D)).basis)
				for k in angles:
					var value: float = angles[k]
					worst[k] = maxf(worst.get(k, -INF), value)
					if value > 0.5: over[k] = int(over.get(k, 0)) + 1
				var glove: Transform3D = gloves["right" if side == "R" else "left"].transform
				var wrist: Vector3 = glove * VrBody.GLOVE_WRIST
				gaps = maxf(gaps, wrist.distance_to(body.transform * (body.joints["wrist" + side] as Vector3)))
				var elbow: Vector3 = body.transform * (body.joints["elbow" + side] as Vector3)
				long.append(float(body.joints["stretch" + side]))
				if last.has(side):
					var step: float = elbow.distance_to(last[side][0])
					steps.append(step)
					highest = maxf(highest, step)
					if step > 0.03 + wrist.distance_to(last[side][1]): jumps += 1
				last[side] = [elbow, wrist]
	steps.sort()
	long.sort()
	print("LIMITS frames %d worst %s over %s" % [frames, worst, over])
	print("LIMITS elbow step median %.1f mm, 99.9%% %.1f mm, most %.1f mm, jumps %d; longest bone median %.2f 99%% %.2f most %.2f; hand off %.2f mm" % [steps[steps.size() / 2] * 1000.0, steps[int(steps.size() * 0.999)] * 1000.0, highest * 1000.0, jumps, long[long.size() / 2], long[int(long.size() * 0.99)], long[-1], gaps * 1000.0])
	for k in worst: check(worst[k] < 0.5, "%s goes %.1f degrees past a person's range (%d frames)" % [k, worst[k], over.get(k, 0)])
	check(jumps == 0, "The elbow jumps %d times, up to %.0f mm in a frame" % [jumps, highest * 1000.0])
	check(gaps < 0.001, "The wrist leaves the glove by %.1f mm" % (gaps * 1000.0))
	print("VR BODY LIMITS TEST: %s" % ("PASS" if failures == 0 else "FAIL (%d)" % failures))
	quit(1 if failures > 0 else 0)
