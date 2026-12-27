extends RefCounted
## VR models for the inventory items, the radar tablet and the backpack (original models from
## assets/vr_models/blender/items/items.py, real-world size, palette-textured like the VR guns).
## Item ids follow vr_inventory.gd ITEM_NAMES.

const VrGrips = preload("res://vr_grips.gd")

## Every item uses our own model (the user asked for the new assets only, no game models).
const FILES := {
	0: "cigs", 1: "scope", 2: "box_a", 3: "box_b", 4: "box_c", 5: "nvg", 6: "thermal", 7: "gas_mask",
	8: "body_armor", 9: "ketchup", 10: "stealth", 11: "bandana", 12: "camera", 13: "ration",
	14: "medicine", 15: "diazepam", 16: "pal_key", 17: "card", 18: "time_bomb", 19: "mine_detector",
	20: "disc", 21: "rope", 22: "handkerchief", 23: "suppressor",
}
## Items without their own entry in vr_grips.json yet borrow a similar item's hand pose.
const GRIP_FALLBACK := {"cigs": "ration", "box_a": "body_armor", "box_b": "body_armor", "box_c": "body_armor"}
const TABLET := "tablet"
const BACKPACK := "backpack"

var _materials: Dictionary = {}

## vr_grips.json key for an item's hand pose ("item/<model>"), the fallback item's when the
## model has no pose of its own yet.
static func grip_key(id: int) -> String:
	var file: String = FILES.get(id, "")
	var key := "item/" + file
	if VrGrips.has_pose(key, "right") or not GRIP_FALLBACK.has(file): return key
	return "item/" + String(GRIP_FALLBACK[file])

static func has_model(id: int) -> bool:
	return FILES.has(id)

## The item's model (Node3D, real size, origin where the hand holds it) or null.
func item(id: int, layer: int) -> Node3D:
	return load_model(FILES[id], layer) if FILES.has(id) else null

## Any model from items.py by name ("tablet", "backpack", ...).
func load_model(name: String, layer: int) -> Node3D:
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	if document.append_from_file("res://vr_models/items/vr_item_%s.glb" % name, state) != OK: return null
	var model := document.generate_scene(state) as Node3D
	if model == null: return null
	var material := _material(name)
	for mesh in model.find_children("*", "MeshInstance3D", true, false):
		var own := _own_material(mesh)
		mesh.material_override = own if own != null else material
		mesh.layers = layer
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return model

## The card key's model holds one label per level (meshes "Level1".."Level7", items.py
## keycard): shows the one for the level the player owns (GM_Items[IT_Card]).
const CARD := 17
## The handkerchief (Sniper Wolf's): holstered, the dogs take it as equipped.
const HANDKERCHIEF := 22
const CARD_LEVELS := 7
static func show_card_level(model: Node, level: int) -> void:
	var shown := clampi(level, 1, CARD_LEVELS)
	for index in range(1, CARD_LEVELS + 1):
		var label := model.find_child("Level%d" % index, true, false) as Node3D
		if label != null: label.visible = index == shown

## The PAL key's model holds its three shapes (meshes "ShapeNormal", "ShapeHot", "ShapeCold",
## items.py pal_key): shows the one the game has now. Shape numbers are the game's
## GM_ShapeKeyState (menu/item.c): 0 normal (yellow), 1 hot (red), 2 cold (cyan).
const PAL_KEY := 16
const PAL_SHAPES := ["ShapeNormal", "ShapeHot", "ShapeCold"]
static func pal_shape_name(shape: int) -> String:
	return PAL_SHAPES[shape] if shape >= 0 and shape < PAL_SHAPES.size() else PAL_SHAPES[0]

static func show_pal_shape(model: Node, shape: int) -> void:
	var shown := pal_shape_name(shape)
	for name in PAL_SHAPES:
		var mesh := model.find_child(name, true, false) as Node3D
		if mesh != null: mesh.visible = name == shown

## Tablet display rectangle in the tablet's frame: centre and half size (x, y).
static func tablet_screen(model: Node3D) -> Dictionary:
	var centre := model.find_child("Screen", true, false) as Node3D
	var corner := model.find_child("ScreenSize", true, false) as Node3D
	if centre == null or corner == null: return {}
	return {"centre": centre.position, "half": Vector2(absf(corner.position.x - centre.position.x), absf(corner.position.y - centre.position.y)),
		"normal": Vector3(0, 0, -1)}

## Surfaces that keep a material of their own instead of the palette (items.py marks them
## own_material): the optical disc's printed inserts, label and note ("DiscPrint", texture in the
## .glb) and its clear jewel case ("DiscCaseClear", made transparent here: glTF transmission is
## not imported). Likewise the cigarette pack's print ("CigsPrint") and the gas mask's tinted
## lenses ("MaskLens").
const OWN_MATERIALS := ["DiscPrint", "DiscCaseClear", "CigsPrint", "MaskLens"]

func _own_material(mesh: MeshInstance3D) -> Material:
	var imported := mesh.get_active_material(0)
	if imported == null or not OWN_MATERIALS.has(imported.resource_name): return null
	var key := "own/" + imported.resource_name
	if _materials.has(key): return _materials[key]
	var material: StandardMaterial3D
	if imported.resource_name == "DiscCaseClear":
		material = StandardMaterial3D.new()
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.albedo_color = Color(0.86, 0.92, 0.94, 0.14)
		material.roughness = 0.06
		material.metallic_specular = 0.8
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
	elif imported.resource_name == "MaskLens":
		material = StandardMaterial3D.new()
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.albedo_color = Color(0.05, 0.08, 0.07, 0.55)
		material.roughness = 0.05
		material.metallic_specular = 0.8
	else:
		material = imported.duplicate() as StandardMaterial3D
		if material == null: material = StandardMaterial3D.new()
		material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		material.metallic = 0.0
		material.roughness = 0.62
	material.resource_name = imported.resource_name
	_materials[key] = material
	return material

func _material(name: String) -> StandardMaterial3D:
	if _materials.has(name): return _materials[name]
	var material := StandardMaterial3D.new()
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	material.albedo_texture = _texture("res://vr_models/items/vr_item_%s_albedo.png" % name)
	material.roughness_texture = _texture("res://vr_models/items/vr_item_%s_roughness.png" % name)
	material.roughness = 1.0
	material.metallic_texture = _texture("res://vr_models/items/vr_item_%s_metallic.png" % name)
	material.metallic = 1.0
	_materials[name] = material
	return material

static func _texture(path: String) -> Texture2D:
	var image := Image.load_from_file(ProjectSettings.globalize_path(path))
	if image == null: return null
	return ImageTexture.create_from_image(image)
