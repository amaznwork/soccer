class_name GoalkeeperAI
extends CharacterBody3D
## Predictive articulated goalkeeper using BallTrajectorySolver for angle bisection, reaction-timed acrobatic dives, and physical saves.

signal shot_saved(keeper_team: String, save_position: Vector3, deflection_velocity: Vector3)
signal dive_started(keeper_team: String, side: String, predicted_target: Vector3)
signal dive_landed(keeper_team: String, landing_position: Vector3, impact_velocity: Vector3)

const DEFAULT_AI_CONFIG_PATH: String = "res://resources/tuning/default_ai_config.tres"
const GRAVITY: float = 24.0

@export var config: AIConfig
@export var team_id: String = "RED"
@export_range(1, 99, 1) var jersey_number: int = 1
@export var goal_line_z: float = -42.0
@export var defend_dir_z: float = 1.0

const GK_MIN_LINE_CLEARANCE: float = 0.28
const GK_MAX_X_LIMIT: float = 2.95
# Must mirror PlayerAnimator.GK_HIGH_DIVE_THRESHOLD_M (dive commitment banding telemetry).
const GK_HIGH_DIVE_THRESHOLD_M: float = 1.15

@onready var _visual_root: Node3D = $VisualRoot as Node3D
@onready var _animator: PlayerAnimator = $PlayerAnimator as PlayerAnimator

var _ball: SoccerBall = null
var _contact_shadow: MeshInstance3D = null
var _active: bool = true
var _replay_mode: bool = false

var _state: String = "PATROL" # PATROL | REACTING | DIVING | RECOVER
var _facing_dir: Vector3 = Vector3(0.0, 0.0, 1.0)
var _idle_phase: float = 0.0

var _reaction_timer: float = 0.0
var _predicted_cross: Vector3 = Vector3.ZERO
var _predicted_valid: bool = false
var _last_prediction_time: float = 0.0
var _sim_cooldown: float = 0.0
# Phase 3: lateral curve magnitude of the last tracked shot (feeds the anticipation error)
var _last_shot_curve_m: float = 0.0

var _dive_elapsed: float = 0.0
var _dive_duration: float = 0.86
var _dive_start_x: float = 0.0
var _dive_target_x: float = 0.0
var _dive_target_y: float = 1.2
var _dive_dir_local_x: float = 1.0 # +1 = keeper's right, -1 = keeper's left
var _dive_side_label: String = "CENTER"
var _dive_was_airborne: bool = false
var _dive_landed_on_turf: bool = false
var _dive_peak_y_m: float = 0.0
var _dive_min_landing_y_m: float = 99.0
var _dive_landings_count: int = 0
var _recover_timer: float = 0.0
var _recover_duration: float = 0.92
var _recover_crossfade_fired: bool = false
var _save_cooldown: float = 0.0

var _dives_executed: int = 0
var _saves_made: int = 0
var _min_goal_line_clearance_m: float = 99.0
var _penalty_mode: bool = false
var _penalty_sway_enabled: bool = true
var _penalty_sway_phase: float = 0.0
var _last_reaction_delay_sec: float = 0.16


func _ready() -> void:
	add_to_group("goalkeeper")
	set_collision_layer_value(2, true)
	set_collision_mask_value(2, true)
	if config == null:
		config = load(DEFAULT_AI_CONFIG_PATH) as AIConfig
	_contact_shadow = get_node_or_null("VisualRoot/ContactShadowMesh") as MeshInstance3D
	_facing_dir = Vector3(0.0, 0.0, defend_dir_z).normalized()
	apply_team_kit(team_id)
	_resolve_ball()


func _resolve_ball() -> void:
	if _ball != null:
		return
	var balls: Array[Node] = get_tree().get_nodes_in_group("soccer_ball")
	if balls.size() > 0 and balls[0] is SoccerBall:
		_ball = balls[0] as SoccerBall


func set_ball(ball: SoccerBall) -> void:
	_ball = ball


func set_active(enabled: bool) -> void:
	_active = enabled
	visible = enabled
	set_physics_process(enabled)
	var col: CollisionShape3D = get_node_or_null("GKCollider") as CollisionShape3D
	if col != null:
		col.disabled = not enabled


