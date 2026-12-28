shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

uniform vec3 arc_color : source_color = vec3(1.0, 0.86, 0.14);
uniform float hdr_glow : hint_range(1.0, 3.5) = 1.65;
uniform float pulse_speed : hint_range(0.0, 10.0) = 3.2;

void fragment() {
	// Soft ribbon core across UV.y (0..1)
	float edge_dist = abs(UV.y - 0.5) * 2.0;
	float core = 1.0 - smoothstep(0.42, 1.0, edge_dist);
	float inner_bright = 1.0 - smoothstep(0.0, 0.45, edge_dist);

	// Subtle forward-moving energy dash along UV.x so arc direction reads clearly
	float dash_wave = 0.82 + 0.18 * sin(UV.x * 26.0 - TIME * pulse_speed * 3.0);

	vec3 base_col = mix(arc_color, vec3(1.0, 0.98, 0.72), inner_bright * 0.55) * COLOR.rgb;
	ALBEDO = base_col * hdr_glow * dash_wave;
	ALPHA = clamp(COLOR.a * core, 0.0, 1.0);
}
