class_name GoalkeeperAI
extends CharacterBody3D
## Predictive articulated goalkeeper using BallTrajectorySolver for angle bisection, reaction-timed acrobatic dives, and physical saves.

signal shot_saved(keeper_team: String, save_position: Vector3, deflection_velocity: Vector3)
signal dive_started(keeper_team: String, side: String, predicted_target: Vector3)

const DEFAULT_AI_CONFIG_PATH: String = "res://resources/tuning/default_ai_config.tres"
const GRAVITY: float = 24.0

@export var config: AIConfig
@export var team_id: String = "RED"
@export_range(1, 99, 1) var jersey_number: int = 1
@export var goal_line_z: float = -42.0
@export var defend_dir_z: float = 1.0

const GK_MIN_LINE_CLEARANCE: float = 0.28
const GK_MAX_X_LIMIT: float = 2.95

@onready var _visual_root: Node3D = $VisualRoot as Node3D
@onready var _pelvis_pivot: Node3D = $VisualRoot/PelvisPivot as Node3D
@onready var _torso_pivot: Node3D = $VisualRoot/PelvisPivot/TorsoPivot as Node3D
@onready var _head_pivot: Node3D = $VisualRoot/PelvisPivot/TorsoPivot/HeadPivot as Node3D
@onready var _left_arm_pivot: Node3D = $VisualRoot/PelvisPivot/TorsoPivot/LeftArmPivot as Node3D
@onready var _right_arm_pivot: Node3D = $VisualRoot/PelvisPivot/TorsoPivot/RightArmPivot as Node3D
@onready var _left_forearm_pivot: Node3D = $VisualRoot/PelvisPivot/TorsoPivot/LeftArmPivot/LeftForearmPivot as Node3D
@onready var _right_forearm_pivot: Node3D = $VisualRoot/PelvisPivot/TorsoPivot/RightArmPivot/RightForearmPivot as Node3D
@onready var _left_leg_pivot: Node3D = $VisualRoot/PelvisPivot/LeftLegPivot as Node3D
@onready var _right_leg_pivot: Node3D = $VisualRoot/PelvisPivot/RightLegPivot as Node3D
@onready var _left_knee_pivot: Node3D = $VisualRoot/PelvisPivot/LeftLegPivot/LeftKneePivot as Node3D
@onready var _right_knee_pivot: Node3D = $VisualRoot/PelvisPivot/RightLegPivot/RightKneePivot as Node3D
@onready var _left_glove_anchor: Node3D = $VisualRoot/PelvisPivot/TorsoPivot/LeftArmPivot/LeftForearmPivot/LeftGloveAnchor as Node3D
@onready var _right_glove_anchor: Node3D = $VisualRoot/PelvisPivot/TorsoPivot/RightArmPivot/RightForearmPivot/RightGloveAnchor as Node3D

var _ball: SoccerBall = null
var _active: bool = true

var _state: String = "PATROL" # PATROL | REACTING | DIVING | RECOVER
var _facing_dir: Vector3 = Vector3(0.0, 0.0, 1.0)
var _pelvis_base_y: float = 0.88
var _idle_phase: float = 0.0
var _shuffle_phase: float = 0.0

var _reaction_timer: float = 0.0
var _predicted_cross: Vector3 = Vector3.ZERO
var _predicted_valid: bool = false
var _last_prediction_time: float = 0.0
var _sim_cooldown: float = 0.0

var _dive_elapsed: float = 0.0
var _dive_duration: float = 0.72
var _dive_start_x: float = 0.0
var _dive_target_x: float = 0.0
var _dive_target_y: float = 1.2
var _dive_dir_local_x: float = 1.0 # +1 = keeper's right, -1 = keeper's left
var _dive_side_label: String = "CENTER"
var _recover_timer: float = 0.0
var _recover_duration: float = 0.56
var _save_cooldown: float = 0.0

var _dives_executed: int = 0
var _saves_made: int = 0
var _min_goal_line_clearance_m: float = 99.0


