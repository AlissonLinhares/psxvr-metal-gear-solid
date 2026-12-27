extends SceneTree
## Physical lens (vr_lens.gd): off by default; the binoculars at the eye show the magnified
## world in their eyepieces, the trigger steps the zoom and the native scope is never equipped.
## Run with a window to also check the picture (headless checks the logic only).

const Cleanup = preload("res://tests/vr_cleanup.gd")
const VrLens = preload("res://vr_lens.gd")
const VrGrips = preload("res://vr_grips.gd")
var failures := 0

func check(condition: bool, message: String) -> void:
	if condition: return
	push_error(message)
	failures += 1

func _initialize() -> void:
	call_deferred("run")

func make(head: XRCamera3D, left: XRController3D, right: XRController3D, origin: Node3D) -> Node3D:
	var inventory = load("res://vr_inventory.gd").new()
	origin.add_child(inventory)
	inventory.setup(1 << 16, null, null, ImageTexture.create_from_image(Image.create(8, 8, false, Image.FORMAT_RGBA8)), head, left, right)
	return inventory

func run() -> void:
	var origin := XROrigin3D.new()
	root.add_child(origin)
	var head := XRCamera3D.new()
	head.position = Vector3(0, 1.7, 0)
	var left := XRController3D.new()
	var right := XRController3D.new()
	for node in [head, left, right]: origin.add_child(node)
	OS.set_environment("MGS_VR_LENS", "0")
	var plain = make(head, left, right, origin)
	check(plain.lens == null, "Lens exists with the option off")
	plain.free()
	OS.set_environment("MGS_VR_LENS", "1")
	var inventory = make(head, left, right, origin)
	check(inventory.lens != null and not inventory.lens.visible, "Lens missing or visible at start")
	check(absf(VrLens.fov_of(320.0) - 53.13) < 0.1 and absf(VrLens.fov_of(3200.0) - 5.72) < 0.1, "Zoom does not follow the game's projection")
	# Binoculars at the eye / lowered, as _update_hand leaves them.
	var hand: Dictionary = inventory.hands.left
	inventory._hold("left", 0, 1, "backpack")
	inventory._place_hand_view("left")
	hand.at_eye = true
	inventory._update_lens(0.016)
	check(inventory.lens.active and inventory.lens.discs.size() == 2, "Lens not shown at the eye")
	var first: float = inventory.lens.zoom()
	inventory.lens.next_level()
	check(inventory.lens.zoom() > first, "Zoom step did not zoom in")
	for step in VrLens.LEVELS.size() - 1: inventory.lens.next_level()
	check(is_equal_approx(inventory.lens.zoom(), first), "Zoom does not wrap around")
	check(inventory.requests.item == inventory.KEEP, "The native scope was equipped")
	hand.at_eye = false
	inventory._update_lens(0.016)
	check(not inventory.lens.active, "Lens stayed on after lowering")
	hand.at_eye = true
	inventory._update_lens(0.016)
	inventory.update(false, 1.0, 0.016, func(_side: String) -> bool: return false)
	check(not inventory.lens.active, "Lens stayed on outside gameplay")
	# Photo camera: the viewfinder frames the photo, zoom is continuous and the lens is reported.
	inventory.hands.left.state = "empty"
	inventory._hold("left", 0, 12, "backpack")
	inventory._place_hand_view("left")
	check(inventory.photo_lens() == null, "Photo lens reported before the camera is at the eye")
	inventory.hands.left.at_eye = true
	inventory._update_lens(0.016)
	check(inventory.photo_lens() == null and inventory.lens.active and inventory.lens.discs.size() == 2, "Camera display not shown, or the native camera follows it without a shot")
	inventory.shot_at = 5.0
	inventory.shot_clock = 4.95
	check(inventory.photo_lens() is Transform3D, "Native camera does not follow the lens for the shot")
	inventory.shot_armed = true
	inventory.photo_screen = ImageTexture.create_from_image(Image.create(16, 9, false, Image.FORMAT_RGBA8))
	inventory.update(true, 5.01, 0.016, func(_side: String) -> bool: return false)
	check(inventory.shutter and not inventory.shot_armed, "The shutter did not follow the trigger")
	inventory.hands.left.state = "object"
	inventory._place_hand_view("left")
	inventory.update(false, 5.1, 0.016, func(_side: String) -> bool: return false)
	check(inventory.visible and inventory.lens.visible and not inventory.lens.active, "Photo is not saved on the camera's display")
	inventory.photo_screen = null
	inventory.hands.left.at_eye = true
	inventory.shutter = false
	inventory._update_lens(0.016)
	check(inventory.lens.zoom() == 320.0 and absf(inventory.lens.camera.fov - rad_to_deg(2.0 * atan(144.0 / 320.0))) < 0.01, "Viewfinder does not frame the photo")
	inventory.lens.change_zoom(1.0, 1.0)
	check(inventory.lens.zoom() > 800.0, "Photo zoom does not zoom in")
	inventory.lens.change_zoom(1.0, 10.0)
	check(is_equal_approx(inventory.lens.zoom(), 3200.0), "Photo zoom passes the game's maximum")
	inventory.hands.left.at_eye = false
	inventory._update_lens(0.016)
	check(inventory.photo_lens() == null, "Photo lens reported after lowering the camera")
	# PSG1: the scope comes on with the eye behind it; Diazepam halves the hand's movement.
	var gun = load("res://vr_firearm.gd").new()
	origin.add_child(gun)
	gun.setup(1 << 16, head, left, right)
	gun.set_native(9, 6, 6, 20)
	gun._build_gun()
	check(gun.gun != null and gun.lens != null, "PSG1 or its lens missing")
	head.transform = Transform3D(Basis.IDENTITY, gun.gun.transform * ((gun.settings.scope_eye as Vector3) + Vector3(0, 0, 0.06)))
	gun._update_scope(0.016)
	check(gun.scoped and gun.lens.active, "Scope not on with the eye behind it")
	check(absf(gun.lens.camera.fov - VrLens.fov_of(3600.0)) < 0.01, "Scope is not at 3600 zoom")
	check(gun.lens.zoom_label != null and gun.lens.zoom_label.visible and gun.lens.zoom_label.text == "ZOOM 3x", "Scope zoom step not shown")
	# The free hand on the scope: its trigger steps 3x -> 1x -> 2x -> 3x (a quarter, half, all of 3600).
	gun.held = true
	_scope_hand(gun, left)
	for wanted in [[900.0, "ZOOM 1x"], [1800.0, "ZOOM 2x"], [3600.0, "ZOOM 3x"]]:
		gun.lens.next_scope_zoom()
		gun._update_scope(0.016)
		check(absf(gun.lens.camera.fov - VrLens.fov_of(wanted[0])) < 0.01 and gun.lens.zoom_label.text == wanted[1], "Scope zoom step %s wrong" % wanted[1])
	var line: Transform3D = gun.sight_line()
	check(line.origin.distance_to(gun.lens.camera.global_transform.origin) < 0.03, "Shot does not leave along the scope")
	var start := Transform3D(Basis.IDENTITY, Vector3(0.2, 1.4, -0.3))
	# Steadiness at the scope: with two hands half the tremor is left without Diazepam, none with
	# it; with one hand 20% of the steadying is lost (60% and 20% of the tremor). Swings followed.
	var shake := 0.0
	var two_hands := {}
	for hands in [[true, false], [true, true], [false, false], [false, true]]:
		gun.support = hands[0]
		gun.calm = hands[1]
		for frame in 60: gun._steady_frame(start, 0.011)
		shake = 0.0
		for frame in 60:
			var jitter := 0.004 if frame % 2 == 0 else -0.004
			shake = maxf(shake, absf(gun._steady_frame(Transform3D(Basis(Vector3.UP, jitter), start.origin), 0.011).basis.get_euler().y))
		var label := "%s, %s" % ["two hands" if hands[0] else "one hand", "Diazepam" if hands[1] else "no Diazepam"]
		if hands[0]:
			two_hands[hands[1]] = shake
			if hands[1]: check(shake < 0.0004, "Diazepam leaves scope tremor (%s): %f" % [label, shake])
			else: check(shake > 0.0016 and shake < 0.0024, "Scope tremor is not halved (%s): %f" % [label, shake])
		else:
			# One hand: 20% of the steadying lost, so that much more of the jitter shows (the steadying
			# cuts 50% of it, 100% with Diazepam).
			var more: float = shake - float(two_hands[hands[1]])
			var expected: float = 0.004 * (1.0 - gun.STEADY_ONE_HAND) * (1.0 if hands[1] else 0.5)
			check(more > expected * 0.7 and more < expected * 1.2, "One hand is not less steady by STEADY_ONE_HAND (%s): %.6f more" % [label, more])
	gun.support = false
	gun.calm = true
	gun.calm = false
	var swing := Transform3D(Basis(Vector3.UP, 0.5), start.origin)
	var swung := start
	for frame in 30: swung = gun._steady_frame(swing, 0.011)
	check(absf(swung.basis.get_euler().y - 0.5) < 0.01 and swung.origin.is_equal_approx(start.origin), "Steadied scope lags a swing: %f" % swung.basis.get_euler().y)
	gun.calm = false
	for frame in 30: gun._steady_frame(start, 0.011)
	gun.calm = true
	for frame in 40: gun._calm_frame(start, 0.016)
	var turned := Transform3D(Basis(Vector3.UP, 0.1), start.origin + Vector3(0.02, 0, 0))
	var slow: Transform3D = gun._calm_frame(turned, 0.016)
	check(absf(slow.basis.get_euler().y - 0.05) < 0.002, "Diazepam rotation is not half: %f" % slow.basis.get_euler().y)
	check(absf(slow.origin.x - start.origin.x - 0.01) < 0.001, "Diazepam movement is not half")
	var back: Transform3D = gun._calm_frame(start, 0.016)
	check(back.origin.distance_to(start.origin) < 0.001, "Diazepam drifts away from the hand")
	var far: Transform3D = gun._calm_frame(Transform3D(Basis(Vector3.UP, 1.0), start.origin), 0.016)
	check(absf(far.basis.get_euler().y - 0.8) < 0.01, "Diazepam lag is not limited: %f" % far.basis.get_euler().y)
	gun.calm = false
	for frame in 40: far = gun._calm_frame(turned, 0.016)
	check(far.is_equal_approx(turned), "Gun does not return to the hand after Diazepam")
	head.basis = Basis(Vector3.UP, PI)
	gun._update_scope(0.016)
	check(not gun.scoped and not gun.lens.active, "Scope stayed on looking away")
	# Nikita monitor: off when empty, the tube's view when loaded, the missile's in flight.
	gun.set_native(3, 0, 0, 3)
	gun._build_gun()
	gun._update_scope(0.016)
	check(gun.lens.visible and float(gun.lens.material.get_shader_parameter("link")) == -1.0, "Monitor of an empty Nikita is not off")
	gun.seated = Node3D.new()
	gun.gun.add_child(gun.seated)
	gun.chambered = true
	gun._update_scope(0.016)
	check(float(gun.lens.material.get_shader_parameter("link")) == 1.0, "Loaded Nikita shows no picture")
	gun.set_missile(true, Vector3(10, 2, -3), Vector3(0, 0, -4096))
	gun._update_scope(0.016)
	check(gun.lens.camera.global_transform.origin.distance_to(Vector3(10, 2, -3.35)) < 0.01, "Display does not follow the missile")
	check((-gun.lens.camera.global_transform.basis.z).dot(Vector3(0, 0, -1)) > 0.99, "Missile view points the wrong way")
	gun.set_missile(false, Vector3.ZERO, Vector3.ZERO)
	gun._update_scope(0.016)
	check(float(gun.lens.material.get_shader_parameter("link")) == 0.0, "No lost signal after the hit")
	# Stinger display: off when empty, the tube's view when loaded, a red square on the locked target.
	gun.set_native(4, 0, 0, 5)
	gun._build_gun()
	gun.chambered = false
	gun.seated = null
	gun._update_scope(0.016)
	check(gun.lens.visible and gun.lens.shown_id is String and gun.lens.shown_id == "stinger" and float(gun.lens.material.get_shader_parameter("link")) == -1.0, "Display of an empty Stinger is not off")
	gun.seated = Node3D.new()
	gun.gun.add_child(gun.seated)
	gun.chambered = true
	gun._update_scope(0.016)
	check(float(gun.lens.material.get_shader_parameter("link")) == 1.0, "Loaded Stinger shows no picture")
	check((gun.lens.material.get_shader_parameter("lock") as Vector4) == Vector4.ZERO, "Red square without a lock")
	var tube: Transform3D = gun.muzzle().orthonormalized()
	check(gun.lens.camera.global_transform.is_equal_approx(tube), "The display does not look along the tube")
	var screen: Vector3 = gun.lens.discs[0].global_position
	check(screen.distance_to(gun.gun.global_transform * Vector3(-0.08, 0.145, 0.112)) < 0.001, "The picture is not on the model's screen")
	for spot in [[Vector3(0, 0, -20), Vector2(0.5, 0.5)], [Vector3(2, 1, -20), Vector2(0.7, 0.34)], [Vector3(30, 0, -20), Vector2(0.94, 0.5)]]:
		gun.set_lock(0.0, Vector3.ZERO)
		gun.set_lock(0.6, tube * (spot[0] as Vector3))
		gun._update_scope(0.016)
		var square: Vector4 = gun.lens.material.get_shader_parameter("lock")
		check(square.z > 0.0 and Vector2(square.x, square.y).distance_to(spot[1]) < 0.025, "Red square off the target %s: %s" % [spot[0], square])
	gun.set_lock(0.6, tube * Vector3(0, 0, 20))
	gun.set_lock(0.0, Vector3.ZERO)
	gun._update_scope(0.016)
	check((gun.lens.material.get_shader_parameter("lock") as Vector4) == Vector4.ZERO, "Red square left after the lock")
	gun.set_native(1, 25, 25, 50)
	check(not gun.scoped, "Scope stayed on with another gun")
	gun.free()
	# The lens image is the world along the binoculars, upright and not mirrored.
	if DisplayServer.get_name() != "headless":
		var camera := Camera3D.new()
		root.add_child(camera)
		for spot in [[Vector3(0, 0.2, -2.0), Color.RED], [Vector3(0.2, 0, -2.0), Color.GREEN]]:
			var mesh := MeshInstance3D.new()
			mesh.mesh = BoxMesh.new()
			(mesh.mesh as BoxMesh).size = Vector3.ONE * 0.12
			var paint := StandardMaterial3D.new()
			paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			paint.albedo_color = spot[1]
			mesh.material_override = paint
			mesh.position = spot[0]
			root.add_child(mesh)
		inventory.lens.level = 0
		inventory.lens.show_lens(1, Transform3D.IDENTITY, camera, 10.0)
		for frame in 8: await process_frame
		var image: Image = inventory.lens.viewport.get_texture().get_image()
		var red := Vector2.ZERO
		var green := Vector2.ZERO
		for y in range(0, image.get_height(), 8):
			for x in range(0, image.get_width(), 8):
				var c := image.get_pixel(x, y)
				if c.r > 0.5 and c.g < 0.3: red = Vector2(x, y)
				if c.g > 0.5 and c.r < 0.3: green = Vector2(x, y)
		var centre := Vector2(image.get_size()) / 2.0
		check(red != Vector2.ZERO and red.y < centre.y, "Red (above) is not in the upper half: %s" % red)
		check(green != Vector2.ZERO and green.x > centre.x, "Green (right) is not in the right half: %s" % green)
		print("MGS_VR_LENS_IMAGE red=%s green=%s" % [red, green])
	print("MGS_VR_LENS_TEST failures=%d" % failures)
	Cleanup.release(self)
	quit(1 if failures else 0)