func set_replay_mode(enabled: bool) -> void:
	_replay_mode = enabled
	if enabled:
		velocity = Vector3.ZERO
	if _animator != null:
		_animator.set_replay_mode(enabled)


func set_penalty_mode(enabled: bool, sway_enabled: bool = true) -> void:
	_penalty_mode = enabled
	_penalty_sway_enabled = sway_enabled
	_penalty_sway_phase = 0.0
	if enabled:
		_state = "PATROL"
		_reaction_timer = 0.0
		_dive_elapsed = 0.0
		_dive_was_airborne = false
		_dive_landed_on_turf = false
		_recover_timer = 0.0
		_save_cooldown = 0.0
		global_position = Vector3(0.0, 0.0, goal_line_z + defend_dir_z * 0.48)
		velocity = Vector3.ZERO
		_facing_dir = Vector3(0.0, 0.0, defend_dir_z).normalized()
		if _visual_root != null:
			_visual_root.rotation.y = atan2(-_facing_dir.x, -_facing_dir.z)
		_update_grounded_contact_shadow()
		if _animator != null:
			_animator.trigger_goalkeeper_idle()
		force_update_transform()


func trigger_penalty_dive(world_side_sign: float, target_height_m: float = 1.25) -> void:
	## Launch an immediate physical penalty dive toward world X side (-1 left, 0 center, +1 right) with gravity landing.
	var reach_x: float = config.gk_dive_reach_x if config != null else 2.35
	var clamped_side: float = clampf(world_side_sign, -1.0, 1.0)
	_predicted_cross = Vector3(
		clampf(clamped_side * reach_x * 1.05, -GK_MAX_X_LIMIT, GK_MAX_X_LIMIT),
		clampf(target_height_m, 0.42, 2.15),
		goal_line_z + defend_dir_z * 0.55
	)
	_predicted_valid = true
	_begin_dive()


func configure_keeper(p_team_id: String, p_goal_line_z: float, p_defend_dir_z: float, p_jersey_number: int = 1) -> void:
	team_id = p_team_id
	goal_line_z = p_goal_line_z
	defend_dir_z = p_defend_dir_z
	jersey_number = clampi(p_jersey_number, 1, 99)
	_facing_dir = Vector3(0.0, 0.0, defend_dir_z).normalized()
	apply_team_kit(team_id)
	reset_to_goal()


func set_jersey_number(num: int) -> void:
	jersey_number = clampi(num, 1, 99)
	if _animator != null:
		_animator.apply_appearance(team_id, jersey_number, true)


func get_jersey_number() -> int:
	return jersey_number


func get_animator() -> PlayerAnimator:
	return _animator


func get_skeleton_bone_count() -> int:
	return _animator.get_bone_count() if _animator != null else 0


func reset_to_goal() -> void:
	_penalty_mode = false
	var offset: float = config.gk_home_line_offset if config != null else 1.35
	global_position = Vector3(0.0, 0.0, goal_line_z + defend_dir_z * offset)
	velocity = Vector3.ZERO
	_state = "PATROL"
	_reaction_timer = 0.0
	_dive_elapsed = 0.0
	_dive_was_airborne = false
	_dive_landed_on_turf = false
	_recover_timer = 0.0
	_save_cooldown = 0.0
	_predicted_valid = false
	_min_goal_line_clearance_m = offset
	_facing_dir = Vector3(0.0, 0.0, defend_dir_z).normalized()
	if _visual_root != null:
		_visual_root.rotation.y = atan2(-_facing_dir.x, -_facing_dir.z)
	_update_grounded_contact_shadow()
	if _animator != null:
		_animator.trigger_goalkeeper_idle()
	force_update_transform()


func apply_team_kit(p_team_id: String) -> void:
	team_id = p_team_id
	if _animator != null:
		_animator.apply_appearance(p_team_id, jersey_number, true)


