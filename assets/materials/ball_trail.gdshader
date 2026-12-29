shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

uniform float hdr_glow : hint_range(1.0, 4.5) = 2.45;
uniform float high_speed_hot : hint_range(0.0, 1.0) = 0.0;
uniform float power_shot_blaze : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	float edge = abs(UV.y - 0.5) * 2.0;
	float outer_aura = 1.0 - smoothstep(0.14, 1.0, edge);
	float inner_core = 1.0 - smoothstep(0.0, mix(0.40, 0.30, max(high_speed_hot, power_shot_blaze)), edge);
	float mid_band = (1.0 - smoothstep(0.22, 0.80, edge)) * (1.0 - inner_core);

	float tail_fade = smoothstep(0.0, 0.58, UV.x);
	float head_soft = 1.0 - smoothstep(0.95, 1.0, UV.x);

	vec3 rim_tint = mix(COLOR.rgb, vec3(1.0, 0.42, 0.04), high_speed_hot * 0.72);
	rim_tint = mix(rim_tint, vec3(1.0, 0.14, 0.04), power_shot_blaze * 0.86);
	vec3 core_tint = mix(vec3(1.0, 0.99, 0.90), vec3(1.0, 0.94, 0.55), high_speed_hot * 0.45);
	core_tint = mix(core_tint, vec3(1.0, 0.88, 0.26), power_shot_blaze * 0.65);
	vec3 hot_col = mix(rim_tint, core_tint, inner_core * mix(0.68, 0.92, max(high_speed_hot, power_shot_blaze)));
	hot_col += vec3(0.95, 0.34, 0.02) * mid_band * high_speed_hot * 0.55;
	hot_col += vec3(1.0, 0.22, 0.03) * mid_band * power_shot_blaze * 0.85;

	ALBEDO = hot_col * hdr_glow;
	ALPHA = clamp(COLOR.a * outer_aura * tail_fade * head_soft, 0.0, 1.0);
}
