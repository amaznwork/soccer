shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

// Procedural FIFA vanishing spray foam arc lying cleanly at y = 0.012 on top of stadium grass
uniform vec3 foam_color : source_color = vec3(0.97, 0.99, 1.0);
uniform float opacity : hint_range(0.0, 1.0) = 0.94;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise2d(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void fragment() {
	// UV.x along arc [0..1], UV.y across ribbon width [0..1]
	float edge_v = 1.0 - abs(UV.y * 2.0 - 1.0);
	float edge_u = smoothstep(0.0, 0.08, UV.x) * (1.0 - smoothstep(0.92, 1.0, UV.x));
	float bubbles = noise2d(vec2(UV.x * 46.0, UV.y * 9.0)) * 0.65 + noise2d(vec2(UV.x * 110.0, UV.y * 22.0)) * 0.35;
	float core = smoothstep(0.14, 0.56, edge_v + (bubbles - 0.5) * 0.28);
	float alpha = core * edge_u * opacity;
	if (alpha < 0.02) {
		discard;
	}
	ALBEDO = foam_color * mix(0.92, 1.06, bubbles);
	ALPHA = clamp(alpha, 0.0, 0.96);
}
