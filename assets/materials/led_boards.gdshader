shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 bg_dark : source_color = vec3(0.028, 0.055, 0.125);
uniform vec3 brand_cyan : source_color = vec3(0.08, 0.78, 1.0);
uniform vec3 brand_gold : source_color = vec3(1.0, 0.80, 0.16);
uniform vec3 brand_blue : source_color = vec3(0.14, 0.46, 0.98);
uniform vec3 brand_white : source_color = vec3(0.96, 0.98, 1.0);
uniform float panel_repeat : hint_range(2.0, 28.0) = 10.0;
uniform float scroll_speed : hint_range(0.01, 0.5) = 0.065;
uniform float led_emission : hint_range(0.0, 3.0) = 1.05;
uniform float goal_flash : hint_range(0.0, 1.0) = 0.0;
// Tile physical width/height ratio (~5.85m / 0.90m = 6.5) so circles & letters stay 100% proportional!
uniform float tile_aspect : hint_range(2.5, 10.0) = 6.4;

float sd_box(vec2 p, vec2 b) {
	vec2 d = abs(p) - b;
	return length(max(d, vec2(0.0))) + min(max(d.x, d.y), 0.0);
}

float sd_segment(vec2 p, vec2 a, vec2 b) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-5), 0.0, 1.0);
	return length(pa - ba * h);
}

// Crisp aspect-corrected athletic letter SDFs in local box [-0.42..0.42] x [-0.5..0.5]
float sd_letter_F(vec2 p) {
	float v = sd_box(p - vec2(-0.22, 0.0), vec2(0.10, 0.44));
	float t = sd_box(p - vec2(0.02, 0.34), vec2(0.32, 0.10));
	float m = sd_box(p - vec2(-0.02, 0.03), vec2(0.24, 0.095));
	return min(min(v, t), m);
}

float sd_letter_C(vec2 p) {
	float outer = sd_box(p, vec2(0.33, 0.44));
	float inner = sd_box(p, vec2(0.14, 0.24));
	float cut = sd_box(p - vec2(0.24, 0.0), vec2(0.20, 0.19));
	return max(max(outer, -inner), -cut);
}

float sd_letter_P(vec2 p) {
	float v = sd_box(p - vec2(-0.22, 0.0), vec2(0.10, 0.44));
	float loop_o = sd_box(p - vec2(0.01, 0.18), vec2(0.31, 0.26));
	float loop_i = sd_box(p - vec2(0.01, 0.18), vec2(0.12, 0.09));
	return min(v, max(loop_o, -loop_i));
}

float sd_letter_R(vec2 p) {
	float p_part = sd_letter_P(p);
	float leg = sd_segment(p, vec2(0.02, -0.02), vec2(0.26, -0.38)) - 0.095;
	return min(p_part, leg);
}

float sd_letter_O(vec2 p) {
	float outer = sd_box(p, vec2(0.33, 0.44));
	float inner = sd_box(p, vec2(0.14, 0.24));
	return max(outer, -inner);
}

