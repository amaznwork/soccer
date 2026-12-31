class_name AIConfig
extends Resource
## Data-driven tuning parameters for 3v3 Recast field AI and predictive goalkeepers.

@export_group("Field AI Locomotion")
@export_range(3.5, 9.5, 0.1) var field_run_speed: float = 5.6
@export_range(5.0, 11.5, 0.1) var field_sprint_speed: float = 7.2
@export_range(6.0, 24.0, 0.5) var field_acceleration: float = 14.0
@export_range(4.0, 18.0, 0.5) var field_turn_speed: float = 10.5

@export_group("Field AI Game Feel (Sprint 12)")
# Speed-dependent turn radius + angular-velocity body banking identical to the user player.
@export_range(0.30, 1.00, 0.05) var field_turn_rate_jog_multiplier: float = 1.30
@export_range(0.35, 1.00, 0.05) var field_turn_rate_sprint_multiplier: float = 0.55
@export_range(0.10, 0.60, 0.02) var field_bank_gain: float = 0.30
@export_range(0.08, 0.30, 0.01) var field_bank_max_rad: float = 0.20
@export_range(4.0, 20.0, 0.5) var field_bank_response_rate: float = 10.0

@export_group("Tactical Pressure & Tackling")
@export_range(4.0, 26.0, 0.5) var press_radius: float = 18.0
@export_range(0.8, 2.5, 0.05) var tackle_reach: float = 1.28
@export_range(0.5, 3.5, 0.1) var tackle_cooldown: float = 1.85
@export_range(4.0, 18.0, 0.5) var support_spacing: float = 11.5

@export_group("Passing, Crossing & AI Shooting")
@export_range(10.0, 24.0, 0.5) var pass_speed: float = 16.5
@export_range(0.5, 1.0, 0.02) var pass_accuracy: float = 0.92
@export_range(0.4, 1.6, 0.05) var cross_flight_time: float = 0.96
@export_range(10.0, 28.0, 0.5) var ai_shot_range: float = 21.0
@export_range(16.0, 30.0, 0.5) var ai_shot_speed: float = 23.5
@export_range(0.4, 1.0, 0.02) var ai_shot_accuracy: float = 0.80

@export_group("Predictive Goalkeeper")
@export_range(3.0, 8.5, 0.1) var gk_move_speed: float = 5.4
@export_range(0.06, 0.45, 0.01) var gk_reaction_time_sec: float = 0.19
@export_range(5.0, 12.0, 0.2) var gk_dive_speed: float = 8.2
@export_range(1.2, 3.2, 0.05) var gk_dive_reach_x: float = 2.35
@export_range(1.4, 2.6, 0.05) var gk_dive_reach_y: float = 2.08
@export_range(0.35, 1.10, 0.05) var gk_dive_duration: float = 0.72
@export_range(0.55, 1.35, 0.05) var gk_save_radius: float = 0.92
@export_range(10.0, 24.0, 0.5) var gk_clear_speed: float = 16.5
@export_range(0.5, 2.8, 0.05) var gk_home_line_offset: float = 1.35
@export_range(0.0, 2.2, 0.05) var gk_bisect_advance: float = 1.25
@export_range(4.0, 22.0, 0.5) var gk_min_dive_shot_speed_mps: float = 9.5

@export_group("Reactive Goalkeeper (Phase 3)")
# Keep re-predicting late-breaking Magnus curl during the REACTING window (until the last 15%).
@export var gk_curve_track_enabled: bool = true
# Human anticipation error in metres applied to the dive commitment (scales up with shot curl).
@export_range(0.0, 0.6, 0.02) var gk_anticipation_error_m: float = 0.22
# Height threshold separating LOW from MID dive bands (HIGH stays at 1.15 m, mirrored in PlayerAnimator).
@export_range(0.5, 1.1, 0.05) var gk_mid_dive_threshold_m: float = 0.75

@export_group("Referee Advantage Rule (Phase 4)")
# How long the referee lets play flow after a foul before waiving it (momentum-aware).
@export_range(1.0, 3.5, 0.05) var ref_advantage_duration_sec: float = 2.2
# A loose ball sprinting toward the opponent goal at this speed still counts as advantage.
@export_range(2.0, 8.0, 0.1) var ref_advantage_momentum_min_mps: float = 4.5
# Fouled team keeps advantage if its nearest player beats the opponent's nearest by this margin.
@export_range(0.3, 2.5, 0.05) var ref_advantage_teammate_closeness_m: float = 0.8
# Ball stepping back toward own goal by this much instantly recalls the foul.
@export_range(0.5, 3.0, 0.05) var ref_advantage_recall_backstep_m: float = 1.0
