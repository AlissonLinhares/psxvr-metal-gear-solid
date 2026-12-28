extends SceneTree
## The glove holds the controller (its handle sits inside the closed hand), the touch ball sits in
## that palm, and every weapon and item comes to the hand: taking one never moves the glove off the
## controller (it only turns about the handle: empty, the hand points where the controller does). Both hands, every gun, charge and item, at several world scales. (Reports of
## 2026-12-15: the hand sat about 5 cm beside the controller; then it slid to what it took.)

const Cleanup = preload("res://tests/vr_cleanup.gd")
const VrHand = preload("res://vr_hand.gd")
const VrGrips = preload("res://vr_grips.gd")
const VrGuns = preload("res://vr_guns.gd")
const VrItems = preload("res://vr_items.gd")
const VrOrdnance = preload("res://vr_ordnance.gd")
# Middle of the Quest 3 Touch Plus handle in the aim pose (metres, right hand): the OpenXR grip
# pose seen from the aim pose, measured on SteamVR's oculus_quest_plus_controller_right model.
const HANDLE := Vector3(0.0, -0.0301, 0.095)
const SCALES := [1.0, 0.6, 1.4]

var failures := 0
var checks := 0
var gloves := {}
var controllers := {}

func check(value: bool, message: String) -> void:
	checks += 1
	if value: return
	failures += 1
	push_error(message)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var origin := XROrigin3D.new()
	root.add_child(origin)
	var head := XRCamera3D.new()
	head.position = Vector3(0, 1.7, 0)
	origin.add_child(head)
	for side in ["left", "right"]:
		var controller := XRController3D.new()
		controller.transform = Transform3D(Basis.from_euler(Vector3(0.3, 0.2, -0.1)), Vector3(0.25 if side == "right" else -0.25, 1.1, -0.3))
		origin.add_child(controller)
		var glove := VrHand.new()
		check(glove.load_hand(side, 1).is_empty(), "Cannot load the %s glove" % side)
		controller.add_child(glove)
		controllers[side] = controller
		gloves[side] = glove
	await process_frame
	for side in ["left", "right"]: _holds_controller(side)
	for scale in SCALES:
		for side in gloves: gloves[side].set_world_scale(scale)
		_guns(origin, head, scale)
		_charges(origin, scale)
		_items(origin, head, scale)
	print("vr_hand_grip_fit_test: checks=%d failures=%d %s" % [checks, failures, "PASS" if failures == 0 else "FAIL"])
	Cleanup.release(self)
	quit(1 if failures > 0 else 0)

## The empty hand is closed around the handle, and the touch ball is in its palm.
func _holds_controller(side: String) -> void:
	var hand = gloves[side]
	var suffix := "_R" if side == "right" else "_L"
	var sign_x := 1.0 if side == "right" else -1.0
	var handle := HANDLE * Vector3(sign_x, 1, 1)
	# A hand closed around the handle (the grip half way, as the handle stops the fingers).
	hand.set_curl(0.3, 0.5)
	hand.skeleton.force_update_all_bone_transforms()
	var proximal := _bone(hand, "Middle_Proximal" + suffix)
	var distal := _bone(hand, "Middle_Distal" + suffix)
	# The handle's middle lies in the hollow between the palm and the curled middle finger.
	var hollow := (proximal.lerp(_bone(hand, "Middle_Metacarpal" + suffix), 0.35) + distal + _bone(hand, "Middle_Tip" + suffix)) / 3.0
	check(hollow.distance_to(handle) < 0.02, "The %s glove does not hold the controller: %.1f cm off" % [side, 100.0 * hollow.distance_to(handle)])
	check((proximal.x - handle.x) * sign_x > 0.01, "The %s palm is not on the outer side of the handle" % side)
	check((distal.x - handle.x) * sign_x < 0.0, "The %s fingers do not wrap the handle" % side)
	var ball := VrGrips.hand_touch(side, hand.palm_in_controller)
	check(ball.distance_to(hand.palm_in_controller) < VrGrips.hand_reach(), "The %s touch ball is %.1f cm from the palm" % [side, 100.0 * ball.distance_to(hand.palm_in_controller)])
	check(ball.distance_to(hollow) < VrGrips.hand_reach(), "The %s touch ball is not in the hand's hollow" % side)
	hand.set_curl(0.0, 0.0)
	check((-hand.transform.basis.z).angle_to(Vector3.FORWARD) < 0.001, "The empty %s hand does not point along the controller" % side)
	check((hand.empty_rest.affine_inverse() * handle).distance_to(hand.rest.affine_inverse() * handle) < 0.0001, "The handle moves inside the %s hand" % side)

