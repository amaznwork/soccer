shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 white_panel_color : source_color = vec3(0.95, 0.96, 0.97);
uniform vec3 dark_panel_color : source_color = vec3(0.08, 0.09, 0.12);
uniform vec3 accent_seam_color : source_color = vec3(0.95, 0.68, 0.12);

varying vec3 local_dir;

void vertex() {
	local_dir = normalize(VERTEX);
}

void fragment() {
	vec3 p = normalize(local_dir);

	// 12 vertices of a regular icosahedron (centers of the 12 classic soccer pentagons)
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

	// Crisp pentagon mask around each icosahedron vertex
	float pent_edge = 0.892;
	float aa = max(fwidth(max_dot) * 1.3, 0.008);
	float is_pentagon = smoothstep(pent_edge - aa, pent_edge + aa, max_dot);

	// Seam between hexagonal Voronoi cells + border around pentagons
	float hex_seam_dist = abs(max_dot - second_dot);
	float hex_seam = 1.0 - smoothstep(0.008, 0.022, hex_seam_dist);
	float pent_border = 1.0 - smoothstep(0.004, 0.016, abs(max_dot - pent_edge));

	// High-contrast accent gold on 2 opposite polar pentagon borders so axial spin reads clearly
	float accent_ring = (best_idx == 0 || best_idx == 3) ? pent_border : 0.0;

	vec3 base_col = mix(white_panel_color, dark_panel_color, is_pentagon);
	base_col = mix(base_col, vec3(0.28, 0.30, 0.34), hex_seam * 0.55);
	base_col = mix(base_col, accent_seam_color, accent_ring * 0.85);

	// Subtle synthetic leather micro-roughness
	float grain = fract(sin(dot(floor(p * 120.0), vec3(12.9898, 78.233, 37.719))) * 43758.5453);
	ALBEDO = base_col;
	ROUGHNESS = clamp(mix(0.32, 0.44, is_pentagon) + (grain - 0.5) * 0.06 + (hex_seam + pent_border) * 0.22, 0.20, 0.85);
	SPECULAR = 0.55;
	METALLIC = 0.04;
}
