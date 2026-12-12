extends SceneTree
## PAL key (vr_items.gd show_pal_shape, vr_inventory.gd set_pal_shape, vr_rig.gd VIEW_PAL_SHIFT):
## the VR card shows the shape the game has (GM_ShapeKeyState: 0 normal = yellow, 1 hot = red,
## 2 cold = cyan), read from the native view flags (MGS_VR_VIEW_PAL_HOT 2048 / _COLD 4096), on
## every PAL key model, also ones made later.

const VrItems = preload("res://vr_items.gd")
const VrRig = preload("res://vr_rig.gd")

var failures := 0

func check(condition: bool, message: String) -> void:
	if condition: return
	push_error(message)
	failures += 1

func _initialize() -> void:
	call_deferred("run")

func shown(model: Node) -> Array:
	var names := []
	for name in VrItems.PAL_SHAPES:
		var mesh := model.find_child(name, true, false) as Node3D
		if mesh != null and mesh.visible: names.append(name)
	return names

func run() -> void:
	# Native view flags -> shape (mgs_godot_vr.c packs GM_ShapeKeyState << MGS_VR_VIEW_PAL_SHIFT).
	var other := 1 | 8 | 256 | 1024
	for case in [[0, 0], [2048, 1], [4096, 2], [other, 0], [other | 2048, 1], [other | 4096, 2]]:
		check(((int(case[0]) >> VrRig.VIEW_PAL_SHIFT) & 3) == int(case[1]), "View flags %d do not give PAL shape %d" % case)
	check(VrItems.pal_shape_name(0) == "ShapeNormal" and VrItems.pal_shape_name(1) == "ShapeHot" and VrItems.pal_shape_name(2) == "ShapeCold",
		"PAL shapes are not in the game's order (normal, hot, cold)")
	check(VrItems.pal_shape_name(3) == "ShapeNormal", "An unknown shape does not fall back to normal")

	# The model: a card-sized key holding the three shapes as separate meshes.
	var items := VrItems.new()
	var model := items.item(VrItems.PAL_KEY, 1)
	check(model != null, "The PAL key model did not load")
	if model != null:
		for name in VrItems.PAL_SHAPES:
			check(model.find_child(name, true, false) is MeshInstance3D, "The PAL key model has no %s mesh" % name)
		check(model.find_child("PalKey", true, false) is MeshInstance3D, "The PAL key model has no card body")
		for shape in 3:
			VrItems.show_pal_shape(model, shape)
			check(shown(model) == [VrItems.pal_shape_name(shape)], "Shape %d shows %s" % [shape, str(shown(model))])
		model.free()

	# The inventory: models made before and after a change follow the game's shape.
	var inventory = load("res://vr_inventory.gd").new()
	var first: Node3D = inventory._make_view(0, VrItems.PAL_KEY)
	var key := first.get_child(0)
	check(shown(key) == ["ShapeNormal"], "A new PAL key is not in the normal shape")
	inventory.set_pal_shape(1)
	check(shown(key) == ["ShapeHot"], "The PAL key did not turn hot")
	inventory.set_pal_shape(2)
	check(shown(key) == ["ShapeCold"], "The PAL key did not turn cold")
	var later: Node3D = inventory._make_view(0, VrItems.PAL_KEY)
	check(shown(later.get_child(0)) == ["ShapeCold"], "A PAL key made later is not cold")
	inventory.set_pal_shape(0)
	check(shown(key) == ["ShapeNormal"] and shown(later.get_child(0)) == ["ShapeNormal"], "The PAL keys did not return to normal")
	first.free()
	later.free()
	# Without setup() its parts never joined the tree: free them with it.
	var backpack: Node = inventory.backpack
	for part in [backpack.title, backpack.page_label, backpack.hint, backpack.grid, backpack.cursor, backpack,
			inventory.beep, inventory.radar_screen, inventory.radar, inventory.ordnance_models]:
		if is_instance_valid(part) and (part as Node).get_parent() == null: (part as Node).free()
	inventory.free()
	print("PASS: vr_pal_key_test" if failures == 0 else "TEST failures=%d" % failures)
	quit(1 if failures > 0 else 0)
