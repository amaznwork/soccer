shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform float celebration_intensity : hint_range(0.0, 1.0) = 0.0;

varying vec3 v_shirt_color;
varying float v_part_id;
varying float v_skin_tone;
varying float v_flash_burst;

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

void vertex() {
	// INSTANCE_CUSTOM: r=phase [0..1], g=skin_tone [0..1], b=jump_seed [0..1], a=flash_seed [0..1]
	// UV.x encodes vertex body part: 0.0 = torso/shirt, 0.5 = skin/head, 1.0 = raised arms/scarf
	v_shirt_color = COLOR.rgb;
	v_part_id = UV.x;
	v_skin_tone = INSTANCE_CUSTOM.g;

	float phase = INSTANCE_CUSTOM.r * 6.2831853;
	float jump_seed = INSTANCE_CUSTOM.b;
	float flash_seed = INSTANCE_CUSTOM.a;

	// Lively continuous match sway + occasional gentle bounce
	float idle_sway = sin(TIME * (1.8 + jump_seed * 1.1) + phase) * 0.045;
	float idle_bob = max(0.0, sin(TIME * (2.6 + jump_seed * 0.8) + phase * 1.3)) * 0.045;

	// Euphoric jumping & arm-waving celebration during goals (3.0s)
	float jump_freq = 7.5 + jump_seed * 4.2;
	float cel_hop = pow(max(0.0, sin(TIME * jump_freq + phase * 2.1)), 1.45) * (0.34 + 0.24 * jump_seed);
	float cel_wave = sin(TIME * (12.0 + jump_seed * 4.0) + phase) * 0.095;

	float y_lift = mix(idle_bob, cel_hop, celebration_intensity);
	float x_sway = mix(idle_sway, cel_wave, celebration_intensity);

	// Raise arms higher when celebrating (UV.x > 0.75 identifies arms/scarf vertices)
	float is_arm = smoothstep(0.70, 0.90, v_part_id);
	VERTEX.y += y_lift + is_arm * celebration_intensity * (0.24 + 0.12 * sin(TIME * 14.0 + phase));
	VERTEX.x += x_sway * smoothstep(0.10, 0.85, VERTEX.y);

	// Stochastic stadium camera flashes sparkling across the stands (sparse during play, intense on goal!)
	float flash_slot = floor(TIME * 9.0 + flash_seed * 37.0);
	float flash_rnd = hash11(flash_slot * 17.31 + flash_seed * 91.7);
	float threshold = mix(0.9965, 0.945, celebration_intensity);
	float is_flashing = step(threshold, flash_rnd);
	float flash_env = sin(fract(TIME * 9.0 + flash_seed * 37.0) * 3.14159265);
	v_flash_burst = is_flashing * flash_env * smoothstep(0.42, 0.78, v_part_id);
}

void fragment() {
	vec3 skin_col = mix(vec3(0.40, 0.26, 0.18), vec3(0.90, 0.72, 0.58), v_skin_tone);
	vec3 scarf_col = mix(v_shirt_color * 1.25, vec3(0.98, 0.82, 0.20), 0.35);

	vec3 col = v_shirt_color;
	if (v_part_id > 0.35 && v_part_id < 0.70) {
		col = skin_col;
	} else if (v_part_id >= 0.70) {
		col = mix(v_shirt_color, scarf_col, 0.55);
	}

	// Subtle vertical AO grounding each spectator
	col *= mix(0.76, 1.08, clamp(UV.y, 0.0, 1.0));

	ALBEDO = col;
	// Crisp HDR camera flash sparkle (triggers controlled ACES Glow!)
	EMISSION = vec3(1.0, 0.98, 0.92) * (v_flash_burst * 7.5);
	ROUGHNESS = 0.72;
	SPECULAR = 0.20;
	METALLIC = 0.0;
}