func _ready() -> void:
	add_to_group("goalkeeper")
	set_collision_layer_value(2, true)
	set_collision_mask_value(2, true)
	if config == null:
		config = load(DEFAULT_AI_CONFIG_PATH) as AIConfig
	if _pelvis_pivot != null:
		_pelvis_base_y = _pelvis_pivot.position.y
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
	var torso_mesh: MeshInstance3D = get_node_or_null("VisualRoot/PelvisPivot/TorsoPivot/JerseyTorsoMesh") as MeshInstance3D
	if torso_mesh != null and torso_mesh.material_override is ShaderMaterial:
		var smat: ShaderMaterial = (torso_mesh.material_override as ShaderMaterial).duplicate() as ShaderMaterial
		smat.set_shader_parameter("jersey_number", jersey_number)
		torso_mesh.material_override = smat


func get_jersey_number() -> int:
	return jersey_number


func reset_to_goal() -> void:
	var offset: float = config.gk_home_line_offset if config != null else 1.35
	global_position = Vector3(0.0, 0.0, goal_line_z + defend_dir_z * offset)
	velocity = Vector3.ZERO
	_state = "PATROL"
	_reaction_timer = 0.0
	_dive_elapsed = 0.0
	_recover_timer = 0.0
	_save_cooldown = 0.0
	_predicted_valid = false
	_min_goal_line_clearance_m = offset
	_facing_dir = Vector3(0.0, 0.0, defend_dir_z).normalized()
	if _visual_root != null:
		_visual_root.rotation.y = atan2(-_facing_dir.x, -_facing_dir.z)


func apply_team_kit(p_team_id: String) -> void:
	var is_red_gk: bool = (p_team_id == "RED")
	# High-contrast distinctive keeper kits + bright gloves (Red GK: Neon Amber-Orange + Lime Gloves; Blue GK: Neon Emerald + Cyan Gloves)
	var jersey_col: Color = Color(0.98, 0.44, 0.06) if is_red_gk else Color(0.12, 0.84, 0.36)
	var stripe_col: Color = Color(0.14, 0.14, 0.18) if is_red_gk else Color(0.05, 0.32, 0.16)
	var accent_col: Color = Color(0.98, 0.92, 0.24) if is_red_gk else Color(0.88, 0.98, 1.0)
	var glove_col: Color = Color(0.76, 1.0, 0.18) if is_red_gk else Color(0.28, 0.96, 1.0)

	var torso_mesh: MeshInstance3D = get_node_or_null("VisualRoot/PelvisPivot/TorsoPivot/JerseyTorsoMesh") as MeshInstance3D
	if torso_mesh != null and torso_mesh.material_override is ShaderMaterial:
		var smat: ShaderMaterial = (torso_mesh.material_override as ShaderMaterial).duplicate() as ShaderMaterial
		smat.set_shader_parameter("primary_color", jersey_col)
		smat.set_shader_parameter("stripe_color", stripe_col)
		smat.set_shader_parameter("accent_color", accent_col)
		smat.set_shader_parameter("number_color", Color(0.98, 0.99, 1.0))
		smat.set_shader_parameter("jersey_number", jersey_number)
		torso_mesh.material_override = smat

	var sleeve_mat: StandardMaterial3D = StandardMaterial3D.new()
	sleeve_mat.albedo_color = jersey_col
	sleeve_mat.roughness = 0.54
	var sleeve_paths: PackedStringArray = PackedStringArray([
		"VisualRoot/PelvisPivot/TorsoPivot/ShoulderYokeMesh",
		"VisualRoot/PelvisPivot/TorsoPivot/LeftArmPivot/LeftShoulderCap",
		"VisualRoot/PelvisPivot/TorsoPivot/LeftArmPivot/LeftSleeve",
		"VisualRoot/PelvisPivot/TorsoPivot/RightArmPivot/RightShoulderCap",
		"VisualRoot/PelvisPivot/TorsoPivot/RightArmPivot/RightSleeve",
	])
	for sp: String in sleeve_paths:
		var m: MeshInstance3D = get_node_or_null(sp) as MeshInstance3D
		if m != null:
			m.material_override = sleeve_mat

	var glove_mat: StandardMaterial3D = StandardMaterial3D.new()
	glove_mat.albedo_color = glove_col
	glove_mat.roughness = 0.34
	glove_mat.emission_enabled = true
	glove_mat.emission = glove_col * 0.22
	var glove_paths: PackedStringArray = PackedStringArray([
		"VisualRoot/PelvisPivot/TorsoPivot/LeftArmPivot/LeftForearmPivot/LeftGlove",
		"VisualRoot/PelvisPivot/TorsoPivot/RightArmPivot/RightForearmPivot/RightGlove",
	])
	for gp: String in glove_paths:
		var gm: MeshInstance3D = get_node_or_null(gp) as MeshInstance3D
		if gm != null:
			gm.material_override = glove_mat


