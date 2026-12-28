shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

uniform vec3 ring_color : source_color = vec3(1.0, 0.88, 0.18);
uniform float hdr_glow : hint_range(1.0, 3.5) = 1.8;

void fragment() {
	vec2 p = UV * 2.0 - vec2(1.0);
	float r = length(p);
	float pulse = 0.04 * sin(TIME * 6.5);

	// Crisp outer target ring + glowing center dot
	float outer_ring = 1.0 - smoothstep(0.06, 0.14, abs(r - (0.76 + pulse)));
	float inner_dot = 1.0 - smoothstep(0.14, 0.24, r);
	float halo = (1.0 - smoothstep(0.2, 0.98, r)) * 0.28;

	float mask = clamp(max(outer_ring, inner_dot) + halo, 0.0, 1.0);
	ALBEDO = ring_color * hdr_glow;
	ALPHA = mask * 0.92;
}
