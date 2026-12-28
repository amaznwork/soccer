shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

uniform vec3 ring_color : source_color = vec3(0.28, 0.92, 1.0);
uniform vec3 accent_color : source_color = vec3(1.0, 0.86, 0.24);
uniform float pulse_speed : hint_range(0.5, 8.0) = 3.2;

void fragment() {
	vec2 p = UV * 2.0 - vec2(1.0);
	float r = length(p);
	float angle = atan(p.y, p.x);

	float pulse = 0.5 + 0.5 * sin(TIME * pulse_speed);
	float ring_outer = 1.0 - smoothstep(0.055, 0.095, abs(r - 0.78));
	float ring_inner = (1.0 - smoothstep(0.02, 0.05, abs(r - 0.58))) * 0.45;
	// Subtle forward directional chevron indicator along -Z (UV.y near 0)
	float arrow = smoothstep(0.75, 0.96, sin(-angle)) * (1.0 - smoothstep(0.08, 0.18, abs(r - 0.88)));

	float mask = clamp(ring_outer * 0.88 + ring_inner + arrow * 0.95, 0.0, 1.0);
	vec3 col = mix(ring_color, accent_color, arrow * 0.85 + pulse * 0.22);

	ALBEDO = col * (1.55 + 0.35 * pulse);
	ALPHA = mask * 0.82;
}
