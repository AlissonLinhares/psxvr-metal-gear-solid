extends SceneTree
## Headset goggles (vr_vision.gd): night vision and thermal change a rendered picture, hot meshes
## stand out, the visor rim shows. Draws for real: run with a GPU.

const VrVision = preload("res://vr_vision.gd")
const ThermalSources = preload("res://thermal_sources.gd")
const VR_LAYER := 1 << 16
var failures := 0

func check(condition: bool, message: String) -> void:
	if condition: return
	push_error(message)
	failures += 1

func _initialize() -> void:
	call_deferred("run")

func shot(viewport: SubViewport, file: String) -> Image:
	for frame in 4: await process_frame
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	if not OS.get_environment("VISION_OUT").is_empty(): image.save_png("%s/vision_%s.png" % [OS.get_environment("VISION_OUT"), file])
	return image

func run() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(256, 256)
	viewport.own_world_3d = true
	viewport.msaa_3d = Viewport.MSAA_2X
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var camera := Camera3D.new()
	camera.fov = 90
	viewport.add_child(camera)
	camera.current = true
	camera.environment = Environment.new()
	camera.environment.background_mode = Environment.BG_COLOR
	camera.environment.background_color = Color(0.25, 0.25, 0.3)
	var box := MeshInstance3D.new()
	box.mesh = BoxMesh.new()
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.albedo_color = Color(0.1, 0.1, 0.4)
	box.material_override = paint
	box.position = Vector3(0, 0, -2)
	viewport.add_child(box)
	var vision := VrVision.new()
	camera.add_child(vision)
	vision.setup(camera, VR_LAYER)
	var sources := ThermalSources.new()
	var empty := StandardMaterial3D.new()
	sources.register(box, 1.0)
	for mode in 3:
		vision.update(true, mode, -1, 1)
		sources.synchronize({}, mode == 2, empty)
		camera.cull_mask = 1 | VR_LAYER | vision.extra_layers()
		var image: Image = await shot(viewport, str(mode))
		var middle := image.get_pixel(128, 128)
		var side := image.get_pixel(195, 128)
		var corner := image.get_pixel(3, 3)
		print("mode %d middle %s side %s corner %s" % [mode, middle, side, corner])
		if mode == 0: check(middle.b > middle.r * 2 and corner.b > 0.15, "Normal view changed")
		if mode == 1: check(side.g > side.r * 1.4 and side.g > side.b * 1.4, "Night vision is not green")
		if mode == 2: check(middle.r > 0.7 and middle.g > 0.6 and side.r > side.b and side.r < 0.6, "Hot mesh does not stand out")
		if mode > 0: check(corner.get_luminance() < side.get_luminance() * 0.6, "Goggle rim missing")
	vision.update(true, 0, VrVision.GAS_MASK, 1)
	sources.synchronize({}, false, empty)
	camera.cull_mask = 1 | VR_LAYER
	var masked: Image = await shot(viewport, "mask")
	print("mask middle %s corner %s" % [masked.get_pixel(128, 128), masked.get_pixel(3, 3)])
	check(masked.get_pixel(3, 3).get_luminance() < 0.05 and masked.get_pixel(128, 128).b > 0.2, "Gas mask visor missing")
	vision.update(true, 0, 2, 1)
	var boxed: Image = await shot(viewport, "box")
	check(vision.box.visible and not vision.rim.visible, "Cardboard box not shown")
	check(boxed.get_pixel(128, 128).b > boxed.get_pixel(128, 128).r * 1.2 and boxed.get_pixel(128, 10).r > boxed.get_pixel(128, 10).b * 1.5 and boxed.get_pixel(128, 240).r > boxed.get_pixel(128, 240).b * 1.5, "Cardboard walls or slit wrong")
	camera.rotation = Vector3(-0.9, 0, 0)
	vision.update(true, 0, 4, 1)
	await shot(viewport, "box_down")
	camera.rotation = Vector3.ZERO
	vision.update(false, 2, VrVision.GAS_MASK, 1)
	check(not vision.box.visible, "Box stayed over the cinema screen")
	check(not vision.rim.visible and not vision.night.enabled and not vision.thermal.enabled and vision.extra_layers() == 0, "Goggles stayed on over the cinema screen")
	camera.compositor = null
	RenderingServer.call_on_render_thread(vision.release)
	for frame in 3: await process_frame
	viewport.queue_free()
	await process_frame
	if failures == 0: print("PASS: vr_vision_test")
	quit(1 if failures > 0 else 0)
