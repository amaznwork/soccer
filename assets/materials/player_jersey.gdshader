shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 primary_color : source_color = vec3(0.10, 0.34, 0.86);
uniform vec3 stripe_color : source_color = vec3(0.06, 0.22, 0.62);
uniform vec3 accent_color : source_color = vec3(0.98, 0.76, 0.14);
uniform vec3 number_color : source_color = vec3(0.97, 0.98, 1.0);

varying vec3 local_pos;
varying vec3 local_nrm;

float sd_box(vec2 p, vec2 b) {
	vec2 d = abs(p) - b;
	return length(max(d, vec2(0.0))) + min(max(d.x, d.y), 0.0);
}

// Clean procedural digit "1" and "0" for dorsal #10 on the back of the jersey (+Z local)
float digit_10_mask(vec2 p) {
	// Digit "1" on the left (x around -0.10)
	float d1_stem = sd_box(p - vec2(-0.10, 0.0), vec2(0.026, 0.135));
	float d1_top = sd_box(p - vec2(-0.125, 0.105), vec2(0.032, 0.024));
	float d1_base = sd_box(p - vec2(-0.10, -0.118), vec2(0.052, 0.022));
	float d1 = min(min(d1_stem, d1_top), d1_base);

	// Digit "0" on the right (x around +0.075)
	float d0_outer = sd_box(p - vec2(0.075, 0.0), vec2(0.078, 0.135));
	float d0_inner = sd_box(p - vec2(0.075, 0.0), vec2(0.034, 0.088));
	float d0 = max(d0_outer, -d0_inner);

	float d = min(d1, d0);
	return 1.0 - smoothstep(-0.008, 0.008, d);
}

void vertex() {
	local_pos = VERTEX;
	local_nrm = NORMAL;
}

void fragment() {
	// Vertical athletic jersey stripes
	float stripe = step(0.5, fract((local_pos.x + 0.3) * 6.5));
	vec3 col = mix(primary_color, stripe_color, stripe * 0.45);

	// Gold athletic shoulder & hem trim
	if (local_pos.y > 0.22 || local_pos.y < -0.22) {
		col = mix(col, accent_color, 0.85);
	}

	// Crisp dorsal number "10" on back of torso (local +Z since player faces -Z)
	if (local_nrm.z > 0.65) {
		vec2 back_uv = vec2(local_pos.x, local_pos.y - 0.01);
		float num_m = digit_10_mask(back_uv);
		col = mix(col, number_color, num_m);
	}

	// Small club crest badge on front-left chest (local -Z)
	if (local_nrm.z < -0.65) {
		float crest = 1.0 - smoothstep(0.035, 0.045, length(local_pos.xy - vec2(-0.10, 0.10)));
		col = mix(col, accent_color, crest);
	}

	ALBEDO = col;
	ROUGHNESS = 0.62;
	SPECULAR = 0.25;
	METALLIC = 0.0;
}
