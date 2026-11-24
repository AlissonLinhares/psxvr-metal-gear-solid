extends RefCounted
## VR models for the inventory items, the radar tablet and the backpack (original models from
## assets/vr_models/blender/items/items.py, real-world size, palette-textured like the VR guns).
## Item ids follow vr_inventory.gd ITEM_NAMES.

## Items the game has its own 3D model for (cigarettes, cardboard boxes) are left out: the
## inventory shows the game's model, loaded from the player's own disc. Goggles and gas mask
## use our versions (requested by the user in the review).
const FILES := {
	1: "scope", 5: "nvg", 6: "thermal", 7: "gas_mask",
	8: "body_armor", 9: "ketchup", 10: "stealth", 11: "bandana", 12: "camera", 13: "ration",
	14: "medicine", 15: "diazepam", 16: "pal_key", 17: "card", 18: "time_bomb", 19: "mine_detector",
	20: "disc", 21: "rope", 22: "handkerchief", 23: "suppressor",
}
const TABLET := "tablet"
const BACKPACK := "backpack"

var _materials: Dictionary = {}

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
		mesh.material_override = material
		mesh.layers = layer
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return model

## Tablet display rectangle in the tablet's frame: centre and half size (x, y).
static func tablet_screen(model: Node3D) -> Dictionary:
	var centre := model.find_child("Screen", true, false) as Node3D
	var corner := model.find_child("ScreenSize", true, false) as Node3D
	if centre == null or corner == null: return {}
	return {"centre": centre.position, "half": Vector2(absf(corner.position.x - centre.position.x), absf(corner.position.y - centre.position.y)),
		"normal": Vector3(0, 0, -1)}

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
