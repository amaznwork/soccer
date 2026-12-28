shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

uniform vec3 arc_color : source_color = vec3(1.0, 0.82, 0.08);
uniform vec3 rim_color : source_color = vec3(0.24, 0.12, 0.02);
uniform float hdr_glow : hint_range(1.0, 3.5) = 2.05;
uniform float pulse_speed : hint_range(0.0, 10.0) = 3.8;

void fragment() {
	// Crisp contrast silhouette across ribbon width (UV.y: 0..1)
	float edge_dist = abs(UV.y - 0.5) * 2.0;
	float outer_mask = 1.0 - smoothstep(0.82, 1.0, edge_dist);
	float gold_core = 1.0 - smoothstep(0.56, 0.78, edge_dist);
	float hot_center = 1.0 - smoothstep(0.0, 0.36, edge_dist);

	// Energetic forward-flowing chevrons/segments along the arc
	float flow = fract(UV.x * 16.0 - TIME * pulse_speed * 0.65);
	float seg_boost = 0.82 + 0.32 * smoothstep(0.08, 0.45, flow) * (1.0 - smoothstep(0.62, 0.92, flow));

	vec3 core_col = mix(arc_color, vec3(1.0, 0.99, 0.82), hot_center * 0.65) * COLOR.rgb * hdr_glow * seg_boost;
	vec3 final_col = mix(rim_color, core_col, gold_core);

	ALBEDO = final_col;
	ALPHA = clamp(COLOR.a * outer_mask, 0.0, 1.0);
}
