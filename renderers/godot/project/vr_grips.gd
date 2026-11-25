extends RefCounted
## VR grips (vr_grips.json): where each glove holds each VR weapon / item and its finger pose.
## Edited with the local grip editor (python tools/vr-grip-editor/server.py). The launcher
## runs a copy of this project, so the editor also saves user://vr_grips.json (Godot's user data
## folder of this project); the game reads the newer of the two, checks once a second and reloads it,
## so changes show up without restarting.
##
## A pose is the glove's hand node (vr_hand.gd) in the object's frame (metres, Godot axes,
## "p" + quaternion "q") and the finger bones' local rotations ("fingers", bone names without
## the _R / _L suffix). Weapons also have "aim": the controller aim pose in the gun frame
## (godot-nxr's grab point). Items and ordnance keep the hand at its rest on the controller
## and place the object from the pose.

const PATH := "res://vr_grips.json"
const LIVE_PATH := "user://vr_grips.json"
const CHECK_EVERY := 1.0
const BLEND_STEPS := 20

static var _grips: Dictionary = {}
static var _modified := -1
static var _checked_at := -1000.0
## Bumped on every (re)load; holders compare it to refresh cached poses.
static var version := 0

## Loads the file, or reloads it when it changed (at most once per CHECK_EVERY seconds).
static func refresh(now: float = -1.0) -> void:
	if now >= 0.0 and now - _checked_at < CHECK_EVERY and _modified >= 0: return
	_checked_at = now
	# The newer of the editor's live copy and the project file (a stale copy never wins).
	var path := PATH
	if FileAccess.file_exists(LIVE_PATH) and FileAccess.get_modified_time(LIVE_PATH) > FileAccess.get_modified_time(PATH): path = LIVE_PATH
	var modified := FileAccess.get_modified_time(path)
	if modified == _modified: return
	_modified = modified
	var text := FileAccess.get_file_as_string(path)
	var parsed = JSON.parse_string(text) if not text.is_empty() else null
	if parsed is Dictionary and parsed.get("grips") is Dictionary:
		_grips = parsed.grips
		version += 1
	elif version == 0:
		push_warning("VR grips: cannot read %s; using built-in hand placement" % path)

static func grip(key: String) -> Dictionary:
	if _modified < 0: refresh()
	return _grips.get(key, {}) if not key.is_empty() else {}

## One pose of an object ({} when the file does not have it).
static func pose(key: String, name: String) -> Dictionary:
	var poses = grip(key).get("poses", {})
	return poses.get(name, {}) if poses is Dictionary else {}

static func has_pose(key: String, name: String) -> bool:
	return not pose(key, name).is_empty()

## The hand node in the object's frame.
static func hand(entry: Dictionary) -> Transform3D:
	return _transform(entry)

## The controller aim pose in the gun frame, or null without one.
static func aim(key: String) -> Variant:
	var entry: Dictionary = grip(key)
	return _transform(entry.aim) if entry.get("aim") is Dictionary else null

## Finger rotations for the glove of `side` ("right" / "left"): bone name -> Quaternion.
static func fingers(entry: Dictionary, side: String) -> Dictionary:
	var cache_key := "_fingers_" + side
	if entry.has(cache_key): return entry[cache_key]
	var suffix := "_L" if side == "left" else "_R"
	var result := {}
	var source = entry.get("fingers", {})
	if source is Dictionary:
		for bone in source:
			var q = source[bone]
			if q is Array and q.size() == 4:
				result[String(bone) + suffix] = Quaternion(float(q[0]), float(q[1]), float(q[2]), float(q[3])).normalized()
	entry[cache_key] = result
	return result

## Fingers between two poses (trigger travel), cached in BLEND_STEPS steps.
static func blend(from: Dictionary, to: Dictionary, side: String, weight: float) -> Dictionary:
	var step := clampi(roundi(clampf(weight, 0.0, 1.0) * BLEND_STEPS), 0, BLEND_STEPS)
	if step == 0: return fingers(from, side)
	if step == BLEND_STEPS: return fingers(to, side)
	var cache_key := "_blend_%s_%d" % [side, step]
	if from.has(cache_key): return from[cache_key]
	var a := fingers(from, side)
	var b := fingers(to, side)
	var result := {}
	var t := float(step) / BLEND_STEPS
	for bone in a:
		result[bone] = (a[bone] as Quaternion).slerp(b[bone], t) if b.has(bone) else a[bone]
	for bone in b:
		if not result.has(bone): result[bone] = b[bone]
	from[cache_key] = result
	return result

## The pose for the glove of `side`. A pose made for the other hand is mirrored: across the
## object's X (or Z) plane at `plane`, fingers included. Cached in the pose.
static func for_side(entry: Dictionary, side: String, axis: int = Vector3.AXIS_X, plane: float = 0.0) -> Dictionary:
	if entry.is_empty() or entry.get("hand", side) == side: return entry
	var cache_key := "_mirror_%d_%f" % [axis, plane]
	if entry.has(cache_key): return entry[cache_key]
	var at := mirrored(_transform(entry), axis, plane)
	var q := at.basis.get_rotation_quaternion()
	var bones := {}
	var source = entry.get("fingers", {})
	if source is Dictionary:
		for bone in source:
			var f = source[bone]
			if f is Array and f.size() == 4: bones[bone] = [float(f[0]), -float(f[1]), -float(f[2]), float(f[3])]
	var result := {"hand": side, "p": [at.origin.x, at.origin.y, at.origin.z], "q": [q.x, q.y, q.z, q.w], "fingers": bones}
	entry[cache_key] = result
	return result

## Where the other hand goes: the hand's own X flips (the gloves mirror each other) and the
## object's `axis` flips at `plane`.
static func mirrored(pose_at: Transform3D, axis: int = Vector3.AXIS_X, plane: float = 0.0) -> Transform3D:
	var flip := Vector3.ONE
	flip[axis] = -1.0
	var origin := pose_at.origin
	origin[axis] = 2.0 * plane - origin[axis]
	return Transform3D(Basis.from_scale(flip) * pose_at.basis * Basis.from_scale(Vector3(-1, 1, 1)), origin)

static func _transform(entry: Dictionary) -> Transform3D:
	var p = entry.get("p", [0, 0, 0])
	var q = entry.get("q", [0, 0, 0, 1])
	if not (p is Array and p.size() == 3 and q is Array and q.size() == 4): return Transform3D.IDENTITY
	return Transform3D(Basis(Quaternion(float(q[0]), float(q[1]), float(q[2]), float(q[3])).normalized()), Vector3(float(p[0]), float(p[1]), float(p[2])))
