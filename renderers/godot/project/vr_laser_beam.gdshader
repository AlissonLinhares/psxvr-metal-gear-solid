shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, fog_disabled;
// Laser beam (vr_laser.gd): ends at the distance the probe measured.

uniform sampler2D probe : filter_nearest, repeat_disable;
uniform float tube_length = 30.0;
uniform vec3 colour : source_color = vec3(1.0, 0.06, 0.04);

varying float part;

void vertex() {
	part = VERTEX.y / tube_length + 0.5;
}

void fragment() {
	if (part > textureLod(probe, vec2(0.5), 0.0).r) discard;
	ALBEDO = colour * 0.55;
}
