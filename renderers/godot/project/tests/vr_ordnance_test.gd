extends SceneTree
## VR grenades / C4 / claymore (vr_ordnance.gd): models load with their parts, a grenade only
## readies (Square) once its pin is out, opening the hand throws, C4 needs the cover flipped.

const VrOrdnance = preload("res://vr_ordnance.gd")
const SQUARE := 1 << 7
const CIRCLE := 1 << 5

var failures := 0

func check(condition: bool, message: String) -> void:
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
	var ord = VrOrdnance.new()
	origin.add_child(ord)
	ord.setup(1, left, right)
	for id in [2, 7, 8, 6, 5]:
		ord.update(false, id, true, 0.0, 0.016)
		ord._build()
		check(ord.model != null, "Ordnance %d model did not load" % id)
		var kind: String = VrOrdnance.MODELS[id].kind
		if kind == VrOrdnance.GRENADE:
			for name in ["Body", "Spoon", "Pin", "RingGrab"]: check(ord.parts.has(name), "Grenade %d missing %s" % [id, name])
		elif kind == VrOrdnance.C4:
			check(ord.remote != null and ord.parts.has("RemoteButton") and ord.parts.has("RemoteCover"), "C4 remote missing")
		else:
			check(ord.parts.has("LegLeft") and ord.parts.has("LegRight"), "Claymore legs missing")

	# Grenade: held with the pin in, Square is withheld even if the hand pulls the trigger.
	ord.update(false, 2, true, 0.0, 0.016)
	ord._build()
	ord.held = true
	check(ord.filter(SQUARE, 0.0) & SQUARE == 0, "Grenade readied with the pin still in")
	ord.state = "armed"
	ord.armed_at = 10.0
	check(ord.filter(0, 10.0) & SQUARE != 0, "Grenade with the pin out not readied")
	check(ord.keeps_weapon(), "An armed grenade must keep the weapon drawn")
	# Aimed arc: native units, released from the grenade, along the controller with some lift.
	ord._aim_lob()
	check(ord.lob_active(), "Armed grenade has no arc")
	check(is_equal_approx(ord.lob_step.length(), VrOrdnance.THROW_SPEED) and ord.lob_step.y > 0.0, "Arc velocity wrong: %s" % ord.lob_step)
	# Range by aim: near throws keep the base speed, aiming higher reaches 4x the base's
	# longest throw, never past what MgsVrLob accepts.
	var level: Vector3 = VrOrdnance.aimed_step(Vector3(0, 0, 1))
	check(is_equal_approx(level.length(), VrOrdnance.THROW_SPEED), "Near throw changed: %s" % level)
	var far: Vector3 = VrOrdnance.aimed_step(Vector3(0, 1, 1).normalized())
	check(absf(2.0 * far.z * far.y / VrOrdnance.GRAVITY - 4.0 * VrOrdnance.THROW_SPEED * VrOrdnance.THROW_SPEED / VrOrdnance.GRAVITY) < 50.0, "Longest throw is not 4x: %s" % far)
	var previous := 0.0
	for degrees in range(0, 80, 5):
		var step: Vector3 = VrOrdnance.aimed_step(Vector3(0, sin(deg_to_rad(degrees)), cos(deg_to_rad(degrees))))
		var reach := 2.0 * step.z * step.y / VrOrdnance.GRAVITY
		check(reach >= previous - 1.0, "Range does not grow as the aim rises (%d deg)" % degrees)
		check(maxf(absf(step.y), absf(step.z)) <= VrOrdnance.THROW_STEP_LIMIT + 0.01, "Step past the game's limit")
		previous = reach
	check(VrOrdnance.is_grenade(2) and VrOrdnance.is_grenade(8) and not VrOrdnance.is_grenade(6), "is_grenade wrong")
	# The arc follows bullet/tenage.c: +step per frame, then 16 less upwards.
	var arc := VrOrdnance.arc_points(Vector3(0, 1000, 0), Vector3(0, 100, 150), 3)
	check(arc.size() == 4 and arc[1] == Vector3(0, 1100, 150) and arc[2] == Vector3(0, 1184, 300) and arc[3] == Vector3(0, 1252, 450), "Arc steps differ from the game: %s" % arc)
	# The dotted arc ends on the native hit, with the landing ring.
	ord.set_landing(20 | (1 << 16), ord.lob_from + Vector3(ord.lob_step.x, 0, ord.lob_step.z) * 20.0 + Vector3(0, ord.lob_step.y * 20.0 - 16.0 * 190.0, 0))
	ord._draw_arc(10.5)
	check(ord.arc_dots.visible and ord.arc_dots.multimesh.visible_instance_count > 5 and ord.arc_ring.visible, "Dotted arc / landing ring not shown")
	# Opening the hand: the spoon flies off and the grenade is thrown, Square held a moment
	# longer so the game sees the throw readied, then released.
	ord.held = false
	ord._throw(10.05)
	check(ord.state == "thrown" and ord.model == null and ord.flying.size() == 1, "Releasing the spoon did not throw")
	check(ord.take_thrown() and not ord.take_thrown(), "The throw must ask once for the hand to be emptied")
	check(ord.filter(0, 10.1) & SQUARE != 0, "Quick throw released Square before the game saw it")
	check(ord.filter(SQUARE, 10.5) & SQUARE == SQUARE and ord.filter(0, 10.5) & SQUARE == 0, "Bits changed while nothing is held")
	check(ord.lob_active() and not ord.arc_dots.visible, "Thrown arc must stay frozen for the game, dots hidden")
	# Once the throw is over the weapon may be put away.
	ord.update(false, 2, true, 10.05 + VrOrdnance.THROW_HOLD + 0.1, 0.016)
	check(ord.state == "safe" and not ord.lob_active(), "Throw did not end")

	# Time bomb (an item): aimed while held, the trigger's throw freezes the arc for the game
	# until Snake's throw has let go of it, then it ends. No hand: no arc.
	ord.aim_item(null, Vector3.ZERO, 30.0)
	check(not ord.lob_active(), "Arc without a held time bomb")
	ord.item_state = "aiming"
	ord.item_from = Vector3(1, 2, 3)
	ord.item_step = VrOrdnance.aimed_step(Vector3(0, 0.5, 1).normalized())
	ord.throw_item(30.0)
	ord.update(false, -1, true, 30.1, 0.016)
	ord.aim_item(null, Vector3.ZERO, 30.1)
	check(ord.lob_active() and ord.lob_from == Vector3(1, 2, 3) and ord.lob_step == ord.item_step, "Thrown time bomb arc not frozen")
	ord.aim_item(null, Vector3.ZERO, 30.0 + VrOrdnance.ITEM_THROW_HOLD + 0.1)
	check(not ord.lob_active(), "Time bomb throw did not end")

	# C4: Square pulse when set, Circle only after the cover is open.
	ord.update(false, 6, true, 0.0, 0.016)
	ord._build()
	ord.held = true
	ord.square_until = 1.0
	check(ord.filter(0, 0.5) & SQUARE != 0, "C4 set pulse missing")
	check(ord.filter(0, 1.5) & (SQUARE | CIRCLE) == 0, "C4 pulse did not end")
	check(not ord.remote_cover_open, "Remote cover should start closed")
	# The last C4 set: the game drops the weapon, the remote stays and still fires (Circle).
	ord.square_until = 20.0
	ord.update(false, -1, true, 20.1, 0.016)
	check(ord.remote_only and ord.remote != null and ord.model == null, "The remote went away with the last C4")
	ord.update(false, -1, true, 25.0, 0.016)
	check(ord.remote_only and ord.remote != null, "The remote did not stay after a few seconds")
	check(ord.claims(ord.off_side()) == ord.remote.visible, "The remote hand is not claimed")
	ord.circle_until = 25.1
	check(ord.filter(0, 25.05) & CIRCLE != 0, "The kept remote does not fire")
	ord.remote_cover_open = true
	ord.update(false, -1, true, 26.0, 0.016)
	check(not ord.remote_only and ord.remote == null, "The remote stayed after firing")
	ord._clear()
	ord.queue_free()
	_last_charges(origin, left, right)
	print("PASS: vr_ordnance_test" if failures == 0 else "TEST failures=%d" % failures)
	quit(1 if failures > 0 else 0)

