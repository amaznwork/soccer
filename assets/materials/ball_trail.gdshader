shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

uniform float hdr_glow : hint_range(1.0, 4.0) = 2.35;

void fragment() {
	float edge = abs(UV.y - 0.5) * 2.0;
	float outer_aura = 1.0 - smoothstep(0.18, 1.0, edge);
	float inner_core = 1.0 - smoothstep(0.0, 0.42, edge);

	float tail_fade = smoothstep(0.0, 0.62, UV.x);
	float head_soft = 1.0 - smoothstep(0.95, 1.0, UV.x);

	vec3 hot_col = mix(COLOR.rgb, vec3(1.0, 0.99, 0.92), inner_core * 0.68);
	ALBEDO = hot_col * hdr_glow;
	ALPHA = clamp(COLOR.a * outer_aura * tail_fade * head_soft, 0.0, 1.0);
}
