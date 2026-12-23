extends SceneTree
## Snake's VR body inside the rig (vr_rig.gd), without a headset: the launcher's switch, the floor
## for every stance and height adjustment, when it is hidden, the jeep and the cardboard box, the
## worn vest, and the option off: same gloves, no body, nothing of it called.

const VrRig = preload("res://vr_rig.gd")
const VrBody = preload("res://vr_body.gd")
const VrHand = preload("res://vr_hand.gd")
const VrInventory = preload("res://vr_inventory.gd")
const VrWatch = preload("res://vr_watch.gd")
const STEP := 1.0 / 90.0

var failures := 0
## Tests that ran to their last line: a script error ends one early without a failure.
var finished := 0

func check(condition: bool, message: String) -> void:
	if condition: return
	push_error(message)
	failures += 1

## The parts of the rig that the body reads, as initialize() builds them.
func build() -> VrRig:
	var rig := VrRig.new()
	root.add_child(rig)
	rig.set_process(false)
	rig.add_child(rig.origin)
	rig.origin.add_child(rig.head)
	rig.origin.add_child(rig.left)
	rig.origin.add_child(rig.right)
	rig.left_hand = VrHand.new()
	rig.right_hand = VrHand.new()
	for pair in [[rig.left, rig.left_hand, "left"], [rig.right, rig.right_hand, "right"]]:
		check((pair[1] as VrHand).load_hand(pair[2], VrRig.VR_LAYER).is_empty(), "%s glove did not load" % pair[2])
		pair[0].add_child(pair[1])
	rig.inventory = VrInventory.new()
	rig.inventory.head = rig.head
	rig.origin.add_child(rig.inventory)
	rig.build_body()
	rig.watch = VrWatch.new()
	check(rig.watch.setup(VrRig.VR_LAYER, rig.left_hand, rig.head).is_empty(), "The watch was not built")
	return rig

func pose(rig: VrRig, eyes: float, scale: float) -> void:
	rig.origin.world_scale = scale
	rig.head.transform = Transform3D(Basis.IDENTITY, Vector3(0, eyes, 0) * scale)
	for pair in [[rig.left, rig.left_hand, -1.0], [rig.right, rig.right_hand, 1.0]]:
		(pair[0] as Node3D).transform = Transform3D(Basis.IDENTITY, Vector3(0.2 * float(pair[2]), eyes - 0.45, -0.40) * scale)
		(pair[1] as VrHand).set_world_scale(scale)

func run(rig: VrRig, shown := true, frames := 60) -> void:
	for i in frames: rig._update_body(shown, STEP)

## The corners of the left sleeve's skinned triangles (global), as the headset sees them.
func sleeve(body: VrBody) -> Array:
	var points: Array = []
	for mesh in body.meshes:
		var view := mesh as MeshInstance3D
		var arrays := view.mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var skin: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var per := skin.size() / vertices.size()
		var binds := {}
		for i in view.skin.get_bind_count():
			var bone := view.skin.get_bind_bone(i)
			if bone < 0: bone = body.skeleton.find_bone(view.skin.get_bind_name(i))
			binds[i] = [bone, body.skeleton.global_transform * body.skeleton.get_bone_global_pose(bone) * view.skin.get_bind_pose(i)]
		var skinned := PackedVector3Array()
		var near := {}
		for v in vertices.size():
			var at := Vector3.ZERO
			for k in per:
				var weight := weights[v * per + k]
				if weight <= 0.0: continue
				var bind: Array = binds[skin[v * per + k]]
				if bind[0] == body.index["foreL"]: near[v] = true
				at += (bind[1] as Transform3D) * vertices[v] * weight
			skinned.append(at)
		var corners: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for c in corners.size():
			var first := c - c % 3
			if near.has(corners[first]) and near.has(corners[first + 1]) and near.has(corners[first + 2]): points.append(skinned[corners[c]])
	return points

## A slice across the arm, `x` along the watch: every 15 degrees round the arm's middle (0 = the case),
## how far the triangles reach. outer: their outside, else their inside. `triangles`: global corners.
func slice(triangles: Array, into: Transform3D, x: float, outer: bool) -> Dictionary:
	var reach := {}
	for i in range(0, triangles.size(), 3):
		var ends: Array[Vector3] = []
		for k in 3:
			var a: Vector3 = into * (triangles[i + k] as Vector3)
			var b: Vector3 = into * (triangles[i + (k + 1) % 3] as Vector3)
			if (a.x - x) * (b.x - x) < 0.0: ends.append(a.lerp(b, (x - a.x) / (b.x - a.x)))
		if ends.size() < 2: continue
		for part in 11:
			var at := ends[0].lerp(ends[1], part / 10.0) + Vector3(0, 0.033, 0)
			var angle := posmod(roundi(rad_to_deg(atan2(at.z, at.y)) / 15.0) * 15, 360)
			var far := Vector2(at.y, at.z).length()
			reach[angle] = far if not reach.has(angle) else maxf(reach[angle], far) if outer else minf(reach[angle], far)
	return reach