## The glove is exactly where the empty one is.
func _stays(side: String, what: String, scale: float) -> void:
	var hand = gloves[side]
	var rest: Transform3D = (controllers[side] as Node3D).global_transform * hand.rest_local()
	var at: Transform3D = hand.global_transform
	check(hand.holding, "%s: the %s glove does not hold it" % [what, side])
	check(at.origin.distance_to(rest.origin) < 0.001 * scale and at.basis.get_rotation_quaternion().angle_to(rest.basis.get_rotation_quaternion()) < 0.01,
		"%s (world scale %.1f) moves the %s hand %.1f cm off the controller" % [what, scale, side, 100.0 * at.origin.distance_to(rest.origin)])
	# Let go: the empty hand again.
	hand.begin_frame()
	hand.end_frame()
	check(not hand.holding and hand.global_transform.is_equal_approx((controllers[side] as Node3D).global_transform * hand.empty_rest_local()), "%s: the %s hand is not back on the controller" % [what, side])

func _guns(origin: Node3D, head: XRCamera3D, scale: float) -> void:
	var firearm = load("res://vr_firearm.gd").new()
	origin.add_child(firearm)
	firearm.setup(1, head, controllers.left, controllers.right, gloves.left, gloves.right, false)
	firearm.world_scale = scale
	var seen := 0
	for weapon in range(0, 20):
		if not VrGuns.has_model(weapon): continue
		seen += 1
		for side in ["right", "left"]:
			firearm.set_main(side)
			firearm.set_native(weapon, 5, 10, 20)
			firearm._build_gun()
			if firearm.gun == null:
				check(false, "Gun %d was not built" % weapon)
				continue
			firearm.swap_left = 0.0
			firearm.support = false
			firearm.racking = false
			firearm._place_gun(0.0)
			firearm._pose_hands()
			_stays(side, "Gun %d" % weapon, scale)
	check(seen >= 7, "Only %d guns checked" % seen)
	firearm.free()

func _charges(origin: Node3D, scale: float) -> void:
	var ordnance = VrOrdnance.new()
	origin.add_child(ordnance)
	ordnance.setup(1, controllers.left, controllers.right, gloves.left, gloves.right)
	for side in ["right", "left"]:
		ordnance.set_main(side)
		for id in VrOrdnance.MODELS:
			ordnance.weapon = id
			var grip: Dictionary = ordnance.grip_pose("right")
			check(not grip.is_empty(), "Charge %d has no grip for the %s hand" % [id, side])
			gloves[side].hold_fingers_at_rest(VrGrips.fingers(grip, side))
			_stays(side, "Charge %d" % id, scale)
	ordnance.free()

func _items(origin: Node3D, head: XRCamera3D, scale: float) -> void:
	var inventory = load("res://vr_inventory.gd").new()
	origin.add_child(inventory)
	inventory.setup(1, null, null, ImageTexture.create_from_image(Image.create(8, 8, false, Image.FORMAT_RGBA8)), head, controllers.left, controllers.right)
	inventory.world_scale = scale
	inventory.set_palms(gloves.left.palm_in_controller * scale, gloves.right.palm_in_controller * scale)
	inventory.set_gloves(gloves.left, gloves.right)
	var seen := 0
	for side in ["left", "right"]:
		# What grabs holsters, items and the backpack: the ball in the visible palm.
		var ball: Vector3 = origin.global_transform * inventory._hand_position(side)
		var palm: Vector3 = (controllers[side] as Node3D).global_transform * (gloves[side].palm_in_controller * scale)
		check(ball.distance_to(palm) < VrGrips.hand_reach() * scale, "World scale %.1f: the %s hand touches %.1f cm from its palm" % [scale, side, 100.0 * ball.distance_to(palm)])
		for id in inventory.ITEM_NAMES.size():
			if not VrItems.has_model(id): continue
			var grip: Dictionary = inventory._item_grip(side, id)
			if grip.is_empty(): continue
			seen += 1
			inventory.hands[side].state = "empty"
			inventory._place_hand_view(side)
			inventory._hold(side, inventory.ITEM, id, "backpack")
			inventory._place_hand_view(side)
			# The item sits in the hand where the grip editor puts it, not the hand on the item.
			var view: Node3D = inventory.hand_views[side]
			var wanted: Transform3D = view.global_transform * VrGrips.hand(grip)
			check(wanted.origin.distance_to(gloves[side].global_transform.origin) < 0.001 * scale, "Item %d is not in the %s hand" % [id, side])
			_stays(side, "Item %d" % id, scale)
		inventory.hands[side].state = "empty"
		inventory._place_hand_view(side)
	check(seen >= 30, "Only %d item grips checked" % seen)
	inventory.free()

## A bone's joint in the controller frame.
func _bone(hand: Node3D, name: String) -> Vector3:
	var skeleton: Skeleton3D = hand.skeleton
	var at: Transform3D = skeleton.get_bone_global_pose(skeleton.find_bone(name))
	var node: Node = skeleton
	while node != hand:
		at = (node as Node3D).transform * at
		node = node.get_parent()
	return hand.transform * at.origin
