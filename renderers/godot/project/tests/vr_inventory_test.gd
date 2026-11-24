extends SceneTree
## VR body inventory (vr_inventory.gd): grabbing/choking/throwing, holster priority over the
## backpack, backpack entries for the hand that holds the backpack, model fitting.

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
	var head := XRCamera3D.new()
	head.position = Vector3(0, 1.7, 0)
	var left := XRController3D.new()
	var right := XRController3D.new()
	for node in [head, left, right]: origin.add_child(node)
	var inventory = load("res://vr_inventory.gd").new()
	origin.add_child(inventory)
	inventory.setup(1 << 16, null, null, ImageTexture.create_from_image(Image.create(8, 8, false, Image.FORMAT_RGBA8)), head, left, right)
	# Shaking a held guard: 3-4 swings must give about ten Square presses.
	var hand: Dictionary = inventory.hands.right
	hand.state = "grab"
	hand.grab_since = 0.0
	hand.velocity = Vector3.ZERO
	var presses := 0
	var last := 0
	var now := 0.2
	for frame in 180:
		now += 1.0 / 90.0
		# Four swings in 0.66 s, then hold still while the queued taps play out.
		hand.velocity = Vector3(1.8 if int(frame / 12) % 2 == 0 else -1.8, 0, 0) if frame < 60 else Vector3.ZERO
		var square: int = inventory._update_grab("right", hand, now) & (1 << 7)
		if square and not last: presses += 1
		last = square
	check(presses >= 9, "Four swings gave only %d Square presses" % presses)
	hand.swing_at = now - 0.1
	check(inventory._end_grab("right", hand, now) == (1 << 20), "Letting go right after a swing did not throw")
	hand.state = "grab"
	hand.swing_at = now - 2.0
	check(inventory._end_grab("right", hand, now) == 0, "Letting go without a swing threw")
	# A hand at the right hip takes the holstered weapon, never the backpack.
	inventory.holster[1] = 1
	var hip: Vector3 = inventory._hip(1)
	inventory._grab("right", hip, "", now)
	check(inventory.hands.right.state == "object" and inventory.hands.right.id == 1, "Hip holster lost to the backpack")
	inventory.hands.right.state = "empty"
	# Backpack in the right hand: a weapon picked with the left goes to the right holster.
	inventory.holster[1] = -1
	inventory.hands.right.state = "backpack"
	var slot: Dictionary = inventory.backpack_slots[0]
	slot.entry = {"side": 1, "id": 0, "quantity": 12}
	(slot.node as Node3D).visible = true
	inventory._grab("left", inventory._local_of(slot.node), "right", now)
	check(inventory.holster[1] == 0, "Weapon picked with the backpack hand's other hand was lost")
	# Fitting uses the whole node chain (scaled sub-nodes count).
	var view := Node3D.new()
	var inner := Node3D.new()
	inner.scale = Vector3.ONE * 0.01
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(10, 10, 80)
	mesh.mesh = box
	inner.add_child(mesh)
	view.add_child(inner)
	inventory._fit(view, 0.1)
	check(absf(view.scale.x - 0.125) < 0.001, "Scaled model fitted to the wrong size: %f" % view.scale.x)
	view.free()
	origin.free()
	print("MGS_VR_INVENTORY_TEST failures=%d" % failures)
	quit(1 if failures else 0)
