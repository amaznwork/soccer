shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded;

uniform vec3 beam_color : source_color = vec3(0.78, 0.88, 1.0);
uniform float beam_opacity : hint_range(0.0, 0.45) = 0.115;
uniform float fresnel_power : hint_range(0.8, 5.0) = 2.1;

varying float v_length_t;
varying vec3 v_world_pos;

void vertex() {
	// CylinderMesh UV.y runs 0.0 at top (lamp source) -> 1.0 at bottom (toward pitch)
	v_length_t = clamp(UV.y, 0.0, 1.0);
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	// Smooth view-angle Fresnel edge softness so cone silhouettes NEVER have hard edges
	float ndv = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float edge_soft = pow(clamp(ndv, 0.0, 1.0), fresnel_power);

	// Smooth longitudinal fade: soft fade-in near lamp bank, long graceful fade-out above the pitch
	float top_fade = smoothstep(0.0, 0.14, v_length_t);
	float bot_fade = pow(1.0 - smoothstep(0.18, 1.0, v_length_t), 1.75);

	// Subtle atmospheric stadium night haze drift
	float haze = 0.88 + 0.12 * sin(v_world_pos.x * 0.18 + TIME * 0.35) * cos(v_world_pos.z * 0.16 - TIME * 0.28);

	float alpha = edge_soft * top_fade * bot_fade * haze * beam_opacity;
	ALBEDO = beam_color * alpha;
	ALPHA = clamp(alpha, 0.0, 0.42);
}
