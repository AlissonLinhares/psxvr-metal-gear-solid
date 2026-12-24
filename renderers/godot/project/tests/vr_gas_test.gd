extends SceneTree
## Poison gas in the headset (vr_overlays.gd), e.g. the room filling up after the last PAL key
## (s16d): shown over the eyes with the colours the game sends, only in gameplay, gone when the
## game stops sending it, and an older native payload shows none.
## MGS_VR_GAS_PREVIEW=<existing folder>, with a real renderer: saves before/after pictures and
## checks that the picture turns yellow.

const Overlays = preload("res://vr_overlays.gd")
var failures := 0

func check(condition: bool, message: String) -> void:
	if condition: return
	push_error(message)
	failures += 1

func _initialize() -> void:
	call_deferred("run")

## A VrState payload with the gas at byte 688 (mgs_godot_vr.c VrState.gas).
func payload(middle: int, rim: int, size: int = 696) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(size)
	bytes.encode_u32(0, 1)
	if size >= 696:
		bytes.encode_u32(688, middle)
		bytes.encode_u32(692, rim)
	return bytes

func run() -> void:
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.current = true
	var overlays = Overlays.new()
	root.add_child(overlays)
	overlays.setup(1, camera)
	# The PAL room's script colours: middle 128 128 2, rim 160 160 0.
	var middle := 128 | 128 << 8 | 2 << 16 | 1 << 24
	var rim := 160 | 160 << 8

	overlays.read_state(payload(0, 0), 404)
	overlays.update(true, Vector3.UP)
	check(not overlays.gas.visible, "Gas shown before the last key")

	overlays.read_state(payload(middle, rim), 404)
	overlays.update(true, Vector3.UP)
	check(overlays.gas.visible, "The gas does not reach the headset")
	check(overlays.gas.get_parent() == camera, "The gas does not follow the eyes")
	check(overlays.gas_material.get_shader_parameter("middle").is_equal_approx(Color8(128, 128, 2)), "Wrong colour in the middle")
	check(overlays.gas_material.get_shader_parameter("rim").is_equal_approx(Color8(160, 160, 0)), "Wrong colour at the rim")
	check(overlays.gas_material.render_priority < 90, "The gas lights the gas mask's rim")
	check(not overlays.flash.visible, "The gas is shown as a stun flash")

	overlays.update(false, Vector3.UP)
	check(not overlays.gas.visible, "Gas over the cinema screen or a menu")
	overlays.read_state(payload(0, 0), 404)
	overlays.update(true, Vector3.UP)
	check(not overlays.gas.visible, "Gas left after it was switched off")
	overlays.read_state(payload(0, 0, 688), 404)
	overlays.update(true, Vector3.UP)
	check(not overlays.gas.visible, "Older payload shows gas")

	var folder := OS.get_environment("MGS_VR_GAS_PREVIEW")
	if not folder.is_empty(): await preview(overlays, folder, payload(middle, rim))
	overlays.queue_free()
	camera.queue_free()
	if failures == 0: print("PASS: vr_gas_test")
	else: print("TEST failures=%d" % failures)
	quit(failures)

func picture() -> Image:
	for index in 4: await process_frame
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()

func preview(overlays: Node3D, folder: String, gas: PackedByteArray) -> void:
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-40, 30, 0)
	root.add_child(light)
	for index in 5:
		var box := MeshInstance3D.new()
		box.mesh = BoxMesh.new()
		box.position = Vector3(index * 1.6 - 3.2, sin(index) * 0.7, -5)
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(0.35, 0.38, 0.42)
		box.material_override = material
		root.add_child(box)
	var clean := await picture()
	overlays.read_state(gas, 404)
	overlays.update(true, Vector3.UP)
	var filled := await picture()
	check(clean.save_png(folder.path_join("vr_gas_off.png")) == OK, "Preview not saved")
	check(filled.save_png(folder.path_join("vr_gas_on.png")) == OK, "Preview not saved")
	var at := Vector2i(clean.get_width() / 2, clean.get_height() / 2)
	var before := clean.get_pixelv(at)
	var after := filled.get_pixelv(at)
	check(after.r > before.r + 0.05 and after.g > before.g + 0.05, "The gas is not drawn")
	check(after.b < before.b + 0.05, "The gas is not yellow")
