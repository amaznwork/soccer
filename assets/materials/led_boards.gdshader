shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 bg_dark : source_color = vec3(0.03, 0.06, 0.13);
uniform vec3 brand_cyan : source_color = vec3(0.08, 0.76, 1.0);
uniform vec3 brand_gold : source_color = vec3(1.0, 0.78, 0.14);
uniform vec3 brand_blue : source_color = vec3(0.14, 0.44, 0.98);
uniform vec3 brand_white : source_color = vec3(0.95, 0.97, 1.0);
uniform float panel_repeat : hint_range(2.0, 28.0) = 12.0;
uniform float scroll_speed : hint_range(0.01, 0.5) = 0.085;
uniform float led_emission : hint_range(0.0, 3.0) = 1.05;
uniform float goal_flash : hint_range(0.0, 1.0) = 0.0;

float sd_box(vec2 p, vec2 b) {
	vec2 d = abs(p) - b;
	return length(max(d, vec2(0.0))) + min(max(d.x, d.y), 0.0);
}

// Clean geometric tournament badge + block typography ("FC PRO" style bars)
float tournament_graphics(vec2 p) {
	// Circular hexagonal-feel emblem on left side of panel
	float ring = 1.0 - smoothstep(0.012, 0.022, abs(length((p - vec2(0.13, 0.50)) * vec2(2.6, 1.0)) - 0.24));
	float core = 1.0 - smoothstep(0.10, 0.13, length((p - vec2(0.13, 0.50)) * vec2(2.6, 1.0)));

	// Crisp angled kinetic sports chevrons
	float ch1 = 1.0 - smoothstep(0.018, 0.030, abs((p.x - 0.25) - abs(p.y - 0.5) * 0.18));
	float ch2 = 1.0 - smoothstep(0.014, 0.024, abs((p.x - 0.31) - abs(p.y - 0.5) * 0.18));

	// Clean athletic lettering blocks (5 crisp modular letter slots)
	float text_area = step(0.38, p.x) * step(p.x, 0.86) * step(0.26, p.y) * step(p.y, 0.74);
	float slot_u = fract((p.x - 0.38) / 0.096);
	float slot_id = floor((p.x - 0.38) / 0.096);
	vec2 lp = vec2(slot_u - 0.5, (p.y - 0.5) / 0.48);

	float letter = 1e5;
	float box_outer = sd_box(lp, vec2(0.34, 0.42));
	float box_inner = sd_box(lp, vec2(0.15, 0.20));
	if (slot_id < 0.5) {
		// Stylized "F"
		float l_v = sd_box(lp - vec2(-0.20, 0.0), vec2(0.12, 0.42));
		float l_t = sd_box(lp - vec2(0.02, 0.30), vec2(0.32, 0.12));
		float l_m = sd_box(lp - vec2(-0.04, 0.02), vec2(0.24, 0.11));
		letter = min(min(l_v, l_t), l_m);
	} else if (slot_id < 1.5) {
		// Stylized "C"
		float cut = sd_box(lp - vec2(0.22, 0.0), vec2(0.22, 0.18));
		letter = max(max(box_outer, -box_inner), -cut);
	} else if (slot_id < 2.5) {
		// Accent separator slash
		letter = sd_box(vec2(lp.x - lp.y * 0.25, lp.y), vec2(0.09, 0.38));
	} else if (slot_id < 3.5) {
		// Stylized "P"
		float p_v = sd_box(lp - vec2(-0.20, 0.0), vec2(0.12, 0.42));
		float p_loop = max(sd_box(lp - vec2(0.02, 0.16), vec2(0.30, 0.26)), -sd_box(lp - vec2(0.02, 0.16), vec2(0.12, 0.10)));
		letter = min(p_v, p_loop);
	} else {
		// Stylized "O" / Stadium crest square
		letter = max(box_outer, -box_inner);
	}
	float glyph = text_area * (1.0 - smoothstep(-0.03, 0.03, letter));
	return clamp(max(max(ring, core * 0.7), max(max(ch1, ch2), glyph)), 0.0, 1.0);
}

void fragment() {
	// Brushed dark aluminum bezel top/bottom
	float bezel = clamp(step(UV.y, 0.085) + step(0.915, UV.y), 0.0, 1.0);

	float scroll = TIME * (scroll_speed + goal_flash * 0.24);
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

	// Dynamic animated background gradient wave
	float wave = 0.5 + 0.5 * sin(UV.x * 24.0 - TIME * 2.6 + p.y * 3.0);
	vec3 led_col = mix(bg_dark, accent * 0.34, wave * 0.55);

	float gfx = tournament_graphics(p);
	float top_bot_bar = clamp(step(0.91, p.y) + step(p.y, 0.09), 0.0, 1.0);
	led_col = mix(led_col, accent, top_bot_bar * 0.90);
	led_col = mix(led_col, brand_white, gfx * 0.92);

	// Goal celebration kinetic strobe sweep across all perimeter LED boards
	if (goal_flash > 0.001) {
		float sweep = 0.5 + 0.5 * sin(UV.x * 48.0 - TIME * 16.0);
		vec3 cel_col = mix(brand_gold, brand_cyan, sweep);
		float pulse = 0.65 + 0.35 * sin(TIME * 18.0);
		led_col = mix(led_col, cel_col * (1.15 * pulse), goal_flash * 0.85);
	}

	// Subtle physical LED diode matrix grid
	float scan_y = 0.90 + 0.10 * sin(p.y * 56.0);
	float scan_x = 0.94 + 0.06 * sin(px * 92.0);
	led_col *= scan_y * scan_x;

	vec3 bezel_col = vec3(0.08, 0.10, 0.14);
	ALBEDO = mix(led_col, bezel_col, bezel);
	float final_emit = led_emission * (1.0 + goal_flash * 0.72);
	EMISSION = mix(led_col * final_emit, vec3(0.0), bezel);
	ROUGHNESS = mix(0.24, 0.42, bezel);
	METALLIC = mix(0.08, 0.72, bezel);
}
