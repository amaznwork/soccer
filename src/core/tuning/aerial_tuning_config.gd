class_name AerialTuningConfig
extends Resource
## Data-driven tuning parameters for flick-up self-lob, contextual Volley / Chilena detection, jump magnetism, and hitstop.

@export_group("Flick-Up / Sombrerito")
@export_range(0.8, 3.0, 0.05) var flick_reach_radius: float = 2.05
@export_range(0.2, 1.0, 0.02) var flick_max_ball_height: float = 0.62
@export_range(1.5, 2.6, 0.05) var flick_target_peak_height: float = 2.05
@export_range(0.5, 6.0, 0.1) var flick_forward_speed: float = 3.1
@export_range(0.0, 35.0, 0.5) var flick_backspin_rad_s: float = 14.0
@export_range(0.15, 1.5, 0.05) var flick_cooldown: float = 0.45

@export_group("Contextual Detection Windows")
@export_range(1.2, 4.5, 0.05) var aerial_reach_radius: float = 2.85
@export_range(0.3, 1.2, 0.02) var volley_min_height: float = 0.65
@export_range(1.0, 1.8, 0.02) var volley_max_height: float = 1.45
@export_range(1.2, 2.0, 0.02) var bicycle_min_height: float = 1.45
@export_range(2.0, 3.2, 0.02) var bicycle_max_height: float = 2.65
# Phase 4: a clearly FALLING ball inside the bicycle band at head height is a HEADER window.
@export_range(1.6, 2.5, 0.02) var header_max_height: float = 2.10
@export_range(0.5, 4.0, 0.1) var header_fall_min_vy: float = -1.5

@export_group("Aerial Strike Physics & Magnetism")
@export_range(0.08, 0.32, 0.01) var snap_duration: float = 0.18
@export_range(16.0, 38.0, 0.5) var volley_shot_speed: float = 27.5
@export_range(18.0, 42.0, 0.5) var bicycle_shot_speed: float = 29.5
@export_range(0.0, 20.0, 0.5) var volley_elevation_deg: float = 8.5
@export_range(0.0, 20.0, 0.5) var bicycle_elevation_deg: float = 7.5
@export_range(10.0, 60.0, 0.5) var aerial_magnus_sidespin_rad_s: float = 38.0
@export_range(5.0, 45.0, 0.5) var aerial_topspin_rad_s: float = 22.0
@export_range(0.2, 1.5, 0.05) var aerial_cooldown: float = 0.65

@export_group("Header (Phase 4)")
@export_range(18.0, 34.0, 0.5) var header_shot_speed: float = 24.5
@export_range(0.0, 20.0, 0.5) var header_elevation_deg: float = 11.0
@export_range(5.0, 45.0, 0.5) var header_topspin_rad_s: float = 16.0

@export_group("Contact Quality Rating (Phase 4)")
# PERFECT: contact within quality_perfect_radius_m of the band sweet spot -> speed bonus,
# bigger hitstop & shockwave, zero aim error. GOOD: exactly today's behaviour (x1.0).
# POOR: beyond quality_poor_radius_m -> speed penalty + deterministic seeded aim jitter.
@export_range(1.0, 2.2, 0.02) var quality_perfect_speed_mult: float = 1.10
@export_range(0.6, 1.0, 0.02) var quality_poor_speed_mult: float = 0.88
@export_range(0.08, 0.40, 0.01) var quality_perfect_radius_m: float = 0.18
@export_range(0.30, 0.90, 0.02) var quality_poor_radius_m: float = 0.55
@export_range(1.0, 2.5, 0.05) var perfect_hitstop_mult: float = 1.20
@export_range(1.0, 4.0, 0.1) var quality_poor_jitter_deg: float = 3.0

@export_group("Hitstop & Game Feel")
@export_range(0.02, 0.25, 0.01) var hitstop_time_scale: float = 0.08
@export_range(0.03, 0.10, 0.005) var hitstop_real_duration_sec: float = 0.055
@export_range(0.08, 0.45, 0.01) var aerial_shake_amplitude: float = 0.28
@export_range(4.0, 14.0, 0.5) var aerial_fov_kick_deg: float = 9.5
