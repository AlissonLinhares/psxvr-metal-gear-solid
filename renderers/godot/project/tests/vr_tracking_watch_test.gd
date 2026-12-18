extends SceneTree
## Tracking dropouts (vr_tracking_watch.gd, vr_firearm.gd): a lost hand is logged with what it
## was doing; the gun stays in a hand that lost its tracking for less than TRACKING_GRACE and
## is dropped after it.

const VrTrackingWatch = preload("res://vr_tracking_watch.gd")
const VrWeapon = preload("res://vr_firearm.gd")

var failures := 0
var checks := 0

func check(condition: bool, message: String) -> void:
	checks += 1
	if condition: return
	push_error(message)
	failures += 1

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var origin := XROrigin3D.new()
	root.add_child(origin)
	var left := XRController3D.new()
	var right := XRController3D.new()
	origin.add_child(left)
	origin.add_child(right)
	var trackers := {}
	for side in ["left", "right"]:
		var tracker := XRControllerTracker.new()
		tracker.type = XRServer.TRACKER_CONTROLLER
		tracker.name = side + "_watch_test"
		tracker.set_pose(&"default", Transform3D.IDENTITY, Vector3.ZERO, Vector3.ZERO, XRPose.XR_TRACKING_CONFIDENCE_HIGH)
		XRServer.add_tracker(tracker)
		trackers[side] = tracker
	left.tracker = &"left_watch_test"
	right.tracker = &"right_watch_test"
	_watch(left, right, trackers)
	_grace(left, right, trackers)
	for side in trackers: XRServer.remove_tracker(trackers[side])
	print("MGS_VR_TRACKING_WATCH_TEST checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

func _watch(left: XRController3D, right: XRController3D, trackers: Dictionary) -> void:
	var watch := VrTrackingWatch.new()
	watch.setup(left, right, null)
	watch.set_shots("right", func(now: float) -> Array: return [now - 9.8, 12])
	watch.update(10.0)
	check(watch.state.right.tracked and watch.state.right.seen, "Watch: a tracked hand is seen")
	check(watch._confidence("right") == XRPose.XR_TRACKING_CONFIDENCE_HIGH, "Watch: the pose's confidence is read")
	check(watch._details("right", 10.0).contains("burst=12"), "Watch: the log names the burst of the gun in the hand")
	(trackers.right as XRControllerTracker).invalidate_pose(&"default")
	watch.update(10.5)
	check(not watch.state.right.tracked and is_equal_approx(float(watch.state.right.lost_at), 10.5), "Watch: the dropout is noted when it starts")
	watch.update(13.7)
	check(right.tracker == &"right_watch_test", "Watch: a lost hand is only logged, its node stays bound")
	(trackers.right as XRControllerTracker).set_pose(&"default", Transform3D.IDENTITY, Vector3.ZERO, Vector3.ZERO, XRPose.XR_TRACKING_CONFIDENCE_HIGH)
	watch.update(14.0)
	check(watch.state.right.tracked and float(watch.state.right.lost_at) < 0.0, "Watch: the hand coming back ends the dropout")
	watch.update(20.0)
	check(watch.state.left.tracked, "Watch: the other hand is untouched")

func _grace(left: XRController3D, right: XRController3D, trackers: Dictionary) -> void:
	var weapon := VrWeapon.new()
	weapon.left = left
	weapon.right = right
	check(weapon._hand_tracked(1.0), "Grace: a tracked hand holds the gun")
	(trackers.right as XRControllerTracker).invalidate_pose(&"default")
	check(weapon._hand_tracked(2.0), "Grace: the gun stays when the tracking drops")
	check(weapon._hand_tracked(2.29), "Grace: the gun stays through a dropout shorter than TRACKING_GRACE")
	check(not weapon._hand_tracked(2.31), "Grace: the gun goes after TRACKING_GRACE")
	(trackers.right as XRControllerTracker).set_pose(&"default", Transform3D.IDENTITY, Vector3.ZERO, Vector3.ZERO, XRPose.XR_TRACKING_CONFIDENCE_HIGH)
	check(weapon._hand_tracked(6.0) and weapon.untracked_since < 0.0, "Grace: the hand back holds it again")
	(trackers.right as XRControllerTracker).invalidate_pose(&"default")
	check(weapon._hand_tracked(100.0), "Grace: a later dropout gets its own grace")
	weapon.last_shot_at = 7.0
	weapon.burst_shots = 30
	var report := weapon.shot_report(right, 7.5)
	check(int(report[1]) == 30 and is_equal_approx(float(report[0]), 0.5), "Shots: the burst is reported for the log")
	check(float(weapon.shot_report(left, 0.0)[0]) < 0.0, "Shots: only for the hand holding the gun")
	weapon.free()
