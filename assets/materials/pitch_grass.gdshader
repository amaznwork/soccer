shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Playable field half-extents in meters (84m x 54m playable pitch inside 96m x 66m turf)
// 100% procedural (0 texture samplers) for strict GLES3 gl_compatibility mobile budget.
uniform vec2 field_half_size = vec2(27.0, 42.0);
uniform float stripe_width : hint_range(2.0, 12.0) = 5.25;
uniform float line_width : hint_range(0.06, 0.25) = 0.13;

uniform vec3 grass_light : source_color = vec3(0.085, 0.235, 0.075);
uniform vec3 grass_dark : source_color = vec3(0.045, 0.140, 0.048);
uniform vec3 grass_lush : source_color = vec3(0.062, 0.185, 0.058);
uniform vec3 dirt_wear_color : source_color = vec3(0.185, 0.135, 0.082);
uniform vec3 apron_tint : source_color = vec3(0.022, 0.095, 0.032);
uniform vec3 line_color : source_color = vec3(0.95, 0.96, 0.94);
uniform float wetness : hint_range(0.0, 1.0) = 0.0;

varying vec3 world_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 4; i++) {
		v += amp * value_noise(p);
		p *= 2.06;
		amp *= 0.5;
	}
	return v;
}

// High-frequency multi-scale grass blade & micro-fiber heightfield for crisp organic normal relief
float grass_height(vec2 p, float wear) {
	float clump = value_noise(p * 6.5);
	float blades = value_noise(p * 36.0 + vec2(clump * 1.3, -clump * 1.1));
	float fine_blades = value_noise(p * 94.0 + vec2(-blades * 0.7, clump * 0.9));
	float micro_fibers = value_noise(p * 188.0);
	float soil = value_noise(p * 20.0) * 0.55 + value_noise(p * 56.0) * 0.45;
	float grass_h = clump * 0.22 + blades * 0.38 + fine_blades * 0.26 + micro_fibers * 0.14;
	return mix(grass_h, soil * 0.74, wear);
}

float line_mask(float dist, float half_w) {
	float aa = max(fwidth(dist) * 1.15, 0.015);
	return 1.0 - smoothstep(half_w - aa, half_w + aa, dist);
}

float rect_outline(vec2 p, vec2 min_b, vec2 max_b, float half_w) {
	vec2 center = 0.5 * (min_b + max_b);
	vec2 half_ext = 0.5 * (max_b - min_b);
	vec2 d = abs(p - center) - half_ext;
	float sd = length(max(d, vec2(0.0))) + min(max(d.x, d.y), 0.0);
	return line_mask(abs(sd), half_w);
}