func _physics_process(delta: float) -> void:
	if not _active or _replay_mode or config == null:
		return
	if _ball == null:
		_resolve_ball()
		if _ball == null:
			return

	_idle_phase += delta * 2.8
	if _save_cooldown > 0.0:
		_save_cooldown = maxf(0.0, _save_cooldown - delta)
	if _sim_cooldown > 0.0:
		_sim_cooldown = maxf(0.0, _sim_cooldown - delta)

	# 1. Always evaluate physical save/parry interception when ball approaches goal
	_check_save_interception()

	# 2. State machine: PATROL -> REACTING -> DIVING -> RECOVER
	match _state:
		"PATROL":
			if _penalty_mode:
				_update_penalty_stance(delta)
			else:
				_update_patrol(delta)
				_evaluate_incoming_shot()
		"REACTING":
			if _penalty_mode:
				_update_penalty_stance(delta)
			else:
				_update_patrol(delta)
				# Phase 3: keep tracking late-breaking Magnus curl until 85% of the reaction
				# window has elapsed; the dive commitment freezes only in the final 15%.
				if config.gk_curve_track_enabled and _reaction_timer > _last_reaction_delay_sec * 0.15:
					_repredict_incoming_cross()
			_reaction_timer -= delta
			if _reaction_timer <= 0.0:
				_begin_dive()
		"DIVING":
			_update_diving(delta)
		"RECOVER":
			_update_recover(delta)


func _update_penalty_stance(delta: float) -> void:
	_penalty_sway_phase += delta * 3.1
	var sway_x: float = sin(_penalty_sway_phase) * 0.34 if _penalty_sway_enabled else 0.0
	var line_z: float = goal_line_z + defend_dir_z * 0.48
	var blend: float = 1.0 - exp(-9.0 * delta)
	velocity.x = lerpf(velocity.x, (sway_x - global_position.x) * 4.5, blend)
	velocity.z = lerpf(velocity.z, (line_z - global_position.z) * 6.0, blend)
	velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
	move_and_slide()
	_enforce_goal_bounds()
	_facing_dir = Vector3(0.0, 0.0, defend_dir_z).normalized()
	if _visual_root != null:
		_visual_root.rotation.y = atan2(-_facing_dir.x, -_facing_dir.z)
	if _animator != null:
		_animator.update_goalkeeper_state(delta, "PATROL", 0.0, _dive_dir_local_x)


func _update_patrol(delta: float) -> void:
	var ball_pos: Vector3 = _ball.global_position
	var dist_to_goal: float = absf(ball_pos.z - goal_line_z)

	# Bisect shooting angle dynamically along the goal arc
	var target_x: float = clampf(ball_pos.x * 0.44, -2.55, 2.55)
	var advance_ratio: float = clampf((28.0 - dist_to_goal) / 22.0, 0.0, 1.0)
	var target_z: float = goal_line_z + defend_dir_z * (config.gk_home_line_offset + advance_ratio * config.gk_bisect_advance)

	var to_target: Vector3 = Vector3(target_x - global_position.x, 0.0, target_z - global_position.z)
	var dist: float = to_target.length()
	var desired_vel: Vector3 = Vector3.ZERO
	if dist > 0.08:
		var spd: float = minf(config.gk_move_speed, dist * 6.0)
		desired_vel = (to_target / dist) * spd

	var blend: float = 1.0 - exp(-12.0 * delta)
	velocity.x = lerpf(velocity.x, desired_vel.x, blend)
	velocity.z = lerpf(velocity.z, desired_vel.z, blend)
	velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
	move_and_slide()
	_enforce_goal_bounds()

	# Keep facing the ball squarely
	var look_dir: Vector3 = Vector3(ball_pos.x - global_position.x, 0.0, ball_pos.z - global_position.z)
	if look_dir.length_squared() > 0.05:
		_facing_dir = _facing_dir.lerp(look_dir.normalized(), 1.0 - exp(-10.0 * delta)).normalized()
	if _visual_root != null:
		# Sprint 12: smoothed visual yaw follow-through while shuffling on the goal line (no stiff snaps)
		_visual_root.rotation.y = LocomotionSmoothing.smooth_yaw(
			_visual_root.rotation.y,
			atan2(-_facing_dir.x, -_facing_dir.z),
			delta,
			12.0
		)

	var horiz_spd: float = Vector3(velocity.x, 0.0, velocity.z).length()
	if _animator != null:
		_animator.update_goalkeeper_state(delta, _state, horiz_spd, _dive_dir_local_x)


