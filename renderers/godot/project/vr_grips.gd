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
static var _zones: Dictionary = {}
## vr_grips.json "hand_collider" (grip editor): the hand's touch ball, {p (right hand, controller
## frame, metres; the left hand is its mirror), r}.
static var _hand_collider: Dictionary = {}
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
		_zones = parsed.get("zones", {}) if parsed.get("zones") is Dictionary else {}
		_hand_collider = parsed.get("hand_collider", {}) if parsed.get("hand_collider") is Dictionary else {}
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

## The controller aim pose in the gun frame, or null without one. `side` "left": the gun's own
## left-hand grip ("aim_left", made in the editor), else null (the caller mirrors the right one).
static func aim(key: String, side: String = "right") -> Variant:
	var entry: Dictionary = grip(key)
	var name := "aim_left" if side == "left" else "aim"
	return _transform(entry[name]) if entry.get(name) is Dictionary else null

## A pose for the glove of `side`: the object's own pose for that hand when the editor has one
## ("<name>_<side>", or for ordnance the hand's own name, e.g. "left" for "right"), else `name`
## mirrored (for_side). Lets the main hand hold a gun differently when it is the left one (the
## watch, the wrist) instead of a plain mirror of the right hand.
static func pose_for(key: String, name: String, side: String, axis: int = Vector3.AXIS_X, plane: float = 0.0) -> Dictionary:
	var base := pose(key, name)
	if base.is_empty() or String(base.get("hand", side)) == side: return base
	var own := pose(key, side if name in ["left", "right"] else name + "_" + side)
	if not own.is_empty(): return own
	return for_side(base, side, axis, plane)

## ---------------------------------------------------------------- colliders
## Editable grab regions (grip editor, "Colisores"). An object's colliders sit in its frame
## (entry "colliders": name -> list of shapes); body zones in vr_grips.json "zones". A shape is
## {"shape": "sphere", "p", "r"} or {"shape": "box", "p", "q", "half"} (metres). Without an
## entry the game keeps its built-in reach.

## Whether the object has editor regions at all ("colliders"); then a missing name means the
## object has no such region.
static func has_colliders(key: String) -> bool:
	return grip(key).get("colliders") is Dictionary

static func colliders(key: String, name: String) -> Array:
	var all = grip(key).get("colliders", {})
	var shapes = all.get(name) if all is Dictionary else null
	return shapes if shapes is Array else []

## The hand is not a point: a region is touched when the palm comes within this much of it
## (the grip editor draws it as the ball around the palm).
const HAND_REACH := 0.04

## Radius of the hand's touch ball (real metres).
static func hand_reach() -> float:
	if _modified < 0: refresh()
	var value = _hand_collider.get("r")
	return clampf(float(value), 0.005, 0.2) if value is float or value is int else HAND_REACH

## Centre of the hand's touch ball in the controller frame (real metres): the editor's point,
## mirrored for the left hand, else `palm` (the glove's palm).
static func hand_touch(side: String, palm: Vector3) -> Vector3:
	if _modified < 0: refresh()
	if not (_hand_collider.get("p") is Array): return palm
	var point := _vector(_hand_collider.get("p"))
	if side == "left": point.x = -point.x
	return point

## How deep `point` (object frame) sits in the shapes: < 1 inside (0 at a centre), INF without
## shapes. Spheres: distance / radius; boxes: the largest axis ratio.
## With `reach` (HAND_REACH) it is a ball of that radius around the point instead (exact
## sphere-vs-shape test): its distance to the nearest shape / reach, so < 1 touches, 0 inside.
static func depth(shapes: Array, point: Vector3, reach: float = 0.0) -> float:
	var best := INF
	for shape in shapes:
		if not (shape is Dictionary): continue
		var centre := _vector(shape.get("p"))
		if String(shape.get("shape", "sphere")) == "box":
			var local := Basis(_quaternion(shape.get("q"))).inverse() * (point - centre)
			var half := _vector(shape.get("half"), Vector3.ONE * 0.05)
			if reach > 0.0:
				# Nearest point of the box to the ball's centre.
				best = minf(best, local.distance_to(local.clamp(-half, half)) / reach)
				continue
			var ratio := 0.0
			for axis in 3: ratio = maxf(ratio, absf(local[axis]) / maxf(half[axis], 1e-4))
			best = minf(best, ratio)
		else:
			var radius := float(shape.get("r", 0.1))
			if reach > 0.0: best = minf(best, maxf(point.distance_to(centre) - radius, 0.0) / reach)
			else: best = minf(best, point.distance_to(centre) / maxf(radius, 1e-4))
	return best

## Distance from `point` to the nearest shape centre: among regions the hand touches, the one
## whose centre is nearest wins.
static func centre_distance(shapes: Array, point: Vector3) -> float:
	var best := INF
	for shape in shapes:
		if shape is Dictionary: best = minf(best, point.distance_to(_vector(shape.get("p"))))
	return best

## A body zone ({} when the file has none): see vr_inventory.gd for each zone's frame.
static func zone(name: String) -> Dictionary:
	if _modified < 0: refresh()
	var value = _zones.get(name)
	return value if value is Dictionary else {}

static func zone_vector(name: String, field: String, fallback: Vector3) -> Vector3:
	return _vector(zone(name).get(field), fallback)

static func zone_float(name: String, field: String, fallback: float) -> float:
	var value = zone(name).get(field)
	return float(value) if value is float or value is int else fallback

static func _vector(value, fallback: Vector3 = Vector3.ZERO) -> Vector3:
	if value is Array and value.size() == 3: return Vector3(float(value[0]), float(value[1]), float(value[2]))
	return fallback

static func _quaternion(value) -> Quaternion:
	if value is Array and value.size() == 4: return Quaternion(float(value[0]), float(value[1]), float(value[2]), float(value[3])).normalized()
	return Quaternion.IDENTITY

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
