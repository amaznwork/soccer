shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 concrete_color : source_color = vec3(0.14, 0.16, 0.21);
uniform vec3 seat_primary : source_color = vec3(0.09, 0.17, 0.34);
uniform vec3 seat_secondary : source_color = vec3(0.16, 0.24, 0.38);
uniform vec3 accent_stripe : source_color = vec3(0.84, 0.66, 0.18);
uniform float row_count : hint_range(4.0, 24.0) = 10.0;
uniform float seat_columns : hint_range(20.0, 160.0) = 88.0;
uniform float aisle_sections : hint_range(2.0, 12.0) = 6.0;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.5);
	return fract(p.x * p.y);
}

void fragment() {
	// UV.x runs along stand length; QuadMesh UV.y=0 is top and UV.y=1 is bottom, so v_up runs 0 bottom -> 1 top
	float v_up = 1.0 - UV.y;
	float row_f = v_up * row_count;
	float row_id = floor(row_f);
	float row_v = fract(row_f);

	float col_f = UV.x * seat_columns;
	float col_id = floor(col_f);
	float col_u = fract(col_f);

	// Architectural concrete stair aisles evenly spaced across the stand
	float aisle_pos = fract(UV.x * aisle_sections);
	float is_aisle = step(aisle_pos, 0.048) + step(0.952, aisle_pos);
	is_aisle = clamp(is_aisle, 0.0, 1.0);

	// Step riser concrete shadow at the bottom of each tier row
	float is_riser = 1.0 - smoothstep(0.20, 0.28, row_v);
	float step_ao = mix(0.68, 1.0, smoothstep(0.0, 0.35, row_v));

	// Base concrete + subtle yellow safety step edge on stair aisles
	float aisle_step_mark = is_aisle * (1.0 - smoothstep(0.02, 0.08, abs(row_v - 0.24)));
	vec3 aisle_col = mix(concrete_color * step_ao, vec3(0.74, 0.62, 0.22), aisle_step_mark * 0.55);

	// Pro-stadium seats with subtle alternating section bands
	float sec_band = mod(floor(UV.x * aisle_sections), 2.0);
	vec3 seat_col = mix(seat_primary, seat_secondary, sec_band * 0.55);
	if (abs(row_id - floor(row_count * 0.5)) < 0.5) {
		seat_col = mix(seat_col, accent_stripe, 0.35);
	}

	// Stylized seated spectator crowd with natural tonal variation
	float rnd_occ = hash21(vec2(col_id, row_id));
	float rnd_shirt = hash21(vec2(col_id * 1.7 + 13.0, row_id * 2.3 + 7.0));
	float rnd_skin = hash21(vec2(col_id * 3.1 + 5.0, row_id * 1.3 + 19.0));
	float occupied = step(0.18, rnd_occ);

	// Subtle crowd motion sway
	float sway = 0.045 * sin(TIME * 2.4 + rnd_occ * 12.0 + col_id * 0.3);
	vec2 cell = vec2(col_u - 0.5 + sway, row_v);

	// Stylized Roblox-like torso & head silhouette inside each seat cell
	float torso_mask = (1.0 - smoothstep(0.28, 0.35, abs(cell.x))) * smoothstep(0.22, 0.28, cell.y) * (1.0 - smoothstep(0.66, 0.72, cell.y));
	float head_mask = 1.0 - smoothstep(0.15, 0.20, length(vec2(cell.x * 1.15, (cell.y - 0.78) * 1.45)));

	// Natural stadium crowd palette (club blues, crisp whites, charcoal jackets, warm gold scarves)
	vec3 shirt_col = vec3(0.14, 0.28, 0.58);
	if (rnd_shirt < 0.28) {
		shirt_col = vec3(0.12, 0.32, 0.74); // club royal blue
	} else if (rnd_shirt < 0.50) {
		shirt_col = vec3(0.76, 0.80, 0.86); // white/light jersey
	} else if (rnd_shirt < 0.72) {
		shirt_col = vec3(0.15, 0.18, 0.25); // charcoal/navy coat
	} else if (rnd_shirt < 0.86) {
		shirt_col = vec3(0.24, 0.36, 0.48); // slate blue
	} else if (rnd_shirt < 0.94) {
		shirt_col = vec3(0.86, 0.66, 0.18); // club gold scarf/jersey
	} else {
		shirt_col = vec3(0.58, 0.18, 0.22); // muted crimson away accent
	}
	shirt_col *= mix(0.82, 1.12, hash21(vec2(col_id + 41.0, row_id + 3.0)));

	vec3 skin_col = mix(vec3(0.46, 0.31, 0.22), vec3(0.86, 0.68, 0.54), rnd_skin);

	vec3 row_col = mix(seat_col, concrete_color * 0.88, is_riser);
	row_col = mix(row_col, shirt_col, torso_mask * occupied);
	row_col = mix(row_col, skin_col, head_mask * occupied);
	row_col *= step_ao;

	// Subtle horizontal seat gap line between columns
	float col_gap = 1.0 - smoothstep(0.44, 0.49, abs(col_u - 0.5));
	row_col *= mix(0.74, 1.0, col_gap);

	ALBEDO = mix(row_col, aisle_col, is_aisle);
	ROUGHNESS = mix(0.78, 0.90, is_aisle);
	SPECULAR = 0.18;
	METALLIC = 0.04;
}
