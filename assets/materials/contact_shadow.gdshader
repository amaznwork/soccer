shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

uniform float shadow_opacity : hint_range(0.0, 1.0) = 0.78;
uniform float core_opacity : hint_range(0.0, 1.0) = 0.56;
uniform float core_radius : hint_range(0.15, 0.85) = 0.46;
uniform vec2 ellipse_scale = vec2(1.0, 1.0);
uniform vec3 shadow_color : source_color = vec3(0.008, 0.020, 0.014);

void fragment() {
	vec2 centered = (UV * 2.0 - vec2(1.0)) * ellipse_scale;
	float r = length(centered);

	// Dual-zone contact occlusion: crisp grounded umbra directly under boots/ball + soft penumbra skirt
	float penumbra = 1.0 - smoothstep(0.10, 1.0, r);
	float umbra = 1.0 - smoothstep(0.04, core_radius, r);
	float pen_a = pow(penumbra, 1.50) * shadow_opacity;
	float core_a = pow(umbra, 1.35) * core_opacity;
	float alpha = clamp(pen_a + core_a * (1.0 - pen_a), 0.0, 0.90);

	ALBEDO = shadow_color;
	ALPHA = alpha;
}