func _solve_goal_plane_cross() -> Dictionary:
	## Phase 3 shared predictor: simulates the live ball flight with the exact shared solver and
	## returns the interception data on the keeper's line:
	## {"valid": bool, "cross": Vector3, "time_sec": float, "curve_m": float}
	var dt: float = BallTrajectorySolver.get_fixed_dt()
	var sim: BallTrajectorySolver.TrajectoryResult = BallTrajectorySolver.simulate_trajectory(
		_ball.global_position,
		_ball.linear_velocity,
		_ball.angular_velocity,
		_ball.config,
		1.85,
		dt,
		0.0,
		null,
		0
	)

	var intercept_z: float = goal_line_z + defend_dir_z * 0.85
	var cross_pt: Vector3 = Vector3.INF
	var arrival_time_sec: float = 0.45
	for i: int in range(sim.points.size() - 1):
		var p0: Vector3 = sim.points[i]
		var p1: Vector3 = sim.points[i + 1]
		var d0: float = (p0.z - intercept_z) * defend_dir_z
		var d1: float = (p1.z - intercept_z) * defend_dir_z
		if d0 > 0.0 and d1 <= 0.0:
			var frac: float = clampf(d0 / maxf(d0 - d1, 0.0001), 0.0, 1.0)
			cross_pt = p0.lerp(p1, frac)
			arrival_time_sec = (float(i) + frac) * dt
			break

	return {
		"valid": cross_pt != Vector3.INF,
		"cross": cross_pt,
		"time_sec": arrival_time_sec,
		"curve_m": sim.max_lateral_curve,
	}


func _repredict_incoming_cross() -> void:
	## Phase 3: continuous re-prediction inside the REACTING window so a finesse strike that
	## breaks late in flight is followed; only the final 15% of the window stays committed.
	if _sim_cooldown > 0.0 or _ball == null:
		return
	_sim_cooldown = 0.08
	var result: Dictionary = _solve_goal_plane_cross()
	if not bool(result.get("valid", false)):
		return
	var cross_pt: Vector3 = result["cross"] as Vector3
	if absf(cross_pt.x) <= 4.15 and cross_pt.y >= 0.0 and cross_pt.y <= 2.90:
		_predicted_cross = cross_pt
		_predicted_valid = true
		_last_shot_curve_m = float(result.get("curve_m", 0.0))


func _evaluate_incoming_shot() -> void:
	if _sim_cooldown > 0.0 or _save_cooldown > 0.0:
		return
	var b_vel: Vector3 = _ball.linear_velocity
	var b_pos: Vector3 = _ball.global_position

	# Ball must be moving toward this keeper's goal with real shot velocity
	var vel_toward_goal: float = -b_vel.z * defend_dir_z
	var dist_z: float = (b_pos.z - goal_line_z) * defend_dir_z
	if vel_toward_goal < config.gk_min_dive_shot_speed_mps or dist_z <= 0.6 or dist_z > 36.0:
		return

	_sim_cooldown = 0.08
	var result: Dictionary = _solve_goal_plane_cross()
	if not bool(result.get("valid", false)):
		return

	var cross_pt: Vector3 = result["cross"] as Vector3
	var arrival_time_sec: float = float(result.get("time_sec", 0.45))
	var intercept_z: float = goal_line_z + defend_dir_z * 0.85

	# Only dive for shots threatening the goal frame (including corners)
	if absf(cross_pt.x) <= 4.15 and cross_pt.y >= 0.0 and cross_pt.y <= 2.90:
		_predicted_cross = cross_pt
		_predicted_valid = true
		_last_shot_curve_m = float(result.get("curve_m", 0.0))
		# Synchronize dive reaction (~0.16s adjusted to shot distance & flight arrival time) so stretch meets the ball!
		var shot_dist_m: float = Vector2(b_pos.x - global_position.x, b_pos.z - intercept_z).length()
		var dist_adjusted: float = 0.16 + clampf((shot_dist_m - 12.0) * 0.015, -0.02, 0.24)
		var arrival_sync: float = clampf(arrival_time_sec - 0.34, 0.12, 0.50)
		_last_reaction_delay_sec = clampf(lerpf(dist_adjusted, arrival_sync, 0.55), 0.13, 0.46)
		_reaction_timer = _last_reaction_delay_sec
		_state = "REACTING"


