shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

uniform float shadow_opacity : hint_range(0.0, 1.0) = 0.62;
uniform vec3 shadow_color : source_color = vec3(0.02, 0.04, 0.06);

void fragment() {
	vec2 centered = UV * 2.0 - vec2(1.0);
	float r = length(centered);
	float soft = 1.0 - smoothstep(0.18, 1.0, r);
	float alpha = soft * soft * shadow_opacity;
	ALBEDO = shadow_color;
	ALPHA = clamp(alpha, 0.0, 1.0);
}