## The watch's strap: [the least, the most] room between it and the sleeve, below the case's housings.
func strap_room(rig: VrRig, arm: Array) -> Vector2:
	var strap: Array = []
	for part in ["StrapHoles", "StrapBuckle"]:
		var view := rig.watch.find_child(part, true, false) as MeshInstance3D
		var arrays := view.mesh.surface_get_arrays(0)
		for corner in arrays[Mesh.ARRAY_INDEX]: strap.append(view.global_transform * (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array)[corner])
	var into := rig.watch.global_transform.affine_inverse()
	var room := Vector2(1.0, -1.0)
	for x in [-0.010, 0.0035, 0.010]:
		var inside := slice(strap, into, x, false)
		var outside := slice(arm, into, x, true)
		for angle in range(75, 286, 15):
			check(inside.has(angle) and outside.has(angle), "The strap or the sleeve is open at %d degrees" % angle)
			var gap: float = inside.get(angle, 0.0) - outside.get(angle, 0.0)
			room = Vector2(minf(room.x, gap), maxf(room.y, gap))
	return room

## Frees the rig with every node that initialize() and setup() would have put in the tree.
func drop(rig: VrRig) -> void:
	rig.free()
	for id in Node.get_orphan_node_ids():
		if is_instance_id_valid(id): (instance_from_id(id) as Node).free()

func test_floor() -> void:
	check(is_zero_approx(VrRig.body_floor(0, 1480.0, 0.0)), "Standing, the tracking floor is Snake's floor")
	check(is_equal_approx(VrRig.body_floor(1, 1480.0, 0.0), 0.6216), "Crouched floor: %f" % VrRig.body_floor(1, 1480.0, 0.0))
	check(is_equal_approx(VrRig.body_floor(2, 1480.0, 0.0), 1.184), "Crawling floor: %f" % VrRig.body_floor(2, 1480.0, 0.0))
	check(is_equal_approx(VrRig.body_floor(0, 1480.0, 100.0), -0.1), "The height adjustment must lower the floor: %f" % VrRig.body_floor(0, 1480.0, 100.0))
	finished += 1