func _dive_height_band_label() -> String:
	## Phase 3: 3-band dive height telemetry (LOW / MID / HIGH) shared by side labels.
	var mid_threshold: float = config.gk_mid_dive_threshold_m if config != null else 0.75
	if _dive_target_y >= GK_HIGH_DIVE_THRESHOLD_M:
		return "HIGH"
	if _dive_target_y >= mid_threshold:
		return "MID"
	return "LOW"


func _begin_dive() -> void:
	_state = "DIVING"
	_dive_elapsed = 0.0
	_dive_duration = maxf(config.gk_dive_duration, 0.82)
	_dive_start_x = global_position.x
	_dive_was_airborne = false
	_dive_landed_on_turf = false

	# Phase 3: human anticipation error — keepers misjudge curling/fast strikes slightly more
	# than straight ones. Deterministic per-dive seed (zero randf) so QA stays reproducible.
	var dive_target: Vector3 = _predicted_cross
	if not _penalty_mode and config.gk_anticipation_error_m > 0.001:
		var err_seed: float = float(_dives_executed + 1)
		var err_scale: float = lerpf(0.6, 1.45, clampf(_last_shot_curve_m / 1.6, 0.0, 1.0))
		var err_mag: float = config.gk_anticipation_error_m * err_scale
		var err_x: float = sin(err_seed * 2.399) * err_mag
		var err_y: float = sin(err_seed * 1.37 + 0.6) * err_mag * 0.65
		dive_target = Vector3(
			clampf(_predicted_cross.x + err_x, -4.4, 4.4),
			clampf(_predicted_cross.y + err_y, 0.18, 2.35),
			_predicted_cross.z
		)

	var dx_world: float = dive_target.x - global_position.x
	var clamped_dx: float = clampf(dx_world, -config.gk_dive_reach_x, config.gk_dive_reach_x)
	_dive_target_x = clampf(_dive_start_x + clamped_dx, -GK_MAX_X_LIMIT, GK_MAX_X_LIMIT)
	_dive_target_y = clampf(dive_target.y, 0.35, config.gk_dive_reach_y)

	var keeper_right_x: float = -defend_dir_z
	var local_dx: float = dx_world * keeper_right_x
	var height_band: String = _dive_height_band_label()
	if absf(local_dx) < 0.35:
		_dive_dir_local_x = 1.0 if local_dx >= 0.0 else -1.0
		_dive_side_label = "CENTER" if height_band == "LOW" else height_band
	elif local_dx > 0.0:
		_dive_dir_local_x = 1.0
		_dive_side_label = "RIGHT" if height_band == "LOW" else "RIGHT_" + height_band
	else:
		_dive_dir_local_x = -1.0
		_dive_side_label = "LEFT" if height_band == "LOW" else "LEFT_" + height_band

	# Real physical vertical launch impulse synced to projected goal-line height -> falls back under gravity onto y = 0.0!
	var apex_h: float = clampf((_dive_target_y - 0.55) * 0.30, 0.14, 0.56)
	velocity.y = sqrt(2.0 * GRAVITY * apex_h)
	_dive_was_airborne = true

	if _animator != null:
		_animator.trigger_goalkeeper_dive(_dive_dir_local_x, _dive_target_y)

	_dives_executed += 1
	dive_started.emit(team_id, _dive_side_label, _predicted_cross)