// Subtle grass-broken wet specular glint from stadium floodlights (zero solid mirror blotch)
float floodlight_grass_glint(vec3 p_world, vec3 v_world, vec3 n_world, vec3 tower_pos, float shininess) {
	vec3 l_dir = normalize(tower_pos - p_world);
	vec3 h_vec = normalize(l_dir + v_world);
	float ndh = max(dot(n_world, h_vec), 0.0);
	float dist = length(tower_pos - p_world);
	float atten = 1.0 / (1.0 + dist * dist * 0.00028);
	return pow(ndh, shininess) * atten;
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world_pos.xz;
	float hw = field_half_size.x; // 27.0
	float hl = field_half_size.y; // 42.0
	float lw = line_width * 0.5;

	// Alternating European stadium mower stripes with crisp broadcast contrast + subtle cross-cut sheen
	float stripe_idx = floor((p.y + hl) / stripe_width);
	float stripe_band = mod(stripe_idx, 2.0);
	float cross_idx = floor((p.x + hw) / (stripe_width * 1.35));
	float cross_band = mod(cross_idx, 2.0);

	// Multi-scale organic grass variation & micro-fiber breakup
	float macro_var = fbm(p * 0.11);
	float moisture = smoothstep(0.32, 0.76, fbm(p * 0.085 + vec2(17.3, -9.1)));
	float damp_patch = smoothstep(0.36, 0.78, fbm(p * 0.18 + vec2(-6.4, 11.2)));
	float mid_var = value_noise(p * 1.65);
	float blade_noise = value_noise(p * 28.0);
	float fine_grain = value_noise(p * 78.0);
	float micro_fiber = value_noise(p * 156.0 + vec2(blade_noise * 1.2, -fine_grain * 0.8));
	float fiber_mix = blade_noise * 0.42 + fine_grain * 0.36 + micro_fiber * 0.22;

	vec3 turf = mix(grass_dark, grass_light, stripe_band);
	turf = mix(turf, grass_lush, moisture * 0.24);
	turf = mix(turf, turf * (0.93 + 0.11 * cross_band), 0.34);
	turf *= mix(0.86, 1.12, macro_var);
	turf *= mix(0.91, 1.09, mid_var * 0.48 + blade_noise * 0.30 + fine_grain * 0.14 + micro_fiber * 0.08);

	// Realistic scuffed turf & damp soil wear in 6-yard goal mouths, penalty spots & center spot
	float ay = abs(p.y);
	vec2 sym = vec2(p.x, ay);
	float wear_noise = fbm(p * 0.85 + vec2(3.1, 7.4));

	vec2 gk_delta = vec2(p.x * 0.52, (ay - (hl - 1.85)) * 1.05);
	float gk_wear = (1.0 - smoothstep(0.85, 3.65, length(gk_delta))) * smoothstep(0.24, 0.78, wear_noise);

	vec2 pen_spot = vec2(0.0, hl - 9.5);
	float pen_spot_d = length(sym - pen_spot);
	float pen_wear = (1.0 - smoothstep(0.35, 1.75, pen_spot_d)) * smoothstep(0.30, 0.75, wear_noise) * 0.72;

	float center_r = length(p);
	float center_wear = (1.0 - smoothstep(0.45, 2.2, center_r)) * smoothstep(0.34, 0.78, wear_noise) * 0.38;
	float touch_wear = (1.0 - smoothstep(0.25, 1.15, abs(abs(p.x) - hw - 0.55))) * step(ay, hl) * 0.18 * wear_noise;

	float total_wear = clamp(gk_wear * 0.78 + pen_wear + center_wear + touch_wear, 0.0, 0.82);
	vec3 scuffed_grass = mix(turf * vec3(1.10, 0.92, 0.72), dirt_wear_color * mix(0.82, 1.18, fine_grain), smoothstep(0.22, 0.75, total_wear));
	turf = mix(turf, scuffed_grass, total_wear);

	// Darker manicured surround apron outside touchlines/goal lines
	bool inside_pitch = abs(p.x) <= hw + lw && abs(p.y) <= hl + lw;
	if (!inside_pitch) {
		turf = mix(apron_tint, turf * 0.72, 0.40);
	}

	// Wet rain turf deepens naturally into lush rich stadium emerald (no gray/white ice washout)
	float wet_film = clamp(wetness * mix(0.76, 1.08, damp_patch), 0.0, 1.0);
	turf *= mix(1.0, 0.79, wet_film * 0.82);

	// Regulation pitch chalk markings
	float lines = 0.0;
	lines = max(lines, rect_outline(p, vec2(-hw, -hl), vec2(hw, hl), lw));
	if (abs(p.x) <= hw + lw) {
		lines = max(lines, line_mask(abs(p.y), lw));
	}
	lines = max(lines, line_mask(abs(center_r - 7.5), lw));
	lines = max(lines, 1.0 - smoothstep(0.20, 0.24, center_r));

	// Penalty area (14m x 32m), 6-yard box (5m x 15m), penalty spot & penalty arc
	float pen_depth = 14.0;
	float pen_half_w = 16.0;
	lines = max(lines, rect_outline(sym, vec2(-pen_half_w, hl - pen_depth), vec2(pen_half_w, hl), lw));
	lines = max(lines, rect_outline(sym, vec2(-7.5, hl - 5.0), vec2(7.5, hl), lw));
	lines = max(lines, 1.0 - smoothstep(0.18, 0.22, pen_spot_d));
	if (sym.y < hl - pen_depth - lw * 0.5) {
		lines = max(lines, line_mask(abs(pen_spot_d - 7.5), lw));
	}

	// Corner arcs (r = 1.2m)
	vec2 corner_d = vec2(hw, hl) - abs(p);
	if (corner_d.x >= 0.0 && corner_d.y >= 0.0) {
		lines = max(lines, line_mask(abs(length(corner_d) - 1.2), lw));
	}

	// Technical areas delimited with crisp chalk in front of West dugouts (x in [-29.9, -28.0])
	float tech_dash = step(0.32, fract((p.x + p.y) * 1.1));
	float tech_north = rect_outline(p, vec2(-29.9, -13.0), vec2(-28.0, -4.0), lw * 0.72);
	float tech_south = rect_outline(p, vec2(-29.9, 4.0), vec2(-28.0, 13.0), lw * 0.72);
	lines = max(lines, max(tech_north, tech_south) * mix(0.68, 1.0, tech_dash));

	// Painted chalk integrated organically into grass blades
	float chalk_coverage = clamp(lines * mix(0.76, 1.08, blade_noise) * (1.0 - total_wear * 0.24), 0.0, 1.0);
	vec3 chalk = line_color * mix(0.90, 1.03, fine_grain) * mix(1.0, 0.92, wet_film);
	ALBEDO = mix(turf, chalk, chalk_coverage);

	// Fine high-frequency grass blade normal map (stays crisp in rain so specular breaks into real grass fibers!)
	float eps = 0.0095;
	float h0 = grass_height(p, total_wear);
	float hx = grass_height(p + vec2(eps, 0.0), total_wear);
	float hz = grass_height(p + vec2(0.0, eps), total_wear);
	float nap_bias = (stripe_band * 2.0 - 1.0) * 0.14 * (1.0 - total_wear);
	float ripple_x = 0.0;
	float ripple_z = 0.0;
	if (wetness > 0.02) {
		vec2 cell_id = floor(p * 2.4);
		vec2 cell_f = fract(p * 2.4) - vec2(0.5);
		float r_seed = hash21(cell_id);
		float r_phase = fract(TIME * 1.45 + r_seed);
		float r_dist = length(cell_f);
		float ring = sin((r_dist - r_phase * 0.42) * 32.0) * exp(-r_dist * 7.2) * (1.0 - r_phase) * wetness * damp_patch;
		ripple_x = cell_f.x * ring * 0.14;
		ripple_z = cell_f.y * ring * 0.14;
	}
	float relief_scale = mix(3.15, 2.55, wet_film * 0.45);
	vec3 n_tan = normalize(vec3((h0 - hx) * relief_scale + ripple_x, (h0 - hz) * relief_scale + nap_bias + ripple_z, 1.0));
	NORMAL_MAP = n_tan * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = mix(0.95, 0.78, max(chalk_coverage * 0.5, wet_film * 0.35));

	// Calibrated photorealistic wet-turf PBR roughness:
	// Strictly in [0.34 .. 0.48] during NOCHE DE LLUVIA (NEVER < 0.30!) modulated by micro-fiber grass noise.
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.2);
	float dry_rough = mix(0.86, 0.72, stripe_band);
	dry_rough = mix(dry_rough, dry_rough - 0.08, moisture);
	dry_rough += (fiber_mix - 0.5) * 0.10;
	dry_rough = mix(dry_rough, 0.93, total_wear);

	// Wet grass roughness strictly in [0.38 .. 0.48] (never < 0.30) broken up organically by micro-fibers & mower stripe
	float wet_rough_base = mix(0.468, 0.412, damp_patch);
	float wet_rough = clamp(
		wet_rough_base + (fiber_mix - 0.5) * 0.12 + (1.0 - stripe_band) * 0.024 + total_wear * 0.055,
		0.38,
		0.48
	);
	float final_rough = mix(dry_rough, wet_rough, wet_film);
	float chalk_rough = mix(0.90, 0.64, wet_film);
	// Hard lower bound at 0.36 guarantees ZERO plastic/ice mirror floor even at grazing Fresnel angles!
	ROUGHNESS = clamp(
		mix(final_rough, chalk_rough, chalk_coverage) - fresnel * 0.018 * (1.0 - chalk_coverage),
		0.36,
		0.96
	);
	// Physically calibrated grass specular modulated by micro-fibers eliminates silvery white backlit washout
	SPECULAR = clamp(
		mix(0.16, 0.10, chalk_coverage) * (1.0 - total_wear * 0.45)
		+ wet_film * mix(0.015, 0.065, smoothstep(0.32, 0.88, fiber_mix))
		+ fresnel * (0.016 + wet_film * 0.022) * (1.0 - chalk_coverage),
		0.07,
		0.22
	);
	METALLIC = 0.0;

	// Organic grass-broken stadium floodlight & perimeter LED wet sheen (ZERO left-flank white mirror blotch!)
	if (wetness > 0.01) {
		vec3 v_world = normalize(CAMERA_POSITION_WORLD - world_pos);
		vec3 n_world = normalize(vec3((h0 - hx) * 1.65 + ripple_x * 0.30, 1.0, (h0 - hz) * 1.65 + nap_bias * 0.28 + ripple_z * 0.30));
		float shin = mix(24.0, 40.0, damp_patch);
		float fl = 0.0;
		fl += floodlight_grass_glint(world_pos, v_world, n_world, vec3(-35.5, 29.0, -46.5), shin);
		fl += floodlight_grass_glint(world_pos, v_world, n_world, vec3( 35.5, 29.0, -46.5), shin);
		fl += floodlight_grass_glint(world_pos, v_world, n_world, vec3(-35.5, 29.0,  46.5), shin);
		fl += floodlight_grass_glint(world_pos, v_world, n_world, vec3( 35.5, 29.0,  46.5), shin);

		// Organic micro-fiber breakup mask keeps rich wet emerald blades visible through every highlight
		float grass_breakup = smoothstep(0.34, 0.88, fiber_mix) * mix(0.45, 1.0, smoothstep(0.28, 0.84, blade_noise));
		float grazing = pow(1.0 - clamp(dot(n_world, v_world), 0.0, 1.0), 3.8);
		vec3 flood_refl = vec3(0.36, 0.68, 0.56) * (min(fl, 0.72) * 0.068 * grass_breakup + grazing * 0.010 * damp_patch * grass_breakup);

		// Subtle perimeter LED board color shimmer on wet touchlines & goal lines
		float near_side = exp(-max(0.0, 31.4 - abs(p.x)) * 0.26);
		float near_end = exp(-max(0.0, 46.4 - abs(p.y)) * 0.24);
		float led_prox = clamp(max(near_side, near_end), 0.0, 1.0);
		float led_wave = 0.5 + 0.5 * sin((p.x + p.y) * 0.22 - TIME * 1.15);
		vec3 led_col = mix(vec3(0.10, 0.58, 0.96), vec3(0.98, 0.76, 0.18), smoothstep(0.35, 0.75, led_wave));
		vec3 led_refl = led_col * led_prox * (0.065 + grazing * 0.13) * mix(0.45, 0.95, grass_breakup);

		EMISSION = (flood_refl + led_refl) * wet_film * mix(1.0, 0.22, chalk_coverage) * (1.0 - total_wear * 0.65);
	} else {
		EMISSION = vec3(0.0);
	}
}