func _physics_process(delta: float) -> void:
	if not _active or config == null:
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
			_update_patrol(delta)
			_evaluate_incoming_shot()
		"REACTING":
			_update_patrol(delta)
			_reaction_timer -= delta
			if _reaction_timer <= 0.0:
				_begin_dive()
		"DIVING":
			_update_diving(delta)
		"RECOVER":
			_update_recover(delta)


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
		_visual_root.rotation.y = atan2(-_facing_dir.x, -_facing_dir.z)

	var horiz_spd: float = Vector3(velocity.x, 0.0, velocity.z).length()
	_apply_ready_stance_pose(delta, horiz_spd)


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
	var dt: float = BallTrajectorySolver.get_fixed_dt()
	var sim: BallTrajectorySolver.TrajectoryResult = BallTrajectorySolver.simulate_trajectory(
		b_pos,
		b_vel,
		_ball.angular_velocity,
		_ball.config,
		1.85,
		dt,
		0.0,
		null,
		0
	)

	# Find where simulated flight crosses the keeper's interception line (~0.8m ahead of goal line)
	var intercept_z: float = goal_line_z + defend_dir_z * 0.85
	var cross_pt: Vector3 = Vector3.INF
	for i: int in range(sim.points.size() - 1):
		var p0: Vector3 = sim.points[i]
		var p1: Vector3 = sim.points[i + 1]
		var d0: float = (p0.z - intercept_z) * defend_dir_z
		var d1: float = (p1.z - intercept_z) * defend_dir_z
		if d0 > 0.0 and d1 <= 0.0:
			var frac: float = clampf(d0 / maxf(d0 - d1, 0.0001), 0.0, 1.0)
			cross_pt = p0.lerp(p1, frac)
			break

	if cross_pt == Vector3.INF:
		return

	# Only dive for shots threatening the goal frame (including corners)
	if absf(cross_pt.x) <= 4.15 and cross_pt.y >= 0.0 and cross_pt.y <= 2.90:
		_predicted_cross = cross_pt
		_predicted_valid = true
		var speed_kmh: float = b_vel.length() * 3.6
		# Slightly slower reaction on blistering curved top-corner strikes (>90 km/h) so world-class shots can score!
		var corner_bias: float = clampf((absf(cross_pt.x) - 1.4) / 2.2, 0.0, 1.0)
		var speed_bias: float = clampf((speed_kmh - 75.0) / 35.0, 0.0, 1.0)
		_reaction_timer = config.gk_reaction_time_sec * lerpf(0.75, 1.22, maxf(corner_bias, speed_bias))
		_state = "REACTING"


