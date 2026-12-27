extends SceneTree
## The SOCOM's magazine slides into the well with the free hand (vr_firearm.gd _slide_magazine),
## in either hand: no snap at the mouth, it follows the hand both ways, locks (and reloads) only
## past half of the way, comes back out before that, and falls when let go of too early.

const Cleanup = preload("res://tests/vr_cleanup.gd")
const VrGuns = preload("res://vr_guns.gd")
const VrGrips = preload("res://vr_grips.gd")
const STEP := 1.0 / 90.0

var failures := 0
var checks := 0
var trackers := {}
var controllers := {}
var gun
var now := 10.0
var label := ""

func check(condition: bool, message: String) -> void:
	checks += 1
	if condition: return
	push_error(label + ": " + message)
	failures += 1

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var origin := XROrigin3D.new()
	root.add_child(origin)
	var head := XRCamera3D.new()
	head.position = Vector3(0, 1.7, 0)
	origin.add_child(head)
	var gloves := {}
	for side in ["left", "right"]:
		var controller := XRController3D.new()
		origin.add_child(controller)
		var tracker := XRControllerTracker.new()
		tracker.type = XRServer.TRACKER_CONTROLLER
		tracker.name = side + "_mag_test"
		tracker.set_pose(&"default", Transform3D.IDENTITY, Vector3.ZERO, Vector3.ZERO, XRPose.XR_TRACKING_CONFIDENCE_HIGH)
		XRServer.add_tracker(tracker)
		controller.tracker = StringName(tracker.name)
		trackers[side] = tracker
		controllers[side] = controller
		gloves[side] = load("res://vr_hand.gd").new()
		controller.add_child(gloves[side])
		check(gloves[side].load_hand(side, 1).is_empty(), "no glove")
	gun = load("res://vr_firearm.gd").new()
	origin.add_child(gun)
	gun.setup(1, head, controllers.left, controllers.right, gloves.left, gloves.right, false)
	for main in ["right", "left"]:
		for scale in [1.0, 1.3]:
			label = "gun in the %s hand, world scale %.1f" % [main, scale]
			origin.world_scale = scale
			gun.world_scale = scale
			for side in gloves: gloves[side].set_world_scale(scale)
			_draw(main)
			_slides_and_locks()
			_draw(main)
			_gives_up()
			_draw(main)
			_let_go_early()
			_draw(main)
			_fast_and_released()
			_draw(main)
			_not_from_the_side()
			_draw(main)
			_ejected_while_running_home()
	label = "other guns"
	_others_unchanged()
	gun.free()
	origin.free()
	for side in trackers: XRServer.remove_tracker(trackers[side])
	print("MGS_VR_MAG_SLIDE_TEST checks=%d failures=%d" % [checks, failures])
	Cleanup.release(self)
	quit(1 if failures else 0)

func _frame() -> void:
	now += STEP
	gun.update(true, now, STEP, false)

func _grip(on: bool) -> void:
	trackers[gun.off_side()].set_input("grip", 1.0 if on else 0.0)

## The SOCOM in the hand of `main`, its magazine dropped, a new one in the free hand well away.
func _draw(main: String, weapon := 0) -> void:
	for side in trackers: trackers[side].set_input("grip", 0.0)
	gun.set_native(-1, 0, 0, 0)
	gun.update(false, now, STEP, false)
	gun.kept = {}
	gun.set_main(main)
	gun.set_native(weapon, 13, 13, 60)
	controllers[main].transform = Transform3D(Basis(Vector3(1, 0.3, 0).normalized(), 0.4), Vector3(0.1, 1.3, -0.4))
	controllers[gun.off_side()].transform = Transform3D(Basis.IDENTITY, Vector3(0, 3, 0))
	_frame()
	gun.drop_seated(now)
	_grip(true)
	_frame()
	gun.hand_rounds = 12
	gun.hand_magazine = gun.guns.magazine(gun.parts, 1)
	gun.add_child(gun.hand_magazine)
	_frame()

