extends SceneTree
## VR grips (vr_grips.json / vr_grips.gd): every VR gun, charge, item and the radar tablet has
## its hand poses, finger rotations are unit quaternions for the right glove's bones, weapon
## poses go to the hand the logic uses, and the weapon hand sits at its rest on the
## controller (aim * rest = main grip), so the visible hand is the real one.

const VrGrips = preload("res://vr_grips.gd")
const VrGuns = preload("res://vr_guns.gd")
const VrItems = preload("res://vr_items.gd")
const VrOrdnance = preload("res://vr_ordnance.gd")
const VrHand = preload("res://vr_hand.gd")

var failures := 0

func check(condition: bool, message: String) -> void:
	if condition: return
	push_error(message)
	failures += 1

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	VrGrips.refresh()
	# The built-in zones and the glove's palm: the player's own (grip editor) tuning is not tested here.
	VrGrips._zones = {}
	VrGrips._hand_collider = {}
	var hand := VrHand.new()
	check(hand.load_hand("right", 1).is_empty(), "Right glove did not load")
	root.add_child(hand)
	var guns: Array = []
	for id in VrGuns.MODELS: guns.append(VrGuns.MODELS[id])
	for id in VrGuns.VERY_EASY_MODELS: guns.append(VrGuns.VERY_EASY_MODELS[id])
	for settings in guns:
		var key: String = settings.get("grips", "")
		check(not VrGrips.grip(key).is_empty(), "No grips for " + str(settings.file))
		for name in ["primary", "trigger", "secondary", "magazine"]:
			check(VrGrips.has_pose(key, name), "%s has no %s pose" % [key, name])
		if settings.has("slide_grab"): check(VrGrips.has_pose(key, "slide"), key + " has no slide pose")
		check(VrGrips.pose(key, "primary").get("hand") == "right", key + " main grip is not the right hand")
		check(VrGrips.pose(key, "secondary").get("hand") == "left", key + " support grip is not the left hand")
		var aim = VrGrips.aim(key)
		check(aim is Transform3D, key + " has no aim")
		if aim is Transform3D:
			var at_rest: Transform3D = (aim as Transform3D) * VrHand.REST_RIGHT
			var primary := VrGrips.hand(VrGrips.pose(key, "primary"))
			check(at_rest.origin.distance_to(primary.origin) < 0.001 and at_rest.basis.get_rotation_quaternion().angle_to(primary.basis.get_rotation_quaternion()) < 0.01,
				key + " main grip is not the hand's rest on the controller")
	for id in VrOrdnance.MODELS:
		var key := "ordnance/" + String(VrOrdnance.MODELS[id].file).trim_prefix("vr_")
		check(VrGrips.has_pose(key, "right"), key + " has no right-hand pose")
		if VrOrdnance.MODELS[id].kind == VrOrdnance.GRENADE: check(VrGrips.has_pose(key, "pin"), key + " has no pin pose")
		if VrOrdnance.MODELS[id].kind == VrOrdnance.C4: check(VrGrips.has_pose(key, "remote"), key + " has no remote pose")
	var items: Array = []
	for id in VrItems.FILES: items.append(VrItems.grip_key(id))
	items.append("item/" + VrItems.TABLET)
	for key in items:
		for side in ["right", "left"]:
			check(VrGrips.has_pose(key, side), "%s has no %s pose" % [key, side])
	# Finger rotations: unit quaternions on bones the glove has.
	var poses := 0
	for key in ["weapon/socom", "weapon/famas", "item/ration", "ordnance/grenade_frag"]:
		for name in VrGrips.grip(key).poses:
			var pose: Dictionary = VrGrips.pose(key, name)
			var fingers := VrGrips.fingers(pose, pose.hand)
			check(fingers.size() >= 19, "%s/%s has %d finger bones" % [key, name, fingers.size()])
			for bone in fingers:
				check(absf((fingers[bone] as Quaternion).length() - 1.0) < 0.001, "%s/%s %s is not a unit rotation" % [key, name, bone])
				if pose.hand == "right": check(hand.skeleton.find_bone(bone) >= 0, "%s/%s: glove has no bone %s" % [key, name, bone])
			poses += 1
	check(poses > 8, "Too few poses checked")
	# Trigger travel blends the main grip into the trigger pose.
	var primary := VrGrips.pose("weapon/socom", "primary")
	var pulled := VrGrips.pose("weapon/socom", "trigger")
	check(VrGrips.blend(primary, pulled, "right", 0.0) == VrGrips.fingers(primary, "right"), "Blend at 0 is not the main grip")
	check(VrGrips.blend(primary, pulled, "right", 1.0) == VrGrips.fingers(pulled, "right"), "Blend at 1 is not the trigger pose")
	check(is_same(VrGrips.blend(primary, pulled, "right", 0.5), VrGrips.blend(primary, pulled, "right", 0.5)), "Blends are not cached")
	# The gun follows vr_grips.json's aim.
	check(VrGuns.gun_in_hand(0).is_equal_approx((VrGrips.aim("weapon/socom") as Transform3D).affine_inverse()), "gun_in_hand ignores the grips aim")
	# Gun scale from the editor: points and model grow around the origin.
	var socom: Dictionary = VrGrips.grip("weapon/socom")
	var had_scale = socom.get("scale")
	socom["scale"] = 1.5
	VrGrips.version += 1
	check(VrGuns.config(0).muzzle.is_equal_approx(VrGuns.MODELS[0].muzzle * 1.5), "Scaled gun muzzle did not grow")
	check(is_equal_approx(VrGuns.config(0).model_xform.basis.get_scale().x, 1.5), "Scaled gun model did not grow")
	if had_scale == null: socom.erase("scale")
	else: socom["scale"] = had_scale
	VrGrips.version += 1
	# The left glove rest is the mirror image of the right one.
	var mirror := Basis(Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1))
	check((mirror * VrHand.REST_RIGHT.basis * mirror).is_equal_approx(VrHand.REST_LEFT.basis), "Left hand rest is not mirrored")
	# The other hand: every gun sits in the left hand as the mirror image of the right one.
	for settings in guns:
		var key: String = settings.get("grips", "")
		var main := VrGrips.for_side(VrGrips.pose(key, "primary"), "left")
		var rested: Transform3D = VrGrips.mirrored(VrGrips.aim(key)) * VrHand.REST_LEFT
		var at := VrGrips.hand(main)
		check(at.basis.determinant() > 0.9 and at.origin.distance_to(rested.origin) < 0.001 and at.basis.get_rotation_quaternion().angle_to(rested.basis.get_rotation_quaternion()) < 0.01,
			key + " left grip is not the left hand's rest on the controller")
		check(VrGrips.fingers(main, "left").has("Index_Proximal_L"), key + " left grip has no left fingers")
	check(is_same(VrGrips.for_side(primary, "right"), primary) and is_same(VrGrips.for_side(primary, "left"), VrGrips.for_side(primary, "left")), "Mirrored poses are not cached")
	# Swapped hand: a gun's own left grip (editor "primary_left" + "aim_left") wins over the mirror.
	var famas: Dictionary = VrGrips.grip("weapon/famas")
	var mirrored_left := VrGrips.pose_for("weapon/famas", "primary", "left")
	check(not mirrored_left.is_empty() and String(mirrored_left.hand) == "left", "No mirrored left grip")
	var own_left := {"hand": "left", "p": [0.01, 0.02, 0.03], "q": [0, 0, 0, 1], "fingers": {}}
	var saved_poses: Dictionary = famas.poses.duplicate()
	famas.poses["primary_left"] = own_left
	famas["aim_left"] = {"p": [0.1, 0.0, 0.0], "q": [0, 0, 0, 1]}
	check(is_same(VrGrips.pose_for("weapon/famas", "primary", "left"), own_left), "The gun's own left grip was not used")
	check(VrGrips.pose_for("weapon/famas", "secondary", "left") == famas.poses.secondary, "The left support changed")
	check(VrGuns.gun_in_hand(VrGuns.FAMAS, "left").origin.is_equal_approx(Vector3(-0.1, 0, 0)), "The gun's own left aim was not used")
	famas.poses = saved_poses
	famas.erase("aim_left")
	# Grab regions: inside < 1, sphere by radius, box by its half sizes (turned).
	var shapes := [{"shape": "sphere", "p": [0, 0, 0], "r": 0.1}, {"shape": "box", "p": [1, 0, 0], "q": [0, 0.7071068, 0, 0.7071068], "half": [0.2, 0.05, 0.05]}]
	check(is_equal_approx(VrGrips.depth(shapes, Vector3(0.05, 0, 0)), 0.5), "Sphere depth wrong")
	check(VrGrips.depth(shapes, Vector3(1, 0, 0.15)) < 1.0, "A point along the turned box's long side is outside")
	check(VrGrips.depth(shapes, Vector3(1.15, 0, 0)) > 1.0, "A point across the turned box's short side is inside")
	check(VrGrips.depth([], Vector3.ZERO) == INF, "No shapes is not outside")
	# The hand reaches HAND_REACH past a region: a palm just outside still touches it.
	check(VrGrips.depth(shapes, Vector3(0.13, 0, 0)) > 1.0 and VrGrips.depth(shapes, Vector3(0.13, 0, 0), VrGrips.HAND_REACH) < 1.0, "The hand's reach does not grow a sphere")
	check(VrGrips.depth(shapes, Vector3(1, 0.08, 0), VrGrips.HAND_REACH) < 1.0, "The hand's reach does not grow a box")
	check(VrGrips.depth(shapes, Vector3(1.08, 0.08, 0), VrGrips.HAND_REACH) > 1.0, "The hand's ball reaches past a box corner (not an exact sphere test)")
	check(is_equal_approx(VrGrips.centre_distance(shapes, Vector3(1, 0.5, 0)), 0.5), "Nearest shape centre wrong")
	# The hand's touch ball: the glove's palm by default; the editor's point mirrored for the left.
	check(VrGrips.hand_touch("right", Vector3(1, 2, 3)) == Vector3(1, 2, 3) and is_equal_approx(VrGrips.hand_reach(), VrGrips.HAND_REACH), "Default hand ball is not the palm")
	VrGrips._hand_collider = {"p": [-0.05, -0.1, 0.1], "r": 0.06}
	check(VrGrips.hand_touch("left", Vector3.ZERO).is_equal_approx(Vector3(0.05, -0.1, 0.1)) and is_equal_approx(VrGrips.hand_reach(), 0.06), "Edited hand ball not used / not mirrored")
	VrGrips._hand_collider = {}
	# Holding: a glove posed this frame stays posed, one left alone returns to the curl.
	hand.begin_frame()
	hand.hold_fingers(Transform3D.IDENTITY, VrGrips.fingers(primary, "right"))
	hand.end_frame()
	check(hand.holding, "Held glove was let go")
	hand.begin_frame()
	hand.end_frame()
	check(not hand.holding, "Glove nobody held stayed posed")
	hand.free()
	if failures == 0: print("PASS: vr_grips_test")
	quit(1 if failures > 0 else 0)
