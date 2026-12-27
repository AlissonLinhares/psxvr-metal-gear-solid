extends SceneTree
## Room-scale follow (vr_rig.gd _update_follow, _push_eye), Alisson 2026-12-24: "the camera went
## black, into the wall, but I was far from the wall". A jump asked for just after the stick was
## let go took Snake's last stick steps for its landing and held them out of the view, so he ended
## up to a metre away from the head. Runs in real time against a stand-in game that answers late.

const Cleanup = preload("res://tests/vr_cleanup.gd")
const VrRig = preload("res://vr_rig.gd")
const VrInventory = preload("res://vr_inventory.gd")
const VrWallBlackout = preload("res://vr_wall_blackout.gd")
const VrGuns = preload("res://vr_guns.gd")

class FakeView extends Node3D:
	var instances := {}
	var camera := Camera3D.new()

const LAYER := 1 << 16
## Replies and frames in flight: how late the game hears the headset, and the headset the game.
const LATE := 0.075
const GAME_STEP := 1.0 / 30.0
## Native: a stick step and the longest step of a jump (mgs_vr.c VR_SHIFT_STEP), in metres.
const WALK_STEP := 0.108
const SHIFT_STEP := 0.1

var failures := 0
var rig
var tracker: XRControllerTracker
# The stand-in game.
var snake := Vector3.ZERO
var shift_left := Vector3.ZERO
var stick_heard := false
var wall_x := INF
var to_game: Array = []
var to_headset: Array = []
var next_step := 0.0

func check(condition: bool, message: String) -> void:
	if condition: return
	push_error(message)
	failures += 1

func seconds() -> float:
	return Time.get_ticks_usec() / 1000000.0

func _initialize() -> void:
	call_deferred("run")

func _build() -> void:
	tracker = XRControllerTracker.new()
	tracker.name = "left_hand"
	tracker.type = XRServer.TRACKER_CONTROLLER
	XRServer.add_tracker(tracker)
	rig = VrRig.new()
	root.add_child(rig)
	rig.scene_view = FakeView.new()
	root.add_child(rig.scene_view)
	rig.scene_view.add_child(rig.scene_view.camera)
	rig.add_child(rig.viewport)
	rig.viewport.add_child(rig.origin)
	rig.origin.add_child(rig.head)
	rig.left.tracker = &"left_hand"
	rig.right.tracker = &"right_hand"
	rig.origin.add_child(rig.left)
	rig.origin.add_child(rig.right)
	# In the tree so that they are freed with the rig.
	for node in [rig.effects, rig.overlays, rig.torture, rig.vision, rig.screen]: rig.viewport.add_child(node)
	rig.torture.setup(LAYER, rig.head)
	rig.vision.setup(rig.head, LAYER, null, null, func(message): check(false, str(message)))
	rig.inventory = VrInventory.new()
	rig.origin.add_child(rig.inventory)
	rig.inventory.setup(LAYER, rig.scene_view, null, null, rig.head, rig.left, rig.right)

func _stick(on: bool) -> void:
	tracker.set_input(&"primary", Vector2(0, 1) if on else Vector2.ZERO)

## Snake and the head together at the start, everything at rest.
func _reset() -> void:
	_stick(false)
	snake = Vector3.ZERO
	shift_left = Vector3.ZERO
	stick_heard = false
	wall_x = INF
	to_game.clear()
	to_headset.clear()
	next_step = seconds()
	rig.native_flags = VrRig.VIEW_GAMEPLAY
	rig.have_eye = false
	rig.jump_wait_until = 0.0
	rig.jump_sent = false
	rig.jump_blocked = false
	rig.body_shift = Vector3.ZERO
	rig.center = Vector3.ZERO
	rig.stick_last = -1.0
	rig.eye_moved_at = -1.0
	rig._push_eye(snake)

func _game(now: float) -> void:
	while not to_game.is_empty() and to_game[0].at <= now:
		var reply: Dictionary = to_game.pop_front()
		stick_heard = reply.stick
		# mgs_vr.c: a jump replaces what is left of the last one, the stick drops it.
		if reply.shift != Vector3.ZERO: shift_left = reply.shift
		elif stick_heard: shift_left = Vector3.ZERO
	while next_step <= now:
		next_step += GAME_STEP
		var step := shift_left.limit_length(SHIFT_STEP)
		shift_left -= step
		if stick_heard: step += Vector3(0, 0, -WALK_STEP)
		snake += step
		snake.x = minf(snake.x, wall_x)
		to_headset.append({"at": now + LATE, "eye": snake})