func _update_diving(delta: float) -> void:
	_dive_elapsed += delta
	var t: float = clampf(_dive_elapsed / maxf(_dive_duration, 0.25), 0.0, 1.0)

	var dx_rem: float = _dive_target_x - global_position.x
	if not _dive_landed_on_turf and t < 0.62:
		var req_vx: float = clampf(dx_rem * 8.5, -config.gk_dive_speed, config.gk_dive_speed)
		velocity.x = lerpf(velocity.x, req_vx, 1.0 - exp(-20.0 * delta))
	else:
		# High wet-turf slide cushioning once keeper impacts the grass!
		velocity.x *= exp(-10.5 * delta)

	var clearance: float = (global_position.z - goal_line_z) * defend_dir_z
	if clearance < 0.55:
		velocity.z = lerpf(velocity.z, defend_dir_z * 1.6, 1.0 - exp(-12.0 * delta))
	else:
		velocity.z *= exp(-12.0 * delta)
		if velocity.z * defend_dir_z < 0.0:
			velocity.z = 0.0

	# True parabolic gravity integration -> guarantees physical turf landing (ZERO floating keeper!)
	var pre_impact_vel_y: float = velocity.y
	if _dive_landed_on_turf:
		velocity.y = 0.0
	else:
		velocity.y -= GRAVITY * delta

	move_and_slide()
	_enforce_goal_bounds()

	_dive_peak_y_m = maxf(_dive_peak_y_m, global_position.y)

	# Detect physical turf touchdown after launch apex
	if not _dive_landed_on_turf and _dive_elapsed > 0.10 and (is_on_floor() or global_position.y <= 0.025):
		global_position.y = 0.0
		velocity.y = 0.0
		_dive_landed_on_turf = true
		_dive_landings_count += 1
		_dive_min_landing_y_m = minf(_dive_min_landing_y_m, global_position.y)
		var impact_v: Vector3 = Vector3(velocity.x, minf(pre_impact_vel_y, -2.8), velocity.z)
		dive_landed.emit(team_id, Vector3(global_position.x, 0.02, global_position.z), impact_v)
		if _animator != null:
			_animator.hold_goalkeeper_turf_pose()

	_update_grounded_contact_shadow()

	_facing_dir = Vector3(0.0, 0.0, defend_dir_z)
	if _visual_root != null:
		_visual_root.rotation.y = atan2(-_facing_dir.x, -_facing_dir.z)

	if _animator != null:
		_animator.update_goalkeeper_state(delta, _state, absf(velocity.x), _dive_dir_local_x)

	if t >= 1.0 and (_dive_landed_on_turf or is_on_floor() or global_position.y <= 0.03):
		global_position.y = 0.0
		velocity.y = 0.0
		if not _dive_landed_on_turf:
			_dive_landed_on_turf = true
			_dive_landings_count += 1
			_dive_min_landing_y_m = minf(_dive_min_landing_y_m, global_position.y)
			dive_landed.emit(team_id, Vector3(global_position.x, 0.02, global_position.z), Vector3(velocity.x, -3.0, velocity.z))
			if _animator != null:
				_animator.hold_goalkeeper_turf_pose()
		_state = "RECOVER"
		_recover_duration = 0.92
		_recover_timer = _recover_duration
		_recover_crossfade_fired = false
		velocity.x *= 0.22
		velocity.z = 0.0
		_update_grounded_contact_shadow()


func _update_recover(delta: float) -> void:
	_recover_timer = maxf(0.0, _recover_timer - delta)

	# Keep grounded fall pose briefly on grass (~0.38s) then begin smooth 0.28s stand-up crossfade!
	if not _recover_crossfade_fired and _recover_timer <= (_recover_duration - 0.38):
		_recover_crossfade_fired = true
		if _animator != null:
			_animator.trigger_goalkeeper_recover()

	velocity.x *= exp(-12.0 * delta)
	velocity.z *= exp(-12.0 * delta)
	if velocity.z * defend_dir_z < 0.0:
		velocity.z = 0.0
	velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
	move_and_slide()
	if global_position.y < 0.0:
		global_position.y = 0.0
	_enforce_goal_bounds()
	_update_grounded_contact_shadow()

	if _animator != null:
		_animator.update_goalkeeper_state(delta, _state, 0.0, _dive_dir_local_x)

	if _recover_timer <= 0.0:
		_state = "PATROL"
		if _animator != null:
			_animator.trigger_goalkeeper_idle()


