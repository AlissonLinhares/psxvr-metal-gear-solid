extends SceneTree
## VR gloves (vr_hand.gd): the glove model loads with a material on every surface for both
## hands, keeps the skeleton the grip poses use, and free hands follow the controller finger
## sensors (index on the trigger / pointing, thumb down / up, grip for the other fingers)
## smoothly, while a held object's grip pose is never overridden by them.

const VrHand = preload("res://vr_hand.gd")

var failures := 0

func check(condition: bool, message: String) -> void:
	if condition: return
	push_error(message)
	failures += 1

func _initialize() -> void:
	# Finger targets from the sensors.
	var t := VrHand.finger_targets(0.0, 0.0, false, false)
	check(t.is_equal_approx(Vector3.ZERO), "Open hand without touches should be fully open, got %s" % t)
	t = VrHand.finger_targets(0.0, 0.0, true, true)
	check(is_equal_approx(t.x, VrHand.INDEX_ON_TRIGGER) and is_equal_approx(t.z, VrHand.THUMB_DOWN_OPEN), "Resting fingers not on the controller: %s" % t)
	t = VrHand.finger_targets(0.0, 1.0, false, true)
	check(t.x == 0.0 and t.y == 1.0 and t.z == 1.0, "Pointing pose wrong: %s" % t)
	t = VrHand.finger_targets(1.0, 1.0, true, false)
	check(t.x == 1.0 and t.y == 1.0 and t.z == 0.0, "Thumbs up pose wrong: %s" % t)
	t = VrHand.finger_targets(0.5, 0.0, false, false)
	check(t.x > VrHand.INDEX_ON_TRIGGER, "A pulled trigger without touch must still curl the index: %s" % t)

	for side in ["right", "left"]:
		var hand := VrHand.new()
		root.add_child(hand)
		check(hand.load_hand(side, 1).is_empty(), "%s glove did not load" % side)
		var suffix := "_R" if side == "right" else "_L"
		for bone in ["Wrist", "Palm", "Thumb_Tip", "Index_Proximal", "Little_Tip"]:
			check(hand.skeleton.find_bone(bone + suffix) >= 0, "%s glove lost bone %s" % [side, bone])
		check(hand.skeleton.get_bone_count() == 26, "%s glove skeleton changed: %d bones" % [side, hand.skeleton.get_bone_count()])
		# Every surface has a glove material (the model's own, or the dark grey for a model
		# without one), no override while uncloaked.
		for mesh in hand.glove_meshes:
			var m: Mesh = (mesh as MeshInstance3D).mesh
			check((mesh as MeshInstance3D).material_override == null, "%s glove has a material override" % side)
			for surface in m.get_surface_count():
				check(m.surface_get_material(surface) is StandardMaterial3D, "%s glove surface %d has no glove material" % [side, surface])
		# Tracking moves the fingers smoothly towards the sensors.
		var index_bone := hand.skeleton.find_bone("Index_Intermediate" + suffix)
		var open_rotation := hand.skeleton.get_bone_pose_rotation(index_bone)
		hand.set_tracking(1.0, 1.0, true, true, 1.0 / 90.0)
		check(hand.trigger > 0.0 and hand.trigger < 1.0, "Fingers jumped instead of moving smoothly (%f)" % hand.trigger)
		for frame in 60: hand.set_tracking(1.0, 1.0, true, true, 1.0 / 90.0)
		check(is_equal_approx(hand.trigger, 1.0) and is_equal_approx(hand.grip, 1.0) and is_equal_approx(hand.thumb, 1.0), "Fist not reached")
		check(not hand.skeleton.get_bone_pose_rotation(index_bone).is_equal_approx(open_rotation), "Index did not curl")
		# Lifting the thumb (thumbs up) opens only the thumb.
		for frame in 60: hand.set_tracking(1.0, 1.0, true, false, 1.0 / 90.0)
		check(hand.thumb == 0.0 and hand.trigger == 1.0 and hand.grip == 1.0, "Thumbs up wrong")
		# A grip pose wins over the sensors.
		var pose := {"Index_Intermediate" + suffix: Quaternion(Vector3.RIGHT, 0.3)}
		hand.hold_fingers_at_rest(pose)
		for frame in 10: hand.set_tracking(0.0, 0.0, false, false, 1.0 / 90.0)
		check(hand.skeleton.get_bone_pose_rotation(index_bone).is_equal_approx(pose["Index_Intermediate" + suffix]), "Finger sensors moved a held grip pose")
		hand.release_pose()
		hand.queue_free()

	if failures == 0: print("vr_hand_test: PASS")
	quit(1 if failures > 0 else 0)
