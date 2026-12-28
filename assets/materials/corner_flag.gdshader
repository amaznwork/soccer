shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform vec3 flag_primary : source_color = vec3(0.98, 0.76, 0.10);
uniform vec3 flag_secondary : source_color = vec3(0.10, 0.36, 0.88);
uniform float wind_speed : hint_range(1.0, 12.0) = 5.4;
uniform float wave_amp : hint_range(0.01, 0.18) = 0.068;

varying float v_fold;

void vertex() {
	// Pin UV.x == 0 to flagpole; wave freely toward outer tip UV.x == 1
	float pin = clamp(UV.x, 0.0, 1.0);
	float phase = UV.x * 7.5 - TIME * wind_speed + UV.y * 1.4;
	float wave = sin(phase) * wave_amp * pin + sin(phase * 1.9 + 0.8) * (wave_amp * 0.28) * pin * pin;
	VERTEX.z += wave;
	VERTEX.y += cos(phase * 0.85) * 0.015 * pin;
	v_fold = cos(phase) * pin;
}

void fragment() {
	// Crisp modern diagonal tournament corner flag pattern
	float diag = step(0.48, fract((UV.x * 1.35 + UV.y * 0.65)));
	vec3 col = mix(flag_primary, flag_secondary, diag * 0.38);
	// Subtle border trim & cloth fold shading
	float border = step(UV.y, 0.09) + step(0.91, UV.y);
	col = mix(col, vec3(0.97, 0.98, 1.0), clamp(border, 0.0, 1.0) * 0.55);
	col *= 1.0 + v_fold * 0.14;

	ALBEDO = col;
	EMISSION = flag_primary * 0.08;
	ROUGHNESS = 0.52;
	SPECULAR = 0.24;
	METALLIC = 0.0;
}
