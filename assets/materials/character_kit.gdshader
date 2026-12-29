shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Surface mode:
// 0 = Jersey (woven fabric + NORMAL_MAP + sheen/rim + crest + front/back dorsal)
// 1 = Shorts (woven athletic fabric + sleek outer-only side trim, zero center seam)
// 2 = Skin (organic human skin + crisp head facial features, lips, nostrils, eyelids, beard/stubble)
// 3 = Hair (sculpted hair strand micro-normal + tapered fade variation)
// 4 = Socks (ribbed knit + club top bands)
// 5 = Boots (aerodynamic cleats + speed stripe + soleplate)
// 6 = Goalkeeper Gloves (padded latex grip + wrist strap)
// 7 = Eyes (white sclera, colored iris with limbal ring, dark pupil & corneal catchlight)
uniform int material_mode : hint_range(0, 7) = 0;

uniform vec3 primary_color : source_color = vec3(0.09, 0.34, 0.86);
uniform vec3 stripe_color : source_color = vec3(0.05, 0.20, 0.58);
uniform vec3 accent_color : source_color = vec3(0.98, 0.78, 0.14);
uniform vec3 number_color : source_color = vec3(0.97, 0.98, 1.0);
uniform vec3 number_outline_color : source_color = vec3(0.04, 0.06, 0.10);
uniform vec3 skin_color : source_color = vec3(0.86, 0.66, 0.52);
uniform vec3 hair_color : source_color = vec3(0.11, 0.08, 0.06);
uniform vec3 boot_color : source_color = vec3(0.98, 0.62, 0.08);
uniform vec3 glove_color : source_color = vec3(0.76, 0.98, 0.18);
uniform vec3 eye_color : source_color = vec3(0.26, 0.16, 0.09);
uniform float facial_hair_strength : hint_range(0.0, 1.0) = 0.35;
uniform float hair_fade_strength : hint_range(0.0, 1.0) = 0.32;
uniform float hair_style_variant : hint_range(0.0, 3.0) = 0.0;
uniform int jersey_number : hint_range(0, 99) = 10;

void vertex() {
	// Subtle rounded per-player athletic haircut variation (never conical; strictly skips eyebrows where UV.y > 1.05)
	if (material_mode == 3 && UV.y <= 1.05) {
		float crown_mask = smoothstep(0.28, 0.72, UV.y);
		float v_off = 0.0;
		if (hair_style_variant >= 0.5 && hair_style_variant < 1.5) {
			// Variant 1: Tighter buzz / high-fade crop
			v_off = -0.0032 * crown_mask;
		} else if (hair_style_variant >= 1.5 && hair_style_variant < 2.5) {
			// Variant 2: Slightly fuller rounded textured athletic top
			float tex_wave = sin(UV.x * 6.2831853 * 7.0 + UV.y * 8.0) * 0.0012;
			v_off = (0.0042 + tex_wave) * crown_mask;
		} else if (hair_style_variant >= 2.5) {
			// Variant 3: Rounded modern crop with gentle side-swept top fullness
			float side_bias = smoothstep(0.15, 0.85, sin(UV.x * 6.2831853 + 0.6) * 0.5 + 0.5);
			v_off = (0.0020 + 0.0028 * side_bias) * crown_mask;
		}
		VERTEX += normalize(NORMAL) * v_off;
	}
}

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

