shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;

uniform vec3 ring_color : source_color = vec3(1.0, 0.84, 0.22);
uniform vec3 core_color : source_color = vec3(1.0, 0.99, 0.88);
uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform float hdr_glow : hint_range(1.0, 4.5) = 2.85;

void fragment() {
	vec2 p = UV * 2.0 - vec2(1.0);
	float r = length(p);
	float angle = atan(p.y, p.x);

	// Truly hollow expanding primary ring from frame 1 (never hides the striker's cleat or ball)
	float primary_r = mix(0.28, 0.90, progress);
	float primary_w = mix(0.115, 0.045, progress);
	float ring_1 = 1.0 - smoothstep(primary_w * 0.30, primary_w, abs(r - primary_r));

	// Crisp secondary trailing hollow ring
	float secondary_r = mix(0.18, 0.68, progress);
	float secondary_w = mix(0.055, 0.025, progress);
	float ring_2 = (1.0 - smoothstep(secondary_w * 0.28, secondary_w, abs(r - secondary_r))) * 0.58;

	// Clean hollow interior cutout strictly inside the inner edge of the expanding wave
	float inner_cut = smoothstep(primary_r * 0.58, primary_r * 0.84, r);

	// Subtle kinetic starburst rays confined strictly outside the hollow core
	float ray_band = smoothstep(primary_r * 0.72, primary_r, r) * (1.0 - smoothstep(primary_r, min(primary_r + 0.24, 0.98), r));
	float rays = pow(max(0.0, cos(angle * 12.0)), 6.0) * ray_band * (1.0 - smoothstep(0.0, 0.60, progress));

	float fade = 1.0 - smoothstep(0.32, 1.0, progress);
	float mask = clamp((ring_1 + ring_2 + rays * 0.75) * inner_cut * fade, 0.0, 1.0);

	vec3 col = mix(ring_color, core_color, clamp(ring_1 * 0.72, 0.0, 1.0));
	ALBEDO = col * hdr_glow * fade;
	ALPHA = mask;
}