## The free hand `out` metres down the well's axis from the seated magazine (and `side` off it),
## turned as it holds a seated magazine, plus `turn`.
func _hand(out: float, side := 0.0, turn := 0.0) -> void:
	var glove: Node3D = gun.left_hand
	var pose := VrGrips.hand(gun.grip_pose("magazine"))
	var axis: Vector3 = gun.settings.get("mag_axis", Vector3.DOWN)
	var at: Transform3D = Transform3D(Basis.IDENTITY, axis * out + Vector3(side, 0, 0)) * pose * (glove.rest as Transform3D).affine_inverse()
	if turn != 0.0:
		var touch := VrGrips.hand_touch(gun.off_side(), glove.palm_in_controller)
		at = at * Transform3D(Basis.IDENTITY, touch) * Transform3D(Basis(Vector3.UP, turn), Vector3.ZERO) * Transform3D(Basis.IDENTITY, -touch)
	controllers[gun.off_side()].global_transform = (gun.gun.global_transform * at).orthonormalized()

## Where the magazine shown is, in the gun's frame.
func _place(magazine: Node3D) -> Transform3D:
	return gun.gun.global_transform.affine_inverse() * magazine.global_transform

func _glove_on(magazine: Node3D) -> bool:
	var wanted: Transform3D = magazine.global_transform * VrGrips.hand(gun.grip_pose("magazine"))
	return wanted.origin.distance_to((gun.left_hand as Node3D).global_position) < 0.001

func _slides_and_locks() -> void:
	var axis: Vector3 = gun.settings.mag_axis
	var travel: float = gun.settings.mag_travel
	check(absf(axis.length() - 1.0) < 0.001, "the well's axis is not a unit vector")
	var before := Transform3D.IDENTITY
	var out := travel + 0.05
	var biggest := 0.0
	var first := true
	# Up to just short of half, hand a little off the axis and turned: about 0.35 m/s.
	while out > travel * 0.55:
		_hand(out, 0.02, 0.2)
		_frame()
		check(gun.hand_magazine != null and gun.seated == null, "locked %.0f%% of the way in" % (100.0 * (1.0 - out / travel)))
		if gun.hand_magazine == null: return
		var place := _place(gun.hand_magazine)
		if not first: biggest = maxf(biggest, before.origin.distance_to(place.origin))
		first = false
		before = place
		check(_glove_on(gun.hand_magazine), "the glove is not on the magazine")
		out -= 0.004
	check(gun.mag_sliding and not (gun.ghost_magazine != null and gun.ghost_magazine.visible), "not in the well, or the green magazine is still shown")
	check(biggest < 0.02, "the magazine jumped %.3f m at the mouth" % biggest)
	# On the axis, as far as the hand, both ways.
	for share in [0.8, 0.6, 0.9, 0.55]:
		for wait in 10:
			_hand(travel * share, 0.02, 0.2)
			_frame()
		var place := _place(gun.hand_magazine)
		check(place.origin.distance_to(axis * travel * share) < 0.001 and place.basis.is_equal_approx(Basis.IDENTITY), "the magazine is not on the axis with the hand at %.2f (%s)" % [share, place])
	var reserve: int = gun._reserve()
	check(gun._loaded() == 1, "rounds counted before it locked")
	# Past half: locked and reloaded at once, then home without a jump.
	_hand(travel * 0.48, 0.02, 0.2)
	_frame()
	check(gun.seated != null and gun.hand_magazine == null and gun.seated_rounds == 12 and gun._loaded() == 13, "past half it did not lock")
	check(gun._reserve() == reserve and gun.take_request() == 13, "the reload was not counted")
	if gun.seated == null: return
	check(_place(gun.seated).origin.length() > travel * 0.4, "it snapped home when it locked")
	_hand(travel)
	for frame in 8:
		_frame()
		check(gun.seated != null, "it came back out after locking")
	check(gun.seated.transform.is_equal_approx(Transform3D.IDENTITY), "the locked magazine is not home")
	_grip(false)
	_frame()
	check(gun.seated != null and gun.seated_rounds == 12 and gun.floor_magazines.size() <= 1, "letting go after the lock lost the magazine")

