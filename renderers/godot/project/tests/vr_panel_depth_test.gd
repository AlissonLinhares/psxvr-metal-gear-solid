extends SceneTree
## The elevator's floor numbers (evpanel.c) and its floor display (lamp.c) lie in the very plane of the wall. In the headset a
## depth buffer decides between the two, so without the native step towards the eye
## (mgs_godot_effects.c StepTowardsEye) they flickered as the head moved. Draws them over a wall
## from many head poses, the way scene_view.gd places them: sent relative to the game camera.

const WorldEffects = preload("res://world_effects.gd")
const ReferenceMaterials = preload("res://reference_materials.gd")
const ModRegistry = preload("res://mod_registry.gd")
const TEXTURE = "mgs/integral-j/disc1/stage/init/0b42.p"
const BIAS := 0.002  # mgs_godot_effects.c StepTowardsEye
const HEADS := 24
# s03a, facing the elevator's inside: 138 x 512 native units at (169, 1456, -9000) and 250 x 137
# at (238, 1818, -9000).
const NUMBERS := [Vector3(0.169, -1.456, 9.0), Vector2(0.069, 0.256), WorldEffects.VR_SPRITE]
const DISPLAY := [Vector3(0.238, -1.818, 9.0), Vector2(0.125, 0.0685), 8 | WorldEffects.ONE_SIDED]
var viewport := SubViewport.new()
var effects := WorldEffects.new()
var materials := ReferenceMaterials.new()
var head := Camera3D.new()
var failures := 0
var centre: Vector3
var half: Vector2
var flags: int

func check(condition: bool, message: String) -> void:
	if not condition:
		push_error(message)
		failures += 1

func panel(game_camera: Transform3D, bias: float) -> PackedByteArray:
	var bytes := PackedInt32Array([1, 0x0b42]).to_byte_array()
	var to_view := game_camera.affine_inverse()
	for corner in [Vector2(-1, 1), Vector2(1, 1), Vector2(-1, -1), Vector2(1, -1)]:
		var point := to_view * (centre + Vector3(corner.x * half.x, corner.y * half.y, 0))
		bytes.append_array(PackedFloat32Array([point.x, point.y, point.z, bias, 0.5, 0.5, 1, 1, 1, flags, 0, 0]).to_byte_array())
	return bytes

## The share of the panel (edges left out) that is drawn, the worst of all head poses.
func worst_coverage(game_camera: Transform3D, bias: float) -> float:
	var error := effects.update_effects(panel(game_camera, bias), 0, "s03a", materials)
	check(error.is_empty(), error)
	var worst := 1.0
	for index in HEADS:
		var turn := float(index) / HEADS
		var eye := centre + Vector3(sin(turn * 17.0) * 0.6, cos(turn * 11.0) * 0.4, 0.5 + turn * 1.5)
		head.look_at_from_position(eye, centre, Vector3.UP)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var image := viewport.get_texture().get_image()
		var shown := 0
		var total := 0
		for step_y in range(-8, 9):
			for step_x in range(-8, 9):
				var point := head.unproject_position(centre + Vector3(step_x * half.x, step_y * half.y, 0) * 0.1)
				var pixel := image.get_pixelv(Vector2i(point))
				total += 1
				if pixel.b < 0.5: shown += 1  # the wall is blue
		worst = minf(worst, float(shown) / total)
	return worst

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var folder := "user://vr-panel-%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(folder)
	var image := Image.create(1, 1, false, Image.FORMAT_RGBA8)
	image.fill(Color.RED)
	check(image.save_png(folder.path_join("albedo.png")) == OK, "Cannot create panel texture")
	image.fill(Color.BLACK)
	check(image.save_png(folder.path_join("albedo.stp.png")) == OK, "Cannot create panel mask")
	check(materials.initialize({TEXTURE: {"path": "albedo.png"}}, ModRegistry.new(), folder).is_empty(), "Cannot initialize panel materials")
	viewport.size = Vector2i(512, 512)
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	# The wall, posed by its own node like the game's models.
	var wall := MeshInstance3D.new()
	var plane := QuadMesh.new()
	plane.size = Vector2(3, 3)
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.albedo_color = Color.BLUE
	plane.material = paint
	wall.mesh = plane
	viewport.add_child(wall)
	viewport.add_child(effects)
	head.near = 0.02
	head.far = 250.0
	viewport.add_child(head)
	head.current = true
	for piece in [NUMBERS, DISPLAY]:
		centre = piece[0]
		half = piece[1]
		flags = piece[2]
		wall.position = centre + Vector3(0.4, 0.3, 0)
		var game_camera := Transform3D(Basis.from_euler(Vector3(-0.31, 0.73, 0.02)), centre + Vector3(1.3, 0.9, 2.1))
		effects.transform = game_camera
		var flat := await worst_coverage(game_camera, 0.0)
		var raised := await worst_coverage(game_camera, BIAS)
		print("Elevator %s worst coverage: in the wall's plane %.3f, raised %.3f" % ["numbers" if piece == NUMBERS else "display", flat, raised])
		check(flat < 0.95, "The test no longer reproduces the flicker")
		check(raised == 1.0, "The wall shows through the elevator's panel")
		var identity: String = effects.batches.keys()[0]
		check(effects.batches[identity].material.render_priority == 0, "What VR lifts off a wall must stay sorted by distance")
	quit(1 if failures else 0)
