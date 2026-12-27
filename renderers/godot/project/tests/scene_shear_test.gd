extends SceneTree

## Regression (Alisson 2026-12-14: the jeep tunnel's road "climbs like a staircase, as if the
## texture was not rotated"): s19b tilts each road piece with a shear (jeep_srl.c,
## EscapeRoadScale m[1][2]). Bones keep only position, rotation and scale, so the pieces were
## drawn flat at stepped heights. scene_view.gd puts the shear on the model's node.

const SceneView = preload("res://scene_view.gd")
var checks := 0
var failures := 0

func check(condition: bool, message: String) -> void:
	checks += 1
	if condition: return
	failures += 1
	push_error(message)

func _initialize() -> void:
	# A road piece: half size (2048), y sheared by z (the climb), then a turn and a place.
	var shear := Basis(Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0.35, 1))
	var turn := Basis(Vector3.UP, 0.4)
	var road := Transform3D(shear * turn * Basis.from_scale(Vector3.ONE * 0.5), Vector3(3, -2, 40))
	var split := SceneView.shear_of(road)
	check(split != Basis.IDENTITY, "The road piece's shear was not found")
	var bone_part := Transform3D(split.inverse(), Vector3.ZERO) * road
	check(SceneView.shear_of(bone_part) == Basis.IDENTITY, "The bone's part still has a shear")
	# Square transforms are left alone (every other object of the game).
	for square in [Transform3D.IDENTITY, Transform3D(turn, Vector3(1, 2, 3)), Transform3D(turn * Basis.from_scale(Vector3(0.5, 2, 1)), Vector3.ONE),
			Transform3D(Basis(Vector3.RIGHT, 2.0) * Basis.from_scale(Vector3(-1, 1, 1)), Vector3.ZERO)]:
		check(SceneView.shear_of(square) == Basis.IDENTITY, "A square transform was split: %s" % square)
	# Regression (Alisson 2026-12-14: road strips flickering under the jeep; "det == 0" errors in
	# the log): a collapsed sheared part is never split (its inverse does not exist).
	for flat in [Transform3D(Basis(Vector3(1, 0, 0), Vector3(0, 0, 0), Vector3(0, 0.35, 1)), Vector3.ONE),
			Transform3D(Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO), Vector3.ZERO),
			Transform3D(Basis(Vector3(1, 0, 0), Vector3(1, 0.0001, 0), Vector3(0, 0, 1)), Vector3.ZERO)]:
		check(SceneView.shear_of(flat) == Basis.IDENTITY, "A collapsed part was split: %s" % flat)
	# Through a real skeleton: node (the shear) times the bone lands on the road piece.
	var node := Node3D.new()
	var skeleton := Skeleton3D.new()
	node.add_child(skeleton)
	var bone := skeleton.add_bone("part_000")
	skeleton.set_bone_global_pose(bone, road)
	var plain: Transform3D = node.transform * skeleton.get_bone_global_pose(bone)
	var lost := _error(plain, road)
	node.free()
	node = Node3D.new()
	skeleton = Skeleton3D.new()
	node.add_child(skeleton)
	bone = skeleton.add_bone("part_000")
	node.transform = Transform3D(split, Vector3.ZERO)
	skeleton.set_bone_global_pose(bone, Transform3D(split.inverse(), Vector3.ZERO) * road)
	var kept := _error(node.transform * skeleton.get_bone_global_pose(bone), road)
	check(lost > 0.05, "A bone alone kept the shear (%.3f): test does not reproduce" % lost)
	check(kept < 0.001, "The road piece is drawn %.4f off its tilt" % kept)
	# A second part under the same sheared root (B = S * R0 * local): square after the split.
	var child := road * Transform3D(Basis(Vector3.RIGHT, 0.3), Vector3(0, 0, 2))
	check(SceneView.shear_of(Transform3D(split.inverse(), Vector3.ZERO) * child) == Basis.IDENTITY, "A child part kept the shear")
	# The scene feeds this path for every model (not the generated lights).
	var text := FileAccess.get_file_as_string("res://scene_view.gd")
	check(text.contains("bone[0].set_bone_global_pose(bone[1], unshear * transform)"), "Bones still take the sheared transform")
	node.free()
	await process_frame  # the root is inside the tree from here on
	check_place_now()
	check_flat_root()
	print("SCENE_SHEAR_TEST checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

## Regression (Alisson 2026-12-24: Meryl's pistol trembling in her hand): the node and the bones
## of a split model reach the renderer together, before a draw waiting in the message queue.
func check_place_now() -> void:
	var view := SceneView.new()
	var model := Node3D.new()
	var skeleton := Skeleton3D.new()
	var probe := Probe.new()
	root.add_child(model)
	model.add_child(skeleton)
	skeleton.add_child(probe)
	skeleton.add_bone("part_000")
	var updates := [0]
	skeleton.skeleton_updated.connect(func(): updates[0] += 1)
	model.transform = Transform3D(Basis(Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0.003, 1)), Vector3.ZERO)
	skeleton.set_bone_global_pose(0, Transform3D(Basis.IDENTITY, Vector3(9, 1, -7)))
	probe.placed = 0
	updates[0] = 0
	view.place_now({"bones": {"part_000": [skeleton, 0]}, "meshes": [probe], "metadata_meshes": []})
	check(probe.placed > 0, "The split node's transform waits for the end of the frame")
	check(updates[0] > 0, "The split model's bones wait in the message queue")
	model.free()
	# These never entered the tree, so the view does not free them.
	for part: Node in [view.effects, view.event_lights, view.mod_api, view.camera, view.metadata_camera]: part.free()
	view.free()

