shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 white_panel_color : source_color = vec3(0.96, 0.97, 0.98);
uniform vec3 dark_panel_color : source_color = vec3(0.07, 0.09, 0.14);
uniform vec3 accent_primary : source_color = vec3(0.08, 0.68, 0.98);
uniform vec3 accent_gold : source_color = vec3(0.98, 0.74, 0.14);

varying vec3 local_dir;

float hash31(vec3 p) {
	p = fract(p * 0.3183099 + vec3(0.1, 0.2, 0.3));
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

// Evaluate icosahedron Voronoi panel distances + seam groove height for analytic normal relief
vec4 eval_ball_panels(vec3 p) {
	float phi = 1.61803398875;
	float inv_len = inversesqrt(1.0 + phi * phi);
	float a = inv_len;
	float b = phi * inv_len;

	vec3 ico[12];
	ico[0] = vec3(0.0, a, b);
	ico[1] = vec3(0.0, -a, b);
	ico[2] = vec3(0.0, a, -b);
	ico[3] = vec3(0.0, -a, -b);
	ico[4] = vec3(a, b, 0.0);
	ico[5] = vec3(-a, b, 0.0);
	ico[6] = vec3(a, -b, 0.0);
	ico[7] = vec3(-a, -b, 0.0);
	ico[8] = vec3(b, 0.0, a);
	ico[9] = vec3(-b, 0.0, a);
	ico[10] = vec3(b, 0.0, -a);
	ico[11] = vec3(-b, 0.0, -a);

	float max_dot = -2.0;
	float second_dot = -2.0;
	int best_idx = 0;

	for (int i = 0; i < 12; i++) {
		float d = dot(p, ico[i]);
		if (d > max_dot) {
			second_dot = max_dot;
			max_dot = d;
			best_idx = i;
		} else if (d > second_dot) {
			second_dot = d;
		}
	}
	return vec4(max_dot, second_dot, float(best_idx), abs(max_dot - second_dot));
}

float seam_height_at(vec3 p) {
	vec4 ev = eval_ball_panels(normalize(p));
	float pent_edge = 0.892;
	float pent_groove = 1.0 - smoothstep(0.002, 0.020, abs(ev.x - pent_edge));
	float hex_groove = 1.0 - smoothstep(0.003, 0.026, ev.w);
	float seam = max(pent_groove, hex_groove);

	// Synthetic leather micro-dimple embossing
	float dimple = sin(p.x * 165.0) * sin(p.y * 165.0) * sin(p.z * 165.0);
	return 1.0 - seam * 0.85 + dimple * 0.055;
}

void vertex() {
	local_dir = normalize(VERTEX);
}

void fragment() {
	vec3 p = normalize(local_dir);
	vec4 ev = eval_ball_panels(p);
	float max_dot = ev.x;
	float hex_seam_dist = ev.w;
	int best_idx = int(ev.z + 0.5);

	float pent_edge = 0.892;
	float aa = max(fwidth(max_dot) * 1.25, 0.007);
	float is_pentagon = smoothstep(pent_edge - aa, pent_edge + aa, max_dot);

	float hex_seam = 1.0 - smoothstep(0.006, 0.020, hex_seam_dist);
	float pent_border = 1.0 - smoothstep(0.004, 0.017, abs(max_dot - pent_edge));
	float seam_mask = clamp(max(hex_seam, pent_border), 0.0, 1.0);

	// Modern pro competition graphic bands & chevrons so Magnus spin reads unmistakably
	float inner_ring = 1.0 - smoothstep(0.004, 0.016, abs(max_dot - 0.935));
	float chevron_band = (1.0 - is_pentagon) * smoothstep(0.018, 0.032, hex_seam_dist) * (1.0 - smoothstep(0.055, 0.072, hex_seam_dist));
	bool is_gold_pole = (best_idx == 0 || best_idx == 3 || best_idx == 4 || best_idx == 7);

	vec3 base_col = mix(white_panel_color, dark_panel_color, is_pentagon);
	base_col = mix(base_col, accent_primary, chevron_band * 0.82);
	base_col = mix(base_col, is_gold_pole ? accent_gold : accent_primary, inner_ring * 0.92);
	base_col = mix(base_col, vec3(0.16, 0.18, 0.22), seam_mask * 0.72);
	if (is_gold_pole) {
		base_col = mix(base_col, accent_gold, pent_border * 0.88);
	}

	// Procedural tangent-space NORMAL_MAP for embossed panel seams & leather dimples
	vec3 up_ref = abs(p.y) < 0.95 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
	vec3 t_dir = normalize(cross(up_ref, p));
	vec3 b_dir = normalize(cross(p, t_dir));
	float eps = 0.010;
	float h0 = seam_height_at(p);
	float ht = seam_height_at(p + t_dir * eps);
	float hb = seam_height_at(p + b_dir * eps);
	vec3 n_tan = normalize(vec3((h0 - ht) * 3.2, (h0 - hb) * 3.2, 1.0));
	NORMAL_MAP = n_tan * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 0.95;

	// Synthetic leather PBR finish: glossy panel faces (~0.35), textured dimples & matte seam grooves (~0.50-0.72)
	float micro_grain = hash31(floor(p * 140.0));
	float panel_rough = mix(0.35, 0.45, is_pentagon) + (micro_grain - 0.5) * 0.05;
	ROUGHNESS = clamp(mix(panel_rough, 0.74, seam_mask), 0.30, 0.82);
	SPECULAR = mix(0.62, 0.25, seam_mask);
	METALLIC = mix(0.06, 0.18, inner_ring);
	ALBEDO = base_col;
}
