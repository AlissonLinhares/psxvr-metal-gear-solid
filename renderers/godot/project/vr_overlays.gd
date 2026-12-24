extends Node3D
## What the game draws only on the flat window, redrawn for the headset:
##  - whole-screen flashes (okajima/stgfd_io.c, the stun grenade): a quad over the eyes with the
##    same colour and the same PSX blending (additive);
##  - poison gas (takabe/gas_efct.c, e.g. the trap after the last PAL key in s16d): the same
##    additive colour over each eye, from its middle value to its rim value;
##  - texts printed beside objects (game/item.c: an item's name, "FULL", "GET WEAPON FIRST"):
##    a billboard text at the object, always on top like the original, with its black shadow.
## The native side reports both each game tick (mgs_godot_vr.c VrState: tint, labels).

const NATIVE_TO_GODOT := Vector3(0.001, -0.001, -0.001)
const LABELS := 4
## Byte offset of the gas in the VR state (mgs_godot_vr.c VrState.gas).
const GAS_OFFSET := 688
## Where the game's ring reaches its rim colour: 230 pixels from the middle, seen from 320.
const GAS_RIM := 230.0 / 320.0
const GAS_SHADER := "shader_type spatial; render_mode unshaded, blend_add, depth_test_disabled, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled; " + \
	"uniform vec3 middle : source_color = vec3(0.0); uniform vec3 rim : source_color = vec3(0.0); uniform float rim_at = 0.71875; " + \
	"void fragment() { ALBEDO = mix(middle, rim, clamp(length(VERTEX.xy / -VERTEX.z) / rim_at, 0.0, 1.0)); }"
## Native style: 0 = message rising after a pick-up, 1 = name tag shown near the item.
const RISE := 0.32
const TAG_HEIGHT := 0.42

var layer := 1
var head: Node3D
var flash: MeshInstance3D
var flash_material: StandardMaterial3D
var gas: MeshInstance3D
var gas_material: ShaderMaterial
var gas_middle := 0
var gas_rim := 0
var labels: Array[Label3D] = []
var tint := 0
var label_data: Array = []

func setup(visual_layer: int, eye: Node3D) -> void:
	layer = visual_layer
	head = eye
	top_level = true
	flash_material = StandardMaterial3D.new()
	flash_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flash_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	flash_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flash_material.no_depth_test = true
	flash_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	flash_material.render_priority = 120
	var quad := QuadMesh.new()
	quad.size = Vector2(4.0, 4.0)
	flash = MeshInstance3D.new()
	flash.name = "ScreenFlash"
	flash.mesh = quad
	flash.material_override = flash_material
	flash.layers = layer
	flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	flash.position = Vector3(0, 0, -0.2)
	flash.visible = false
	eye.add_child(flash)
	gas_material = ShaderMaterial.new()
	gas_material.shader = Shader.new()
	gas_material.shader.code = GAS_SHADER
	gas_material.set_shader_parameter("rim_at", GAS_RIM)
	# Before the gas mask's black rim (vr_vision.gd, 90): the gas must not light it.
	gas_material.render_priority = 80
	gas = MeshInstance3D.new()
	gas.name = "Gas"
	gas.mesh = quad
	gas.material_override = gas_material
	gas.layers = layer
	gas.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gas.position = Vector3(0, 0, -0.2)
	gas.visible = false
	eye.add_child(gas)
	for index in LABELS:
		var label := Label3D.new()
		label.name = "ObjectLabel%d" % index
		label.layers = layer
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.fixed_size = true
		label.pixel_size = 0.0007
		label.font_size = 40
		label.outline_size = 10
		label.outline_modulate = Color(0.004, 0.004, 0.004)
		label.no_depth_test = true
		label.render_priority = 110
		label.outline_render_priority = 109
		label.shaded = false
		label.double_sided = true
		label.visible = false
		add_child(label)
		labels.append(label)

## state: the VrState payload; offset: where the tint starts (404).
func read_state(payload: PackedByteArray, offset: int) -> void:
	tint = 0
	label_data = []
	gas_middle = 0
	gas_rim = 0
	if payload.size() >= GAS_OFFSET + 8:
		gas_middle = payload.decode_u32(GAS_OFFSET)
		gas_rim = payload.decode_u32(GAS_OFFSET + 4)
	if payload.size() < offset + 8: return
	tint = payload.decode_u32(offset)
	var count := mini(payload.decode_s32(offset + 4), LABELS)
	for index in count:
		var at := offset + 8 + index * 44
		if payload.size() < at + 44: break
		var text := payload.slice(at + 20, at + 44).get_string_from_ascii()
		label_data.append({
			"position": Vector3(payload.decode_s32(at), payload.decode_s32(at + 4), payload.decode_s32(at + 8)) * NATIVE_TO_GODOT,
			"color": payload.decode_u32(at + 12), "style": payload.decode_u32(at + 16), "text": text})

static func native_color(rgb: int) -> Color:
	return Color((rgb & 255) / 255.0, ((rgb >> 8) & 255) / 255.0, ((rgb >> 16) & 255) / 255.0)

func update(visible_world: bool, up: Vector3) -> void:
	gas.visible = visible_world and (gas_middle >> 24) != 0
	if gas.visible:
		gas_material.set_shader_parameter("middle", native_color(gas_middle))
		gas_material.set_shader_parameter("rim", native_color(gas_rim))
	var rgb := native_color(tint)
	flash.visible = visible_world and tint != 0 and (rgb.r + rgb.g + rgb.b) > 0.0
	if flash.visible:
		var mode := (tint >> 24) & 255
		# PSX rates: 0 = half and half, 1 = add, 2 = subtract, 3 = add a quarter.
		flash_material.blend_mode = BaseMaterial3D.BLEND_MODE_SUB if mode == 2 else BaseMaterial3D.BLEND_MODE_ADD
		flash_material.albedo_color = Color(rgb.r * (0.25 if mode == 3 else 1.0), rgb.g * (0.25 if mode == 3 else 1.0), rgb.b * (0.25 if mode == 3 else 1.0))
		if mode == 0:
			flash_material.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
			flash_material.albedo_color = Color(rgb.r, rgb.g, rgb.b, 0.5)
	for index in LABELS:
		var label := labels[index]
		if not visible_world or index >= label_data.size() or label_data[index].text.is_empty():
			label.visible = false
			continue
		var data: Dictionary = label_data[index]
		var color: int = data.color
		label.modulate = Color((color & 255) / 255.0, ((color >> 8) & 255) / 255.0, ((color >> 16) & 255) / 255.0)
		label.text = data.text
		label.global_position = data.position + up * (TAG_HEIGHT if data.style == 1 else RISE)
		label.visible = true
