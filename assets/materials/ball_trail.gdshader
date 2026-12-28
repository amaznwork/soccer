shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

uniform float hdr_glow : hint_range(1.0, 3.5) = 1.55;

void fragment() {
	float edge = abs(UV.y - 0.5) * 2.0;
	float ribbon = 1.0 - smoothstep(0.18, 1.0, edge);
	float tail_fade = smoothstep(0.0, 0.85, UV.x);
	float head_soft = 1.0 - smoothstep(0.94, 1.0, UV.x);

	ALBEDO = COLOR.rgb * hdr_glow;
	ALPHA = clamp(COLOR.a * ribbon * tail_fade * head_soft, 0.0, 1.0);
}
