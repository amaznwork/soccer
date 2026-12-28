shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Surface mode:
// 0 = Jersey (woven fabric + NORMAL_MAP + sheen/rim + crest + front/back dorsal)
// 1 = Shorts (woven athletic fabric + side trim)
// 2 = Skin (organic human skin ~0.55 roughness, subtle warm wrap, zero plastic shine)
// 3 = Hair (sculpted hair strand micro-normal)
// 4 = Socks (ribbed knit + club top bands)
// 5 = Boots (aerodynamic cleats + speed stripe + soleplate)
// 6 = Goalkeeper Gloves (padded latex grip + wrist strap)
uniform int material_mode : hint_range(0, 6) = 0;

uniform vec3 primary_color : source_color = vec3(0.09, 0.34, 0.86);
uniform vec3 stripe_color : source_color = vec3(0.05, 0.20, 0.58);
uniform vec3 accent_color : source_color = vec3(0.98, 0.78, 0.14);
uniform vec3 number_color : source_color = vec3(0.97, 0.98, 1.0);
uniform vec3 number_outline_color : source_color = vec3(0.04, 0.06, 0.10);
uniform vec3 skin_color : source_color = vec3(0.86, 0.66, 0.52);
uniform vec3 hair_color : source_color = vec3(0.11, 0.08, 0.06);
uniform vec3 boot_color : source_color = vec3(0.98, 0.62, 0.08);
uniform vec3 glove_color : source_color = vec3(0.76, 0.98, 0.18);
uniform int jersey_number : hint_range(0, 99) = 10;

float sd_box(vec2 p, vec2 b) {
	vec2 d = abs(p) - b;
	return length(max(d, vec2(0.0))) + min(max(d.x, d.y), 0.0);
}

float sd_segment(vec2 p, vec2 a, vec2 b, float r) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	float h = clamp(dot(pa, ba) / max(dot(ba, ba), 0.0001), 0.0, 1.0);
	return length(pa - ba * h) - r;
}

float sd_digit(vec2 p, int d) {
	float t = 0.095;
	float w = 0.30;
	float h = 0.42;

	if (d == 1) {
		float stem = sd_box(p - vec2(0.03, 0.0), vec2(t * 1.05, h));
		float serif_top = sd_segment(p, vec2(-0.17, 0.25), vec2(0.03, 0.37), t * 0.85);
		float base_bar = sd_box(p - vec2(0.0, -h + t * 0.72), vec2(0.24, t * 0.72));
		return min(min(stem, serif_top), base_bar);
	}
	if (d == 4) {
		float right_v = sd_box(p - vec2(0.14, 0.0), vec2(t, h));
		float mid_h = sd_box(p - vec2(-0.02, -0.05), vec2(0.30, t * 0.92));
		float diag = sd_segment(p, vec2(-0.24, -0.04), vec2(0.12, 0.38), t * 0.92);
		return min(min(right_v, mid_h), diag);
	}
	if (d == 7) {
		float top_h = sd_box(p - vec2(0.0, h - t * 0.85), vec2(w, t * 0.88));
		float slash = sd_segment(p, vec2(-0.14, -h + t * 0.4), vec2(w - t * 0.4, h - t * 0.8), t * 0.98);
		return min(top_h, slash);
	}

	float seg_top = sd_box(p - vec2(0.0, h - t * 0.82), vec2(w, t * 0.82));
	float seg_mid = sd_box(p - vec2(0.0, 0.02), vec2(w * 0.95, t * 0.80));
	float seg_bot = sd_box(p - vec2(0.0, -h + t * 0.82), vec2(w, t * 0.82));
	float seg_tl  = sd_box(p - vec2(-w + t * 0.85, 0.21), vec2(t * 0.85, 0.22));
	float seg_tr  = sd_box(p - vec2(w - t * 0.85, 0.21), vec2(t * 0.85, 0.22));
	float seg_bl  = sd_box(p - vec2(-w + t * 0.85, -0.20), vec2(t * 0.85, 0.23));
	float seg_br  = sd_box(p - vec2(w - t * 0.85, -0.20), vec2(t * 0.85, 0.23));

	float res = 1e5;
	if (d == 0) {
		res = min(min(min(seg_top, seg_bot), min(seg_tl, seg_tr)), min(seg_bl, seg_br));
	} else if (d == 2) {
		res = min(min(min(seg_top, seg_tr), min(seg_mid, seg_bl)), seg_bot);
	} else if (d == 3) {
		res = min(min(min(seg_top, seg_tr), min(seg_mid, seg_br)), seg_bot);
	} else if (d == 5) {
		res = min(min(min(seg_top, seg_tl), min(seg_mid, seg_br)), seg_bot);
	} else if (d == 6) {
		res = min(min(min(seg_top, seg_tl), min(seg_mid, seg_bl)), min(seg_br, seg_bot));
	} else if (d == 8) {
		res = min(min(min(seg_top, seg_mid), seg_bot), min(min(seg_tl, seg_tr), min(seg_bl, seg_br)));
	} else if (d == 9) {
		res = min(min(min(seg_top, seg_tl), min(seg_tr, seg_mid)), min(seg_br, seg_bot));
	}
	return res;
}

