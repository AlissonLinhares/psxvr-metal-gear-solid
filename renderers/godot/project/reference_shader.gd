extends RefCounted

const PACKET = preload("res://reference_packet.gdshaderinc")
const ORDER = preload("res://reference_order.gdshaderinc")

static func expanded(source: Shader) -> String:
	return source.code.replace('#include "reference_packet.gdshaderinc"', PACKET.code).replace('#include "reference_order.gdshaderinc"', ORDER.code)

static func two_sided(source: Shader) -> Shader:
	var shader := Shader.new()
	shader.code = expanded(source).replace("render_mode ", "render_mode cull_disabled, ")
	return shader

static func transparent(source: Shader) -> Shader:
	var shader := Shader.new()
	var code := expanded(source)
	code = code.replace("render_mode ", "render_mode blend_premul_alpha, depth_draw_never, ")
	code = code.replace("void vertex() {", "uniform sampler2D mask_texture : filter_nearest, repeat_disable;\nvarying flat int blend_mode;\nvoid vertex() {\n    blend_mode = int(texture(packet_texture, UV2).w);")
	code = code.replace("void vertex() {", "uniform bool gamma_blend = false;\nvoid vertex() {")
	code = code.replace("void fragment() {", """void fragment() {
    bool semi = blend_mode != 0 && reference_stp(mask_texture, UV) > 0.5;
    float gamma_scale = gamma_blend && semi ? (blend_mode == 1 ? 0.5 : (blend_mode == 4 ? 0.25 : 1.0)) : 1.0;
    ALPHA = !semi ? 1.0 : (blend_mode == 1 ? (gamma_blend ? 0.78 : 0.5) : 0.0);
    PREMUL_ALPHA_FACTOR = !semi ? 1.0 : (blend_mode == 3 ? 0.0 : (gamma_blend ? 1.0 : (blend_mode == 1 ? 0.5 : (blend_mode == 4 ? 0.25 : 1.0))));""")
	# gamma_blend (original look): the PS1 blends display values, Godot blends linear light.
	# The texel is halved or quartered before the decode, and a half blend keeps about 0.22
	# of the background's linear light (0.5 of its display value), so semi-transparent
	# faces are as dark as on the console instead of up to five times brighter.
	code = code.replace("ALBEDO = decode_display_color(encoded);", "ALBEDO = decode_display_color(encoded * gamma_scale);")
	shader.code = code
	return shader

## PSX subtraction (blend mode 3: background minus texel) cannot share the premultiplied pass:
## transparent() leaves those texels out and this pass, chained after it, subtracts them.
static func subtractive(source: Shader) -> Shader:
	var shader := Shader.new()
	var code := expanded(source)
	code = code.replace("render_mode ", "render_mode blend_sub, depth_draw_never, ")
	code = code.replace("void vertex() {", "uniform sampler2D mask_texture : filter_nearest, repeat_disable;\nvarying flat int blend_mode;\nvoid vertex() {\n    blend_mode = int(texture(packet_texture, UV2).w);")
	code = code.replace("void fragment() {", """void fragment() {
    if (blend_mode != 3 || reference_stp(mask_texture, UV) < 0.5) discard;
    ALPHA = 1.0;""")
	shader.code = code
	return shader