## Regression (Alisson 2026-12-24: "the last C4 did not go off, and the C4 stayed in my hand as one
## model with its remote"): the real inventory and ordnance run frame by frame against an emulated
## game, as vr_rig.gd runs them. The remote kept after the last charge went away at once when it
## had already fired earlier ones, which the checks above (a remote never fired) did not see.
const WEAPON := 1
const SOCOM := 0
const CLAYMORE_ID := 5
const C4_ID := 6

class Snapshot extends Node:
	var current: Dictionary = {}
	func get_snapshot() -> Dictionary:
		return current.duplicate(true)

var trackers := {}
var inventory: Node3D
var ordnance: Node3D
var actions: Snapshot
var clock := 100.0
## The emulated game: the drawn weapon, what is owned (id: quantity, -1 none), charges on the walls.
var game := {}

func _press(side: String, trigger: float, grip := 1.0) -> void:
	(trackers[side] as XRControllerTracker).set_input("grip", grip)
	(trackers[side] as XRControllerTracker).set_input("trigger", trigger)

func _frames(count: int) -> void:
	for frame in count:
		clock += 1.0 / 72.0
		var entries: Array = []
		for id in game.owned:
			if game.owned[id] >= 0: entries.append({"side": WEAPON, "id": id, "quantity": game.owned[id], "flags": 1})
		entries.append({"side": 0, "id": 13, "quantity": 1, "flags": 1})
		actions.current = {"epoch": game.epoch, "entries": entries}
		inventory.native_weapon = game.weapon
		var side: String = inventory.native_hand()
		if not side.is_empty(): ordnance.set_main(side)
		var bits: int = inventory.update(true, clock, 1.0 / 72.0, ordnance.claims)
		side = inventory.native_hand()
		if not side.is_empty(): ordnance.set_main(side)
		if ordnance.has_method("set_epoch"): ordnance.set_epoch(game.epoch)
		ordnance.update(inventory.holding_weapon(), game.weapon, inventory.hand_empty(ordnance.off_side()), clock, 1.0 / 72.0, true)
		bits = ordnance.filter(bits, clock)
		var wanted := int(inventory.take_requests().weapon)
		if wanted == -1 or game.owned.get(wanted, -1) >= 0: game.weapon = wanted
		# sna_init.c: a charge used up is no longer owned nor drawn from the next frame on.
		if game.weapon in [C4_ID, CLAYMORE_ID] and game.owned[game.weapon] == 0:
			game.owned[game.weapon] = -1
			game.weapon = -1
		var pressed: int = bits & ~int(game.bits)
		game.bits = bits
		if pressed & SQUARE and game.weapon in [C4_ID, CLAYMORE_ID]:
			game.owned[game.weapon] -= 1
			if game.weapon == C4_ID: game.placed += 1
		if pressed & CIRCLE: game.placed = 0

