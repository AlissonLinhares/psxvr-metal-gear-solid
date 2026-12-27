extends SceneTree
## Recoil of the VR guns (vr_recoil.gd through vr_firearm.gd update): one hand kicks clearly, two
## hands barely, the gun comes back to the hand, automatic fire levels off but keeps throwing the
## muzzle about at its limit, the aim sent to the game follows the barrel, the gloves stay on the
## gun and the view never moves.

const Cleanup = preload("res://tests/vr_cleanup.gd")
const VrGuns = preload("res://vr_guns.gd")
const VrGrips = preload("res://vr_grips.gd")
const VrRecoil = preload("res://vr_recoil.gd")
const FRAME := 1.0 / 90.0
## Gun, VERY EASY model, magazine size (0 launcher), seconds between automatic shots (0 single).
const GUNS := [[0, false, 13, 0.0], [1, false, 26, 1.0 / 15.0], [1, true, 31, 1.0 / 15.0], [9, false, 6, 0.0],
	[3, false, 0, 0.0], [4, false, 0, 0.0], [11, false, 1, 0.1]]

var failures := 0
var checks := 0
var trackers := {}
var now := 10.0
var ammo := 0
var magazine := 0
var left_glove
var right_glove

func check(condition: bool, message: String) -> void:
	checks += 1
	if condition: return
	push_error(message)
	failures += 1

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	VrGrips.refresh()
	var origin := XROrigin3D.new()
	root.add_child(origin)
	var head := XRCamera3D.new()
	head.position = Vector3(0, 1.7, 0)
	var left := XRController3D.new()
	var right := XRController3D.new()
	for node in [head, left, right]: origin.add_child(node)
	for side in ["left", "right"]:
		var tracker := XRControllerTracker.new()
		tracker.type = XRServer.TRACKER_CONTROLLER
		tracker.name = side + "_recoil_test"
		tracker.set_pose(&"default", Transform3D.IDENTITY, Vector3.ZERO, Vector3.ZERO, XRPose.XR_TRACKING_CONFIDENCE_HIGH)
		XRServer.add_tracker(tracker)
		trackers[side] = tracker
	left.tracker = &"left_recoil_test"
	right.tracker = &"right_recoil_test"
	left_glove = load("res://vr_hand.gd").new()
	right_glove = load("res://vr_hand.gd").new()
	left_glove.load_hand("left", 1)
	right_glove.load_hand("right", 1)
	left.add_child(left_glove)
	right.add_child(right_glove)
	var gun = load("res://vr_firearm.gd").new()
	origin.add_child(gun)
	gun.setup(1, head, left, right, left_glove, right_glove, false)
	_table()
	_spring()
	for entry in GUNS:
		var one := _one_gun(gun, head, entry, false, 1.0)
		var two := _one_gun(gun, head, entry, true, 1.0)
		var name: String = one.name
		check(two.rise < one.rise * 0.3 and two.back < one.back * 0.3, "%s: two hands kick %.2f deg %.1f mm, one hand %.2f deg %.1f mm" % [name, two.rise, two.back * 1000.0, one.rise, one.back * 1000.0])
		check(two.held_rise < one.held_rise * 0.35, "%s: held fire climbs %.2f deg with two hands, %.2f with one" % [name, two.held_rise, one.held_rise])
		print("%s one hand %.2f deg %.1f mm, held %.2f deg | two hands %.2f deg %.1f mm, held %.2f deg" % [name, one.rise, one.back * 1000.0, one.held_rise, two.rise, two.back * 1000.0, two.held_rise])
	var small := _one_gun(gun, head, GUNS[0], false, 0.5)
	var full := _one_gun(gun, head, GUNS[0], false, 1.0)
	check(absf(small.back - full.back * 0.5) < 1e-3, "The push back is not scaled with the world (%.4f, %.4f)" % [small.back, full.back])
	_second_gun(gun)
	for side in trackers: XRServer.remove_tracker(trackers[side])
	VrGuns.very_easy = false
	origin.free()
	print("MGS_VR_RECOIL_TEST checks=%d failures=%d" % [checks, failures])
	Cleanup.release(self)
	quit(1 if failures else 0)

