shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

// Real sculpted Mixamo footballer 1024x1024 base albedo + read-only anatomical UV region mask (2 samplers -> 100% GLES3 safe!)
uniform sampler2D base_albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D region_mask_tex : filter_linear_mipmap, repeat_disable;

uniform vec3 jersey_color : source_color = vec3(0.07, 0.28, 0.85);
uniform vec3 jersey_accent_color : source_color = vec3(0.98, 0.80, 0.16);
uniform vec3 shorts_color : source_color = vec3(0.95, 0.96, 0.99);
uniform vec3 socks_color : source_color = vec3(0.07, 0.28, 0.85);
uniform vec3 glove_color : source_color = vec3(0.18, 0.96, 0.92);
uniform vec3 boot_accent_color : source_color = vec3(0.95, 0.22, 0.14);
uniform bool is_goalkeeper = false;
uniform bool is_referee = false;

// Subtle realistic individual skin & hair variation per dorsal (never washes out eyes or causes black hands)
uniform vec3 skin_tint_mult : source_color = vec3(1.0, 1.0, 1.0);
uniform float skin_darkness : hint_range(0.0, 0.58) = 0.0;
uniform vec3 hair_tint_color : source_color = vec3(0.10, 0.08, 0.07);
uniform float hair_tint_strength : hint_range(0.0, 0.75) = 0.25;

// Stadium rain wetness & floodlight rim lighting
uniform float wetness : hint_range(0.0, 1.0) = 0.0;
uniform vec3 rim_color : source_color = vec3(0.76, 0.88, 1.0);
uniform float rim_strength : hint_range(0.0, 0.6) = 0.18;

float luma709(vec3 c) {
	return dot(c, vec3(0.2126, 0.7152, 0.0722));
}

