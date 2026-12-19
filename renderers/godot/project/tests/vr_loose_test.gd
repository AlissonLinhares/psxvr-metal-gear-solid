extends SceneTree
## Loose copies (vr_loose.gd, vr_inventory.gd _drop_loose / _take_loose). Alisson 2026-12-19:
## "let the player throw or drop items; the item still goes to the holster when let go, and
## only leaves the floor when I take it from the backpack or the holster". Let go in the air,
## an object is put away as before and a copy flies on from the hand, falls and lies on the
## floor; gripping the copy takes the object back; taking it from its slot makes the copy go.

const VrGrips = preload("res://vr_grips.gd")
const VrLoose = preload("res://vr_loose.gd")

var failures := 0

func check(condition: bool, message: String) -> void:
	if condition: return
	push_error(message)
	failures += 1

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	VrGrips.refresh()
	VrGrips._zones = {}
	VrGrips._hand_collider = {}
	_physics()
	_inventory()
	print("PASS: vr_loose_test" if failures == 0 else "TEST failures=%d" % failures)
	quit(1 if failures > 0 else 0)

## A copy thrown up and forward falls, bounces, settles on the floor and is reachable there.
func _physics() -> void:
	var world := Node3D.new()
	root.add_child(world)
	var loose = VrLoose.new()
	root.add_child(loose)
	var view := _box_view(Vector3(0.1, 0.04, 0.2))
	loose.drop(0, 5, view, Transform3D(Basis(Vector3.RIGHT, 0.7), Vector3(0, 1.2, 0)), Vector3(0, 2.0, -3.0), Vector3(4, 0, 2), Vector3.ZERO, Vector3.UP, world)
	check(loose.has(0, 5) and view.get_parent() == world, "The copy is not in the world")
	var highest := 0.0
	for frame in 90 * 6:
		loose.update(1.0 / 90.0, 1.0)
		highest = maxf(highest, view.global_position.y)
	var copy: Dictionary = loose.copies[0]
	check(highest > 1.3, "The throw did not go up (%.2f m)" % highest)
	check(view.global_position.z < -1.0, "The throw did not go forward (%.2f m)" % view.global_position.z)
	check(bool(copy.resting), "The copy never came to rest")
	var bottom: float = VrLoose._bottom(copy.box, view.global_transform, Vector3.ZERO, Vector3.UP)
	check(absf(bottom) < 0.002, "The copy does not lie on the floor (bottom at %.3f m)" % bottom)
	var top: float = -VrLoose._bottom(copy.box, view.global_transform, Vector3.ZERO, Vector3.DOWN)
	check(absf(top - 0.04) < 0.003, "The copy does not lie on its widest side (%.3f m high)" % top)
	check(loose.reached(view.global_position + Vector3(0, 0.08, 0), 1.0) == {"side": 0, "id": 5}, "The hand above the copy does not reach it")
	check(loose.reached(view.global_position + Vector3(0, 0.5, 0), 1.0).is_empty(), "The copy is reached from half a metre")
	# A huge tracking glitch speed is capped.
	var fast := _box_view(Vector3(0.05, 0.05, 0.05))
	loose.drop(1, 2, fast, Transform3D(Basis.IDENTITY, Vector3(0, 1, 0)), Vector3(0, 0, -500), Vector3.ZERO, Vector3.ZERO, Vector3.UP, world)
	check((loose.copies[1].velocity as Vector3).length() <= VrLoose.MAX_SPEED + 1e-3, "A glitch speed was not capped")
	# Dropping the same object again replaces its copy.
	loose.drop(1, 2, _box_view(Vector3(0.05, 0.05, 0.05)), Transform3D.IDENTITY, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.UP, world)
	check(loose.copies.size() == 2, "A second drop of the same object kept two copies")
	# Used-up objects go; a new stage clears everything.
	loose.prune(func(side: int, id: int) -> bool: return side == 0, "stage_a")
	check(loose.has(0, 5) and not loose.has(1, 2), "Pruning did not drop the used-up object only")
	loose.prune(func(_side: int, _id: int) -> bool: return true, "stage_b")
	check(loose.copies.is_empty(), "A new stage kept the copies")
	loose.free()
	world.free()