## Regression (Alisson 2026-12-24: 35 fps in the ventilation ducts): a model whose root part is
## almost flat and whose other parts are not made Godot log an error per part and per update.
func check_flat_root() -> void:
	var errors := ErrorCount.new()
	OS.add_logger(errors)
	var random := RandomNumberGenerator.new()
	random.seed = 7
	var single := 0
	var refused := 0
	for thickness: float in [0.4, 0.1, 0.03, 0.01, 0.004]:
		for _model in 100:
			var skeleton := Skeleton3D.new()
			var plain := Skeleton3D.new()
			var unshear := Transform3D.IDENTITY
			for part in 6:
				for target: Skeleton3D in [skeleton, plain]:
					target.add_bone("part_%03d" % part)
					if part: target.set_bone_parent(part, part - 1)
				var turn := Basis.from_euler(Vector3(random.randf_range(-1.5, 1.5), random.randf_range(-PI, PI), random.randf_range(-1, 1)))
				if part == 0: turn = Basis.from_scale(Vector3(1, thickness, 1)) * turn
				var pose := Transform3D(turn, Vector3(1, part * 0.3, 3))
				if part == 0: unshear = Transform3D(SceneView.shear_of(pose).inverse(), Vector3.ZERO)
				if SceneView.pose_flat_bone(skeleton, part, unshear * pose): single += 1
				# The control. Its errors are expected, so they stay out of the log; the refusal shows
				# in the bone, which Godot leaves without its rotation.
				Engine.print_error_messages = false
				plain.set_bone_global_pose(part, unshear * pose)
				Engine.print_error_messages = true
				if plain.get_bone_pose_rotation(part) == Quaternion.IDENTITY: refused += 1
			skeleton.free()
			plain.free()
	check(errors.count == 0, "A flattened model still logs %d errors" % errors.count)
	check(single > 0 and refused > 0, "Flattened models no longer reproduce the error")
	check(absi(single - refused) <= refused / 10, "Flattened parts reported %d, Godot refused %d" % [single, refused])
	print("SCENE_SHEAR_TEST flattened parts: %d reported, %d refused by Godot" % [single, refused])
	# On ordinary parts both ways give the same pose.
	var ways: Array[Skeleton3D] = [Skeleton3D.new(), Skeleton3D.new()]
	for way in ways: way.add_bone("part_000")
	for _pose in 200:
		var pose := Transform3D(Basis.from_euler(Vector3(random.randf(), random.randf(), random.randf()) * TAU).scaled_local(Vector3(random.randf_range(0.3, 2), random.randf_range(0.3, 2), 1)), Vector3(3, 2, 1))
		ways[0].set_bone_global_pose(0, pose)
		SceneView.pose_flat_bone(ways[1], 0, pose)
		check(_error(ways[0].get_bone_global_pose(0), ways[1].get_bone_global_pose(0)) < 0.0001, "An ordinary part moved")
	for way in ways: way.free()
	OS.remove_logger(errors)
	var text := FileAccess.get_file_as_string("res://scene_view.gd")
	check(text.contains("pose_flat_bone(bone[0], bone[1], unshear * transform)"), "Flattened models still take the plain pose")

class ErrorCount extends Logger:
	var count := 0
	func _log_error(_function: String, _file: String, _line: int, _code: String, _rationale: String, _editor: bool, _type: int, _traces: Array[ScriptBacktrace]) -> void: count += 1

class Probe extends MeshInstance3D:
	var placed := 0
	func _init() -> void: set_notify_transform(true)
	func _notification(what: int) -> void:
		if what == NOTIFICATION_TRANSFORM_CHANGED: placed += 1

## The largest corner error of a unit cube placed by `a` against `b`.
func _error(a: Transform3D, b: Transform3D) -> float:
	var worst := 0.0
	for corner in [Vector3(1, 1, 1), Vector3(-1, 1, 1), Vector3(1, -1, 1), Vector3(1, 1, -1), Vector3.ZERO]:
		worst = maxf(worst, (a * corner).distance_to(b * corner))
	return worst
