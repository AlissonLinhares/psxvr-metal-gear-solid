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
	print("PASS: vr_ordnance_test" if failures == 0 else "TEST failures=%d" % failures)
	quit(1 if failures > 0 else 0)
