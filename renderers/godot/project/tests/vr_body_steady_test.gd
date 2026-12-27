extends SceneTree
## Snake's arms hold still when the player does. Poses of everyday actions (vr_body_motion.json, and arms of a
## person at random) are held for a while: perfectly still, then with the noise of a headset's tracking and the
## tremor of a hand, at every rate of a headset. The bones keep their length, nothing swings by itself.

const VrBody = preload("res://vr_body.gd")
const Limits = preload("res://tests/vr_body_limits_test.gd")
const SETTLE := 1.6
const HOLD := 1.0
## Metres: how far an elbow goes to and fro with the hands perfectly still, and with noise.
const MOST_STILL := 0.0005
const MOST_NOISY := 0.012
## The largest step of an elbow from frame to frame with noise (metres), less the wrist's own.
const MOST_STEP := 0.0025
## Turns of a bone's length to the other way, a second (over 0.3 % of it).
const MOST_TURNS := 0.0

var failures := 0
var chance := RandomNumberGenerator.new()

func check(condition: bool, message: String) -> void:
	if condition: return
	push_error(message)
	failures += 1

func pose(v: Array) -> Transform3D:
	return Transform3D(Basis(Quaternion(v[3], v[4], v[5], v[6]).normalized()).scaled(Vector3.ONE * float(v[7])), Vector3(v[0], v[1], v[2]))

func vector(v: Array) -> Vector3:
	return Vector3(v[0], v[1], v[2])

func shaken(at: Transform3D, time: float, size: float, phase: float) -> Transform3D:
	if size == 0.0: return at
	var noise := Vector3(chance.randfn(), chance.randfn(), chance.randfn()) * 0.0003
	noise += Vector3(sin(time * 53.0 + phase), sin(time * 59.0 + phase * 2.0), sin(time * 47.0 + phase * 3.0)) * 0.0004
	var turn := Vector3(chance.randfn(), chance.randfn(), chance.randfn()) * deg_to_rad(0.07)
	turn += Vector3(sin(time * 50.0 + phase), sin(time * 56.0 + phase), sin(time * 61.0 + phase)) * deg_to_rad(0.08)
	return Transform3D(Basis.from_euler(turn * size) * at.basis, at.origin + noise * size)

## Holds one pose. [elbow to and fro, largest elbow step, shoulder to and fro, chest to and fro (deg), length to and fro,
## turns of the length a second, longest and shortest bone].
func hold(f: Dictionary, size: float, rate: float) -> Array:
	var body := VrBody.new()
	root.add_child(body)
	check(body.setup(1 << 16).is_empty(), "The body was not built")
	if "long_gun" in body:
		body.set("long_gun", vector(f.l))
		body.set("gun_side", float(f.gs))
		body.set("shoulder_tube", bool(f.t))
	var time := 0.0
	var low := {}
	var high := {}
	var last := {}
	var way := {}
	var peak := {}
	var turns := 0
	var step := 0.0
	var longest := 0.0
	var shortest := INF
	while time < SETTLE + HOLD:
		var delta := 1.0 / rate if rate > 0.0 else 1.0 / chance.randf_range(55.0, 110.0)
		time += delta
		var gloves := {}
		for side in f.g: gloves[side] = shaken(pose(f.g[side]), time, size, 1.0 if side == "left" else 4.0)
		body.update(true, shaken(pose(f.e), time, size * 0.5, 7.0), vector(f.f), f.y, int(f.s), gloves, f.w, delta)
		if time < SETTLE: continue
		var j := body.joints
		for side in ["R", "L"]:
			var trunk: Vector3 = body.torso * body._at("arm" + side)
			var upper: float = (j["elbow" + side] as Vector3).distance_to(j["shoulder" + side])
			var end: Vector3 = j.get("cuff" + side, j["wrist" + side])
			var values := {"elbow": j["elbow" + side], "shoulder": trunk, "chest": body.torso.basis.x,
				"upper": Vector3(upper / (body._at("arm" + side) as Vector3).distance_to(body._at("fore" + side)), 0, 0),
				"fore": Vector3(end.distance_to(j["elbow" + side]) / (body._at("fore" + side) as Vector3).distance_to(body._at("hand" + side)), 0, 0)}
			for what in values:
				var key: String = what + side
				var v: Vector3 = values[what]
				low[key] = (low.get(key, v) as Vector3).min(v)
				high[key] = (high.get(key, v) as Vector3).max(v)
				if what in ["upper", "fore"]:
					longest = maxf(longest, v.x)
					shortest = minf(shortest, v.x)
					# To and fro: a new way counts once the length has gone back 0.3 %.
					if not peak.has(key): peak[key] = v.x; way[key] = 0.0
					if way[key] == 0.0:
						if absf(v.x - float(peak[key])) > 0.003: way[key] = signf(v.x - float(peak[key])); peak[key] = v.x
					elif (v.x - float(peak[key])) * float(way[key]) > 0.0: peak[key] = v.x
					elif absf(v.x - float(peak[key])) > 0.003: way[key] = -float(way[key]); peak[key] = v.x; turns += 1
			var elbow: Vector3 = j["elbow" + side]
			var wrist: Vector3 = j["wrist" + side]
			if last.has(side): step = maxf(step, elbow.distance_to(last[side][0]) - wrist.distance_to(last[side][1]))
			last[side] = [elbow, wrist]
	var span := func(what: String) -> float: return maxf((high[what + "R"] - low[what + "R"]).length(), (high[what + "L"] - low[what + "L"]).length())
	body.free()
	return [span.call("elbow"), step, span.call("shoulder"), rad_to_deg(span.call("chest")), maxf(span.call("upper"), span.call("fore")), turns / HOLD, longest, shortest]

