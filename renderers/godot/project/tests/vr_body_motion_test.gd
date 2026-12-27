extends SceneTree
## Snake's VR body in motion: replays short stretches of headset and glove movement (vr_body_motion.json,
## from the simulated player: the moments with the worst elbow jumps, among everyday actions) and limits
## how far the elbows, shoulders and chest go in one frame beyond the hand's own movement.

const VrBody = preload("res://vr_body.gd")
## In one frame at 72 Hz: metres, metres, radians.
const MOST_ELBOW := 0.06
const MOST_SHOULDER := 0.05
const MOST_CHEST := 0.045
## An upper arm, metres: past this the body is not where the player is.
const LONGEST_ARM := 0.50

var failures := 0

func check(condition: bool, message: String) -> void:
	if condition: return
	push_error(message)
	failures += 1

func pose(v: Array) -> Transform3D:
	return Transform3D(Basis(Quaternion(v[3], v[4], v[5], v[6]).normalized()).scaled(Vector3.ONE * float(v[7])), Vector3(v[0], v[1], v[2]))

func vector(v: Array) -> Vector3:
	return Vector3(v[0], v[1], v[2])

## The largest [elbow, shoulder, chest] step of a stretch, the elbow's frame and the longest upper arm.
func replay(frames: Array) -> Array:
	var body := VrBody.new()
	root.add_child(body)
	check(body.setup(1 << 16).is_empty(), "The body was not built")
	var most := [0.0, 0.0, 0.0, -1, 0.0]
	var last := {}
	for i in frames.size():
		var f: Dictionary = frames[i]
		var gloves := {}
		for side in f.g: gloves[side] = pose(f.g[side])
		if "long_gun" in body:
			body.set("long_gun", vector(f.l))
			body.set("gun_side", float(f.gs))
			body.set("shoulder_tube", bool(f.t))
		body.update(true, pose(f.e), vector(f.f), f.y, int(f.s), gloves, f.w, f.d)
		var now: Dictionary = body.joints.duplicate()
		now["chest"] = body.torso
		now["facing"] = vector(f.f)
		for side in ["R", "L"]: most[4] = maxf(most[4], (now["elbow" + side] as Vector3).distance_to(now["shoulder" + side]))
		if i > 5:
			for side in ["R", "L"]:
				var own: float = (now["wrist" + side] as Vector3).distance_to(last["wrist" + side]) + (now.chest.origin as Vector3).distance_to(last.chest.origin)
				var elbow: float = (now["elbow" + side] as Vector3).distance_to(last["elbow" + side]) - own
				if elbow > most[0]:
					most[0] = elbow
					most[3] = i
				most[1] = maxf(most[1], (now["shoulder" + side] as Vector3).distance_to(last["shoulder" + side]) - own)
			most[2] = maxf(most[2], (now.chest.basis.x as Vector3).angle_to(last.chest.basis.x) - (now.facing as Vector3).angle_to(last.facing) - 0.02)
		last = now
	body.free()
	return most

func _initialize() -> void:
	var clips = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("CLIPS") if OS.get_environment("CLIPS") != "" else "res://tests/vr_body_motion.json"))
	check(clips is Dictionary and not clips.is_empty(), "vr_body_motion.json is missing")
	for name in clips:
		var most := replay(clips[name])
		print("%s: elbow %.3f (frame %d) shoulder %.3f chest %.3f arm %.2f" % [name, most[0], most[3], most[1], most[2], most[4]])
		check(most[0] < MOST_ELBOW, "%s: an elbow jumped %.0f mm in one frame" % [name, most[0] * 1000.0])
		check(most[1] < MOST_SHOULDER, "%s: a shoulder jumped %.0f mm in one frame" % [name, most[1] * 1000.0])
		check(most[2] < MOST_CHEST, "%s: the chest turned %.1f degrees in one frame" % [name, rad_to_deg(most[2])])
		check(most[4] < LONGEST_ARM, "%s: an upper arm of %.2f m" % [name, most[4]])
	print("vr_body_motion_test: %s" % ("FAIL" if failures else "PASS"))
	quit(1 if failures else 0)
