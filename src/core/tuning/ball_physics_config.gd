class_name BallPhysicsConfig
extends Resource
## Data-driven physics parameters for the soccer ball and shared trajectory predictor.

@export_group("Physical Body")
@export_range(0.2, 1.0, 0.01) var mass_kg: float = 0.43
@export_range(0.08, 0.2, 0.005) var radius_m: float = 0.11
@export_range(0.0, 1.0, 0.01) var bounce: float = 0.68
@export_range(0.5, 2.0, 0.05) var gravity_scale: float = 1.0

@export_group("Turf Interaction")
@export_range(0.0, 2.0, 0.01) var turf_friction: float = 0.45
@export_range(0.0, 10.0, 0.05) var turf_rolling_damping: float = 1.15

@export_group("Aerodynamics & Magnus")
@export_range(0.0, 0.1, 0.0005) var air_drag_coefficient: float = 0.011
@export_range(0.0, 0.05, 0.0001) var magnus_coefficient: float = 0.0042
@export_range(0.0, 5.0, 0.05) var spin_decay_rate: float = 0.85
@export_range(5.0, 100.0, 0.5) var max_angular_speed: float = 55.0

@export_group("Knuckleball (Phase 3 Power Shots)")
@export_range(0.0, 12.0, 0.1) var knuckleball_wobble_rad_s: float = 4.5
@export_range(0.5, 6.0, 0.1) var knuckleball_wobble_freq_hz: float = 2.2
@export_range(15.0, 40.0, 0.5) var knuckleball_min_speed_mps: float = 24.0
@export_range(0.0, 0.5, 0.01) var knuckleball_max_spin_ratio: float = 0.12