func _begin_dive() -> void:
	_state = "DIVING"
	_dive_elapsed = 0.0
	_dive_duration = config.gk_dive_duration
	_dive_start_x = global_position.x

	var dx_world: float = _predicted_cross.x - global_position.x
	var clamped_dx: float = clampf(dx_world, -config.gk_dive_reach_x, config.gk_dive_reach_x)
	# Clamp dive target cleanly inside posts so outstretched gloves/body never clip posts or side/back net
	_dive_target_x = clampf(_dive_start_x + clamped_dx, -GK_MAX_X_LIMIT, GK_MAX_X_LIMIT)
	_dive_target_y = clampf(_predicted_cross.y, 0.35, config.gk_dive_reach_y)

	# Local right direction relative to keeper's facing (+X when facing -Z, -X when facing +Z)
	var keeper_right_x: float = -defend_dir_z
	var local_dx: float = dx_world * keeper_right_x
	if absf(local_dx) < 0.35:
		_dive_dir_local_x = 1.0 if local_dx >= 0.0 else -1.0
		_dive_side_label = "HIGH" if _dive_target_y > 1.55 else "CENTER"
	elif local_dx > 0.0:
		_dive_dir_local_x = 1.0
		_dive_side_label = "RIGHT_HIGH" if _dive_target_y > 1.45 else "RIGHT"
	else:
		_dive_dir_local_x = -1.0
		_dive_side_label = "LEFT_HIGH" if _dive_target_y > 1.45 else "LEFT"

	_dives_executed += 1
	dive_started.emit(team_id, _dive_side_label, _predicted_cross)


func _update_diving(delta: float) -> void:
	_dive_elapsed += delta
	var t: float = clampf(_dive_elapsed / maxf(_dive_duration, 0.25), 0.0, 1.0)

	# Strictly lateral explosive dive along goal line (never pushing backward into the net!)
	var dx_rem: float = _dive_target_x - global_position.x
	if t < 0.62:
		var req_vx: float = clampf(dx_rem * 8.5, -config.gk_dive_speed, config.gk_dive_speed)
		velocity.x = lerpf(velocity.x, req_vx, 1.0 - exp(-20.0 * delta))
	else:
		velocity.x *= exp(-11.5 * delta)

	# Keep keeper firmly ahead of the goal line (gentle forward bias if too close to line, zero backward impulse)
	var clearance: float = (global_position.z - goal_line_z) * defend_dir_z
	if clearance < 0.55:
		velocity.z = lerpf(velocity.z, defend_dir_z * 1.6, 1.0 - exp(-12.0 * delta))
	else:
		velocity.z *= exp(-12.0 * delta)
		if velocity.z * defend_dir_z < 0.0:
			velocity.z = 0.0

	velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
	move_and_slide()
	_enforce_goal_bounds()

	# Face straight out toward the pitch during dive so the full stretched silhouette reads clearly on camera
	_facing_dir = Vector3(0.0, 0.0, defend_dir_z)
	if _visual_root != null:
		_visual_root.rotation.y = atan2(-_facing_dir.x, -_facing_dir.z)

	_apply_dive_pose(delta, t)

	if t >= 1.0:
		_state = "RECOVER"
		_recover_duration = 0.56
		_recover_timer = _recover_duration
		velocity.x *= 0.25
		velocity.z = 0.0


func _update_recover(delta: float) -> void:
	_recover_timer = maxf(0.0, _recover_timer - delta)
	var progress: float = 1.0 - (_recover_timer / maxf(_recover_duration, 0.1))

	# Clean turf stop with zero sliding into the net
	velocity.x *= exp(-16.0 * delta)
	velocity.z *= exp(-16.0 * delta)
	if velocity.z * defend_dir_z < 0.0:
		velocity.z = 0.0
	velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
	move_and_slide()
	_enforce_goal_bounds()

	if progress < 0.48:
		# Phase 1: Plant knees/gloves on turf and push torso upright cleanly
		var p1: float = clampf(progress / 0.48, 0.0, 1.0)
		var a: float = 1.0 - exp(-14.0 * delta)
		if _pelvis_pivot != null:
			_pelvis_pivot.position.y = lerpf(_pelvis_pivot.position.y, lerpf(0.44, 0.66, p1), a)
			_pelvis_pivot.rotation = _pelvis_pivot.rotation.lerp(Vector3(0.05, 0.0, 0.0), a)
		if _torso_pivot != null:
			_torso_pivot.rotation = _torso_pivot.rotation.lerp(Vector3(-0.34, 0.0, 0.0), a)
		if _left_arm_pivot != null:
			_left_arm_pivot.rotation = _left_arm_pivot.rotation.lerp(Vector3(0.85, 0.0, -0.45), a)
		if _right_arm_pivot != null:
			_right_arm_pivot.rotation = _right_arm_pivot.rotation.lerp(Vector3(0.85, 0.0, 0.45), a)
		if _left_knee_pivot != null:
			_left_knee_pivot.rotation.x = lerpf(_left_knee_pivot.rotation.x, -0.92, a)
		if _right_knee_pivot != null:
			_right_knee_pivot.rotation.x = lerpf(_right_knee_pivot.rotation.x, -0.82, a)
	else:
		# Phase 2: Rise cleanly into athletic guard stance facing pitch
		_apply_ready_stance_pose(delta, 0.0)

	if _recover_timer <= 0.0:
		_state = "PATROL"