vec2 number_masks(vec2 uv_centered, vec2 scale_xy, int num) {
	int clamped = clamp(num, 0, 99);
	float d = 1e5;
	if (clamped < 10) {
		vec2 p = uv_centered / scale_xy;
		d = sd_digit(p, clamped);
	} else {
		int tens = clamped / 10;
		int ones = clamped - tens * 10;
		float spacing = 0.41 * scale_xy.x;
		vec2 pair_scale = scale_xy * 0.86;
		vec2 p_left = (uv_centered - vec2(-spacing, 0.0)) / pair_scale;
		vec2 p_right = (uv_centered - vec2(spacing, 0.0)) / pair_scale;
		d = min(sd_digit(p_left, tens), sd_digit(p_right, ones));
	}
	float aa = max(fwidth(d) * 1.25, 0.018);
	float fill = 1.0 - smoothstep(-aa, aa, d);
	float outline = 1.0 - smoothstep(0.065 - aa, 0.065 + aa, d);
	return vec2(fill, outline);
}

// Procedural woven athletic polyester fabric normal (tangent-space RGB)
vec3 fabric_weave_normal(vec2 uv_scaled, float amp) {
	float wx = sin(uv_scaled.x * 6.2831853);
	float wy = sin(uv_scaled.y * 6.2831853);
	float diag = sin((uv_scaled.x + uv_scaled.y) * 3.14159265) * 0.35;
	vec3 n = normalize(vec3((wx + diag) * amp, (wy - diag) * amp, 1.0));
	return n * 0.5 + 0.5;
}

