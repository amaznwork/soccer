shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform vec3 net_color : source_color = vec3(0.95, 0.96, 0.99);
uniform float cell_scale : hint_range(4.0, 32.0) = 13.0;
uniform float cord_thickness : hint_range(0.05, 0.35) = 0.145;
uniform float base_alpha : hint_range(0.1, 1.0) = 0.90;

// Reactive impact ripple wave driven by GoalNetDamper
uniform vec3 impact_world_pos = vec3(0.0);
uniform vec3 impact_dir_world = vec3(0.0, 0.0, -1.0);
uniform float impact_strength = 0.0;
uniform float impact_time = 0.0;

varying float v_ripple_energy;

void vertex() {
	v_ripple_energy = 0.0;
	if (impact_strength > 0.001) {
		vec3 wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		float d = length(wpos - impact_world_pos);

		// Pin edges attached to goal posts/crossbar/ground while allowing bold billowing even in top corners
		float edge_pin = clamp(pow(max(sin(UV.x * 3.14159265) * sin(UV.y * 3.14159265), 0.0), 0.28), 0.06, 1.0);
		float attack = smoothstep(0.0, 0.045, impact_time);

		// Bold physical push toward the back of the net + crisp 0.6s damped elastic vibration
		float pocket_falloff = exp(-d * 0.42);
		float bulge = attack * exp(-impact_time * 1.95) * 1.48 * pocket_falloff;

		// High-energy damped harmonic shudder decaying smoothly over ~0.6s
		float vib_env = exp(-d * 0.24) * exp(-impact_time * 3.4) * smoothstep(0.0, 0.035, impact_time);
		float wave = sin(d * 4.8 - impact_time * 26.0) * 0.56 * vib_env;

		vec3 dir_w = length(impact_dir_world) > 0.01 ? normalize(impact_dir_world) : vec3(0.0, 0.0, -1.0);
		float disp_mag = (bulge + wave) * impact_strength * edge_pin;
		vec3 local_disp = transpose(mat3(MODEL_MATRIX)) * (dir_w * disp_mag);

		VERTEX += local_disp + NORMAL * ((bulge * 0.22 + wave * 0.28) * impact_strength * edge_pin);
		v_ripple_energy = clamp((bulge * 0.95 + abs(wave) * 1.35) * impact_strength, 0.0, 1.0);
	}
}

void fragment() {
	// Diamond-woven stadium net pattern in UV space
	vec2 uv_rot = vec2(UV.x + UV.y, UV.x - UV.y) * cell_scale;
	vec2 grid = abs(fract(uv_rot) - 0.5);
	float edge = min(grid.x, grid.y);
	float aa = max(fwidth(edge) * 1.25, 0.015);
	float cord = 1.0 - smoothstep(cord_thickness * 0.5 - aa, cord_thickness * 0.5 + aa, edge);

	// Subtle knot highlight + bright kinetic tension highlight when net ripples
	float knot = 1.0 - smoothstep(0.08, 0.16, length(grid));
	vec3 col = mix(net_color * 0.88, vec3(1.0), knot * 0.35);

	ALBEDO = col;
	EMISSION = vec3(0.95, 0.97, 1.0) * (v_ripple_energy * cord * 0.42);
	ROUGHNESS = 0.70;
	SPECULAR = 0.28;
	ALPHA = clamp(cord * base_alpha + 0.03, 0.0, 1.0);
	ALPHA_SCISSOR_THRESHOLD = 0.18;
}