func _initialize() -> void:
	chance.seed = 7
	var poses := {}
	var clips = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("CLIPS") if OS.get_environment("CLIPS") != "" else "res://tests/vr_body_motion.json"))
	check(clips is Dictionary and not clips.is_empty(), "vr_body_motion.json is missing")
	for name in clips:
		for at in [0, 40, 80]: poses["%s %d" % [name, at]] = clips[name][mini(at, clips[name].size() - 1)]
	for person in int(OS.get_environment("PEOPLE")) if OS.get_environment("PEOPLE") != "" else 12:
		var gloves := {}
		for sign in [1.0, -1.0]:
			var a: Array = Limits.pose(chance)
			# A person at ease: well inside every range.
			for k in 7: a[k] = lerpf([45.0, 30.0, 5.0, 75.0, 0.0, 0.0, -5.0][k], a[k], 0.75)
			var arm: Dictionary = Limits.glove_of(a, sign, Vector2(0.27, 0.26))
			var wrist: Vector3 = Vector3(0.18 * sign, 1.70 - 0.27, 0.08) + arm.wrist
			var q := (arm.turn as Basis).get_rotation_quaternion()
			var at: Vector3 = wrist - (arm.turn as Basis) * VrBody.GLOVE_WRIST
			gloves["right" if sign > 0.0 else "left"] = [at.x, at.y, at.z, q.x, q.y, q.z, q.w, 1.0]
		poses["arms at random %d" % person] = {"e": [0.0, 1.70, 0.0, 0.0, 0.0, 0.0, 1.0, 1.0], "f": [0.0, 0.0, -1.0], "g": gloves, "gs": 1.0, "l": [0.0, 0.0, 0.0], "s": 0, "t": false, "w": 1.0, "y": 0.0}
	var rates := [72.0, 90.0, 120.0, 80.0, 0.0]
	var worst := [[], []]
	var normal := 0
	var index := 0
	for name in poses:
		for noisy in 2:
			var found := hold(poses[name], float(noisy), rates[index % 5])
			if worst[noisy].is_empty(): worst[noisy] = found.duplicate()
			for k in 7: worst[noisy][k] = maxf(worst[noisy][k], found[k])
			worst[noisy][7] = minf(worst[noisy][7], found[7])
			if noisy == 1 and found[6] < 1.01 and found[7] > 0.99: normal += 1
			print("%s %-40s elbow %.1f mm step %.1f shoulder %.1f chest %.2f length %.3f turns %.0f bones %.2f..%.2f" % ["noise" if noisy else "still", name, found[0] * 1000.0, found[1] * 1000.0, found[2] * 1000.0, found[3], found[4], found[5], found[7], found[6]])
			check(found[0] < (MOST_NOISY if noisy else MOST_STILL), "%s: an elbow goes %.1f mm to and fro with the hands %s" % [name, found[0] * 1000.0, "held" if noisy else "still"])
			check(found[1] < (MOST_STEP if noisy else MOST_STILL), "%s: an elbow shakes %.1f mm in a frame" % [name, found[1] * 1000.0])
			check(found[5] <= MOST_TURNS, "%s: a bone gets longer and shorter %.0f times a second" % [name, found[5]])
		index += 1
	for noisy in 2:
		var w: Array = worst[noisy]
		print("STEADY %s worst: elbow %.1f mm, step %.1f mm, shoulder %.1f mm, chest %.2f deg, length %.3f, turns %.0f, bones %.2f..%.2f" % ["noise" if noisy else "still", w[0] * 1000.0, w[1] * 1000.0, w[2] * 1000.0, w[3], w[4], w[5], w[7], w[6]])
	print("STEADY poses with both bones of their own length: %d of %d" % [normal, poses.size()])
	print("vr_body_steady_test: %s" % ("FAIL" if failures else "PASS"))
	quit(1 if failures else 0)