func _gives_up() -> void:
	var travel: float = gun.settings.mag_travel
	for share in [1.2, 0.95, 0.8, 0.6]:
		_hand(travel * share)
		_frame()
	check(gun.mag_sliding, "the magazine did not enter")
	var out := travel * 0.6
	while out < travel + 0.1:
		out += 0.004
		_hand(out)
		_frame()
	check(not gun.mag_sliding and gun.seated == null and gun.hand_magazine != null and gun.hand_rounds == 12, "it did not come back out with the hand")
	for frame in 10: _frame()
	check(gun.left_hand.global_transform.is_equal_approx(gun.left_hand.rest_global()), "the glove did not go back to the hand")
	# And in again.
	for share in [1.1, 0.9, 0.7, 0.52, 0.4]:
		_hand(travel * share)
		_frame()
	check(gun.seated != null and gun.seated_rounds == 12, "a second try did not load")

func _let_go_early() -> void:
	var travel: float = gun.settings.mag_travel
	for share in [1.2, 0.95, 0.8, 0.6]:
		_hand(travel * share)
		_frame()
	var floor: int = gun.floor_magazines.size()
	var reserve: int = gun._reserve()
	_grip(false)
	_frame()
	check(gun.seated == null and gun.hand_magazine == null and not gun.mag_sliding, "let go before half, it stayed")
	check(gun.floor_magazines.size() == floor + 1 and gun._reserve() == reserve + 12 and gun._loaded() == 1, "let go before half, it did not fall or lost its rounds")

func _fast_and_released() -> void:
	var travel: float = gun.settings.mag_travel
	# From outside to past half in one frame (a hard push at a low frame rate).
	_hand(travel * 1.1)
	_frame()
	_hand(travel * 0.3)
	_frame()
	check(gun.seated != null and _place(gun.seated).origin.length() > travel * 0.2, "a fast push did not load, or snapped")
	# The hand opens on the very frame it passes half.
	_draw(gun.main_side)
	for share in [1.2, 0.95, 0.8, 0.6]:
		_hand(travel * share)
		_frame()
	_hand(travel * 0.4)
	_grip(false)
	_frame()
	check(gun.seated != null and gun.seated_rounds == 12, "let go as it passed half, it did not load")
	for frame in 8: _frame()
	check(gun.seated != null and gun.seated.transform.is_equal_approx(Transform3D.IDENTITY), "let go as it passed half, it did not run home")

func _not_from_the_side() -> void:
	var travel: float = gun.settings.mag_travel
	var side := 0.3
	while side >= 0.0:
		_hand(travel * 0.2, side)
		_frame()
		side -= 0.01
	check(gun.seated == null and not gun.mag_sliding and gun.hand_magazine != null, "the magazine went in through the side of the grip")

func _ejected_while_running_home() -> void:
	var travel: float = gun.settings.mag_travel
	for share in [1.2, 0.9, 0.6, 0.45]:
		_hand(travel * share)
		_frame()
	check(gun.seated != null and gun.mag_home > 0.0, "not running home")
	gun._eject(now)
	for frame in 8: _frame()
	check(gun.seated == null and gun.mag_home == 0.0 and gun._loaded() == 1, "B while it runs home did not drop it")

## The rifles keep their own way: seated as soon as the hand reaches the well.
func _others_unchanged() -> void:
	gun.world_scale = 1.0
	(gun.get_parent() as XROrigin3D).world_scale = 1.0
	for side in ["left", "right"]: controllers[side].get_child(0).set_world_scale(1.0)
	for entry in [[1, false], [1, true], [9, false]]:
		VrGuns.very_easy = entry[1]
		_draw("right", entry[0])
		check(not gun.settings.has("mag_travel"), "%s slides too" % gun.settings.grips)
		_hand(0.0)
		_frame()
		check(gun.seated != null and gun.seated.transform.is_equal_approx(Transform3D.IDENTITY), "%s no longer seats its magazine" % gun.settings.grips)
	VrGuns.very_easy = false