void fragment() {
	float ndotv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float rim = pow(1.0 - ndotv, 3.1);

	if (material_mode == 0) {
		// --- JERSEY: Athletic woven knit, vertical club stripes, collar/cuff trim, crest & crisp front/back numbers ---
		bool is_sleeve = UV.y > 1.02;
		vec2 fuv = is_sleeve ? vec2(UV.x * 26.0, (UV.y - 1.15) * 28.0) : vec2(UV.x * 84.0, UV.y * 54.0);
		float weave_lum = 0.965 + 0.035 * sin(fuv.x * 6.2831853) * sin(fuv.y * 6.2831853);
		NORMAL_MAP = fabric_weave_normal(fuv, 0.28);
		NORMAL_MAP_DEPTH = 0.55;

		vec3 col = primary_color;
		float is_print = 0.0;

		if (is_sleeve) {
			// Subtle tonal panel + crisp cuff band near sleeve hem (UV.y approaching 1.85)
			float cuff = smoothstep(1.76, 1.80, UV.y);
			col = mix(primary_color, stripe_color, 0.16) * weave_lum;
			col = mix(col, accent_color, cuff * 0.88);
		} else {
			// Vertical club stripes smoothly aligned across front and back
			float local_x_band = UV.x < 0.5 ? (UV.x * 2.0) : ((UV.x - 0.5) * 2.0);
			float stripe = step(0.5, fract(local_x_band * 3.5 + 0.25));
			col = mix(primary_color, stripe_color, stripe * 0.42) * weave_lum;

			// Pro club collar trim (top) and hem trim (bottom)
			float collar_trim = smoothstep(0.915, 0.955, UV.y);
			float hem_trim = 1.0 - smoothstep(0.025, 0.06, UV.y);
			col = mix(col, accent_color, max(collar_trim * 0.92, hem_trim * 0.45));

			// BACK TORSO (UV.x in [0.52..0.98]): large crisp pro dorsal number
			if (UV.x >= 0.505) {
				vec2 back_uv = UV - vec2(0.75, 0.52);
				// Aspect compensation: back UV width (0.45) covers ~0.42m, height (1.0) covers ~0.54m
				vec2 back_scale = vec2(0.185, 0.255);
				vec2 nm = number_masks(back_uv, back_scale, jersey_number);
				col = mix(col, number_outline_color, nm.y * 0.82);
				col = mix(col, number_color, nm.x);
				is_print = max(is_print, nm.x);
			} else if (UV.x <= 0.495) {
				// FRONT CHEST (UV.x in [0.02..0.48]):
				// Shield club crest on player's left chest (viewer's right: u ~ 0.345, v ~ 0.69)
				vec2 cp = (UV - vec2(0.345, 0.69)) / vec2(0.044, 0.062);
				float shield_d = max(abs(cp.x) - mix(0.85, 0.18, clamp(-cp.y * 0.65 + 0.35, 0.0, 1.0)), abs(cp.y) - 0.92);
				float crest_outer = 1.0 - smoothstep(-0.08, 0.08, shield_d);
				float crest_inner = 1.0 - smoothstep(-0.28, -0.14, shield_d);
				col = mix(col, accent_color, crest_outer);
				col = mix(col, number_color, crest_inner * 0.82);
				is_print = max(is_print, crest_outer * 0.6);

				// Crisp chest number on player's right chest (viewer's left: u ~ 0.165, v ~ 0.67)
				vec2 front_uv = UV - vec2(0.165, 0.67);
				vec2 front_scale = vec2(0.072, 0.105);
				vec2 fnm = number_masks(front_uv, front_scale, jersey_number);
				col = mix(col, number_outline_color, fnm.y * 0.78);
				col = mix(col, number_color, fnm.x);
				is_print = max(is_print, fnm.x);
			}
		}

		// Subtle stadium floodlight fabric sheen/rim
		vec3 sheen = mix(primary_color * 0.5 + vec3(0.5), vec3(0.95, 0.97, 1.0), 0.55) * (rim * 0.24 * (1.0 - is_print * 0.5));
		ALBEDO = col;
		EMISSION = sheen;
		ROUGHNESS = mix(0.64, 0.38, is_print);
		SPECULAR = mix(0.28, 0.42, is_print);
		METALLIC = 0.0;
	} else if (material_mode == 1) {
		// --- SHORTS: Woven sports fabric + waistband/side trim ---
		vec2 suv = UV * vec2(32.0, 26.0);
		NORMAL_MAP = fabric_weave_normal(suv, 0.24);
		NORMAL_MAP_DEPTH = 0.48;
		float weave_lum = 0.97 + 0.03 * sin(suv.x * 6.2831853) * sin(suv.y * 6.2831853);
		float hem_line = 1.0 - smoothstep(0.04, 0.08, UV.y);
		float side_trim = 1.0 - smoothstep(0.035, 0.06, min(abs(UV.x - 0.25), abs(UV.x - 0.75)));
		vec3 col = primary_color * weave_lum;
		col = mix(col, accent_color, max(hem_line * 0.55, side_trim * 0.72));
		ALBEDO = col;
		EMISSION = vec3(0.85, 0.90, 1.0) * (rim * 0.12);
		ROUGHNESS = 0.66;
		SPECULAR = 0.24;
		METALLIC = 0.0;
	} else if (material_mode == 2) {
		// --- SKIN: Organic realistic human skin (~0.55 roughness, zero plastic glare) ---
		vec2 puv = UV * vec2(55.0, 55.0);
		NORMAL_MAP = fabric_weave_normal(puv, 0.06);
		NORMAL_MAP_DEPTH = 0.22;
		// Subtle warm subsurface edge tint under stadium floodlights
		vec3 warm_rim = skin_color * vec3(1.18, 0.86, 0.72) * (rim * 0.14);
		ALBEDO = skin_color;
		EMISSION = warm_rim;
		ROUGHNESS = 0.55;
		SPECULAR = 0.22;
		METALLIC = 0.0;
	} else if (material_mode == 3) {
		// --- HAIR: Sculpted hair micro-strands ---
		vec2 huv = vec2(UV.x * 65.0, UV.y * 14.0);
		float strand = 0.92 + 0.08 * sin(huv.x * 6.2831853);
		NORMAL_MAP = fabric_weave_normal(huv, 0.34);
		NORMAL_MAP_DEPTH = 0.62;
		ALBEDO = hair_color * strand;
		EMISSION = (hair_color + vec3(0.18, 0.16, 0.15)) * (rim * 0.14);
		ROUGHNESS = 0.58;
		SPECULAR = 0.32;
		METALLIC = 0.04;
	} else if (material_mode == 4) {
		// --- SOCKS: Ribbed athletic knit + dual pro club bands near cuff ---
		vec2 kuv = vec2(UV.x * 46.0, UV.y * 18.0);
		NORMAL_MAP = fabric_weave_normal(kuv, 0.30);
		NORMAL_MAP_DEPTH = 0.55;
		float band1 = smoothstep(0.76, 0.79, UV.y) * (1.0 - smoothstep(0.89, 0.92, UV.y));
		float band2 = smoothstep(0.92, 0.94, UV.y) * (1.0 - smoothstep(0.97, 0.99, UV.y));
		vec3 col = mix(vec3(0.94, 0.95, 0.98), primary_color, band1);
		col = mix(col, accent_color, band2);
		ALBEDO = col;
		EMISSION = vec3(0.88, 0.92, 0.98) * (rim * 0.10);
		ROUGHNESS = 0.68;
		SPECULAR = 0.22;
		METALLIC = 0.0;
	} else if (material_mode == 5) {
		// --- BOOTS: Aerodynamic cleats + speed stripe + dark soleplate ---
		float sole = 1.0 - smoothstep(0.14, 0.21, UV.y);
		float stripe = smoothstep(0.32, 0.36, UV.y) * (1.0 - smoothstep(0.46, 0.50, UV.y)) * smoothstep(0.20, 0.40, UV.x);
		vec3 col = mix(boot_color, accent_color, stripe * 0.92);
		col = mix(col, vec3(0.08, 0.09, 0.12), sole);
		ALBEDO = col;
		EMISSION = boot_color * (rim * 0.10 * (1.0 - sole));
		ROUGHNESS = mix(0.28, 0.50, sole);
		SPECULAR = 0.55;
		METALLIC = mix(0.14, 0.05, sole);
	} else {
		// --- GOALKEEPER GLOVES: Padded textured latex grip + wrist strap ---
		vec2 guv = UV * vec2(26.0, 26.0);
		NORMAL_MAP = fabric_weave_normal(guv, 0.30);
		NORMAL_MAP_DEPTH = 0.52;
		float strap = 1.0 - smoothstep(0.16, 0.22, UV.y);
		float knuckle = smoothstep(0.42, 0.48, UV.y) * (1.0 - smoothstep(0.56, 0.62, UV.y));
		vec3 col = mix(glove_color, vec3(0.10, 0.11, 0.14), strap);
		col = mix(col, accent_color, knuckle * 0.55);
		ALBEDO = col;
		EMISSION = glove_color * (0.14 + rim * 0.16) * (1.0 - strap);
		ROUGHNESS = 0.38;
		SPECULAR = 0.40;
		METALLIC = 0.02;
	}
}
