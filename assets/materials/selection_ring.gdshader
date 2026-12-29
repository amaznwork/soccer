shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

uniform vec3 ring_color : source_color = vec3(0.26, 0.90, 1.0);
uniform vec3 accent_color : source_color = vec3(1.0, 0.86, 0.24);
uniform float pulse_speed : hint_range(0.5, 8.0) = 3.2;
uniform float stamina_ratio : hint_range(0.0, 1.0) = 1.0;
uniform float is_exhausted : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 p = UV * 2.0 - vec2(1.0);
	float r = length(p);
	// p.y < 0 is forward (-Z), p.y > 0 is rear (+Z), p.x is right (+X)
	// angle_from_rear: 0 at back (+Z), +-PI at front (-Z)
	float angle_from_rear = atan(p.x, p.y);

	float pulse = 0.5 + 0.5 * sin(TIME * pulse_speed);
	float warn_pulse = 0.5 + 0.5 * sin(TIME * 11.0);

	// Crisp inner player selection ring + subtle core halo
	float ring_main = 1.0 - smoothstep(0.036, 0.068, abs(r - 0.68));
	float ring_inner = (1.0 - smoothstep(0.016, 0.042, abs(r - 0.52))) * 0.42;

	// Forward directional chevron indicator along -Z (p.y < 0 -> abs(angle_from_rear) near PI)
	float front_align = smoothstep(2.68, 3.04, abs(angle_from_rear));
	float arrow = front_align * (1.0 - smoothstep(0.055, 0.13, abs(r - 0.85)));

	// EA FC curved tactical stamina gauge arc around rear/sides (spanning -2.15 rad .. +2.15 rad, ~246 deg)
	float arc_half_span = 2.15;
	float in_arc_band = 1.0 - smoothstep(0.042, 0.068, abs(r - 0.87));
	float in_arc_angle = 1.0 - smoothstep(arc_half_span - 0.05, arc_half_span + 0.04, abs(angle_from_rear));
	float track_mask = in_arc_band * in_arc_angle;

	// Fill grows cleanly from left (-arc_half_span) clockwise around rear to right (+arc_half_span)
	float norm_arc_pos = clamp((angle_from_rear + arc_half_span) / (2.0 * arc_half_span), 0.0, 1.0);
	float fill_edge = smoothstep(stamina_ratio + 0.025, stamina_ratio - 0.015, norm_arc_pos);
	float fill_mask = track_mask * fill_edge * step(0.005, stamina_ratio);

	// Stamina gauge color: emerald-white (>=55%) -> amber-gold (55%..20%) -> pulsing crimson-red (<20%)
	vec3 col_full = mix(vec3(0.24, 0.96, 0.52), vec3(0.88, 1.0, 0.92), 0.35);
	vec3 col_mid = vec3(1.0, 0.78, 0.14);
	vec3 col_low = vec3(1.0, 0.18, 0.14);
	vec3 sta_col;
	if (stamina_ratio >= 0.55) {
		float t_hi = clamp((stamina_ratio - 0.55) / 0.45, 0.0, 1.0);
		sta_col = mix(col_mid, col_full, t_hi);
	} else {
		float t_lo = clamp((stamina_ratio - 0.20) / 0.35, 0.0, 1.0);
		sta_col = mix(col_low, col_mid, t_lo);
	}
	sta_col *= mix(1.0, 0.75 + 0.55 * warn_pulse, is_exhausted);

	vec3 base_ring_col = mix(ring_color, accent_color, arrow * 0.88 + pulse * 0.18);
	float base_mask = clamp(ring_main * 0.86 + ring_inner + arrow * 0.96, 0.0, 1.0);

	// Composite dark stamina groove track, luminous active stamina arc, and crisp player ring
	vec3 track_col = vec3(0.04, 0.08, 0.14);
	vec3 final_col = track_col * (track_mask * (1.0 - fill_mask) * 0.85);
	final_col = mix(final_col, sta_col * 1.48, fill_mask);
	final_col = mix(final_col, base_ring_col * (1.42 + 0.28 * pulse), base_mask);

	float total_alpha = max(base_mask * 0.84, max(fill_mask * 0.94, track_mask * 0.52));
	ALBEDO = final_col;
	ALPHA = clamp(total_alpha, 0.0, 0.96);
}
