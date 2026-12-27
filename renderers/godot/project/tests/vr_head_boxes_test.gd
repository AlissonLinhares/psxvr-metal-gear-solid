extends SceneTree
## The guards' head shot colliders in red (vr_head_boxes.gd): drawn exactly where the native side
## says, on the head as the scene draws it, with the scene of the same frame, only in gameplay.

const HeadBoxes = preload("res://vr_head_boxes.gd")
const SceneView = preload("res://scene_view.gd")
var failures := 0

func check(condition: bool, message: String) -> void:
	if condition: return
	push_error(message)
	failures += 1

func _initialize() -> void:
	call_deferred("run")

## A VrState payload with these boxes (each 24 native integers).
func payload(boxes: Array, size: int = 2236) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(size)
	bytes.encode_u32(0, 1)
	if size < 700: return bytes
	bytes.encode_s32(696, boxes.size())
	for index in mini(boxes.size(), 16):
		for value in 24: bytes.encode_s32(700 + index * 96 + value * 4, boxes[index][value])
	return bytes

## The box low..high of a part turned by `turn` at `at`, as MgsHeadshotCorners does it.
func native_box(turn: Basis, at: Vector3, low: Vector3, high: Vector3) -> Array:
	var out := []
	for corner in 8:
		var point := Vector3(high.x if corner & 1 else low.x, high.y if corner & 2 else low.y, high.z if corner & 4 else low.z)
		point = turn * point + at
		out.append_array([roundi(point.x), roundi(point.y), roundi(point.z)])
	return out

## The same part in a scene payload (scene_view.gd matrix): 3 rows of 4 floats.
func scene_matrix(turn: Basis, at: Vector3) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(48)
	for row in 3:
		for column in 3: bytes.encode_float(row * 16 + column * 4, turn[column][row])
		bytes.encode_float(row * 16 + 12, at[row])
	return bytes

func posed(boxes, bytes: PackedByteArray, gameplay := true) -> void:
	boxes.read_state(bytes)
	boxes.scene_posed()
	await process_frame
	boxes.update(gameplay)

func run() -> void:
	var boxes = HeadBoxes.new()
	root.add_child(boxes)
	boxes.setup(1 << 5)
	check(not boxes.enabled, "The boxes show in a normal game")
	boxes.enabled = true
	check(boxes.layers == 1 << 5, "Not on the headset's own layer")
	for material: StandardMaterial3D in [boxes.fill_material, boxes.edge_material]:
		check(material.no_depth_test, "The head hides its box")
		check(material.albedo_color.r == 1.0 and material.albedo_color.g == 0.0 and material.albedo_color.b == 0.0, "Not red")
	check(boxes.fill_material.albedo_color.a < 0.5, "The box hides the head")

	await posed(boxes, payload([]))
	check(not boxes.visible, "A box with no guards")

	# Several heads: each box's corners are the drawn head's corners.
	var low := Vector3(-115, -57, -114)
	var high := Vector3(115, 232, 129)
	var heads := [[Basis.IDENTITY, Vector3(100, 1550, -2000)],
		[Basis.from_euler(Vector3(0.4, 2.1, -0.3)), Vector3(-7000, 900, 12000)],
		[Basis.from_euler(Vector3(-1.2, -0.8, 1.0)), Vector3(3000, -4000, 500)]]
	var native := []
	for head in heads: native.append(native_box(head[0], head[1], low, high))
	await posed(boxes, payload(native))
	check(boxes.visible and boxes.shown.size() == 3, "Not every guard has a box")
	check(boxes.mesh.get_surface_count() == 2, "Faces or edges missing")
	var scene = SceneView.new()
	for index in heads.size():
		var part: Transform3D = scene.matrix(scene_matrix(heads[index][0], heads[index][1]), 0)
		for corner in 8:
			var vertex := Vector3(high.x if corner & 1 else low.x, high.y if corner & 2 else low.y, high.z if corner & 4 else low.z)
			# Model vertices reach Godot with the same axes and scale as the world.
			var drawn := part * (vertex * Vector3(0.001, -0.001, -0.001))
			check(drawn.distance_to(boxes.shown[index][corner]) < 0.0011, "Box %d corner %d is off the head" % [index, corner])
	# It never entered the tree: its own nodes are freed by hand.
	for property in scene.get_script().get_script_property_list():
		var value = scene.get(property.name)
		if value is Node and is_instance_valid(value) and value.get_parent() == null and value != scene: value.free()
	scene.free()
	var bounds: AABB = boxes.get_aabb()
	for corners in boxes.shown:
		for point in corners: check(bounds.grow(0.001).has_point(point), "The mesh misses a corner")

	# A new state waits for the scene of its frame: the box never runs ahead of the head.
	var before: Vector3 = boxes.shown[0][0]
	native[0] = native_box(Basis.IDENTITY, Vector3(500, 1550, -2000), low, high)
	boxes.read_state(payload(native))
	await process_frame
	check(boxes.shown[0][0] == before, "The box moved before the head")
	boxes.scene_posed()
	await process_frame
	check(boxes.shown[0][0].is_equal_approx(before + Vector3(0.4, 0, 0)), "The box does not follow the head")

	boxes.update(false)
	check(not boxes.visible, "Boxes over the cinema screen or a menu")
	await posed(boxes, payload([]))
	check(not boxes.visible and boxes.mesh.get_surface_count() == 0, "A box stays after its guard is gone")
	await posed(boxes, payload([], 696))
	check(not boxes.visible, "An older payload shows boxes")
	await posed(boxes, payload(native).slice(0, 750))
	check(not boxes.visible, "A cut payload shows a broken box")
	boxes.enabled = false
	await posed(boxes, payload(native))
	check(not boxes.visible, "Shown when switched off")
	boxes.free()
	if failures == 0: print("vr_head_boxes_test: PASS")
	quit(failures)
