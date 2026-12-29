shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Crisp 1024x1024 athletic dorsal digits atlas (5x2 grid for 0..9; R=fill, G=outline, A=alpha)
uniform sampler2D digits_atlas_tex : filter_linear_mipmap, repeat_disable;

uniform int jersey_number : hint_range(1, 99) = 10;
uniform vec3 digit_color : source_color = vec3(0.98, 0.99, 1.0);
uniform vec3 outline_color : source_color = vec3(0.04, 0.06, 0.12);
uniform float wetness : hint_range(0.0, 1.0) = 0.0;

vec2 sample_digit(int d, vec2 local_uv) {
	if (local_uv.x < 0.0 || local_uv.x > 1.0 || local_uv.y < 0.0 || local_uv.y > 1.0) {
		return vec2(0.0);
	}
	int di = clamp(d, 0, 9);
	float col_i = float(di % 5);
	float row_i = float(di / 5);
	vec2 atlas_uv = vec2((col_i + local_uv.x) * 0.2, (row_i + local_uv.y) * 0.5);
	return texture(digits_atlas_tex, atlas_uv).rg;
}

void fragment() {
	int num = clamp(jersey_number, 1, 99);
	vec2 res = vec2(0.0);
	if (num < 10) {
		// Single centered bold dorsal numeral
		vec2 d_uv = vec2((UV.x - 0.22) / 0.56, (UV.y - 0.06) / 0.88);
		res = sample_digit(num, d_uv);
	} else {
		// Balanced dual-digit athletic spacing (e.g. 10, 11)
		int tens = num / 10;
		int ones = num % 10;
		vec2 uv_l = vec2((UV.x - 0.04) / 0.45, (UV.y - 0.06) / 0.88);
		vec2 uv_r = vec2((UV.x - 0.51) / 0.45, (UV.y - 0.06) / 0.88);
		res = max(sample_digit(tens, uv_l), sample_digit(ones, uv_r));
	}

	float fill_m = smoothstep(0.32, 0.68, res.r);
	float out_m = smoothstep(0.30, 0.66, res.g);
	float alpha_m = max(fill_m, out_m);
	if (alpha_m < 0.42) {
		discard;
	}

	vec3 col = mix(outline_color, digit_color, fill_m);
	// Slight matte heat-press vinyl darkening in rain
	col *= mix(1.0, 0.91, wetness);

	ALBEDO = col;
	EMISSION = col * 0.06;
	ROUGHNESS = mix(0.46, 0.30, wetness);
	SPECULAR = mix(0.36, 0.52, wetness);
	METALLIC = 0.0;
}