func _update_grounded_contact_shadow() -> void:
	if _contact_shadow == null:
		_contact_shadow = get_node_or_null("VisualRoot/ContactShadowMesh") as MeshInstance3D
	if _contact_shadow == null:
		return
	var h: float = maxf(global_position.y, 0.0)
	_contact_shadow.position.y = 0.015 - h
	var spread: float = lerpf(1.0, 1.24, clampf(h / 0.65, 0.0, 1.0))
	_contact_shadow.scale = Vector3(spread, 1.0, spread)
	if _contact_shadow.material_override is ShaderMaterial:
		var sm: ShaderMaterial = _contact_shadow.material_override as ShaderMaterial
		sm.set_shader_parameter("shadow_opacity", lerpf(0.88, 0.56, clampf(h / 0.65, 0.0, 1.0)))


func _enforce_goal_bounds() -> void:
	global_position.x = clampf(global_position.x, -GK_MAX_X_LIMIT, GK_MAX_X_LIMIT)
	var min_z_clearance: float = GK_MIN_LINE_CLEARANCE
	var clearance: float = (global_position.z - goal_line_z) * defend_dir_z
	if clearance < min_z_clearance:
		global_position.z = goal_line_z + defend_dir_z * min_z_clearance
		if velocity.z * defend_dir_z < 0.0:
			velocity.z = 0.0
		clearance = min_z_clearance
	_min_goal_line_clearance_m = minf(_min_goal_line_clearance_m, clearance)


func _check_save_interception() -> void:
	if _save_cooldown > 0.0 or _ball == null:
		return
	var b_pos: Vector3 = _ball.global_position
	var b_vel: Vector3 = _ball.linear_velocity
	var vel_toward_goal: float = -b_vel.z * defend_dir_z

	if (b_pos.z - goal_line_z) * defend_dir_z < -0.15:
		return
	if vel_toward_goal < 1.5 and absf(b_pos.z - goal_line_z) > 6.0:
		return

	var save_r: float = config.gk_save_radius
	var hit_save: bool = false

	# Check live skeletal chest hitbox
	var torso_pos: Vector3 = global_position + Vector3(0.0, 1.15, 0.0)
	if _animator != null:
		var chest_w: Vector3 = _animator.get_chest_world_pos()
		if chest_w != Vector3.ZERO:
			torso_pos = chest_w
	if b_pos.distance_to(torso_pos) <= 0.56:
		hit_save = true

	# Check both live BoneAttachment3D outstretched padded gloves
	var speed_kmh: float = b_vel.length() * 3.6
	var glove_r: float = save_r * (0.72 if speed_kmh >= 92.0 else 0.96)
	if not hit_save and _animator != null:
		var lg: Vector3 = _animator.get_left_glove_world_pos()
		var rg: Vector3 = _animator.get_right_glove_world_pos()
		if lg != Vector3.ZERO and b_pos.distance_to(lg) <= glove_r:
			hit_save = true
		elif rg != Vector3.ZERO and b_pos.distance_to(rg) <= glove_r:
			hit_save = true

	if hit_save:
		_execute_parry_save(b_pos)


func _execute_parry_save(impact_pos: Vector3) -> void:
	_save_cooldown = 0.65
	_saves_made += 1
	var side_sign: float = 1.0 if impact_pos.x >= global_position.x else -1.0
	var parry_dir: Vector3 = Vector3(side_sign * 0.58, 0.42, defend_dir_z * 0.92).normalized()
	var parry_vel: Vector3 = parry_dir * config.gk_clear_speed
	var parry_spin: Vector3 = Vector3(defend_dir_z * 6.0, side_sign * 10.0, 0.0)
	_ball.apply_kick(parry_vel, parry_spin, 0.52)
	shot_saved.emit(team_id, impact_pos, parry_vel)


func get_keeper_state() -> String:
	return _state


func get_dives_executed() -> int:
	return _dives_executed


func get_saves_made() -> int:
	return _saves_made


func get_last_dive_side() -> String:
	return _dive_side_label


func get_last_predicted_cross() -> Vector3:
	return _predicted_cross


func get_min_goal_line_clearance_m() -> float:
	return _min_goal_line_clearance_m


func get_dive_landings_count() -> int:
	return _dive_landings_count


func get_dive_peak_y_m() -> float:
	return _dive_peak_y_m


func get_min_landing_y_m() -> float:
	return _dive_min_landing_y_m


func has_landed_from_dive() -> bool:
	return _dive_landings_count > 0 or _dive_landed_on_turf

