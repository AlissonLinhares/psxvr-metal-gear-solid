extends RefCounted
## Riding the escape jeep (s19a garage, s19b tunnel). Regression (Alisson 2026-12-22: "the camera on
## the jeep keeps jumping, strange jolts"): the game moves the world 30 times a second, the headset
## draws 72 to 120 frames. The seat was smoothed alone, one game frame late, while the jeep under it,
## the road and Liquid snapped from frame to frame, so the jeep jerked to and fro around the player.
##
## Here the seat and every model are played out together, a little behind the game, on one steady
## clock. The jeep stands still around the player, the tunnel flows past. The headset and the hands
## are added on top by the XR origin, as ever: they are never delayed. Only the jeep ride uses this
## (the game says so with the seat, vr_rig.gd exchange); everywhere else nothing changes.
##
## Each game frame comes as a seat (seat_received) and then its scene (scene_received); a rendered
## frame asks for the pose in between with advance().

## Game frames kept (the pose is played out between two of them).
const KEPT := 3
## How far behind the newest game frame the ride is played, in game frames: one to have both ends,
## the rest for frames arriving unevenly (whole headset frames, 28 or 42 ms apart at 72 Hz).
const BEHIND := 1.4
const GAME_FRAME := 1.0 / 30.0
## A longer step in one game frame is a cut (a scripted move, a recycled road piece), never a ride.
## The garage's jeep, the fastest, does 0.7.
const CUT_DISTANCE := 1.5
const CUT_ANGLE := PI / 3.0
## Sprites this close to something that rides (native size 1; half in the tunnel) move with it.
const RIDER_REACH := 2.4
## A model that differs from the world's step by more than this rides on its own.
const RIDER_STEP := 0.01
## Movers the sprite shader knows beside the world: the player's jeep and two more.
const RIDERS := 3

var active := false
## The pose shown now: the seat (world), its heading (radians, the rig's local yaw).
var position := Vector3.ZERO
var yaw := 0.0
var half_size := false

var _seats: Array[Vector3] = []
var _yaws: Array[float] = []
var _pending := false
var _pending_seat := Vector3.ZERO
var _pending_yaw := 0.0
var _pending_scroll := Vector3.ZERO
var _count := 0       # game frames received since the ride (or a cut) began
var _clock := 0.0     # game frame shown now
var _interval := GAME_FRAME
var _received := 0.0  # when the newest one came
var _instances := {}
var _riders: Array[Vector3] = []       # newest place of each mover, the player's jeep first
var _rider_steps: Array[Array] = []    # its kept places
var _world: Array[Vector3] = []        # the world's kept places (sum of the scrolls)
var _shifts := Projection()

## The seat of the game frame whose scene comes next.
func seat_received(seat: Vector3, heading: float, scroll: Vector3, half: bool) -> void:
	_pending = true
	_pending_seat = seat
	_pending_yaw = heading
	_pending_scroll = scroll
	half_size = half
	if not active: _begin()

func _begin() -> void:
	active = true
	_count = 0
	_clock = 0.0
	_interval = GAME_FRAME
	_seats.clear()
	_yaws.clear()
	_world.clear()
	# Shown until the scene is in.
	position = _pending_seat
	yaw = _pending_yaw

## Off the jeep (or a cinema cut): every model back where the game has it.
func stop() -> void:
	if not active: return
	active = false
	_pending = false
	for entry in _instances.values():
		if is_instance_valid(entry.get("node")) and entry.has("ride_base"): entry.node.transform = entry.ride_base
		entry.erase("ride_poses")
		entry.erase("ride_frame")
	_instances = {}
	_riders.clear()
	_rider_steps.clear()
	_set_shifts(Projection(Vector4.ZERO, Vector4.ZERO, Vector4.ZERO, Vector4.ZERO))

static func _keep(list: Array, value) -> void:
	list.append(value)
	if list.size() > KEPT: list.remove_at(0)

## The models of one game frame are placed (scene_view.gd update_scene): each entry has its node
## and `root`, the world pose of its first part.
func scene_received(instances: Dictionary, now: float) -> void:
	if not active: return
	_instances = instances
	var scroll := _pending_scroll if _pending else Vector3.ZERO
	# A scene without its own seat (the pose request was dropped in a hitch): the last one holds.
	var seat := _pending_seat if _pending or _seats.is_empty() else _seats[-1]
	var heading := _pending_yaw if _pending or _yaws.is_empty() else _yaws[-1]
	_pending = false
	var cut := _seats.is_empty() or seat.distance_to(_seats[-1]) > CUT_DISTANCE \
		or absf(angle_difference(_yaws[-1], heading)) > CUT_ANGLE
	if cut:
		_count = 0
		_clock = 0.0
		_seats.clear()
		_yaws.clear()
		_world.clear()
		scroll = Vector3.ZERO
	else:
		var passed := now - _received
		if passed < 0.1: _interval = lerpf(_interval, clampf(passed, 1.0 / 60.0, 1.0 / 15.0), 0.05)
	_received = now
	_count += 1
	_keep(_seats, seat)
	_keep(_yaws, heading if _yaws.is_empty() else _yaws[-1] + angle_difference(_yaws[-1], heading))
	_keep(_world, Vector3.ZERO if _world.is_empty() else _world[-1] + scroll)
	_riders.assign([seat])
	_rider_steps.assign([_seats])
	for entry in instances.values(): _receive(entry, scroll, cut)

