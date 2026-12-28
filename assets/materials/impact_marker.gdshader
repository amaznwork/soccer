shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

uniform vec3 ring_color : source_color = vec3(1.0, 0.86, 0.10);
uniform vec3 dark_backdrop : source_color = vec3(0.08, 0.05, 0.02);
uniform float hdr_glow : hint_range(1.0, 4.0) = 2.45;

void fragment() {
	vec2 p = UV * 2.0 - vec2(1.0);
	float r = length(p);
	float pulse = 0.035 * sin(TIME * 7.0);

	// Dark rim backing ensures razor-sharp legibility against bright white goal netting
	float dark_outer = 1.0 - smoothstep(0.14, 0.22, abs(r - (0.72 + pulse)));
	float dark_center = 1.0 - smoothstep(0.20, 0.30, r);

	// Crisp glowing golden outer target ring + inner ring + crosshair ticks + bright bullseye dot
	float outer_ring = 1.0 - smoothstep(0.065, 0.125, abs(r - (0.72 + pulse)));
	float inner_dot = 1.0 - smoothstep(0.13, 0.21, r);

	float angle = atan(p.y, p.x);
	float ticks = step(0.86, abs(cos(angle * 2.0))) * (1.0 - smoothstep(0.05, 0.10, abs(r - 0.48)));

	float bright_mask = clamp(max(max(outer_ring, inner_dot), ticks * 0.9), 0.0, 1.0);
	float back_mask = clamp(max(dark_outer, dark_center), 0.0, 1.0);
	float soft_halo = (1.0 - smoothstep(0.25, 0.98, r)) * 0.24;

	vec3 bright_col = mix(ring_color, vec3(1.0, 0.99, 0.84), inner_dot * 0.65) * hdr_glow;
	vec3 final_col = mix(dark_backdrop, bright_col, bright_mask);

	ALBEDO = final_col;
	ALPHA = clamp(max(bright_mask, back_mask * 0.82) + soft_halo, 0.0, 1.0);
}
