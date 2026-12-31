class_name ShotTuningConfig
extends Resource
## Data-driven tuning parameters for shot charging, elevation (Height), 3D Magnus spin, and trajectory preview.

@export_group("Power & Charge Curve")
@export_range(6.0, 22.0, 0.5) var min_shot_speed: float = 11.0
@export_range(18.0, 44.0, 0.5) var max_shot_speed: float = 33.0
@export_range(0.3, 2.5, 0.05) var charge_duration: float = 1.05
@export_range(0.5, 2.0, 0.05) var charge_curve_exponent: float = 1.15
@export_range(0.05, 0.5, 0.01) var min_release_power_ratio: float = 0.08
@export_range(0.25, 1.0, 0.05) var charge_move_speed_scale: float = 0.55

@export_group("Elevation (Height)")
@export_range(0.0, 15.0, 0.5) var min_elevation_deg: float = 3.5
@export_range(18.0, 55.0, 0.5) var max_elevation_deg: float = 36.0
@export_range(0.0, 1.0, 0.01) var default_height_ratio: float = 0.35
@export_range(0.01, 0.2, 0.01) var height_scroll_step: float = 0.06
@export_range(0.1, 2.5, 0.05) var height_key_speed: float = 0.85

@export_group("Magnus Spin Control")
@export_range(5.0, 65.0, 0.5) var max_sidespin_rad_s: float = 42.0
@export_range(5.0, 55.0, 0.5) var max_topspin_rad_s: float = 34.0
@export_range(0.1, 1.0, 0.05) var min_power_spin_scale: float = 0.50
@export_range(0.3, 4.0, 0.05) var spin_key_speed: float = 1.75

@export_group("Reach, Prediction & VFX")
@export_range(0.8, 3.0, 0.05) var kick_reach_radius: float = 1.85
@export_range(0.5, 3.0, 0.05) var prediction_duration_sec: float = 1.65
@export_range(0.008, 0.05, 0.001) var prediction_step_dt: float = 0.016667
@export_range(0.0, 1.0, 0.01) var impact_vfx_min_power: float = 0.35

@export_group("FC Shot Profiles (Finesse vs Power)")
@export_range(0.25, 0.80, 0.01) var finesse_spin_threshold: float = 0.45
@export_range(1.0, 1.45, 0.01) var finesse_magnus_multiplier: float = 1.08
@export_range(0.85, 1.05, 0.01) var finesse_speed_multiplier: float = 1.00
@export_range(0.05, 0.40, 0.01) var power_shot_spin_max: float = 0.24
@export_range(0.65, 0.95, 0.01) var power_shot_threshold: float = 0.80
@export_range(1.0, 1.35, 0.01) var power_shot_speed_multiplier: float = 1.14
@export_range(1.0, 2.0, 0.05) var power_shot_shake_multiplier: float = 1.45

@export_group("Knuckleball Variance (Phase 3)")
@export var power_shot_knuckleball_enabled: bool = true
@export_range(1, 64, 1) var knuckleball_seed_variance: int = 7

