shader_type spatial;
// Transparent blend_mix with depth_draw_never + diffuse_lambert_wrap integrates 4-5cm 3D tufts seamlessly
// into the pitch stripe below with soft grazing-angle fade and zero dark triangular cutouts in low Replay shots.
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_lambert_wrap, specular_schlick_ggx;

uniform vec2 field_half_size = vec2(27.0, 42.0);
uniform float stripe_width = 5.25;
// Exact color match with pitch_grass.gdshader so blades blend 1:1 with the turf stripe underneath!
uniform vec3 grass_light : source_color = vec3(0.064, 0.255, 0.068);
uniform vec3 grass_dark : source_color = vec3(0.028, 0.148, 0.038);
uniform vec3 grass_lush : source_color = vec3(0.044, 0.205, 0.050);
uniform float wind_strength : hint_range(0.0, 0.25) = 0.026;
uniform float wind_speed : hint_range(0.5, 6.0) = 2.2;
uniform float wetness : hint_range(0.0, 1.0) = 0.0;

varying float v_height_t;
varying vec2 v_world_xz;
varying float v_tint;
varying float v_cam_fade;

float hash21_b(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise_b(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21_b(i);
	float b = hash21_b(i + vec2(1.0, 0.0));
	float c = hash21_b(i + vec2(0.0, 1.0));
	float d = hash21_b(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void vertex() {
	vec3 inst_origin = MODEL_MATRIX[3].xyz;
	v_world_xz = inst_origin.xz;
	v_height_t = clamp(1.0 - UV.y, 0.0, 1.0);
	v_tint = fract(sin(dot(inst_origin.xz, vec2(12.9898, 78.233))) * 43758.5453);

	// Compute smooth distance & grazing-angle fade (prevents isolated dark triangles in low Replay shots!)
	vec3 to_cam = CAMERA_POSITION_WORLD - inst_origin;
	float cam_dist = length(to_cam);
	float view_elev = clamp(abs(to_cam.y) / max(cam_dist, 0.001), 0.0, 1.0);
	float grazing_fade = smoothstep(0.075, 0.28, view_elev);
	float dist_fade = 1.0 - smoothstep(11.0, 26.0, cam_dist);
	v_cam_fade = grazing_fade * dist_fade;

	// Gently lower blade height at shallow grazing angles so tufts settle flush into the turf plane
	VERTEX.y *= mix(0.45, 1.0, v_cam_fade);

	// Gentle night stadium breeze anchored cleanly at turf root (v_height_t = 0)
	float phase = TIME * wind_speed + inst_origin.x * 0.45 + inst_origin.z * 0.35;
	float sway = sin(phase) * wind_strength + cos(phase * 1.65) * (wind_strength * 0.35);
	float bend = v_height_t * v_height_t;
	VERTEX.x += sway * bend;
	VERTEX.z += sway * 0.55 * bend;

	// Upward pitch normal guarantees blades share exact stadium floodlight shading with the turf below
	NORMAL = vec3(0.0, 1.0, 0.0);
}

void fragment() {
	if (v_cam_fade < 0.02) {
		discard;
	}

	// Keep upward world normal on both sides of cull_disabled blades so zero backface darkening occurs
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);

	// Match exact stripe, cross-cut, macro & wetness formula of pitch_grass.gdshader
	vec2 p = v_world_xz;
	float stripe_idx = floor((p.y + field_half_size.y) / stripe_width);
	float stripe_band = mod(stripe_idx, 2.0);
	float cross_idx = floor((p.x + field_half_size.x) / (stripe_width * 1.35));
	float cross_band = mod(cross_idx, 2.0);

	float macro_var = value_noise_b(p * 0.11) * 0.65 + value_noise_b(p * 0.23) * 0.35;
	float moisture = smoothstep(0.32, 0.76, value_noise_b(p * 0.085 + vec2(17.3, -9.1)));
	float damp_patch = smoothstep(0.36, 0.78, value_noise_b(p * 0.18 + vec2(-6.4, 11.2)));

	vec3 turf = mix(grass_dark, grass_light, stripe_band);
	turf = mix(turf, grass_lush, moisture * 0.24);
	turf = mix(turf, turf * (0.93 + 0.11 * cross_band), 0.34);
	turf *= mix(0.88, 1.10, macro_var);
	turf *= mix(0.96, 1.06, v_tint);

	float wet_film = clamp(wetness * mix(0.76, 1.08, damp_patch), 0.0, 1.0);
	turf *= mix(1.0, 0.79, wet_film * 0.82);

	// Seamless root-to-tip lighting (root matches turf 1:1 -> tips catch soft floodlight emerald)
	vec3 root_col = turf * 0.99;
	vec3 tip_col = turf * vec3(1.08, 1.14, 1.03);
	vec3 col = mix(root_col, tip_col, smoothstep(0.05, 0.92, v_height_t));

	ALBEDO = col;
	// Subtle upward ambient fill softens self-shadowing so tufts never silhouette as dark specks
	EMISSION = col * (0.10 + 0.05 * v_height_t);
	// Match calibrated wet pitch roughness range (0.38 - 0.48) — zero white plastic sparkles
	float dry_r = mix(0.82, 0.68, v_height_t);
	float wet_r = mix(0.46, 0.39, v_height_t);
	ROUGHNESS = mix(dry_r, wet_r, wet_film);
	SPECULAR = mix(0.26, 0.38, wet_film);
	METALLIC = 0.0;

	// Soft root & tip feathering combined with grazing/distance fade
	float shape_alpha = smoothstep(0.0, 0.12, v_height_t) * (1.0 - smoothstep(0.82, 1.0, v_height_t) * 0.30);
	ALPHA = clamp(v_cam_fade * shape_alpha * 0.88, 0.0, 0.92);
}
