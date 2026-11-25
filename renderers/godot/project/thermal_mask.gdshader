shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled;
uniform float heat : hint_range(0.0, 1.0) = 1.0;
// The headset draws the heat into its own colour (vr_thermal_effect.gd); bit 16 is VR_LAYER.
const uint VR_LAYER = 65536u;
void vertex() {
	POSITION = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(VERTEX, 1.0));
	// Just in front of the mesh it copies (reverse depth), so the copy wins.
	if ((CAMERA_VISIBLE_LAYERS & VR_LAYER) != 0u) POSITION.z *= 1.003;
}
void fragment() {
	float value = heat * (0.65 + 0.35 * abs(dot(normalize(NORMAL), normalize(VIEW))));
	ALBEDO = vec3((CAMERA_VISIBLE_LAYERS & VR_LAYER) != 0u ? 1000.0 * (1.0 + value) : value);
}
