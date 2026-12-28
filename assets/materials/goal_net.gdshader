shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform vec3 net_color : source_color = vec3(0.95, 0.97, 1.0);
uniform float cell_scale : hint_range(6.0, 32.0) = 16.0;
uniform float cord_thickness : hint_range(0.04, 0.28) = 0.125;
uniform float base_alpha : hint_range(0.1, 1.0) = 0.94;

// Reactive physical impact bulge & damped elastic wave driven by GoalNetDamper
uniform vec3 impact_world_pos = vec3(0.0);
uniform vec3 impact_dir_world = vec3(0.0, 0.0, -1.0);
uniform float impact_strength = 0.0;
uniform float impact_speed = 0.0;
uniform float impact_time = 0.0;

varying float v_ripple_energy;

// Crisp hexagonal honeycomb grid distance in UV space (pro stadium goal netting)
float hex_edge_dist(vec2 p) {
	vec2 r = vec2(1.0, 1.7320508);
	vec2 h = r * 0.5;
	vec2 a = mod(p, r) - h;
	vec2 b = mod(p - h, r) - h;
	vec2 gv = dot(a, a) < dot(b, b) ? a : b;
	vec2 ap = abs(gv);
	float d_hex = max(dot(ap, normalize(vec2(1.0, 1.7320508))), ap.x);
	return abs(0.5 - d_hex);
}

void vertex() {
	v_ripple_energy = 0.0;
	float speed_norm = impact_speed > 0.01 ? clamp(impact_speed / 24.0, 0.85, 1.25) : 1.0;
	float eff_strength = impact_strength > 0.001 ? impact_strength * mix(1.0, speed_norm, 0.35) : (impact_speed > 0.01 ? clamp(impact_speed / 22.0, 0.75, 1.20) : 0.0);
	if (eff_strength > 0.001) {
		vec3 wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		float d = length(wpos - impact_world_pos);

		// Pin outer frame border attached to posts/crossbar/ground rails while billowing the net pocket deeply
		float edge_pin = clamp(pow(max(sin(UV.x * 3.14159265) * sin(UV.y * 3.14159265), 0.0), 0.24), 0.0, 1.0);
		float attack = smoothstep(0.0, 0.04, impact_time);

		// Unmistakable 0.80m - 1.20m outward pocket bulge with damped elastic rebound
		float pocket_falloff = exp(-d * 0.38);
		float bulge = attack * exp(-impact_time * 1.78) * 1.12 * pocket_falloff;

		// Traveling damped elastic wave vibrating clearly across the net
		float vib_env = exp(-d * 0.25) * exp(-impact_time * 2.25) * smoothstep(0.0, 0.03, impact_time);
		float wave = sin(d * 5.0 - impact_time * 25.0) * 0.36 * vib_env;

		vec3 dir_w = length(impact_dir_world) > 0.01 ? normalize(impact_dir_world) : vec3(0.0, 0.0, -1.0);
		float disp_mag = (bulge + wave) * eff_strength * edge_pin;
		vec3 local_disp = transpose(mat3(MODEL_MATRIX)) * (dir_w * disp_mag);

		VERTEX += local_disp;
		v_ripple_energy = clamp((bulge * 1.15 + abs(wave) * 1.65) * eff_strength, 0.0, 1.0);
	}
}

void fragment() {
	// Crisp hexagonal stadium goal mesh
	vec2 hex_uv = UV * vec2(cell_scale * 2.6, cell_scale * 1.1);
	float edge = hex_edge_dist(hex_uv);
	float aa = max(fwidth(edge) * 1.25, 0.012);
	float cord = 1.0 - smoothstep(cord_thickness * 0.5 - aa, cord_thickness * 0.5 + aa, edge);

	// Subtle cord highlight + bright kinetic tension highlight during goal impact
	vec3 col = mix(net_color * 0.90, vec3(1.0), cord * 0.25);

	ALBEDO = col;
	EMISSION = vec3(0.95, 0.98, 1.0) * (v_ripple_energy * cord * 0.52);
	ROUGHNESS = 0.64;
	SPECULAR = 0.32;
	ALPHA = clamp(cord * base_alpha, 0.0, 1.0);
	ALPHA_SCISSOR_THRESHOLD = 0.22;
}
