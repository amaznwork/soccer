shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 primary_color : source_color = vec3(0.10, 0.34, 0.86);
uniform vec3 stripe_color : source_color = vec3(0.06, 0.22, 0.62);
uniform vec3 accent_color : source_color = vec3(0.98, 0.76, 0.14);
uniform vec3 number_color : source_color = vec3(0.97, 0.98, 1.0);
uniform vec3 number_outline_color : source_color = vec3(0.04, 0.06, 0.10);
uniform int jersey_number : hint_range(0, 99) = 10;

varying vec3 local_pos;
varying vec3 local_nrm;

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

// Signed distance for athletic sports block digits 0..9 in normalized space [-0.5..0.5, -0.5..0.5]
float sd_digit(vec2 p, int d) {
	float t = 0.095;
	float w = 0.30;
	float h = 0.42;

	// Segment bitmask:
	// 0: top, 1: top-left, 2: top-right, 3: mid, 4: bot-left, 5: bot-right, 6: bot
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

// Returns vec2(fill_mask, outline_mask) for 1- or 2-digit athletic number in normalized area
vec2 number_masks(vec2 uv, float scale, int num) {
	int clamped = clamp(num, 0, 99);
	float d = 1e5;
	if (clamped < 10) {
		vec2 p = uv / scale;
		d = sd_digit(p, clamped);
	} else {
		int tens = clamped / 10;
		int ones = clamped - tens * 10;
		float spacing = 0.42 * scale;
		float pair_scale = scale * 0.90;
		vec2 p_left = (uv - vec2(-spacing, 0.0)) / pair_scale;
		vec2 p_right = (uv - vec2(spacing, 0.0)) / pair_scale;
		d = min(sd_digit(p_left, tens), sd_digit(p_right, ones));
	}
	float aa = max(fwidth(d) * 1.25, 0.018);
	float fill = 1.0 - smoothstep(-aa, aa, d);
	float outline = 1.0 - smoothstep(0.055 - aa, 0.055 + aa, d);
	return vec2(fill, outline);
}

void vertex() {
	local_pos = VERTEX;
	local_nrm = NORMAL;
}

void fragment() {
	// Vertical athletic jersey stripes + breathable micro-mesh fabric weave
	float stripe = step(0.5, fract((local_pos.x + 0.3) * 6.5));
	float weave = 0.96 + 0.04 * sin(local_pos.x * 260.0) * sin(local_pos.y * 260.0);
	vec3 col = mix(primary_color, stripe_color, stripe * 0.45) * weave;

	// Athletic collar/shoulder & hem trim
	if (local_pos.y > 0.22 || local_pos.y < -0.22) {
		col = mix(col, accent_color, 0.85);
	}

	// Crisp large dorsal number on BACK of torso (local +Z since player faces -Z)
	float is_print = 0.0;
	if (local_nrm.z > 0.65) {
		vec2 back_uv = vec2(local_pos.x, local_pos.y - 0.012);
		vec2 nm = number_masks(back_uv, 0.295, jersey_number);
		col = mix(col, number_outline_color, nm.y * 0.78);
		col = mix(col, number_color, nm.x);
		is_print = max(is_print, nm.x);
	}

	// Front chest (local -Z): club crest on front-left (-X) + crisp player number on front-right (+X)
	if (local_nrm.z < -0.65) {
		float crest_outer = 1.0 - smoothstep(0.036, 0.044, length(local_pos.xy - vec2(-0.11, 0.105)));
		float crest_inner = 1.0 - smoothstep(0.020, 0.026, length(local_pos.xy - vec2(-0.11, 0.105)));
		col = mix(col, accent_color, crest_outer);
		col = mix(col, number_color, crest_inner * 0.75);

		// Un-mirrored front UV: looking at front (-Z -> +Z), viewer's right is -X
		vec2 chest_uv = vec2(-(local_pos.x - 0.105), local_pos.y - 0.095);
		vec2 cnm = number_masks(chest_uv, 0.105, jersey_number);
		col = mix(col, number_outline_color, cnm.y * 0.72);
		col = mix(col, number_color, cnm.x);
		is_print = max(is_print, cnm.x);
	}

	ALBEDO = col;
	ROUGHNESS = mix(0.62, 0.42, is_print);
	SPECULAR = mix(0.24, 0.36, is_print);
	METALLIC = 0.0;
}
