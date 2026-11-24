shader_type spatial;
render_mode unshaded, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled, fog_disabled;
// Laser probe (vr_laser.gd): a few pixels seen from the laser itself; writes how far away the
// first surface is, as a part of the beam length.

uniform sampler2D depth_texture : hint_depth_texture, filter_nearest, repeat_disable;
uniform float beam_length = 30.0;

void vertex() {
	POSITION = vec4(VERTEX.xy * 2.0, 1.0, 1.0);
}

void fragment() {
	float depth = textureLod(depth_texture, SCREEN_UV, 0.0).r;
	vec4 view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	float part = depth <= 0.0 ? 1.0 : clamp(-view.z / view.w / beam_length, 0.0, 1.0);
	ALBEDO = vec3(part);
	ALPHA = 1.0;
}
