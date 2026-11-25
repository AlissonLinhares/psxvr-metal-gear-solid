shader_type spatial;
// Fire, smoke and muzzle flames of vr_effects.gd: procedural, no textures.
render_mode unshaded, blend_premul_alpha, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

// 0 fireball, 1 smoke, 2 muzzle star (facing), 3 muzzle flame (along the barrel), 4 streak
uniform int kind = 0;
uniform float age = 0.0; // 0..1
uniform float seed = 0.0;
uniform float strength = 1.0;
uniform bool billboard = true;

void vertex() {
	if (billboard) {
		float size = length(MODEL_MATRIX[0].xyz);
		MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
			INV_VIEW_MATRIX[0] * size, INV_VIEW_MATRIX[1] * size, INV_VIEW_MATRIX[2] * size, MODEL_MATRIX[3]);
	}
}

float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(cell), hash(cell + vec2(1.0, 0.0)), f.x),
		mix(hash(cell + vec2(0.0, 1.0)), hash(cell + vec2(1.0, 1.0)), f.x), f.y);
}

float turbulence(vec2 p) {
	return noise(p) * 0.5 + noise(p * 2.1 + 7.3) * 0.3 + noise(p * 4.3 + 19.7) * 0.2;
}

// Black body ramp: dark red, orange, yellow, nearly white.
vec3 fire_color(float heat) {
	return vec3(smoothstep(0.0, 0.35, heat), pow(smoothstep(0.1, 1.15, heat), 1.8) * 0.75, pow(smoothstep(0.5, 1.4, heat), 2.0) * 0.6);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float radius = length(p);
	vec3 color = vec3(0.0);
	float light = 0.0; // emitted
	float cover = 0.0; // hides what is behind
	if (kind == 0) {
		float n = turbulence(p * 2.2 + seed + vec2(0.0, age * 1.2));
		float body = smoothstep(0.0, 0.3, 1.0 - radius - (1.0 - n) * 0.35) * smoothstep(1.0, 0.8, radius);
		body *= smoothstep(age - 0.15, age + 0.35, n + 0.25);
		float heat = (1.1 - age * 1.1) * (0.1 + n * 1.35) * (1.1 - radius * 0.5);
		color = mix(vec3(0.035, 0.03, 0.028), fire_color(heat) * 1.6, smoothstep(0.1, 0.5, heat));
		cover = body * (1.0 - smoothstep(0.6, 1.0, age));
		light = cover;
	} else if (kind == 1) {
		float n = turbulence(p * 2.0 + seed - vec2(0.0, age * 0.5));
		float body = smoothstep(0.0, 0.45, 1.0 - radius - (1.0 - n) * 0.35) * smoothstep(1.0, 0.75, radius);
		float shade = 0.06 + n * 0.16 + (0.5 - UV.y) * 0.04;
		color = vec3(shade * 1.04, shade, shade * 0.96);
		cover = body * strength * (1.0 - age) * smoothstep(0.0, 0.08, age);
		light = cover;
	} else if (kind == 2) {
		float angle = atan(p.y, p.x);
		float spikes = 0.35 + 0.65 * pow(abs(sin(angle * 2.5 + seed)), 5.0) * (0.5 + 0.5 * noise(vec2(angle * 3.0, seed)));
		float n = turbulence(p * 3.0 + seed);
		float glow = clamp(1.0 - radius / (spikes * (0.6 + n * 0.5)), 0.0, 1.0);
		float heat = glow * 1.5 * (1.0 - age * 0.5);
		light = pow(glow, 1.4) * strength * (1.0 - age);
		color = fire_color(heat + 0.1) * 1.4;
	} else if (kind == 3) {
		// UV.y: 0 at the muzzle, 1 at the tip.
		float n = turbulence(vec2(p.x * 2.5, UV.y * 4.0 - age * 3.0) + seed);
		float width = sin(pow(UV.y, 0.55) * PI) * 0.75 + 0.05;
		float glow = clamp(1.0 - abs(p.x) / max(width * (0.5 + n * 0.8), 0.01), 0.0, 1.0);
		glow *= 1.0 - smoothstep(0.55 + n * 0.4, 1.0, UV.y);
		light = glow * strength * (1.0 - age);
		color = fire_color(glow * 1.3 - UV.y * 0.35 + 0.15) * 1.4;
	} else {
		float glow = (1.0 - abs(p.x)) * smoothstep(0.0, 0.2, UV.y) * (1.0 - smoothstep(0.8, 1.0, UV.y));
		light = glow * strength * (1.0 - age * age);
		color = fire_color(1.1 - age * 0.8) * 1.4;
	}
	if (light < 0.004) discard;
	// Premultiplied: fire adds its light, smoke and dark gas cover what is behind them.
	ALBEDO = color;
	ALPHA = cover;
	PREMUL_ALPHA_FACTOR = light;
}