// Centered, uncut broadcast stadium banner: [Crest] >>  FC PRO  <<
vec2 tournament_graphics(vec2 p) {
	// Convert normalized tile UV [0..1]x[0..1] into isotropic aspect-corrected space x in [0..tile_aspect], y in [0..1]
	vec2 q = vec2(p.x * tile_aspect, p.y);
	float cx_mid = tile_aspect * 0.5;

	// 1. True circular stadium crest emblem on left side (well inside padding!)
	vec2 crest_c = vec2(cx_mid - 2.25, 0.50);
	float d_crest = length(q - crest_c);
	float ring = 1.0 - smoothstep(0.030, 0.052, abs(d_crest - 0.26));
	float core = 1.0 - smoothstep(0.11, 0.14, d_crest);
	float accent_gfx = max(ring, core * 0.85);

	// 2. Kinetic broadcast chevrons framing "FC PRO" cleanly on left and right
	vec2 c1 = vec2(q.x - (cx_mid - 1.62), abs(q.y - 0.50));
	float ch_l1 = 1.0 - smoothstep(0.035, 0.060, abs(c1.x - c1.y * 0.48)) * step(c1.y, 0.34);
	ch_l1 *= step(c1.y, 0.34);
	vec2 c2 = vec2(q.x - (cx_mid - 1.38), abs(q.y - 0.50));
	float ch_l2 = (1.0 - smoothstep(0.035, 0.060, abs(c2.x - c2.y * 0.48))) * step(c2.y, 0.34);

	vec2 c3 = vec2((cx_mid + 2.15) - q.x, abs(q.y - 0.50));
	float ch_r1 = (1.0 - smoothstep(0.035, 0.060, abs(c3.x - c3.y * 0.48))) * step(c3.y, 0.34);
	accent_gfx = max(accent_gfx, max(max(ch_l1, ch_l2 * 0.8), ch_r1 * 0.85));

	// 3. Complete, centered, uncut "FC PRO" broadcast typography!
	float ly = (q.y - 0.50) / 0.58;
	float text_y_mask = step(abs(ly), 0.54);
	float d_txt = 1e5;
	// Letter positions centered around cx_mid with generous spacing and zero clipping
	d_txt = min(d_txt, sd_letter_F(vec2((q.x - (cx_mid - 0.88)) / 0.58, ly)));
	d_txt = min(d_txt, sd_letter_C(vec2((q.x - (cx_mid - 0.36)) / 0.58, ly)));
	d_txt = min(d_txt, sd_letter_P(vec2((q.x - (cx_mid + 0.36)) / 0.58, ly)));
	d_txt = min(d_txt, sd_letter_R(vec2((q.x - (cx_mid + 0.88)) / 0.58, ly)));
	d_txt = min(d_txt, sd_letter_O(vec2((q.x - (cx_mid + 1.40)) / 0.58, ly)));

	float white_gfx = text_y_mask * (1.0 - smoothstep(-0.028, 0.028, d_txt));
	return vec2(clamp(white_gfx, 0.0, 1.0), clamp(accent_gfx, 0.0, 1.0));
}

void fragment() {
	// Brushed dark aluminum bezel top/bottom
	float bezel = clamp(step(UV.y, 0.085) + step(0.915, UV.y), 0.0, 1.0);

	float scroll = TIME * (scroll_speed + goal_flash * 0.22);
	float u_raw = UV.x * panel_repeat - scroll;
	float px = fract(u_raw);
	float panel_id = mod(floor(u_raw), 3.0);
	vec2 p = vec2(px, 1.0 - clamp((UV.y - 0.085) / 0.83, 0.0, 1.0));

	vec3 accent = brand_cyan;
	if (panel_id > 1.5) {
		accent = brand_gold;
	} else if (panel_id > 0.5) {
		accent = brand_blue;
	}

	// Dynamic animated stadium LED gradient wave + clean vertical tile divider
	float wave = 0.5 + 0.5 * sin(UV.x * 22.0 - TIME * 2.4 + p.y * 2.8);
	vec3 led_col = mix(bg_dark, accent * 0.32, wave * 0.52);

	// Crisp thin accent bars along top & bottom of active LED strip
	float top_bot_bar = clamp(step(0.92, p.y) + step(p.y, 0.08), 0.0, 1.0);
	led_col = mix(led_col, accent, top_bot_bar * 0.88);

	// Crisp "FC PRO" white lettering + colored crest/chevrons
	vec2 gfx = tournament_graphics(p);
	led_col = mix(led_col, mix(accent, brand_white, 0.35), gfx.y * 0.90);
	led_col = mix(led_col, brand_white, gfx.x * 0.96);

	// Goal celebration kinetic strobe sweep across all perimeter LED boards
	if (goal_flash > 0.001) {
		float sweep = 0.5 + 0.5 * sin(UV.x * 46.0 - TIME * 15.0);
		vec3 cel_col = mix(brand_gold, brand_cyan, sweep);
		float pulse = 0.68 + 0.32 * sin(TIME * 18.0);
		led_col = mix(led_col, cel_col * (1.15 * pulse), goal_flash * 0.84);
	}

	// Subtle physical LED diode matrix grid
	float scan_y = 0.91 + 0.09 * sin(p.y * 54.0);
	float scan_x = 0.94 + 0.06 * sin(px * 96.0);
	led_col *= scan_y * scan_x;

	vec3 bezel_col = vec3(0.08, 0.10, 0.14);
	ALBEDO = mix(led_col, bezel_col, bezel);
	float final_emit = led_emission * (1.0 + goal_flash * 0.72);
	EMISSION = mix(led_col * final_emit, vec3(0.0), bezel);
	ROUGHNESS = mix(0.24, 0.42, bezel);
	METALLIC = mix(0.08, 0.72, bezel);
}
