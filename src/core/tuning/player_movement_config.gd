class_name PlayerMovementConfig
extends Resource
## Data-driven locomotion, dribbling magnet, and shot-charging parameters for the player.

@export_group("Locomotion")
@export_range(1.0, 15.0, 0.1) var base_speed: float = 6.5
@export_range(2.0, 20.0, 0.1) var sprint_speed: float = 9.8
@export_range(1.0, 50.0, 0.5) var acceleration: float = 18.0
@export_range(1.0, 50.0, 0.5) var deceleration: float = 22.0
@export_range(1.0, 30.0, 0.5) var turn_speed: float = 12.0

@export_group("Dribbling Magnet")
@export_range(0.3, 3.0, 0.05) var dribble_capture_radius: float = 1.35
@export_range(0.3, 1.5, 0.02) var dribble_anchor_distance: float = 0.72
@export_range(-0.5, 0.5, 0.02) var dribble_lateral_offset: float = 0.12
@export_range(1.0, 80.0, 0.5) var dribble_attraction_strength: float = 28.0
@export_range(0.0, 30.0, 0.5) var dribble_damping: float = 8.5
@export_range(1.0, 100.0, 0.5) var dribble_max_force: float = 32.0
@export_range(0.05, 1.0, 0.01) var dribble_post_shot_cooldown: float = 0.28

@export_group("Shot Charge & Range")
@export_range(5.0, 25.0, 0.5) var shot_min_speed: float = 11.0
@export_range(15.0, 45.0, 0.5) var shot_max_speed: float = 32.0
@export_range(0.2, 2.5, 0.05) var shot_charge_duration: float = 0.95
@export_range(0.0, 25.0, 0.5) var shot_min_elevation_deg: float = 4.0
@export_range(15.0, 65.0, 0.5) var shot_max_elevation_deg: float = 42.0
@export_range(0.0, 60.0, 0.5) var shot_max_spin_rad_s: float = 42.0