func _receive(entry: Dictionary, scroll: Vector3, cut: bool) -> void:
	if not entry.has("root"): return
	var root: Transform3D = entry.root
	# scene_view.gd places the node of sheared and generated models anew with every scene.
	entry.ride_base = entry.node.transform if entry.get("node_placed", false) else Transform3D.IDENTITY
	var poses: Array = entry.get("ride_poses", [])
	if cut or entry.get("ride_frame", -1) != _count - 1: poses = []
	if not poses.is_empty() and (poses[-1] as Transform3D).origin.distance_to(root.origin) > CUT_DISTANCE: poses = []
	# New here (or a road piece placed anew at the far end): it came along with the world.
	while poses.size() < mini(_count, KEPT) - 1:
		var before := root
		before.origin += _world[poses.size()] - _world[-1]
		poses.append(before)
	_keep(poses, root)
	entry.ride_poses = poses
	entry.ride_frame = _count
	if poses.size() < 2 or not entry.node.visible or _riders.size() >= RIDERS: return
	var step: Vector3 = root.origin - (poses[-2] as Transform3D).origin
	if step.distance_to(scroll) < RIDER_STEP or near_rider(root.origin) > 0: return
	_riders.append(root.origin)
	_rider_steps.append(poses.map(func(pose: Transform3D) -> Vector3: return pose.origin))

## Which mover a sprite at this place rides with: 0 the world, 1 the player's jeep, 2.. others.
func near_rider(place: Vector3) -> int:
	if not active: return 0
	var reach := RIDER_REACH * (0.5 if half_size else 1.0)
	for index in _riders.size():
		if place.distance_to(_riders[index]) < reach: return index + 1
	return 0

## One rendered frame: `now` the time, `delta` since the last one.
func advance(delta: float, now: float) -> void:
	if not active or _seats.is_empty(): return
	var newest := float(_count - 1)
	# The clock runs at the game's pace and is drawn gently to its place behind the game, so an
	# uneven arrival does not show as a jerk.
	var wanted := newest + minf((now - _received) / _interval, BEHIND) - BEHIND
	_clock += delta / _interval
	_clock += (wanted - _clock) * minf(delta * 2.0, 1.0)
	_clock = clampf(_clock, maxf(newest - (KEPT - 1), 0.0), newest)
	var kept := _seats.size()
	var at := _clock - (newest - (kept - 1))
	var from := clampi(int(floorf(at)), 0, maxi(kept - 2, 0))
	var to := mini(from + 1, kept - 1)
	var part := clampf(at - from, 0.0, 1.0)
	position = _seats[from].lerp(_seats[to], part)
	yaw = lerpf(_yaws[from], _yaws[to], part)
	for entry in _instances.values():
		if not entry.has("ride_poses") or entry.ride_frame != _count or not is_instance_valid(entry.node): continue
		var poses: Array = entry.ride_poses
		var base: Transform3D = entry.ride_base
		var shown := base if poses[from] == poses[-1] and poses[to] == poses[-1] \
			else _between(poses[from], poses[to], poses[-1], part) * base
		if entry.node.transform != shown: entry.node.transform = shown
	var world_shift := _world[from].lerp(_world[to], part) - _world[-1]
	var shifts := Projection(_column(world_shift), Vector4.ZERO, Vector4.ZERO, Vector4.ZERO)
	for index in RIDERS:
		var shift := world_shift
		if index < _riders.size():
			var places: Array = _rider_steps[index]
			shift = (places[from] as Vector3).lerp(places[to], part) - (places[-1] as Vector3)
		shifts[index + 1] = _column(shift)
	_set_shifts(shifts)

static func _column(shift: Vector3) -> Vector4:
	return Vector4(shift.x, shift.y, shift.z, 0.0)

## Moves what stands at `newest` to the pose between `from` and `to`.
static func _between(from: Transform3D, to: Transform3D, newest: Transform3D, part: float) -> Transform3D:
	var place := from.origin.lerp(to.origin, part)
	if from.basis.is_equal_approx(newest.basis) and to.basis.is_equal_approx(newest.basis):
		return Transform3D(Basis.IDENTITY, place - newest.origin)
	# Only a turn is played out; a collapsed, mirrored or sheared model keeps its newest shape.
	for pose: Transform3D in [from, to, newest]:
		if pose.basis.determinant() < 1e-6 or not pose.basis.orthonormalized().is_equal_approx(_unscaled(pose.basis)):
			return Transform3D(Basis.IDENTITY, place - newest.origin)
	var turn := from.basis.get_rotation_quaternion().slerp(to.basis.get_rotation_quaternion(), part)
	var turned := Basis(turn * newest.basis.get_rotation_quaternion().inverse())
	return Transform3D(turned, place - turned * newest.origin)

static func _unscaled(basis: Basis) -> Basis:
	return Basis(basis.x.normalized(), basis.y.normalized(), basis.z.normalized())

## The sprites' share (world_effect_geometry.gdshaderinc): how far each mover is from its newest
## place, in the world.
func _set_shifts(shifts: Projection) -> void:
	if shifts == _shifts: return
	_shifts = shifts
	RenderingServer.global_shader_parameter_set(&"mgs_ride_shift", shifts)
