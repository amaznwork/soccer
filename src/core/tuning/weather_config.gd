class_name WeatherConfig
extends Resource
## Data-driven tuning for Night Stadium weather environments (CLEAR_NIGHT vs RAIN_NIGHT).

@export_group("Surface & Visual Atmosphere")
@export_range(0.0, 1.0, 0.01) var clear_wetness: float = 0.0
@export_range(0.0, 1.0, 0.01) var rain_wetness: float = 0.92
@export_range(0.0, 0.02, 0.0002) var clear_fog_density: float = 0.0022
@export_range(0.0, 0.02, 0.0002) var rain_fog_density: float = 0.0068
@export var clear_fog_color: Color = Color(0.12, 0.18, 0.34, 1.0)
@export var rain_fog_color: Color = Color(0.14, 0.22, 0.38, 1.0)
@export_range(0.02, 0.40, 0.01) var clear_beam_opacity: float = 0.115
@export_range(0.02, 0.40, 0.01) var rain_beam_opacity: float = 0.24
@export_range(0.05, 0.45, 0.01) var clear_glow_bloom: float = 0.16
@export_range(0.05, 0.45, 0.01) var rain_glow_bloom: float = 0.25

@export_group("Rain Particles")
@export_range(200, 3000, 50) var rain_particle_count: int = 1600
@export_range(8.0, 32.0, 0.5) var rain_fall_speed: float = 20.0
@export var rain_wind_velocity: Vector3 = Vector3(-4.2, 0.0, 2.4)
@export var rain_box_extents: Vector3 = Vector3(24.0, 11.0, 24.0)

@export_group("Corner Flag Wind")
@export_range(1.0, 12.0, 0.1) var clear_wind_speed: float = 3.2
@export_range(1.0, 12.0, 0.1) var rain_wind_speed: float = 9.4
@export_range(0.01, 0.18, 0.005) var clear_flag_wave_amp: float = 0.042
@export_range(0.01, 0.18, 0.005) var rain_flag_wave_amp: float = 0.135

@export_group("Wet Turf Ball Physics")
@export_range(0.55, 1.0, 0.01) var wet_turf_friction_scale: float = 0.78
@export_range(0.60, 1.0, 0.01) var wet_rolling_damping_scale: float = 0.80
@export_range(1.00, 1.25, 0.01) var wet_bounce_skid_boost: float = 1.11

@export_group("Audio")
@export_range(-40.0, 0.0, 0.5) var rain_ambience_volume_db: float = -17.5