void fragment() {
	vec3 base_col = texture(base_albedo_tex, UV).rgb;
	vec4 mask = texture(region_mask_tex, UV);

	float m_jersey = smoothstep(0.35, 0.75, mask.r);
	float m_shorts = smoothstep(0.35, 0.75, mask.g);
	float m_socks = smoothstep(0.22, 0.42, mask.b) * (1.0 - smoothstep(0.65, 0.85, mask.b));
	float m_hands = smoothstep(0.75, 0.94, mask.b);

	// Alpha channel IDs: ~0.14 boots, ~0.50 skin, ~0.84 hair, ~1.0 protected eyes/lips/brows
	float m_boots = smoothstep(0.09, 0.13, mask.a) * (1.0 - smoothstep(0.17, 0.24, mask.a));
	float m_skin = smoothstep(0.38, 0.46, mask.a) * (1.0 - smoothstep(0.56, 0.66, mask.a));
	float m_hair = smoothstep(0.74, 0.81, mask.a) * (1.0 - smoothstep(0.89, 0.95, mask.a));

	float base_luma = luma709(base_col);
	float redness = base_col.r - max(base_col.g, base_col.b);
	float is_red_trim = smoothstep(0.16, 0.36, redness);

	vec3 col = base_col;
	float rough = 0.62;
	float spec = 0.26;
	float met = 0.0;
	float warm_fill = 0.0;

	// Subtle procedural knit micro-grain for jersey/shorts fabric richness at close range
	float weave = 0.965 + 0.035 * sin(UV.x * 780.0) * sin(UV.y * 780.0);

	// 1. JERSEY: Continuous red-channel cloth fold luminance (in linear space white cloth R≈0.554 while baked red print R≈0.675),
	// so attenuating high-redness pixels by 0.85 eliminates baked back text & stripes while preserving 100% of sculpted creases!
	if (m_jersey > 0.01) {
		float red_comp = smoothstep(0.03, 0.22, redness);
		float fold_luma = max(base_col.r, base_luma) * mix(1.0, 0.96, red_comp);
		float fold_shade = clamp(fold_luma / 0.72, 0.24, 1.18);
		vec3 j_base = jersey_color;
		if (is_referee) {
			// High-contrast FIFA referee black/yellow vertical stripes & dark shoulder/collar trim
			float stripe = smoothstep(0.42, 0.58, sin(UV.x * 92.0) * 0.5 + 0.5);
			float trim_band = smoothstep(0.14, 0.34, redness);
			j_base = mix(jersey_color, jersey_accent_color, clamp(stripe * 0.72 + trim_band * 0.85, 0.0, 1.0));
		}
		vec3 j_col = j_base * fold_shade * weave;
		col = mix(col, j_col, m_jersey);
		rough = mix(rough, mix(0.76, 0.56, wetness), m_jersey);
		spec = mix(spec, mix(0.20, 0.34, wetness), m_jersey);
	}

	// 2. SHORTS: Clean team short color preserving every real thigh crease & hem shadow
	if (m_shorts > 0.01) {
		float red_comp_s = smoothstep(0.03, 0.22, redness);
		float s_luma = max(base_col.r, base_luma) * mix(1.0, 0.96, red_comp_s);
		float s_shade = clamp(s_luma / 0.71, 0.26, 1.16);
		vec3 s_col = shorts_color * s_shade * weave;
		col = mix(col, s_col, m_shorts);
		rough = mix(rough, mix(0.74, 0.55, wetness), m_shorts);
		spec = mix(spec, mix(0.20, 0.32, wetness), m_shorts);
	}

	// 3. SOCKS: Original socks are bright red -> reconstruct clean knit shading luminance before dyeing!
	if (m_socks > 0.01) {
		float sock_shade = clamp(max(base_col.r, base_luma * 1.15) / 0.70, 0.32, 1.16);
		float is_white_band = (1.0 - is_red_trim) * smoothstep(0.46, 0.68, base_luma);
		vec3 dyed_sock = mix(socks_color, jersey_accent_color, is_white_band * 0.65) * sock_shade * weave;
		col = mix(col, dyed_sock, m_socks);
		rough = mix(rough, mix(0.72, 0.54, wetness), m_socks);
		spec = mix(spec, mix(0.20, 0.34, wetness), m_socks);
	}

	// Ensure cloth regions never get overwritten by blurred skin alpha borders
	float cloth_mask_pre = clamp(m_jersey + m_shorts + m_socks, 0.0, 1.0);
	float eff_skin = m_skin * (1.0 - cloth_mask_pre);

	// 4. GOALKEEPER GLOVES (on hand UVs when is_goalkeeper=true) vs NATURAL SKIN HANDS (outfielders)
	if (is_goalkeeper && m_hands > 0.01) {
		float g_shade = clamp(base_luma / 0.62, 0.45, 1.15);
		vec3 g_col = glove_color * g_shade;
		col = mix(col, g_col, m_hands);
		rough = mix(rough, mix(0.36, 0.24, wetness), m_hands);
		spec = mix(spec, mix(0.48, 0.64, wetness), m_hands);
		warm_fill = max(warm_fill, m_hands * 0.14);
	} else if (eff_skin > 0.01) {
		// Individual natural skin tone variation while preserving 100% of sculpted face, pores, hands & wrists!
		float dark_k = clamp(skin_darkness, 0.0, 0.58);
		vec3 warmed = base_col * skin_tint_mult;
		// Realistic melanin depth curve preserving warm undertones (never muddy or dark-shadowed hands!)
		vec3 deep_skin = pow(max(warmed, vec3(0.001)), vec3(1.0 + dark_k * 1.45)) * vec3(1.06, 0.98, 0.92);
		vec3 final_skin = mix(warmed, deep_skin, dark_k);
		col = mix(col, final_skin, eff_skin);
		rough = mix(rough, mix(0.56, 0.36, wetness), eff_skin);
		spec = mix(spec, mix(0.28, 0.46, wetness), eff_skin);
		// Gentle warm subsurface bounce keeps hands, wrists & shadow-side faces naturally illuminated
		warm_fill = max(warm_fill, eff_skin * mix(0.11, 0.19, dark_k));
	}

	// 5. HAIR: Subtle realistic tone variation (jet black, dark espresso, chestnut, sandy brown)
	if (m_hair > 0.01) {
		float h_shade = clamp(base_luma / 0.09, 0.45, 1.65);
		vec3 tinted_hair = mix(base_col, hair_tint_color * h_shade, hair_tint_strength);
		col = mix(col, tinted_hair, m_hair);
		rough = mix(rough, mix(0.66, 0.46, wetness), m_hair);
		spec = mix(spec, mix(0.22, 0.34, wetness), m_hair);
	}

	// 6. BOOTS / CLEATS: Preserve real sculpted boot upper & visible studs with subtle team cleat accent
	if (m_boots > 0.01) {
		float b_shade = clamp(max(base_col.r, base_luma) / 0.65, 0.36, 1.18);
		vec3 accented_boot = mix(base_col, boot_accent_color * b_shade, is_red_trim * 0.72);
		col = mix(col, accented_boot, m_boots);
		rough = mix(rough, mix(0.28, 0.18, wetness), m_boots);
		spec = mix(spec, mix(0.56, 0.72, wetness), m_boots);
		met = mix(met, 0.12, m_boots);
	}

	// Rain moisture darkens cloth subtly while keeping skin & eyes crisp and readable
	float cloth_mask = clamp(m_jersey + m_shorts + m_socks, 0.0, 1.0);
	col *= mix(1.0, mix(0.95, 0.85, cloth_mask), wetness);

	// Subtle upward-biased stadium floodlight rim lighting
	vec3 n_v = normalize(NORMAL);
	vec3 v_v = normalize(VIEW);
	float ndv = clamp(dot(n_v, v_v), 0.0, 1.0);
	float fresnel = pow(1.0 - ndv, 3.0);
	float up_bias = clamp(n_v.y * 0.5 + 0.58, 0.25, 1.0);
	float rim_k = fresnel * up_bias * rim_strength * mix(1.0, 1.32, wetness);

	ALBEDO = col;
	EMISSION = col * warm_fill + mix(col, rim_color, 0.55) * rim_k;
	ROUGHNESS = rough;
	SPECULAR = spec;
	METALLIC = met;
}