## The PSG1 zoom: the free hand's trigger steps it while that hand is on the scope (grip editor
## region "scope", else the whole Scope part); the hand on the support no longer does, and still
## takes the rifle in two hands. Near the scope, the whole scope turns green.
func _scope_hand(gun, left: XRController3D) -> void:
	var shapes: Array = gun._scope_shapes()
	check(not shapes.is_empty(), "PSG1 has no scope region")
	var at: Transform3D = gun.gun.global_transform
	var scope: Vector3 = at * VrGrips._vector(shapes[0].p)
	_put_palm(gun, left, scope)
	check(gun.zoom_hand(gun.off_side()) and not gun.zoom_hand(gun.main_side), "Zoom not on the free hand at the scope")
	check(gun._region_at(scope) == "scope" and not gun._near_support(scope) and not gun._near_slide(scope) and not gun._near_grip(scope), "The hand on the scope grabs something else")
	gun._update_outline(scope, false)
	var lit: Array = gun.outlined
	var part := gun.parts.model.find_child("Scope", true, false) as MeshInstance3D
	check(gun.outlined_region == "scope" and lit.has(part) and part.material_overlay != null, "The scope is not lit green with the hand near it")
	gun._clear_outline()
	check(part.material_overlay == null, "The scope stays green")
	# The support: two hands as before, but no zoom.
	var support_shapes: Array = VrGrips.colliders(gun.settings.grips, "support")
	var hold: Vector3 = at * (VrGrips._vector(support_shapes[0].p) if not support_shapes.is_empty() else (gun.settings.support as Vector3))
	_put_palm(gun, left, hold)
	check(gun._near_support(hold) and gun.claims(gun.off_side()), "The support no longer takes the rifle in two hands")
	check(not gun.zoom_hand(gun.off_side()), "The hand on the support still steps the zoom")
	# Far away: nothing.
	_put_palm(gun, left, at * Vector3(0, 0, 1.0))
	check(not gun.zoom_hand(gun.off_side()), "Zoom with the hand away from the scope")
	# Back on the scope for the zoom steps.
	_put_palm(gun, left, scope)

func _put_palm(gun, left: XRController3D, target: Vector3) -> void:
	left.global_transform = Transform3D.IDENTITY
	left.global_position = target - gun._left_palm()
