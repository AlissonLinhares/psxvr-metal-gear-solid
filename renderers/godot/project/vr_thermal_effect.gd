extends "night_vision_effect.gd"
## Thermal vision for the headset. The flat thermal effect reads a heat mask captured from one
## camera; here each eye draws the hot meshes itself (thermal_mask.gdshader writes heat far above
## scene colour for cameras that see the VR layer) and this pass colours what it finds.

const VR_COMPUTE = """#version 450
layout(local_size_x=8, local_size_y=8) in;
layout(rgba16f, set=0, binding=0) uniform image2D image;
layout(push_constant, std430) uniform Params { vec4 tint_gain; vec4 display; vec4 clock; vec4 hot; };
void main() {
    ivec2 pixel = ivec2(gl_GlobalInvocationID.xy);
    ivec2 extent = imageSize(image);
    if (any(greaterThanEqual(pixel, extent))) return;
    vec4 color = imageLoad(image, pixel);
    // Antialiased edges hold part of the heat: anything far above scene colour is hot.
    bool is_hot = color.r > 100.0;
    float heat = is_hot ? clamp(color.r / 1000.0 - 1.0, 0.35, 1.0) : 0.0;
    float brightness = pow(max(max(color.r, color.g), max(color.b, 0.0)) + display.x, display.y);
    vec3 cold = tint_gain.rgb * min(brightness * tint_gain.w, 1.0);
    vec3 thermal = is_hot ? mix(cold, hot.rgb, pow(heat, hot.w)) : cold;
    vec2 uv = (vec2(pixel) + 0.5) / vec2(extent);
    float line = 0.5 + 0.5 * cos(uv.y * display.w * 6.2831853);
    color.rgb = max(vec3(0.0), thermal * (1.0 - line * display.z));
    imageStore(image, pixel, color);
}
"""

var hot_tint := Color(1.0, 0.95, 0.65)
var heat_curve := 0.7

func _init() -> void:
	super()
	tint = Color(0.5, 0.12, 0.08)
	gain = 0.6
	black_lift = 0.015

func active_mode() -> int:
	return 2

func compute_source() -> String:
	return VR_COMPUTE

func pack_parameters(tick: int) -> PackedByteArray:
	var values := super(tick)
	var color := hot_tint.srgb_to_linear()
	values.append_array(PackedFloat32Array([color.r, color.g, color.b, heat_curve]).to_byte_array())
	return values
