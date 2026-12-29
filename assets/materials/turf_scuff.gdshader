shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform vec3 soil_core_color : source_color = vec3(0.145, 0.095, 0.052);
uniform vec3 soil_dark_color : source_color = vec3(0.082, 0.052, 0.028);
uniform vec3 bruised_grass_color : source_color = vec3(0.075, 0.165, 0.052);
uniform float fade_alpha : hint_range(0.0, 1.0) = 1.0;
uniform float seed_offset = 0.0;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.53);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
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
	// UV.x across slide width [-1..+1], UV.y along slide length [0 = entry .. 1 = slide end]
	float sx = (UV.x - 0.5) * 2.0;
	float sy = UV.y;

	// Organic ragged furrow edges & cleat drag striations along slide path
	float edge_n = vnoise(vec2(sy * 7.5 + seed_offset, sx * 3.5 + seed_offset * 1.7));
	float fine_n = vnoise(vec2(sy * 24.0 + seed_offset * 2.3, sx * 16.0));
	float groove_a = exp(-pow((sx - 0.26) / 0.24, 2.0));
	float groove_b = exp(-pow((sx + 0.28) / 0.26, 2.0));
	float center_drag = exp(-pow(sx / 0.58, 2.0));

	// Taper gently at entry (sy -> 0) and deepest tear toward slide brake (sy ~ 0.65..0.88), then fade tip
	float len_env = smoothstep(0.0, 0.18, sy) * (1.0 - smoothstep(0.76, 1.0, sy));
	float width_taper = mix(0.68, 1.0, smoothstep(0.0, 0.35, sy)) * mix(1.0, 0.72, smoothstep(0.70, 1.0, sy));
	float raw_w = abs(sx) / max(width_taper, 0.1);

	float outer_mask = (1.0 - smoothstep(0.55 + (edge_n - 0.5) * 0.32, 0.96, raw_w)) * len_env;
	float core_mask = (1.0 - smoothstep(0.26 + (fine_n - 0.5) * 0.24, 0.68, raw_w)) * len_env;
	float cleat_ruts = clamp((groove_a + groove_b) * 0.72 + center_drag * 0.45, 0.0, 1.0) * len_env;

	vec3 soil_col = mix(soil_core_color, soil_dark_color, cleat_ruts * 0.65 + fine_n * 0.35);
	vec3 col = mix(bruised_grass_color, soil_col, clamp(core_mask * 1.15 + cleat_ruts * 0.40, 0.0, 1.0));
	// Tiny scattered torn grass/soil flecks
	col *= 0.86 + 0.24 * fine_n;

	float alpha = clamp(outer_mask * (0.64 + 0.32 * cleat_ruts) * fade_alpha, 0.0, 0.90);

	ALBEDO = col;
	ROUGHNESS = 0.94;
	SPECULAR = 0.08;
	METALLIC = 0.0;
	ALPHA = alpha;
}
