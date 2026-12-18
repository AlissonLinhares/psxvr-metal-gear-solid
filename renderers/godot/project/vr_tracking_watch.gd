extends RefCounted
## Watches the controllers' tracking and logs every change (MGS_VR_TRACKING lines in the game
## log), so a hand that stops moving in the headset can be traced to the runtime or the game.
## A controller that resets (weak battery under the shot haptics) stops reporting with its last
## trigger and grip frozen; under SteamVR it comes back only when the session loses and regains
## focus (the SteamVR menu). Rebinding the node or restarting the action set from the game did not
## bring it back (2026-12-18), so the watch only logs.
##
## Each line carries what the hand was doing: the trigger and grip still read (they move while the
## controller is connected, even without a pose), the tracker's profile and the pose's confidence,
## and how long ago the gun in that hand fired and how many shots it had fired in a row.

var controllers := {}
var interface: XRInterface
## Per hand: tracked, confidence, lost_at, seen.
var state := {}
## Per hand: callable that answers [seconds since the last shot (or -1), shots in the burst].
var shots := {}

func setup(left: XRController3D, right: XRController3D, xr_interface: XRInterface) -> void:
	controllers = {"left": left, "right": right}
	interface = xr_interface
	for side in controllers:
		state[side] = {"tracked": false, "confidence": -1, "lost_at": -1.0, "seen": false}
	XRServer.tracker_added.connect(_on_tracker_added)
	XRServer.tracker_removed.connect(_on_tracker_removed)
	for side in controllers:
		var tracker := _tracker(side)
		if tracker != null: _watch_tracker(tracker)
	if interface != null:
		for signal_name in ["session_begun", "session_visible", "session_focussed", "session_stopping", "session_loss_pending", "instance_exiting"]:
			if interface.has_signal(signal_name):
				interface.connect(signal_name, _on_session.bind(signal_name))

## Tells where to read the shots of the gun in a hand (vr_firearm.gd shot_report).
func set_shots(side: String, report: Callable) -> void:
	shots[side] = report

func update(now: float) -> void:
	for side in controllers:
		var controller: XRController3D = controllers[side]
		var s: Dictionary = state[side]
		var tracked := controller.get_has_tracking_data()
		var confidence := _confidence(side)
		if tracked != bool(s.tracked):
			if not tracked:
				s.lost_at = now
				if bool(s.seen): print("MGS_VR_TRACKING %s lost %s" % [side, _details(side, now)])
			else:
				if bool(s.seen):
					print("MGS_VR_TRACKING %s back after %.2f s %s" % [side, now - float(s.lost_at), _details(side, now)])
				else:
					print("MGS_VR_TRACKING %s tracked %s" % [side, _details(side, now)])
				s.lost_at = -1.0
				s.seen = true
			s.tracked = tracked
		elif tracked and confidence != int(s.confidence) and confidence >= 0:
			print("MGS_VR_TRACKING %s confidence %s -> %s %s" % [side, _confidence_name(int(s.confidence)), _confidence_name(confidence), _details(side, now)])
		s.confidence = confidence

func _details(side: String, now: float) -> String:
	var controller: XRController3D = controllers[side]
	var tracker := _tracker(side)
	var profile := String(tracker.profile) if tracker != null else "no tracker"
	var text := "trigger=%.2f grip=%.2f confidence=%s profile=%s" % [controller.get_float(&"trigger"), controller.get_float(&"grip"), _confidence_name(_confidence(side)), profile]
	if shots.has(side):
		var report: Array = (shots[side] as Callable).call(now)
		if float(report[0]) >= 0.0:
			text += " last_shot=%.2f s ago burst=%d" % [float(report[0]), int(report[1])]
	return text

func _tracker(side: String) -> XRPositionalTracker:
	var controller: XRController3D = controllers[side]
	return XRServer.get_tracker(controller.tracker) as XRPositionalTracker

func _confidence(side: String) -> int:
	var tracker := _tracker(side)
	if tracker == null: return -1
	var pose := tracker.get_pose((controllers[side] as XRController3D).pose)
	if pose == null: return -1
	return int(pose.tracking_confidence) if pose.has_tracking_data else XRPose.XR_TRACKING_CONFIDENCE_NONE

static func _confidence_name(confidence: int) -> String:
	match confidence:
		XRPose.XR_TRACKING_CONFIDENCE_NONE: return "none"
		XRPose.XR_TRACKING_CONFIDENCE_LOW: return "low"
		XRPose.XR_TRACKING_CONFIDENCE_HIGH: return "high"
	return "unknown"

func _side_of(tracker_name: StringName) -> String:
	for side in controllers:
		var controller: XRController3D = controllers[side]
		if controller.tracker == tracker_name: return side
	return ""

func _watch_tracker(tracker: XRPositionalTracker) -> void:
	var callback := _on_profile_changed.bind(String(tracker.name))
	if not tracker.profile_changed.is_connected(callback): tracker.profile_changed.connect(callback)

func _on_tracker_added(tracker_name: StringName, _type: int) -> void:
	var side := _side_of(tracker_name)
	if side.is_empty(): return
	print("MGS_VR_TRACKING %s tracker added (%s)" % [side, tracker_name])
	var tracker := XRServer.get_tracker(tracker_name) as XRPositionalTracker
	if tracker != null: _watch_tracker(tracker)

func _on_tracker_removed(tracker_name: StringName, _type: int) -> void:
	var side := _side_of(tracker_name)
	if not side.is_empty(): print("MGS_VR_TRACKING %s tracker removed (%s)" % [side, tracker_name])

func _on_profile_changed(role: String, tracker_name: String) -> void:
	var side := _side_of(StringName(tracker_name))
	print("MGS_VR_TRACKING %s profile -> %s" % [side if not side.is_empty() else tracker_name, role])

func _on_session(signal_name: String) -> void:
	print("MGS_VR_TRACKING session %s" % signal_name)