## Every gun with a VR model has a row, and no row goes wild.
func _table() -> void:
	for entry in GUNS:
		VrGuns.very_easy = entry[1]
		var key: String = VrGuns.config(entry[0]).get("grips", "")
		check(VrRecoil.GUNS.has(key), "%s has no recoil row" % key)
	for key in VrRecoil.GUNS:
		var row: Dictionary = VrRecoil.GUNS[key]
		check(row.rise * row.most <= 10.0 and row.back * row.most <= 0.06, "%s: recoil limit too strong" % key)
	var nikita: Dictionary = VrRecoil.GUNS["weapon/nikita"]
	check(nikita.rise <= 1.0 and nikita.back <= 0.005, "Nikita: more than a nudge")

func _spring() -> void:
	# No row (grenades, C4, anything unknown): nothing moves.
	var none := VrRecoil.new()
	none.setup("ordnance/c4")
	for frame in 20:
		none.shot(false)
		check(none.step(FRAME, false, 1.0) == Transform3D.IDENTITY, "A weapon without a recoil row kicked")
	# The same kick at any frame rate.
	var at: Array = []
	for rate in [72.0, 144.0]:
		var spring := VrRecoil.new()
		spring.setup("weapon/socom")
		spring.shot(false)
		spring.step(1.0 / rate, false, 1.0)
		for frame in int(rate / 12.0): spring.step(1.0 / rate, false, 1.0)
		at.append(spring.amount)
	check(absf(at[0] - at[1]) < 1e-3, "Recoil depends on the frame rate (%.4f, %.4f)" % at)
	# A new gun starts still.
	var spring := VrRecoil.new()
	spring.setup("weapon/socom")
	spring.shot(false)
	spring.setup("weapon/famas")
	check(spring.step(FRAME, false, 1.0) == Transform3D.IDENTITY and spring.step(FRAME, false, 1.0) == Transform3D.IDENTITY, "The old gun's kick went over to the new one")

func _press(side: String, grip: float, trigger: float) -> void:
	(trackers[side] as XRControllerTracker).set_input("grip", grip)
	(trackers[side] as XRControllerTracker).set_input("trigger", trigger)

func _frame(gun) -> void:
	now += FRAME
	gun.update(true, now, FRAME, false)

func _load(gun, id: int, size: int) -> void:
	gun.self_fed = id == VrGuns.M60
	gun.set_native(-1, 0, 0, 0)
	gun.awaiting = gun.KEEP
	gun.kept = {}
	ammo = 100
	magazine = size
	gun.set_native(id, size, size, ammo)

## The game reports a shot, as it does in play.
func _fire(gun, size: int) -> void:
	if gun.self_fed:
		gun._shot()
		return
	ammo -= 1
	if size > 0:
		magazine -= 1
	else:
		gun.chambered = true
	gun.set_native(gun.weapon, magazine, size, ammo)

## Degrees the barrel points left of where it rested.
func _side(rest: Transform3D, at: Transform3D) -> float:
	var forward := rest.basis.orthonormalized().inverse() * -at.basis.z.normalized()
	return rad_to_deg(atan2(-forward.x, -forward.z))

func _rise(rest: Transform3D, at: Transform3D) -> float:
	var forward := rest.basis.orthonormalized().inverse() * -at.basis.z.normalized()
	return rad_to_deg(atan2(forward.y, -forward.z))

## Within 0.02 degrees and 0.2 mm of where the hand holds it.
func _at_rest(rest: Transform3D, at: Transform3D) -> bool:
	return absf(_rise(rest, at)) < 0.02 and at.origin.distance_to(rest.origin) < 0.0002