func _enforce_goal_bounds() -> void:
	# Hard physical fence keeping keeper strictly in front of the goal line and inside the posts (zero net clipping)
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

	# Don't intercept balls already well behind the goal line
	if (b_pos.z - goal_line_z) * defend_dir_z < -0.15:
		return
	# Only save active incoming shots or loose box balls within 8m of goal
	if vel_toward_goal < 1.5 and absf(b_pos.z - goal_line_z) > 6.0:
		return

	var save_r: float = config.gk_save_radius
	var hit_save: bool = false

	# Check torso core hitbox
	var torso_pos: Vector3 = global_position + Vector3(0.0, 1.02, 0.0)
	if _pelvis_pivot != null:
		torso_pos = _pelvis_pivot.global_position + Vector3(0.0, 0.16, 0.0)
	if b_pos.distance_to(torso_pos) <= 0.56:
		hit_save = true

	# Check both outstretched padded gloves (slightly tighter radius on blistering >95 km/h top-corner strikes)
	var speed_kmh: float = b_vel.length() * 3.6
	var glove_r: float = save_r * (0.72 if speed_kmh >= 92.0 else 0.96)
	if not hit_save and _left_glove_anchor != null and b_pos.distance_to(_left_glove_anchor.global_position) <= glove_r:
		hit_save = true
	if not hit_save and _right_glove_anchor != null and b_pos.distance_to(_right_glove_anchor.global_position) <= glove_r:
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


func _apply_ready_stance_pose(delta: float, horiz_spd: float) -> void:
	var a: float = 1.0 - exp(-14.0 * delta)
	var move_r: float = clampf(horiz_spd / maxf(config.gk_move_speed, 0.1), 0.0, 1.0)
	if move_r > 0.08:
		_shuffle_phase = fmod(_shuffle_phase + delta * 11.5, TAU)
	var shuf: float = sin(_shuffle_phase) * move_r

	var bob: float = sin(_idle_phase) * 0.02 + absf(shuf) * 0.045
	if _pelvis_pivot != null:
		_pelvis_pivot.position.y = lerpf(_pelvis_pivot.position.y, _pelvis_base_y - 0.10 + bob, a)
		_pelvis_pivot.rotation = _pelvis_pivot.rotation.lerp(Vector3(0.0, 0.0, 0.0), a)
	if _torso_pivot != null:
		_torso_pivot.rotation = _torso_pivot.rotation.lerp(Vector3(-0.22, 0.0, 0.0), a)
	if _head_pivot != null:
		_head_pivot.rotation = _head_pivot.rotation.lerp(Vector3(0.18, 0.0, 0.0), a)

	# Wide ready athletic keeper stance with knees bent and gloved hands held up ready
	if _left_leg_pivot != null:
		_left_leg_pivot.rotation = _left_leg_pivot.rotation.lerp(Vector3(0.28 + shuf * 0.25, 0.0, -0.22), a)
	if _right_leg_pivot != null:
		_right_leg_pivot.rotation = _right_leg_pivot.rotation.lerp(Vector3(0.28 - shuf * 0.25, 0.0, 0.22), a)
	if _left_knee_pivot != null:
		_left_knee_pivot.rotation.x = lerpf(_left_knee_pivot.rotation.x, -0.52, a)
	if _right_knee_pivot != null:
		_right_knee_pivot.rotation.x = lerpf(_right_knee_pivot.rotation.x, -0.52, a)

	if _left_arm_pivot != null:
		_left_arm_pivot.rotation = _left_arm_pivot.rotation.lerp(Vector3(0.58, 0.0, -0.68), a)
	if _right_arm_pivot != null:
		_right_arm_pivot.rotation = _right_arm_pivot.rotation.lerp(Vector3(0.58, 0.0, 0.68), a)
	if _left_forearm_pivot != null:
		_left_forearm_pivot.rotation.x = lerpf(_left_forearm_pivot.rotation.x, 0.78, a)
	if _right_forearm_pivot != null:
		_right_forearm_pivot.rotation.x = lerpf(_right_forearm_pivot.rotation.x, 0.78, a)


