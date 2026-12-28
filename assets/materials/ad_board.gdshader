shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 bg_dark : source_color = vec3(0.04, 0.07, 0.14);
uniform vec3 brand_cyan : source_color = vec3(0.14, 0.72, 0.98);
uniform vec3 brand_gold : source_color = vec3(0.96, 0.76, 0.18);
uniform vec3 brand_white : source_color = vec3(0.92, 0.95, 0.99);
uniform float panel_repeat : hint_range(2.0, 24.0) = 10.0;
uniform float led_emission : hint_range(0.0, 2.0) = 0.65;

void fragment() {
	// Sleek top/bottom brushed metal bezel frame
	float bezel = step(UV.y, 0.09) + step(0.91, UV.y);
	bezel = clamp(bezel, 0.0, 1.0);

	// Repeating modern LED sports broadcast graphic panels
	float px = fract(UV.x * panel_repeat - TIME * 0.045);
	float panel_id = mod(floor(UV.x * panel_repeat - TIME * 0.045), 3.0);
	vec2 p = vec2(px, (UV.y - 0.09) / 0.82);

	vec3 accent = brand_cyan;
	if (panel_id > 1.5) {
		accent = brand_gold;
	} else if (panel_id > 0.5) {
		accent = vec3(0.22, 0.50, 0.96);
	}

	// Clean angled diagonal kinetic sports slash + sleek graphic bar + emblem badge
	float diag_1 = 1.0 - smoothstep(0.04, 0.07, abs((p.x - 0.18) - (p.y - 0.5) * 0.25));
	float diag_2 = 1.0 - smoothstep(0.018, 0.032, abs((p.x - 0.28) - (p.y - 0.5) * 0.25));

	// Stylized geometric sponsor typography blocks (clean horizontal bars)
	float text_band = step(0.32, p.x) * step(p.x, 0.82) * step(0.32, p.y) * step(p.y, 0.68);
	float glyph_cols = step(0.24, fract(p.x * 22.0));
	float glyph_mid = step(0.45, p.y) * step(p.y, 0.56);
	float glyph_mask = text_band * max(glyph_cols * step(0.36, p.y) * step(p.y, 0.64), glyph_mid * 0.45);

	// Crisp thin LED border lines along top & bottom of screen
	float edge_line = step(0.92, p.y) + step(p.y, 0.08);
	edge_line = clamp(edge_line, 0.0, 1.0);

	// Subtle LED pixel scanline texture
	float scan = 0.90 + 0.10 * sin(p.y * 42.0);

	vec3 led_col = bg_dark;
	led_col = mix(led_col, accent * 0.85, diag_1 * 0.92);
	led_col = mix(led_col, brand_white, diag_2 * 0.85);
	led_col = mix(led_col, brand_white, glyph_mask * 0.82);
	led_col = mix(led_col, accent, edge_line * 0.85);
	led_col *= scan;

	vec3 bezel_col = vec3(0.09, 0.11, 0.15);
	ALBEDO = mix(led_col, bezel_col, bezel);
	EMISSION = mix(led_col * led_emission, vec3(0.0), bezel);
	ROUGHNESS = mix(0.28, 0.45, bezel);
	METALLIC = mix(0.08, 0.65, bezel);
}
