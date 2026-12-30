shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

uniform vec3 arc_color : source_color = vec3(1.0, 0.82, 0.08);
uniform vec3 rim_color : source_color = vec3(0.24, 0.12, 0.02);
uniform float hdr_glow : hint_range(1.0, 3.5) = 2.05;
uniform float pulse_speed : hint_range(0.0, 10.0) = 3.8;
uniform float free_kick_style : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	// Crisp contrast silhouette across ribbon width (UV.y: 0..1)
	float edge_dist = abs(UV.y - 0.5) * 2.0;
	float outer_mask = 1.0 - smoothstep(0.82, 1.0, edge_dist);
	float gold_core = 1.0 - smoothstep(0.56, 0.78, edge_dist);
	float hot_center = 1.0 - smoothstep(0.0, 0.36, edge_dist);

	// Energetic forward-flowing chevrons/segments along the arc
	float flow = fract(UV.x * 16.0 - TIME * pulse_speed * 0.65);
	float seg_boost = 0.82 + 0.32 * smoothstep(0.08, 0.45, flow) * (1.0 - smoothstep(0.62, 0.92, flow));

	// Sleek translucent chevron/dot cutouts when free_kick_style = 1.0 (never obscures wall or GK!)
	float fk_phase = fract(UV.x * 22.0 - TIME * pulse_speed * 0.55 - edge_dist * 0.32);
	float fk_chevron = smoothstep(0.16, 0.34, fk_phase) * (1.0 - smoothstep(0.58, 0.76, fk_phase));
	float fk_alpha_mask = mix(1.0, fk_chevron * 0.82, free_kick_style);

	vec3 core_col = mix(arc_color, vec3(1.0, 0.99, 0.82), hot_center * 0.65) * COLOR.rgb * hdr_glow * seg_boost;
	vec3 final_col = mix(rim_color, core_col, gold_core);

	ALBEDO = final_col;
	ALPHA = clamp(COLOR.a * outer_mask * fk_alpha_mask, 0.0, 1.0);
}
