class_name SkillMoveConfig
extends Resource
## Phase 6 (Sprint 17) — "Jogo Bonito": data-driven tuning for contextual skill moves.
## Pure parameters only (no node logic, per AGENTS.md src/core/tuning rules).
## Editable instances live in resources/tuning/ (default_skill_move_config.tres).

@export_range(0.10, 2.00, 0.01) var cooldown_sec: float = 0.72

@export_group("Stepover / Bicicleta")
@export_range(0.30, 0.80, 0.01) var stepover_duration_sec: float = 0.44
@export_range(4.0, 14.0, 0.1) var stepover_burst_speed: float = 9.4
@export_range(0.20, 1.00, 0.01) var stepover_stun_sec: float = 0.50
@export_range(0.40, 1.20, 0.01) var stepover_ball_tap_scale: float = 0.86

@export_group("Roulette 360")
@export_range(0.30, 0.90, 0.01) var roulette_duration_sec: float = 0.56
@export_range(4.0, 14.0, 0.1) var roulette_burst_speed: float = 7.7
@export_range(0.20, 1.00, 0.01) var roulette_stun_sec: float = 0.56
@export_range(0.40, 1.20, 0.01) var roulette_ball_tap_scale: float = 0.72

@export_group("Elastico")
@export_range(0.30, 0.80, 0.01) var elastico_duration_sec: float = 0.40
@export_range(4.0, 14.0, 0.1) var elastico_burst_speed: float = 8.9
@export_range(0.20, 1.00, 0.01) var elastico_stun_sec: float = 0.44
@export_range(0.40, 1.20, 0.01) var elastico_ball_tap_scale: float = 0.66

@export_group("Continuous Ball Tether")
@export_range(0.80, 4.00, 0.05) var tether_radius_m: float = 2.2
@export_range(2.0, 30.0, 0.5) var tether_pull_rate: float = 14.0
@export_range(0.20, 2.00, 0.05) var tether_lead_ahead_m: float = 0.85


func get_duration_sec(move_name: String) -> float:
	match move_name:
		"ROULETTE":
			return roulette_duration_sec
		"ELASTICO":
			return elastico_duration_sec
		_:
			return stepover_duration_sec


func get_burst_speed(move_name: String) -> float:
	match move_name:
		"ROULETTE":
			return roulette_burst_speed
		"ELASTICO":
			return elastico_burst_speed
		_:
			return stepover_burst_speed


func get_stun_sec(move_name: String) -> float:
	match move_name:
		"ROULETTE":
			return roulette_stun_sec
		"ELASTICO":
			return elastico_stun_sec
		_:
			return stepover_stun_sec


func get_ball_tap_scale(move_name: String) -> float:
	match move_name:
		"ROULETTE":
			return roulette_ball_tap_scale
		"ELASTICO":
			return elastico_ball_tap_scale
		_:
			return stepover_ball_tap_scale