func _one_gun(gun, head: XRCamera3D, entry: Array, both: bool, world_scale: float) -> Dictionary:
	var id: int = entry[0]
	var size: int = entry[2]
	VrGuns.very_easy = entry[1]
	gun.world_scale = world_scale
	_press("left", 0.0, 0.0)
	_press("right", 1.0, 0.0)
	gun.right.position = Vector3(0.2, 1.3, -0.3)
	gun.left.position = Vector3(-2, 0.5, 0)
	_load(gun, id, size)
	gun.recoil.random.seed = 1234
	_frame(gun)
	var key: String = gun.settings.grips
	var name := "%s %s" % [key.get_file(), "two hands" if both else "one hand"]
	if both:
		# The free hand really takes the gun: at the handguard, or cupping the pistol's grip.
		var target := _hold_spot(gun)
		gun.left.position += target - gun._left_palm()
		_press("left", 1.0, 0.0)
		for frame in 60: _frame(gun)
	check(gun._both_hands() == both, "%s: hands on the gun wrong" % name)
	_frame(gun)
	var rest: Transform3D = gun.gun.global_transform
	var view := head.global_transform
	var glove: Transform3D = rest.affine_inverse() * right_glove.global_transform
	var free: Transform3D = rest.affine_inverse() * left_glove.global_transform
	# One shot: up and back, smoothly, then home.
	_fire(gun, size)
	_frame(gun)
	check(gun.gun.global_transform.is_equal_approx(rest), "%s: the shot left a barrel already kicked" % name)
	var rise := 0.0
	var back := 0.0
	var aimed := 0.0
	var home := -1.0
	for frame in 45:
		_frame(gun)
		var at: Transform3D = gun.gun.global_transform
		rise = maxf(rise, _rise(rest, at))
		aimed = maxf(aimed, _rise(rest, gun.sight_line()))
		back = maxf(back, (at.origin - rest.origin).dot(rest.basis.z.normalized()))
		if home < 0.0 and frame > 6 and _rise(rest, at) < rise * 0.15: home = frame * FRAME
		check(at.basis.is_finite() and at.origin.distance_to(rest.origin) < 0.07, "%s: the gun left the hand" % name)
		check((at.affine_inverse() * right_glove.global_transform).is_equal_approx(glove), "%s: the gun hand came off the grip" % name)
		if both: check((at.affine_inverse() * left_glove.global_transform).is_equal_approx(free), "%s: the support hand came off" % name)
	var row: Dictionary = VrRecoil.GUNS[key]
	var share: float = VrRecoil.TWO_HANDS if both else 1.0
	check(absf(rise - row.rise * share) < 0.05 + row.rise * 0.05, "%s: one shot rises %.2f deg" % [name, rise])
	check(absf(back - row.back * share * world_scale) < 0.0005 + row.back * 0.05, "%s: one shot goes back %.1f mm" % [name, back * 1000.0])
	check(absf(aimed - rise) < 0.02, "%s: the aim (%.2f) does not follow the barrel (%.2f)" % [name, aimed, rise])
	check(home > 0.0 and home < 0.25, "%s: too long to come back (%.2f s)" % [name, home])
	check(_at_rest(rest, gun.gun.global_transform), "%s: not back at rest" % name)
	check(gun._both_hands() == both and head.global_transform == view, "%s: a hand let go, or the view moved" % name)
	# Fire held down (or the trigger hammered): it levels off, then comes home.
	var held := 0.0
	var late := 0.0
	var wander: float = float(row.get("wander", 0.0)) * share
	var late_rise: Array = []
	var late_side: Array = []
	var side_most := 0.0
	var due := 0.0
	var shots := 0
	var interval: float = entry[3] if entry[3] > 0.0 else 0.15
	var most := 40 if id == VrGuns.M60 else (maxi(size - 2, 1) if size > 0 else 1)
	while shots < most:
		due -= FRAME
		if due <= 0.0:
			due += interval
			_fire(gun, size)
			shots += 1
		_frame(gun)
		held = maxf(held, _rise(rest, gun.gun.global_transform))
		var now_at: Transform3D = gun.gun.global_transform
		side_most = maxf(side_most, absf(_side(rest, now_at)))
		if shots > most / 2:
			late = maxf(late, _rise(rest, now_at))
			late_rise.append(_rise(rest, now_at))
			late_side.append(_side(rest, now_at))
	for frame in 10:
		_frame(gun)
		held = maxf(held, _rise(rest, gun.gun.global_transform))
	check(held <= row.rise * row.most * share + wander * VrRecoil.WANDER_MOST + 0.05, "%s: held fire climbs to %.2f deg" % [name, held])
	check(side_most <= wander * VrRecoil.WANDER_MOST * VrRecoil.WANDER_SIDE + 0.01, "%s: held fire swings %.2f deg sideways" % [name, side_most])
	if wander > 0.0 and late_rise.size() > 10:
		# At the limit the muzzle keeps moving, up and down and to the sides.
		var rises := _spread(late_rise)
		var sides := _spread(late_side)
		check(rises > wander * 0.25 and sides > wander * 0.1, "%s: steady at the limit (%.2f deg up/down, %.2f deg sideways)" % [name, rises, sides])
		print("%s at the limit: %.2f deg up/down, %.2f deg sideways" % [name, rises, sides])
	elif wander == 0.0:
		check(side_most < 0.001, "%s: a gun without wander swings sideways" % name)
	if entry[3] > 0.0: check(held > rise - 0.01 and late <= held + 0.01, "%s: automatic fire does not build up and level off (%.2f, %.2f, %.2f)" % [name, rise, held, late])
	for frame in 60: _frame(gun)
	check(_at_rest(rest, gun.gun.global_transform), "%s: not back at rest after held fire" % name)
	_press("left", 0.0, 0.0)
	_frame(gun)
	return {"name": key.get_file(), "rise": rise, "back": back, "held_rise": held}