## Runs for `time` with the head at `head` in the play space. `stick_until`: when the stick is let
## go. Returns the furthest Snake was from the head, where he ended, and how far the view moved.
func _play(time: float, head: Vector3, stick_until := 0.0) -> Dictionary:
	var started := seconds()
	var basis: Basis = rig.flip * Basis(Vector3.UP, rig.turn_yaw)
	var result := {"peak": 0.0, "end": 0.0, "view": 0.0}
	var first_view: Vector3 = rig.eye_current + basis * (head - rig.center)
	while seconds() - started < time:
		var now := seconds()
		var stick := now - started < stick_until
		_stick(stick)
		_game(now)
		while not to_headset.is_empty() and to_headset[0].at <= now:
			rig._push_eye(to_headset.pop_front().eye)
		rig._update_follow(true, basis, rig._smoothed_eye(now), head - rig.center)
		# The reply (vr_rig.gd exchange).
		var shift := Vector3.ZERO
		if rig.body_shift != Vector3.ZERO and not stick:
			shift = rig.body_shift
			rig.jump_sent = true
			rig.jump_sent_at = now
			rig.jump_wait_until = now + VrRig.FOLLOW_LAND_TIMEOUT
		elif rig.body_shift != Vector3.ZERO: rig.jump_wait_until = 0.0
		rig.body_shift = Vector3.ZERO
		to_game.append({"at": now + LATE, "stick": stick, "shift": shift})
		var offset: Vector3 = head - rig.center
		result.end = Vector2(offset.x, offset.z).length()
		result.peak = maxf(result.peak, result.end)
		var view: Vector3 = rig.eye_current + basis * offset - first_view
		result.view = maxf(result.view, Vector2(view.x, view.z).length())
		OS.delay_msec(11)
	return result

func run() -> void:
	_build()
	_stick_let_go()
	_stick_tapped()
	_step_in_the_room()
	_wall()
	XRServer.remove_tracker(tracker)
	rig.scene_view.free()
	Cleanup.free_unready(rig)
	# Parsed gun models kept for the whole game (vr_guns.gd).
	for model in VrGuns._parsed_files.values(): model.free()
	VrGuns._parsed_files.clear()
	if failures == 0: print("PASS: vr_room_follow_test")
	quit(1 if failures > 0 else 0)

## The player steps 35 cm aside while walking with the stick, lets it go, walks again.
func _stick_let_go() -> void:
	_reset()
	var head := Vector3(0.35, 0, 0)
	var first := _play(1.8, head, 0.8)
	check(snake.z < -1.0, "Setup: the stick did not walk Snake (%.2f)" % snake.z)
	check(first.peak < 0.38, "Letting go of the stick took Snake %.2f m from the head" % first.peak)
	check(first.end < VrRig.FOLLOW_START, "Snake did not come back under the head: %.2f m" % first.end)
	var second := _play(1.8, head, 0.8)
	check(second.peak < 0.38, "The second walk took Snake %.2f m from the head" % second.peak)
	check(second.end < VrRig.FOLLOW_START, "After the second walk Snake is %.2f m from the head" % second.end)

## A tap so short that Snake only moves after the stick is back at rest.
func _stick_tapped() -> void:
	_reset()
	var tap := _play(1.6, Vector3(0.35, 0, 0), 0.05)
	check(tap.peak < 0.38, "A tap on the stick took Snake %.2f m from the head" % tap.peak)
	check(tap.end < VrRig.FOLLOW_START, "After a tap Snake is %.2f m from the head" % tap.end)

## No stick: Snake still comes under the head and the view does not move.
func _step_in_the_room() -> void:
	_reset()
	var step := _play(1.5, Vector3(0.4, 0, 0.2))
	check(step.end < 0.02, "A step in the room left Snake %.2f m behind" % step.end)
	check(step.view < 0.01, "The jump under the head moved the view %.3f m" % step.view)

## A wall stops Snake on the way: the view stays, and the head really is past the wall.
func _wall() -> void:
	_reset()
	wall_x = 0.1
	var walled := _play(1.5, Vector3(0.5, 0, 0))
	check(absf(snake.x - 0.1) < 0.001, "Setup: Snake is not at the wall (%.2f)" % snake.x)
	check(walled.view < 0.01, "The wall moved the view %.3f m" % walled.view)
	check(walled.end > 0.35, "The head was pulled back to Snake: %.2f m" % walled.end)
	check(is_equal_approx(VrWallBlackout.target_alpha(true, true, INF), 1.0), "The view through a wall is no longer black")