func _apply_dive_pose(delta: float, t: float) -> void:
	var a: float = 1.0 - exp(-22.0 * delta)
	var arc: float = sin(clampf(t / 0.80, 0.0, 1.0) * PI)
	var high_factor: float = clampf((_dive_target_y - 0.65) / 1.45, 0.0, 1.0)
	var peak_y: float = lerpf(0.62, 1.46, high_factor)
	var p_y: float = lerpf(0.38, peak_y, arc)

	# Roll body horizontally toward the dive direction (+Z rolls left, -Z rolls right in local -Z forward frame)
	var roll_sign: float = -_dive_dir_local_x
	var roll_ang: float = roll_sign * lerpf(1.22, 1.48, clampf(t * 2.2, 0.0, 1.0))

	if _pelvis_pivot != null:
		_pelvis_pivot.position.y = lerpf(_pelvis_pivot.position.y, p_y, a)
		_pelvis_pivot.rotation = _pelvis_pivot.rotation.lerp(Vector3(0.10, 0.0, roll_ang), a)
	if _torso_pivot != null:
		_torso_pivot.rotation = _torso_pivot.rotation.lerp(Vector3(0.12, 0.0, roll_sign * 0.14), a)
	if _head_pivot != null:
		_head_pivot.rotation = _head_pivot.rotation.lerp(Vector3(-0.18, 0.0, 0.0), a)

	# Full Superman outstretched gloved arms reaching overhead toward the ball!
	if _left_arm_pivot != null:
		_left_arm_pivot.rotation = _left_arm_pivot.rotation.lerp(Vector3(2.85, 0.0, -0.18), a)
	if _right_arm_pivot != null:
		_right_arm_pivot.rotation = _right_arm_pivot.rotation.lerp(Vector3(2.85, 0.0, 0.18), a)
	if _left_forearm_pivot != null:
		_left_forearm_pivot.rotation.x = lerpf(_left_forearm_pivot.rotation.x, 0.10, a)
	if _right_forearm_pivot != null:
		_right_forearm_pivot.rotation.x = lerpf(_right_forearm_pivot.rotation.x, 0.10, a)

	# Athletic trailing legs during horizontal stretch
	if _left_leg_pivot != null:
		_left_leg_pivot.rotation = _left_leg_pivot.rotation.lerp(Vector3(-0.22, 0.0, -0.14), a)
	if _right_leg_pivot != null:
		_right_leg_pivot.rotation = _right_leg_pivot.rotation.lerp(Vector3(0.18, 0.0, 0.14), a)
	if _left_knee_pivot != null:
		_left_knee_pivot.rotation.x = lerpf(_left_knee_pivot.rotation.x, -0.45, a)
	if _right_knee_pivot != null:
		_right_knee_pivot.rotation.x = lerpf(_right_knee_pivot.rotation.x, -0.25, a)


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

