shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform vec3 net_color : source_color = vec3(0.93, 0.95, 0.98);
uniform float cell_scale : hint_range(4.0, 32.0) = 12.0;
uniform float cord_thickness : hint_range(0.05, 0.35) = 0.14;
uniform float base_alpha : hint_range(0.1, 1.0) = 0.88;

// Hooks ready for Sprint 3 impact ripple deformation
uniform vec3 impact_world_pos = vec3(0.0);
uniform float impact_strength = 0.0;
uniform float impact_time = 0.0;

varying vec3 local_pos;

void vertex() {
	local_pos = VERTEX;
	if (impact_strength > 0.001) {
		vec3 wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		float d = length(wpos - impact_world_pos);
		float falloff = exp(-d * 1.15);
		float wave = sin(d * 8.0 - impact_time * 18.0) * exp(-impact_time * 3.5);
		VERTEX += NORMAL * (wave * falloff * impact_strength * 0.35);
	}
}

void fragment() {
	// Diamond-woven stadium net pattern in UV space
	vec2 uv_rot = vec2(UV.x + UV.y, UV.x - UV.y) * cell_scale;
	vec2 grid = abs(fract(uv_rot) - 0.5);
	float edge = min(grid.x, grid.y);
	float aa = max(fwidth(edge) * 1.25, 0.015);
	float cord = 1.0 - smoothstep(cord_thickness * 0.5 - aa, cord_thickness * 0.5 + aa, edge);

	// Subtle knot highlight at cord intersections
	float knot = 1.0 - smoothstep(0.08, 0.16, length(grid));
	vec3 col = mix(net_color * 0.88, vec3(1.0), knot * 0.35);

	ALBEDO = col;
	ROUGHNESS = 0.72;
	SPECULAR = 0.25;
	ALPHA = clamp(cord * base_alpha + 0.03, 0.0, 1.0);
	ALPHA_SCISSOR_THRESHOLD = 0.18;
}
