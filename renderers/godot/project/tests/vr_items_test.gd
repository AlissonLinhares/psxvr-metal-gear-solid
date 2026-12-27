extends SceneTree
## VR item models (vr_items.gd): every inventory item, the tablet and the backpack load, at
## plausible real-world sizes; the tablet exposes its display rectangle.

const VrItems = preload("res://vr_items.gd")

var failures := 0

func check(condition: bool, message: String) -> void:
	if condition: return
	push_error(message)
	failures += 1

func _initialize() -> void:
	call_deferred("run")

func size_of(model: Node3D) -> Vector3:
	var box := AABB()
	var first := true
	for mesh in model.find_children("*", "MeshInstance3D", true, false):
		var aabb: AABB = (mesh as MeshInstance3D).transform * (mesh as MeshInstance3D).get_aabb()
		box = aabb if first else box.merge(aabb)
		first = false
	return box.size

func run() -> void:
	var items := VrItems.new()
	for id in VrItems.FILES:
		var model := items.item(id, 1)
		check(model != null, "Item %d did not load" % id)
		if model == null: continue
		var longest := size_of(model)[size_of(model).max_axis_index()]
		# From a capsule (2 cm) to the mine detector (about 1.1 m).
		check(longest > 0.012 and longest < 1.5, "Item %d size not real-world: %f" % [id, longest])
		model.free()
	# Optical disc: printed surfaces keep their atlas, the case is clear, the lid is hinged.
	var disc := items.item(20, 1)
	if disc != null:
		for name in ["CoverInsert", "BackInlay", "DiscLabel", "CodecNote"]:
			var printed := disc.find_child(name, true, false) as MeshInstance3D
			var material: StandardMaterial3D = printed.material_override as StandardMaterial3D if printed != null else null
			check(material != null and material.albedo_texture != null and material.resource_name == "DiscPrint",
				"Disc %s lost its printed texture" % name)
		var lid := disc.find_child("Lid", true, false) as MeshInstance3D
		var clear: StandardMaterial3D = lid.material_override as StandardMaterial3D if lid != null else null
		check(clear != null and clear.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA, "Disc case is not clear")
		var tray := disc.find_child("Tray", true, false) as MeshInstance3D
		check(tray != null and tray.material_override is StandardMaterial3D and (tray.material_override as StandardMaterial3D).albedo_texture != null
			and (tray.material_override as StandardMaterial3D).resource_name != "DiscPrint", "Disc tray should use the palette")
		disc.free()
	# Cigarette pack: printed sides, foil and filter ends from the palette. Gas mask: clear lenses.
	for own in [[0, "PackPrint", "CigsPrint", "Cigs"], [7, "Lenses", "MaskLens", "GasMask"]]:
		var model := items.item(own[0], 1)
		if model == null: continue
		var special := model.find_child(own[1], true, false) as MeshInstance3D
		var material: StandardMaterial3D = special.material_override as StandardMaterial3D if special != null else null
		check(material != null and material.resource_name == own[2], "%s lost its own material" % own[1])
		if material != null and own[2] == "CigsPrint": check(material.albedo_texture != null, "Cigarette pack lost its print")
		if material != null and own[2] == "MaskLens":
			check(material.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA, "Gas mask lenses are not clear")
		var rest := model.find_child(own[3], true, false) as MeshInstance3D
		var palette: StandardMaterial3D = rest.material_override as StandardMaterial3D if rest != null else null
		check(palette != null and palette.albedo_texture != null and palette.resource_name == "", "%s should use the palette" % own[3])
		model.free()
	var tablet := items.load_model(VrItems.TABLET, 1)
	check(tablet != null, "Tablet did not load")
	if tablet != null:
		var screen := VrItems.tablet_screen(tablet)
		check(not screen.is_empty(), "Tablet screen markers missing")
		if not screen.is_empty():
			var half: Vector2 = screen.half
			check(absf(half.x / half.y - 71.0 / 54.0) < 0.02, "Tablet screen is not the radar's 71:54")
		tablet.free()
	var backpack := items.load_model(VrItems.BACKPACK, 1)
	check(backpack != null and size_of(backpack).y > 0.4, "Backpack missing or not real size")
	if backpack != null: backpack.free()
	print("PASS: vr_items_test" if failures == 0 else "TEST failures=%d" % failures)
	quit(1 if failures > 0 else 0)
