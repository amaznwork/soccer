class_name StaminaConfig
extends Resource
## Data-driven tactical stamina & pacing configuration (EA FC style).

@export_group("Pool & Costs")
@export_range(50.0, 200.0, 5.0) var max_stamina: float = 100.0
@export_range(5.0, 45.0, 0.5) var sprint_drain_per_sec: float = 21.0
@export_range(4.0, 35.0, 0.5) var skill_move_cost: float = 15.0
@export_range(4.0, 30.0, 0.5) var standing_tackle_cost: float = 10.0
@export_range(6.0, 40.0, 0.5) var slide_tackle_cost: float = 18.0

@export_group("Regeneration")
@export_range(4.0, 40.0, 0.5) var regen_idle_per_sec: float = 17.5
@export_range(2.0, 25.0, 0.5) var regen_jog_per_sec: float = 9.0
@export_range(0.0, 2.0, 0.05) var regen_delay_sec: float = 0.42

@export_group("Fatigue Penalties")
@export_range(0.05, 0.40, 0.01) var exhausted_threshold: float = 0.20
@export_range(0.01, 0.15, 0.01) var min_sprint_stamina_ratio: float = 0.05
@export_range(0.60, 0.95, 0.01) var exhausted_speed_scale: float = 0.78
@export_range(0.70, 0.98, 0.01) var exhausted_shot_power_scale: float = 0.89
@export_range(0.0, 8.0, 0.1) var exhausted_shot_inaccuracy_deg: float = 3.2