## The inventory: let go in the air, put away as before plus a copy; the copy caught brings
## the object back into the hand; taken from its slot, the copy goes.
func _inventory() -> void:
	var origin := XROrigin3D.new()
	root.add_child(origin)
	var world := Node3D.new()
	root.add_child(world)
	var head := XRCamera3D.new()
	head.position = Vector3(0, 1.7, 0)
	var left := XRController3D.new()
	var right := XRController3D.new()
	for node in [head, left, right]: origin.add_child(node)
	var inventory = load("res://vr_inventory.gd").new()
	origin.add_child(inventory)
	inventory.setup(1 << 16, world, null, ImageTexture.create_from_image(Image.create(8, 8, false, Image.FORMAT_RGBA8)), head, left, right)
	inventory._update_body(1.0 / 90.0)
	var ITEM: int = inventory.ITEM
	var id := 13
	# Held in the right hand, thrown forward from in front of the chest.
	right.position = Vector3(0.1, 1.3, -0.5)
	inventory._hold("right", ITEM, id, "backpack")
	inventory._place_hand_view("right")
	var hand: Dictionary = inventory.hands.right
	hand["throw_velocity"] = Vector3(0, 1.5, -2.5)
	hand["throw_spin"] = Vector3(0, 3, 0)
	inventory._release("right", inventory._hand_position("right"))
	check(hand.state == "empty", "Letting go did not empty the hand")
	check(inventory._slot_of(ITEM, id) >= 0, "Let go in the air, the item did not go to a free slot")
	check(inventory.loose.has(ITEM, id), "Let go in the air, no copy was thrown")
	var copy: Node3D = inventory.loose.copies[0].node
	check(copy.get_parent() == world, "The copy is not in the world")
	for frame in 90 * 5: inventory.loose.update(1.0 / 90.0, 1.0)
	check(copy.global_position.z < -0.8 and copy.global_position.y < 0.3, "The copy did not fly on and fall (%s)" % str(copy.global_position))
	# Picked up from the floor with the left hand: back in the hand, the copy gone.
	left.position = origin.to_local(copy.global_position) - inventory.palms.left
	check(inventory._take_loose("left", inventory._hand_position("left")), "The hand at the copy does not take it")
	check(not inventory.loose.has(ITEM, id), "Picking the copy up did not remove it")
	check(inventory.hands.left.state == "object" and int(inventory.hands.left.id) == id, "The copy did not come back into the hand")
	check(inventory.hands.left.source == "hip", "Taken from the floor, the item does not belong to its slot any more")
	# Let go at a body place (behind the head: back into the backpack): no copy.
	left.position = Vector3(0, 1.75, 0.25)
	inventory._release("left", inventory._hand_position("left"))
	check(not inventory.loose.has(ITEM, id), "Put away at the body, a copy was thrown")
	# Thrown again, then taken from its slot (or the backpack): the copy goes.
	right.position = Vector3(0.1, 1.3, -0.5)
	inventory._hold("right", ITEM, id, "backpack")
	inventory._place_hand_view("right")
	inventory._release("right", inventory._hand_position("right"))
	check(inventory.loose.has(ITEM, id), "The second throw left no copy")
	inventory._hold("left", ITEM, id, "hip")
	check(not inventory.loose.has(ITEM, id), "Taken from the slot, the copy stayed")
	# Put away without a hand (a thrown grenade, a limit): no copy.
	inventory._release("left", Vector3(INF, INF, INF))
	check(not inventory.loose.has(ITEM, id), "A put-away without a hand threw a copy")
	# A grenade: with the pin in it is let go like anything else (a copy falls); with the pin
	# out (vr_ordnance.gd keeps the weapon) opening the hand throws it: no slot, no copy.
	var WEAPON: int = inventory.WEAPON
	var grenade := 2
	var pin_out := [false]
	inventory.keep_weapon = func() -> bool: return pin_out[0]
	right.position = Vector3(0.1, 1.3, -0.5)
	inventory._hold("right", WEAPON, grenade, "backpack")
	inventory._place_hand_view("right")
	inventory._release("right", inventory._hand_position("right"))
	check(inventory.loose.has(WEAPON, grenade), "A grenade with its pin in left no copy")
	inventory._hold("right", WEAPON, grenade, "hip")
	inventory._place_hand_view("right")
	inventory._unstow(WEAPON, grenade)
	pin_out[0] = true
	inventory._release("right", inventory._hand_position("right"))
	check(inventory.hands.right.state == "empty", "Throwing the grenade did not empty the hand")
	check(not inventory.loose.has(WEAPON, grenade), "A grenade with its pin out fell to the floor instead of being thrown")
	check(inventory._slot_of(WEAPON, grenade) < 0, "A grenade with its pin out went into a slot")
	inventory.free()
	origin.free()
	world.free()

func _box_view(size: Vector3) -> Node3D:
	var view := Node3D.new()
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	view.add_child(mesh)
	return view
