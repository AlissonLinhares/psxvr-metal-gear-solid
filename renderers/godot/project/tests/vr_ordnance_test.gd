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
	check(ord.filter(0, 0.0) & SQUARE != 0, "Grenade with the pin out not readied")
	# Opening the hand: the spoon flies off and the grenade is thrown.
	ord.held = false
	ord._release_spoon()
	check(ord.state == "thrown" and ord.model == null and ord.flying.size() == 1, "Releasing the spoon did not throw")
	check(ord.filter(SQUARE, 0.0) == SQUARE, "Bits changed while nothing is held")

	# C4: Square pulse when set, Circle only after the cover is open.
	ord.update(false, 6, true, 0.0, 0.016)
	ord._build()
	ord.held = true
	ord.square_until = 1.0
	check(ord.filter(0, 0.5) & SQUARE != 0, "C4 set pulse missing")
	check(ord.filter(0, 1.5) & (SQUARE | CIRCLE) == 0, "C4 pulse did not end")
	check(not ord.remote_cover_open, "Remote cover should start closed")
	ord._clear()
	print("PASS: vr_ordnance_test" if failures == 0 else "TEST failures=%d" % failures)
	quit(1 if failures > 0 else 0)
