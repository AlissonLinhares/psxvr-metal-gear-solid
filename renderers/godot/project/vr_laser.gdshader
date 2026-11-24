shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, depth_test_disabled, cull_front, shadows_disabled, fog_disabled;
// Laser dot (vr_laser.gd): drawn on a sleeve around the beam, it lights the scene surface the
// beam reaches, read from the depth texture, at the distance the probe measured.

uniform sampler2D depth_texture : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D probe : filter_nearest, repeat_disable;
uniform vec3 beam_from;
uniform vec3 beam_dir;
uniform float beam_length = 30.0;
uniform float start_gap = 0.1;
uniform float dot_size = 0.004;
uniform vec3 colour : source_color = vec3(1.0, 0.05, 0.03);

void fragment() {
	float depth = textureLod(depth_texture, SCREEN_UV, 0.0).r;
	vec4 view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	vec3 world = (INV_VIEW_MATRIX * vec4(view.xyz / view.w, 1.0)).xyz;
	vec3 offset = world - beam_from;
	float along = dot(offset, beam_dir);
	float hit = textureLod(probe, vec2(0.5), 0.0).r * beam_length;
	if (depth <= 0.0 || along < start_gap || along > beam_length) discard;
	// Only the first surface: what is seen past it belongs to the wall behind.
	if (abs(along - hit) > 0.03 + hit * 0.02) discard;
	// A little wider far away, so it stays visible.
	float radius = dot_size + along * 0.0014;
	float away = length(offset - beam_dir * along) / radius;
	float core = 1.0 - smoothstep(0.55, 1.0, away);
	float halo = exp(-away * away * 0.9) * 0.45;
	if (core + halo < 0.01) discard;
	ALBEDO = colour * (core * 1.6 + halo) + vec3(0.9, 0.5, 0.45) * (1.0 - smoothstep(0.0, 0.5, away)) * core;
}