float hash_face(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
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
		NORMAL_MAP = fabric_weave_normal(fuv, 0.24);
		NORMAL_MAP_DEPTH = 0.45;

		vec3 col = primary_color;
		float is_print = 0.0;

		if (is_sleeve) {
			float cuff = smoothstep(1.76, 1.80, UV.y);
			col = mix(primary_color, stripe_color, 0.16) * weave_lum;
			col = mix(col, accent_color, cuff * 0.88);
		} else {
			float local_x_band = UV.x < 0.5 ? (UV.x * 2.0) : ((UV.x - 0.5) * 2.0);
			float stripe = step(0.5, fract(local_x_band * 3.5 + 0.25));
			col = mix(primary_color, stripe_color, stripe * 0.42) * weave_lum;

			float collar_trim = smoothstep(0.915, 0.955, UV.y);
			float hem_trim = 1.0 - smoothstep(0.025, 0.06, UV.y);
			col = mix(col, accent_color, max(collar_trim * 0.92, hem_trim * 0.45));

			if (UV.x >= 0.505) {
				vec2 back_uv = UV - vec2(0.75, 0.52);
				vec2 back_scale = vec2(0.185, 0.255);
				vec2 nm = number_masks(back_uv, back_scale, jersey_number);
				col = mix(col, number_outline_color, nm.y * 0.82);
				col = mix(col, number_color, nm.x);
				is_print = max(is_print, nm.x);
			} else if (UV.x <= 0.495) {
				vec2 cp = (UV - vec2(0.345, 0.69)) / vec2(0.044, 0.062);
				float shield_d = max(abs(cp.x) - mix(0.85, 0.18, clamp(-cp.y * 0.65 + 0.35, 0.0, 1.0)), abs(cp.y) - 0.92);
				float crest_outer = 1.0 - smoothstep(-0.08, 0.08, shield_d);
				float crest_inner = 1.0 - smoothstep(-0.28, -0.14, shield_d);
				col = mix(col, accent_color, crest_outer);
				col = mix(col, number_color, crest_inner * 0.82);
				is_print = max(is_print, crest_outer * 0.6);

				vec2 front_uv = UV - vec2(0.165, 0.67);
				vec2 front_scale = vec2(0.072, 0.105);
				vec2 fnm = number_masks(front_uv, front_scale, jersey_number);
				col = mix(col, number_outline_color, fnm.y * 0.78);
				col = mix(col, number_color, fnm.x);
				is_print = max(is_print, fnm.x);
			}
		}

		vec3 sheen = mix(primary_color * 0.5 + vec3(0.5), vec3(0.95, 0.97, 1.0), 0.55) * (rim * 0.20 * (1.0 - is_print * 0.5));
		ALBEDO = col;
		EMISSION = sheen;
		ROUGHNESS = mix(0.64, 0.38, is_print);
		SPECULAR = mix(0.28, 0.42, is_print);
		METALLIC = 0.0;
	} else if (material_mode == 1) {
		// --- SHORTS: Seam-free front woven fabric + sleek outer-only side stripes ---
		bool is_pelvis = UV.y > 1.02;
		float v_loc = is_pelvis ? clamp((UV.y - 1.05) / 0.90, 0.0, 1.0) : clamp(UV.y / 0.95, 0.0, 1.0);
		vec2 suv = vec2(UV.x * 32.0, v_loc * 22.0);
		NORMAL_MAP = fabric_weave_normal(suv, 0.20);
		NORMAL_MAP_DEPTH = 0.38;
		float weave_lum = 0.975 + 0.025 * sin(suv.x * 6.2831853) * sin(suv.y * 6.2831853);
		float side_trim = 0.0;
		float hem_line = 0.0;
		if (is_pelvis) {
			float d_outer = min(abs(UV.x - 0.25), abs(UV.x - 0.75));
			side_trim = (1.0 - smoothstep(0.016, 0.026, d_outer)) * smoothstep(0.12, 0.30, v_loc);
		} else {
			float d_outer_leg = abs(UV.x - 0.50);
			side_trim = 1.0 - smoothstep(0.022, 0.036, d_outer_leg);
			hem_line = 1.0 - smoothstep(0.035, 0.065, v_loc);
		}
		vec3 col = primary_color * weave_lum;
		col = mix(col, accent_color, max(hem_line * 0.48, side_trim * 0.78));
		ALBEDO = col;
		EMISSION = vec3(0.85, 0.90, 1.0) * (rim * 0.10);
		ROUGHNESS = 0.66;
		SPECULAR = 0.24;
		METALLIC = 0.0;
	} else if (material_mode == 2) {
		// --- SKIN: 100% uniform warm realistic skin across forearms, hands, neck & face + crisp aligned facial map ---
		bool is_head = UV.y > 1.02;
		vec3 col = skin_color;
		float rough = 0.54;

		if (is_head) {
			float u = UV.x;
			float vn = clamp((UV.y - 1.05) / 0.90, 0.0, 1.0);
			float du = u - 0.50; // 0.0 dead center face (-Z)
			float abs_du = abs(du);
			float front_mask = 1.0 - smoothstep(0.14, 0.27, abs_du);

			// Subtle natural facial tonal variation (warm cheeks, forehead specular softness, subtle jaw contour)
			float cheek_d = length(vec2((abs_du - 0.082) / 0.052, (vn - 0.440) / 0.052));
			float cheek_blush = exp(-cheek_d * cheek_d) * front_mask;
			col = mix(col, skin_color * vec3(1.04, 0.92, 0.89), cheek_blush * 0.24);

			float forehead_hl = exp(-pow(du / 0.070, 2.0)) * exp(-pow((vn - 0.625) / 0.045, 2.0)) * front_mask;
			col = mix(col, min(skin_color * 1.07, vec3(1.0)), forehead_hl * 0.22);

			// Subtle under-jaw / temple ambient depth for strong masculine facial structure
			float temple_sh = exp(-pow((abs_du - 0.135) / 0.042, 2.0)) * smoothstep(0.28, 0.65, vn) * (1.0 - smoothstep(0.68, 0.82, vn));
			col = mix(col, skin_color * 0.88, temple_sh * 0.26);

			// Crisp upper lash line, eyelid crease & subtle lower lid framing eyeballs (at |du|=0.054, vn=0.520)
			vec2 ep = vec2((abs_du - 0.054) / 0.028, (vn - 0.520) / 0.020);
			float orbital_depth = exp(-pow(ep.x * 0.72, 2.0)) * exp(-pow((ep.y - 0.15) * 0.75, 2.0)) * front_mask;
			float lash_arc = exp(-pow(ep.x, 2.0) * 1.25) * exp(-pow((ep.y - 0.78), 2.0) * 8.5) * front_mask;
			float upper_crease = exp(-pow(ep.x * 0.92, 2.0)) * exp(-pow((ep.y - 1.28), 2.0) * 7.0) * front_mask;
			float lower_lid = exp(-pow(ep.x, 2.0) * 1.35) * exp(-pow((ep.y + 0.86), 2.0) * 6.5) * front_mask;
			col = mix(col, skin_color * 0.86, orbital_depth * 0.30);
			col = mix(col, skin_color * 0.34, lash_arc * 0.76);
			col = mix(col, skin_color * 0.76, upper_crease * 0.42);
			col = mix(col, skin_color * 0.78, lower_lid * 0.36);

			// Nose bridge highlight, subtle side-of-nose shading, under-nose shadow & crisp nostrils (tip vn=0.449, nostrils 0.432)
			float nose_hl = exp(-pow(du / 0.010, 2.0)) * exp(-pow((vn - 0.482) / 0.048, 2.0)) * front_mask;
			float nose_side = exp(-pow((abs_du - 0.020) / 0.010, 2.0)) * exp(-pow((vn - 0.472) / 0.046, 2.0)) * front_mask;
			float under_nose = exp(-pow(du / 0.024, 2.0)) * exp(-pow((vn - 0.422) / 0.011, 2.0)) * front_mask;
			float nostril = exp(-pow((abs_du - 0.015) / 0.0052, 2.0)) * exp(-pow((vn - 0.431) / 0.0058, 2.0)) * front_mask;
			col = mix(col, min(skin_color * 1.11, vec3(1.0)), nose_hl * 0.32);
			col = mix(col, skin_color * 0.86, nose_side * 0.28);
			col = mix(col, skin_color * 0.72, under_nose * 0.38);
			col = mix(col, skin_color * 0.34, nostril * 0.76);

			// Athletic natural lips + crisp mouth parting line + philtrum + subtle under-lip chin dip (vn=0.357)
			vec3 lip_tint = mix(skin_color * vec3(0.84, 0.58, 0.55), vec3(0.60, 0.30, 0.28), 0.30);
			float lip_w = 0.042;
			float smile_curve = -0.0038 * pow(du / max(lip_w, 0.001), 2.0);
			float mouth_y = 0.357 - smile_curve;
			float upper_lip_m = exp(-pow(du / (lip_w * 0.86), 2.0)) * exp(-pow((vn - (mouth_y + 0.010)) / 0.0095, 2.0)) * front_mask;
			float lower_lip_m = exp(-pow(du / (lip_w * 0.80), 2.0)) * exp(-pow((vn - (mouth_y - 0.011)) / 0.0115, 2.0)) * front_mask;
			float lip_mask = clamp(max(upper_lip_m, lower_lip_m), 0.0, 1.0);
			float mouth_line = exp(-pow(du / (lip_w * 0.96), 2.0)) * exp(-pow((vn - mouth_y) / 0.0034, 2.0)) * front_mask;
			float chin_dip = exp(-pow(du / 0.025, 2.0)) * exp(-pow((vn - (mouth_y - 0.030)) / 0.011, 2.0)) * front_mask;
			col = mix(col, lip_tint, lip_mask * 0.76);
			col = mix(col, lip_tint * 0.36, mouth_line * 0.86);
			col = mix(col, skin_color * 0.80, chin_dip * 0.34);
			rough = mix(rough, 0.42, lip_mask * 0.55);

			// Per-player subtle athletic beard / designer stubble variation (jawline, chin & light mustache)
			if (facial_hair_strength > 0.01) {
				float jaw_y_limit = 0.348 + 0.145 * smoothstep(0.055, 0.185, abs_du);
				float beard_area = smoothstep(0.12, 0.20, vn) * (1.0 - smoothstep(jaw_y_limit - 0.035, jaw_y_limit + 0.025, vn));
				beard_area *= (1.0 - smoothstep(0.155, 0.225, abs_du));
				float mouth_clear = 1.0 - smoothstep(0.030, 0.056, length(vec2(du / 1.15, (vn - mouth_y) * 1.35)));
				float stache = exp(-pow(du / 0.042, 2.0)) * exp(-pow((vn - (mouth_y + 0.026)) / 0.011, 2.0)) * front_mask;
				float stubble_zone = clamp(beard_area * (1.0 - mouth_clear * 0.92) + stache * 0.76, 0.0, 1.0);
				float grain = 0.68 + 0.32 * hash_face(floor(vec2(u * 280.0, vn * 240.0)));
				vec3 beard_col = mix(skin_color * 0.76, hair_color * 1.18 + vec3(0.05), 0.44);
				col = mix(col, beard_col, stubble_zone * facial_hair_strength * grain * 0.40);
				rough = mix(rough, 0.70, stubble_zone * facial_hair_strength * 0.42);
			}
		}

		// Strictly uniform smooth skin lighting across forearms, wrists, hands, ears, neck & face (no UV-scale normal seam!)
		float bounce_k = is_head ? 0.16 : 0.12;
		vec3 warm_bounce = col * vec3(bounce_k, bounce_k * 0.90, bounce_k * 0.82) + skin_color * vec3(1.10, 0.86, 0.72) * (rim * 0.12);
		ALBEDO = col;
		EMISSION = warm_bounce;
		ROUGHNESS = rough;
		SPECULAR = 0.22;
		METALLIC = 0.0;
	} else if (material_mode == 3) {
		// --- HAIR & EYEBROWS: Seamless fine athletic hair strands (ZERO horizontal beanie stripes!) + smooth fade ---
		bool is_eyebrow = UV.y > 1.05;
		if (is_eyebrow) {
			float brow_fine = 0.92 + 0.08 * sin(UV.x * 78.0 + UV.y * 12.0);
			vec3 brow_col = mix(hair_color, skin_color * 0.42, 0.18) * brow_fine;
			ALBEDO = brow_col;
			EMISSION = vec3(0.0);
			ROUGHNESS = 0.72;
			SPECULAR = 0.16;
			METALLIC = 0.0;
		} else {
			float ang = UV.x * 6.2831853;
			float strand_a = sin(ang * 48.0 + sin(ang * 7.0) * 1.6);
			float strand_b = sin(ang * 98.0 - UV.y * 11.0);
			float tuft = 0.88 + 0.07 * strand_a + 0.05 * strand_b;
			// Smooth tapered barber fade near lower hairline/temples/nape
			float fade_t = (1.0 - smoothstep(0.02, 0.28, UV.y)) * hair_fade_strength;
			// Subtle stadium floodlight crown sheen so dark hair reads with realistic depth instead of flat black
			float crown_sheen = smoothstep(0.32, 0.88, UV.y) * (0.55 + 0.45 * strand_a);
			vec3 base_hair = hair_color * tuft + vec3(0.055, 0.048, 0.042) * crown_sheen;
			vec3 col = mix(base_hair, mix(hair_color * 0.92, skin_color * 0.82, 0.50), fade_t);
			ALBEDO = col;
			EMISSION = (hair_color + vec3(0.14, 0.12, 0.11)) * (rim * 0.12 + crown_sheen * 0.05);
			ROUGHNESS = 0.68;
			SPECULAR = 0.24;
			METALLIC = 0.0;
		}
	} else if (material_mode == 4) {
		// --- SOCKS: Ribbed athletic knit + dual pro club bands near cuff ---
		vec2 kuv = vec2(UV.x * 46.0, UV.y * 18.0);
		NORMAL_MAP = fabric_weave_normal(kuv, 0.26);
		NORMAL_MAP_DEPTH = 0.48;
		float band1 = smoothstep(0.76, 0.79, UV.y) * (1.0 - smoothstep(0.89, 0.92, UV.y));
		float band2 = smoothstep(0.92, 0.94, UV.y) * (1.0 - smoothstep(0.97, 0.99, UV.y));
		vec3 col = mix(vec3(0.94, 0.95, 0.98), primary_color, band1);
		col = mix(col, accent_color, band2);
		ALBEDO = col;
		EMISSION = vec3(0.88, 0.92, 0.98) * (rim * 0.09);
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
		EMISSION = boot_color * (rim * 0.09 * (1.0 - sole));
		ROUGHNESS = mix(0.26, 0.48, sole);
		SPECULAR = 0.56;
		METALLIC = mix(0.14, 0.05, sole);
	} else if (material_mode == 6) {
		// --- GOALKEEPER GLOVES: Padded textured latex grip + wrist strap ---
		vec2 guv = UV * vec2(26.0, 26.0);
		NORMAL_MAP = fabric_weave_normal(guv, 0.28);
		NORMAL_MAP_DEPTH = 0.48;
		float strap = 1.0 - smoothstep(0.16, 0.22, UV.y);
		float knuckle = smoothstep(0.42, 0.48, UV.y) * (1.0 - smoothstep(0.56, 0.62, UV.y));
		vec3 col = mix(glove_color, vec3(0.10, 0.11, 0.14), strap);
		col = mix(col, accent_color, knuckle * 0.55);
		ALBEDO = col;
		EMISSION = glove_color * (0.12 + rim * 0.14) * (1.0 - strap);
		ROUGHNESS = 0.38;
		SPECULAR = 0.40;
		METALLIC = 0.02;
	} else {
		// --- EYES: Crisp white sclera, rich colored iris with limbal ring, dark pupil & dual corneal catchlights ---
		vec2 ep = (UV - vec2(0.50, 0.48)) * vec2(1.42, 1.04);
		float r = length(ep);
		float ang = atan(ep.y, ep.x);

		// Clean off-white sclera with soft inner/outer corner warmth & realistic upper-eyelid cast shadow
		vec3 sclera = mix(vec3(0.95, 0.94, 0.92), vec3(0.84, 0.72, 0.68), smoothstep(0.46, 0.74, abs(UV.x - 0.5) * 2.0));
		float lid_shadow = smoothstep(0.60, 0.90, UV.y);
		float lash_border = smoothstep(0.76, 0.92, UV.y);
		sclera *= mix(1.0, 0.54, lid_shadow);

		// Colored iris with crisp radial stroma fibers & dark outer limbal ring
		float iris_mask = 1.0 - smoothstep(0.30, 0.35, r);
		float limbal = smoothstep(0.24, 0.32, r) * iris_mask;
		float fibers = 0.82 + 0.18 * sin(ang * 16.0 + r * 22.0);
		vec3 iris_col = mix(eye_color * fibers * 1.32, eye_color * 0.30, limbal);

		// Sharp dark pupil + bright primary & secondary stadium specular catchlights
		float pupil_mask = 1.0 - smoothstep(0.145, 0.175, r);
		float catch1 = 1.0 - smoothstep(0.040, 0.075, length(ep - vec2(0.088, 0.085)));
		float catch2 = 1.0 - smoothstep(0.022, 0.044, length(ep - vec2(-0.072, -0.060)));

		vec3 col = mix(sclera, iris_col, iris_mask);
		col = mix(col, vec3(0.025, 0.030, 0.040), pupil_mask);
		col = mix(col, vec3(1.0), clamp(catch1 * 0.92 + catch2 * 0.42, 0.0, 1.0));
		col = mix(col, skin_color * 0.28, lash_border * 0.82);

		ALBEDO = col;
		EMISSION = vec3(1.0) * (catch1 * 0.48 + catch2 * 0.16) + col * 0.16;
		ROUGHNESS = 0.08;
		SPECULAR = 0.78;
		METALLIC = 0.0;
	}
}