## Standard deviation.
func _spread(values: Array) -> float:
	var mean := 0.0
	for value in values: mean += float(value)
	mean /= values.size()
	var sum := 0.0
	for value in values: sum += (float(value) - mean) * (float(value) - mean)
	return sqrt(sum / values.size())

## Where the free hand holds this gun: the first spot around its region that claims the grab.
func _hold_spot(gun) -> Vector3:
	var name := "support" if gun.settings.get("two_handed", false) else "grip"
	var key: String = gun.settings.grips
	var at: Transform3D = gun.gun.global_transform
	for x in range(-6, 7):
		for y in range(-8, 5):
			for z in range(-24, 8):
				var spot: Vector3 = at * (Vector3(x, y, z) * 0.02)
				if VrGrips.has_colliders(key):
					if gun._region_at(spot) == name: return spot
				elif gun._near_support(spot): return spot
	check(false, "%s: no place for the free hand" % key)
	return at.origin

## Dual wield: a gun in each hand is always one-handed, and its own shot leaves before the kick.
func _second_gun(gun) -> void:
	VrGuns.very_easy = false
	gun.world_scale = 1.0
	gun.set_native(-1, 0, 0, 0)
	gun._drop_gun()
	gun.off_busy = true
	gun.self_fed = true
	gun.set_second(0, 60, 13)
	_press("left", 1.0, 0.0)
	_press("right", 1.0, 0.0)
	_frame(gun)
	var rest: Transform3D = gun.sight_line()
	_press("right", 1.0, 1.0)
	_frame(gun)
	check(gun.take_shots() == 1 and gun.sight_line().is_equal_approx(rest), "Second gun: its shot leaves along a kicked barrel")
	var rise := 0.0
	for frame in 20:
		_frame(gun)
		rise = maxf(rise, _rise(rest, gun.sight_line()))
	check(absf(rise - VrRecoil.GUNS["weapon/socom"].rise) < 0.3, "Second gun: not a one-handed kick (%.2f deg)" % rise)
