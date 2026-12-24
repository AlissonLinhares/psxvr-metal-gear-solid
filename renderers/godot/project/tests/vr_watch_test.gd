extends SceneTree
## Wrist watch (vr_watch.gd): bars stay inside the display as the maximum life grows, O2 and
## boss bars come and go, and the watch builds on a glove or on a bare controller.
## With MGS_VR_WATCH_PREVIEW=<dir> (and a real renderer) it also saves the face as PNGs.

const Watch = preload("res://vr_watch.gd")
var failures := 0

func check(condition: bool, message: String) -> void:
	if condition: return
	push_error(message)
	failures += 1

func _initialize() -> void:
	call_deferred("run")

func bar(kind: int, value: int, maximum: int, rest: int = -1, name: String = "") -> Dictionary:
	return {"kind": kind, "value": value, "maximum": maximum, "rest": value if rest < 0 else rest,
		"name": name if not name.is_empty() else ("LIFE" if kind == 1 else "O2" if kind == 2 else "BOSS"), "damage": 0}

func run() -> void:
	# Normalisation: the same half life reads 50% at any capacity; capacity shows as cells.
	var small: Dictionary = Watch.bar_view(bar(1, 256, 512))
	var full: Dictionary = Watch.bar_view(bar(1, 512, 1024))
	check(is_equal_approx(small.ratio, 0.5) and is_equal_approx(full.ratio, 0.5), "Life is not normalised to its maximum")
	check(small.cells == 4 and full.cells == 8, "Cells do not follow the life capacity: %d %d" % [small.cells, full.cells])
	var hurt: Dictionary = Watch.bar_view(bar(1, 300, 1024, 700))
	check(hurt.rest > hurt.ratio and hurt.percent == 29, "Damage trail or percent wrong")
	var broken: Dictionary = Watch.bar_view({"kind": 1, "value": 5000, "maximum": 0})
	check(broken.ratio <= 1.0 and broken.cells >= 1, "Invalid bars are not clamped")

	var hand := Node3D.new()
	root.add_child(hand)
	var head := Node3D.new()
	root.add_child(head)
	head.position = Vector3(0, 0.4, 0)
	var watch = Watch.new()
	check(watch.setup(1, hand, head).is_empty(), "Watch setup failed")
	check(watch.get_parent() == hand, "Watch without a glove skeleton is not on the hand")
	# The Blender model (vr_item_watch.glb): case, bezel, screws, markings, glass, screen, strap...
	var meshes: Array = watch.find_children("*", "MeshInstance3D", true, false)
	check(meshes.size() >= 10, "Watch model is incomplete: %d meshes" % meshes.size())
	for part in ["Case", "Bezel", "Screws", "Glass", "StrapHoles", "StrapBuckle", "Buckle"]:
		check(watch.find_child(part, true, false) is MeshInstance3D, "Watch model has no %s" % part)
	var screen := watch.find_child("Screen", true, false) as MeshInstance3D
	check(screen != null and screen.material_override == watch.screen_material, "Live display not on the model's Screen")
	if screen != null:
		var box: AABB = screen.get_aabb()
		check(absf(box.size.x - Watch.SCREEN.x) < 0.0005 and absf(box.size.z - Watch.SCREEN.y) < 0.0005
			and absf(box.position.y - Watch.SCREEN_HEIGHT) < 0.0003, "Screen size or height wrong: %s" % box)
		# UV: v = 0 at 12 o'clock (-Z), u = 0 at 9 o'clock (-X).
		var arrays := screen.mesh.surface_get_arrays(0)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		for i in points.size():
			var expected := Vector2((points[i].x / Watch.SCREEN.x) + 0.5, (points[i].z / Watch.SCREEN.y) + 0.5)
			check(uvs[i].distance_to(expected) < 0.01, "Screen UV %s at %s, expected %s" % [uvs[i], points[i], expected])
	for mesh in meshes:
		check(mesh.layers == 1 and mesh.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "%s not on the VR layer or casts shadows" % mesh.name)

	var display = watch.display
	watch.set_status({"active": true, "bars": [bar(1, 640, 768, 700)]}, true)
	check(display.oxygen.is_empty() and display.bosses.is_empty(), "O2 or boss shown without their bars")
	await _frame(watch, "explore")
	watch.set_status({"active": true, "bars": [bar(1, 300, 1024, 420), bar(2, 380, 1024), bar(0, 410, 1024, -1, "REVOLVER OCELOT")]}, true)
	check(not display.oxygen.is_empty() and display.bosses.size() == 1, "O2 or boss bar missing")
	check(display.bosses[0].name == "REVOLVER OCELOT", "Boss name lost")
	await _frame(watch, "boss")
	# The rounds in the place of the time while a gun is in a hand (vr_firearm.gd ammo_status).
	check(not display.shows_guns(), "Rounds shown with no gun")
	var gun := func(rounds: int, capacity: int, side: String = "right", endless: bool = false) -> Dictionary:
		return {"rounds": rounds, "capacity": capacity, "endless": endless, "side": side}
	for entry in [[gun.call(6, 6), "6/6", display.GREEN], [gun.call(26, 26), "26/26", display.GREEN], [gun.call(6, 26), "6/26", display.YELLOW],
			[gun.call(1, 6), "1/6", display.YELLOW], [gun.call(0, 6), "0/6", display.RED], [gun.call(1, 1), "1/1", display.GREEN], [gun.call(1, 1, "left", true), "\u221e", display.GREEN]]:
		watch.set_guns([entry[0]])
		check(display.shows_guns() and display.gun_text(entry[0]) == entry[1] and display.gun_color(entry[0]) == entry[2], "%s shown as %s" % [entry[1], display.gun_text(entry[0])])
		# From x = 58, clear of the date and the status (from about 308 px).
		var wide: float = display.font.get_string_size(entry[1], HORIZONTAL_ALIGNMENT_LEFT, -1, display.GUN_SIZE).x
		check(wide <= 245.0, "%s is %.0f px wide" % [entry[1], wide])
	check(42.0 + display.font.get_string_size("26/26", HORIZONTAL_ALIGNMENT_LEFT, -1, display.TWO_GUNS_SIZE).x <= 245.0, "Two guns reach the date")
	check(display.font.has_char(0x221e), "The font has no infinity sign")
	for shown in [["6_6", [gun.call(6, 6)]], ["26_26", [gun.call(26, 26)]], ["0_6", [gun.call(0, 6)]], ["endless", [gun.call(1, 1, "right", true)]],
			["two_guns", [gun.call(13, 13, "left"), gun.call(26, 26)]]]:
		watch.set_guns(shown[1])
		await _frame(watch, shown[0])
	watch.set_status({"active": false, "bars": []}, false)
	check(not display.shows_guns(), "The rounds stay under menus")
	watch.set_guns([])
	watch.set_status({"active": true, "bars": []}, true)
	check(not display.shows_guns(), "The time did not come back")
	watch.set_status({"active": true, "bars": [bar(1, 1024, 1024), bar(0, 1, 2, -1, "A"), bar(0, 1, 2, -1, "B"), bar(0, 1, 2, -1, "C")]}, true)
	check(display.bosses.size() == 2 and display.oxygen.is_empty(), "Boss bars not limited to two or O2 kept")
	watch.set_status({"active": false, "bars": []}, false)
	check(not display.life.is_empty() and not display.hud, "Menus should keep the last life, dimmed")
	await _frame(watch, "standby")
	for frame in 30: watch._process(1.0 / 90.0)
	check(watch.brightness > 0.0, "Watch never lit")

	# The content turned on the glass: all of it stays on the octagon, and it is not shrunk when straight.
	var glass := Vector2(Watch.DISPLAY_SIZE) * 0.5
	check(Watch.Display.fit(0.0) == 1.0, "The straight content is shrunk")
	for degrees in range(-int(Watch.CONTENT_TURN), int(Watch.CONTENT_TURN) + 1, 5):
		var size: float = Watch.Display.fit(deg_to_rad(degrees))
		check(size > 0.7, "Content turned %d degrees shrinks to %.2f" % [degrees, size])
		for corner: Vector2 in Watch.Display.CONTENT:
			var at := ((corner - glass).rotated(deg_to_rad(degrees)) * size).abs()
			check(at.x < glass.x + 0.1 and at.y < glass.y + 0.1 and at.x + at.y < glass.x + glass.y - Watch.Display.CUT + 0.1, "Content cut at %s, turned %d degrees" % [corner, degrees])
	# Only with a gun in that hand and its switch on; upright for the player, never past the limit, and back.
	var limit := deg_to_rad(Watch.CONTENT_TURN)
	watch.transform = Transform3D.IDENTITY
	head.transform = Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0, 0.4, 0))
	var settle := func(roll: float, gun: String) -> float:
		watch.transform.basis = Basis(Vector3.UP, roll)
		watch.supported_gun = gun
		for frame in 180: watch._process(1.0 / 90.0)
		return watch.display.turn
	check(absf(settle.call(0.0, "weapon/famas")) < 0.01, "An upright watch turns its content")
	check(absf(float(settle.call(0.35, "weapon/famas")) - 0.35) < 0.01, "A watch rolled 20 degrees shows its content at %.2f" % display.turn)
	settle.call(0.35 + deg_to_rad(3.0), "weapon/famas")
	check(absf(display.turn - 0.35) < 0.01, "The content trembles with the hand")
	check(is_equal_approx(settle.call(1.2, "weapon/famas"), limit), "The content turned past its limit: %.2f" % display.turn)
	check(is_equal_approx(settle.call(-1.2, "weapon/famas"), -limit), "The content turned past its limit: %.2f" % display.turn)
	check(settle.call(-1.2, "") == 0.0, "The content stays turned without a gun")
	Watch.turn_content = false
	check(settle.call(1.2, "weapon/famas") == 0.0, "The content turns with its switch off")
	Watch.turn_content = true

	hand.free()
	head.free()
	print("PASS: vr_watch_test" if failures == 0 else "TEST failures=%d" % failures)
	quit(failures)

func _frame(watch: Node3D, label: String) -> void:
	watch._process(1.0 / 30.0)
	watch.display.queue_redraw()
	watch.display_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	await process_frame
	# The headless dummy renderer never emits frame_post_draw.
	if DisplayServer.get_name() == "headless": return
	await RenderingServer.frame_post_draw
	var directory := OS.get_environment("MGS_VR_WATCH_PREVIEW")
	if directory.is_empty(): return
	var image: Image = watch.display_viewport.get_texture().get_image()
	if image != null: image.save_png(directory.path_join("vr_watch_%s.png" % label))
