shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform float field_half_length = 42.0;
uniform float stripe_width = 5.25;
uniform vec3 grass_light : source_color = vec3(0.072, 0.275, 0.074);
uniform vec3 grass_dark : source_color = vec3(0.032, 0.160, 0.042);
uniform float wind_strength : hint_range(0.0, 0.25) = 0.045;
uniform float wind_speed : hint_range(0.5, 6.0) = 2.3;
uniform float wetness : hint_range(0.0, 1.0) = 0.0;

varying float v_height_t;
varying float v_stripe_band;
varying float v_tint;

void vertex() {
	vec3 inst_origin = MODEL_MATRIX[3].xyz;
	v_height_t = clamp(1.0 - UV.y, 0.0, 1.0);
	float stripe_idx = floor((inst_origin.z + field_half_length) / stripe_width);
	v_stripe_band = mod(stripe_idx, 2.0);
	v_tint = fract(sin(dot(inst_origin.xz, vec2(12.9898, 78.233))) * 43758.5453);

	// Gentle night stadium breeze anchored cleanly at turf root (v_height_t = 0)
	float phase = TIME * wind_speed + inst_origin.x * 0.45 + inst_origin.z * 0.35;
	float sway = sin(phase) * wind_strength + cos(phase * 1.65) * (wind_strength * 0.35);
	float bend = v_height_t * v_height_t;
	VERTEX.x += sway * bend;
	VERTEX.z += sway * 0.55 * bend;

	// Align grass normals upward like the pitch surface so tufts blend seamlessly under night floodlights
	NORMAL = vec3(0.0, 1.0, 0.0);
}

void fragment() {
	// Force both front and back faces of cull_disabled grass blades to receive upward stadium floodlight cleanly
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	vec3 base_col = mix(grass_dark, grass_light, v_stripe_band);
	base_col *= mix(0.94, 1.08, v_tint);
	base_col *= mix(1.0, 0.78, wetness);

	// Soft natural root grounding -> lush floodlit emerald tips
	vec3 root_col = base_col * 0.88;
	vec3 tip_col = base_col * vec3(1.10, 1.16, 1.04);
	ALBEDO = mix(root_col, tip_col, smoothstep(0.0, 0.90, v_height_t));
	ROUGHNESS = mix(mix(0.76, 0.56, v_height_t), 0.22, wetness);
	SPECULAR = mix(0.28, 0.68, wetness);
	METALLIC = 0.0;
}
