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

	// Expanding crisp primary shockwave crest + secondary trailing ripple
	float primary_r = mix(0.18, 0.88, progress);
	float primary_w = mix(0.18, 0.055, progress);
	float ring_1 = 1.0 - smoothstep(primary_w * 0.35, primary_w, abs(r - primary_r));

	float secondary_r = mix(0.08, 0.66, progress);
	float ring_2 = (1.0 - smoothstep(0.025, 0.085, abs(r - secondary_r))) * 0.65;

	// Subtle kinetic impact starburst rays right at contact (fades fast)
	float rays = pow(max(0.0, cos(angle * 10.0)), 6.0) * (1.0 - smoothstep(0.10, 0.78, r)) * (1.0 - smoothstep(0.0, 0.55, progress));

	// Brief hot center flash at t=0
	float center_flash = (1.0 - smoothstep(0.05, 0.42, r)) * (1.0 - smoothstep(0.0, 0.32, progress));

	float fade = 1.0 - smoothstep(0.32, 1.0, progress);
	float mask = clamp((ring_1 + ring_2 + rays * 0.75 + center_flash) * fade, 0.0, 1.0);

	vec3 col = mix(ring_color, core_color, clamp(ring_1 * 0.65 + center_flash, 0.0, 1.0));
	ALBEDO = col * hdr_glow * fade;
	ALPHA = mask;
}