func _pull(side: String) -> void:
	_press(side, 1.0)
	_frames(4)
	_press(side, 0.0)
	_frames(60)

func _new_game(charges: int) -> void:
	for side in trackers: _press(side, 0.0, 0.0)
	game = {"weapon": -1, "owned": {SOCOM: 20, C4_ID: -1, CLAYMORE_ID: -1}, "placed": 0, "bits": 0, "epoch": int(game.get("epoch", 0)) + 1}
	_frames(3)
	inventory.holster = [{}, {}]
	inventory.loose.clear()
	game.owned[C4_ID] = charges
	_frames(3)

func _hold(side: String, id: int) -> void:
	_press(side, 0.0)
	_frames(1)
	inventory._hold(side, WEAPON, id, "backpack")
	_frames(5)

func _let_go(side: String) -> void:
	_press(side, 0.0, 0.0)
	_frames(5)

func _last_charges(origin: XROrigin3D, left: XRController3D, right: XRController3D) -> void:
	var head := XRCamera3D.new()
	head.position = Vector3(0, 1.7, 0)
	origin.add_child(head)
	for side in ["left", "right"]:
		var tracker := XRControllerTracker.new()
		tracker.type = XRServer.TRACKER_CONTROLLER
		tracker.name = side + "_ordnance_test"
		tracker.set_pose(&"default", Transform3D(Basis.IDENTITY, Vector3(-0.3 if side == "left" else 0.3, 1.3, -0.5)), Vector3.ZERO, Vector3.ZERO, XRPose.XR_TRACKING_CONFIDENCE_HIGH)
		XRServer.add_tracker(tracker)
		trackers[side] = tracker
	left.tracker = &"left_ordnance_test"
	right.tracker = &"right_ordnance_test"
	actions = Snapshot.new()
	root.add_child(actions)
	inventory = load("res://vr_inventory.gd").new()
	origin.add_child(inventory)
	inventory.setup(1 << 16, null, actions, ImageTexture.create_from_image(Image.create(8, 8, false, Image.FORMAT_RGBA8)), head, left, right)
	ordnance = VrOrdnance.new()
	origin.add_child(ordnance)
	ordnance.setup(1, left, right)
	inventory.keep_weapon = ordnance.keeps_weapon

	for hand in ["right", "left"]:
		var free := "left" if hand == "right" else "right"
		for fire_each in [true, false]:
			var label := "%s hand, %s" % [hand, "each charge fired" if fire_each else "all fired at the end"]
			_new_game(3)
			_hold(hand, C4_ID)
			check(game.weapon == C4_ID and ordnance.model != null and ordnance.remote.visible, "%s: C4 and remote not in the hands" % label)
			for charge in 3:
				_pull(hand)
				check(game.placed == (1 if fire_each else charge + 1), "%s: charge %d was not set" % [label, charge + 1])
				if charge == 2:
					check(ordnance.remote != null and ordnance.remote.visible, "%s: the remote went away with the last C4" % label)
					check(inventory.hands[hand].state == "empty" and inventory.hand_views[hand] == null, "%s: the used-up C4 stayed in the hand, remote and all" % label)
				if fire_each or charge == 2:
					_pull(free)
					check(game.placed == 0, "%s: charge %d did not go off" % [label, charge + 1])
			check(ordnance.remote == null, "%s: the remote stayed after the last charge went off" % label)
			_let_go(hand)
			check(inventory.holster == [{}, {}] and inventory.loose.copies.is_empty(), "%s: opening the hand dropped a C4 that is no longer there" % label)

	# A weapon drawn before the last charge is fired: the remote waits and comes back.
	_new_game(1)
	_hold("right", C4_ID)
	_pull("right")
	_let_go("right")
	_hold("right", SOCOM)
	check(game.weapon == SOCOM and ordnance.remote == null, "The remote stayed out beside a drawn gun")
	_pull("left")
	check(game.placed == 1, "The remote fired while it was put aside")
	_let_go("right")
	check(ordnance.remote != null and ordnance.remote.visible, "The remote did not come back once the gun was put away")
	_pull("left")
	check(game.placed == 0 and ordnance.remote == null, "The last C4 did not go off after a gun was drawn")

	# The last charge set with a gun in the other hand.
	_new_game(1)
	_hold("left", SOCOM)
	_hold("right", C4_ID)
	_pull("right")
	check(game.placed == 1 and inventory.hands.right.state == "empty" and game.weapon == SOCOM, "Beside a gun: the hand kept the used-up C4")
	_let_go("right")
	_let_go("left")
	check(ordnance.remote != null and ordnance.remote.visible, "Beside a gun: no remote after the gun was put away")
	_pull(ordnance.off_side())
	check(game.placed == 0, "Beside a gun: the last C4 did not go off")

	# A stage load takes the charges: no remote comes back, in the hand or put aside.
	for drawn in [false, true]:
		_new_game(1)
		_hold("right", C4_ID)
		_pull("right")
		_let_go("right")
		if drawn: _hold("right", SOCOM)
		game.epoch += 1
		game.placed = 0
		_frames(2)
		_let_go("right")
		check(ordnance.remote == null and not ordnance.remote_only, "The remote outlived its stage (gun drawn: %s)" % drawn)

	# New charges found while the remote is out: they come with their own.
	_new_game(1)
	_hold("right", C4_ID)
	_pull("right")
	_let_go("right")
	game.owned[C4_ID] = 2
	_hold("right", C4_ID)
	check(ordnance.model != null and ordnance.remote != null and ordnance.remote.visible and not ordnance.remote_only, "New C4 did not come with its remote")
	_pull("left")
	check(game.placed == 0, "The new C4's remote did not fire the earlier charge")

	# The last claymore leaves the hand empty too, and no remote appears.
	_new_game(-1)
	game.owned[CLAYMORE_ID] = 1
	_frames(2)
	_hold("right", CLAYMORE_ID)
	_pull("right")
	check(inventory.hands.right.state == "empty" and inventory.hand_views.right == null and ordnance.remote == null, "The last claymore stayed in the hand")
	for side in trackers: XRServer.remove_tracker(trackers[side])
