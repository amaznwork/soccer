shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Playable field half-extents in meters (84m x 54m playable pitch inside 96m x 66m turf)
uniform vec2 field_half_size = vec2(27.0, 42.0);
uniform float stripe_width : hint_range(2.0, 12.0) = 5.25;
uniform float line_width : hint_range(0.06, 0.25) = 0.13;

uniform vec3 grass_light : source_color = vec3(0.145, 0.445, 0.165);
uniform vec3 grass_dark : source_color = vec3(0.102, 0.355, 0.128);
uniform vec3 apron_tint : source_color = vec3(0.085, 0.275, 0.110);
uniform vec3 line_color : source_color = vec3(0.95, 0.96, 0.94);

varying vec3 world_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 3; i++) {
		v += amp * value_noise(p);
		p *= 2.07;
		amp *= 0.5;
	}
	return v;
}

float line_mask(float dist, float half_w) {
	float aa = max(fwidth(dist) * 1.15, 0.015);
	return 1.0 - smoothstep(half_w - aa, half_w + aa, dist);
}

float rect_outline(vec2 p, vec2 min_b, vec2 max_b, float half_w) {
	vec2 center = 0.5 * (min_b + max_b);
	vec2 half_ext = 0.5 * (max_b - min_b);
	vec2 d = abs(p - center) - half_ext;
	float sd = length(max(d, vec2(0.0))) + min(max(d.x, d.y), 0.0);
	return line_mask(abs(sd), half_w);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world_pos.xz;
	float hw = field_half_size.x; // 27.0
	float hl = field_half_size.y; // 42.0
	float lw = line_width * 0.5;

	// Alternating mower stripes along field length + subtle cross-cut sheen
	float stripe_idx = floor((p.y + hl) / stripe_width);
	float stripe_band = mod(stripe_idx, 2.0);
	float cross_idx = floor((p.x + hw) / (stripe_width * 1.25));
	float cross_band = mod(cross_idx, 2.0);

	// Multi-scale procedural grass micro-texture
	float macro_var = fbm(p * 0.14);
	float mid_var = value_noise(p * 1.45);
	float blade_noise = value_noise(p * 16.0);
	float fine_grain = hash21(floor(p * 32.0));

	vec3 turf = mix(grass_dark, grass_light, stripe_band);
	turf = mix(turf, turf * (0.95 + 0.09 * cross_band), 0.35);
	turf *= mix(0.90, 1.08, macro_var);
	turf *= mix(0.94, 1.06, mid_var * 0.65 + blade_noise * 0.35);

	// Slight wear near penalty spots and goal mouths
	float wear_n = 1.0 - smoothstep(1.2, 5.5, length(vec2(p.x, abs(p.y) - (hl - 2.5))));
	turf = mix(turf, turf * vec3(1.06, 0.97, 0.84), wear_n * 0.22);

	// Darker manicured apron outside touchlines/goal lines
	bool inside_pitch = abs(p.x) <= hw + lw && abs(p.y) <= hl + lw;
	if (!inside_pitch) {
		turf = mix(apron_tint, turf * 0.78, 0.45);
	}

	// Regulation pitch markings
	float lines = 0.0;

	// Outer boundary (touchlines + goal lines)
	lines = max(lines, rect_outline(p, vec2(-hw, -hl), vec2(hw, hl), lw));

	// Halfway line
	if (abs(p.x) <= hw + lw) {
		lines = max(lines, line_mask(abs(p.y), lw));
	}

	// Center circle (r = 7.5m) and center spot
	float center_r = length(p);
	lines = max(lines, line_mask(abs(center_r - 7.5), lw));
	lines = max(lines, 1.0 - smoothstep(0.20, 0.24, center_r));

	// Mirrored penalty boxes, 6-yard boxes, penalty spots, penalty arcs & corner arcs
	float ay = abs(p.y);
	vec2 sym = vec2(p.x, ay);

	// Penalty area: 14m deep x 32m wide (x in [-16, 16], y in [hl - 14, hl])
	float pen_depth = 14.0;
	float pen_half_w = 16.0;
	lines = max(lines, rect_outline(sym, vec2(-pen_half_w, hl - pen_depth), vec2(pen_half_w, hl), lw));

	// Goal area (6-yard box): 5m deep x 15m wide (x in [-7.5, 7.5], y in [hl - 5, hl])
	float goal_area_depth = 5.0;
	float goal_area_half_w = 7.5;
	lines = max(lines, rect_outline(sym, vec2(-goal_area_half_w, hl - goal_area_depth), vec2(goal_area_half_w, hl), lw));

	// Penalty spot (9.5m from goal line)
	vec2 pen_spot = vec2(0.0, hl - 9.5);
	float pen_spot_d = length(sym - pen_spot);
	lines = max(lines, 1.0 - smoothstep(0.18, 0.22, pen_spot_d));

	// Penalty arc (radius 7.5m from penalty spot, only outside penalty box)
	if (sym.y < hl - pen_depth - lw * 0.5) {
		lines = max(lines, line_mask(abs(pen_spot_d - 7.5), lw));
	}

	// Corner arcs (radius 1.2m inside the field at all 4 corners)
	vec2 corner_d = vec2(hw, hl) - abs(p);
	if (corner_d.x >= 0.0 && corner_d.y >= 0.0) {
		lines = max(lines, line_mask(abs(length(corner_d) - 1.2), lw));
	}

	// Blend chalk line slightly textured by grass blades
	vec3 chalk = line_color * mix(0.92, 1.02, blade_noise);
	ALBEDO = mix(turf, chalk, clamp(lines, 0.0, 1.0));

	// Directional grass roughness variation enhances stadium floodlight specular sheen
	float base_rough = mix(0.86, 0.72, stripe_band);
	base_rough += (fine_grain - 0.5) * 0.08 + (blade_noise - 0.5) * 0.06;
	ROUGHNESS = clamp(mix(base_rough, 0.92, lines), 0.55, 0.96);
	SPECULAR = mix(0.28, 0.14, lines);
	METALLIC = 0.0;
}