func test_on() -> void:
	OS.set_environment("MGS_VR_BODY", "1")
	var rig := build()
	check(rig.body != null and rig.body.get_parent() == rig.origin, "The option on must put the body in the player's space")
	if rig.body == null: return
	var scale := 1480.0 / 1000.0 / 1.70
	var tall := 0.0
	for turn in [Basis.IDENTITY, Basis(Vector3.RIGHT, PI) * Basis(Vector3.UP, 0.7)]:
		rig.origin.global_transform = Transform3D(turn, Vector3(4, -2, 7))
		for offset in [0.0, 80.0, -80.0]:
			rig.height_offset = offset
			for stance in [0, 1, 2]:
				pose(rig, 1.70, scale)
				rig.inventory.stance = stance
				run(rig, true, 120)
				var floor_y := VrRig.body_floor(stance, rig.standing_height, offset)
				var label := "stance %d, height %+.0f cm: " % [stance, offset / 10.0]
				check(rig.body.visible, label + "hidden in gameplay")
				check(absf(rig.body.transform.origin.y - floor_y) < 1e-4, label + "not on Snake's floor")
				var sizes := rig.body.transform.basis.get_scale().x
				if stance == 0: tall = sizes
				check(is_equal_approx(sizes, tall), label + "the stance changed the body's size")
				for side in ["left", "right"]:
					var glove: VrHand = rig.left_hand if side == "left" else rig.right_hand
					check(glove.transform.is_equal_approx(glove.rest_local()), label + "the %s glove moved off the controller" % side)
					var bone: int = rig.body.index["hand" + ("L" if side == "left" else "R")]
					var cuff := (rig.body.skeleton.global_transform * rig.body.skeleton.get_bone_global_pose(bone)).origin
					var wrist := glove.global_transform * VrBody.GLOVE_WRIST
					check(cuff.distance_to(wrist) < 0.001, label + "the %s sleeve is %.4f from the glove" % [side, cuff.distance_to(wrist)])
	rig.height_offset = 0.0
	rig.inventory.stance = 0
	# Not in gameplay, in a menu or in the torture (the rig passes false).
	run(rig, false, 1)
	check(not rig.body.visible, "The body stays in menus and scenes")
	run(rig)
	# At the jeep's gun and in a cardboard box: no legs.
	var legs := func() -> bool: return rig.body.meshes.any(func(mesh: Node) -> bool: return mesh.name.contains("Lower") and (mesh as Node3D).visible)
	check(legs.call(), "The legs are missing")
	rig.native_flags = VrRig.VIEW_M60_GUNNER
	run(rig, true, 1)
	check(not legs.call(), "Legs through the jeep")
	rig.native_flags = 0
	rig.inventory.worn[VrInventory.BOXES[0]] = true
	run(rig, true, 1)
	check(not legs.call(), "Legs through the cardboard box")
	rig.inventory.worn.clear()
	run(rig, true, 1)
	check(legs.call(), "The legs did not come back")
	# The vest sits on the body, in its size, and the harness gives way.
	rig.inventory.armor_worn = true
	rig.inventory.armor_view = Node3D.new()
	rig.inventory.add_child(rig.inventory.armor_view)
	run(rig, true, 1)
	check(rig.inventory.armor_view.global_transform.is_equal_approx(rig.origin.global_transform * rig.body.vest_frame()), "The vest is not on the body")
	check(not rig.body.harness.visible, "The harness shows through the vest")
	rig.inventory.armor_worn = false
	run(rig, true, 1)
	check(rig.body.harness.visible, "The harness did not come back")
	# The watch: on the sleeve behind the cuff, its case resting on it, however the hand turns.
	for turn in [Basis.IDENTITY, Basis(Vector3.RIGHT, 0.8), Basis(Vector3.UP, -0.7), Basis(Vector3.BACK, 1.2)]:
		pose(rig, 1.70, scale)
		rig.left.transform.basis = turn
		run(rig)
		var into := rig.watch.global_transform.affine_inverse()
		var wrist := into * (rig.left_hand.global_transform * VrBody.GLOVE_WRIST)
		check(wrist.x > 0.07 and wrist.x < 0.12, "The watch is %.3f m behind the wrist, hand %s" % [wrist.x, turn])
		var top := -1.0
		var arm := sleeve(rig.body)
		for point in arm:
			var at: Vector3 = into * (point as Vector3)
			if absf(at.x) < 0.030 and absf(at.z) < 0.020: top = maxf(top, at.y)
		check(top > -0.012 and top < 0.002, "The sleeve is at %.4f m from the watch's case, hand %s" % [top, turn])
		var room := strap_room(rig, arm)
		check(room.x > -0.0005 and room.y < 0.0075, "The strap is %.4f to %.4f m off the sleeve, hand %s" % [room.x, room.y, turn])
		check((rig.watch.find_child("Buckle", true, false) as Node3D).scale.is_equal_approx(Vector3.ONE), "The buckle lost its shape")
	run(rig, false, 1)
	check(rig.watch.transform.is_equal_approx(rig.watch.glove_place), "With the body hidden the watch must be on the glove")
	pose(rig, 1.70, scale)
	run(rig)
	# A hidden glove (torture, tracking off) leaves no sleeve pointing at it.
	rig.left_hand.visible = false
	run(rig)
	check((rig.body.joints.wristL as Vector3).y < 1.2, "The arm of a hidden glove must hang")
	drop(rig)
	finished += 1

func test_off() -> void:
	OS.set_environment("MGS_VR_BODY", "0")
	var rig := build()
	check(rig.body == null, "The option off must not build a body")
	var vest := Node3D.new()
	rig.inventory.armor_worn = true
	rig.inventory.armor_view = vest
	rig.inventory.add_child(vest)
	vest.position = Vector3(1, 2, 3)
	for stance in [0, 1, 2]:
		rig.inventory.stance = stance
		pose(rig, 1.70, 0.871)
		run(rig, true, 3)
		run(rig, false, 3)
	check(vest.position == Vector3(1, 2, 3), "Without a body the vest must keep its own place")
	check(rig.watch.transform.is_equal_approx(rig.watch.glove_place), "With the body off the watch must be on the glove")
	for glove in [rig.left_hand, rig.right_hand]:
		check((glove as VrHand).visible and (glove as VrHand).transform.is_equal_approx((glove as VrHand).rest_local()), "The gloves changed with the body off")
	check(rig.origin.find_children("Body", "", true, false).is_empty(), "Something of the body is in the player's space with the option off")
	drop(rig)
	OS.set_environment("MGS_VR_BODY", "1")
	finished += 1

func _initialize() -> void:
	await process_frame
	for test in [test_floor, test_on, test_off]:
		var before := failures
		var done := finished
		(test as Callable).call()
		check(finished == done + 1, "%s stopped at a script error" % (test as Callable).get_method())
		print("  %s: %s" % [(test as Callable).get_method(), "ok" if failures == before else "%d failures" % (failures - before)])
	if failures == 0: print("PASS: vr_body_rig_test")
	quit(1 if failures > 0 else 0)
