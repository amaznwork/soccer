class_name FieldPlayerAI
extends CharacterBody3D
## Tactical 3v3 Recast NavigationAgent3D outfield AI for Blue teammates and Red opponents with active FC tackling, wrong-foot stun, open-run chevrons, through-ball sprints, one-two wall passes, and symmetric body collision.

signal ball_passed(passer: FieldPlayerAI, is_aerial_cross: bool, launch_velocity: Vector3)
signal ball_shot(shooter: FieldPlayerAI, launch_velocity: Vector3)
signal tackle_executed(tackler: FieldPlayerAI, ball_pos: Vector3)
signal slide_tackle_started(tackler: FieldPlayerAI, start_pos: Vector3, end_pos: Vector3, dir_xz: Vector3)
signal tackle_intercepted_ball(tackler: FieldPlayerAI, tackle_type: String, ball_pos: Vector3)
signal tackle_fouled_opponent(tackler: FieldPlayerAI, victim: Node3D, hit_ball_first: bool, tackle_dir: Vector3, contact_pos: Vector3, is_slide: bool)
signal through_ball_received(receiver: FieldPlayerAI)
signal wall_pass_returned(passer: FieldPlayerAI, launch_velocity: Vector3)

const DEFAULT_AI_CONFIG_PATH: String = "res://resources/tuning/default_ai_config.tres"
const GRAVITY: float = 24.0
const MIN_BODY_SEPARATION: float = 0.88
const SOFT_PUSH_RADIUS: float = 1.48
const TACKLE_STANDOFF_DIST: float = 1.06

@export var config: AIConfig
@export var team_id: String = "RED" # "BLUE" or "RED"
@export var role_name: String = "PRESSER" # "WING_RIGHT" | "STRIKER" | "PRESSER" | "COVER" | "RED_WING"
@export_range(1, 99, 1) var jersey_number: int = 4
@export var home_position: Vector3 = Vector3(0.0, 0.0, -10.0)
@export var attack_dir_z: float = 1.0 # -1.0 for BLUE (-> NorthGoal -42), +1.0 for RED (-> SouthGoal +42)

@onready var _visual_root: Node3D = $VisualRoot as Node3D
@onready var _animator: PlayerAnimator = $PlayerAnimator as PlayerAnimator
@onready var _nav_agent: NavigationAgent3D = $NavigationAgent3D as NavigationAgent3D

var _ball: SoccerBall = null
var _user_player: PlayerController = null
var _peer_ai_agents: Array[FieldPlayerAI] = []

var _active: bool = true
var _match_frozen: bool = false
var _state: String = "IDLE"
var _facing_dir: Vector3 = Vector3.FORWARD
var _is_dribbling: bool = false
var _dribble_cooldown: float = 0.0

# Sprint 12 Phase 2: smoothed angular velocity for AI body banking (identical feel to the user player)
var _ang_vel_smooth: float = 0.0
var _tackle_cooldown: float = 0.0
var _pass_cooldown: float = 0.0
var _decision_timer: float = 0.0
var _nav_repath_timer: float = 0.0
var _pending_requested_pass: bool = false
var _pending_requested_cross: bool = false
var _override_target: Vector3 = Vector3.INF

# Sprint 7 FC Tactical States: Active Slide Tackle, Wrong-Foot Stun, Through-Ball Run & Wall Pass
var _user_aim_elapsed: float = 0.0
var _carrier_press_timer: float = 0.0
var _slide_tackle_active: bool = false
var _slide_tackle_elapsed: float = 0.0
var _slide_tackle_duration: float = 0.78
var _slide_tackle_dir: Vector3 = Vector3.FORWARD
var _slide_tackle_speed: float = 9.2
var _slide_hit_ball: bool = false
var _slide_foul_reported: bool = false

# Sprint 9B Set-Piece Wall & Red Card Dismissal States
var _wall_stance_active: bool = false
var _wall_face_dir: Vector3 = Vector3.FORWARD
var _wall_jump_timer: float = 0.0
var _sent_off: bool = false

var _stun_timer: float = 0.0

var _through_run_active: bool = false
var _through_run_target: Vector3 = Vector3.ZERO
var _through_run_timer: float = 0.0
var _wall_pass_pending: bool = false
var _wall_pass_delay: float = 0.0
var _incoming_ground_pass_timer: float = 0.0
var _calling_for_through_ball: bool = false

# Overhead blue desmarque chevron for open Blue teammates
var _chevron_root: Node3D = null
var _chevron_bob_phase: float = 0.0

var _celebration_elapsed: float = 0.0
var _celebration_duration: float = 2.2
var _celebration_run_dir: Vector3 = Vector3(0.7, 0.0, -0.7)
var _celebration_target_node: Node3D = null
var _disappointment_walk_target: Vector3 = Vector3.ZERO

# Sprint 8: Active defensive AIM-threat pressure telemetry & Instant Replay support
var _replay_mode: bool = false
var _aim_pressure_active: bool = false
var _aim_pressure_triggered_count: int = 0
var _aim_pressure_peak_speed: float = 0.0
var _aim_pressure_start_dist: float = -1.0
var _aim_pressure_min_dist: float = 999.0
var _aim_pressure_min_line_dist: float = 999.0


func _ready() -> void:
	add_to_group("ai_field_player")
	# Enable real physical collision on Player layer (layer 2) so zero body clipping occurs
	# Restrict moving-platform floor riding strictly to World layer 1 (never another player's capsule!)
	set_collision_layer_value(2, true)
	set_collision_mask_value(2, true)
	platform_floor_layers = 1
	if config == null:
		config = load(DEFAULT_AI_CONFIG_PATH) as AIConfig
	if _nav_agent != null:
		_nav_agent.path_desired_distance = 0.65
		_nav_agent.target_desired_distance = 0.60
		_nav_agent.radius = 0.48
		_nav_agent.max_speed = config.field_sprint_speed if config != null else 8.4
	_facing_dir = Vector3(0.0, 0.0, attack_dir_z).normalized()
	_build_desmarque_chevron()
	apply_team_kit(team_id)


func _build_desmarque_chevron() -> void:
	if _chevron_root != null:
		return
	_chevron_root = Node3D.new()
	_chevron_root.name = "DesmarqueChevron"
	_chevron_root.position = Vector3(0.0, 2.36, 0.0)
	_chevron_root.visible = false
	add_child(_chevron_root)

	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(0.24, 0.78, 1.0, 0.96)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.emission_enabled = true
	mat.emission = Color(0.18, 0.72, 1.0)
	mat.emission_energy_multiplier = 2.6
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var arm_mesh: BoxMesh = BoxMesh.new()
	arm_mesh.size = Vector3(0.26, 0.065, 0.055)

	var left_arm: MeshInstance3D = MeshInstance3D.new()
	left_arm.name = "LeftBar"
	left_arm.mesh = arm_mesh
	left_arm.material_override = mat
	left_arm.position = Vector3(-0.085, 0.05, 0.0)
	left_arm.rotation_degrees = Vector3(0.0, 0.0, -40.0)
	left_arm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_chevron_root.add_child(left_arm)

	var right_arm: MeshInstance3D = MeshInstance3D.new()
	right_arm.name = "RightBar"
	right_arm.mesh = arm_mesh
	right_arm.material_override = mat
	right_arm.position = Vector3(0.085, 0.05, 0.0)
	right_arm.rotation_degrees = Vector3(0.0, 0.0, 40.0)
	right_arm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_chevron_root.add_child(right_arm)


func set_references(ball: SoccerBall, user_player: PlayerController, peers: Array[FieldPlayerAI]) -> void:
	_ball = ball
	_user_player = user_player
	_peer_ai_agents = peers


func configure_agent(
	p_team_id: String,
	p_role_name: String,
	p_home_pos: Vector3,
	p_attack_dir_z: float,
	p_jersey_number: int = -1
) -> void:
	team_id = p_team_id
	role_name = p_role_name
	home_position = p_home_pos
	attack_dir_z = p_attack_dir_z
	if p_jersey_number > 0:
		jersey_number = clampi(p_jersey_number, 1, 99)
	_facing_dir = Vector3(0.0, 0.0, attack_dir_z).normalized()
	apply_team_kit(team_id)
	reset_to_home()


func set_jersey_number(num: int) -> void:
	jersey_number = clampi(num, 1, 99)
	if _animator != null:
		_animator.apply_appearance(team_id, jersey_number, false)


func get_jersey_number() -> int:
	return jersey_number


func get_animator() -> PlayerAnimator:
	return _animator


func get_skeleton_bone_count() -> int:
	return _animator.get_bone_count() if _animator != null else 0


func set_active(enabled: bool) -> void:
	_active = enabled
	visible = enabled
	set_physics_process(enabled)
	if not enabled and _chevron_root != null:
		_chevron_root.visible = false
	var col: CollisionShape3D = get_node_or_null("AIPlayerCollider") as CollisionShape3D
	if col != null:
		col.disabled = not enabled


func set_match_frozen(frozen: bool) -> void:
	_match_frozen = frozen
	if frozen:
		velocity = Vector3.ZERO
		_is_dribbling = false
		_slide_tackle_active = false
		_stun_timer = 0.0
		_calling_for_through_ball = false
		if _chevron_root != null:
			_chevron_root.visible = false


func reset_to_home() -> void:
	global_position = home_position
	velocity = Vector3.ZERO
	_is_dribbling = false
	_dribble_cooldown = 0.0
	_tackle_cooldown = 0.0
	_pass_cooldown = 0.0
	_pending_requested_pass = false
	_pending_requested_cross = false
	_override_target = Vector3.INF
	_user_aim_elapsed = 0.0
	_slide_tackle_active = false
	_slide_tackle_elapsed = 0.0
	_slide_hit_ball = false
	_stun_timer = 0.0
	_through_run_active = false
	_through_run_timer = 0.0
	_wall_pass_pending = false
	_wall_pass_delay = 0.0
	_incoming_ground_pass_timer = 0.0
	_calling_for_through_ball = false
	if _chevron_root != null:
		_chevron_root.visible = false
	_state = "IDLE"
	_facing_dir = Vector3(0.0, 0.0, attack_dir_z).normalized()
	if _visual_root != null:
		_visual_root.rotation = Vector3(0.0, atan2(-_facing_dir.x, -_facing_dir.z), 0.0)
	if _animator != null:
		_animator.force_idle_instant()
	force_update_transform()


func set_replay_mode(enabled: bool) -> void:
	_replay_mode = enabled
	if enabled:
		velocity = Vector3.ZERO
		if _chevron_root != null:
			_chevron_root.visible = false
	if _animator != null:
		_animator.set_replay_mode(enabled)


func reset_aim_pressure_telemetry() -> void:
	_aim_pressure_active = false
	_aim_pressure_triggered_count = 0
	_aim_pressure_peak_speed = 0.0
	_aim_pressure_start_dist = -1.0
	_aim_pressure_min_dist = 999.0
	_aim_pressure_min_line_dist = 999.0


func is_pressing_aim_threat() -> bool:
	return _aim_pressure_active


func get_aim_pressure_telemetry() -> Dictionary:
	var closed_m: float = 0.0
	if _aim_pressure_start_dist > 0.0 and _aim_pressure_min_dist < 900.0:
		closed_m = maxf(0.0, _aim_pressure_start_dist - _aim_pressure_min_dist)
	return {
		"jersey": jersey_number,
		"role": role_name,
		"triggered": _aim_pressure_triggered_count > 0,
		"triggered_count": _aim_pressure_triggered_count,
		"active": _aim_pressure_active,
		"peak_speed_mps": _aim_pressure_peak_speed,
		"start_dist_m": _aim_pressure_start_dist,
		"min_dist_m": _aim_pressure_min_dist,
		"distance_closed_m": closed_m,
		"min_line_dist_m": _aim_pressure_min_line_dist,
	}


func trigger_celebration(duration_sec: float = 2.2, scorer_node: Node3D = null) -> void:
	_state = "CELEBRATE"
	_is_dribbling = false
	_match_frozen = false
	_slide_tackle_active = false
	_stun_timer = 0.0
	_through_run_active = false
	_wall_pass_pending = false
	if _chevron_root != null:
		_chevron_root.visible = false
	_celebration_elapsed = 0.0
	_celebration_duration = maxf(duration_sec, 0.8)
	_celebration_target_node = scorer_node
	var side_sign: float = 1.0 if global_position.x >= 0.0 else -1.0
	_celebration_run_dir = Vector3(side_sign * 0.72, 0.0, attack_dir_z * 0.68).normalized()
	if _visual_root != null:
		_visual_root.rotation.x = 0.0
		_visual_root.rotation.z = 0.0
	if _animator != null:
		_animator.trigger_celebration(_celebration_duration, false)


func trigger_disappointment(duration_sec: float = 2.2) -> void:
	_state = "DISAPPOINTED"
	_is_dribbling = false
	_match_frozen = false
	_slide_tackle_active = false
	_stun_timer = 0.0
	_through_run_active = false
	_wall_pass_pending = false
	if _chevron_root != null:
		_chevron_root.visible = false
	var spread_x: float = -4.2 if role_name == "PRESSER" else (4.2 if role_name == "COVER" else 0.5)
	var spread_z: float = -2.8 if team_id == "RED" else 2.8
	_disappointment_walk_target = Vector3(spread_x, 0.0, spread_z)
	if _animator != null:
		_animator.trigger_disappointment(duration_sec)


func apply_wrong_foot_stun(duration_sec: float = 0.48) -> void:
	if not _active or _state == "CELEBRATE" or _state == "DISAPPOINTED":
		return
	_stun_timer = maxf(_stun_timer, clampf(duration_sec, 0.30, 0.90))
	_tackle_cooldown = maxf(_tackle_cooldown, 1.35)
	# If mid-slide, immediately neutralize the tackle sweep so the skill-move user escapes cleanly
	if _slide_tackle_active:
		_slide_hit_ball = true
		_slide_tackle_speed = minf(_slide_tackle_speed, 3.8)
	else:
		_state = "STUNNED"
		if _animator != null:
			_animator.trigger_stunned(_stun_timer)


func is_stunned() -> bool:
	return _stun_timer > 0.0


func is_sliding() -> bool:
	return _slide_tackle_active


func trigger_qa_slide_tackle(target_dir_xz: Vector3) -> void:
	var flat: Vector3 = Vector3(target_dir_xz.x, 0.0, target_dir_xz.z)
	var dir: Vector3 = flat.normalized() if flat.length_squared() > 0.001 else _facing_dir
	_start_ai_slide_tackle(dir)


func receive_through_ball_command(target_space: Vector3, return_wall_pass: bool = true) -> void:
	if team_id != "BLUE" or not _active:
		return
	_through_run_active = true
	_through_run_target = Vector3(clampf(target_space.x, -23.0, 23.0), 0.0, clampf(target_space.z, -38.5, 34.0))
	_through_run_timer = 2.85
	_wall_pass_pending = return_wall_pass
	_wall_pass_delay = 0.0
	_override_target = Vector3.INF
	_state = "THROUGH_SPRINT"


func notify_incoming_ground_pass(want_wall_pass: bool = true) -> void:
	if team_id != "BLUE" or not _active:
		return
	_incoming_ground_pass_timer = 1.80
	_wall_pass_pending = want_wall_pass
	_wall_pass_delay = 0.0


func is_calling_for_through_ball() -> bool:
	return _calling_for_through_ball


func request_pass_to_user(prefer_aerial_cross: bool = false) -> bool:
	if team_id != "BLUE" or not _active:
		return false
	if _is_dribbling or (_ball != null and global_position.distance_to(_ball.global_position) < 2.2):
		_execute_pass_to_user(prefer_aerial_cross)
		return true
	_pending_requested_pass = true
	_pending_requested_cross = prefer_aerial_cross
	return true


func set_qa_target_override(target_pos: Vector3) -> void:
	_override_target = target_pos


func clear_qa_target_override() -> void:
	_override_target = Vector3.INF


func apply_team_kit(p_team_id: String) -> void:
	team_id = p_team_id
	if _animator != null:
		_animator.apply_appearance(p_team_id, jersey_number, false)


func _physics_process(delta: float) -> void:
	if not _active or _replay_mode or config == null:
		return
	if _dribble_cooldown > 0.0:
		_dribble_cooldown = maxf(0.0, _dribble_cooldown - delta)
	if _tackle_cooldown > 0.0:
		_tackle_cooldown = maxf(0.0, _tackle_cooldown - delta)
	if _pass_cooldown > 0.0:
		_pass_cooldown = maxf(0.0, _pass_cooldown - delta)
	if _decision_timer > 0.0:
		_decision_timer = maxf(0.0, _decision_timer - delta)
	if _nav_repath_timer > 0.0:
		_nav_repath_timer = maxf(0.0, _nav_repath_timer - delta)
	if _incoming_ground_pass_timer > 0.0:
		_incoming_ground_pass_timer = maxf(0.0, _incoming_ground_pass_timer - delta)
	if _through_run_timer > 0.0:
		_through_run_timer = maxf(0.0, _through_run_timer - delta)
		if _through_run_timer <= 0.0:
			_through_run_active = false

	if _state == "CELEBRATE":
		_update_celebration_motion(delta)
		return

	if _state == "DISAPPOINTED":
		_update_disappointment_motion(delta)
		return

	if _wall_stance_active:
		_update_wall_stance(delta)
		return

	if _match_frozen:
		velocity.x *= exp(-12.0 * delta)
		velocity.z *= exp(-12.0 * delta)
		velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
		move_and_slide()
		_enforce_player_separation()
		if _animator != null:
			_animator.update_locomotion(delta, 0.0, config.field_run_speed, config.field_sprint_speed, false, 0.0)
		return

	if _ball == null:
		return

	# Track how long user has held shot charge nearby (for active Red lane-closing)
	if team_id == "RED" and _user_player != null and _user_player.get_movement_state() == "AIM":
		_user_aim_elapsed += delta
	else:
		_user_aim_elapsed = 0.0
		_aim_pressure_active = false

	# Active Slide Tackle motion
	if _slide_tackle_active:
		_update_slide_tackle_motion(delta)
		return

	# Wrong-foot Stun recovery after opponent Stepover / Roulette
	if _stun_timer > 0.0:
		_update_stun_motion(delta)
		return

	# 1. Check ball capture / dribble state & active tackles
	_update_possession(delta)
	if _slide_tackle_active:
		return

	# 2. Decide tactical state & navigation target
	var target_pos: Vector3 = _choose_tactical_target()
	var wants_sprint: bool = (
		_state == "CHASE_BALL"
		or _state == "PRESS_CARRIER"
		or _state == "PRESS_SHOT_BLOCK"
		or _state == "DRIBBLE_ATTACK"
		or _state == "THROUGH_SPRINT"
		or _state == "RECOVER_COVER"
	)

	# 3. Execute pass / wall pass / cross / shot when carrying ball
	if _is_dribbling:
		_evaluate_ball_carrier_actions(delta)

	# 4. Steer cleanly along Recast NavigationAgent3D path + symmetric body-to-body spacing
	_steer_along_nav(delta, target_pos, wants_sprint)

	# Record active shot-block pressure sprint telemetry (Phase 3: also covers RECOVER_COVER sprints)
	if (_state == "PRESS_SHOT_BLOCK" or _state == "RECOVER_COVER") and _ball != null:
		var spd_now: float = Vector3(velocity.x, 0.0, velocity.z).length()
		_aim_pressure_peak_speed = maxf(_aim_pressure_peak_speed, spd_now)
		var b_flat: Vector2 = Vector2(_ball.global_position.x, _ball.global_position.z)
		var p_flat: Vector2 = Vector2(global_position.x, global_position.z)
		var cur_d: float = p_flat.distance_to(b_flat)
		if _aim_pressure_start_dist < 0.0:
			_aim_pressure_start_dist = cur_d
		_aim_pressure_min_dist = minf(_aim_pressure_min_dist, cur_d)
		# Perpendicular distance to the shot line between ball and NorthGoal (0, -42)
		var goal_flat: Vector2 = Vector2(0.0, -42.0)
		var seg: Vector2 = goal_flat - b_flat
		var seg_len_sq: float = seg.length_squared()
		if seg_len_sq > 0.01:
			var proj_t: float = clampf((p_flat - b_flat).dot(seg) / seg_len_sq, 0.0, 1.0)
			var closest_on_line: Vector2 = b_flat + seg * proj_t
			_aim_pressure_min_line_dist = minf(_aim_pressure_min_line_dist, p_flat.distance_to(closest_on_line))

	# 5. Apply soft magnetic dribble force if still possessing after action check
	if _is_dribbling:
		_apply_ai_dribble_force()

	# 6. Update overhead blue desmarque chevron for open attacking teammates
	_update_desmarque_chevron(delta)


var _wall_jump_elapsed: float = 0.0
var _wall_jump_duration: float = 0.58
var _wall_jump_target_peak_y: float = 0.58
var _wall_jump_peak_y_recorded: float = 0.0


func set_wall_stance(wall_pos: Vector3, face_dir: Vector3) -> void:
	_wall_stance_active = true
	_wall_jump_timer = 0.0
	_wall_jump_elapsed = 0.0
	_wall_jump_peak_y_recorded = 0.0
	_match_frozen = false
	_is_dribbling = false
	_slide_tackle_active = false
	_stun_timer = 0.0
	_state = "WALL"
	global_position = Vector3(wall_pos.x, 0.0, wall_pos.z)
	velocity = Vector3.ZERO
	var flat: Vector3 = Vector3(face_dir.x, 0.0, face_dir.z)
	_wall_face_dir = flat.normalized() if flat.length_squared() > 0.001 else Vector3(0.0, 0.0, attack_dir_z)
	_facing_dir = _wall_face_dir
	if _visual_root != null:
		_visual_root.rotation = Vector3(0.0, atan2(-_facing_dir.x, -_facing_dir.z), 0.0)
	if _animator != null:
		_animator.force_idle_instant()
	force_update_transform()


func trigger_wall_jump() -> void:
	if not _wall_stance_active:
		return
	_wall_jump_duration = 0.58
	_wall_jump_target_peak_y = 0.58
	_wall_jump_timer = _wall_jump_duration
	_wall_jump_elapsed = 0.0
	_wall_jump_peak_y_recorded = 0.0
	velocity = Vector3(0.0, 4.0 * _wall_jump_target_peak_y / _wall_jump_duration, 0.0)
	if _animator != null:
		_animator.trigger_wall_jump(_wall_jump_duration)


func clear_set_piece_role() -> void:
	_wall_stance_active = false
	_wall_jump_timer = 0.0
	_wall_jump_elapsed = 0.0
	_celebration_target_node = null
	if global_position.y > 0.01:
		global_position.y = 0.0
		velocity.y = 0.0
	if _state == "WALL" or _state == "CELEBRATE" or _state == "DISAPPOINTED":
		_state = "IDLE"
		if _animator != null:
			_animator.stop_celebration()


func is_in_wall() -> bool:
	return _wall_stance_active


func get_wall_jump_peak_y() -> float:
	return _wall_jump_peak_y_recorded


func set_sent_off(dismissed: bool) -> void:
	_sent_off = dismissed
	set_active(not dismissed)


func is_sent_off() -> bool:
	return _sent_off


func execute_corner_header(target_goal_pos: Vector3) -> Vector3:
	if _ball == null:
		return Vector3.ZERO
	_is_dribbling = false
	_dribble_cooldown = 0.65
	_state = "HEADER_STRIKE"
	var origin: Vector3 = _ball.global_position
	var to_g: Vector3 = target_goal_pos - origin
	var flat_dir: Vector3 = Vector3(to_g.x, 0.0, to_g.z)
	if flat_dir.length_squared() > 0.001:
		_facing_dir = flat_dir.normalized()
	if _visual_root != null:
		_visual_root.rotation = Vector3(0.0, atan2(-_facing_dir.x, -_facing_dir.z), 0.0)
	velocity.y = 4.2
	var flight_t: float = clampf(origin.distance_to(target_goal_pos) / 21.5, 0.34, 0.78)
	var spin: Vector3 = Vector3(0.0, -8.0 if target_goal_pos.x < origin.x else 8.0, 0.0)
	var vel: Vector3 = _solve_ballistic_pass(origin, target_goal_pos, flight_t, spin)
	_ball.apply_kick(vel, spin, 0.85)
	if _animator != null:
		_animator.trigger_header(0.65)
	ball_shot.emit(self, vel)
	return vel


func _update_wall_stance(delta: float) -> void:
	velocity.x *= exp(-14.0 * delta)
	velocity.z *= exp(-14.0 * delta)
	if _wall_jump_timer > 0.0:
		_wall_jump_elapsed += delta
		_wall_jump_timer = maxf(0.0, _wall_jump_duration - _wall_jump_elapsed)
		var u: float = clampf(_wall_jump_elapsed / maxf(_wall_jump_duration, 0.1), 0.0, 1.0)
		# Crisp deterministic parabolic arc peaking cleanly at ~0.58m above the turf!
		var arc_y: float = 4.0 * _wall_jump_target_peak_y * u * (1.0 - u)
		global_position.y = maxf(0.0, arc_y)
		velocity.y = 0.0
		_wall_jump_peak_y_recorded = maxf(_wall_jump_peak_y_recorded, global_position.y)
		if u >= 1.0:
			global_position.y = 0.0
	else:
		if global_position.y > 0.0:
			global_position.y = maxf(0.0, global_position.y - GRAVITY * delta * 0.25)
		velocity.y = 0.0
	force_update_transform()
	if _visual_root != null:
		_visual_root.rotation = Vector3(0.0, atan2(-_wall_face_dir.x, -_wall_face_dir.z), 0.0)
	if _animator != null:
		_animator.update_locomotion(delta, 0.0, config.field_run_speed, config.field_sprint_speed, false, 0.0)


func _update_slide_tackle_motion(delta: float) -> void:
	_slide_tackle_elapsed += delta
	if _stun_timer > 0.0:
		_stun_timer = maxf(0.0, _stun_timer - delta)
	_slide_tackle_speed *= exp(-3.0 * delta)
	velocity.x = _slide_tackle_dir.x * _slide_tackle_speed
	velocity.z = _slide_tackle_dir.z * _slide_tackle_speed
	velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
	move_and_slide()
	_enforce_player_separation()

	if _visual_root != null:
		_visual_root.rotation = Vector3(0.0, atan2(-_facing_dir.x, -_facing_dir.z), 0.0)
	if _animator != null:
		_animator.update_locomotion(delta, _slide_tackle_speed, config.field_run_speed, config.field_sprint_speed, false, 0.0)

	# Sweep intercept & foul contact check (disabled if wrong-footed by a Stepover/Roulette!)
	var user_evading: bool = _user_player != null and _user_player.is_performing_skill_move()
	if not _slide_hit_ball and not user_evading and _stun_timer <= 0.0 and _slide_tackle_elapsed >= 0.06 and _slide_tackle_elapsed <= 0.45:
		var bpos: Vector3 = _ball.global_position
		var boot_pos: Vector3 = global_position + _slide_tackle_dir * 0.90
		if bpos.y <= 1.05:
			var boot_dist: float = Vector2(bpos.x - boot_pos.x, bpos.z - boot_pos.z).length()
			if boot_dist <= 1.15:
				_slide_hit_ball = true
				_dislodge_and_poke_ball(_slide_tackle_dir, 9.2, "SLIDE")

		# Detect foul when sliding into an opponent ball-carrier without touching the ball first or from behind!
		if not _slide_foul_reported:
			_check_ai_slide_foul_contact(boot_pos)

	if _slide_tackle_elapsed >= _slide_tackle_duration:
		_slide_tackle_active = false
		_slide_tackle_elapsed = 0.0
		if _stun_timer > 0.0 and _animator != null:
			_state = "STUNNED"
			_animator.trigger_stunned(_stun_timer)
		else:
			_state = "IDLE"


func _check_ai_slide_foul_contact(boot_pos: Vector3) -> void:
	if team_id == "RED" and _user_player != null and is_instance_valid(_user_player):
		var u_dist: float = Vector2(_user_player.global_position.x - boot_pos.x, _user_player.global_position.z - boot_pos.z).length()
		var body_d: float = Vector2(_user_player.global_position.x - global_position.x, _user_player.global_position.z - global_position.z).length()
		if u_dist <= 1.02 or body_d <= 1.12:
			var from_behind: bool = _slide_tackle_dir.dot(_user_player.get_facing_direction()) > 0.35
			if (not _slide_hit_ball and (_user_player.is_dribbling() or _user_player.can_strike_ball(2.2))) or from_behind:
				_slide_foul_reported = true
				tackle_fouled_opponent.emit(self, _user_player, _slide_hit_ball, _slide_tackle_dir, _user_player.global_position, true)
				return

	for peer: FieldPlayerAI in _peer_ai_agents:
		if peer == self or not is_instance_valid(peer) or not peer.is_active() or peer.team_id == team_id:
			continue
		var p_dist: float = Vector2(peer.global_position.x - boot_pos.x, peer.global_position.z - boot_pos.z).length()
		if p_dist <= 0.98 and (peer.is_dribbling() or _slide_tackle_dir.dot(peer.get_facing_direction()) > 0.35):
			if not _slide_hit_ball or _slide_tackle_dir.dot(peer.get_facing_direction()) > 0.35:
				_slide_foul_reported = true
				tackle_fouled_opponent.emit(self, peer, _slide_hit_ball, _slide_tackle_dir, peer.global_position, true)
				return


func _update_stun_motion(delta: float) -> void:
	_stun_timer = maxf(0.0, _stun_timer - delta)
	_state = "STUNNED"
	velocity.x *= exp(-8.0 * delta)
	velocity.z *= exp(-8.0 * delta)
	velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
	move_and_slide()
	_enforce_player_separation()
	if _animator != null:
		_animator.update_locomotion(delta, Vector3(velocity.x, 0.0, velocity.z).length(), config.field_run_speed, config.field_sprint_speed, false, 0.0)
	if _stun_timer <= 0.0:
		_state = "IDLE"


func _start_ai_slide_tackle(dir_xz: Vector3) -> void:
	var flat: Vector3 = Vector3(dir_xz.x, 0.0, dir_xz.z)
	_slide_tackle_dir = flat.normalized() if flat.length_squared() > 0.001 else _facing_dir
	_facing_dir = _slide_tackle_dir
	_slide_tackle_active = true
	_slide_tackle_elapsed = 0.0
	_slide_tackle_duration = 0.78
	_slide_tackle_speed = 9.4
	_slide_hit_ball = false
	_slide_foul_reported = false
	_is_dribbling = false
	_tackle_cooldown = 3.2
	_state = "SLIDE_TACKLE"

	if _visual_root != null:
		_visual_root.rotation = Vector3(0.0, atan2(-_facing_dir.x, -_facing_dir.z), 0.0)
	if _animator != null:
		_animator.trigger_slide_tackle(_slide_tackle_duration)

	var start_pos: Vector3 = global_position
	var end_pos: Vector3 = start_pos + _slide_tackle_dir * 2.40
	slide_tackle_started.emit(self, start_pos, end_pos, _slide_tackle_dir)


func _dislodge_and_poke_ball(poke_dir_xz: Vector3, speed_mps: float, tackle_type: String) -> void:
	if _ball == null:
		return
	var flat: Vector3 = Vector3(poke_dir_xz.x, 0.0, poke_dir_xz.z)
	var dir: Vector3 = flat.normalized() if flat.length_squared() > 0.001 else Vector3(0.0, 0.0, attack_dir_z)
	if _user_player != null and _user_player.is_dribbling():
		_user_player.force_lose_possession(0.55)
	for peer: FieldPlayerAI in _peer_ai_agents:
		if peer != self and is_instance_valid(peer) and peer.team_id != team_id and peer.is_dribbling():
			peer.force_lose_possession(0.55)
	var poke_vel: Vector3 = Vector3(dir.x * speed_mps, 0.95 if tackle_type == "SLIDE" else 0.55, dir.z * speed_mps)
	_ball.apply_kick(poke_vel, Vector3.ZERO, 0.30 if tackle_type == "SLIDE" else 0.22)
	tackle_executed.emit(self, _ball.global_position)
	tackle_intercepted_ball.emit(self, tackle_type, _ball.global_position)


func get_facing_direction() -> Vector3:
	return _facing_dir


func _update_celebration_motion(delta: float) -> void:
	_celebration_elapsed += delta
	var target_node: Node3D = _celebration_target_node
	if target_node == null and team_id == "BLUE":
		target_node = _user_player

	var desired_vel: Vector3 = Vector3.ZERO
	var target_face: Vector3 = _celebration_run_dir
	if target_node != null and is_instance_valid(target_node):
		var side_offset: float = 2.05 if role_name == "WING_RIGHT" else -2.05
		var gather_pt: Vector3 = Vector3(
			target_node.global_position.x + side_offset,
			0.0,
			target_node.global_position.z + 1.15
		)
		var to_gather: Vector3 = Vector3(gather_pt.x - global_position.x, 0.0, gather_pt.z - global_position.z)
		var dist_g: float = to_gather.length()
		if dist_g > 0.75:
			var jog_spd: float = clampf(dist_g * 1.15 + 2.2, 2.8, 5.4)
			desired_vel = (to_gather / dist_g) * jog_spd
			target_face = to_gather / dist_g
		else:
			# Arrived beside the scorer — turn warmly toward scorer while jogging lightly in place / cheering
			var to_scorer: Vector3 = Vector3(
				target_node.global_position.x - global_position.x,
				0.0,
				target_node.global_position.z - global_position.z
			)
			if to_scorer.length_squared() > 0.04:
				target_face = to_scorer.normalized()
			desired_vel = Vector3.ZERO
	else:
		desired_vel = _celebration_run_dir * 3.8
		target_face = _celebration_run_dir

	desired_vel += _compute_player_separation_velocity() * 0.75

	var blend: float = 1.0 - exp(-9.0 * delta)
	velocity.x = lerpf(velocity.x, desired_vel.x, blend)
	velocity.z = lerpf(velocity.z, desired_vel.z, blend)
	velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
	move_and_slide()
	_enforce_player_separation()

	var cur_ang: float = atan2(_facing_dir.x, _facing_dir.z)
	var des_ang: float = atan2(target_face.x, target_face.z)
	var next_ang: float = cur_ang + wrapf(des_ang - cur_ang, -PI, PI) * (1.0 - exp(-8.5 * delta))
	_facing_dir = Vector3(sin(next_ang), 0.0, cos(next_ang)).normalized()
	if _visual_root != null:
		# Strictly upright celebration (zero pitch/roll lean)
		_visual_root.rotation = Vector3(0.0, atan2(-_facing_dir.x, -_facing_dir.z), 0.0)

	var horiz_spd: float = Vector3(velocity.x, 0.0, velocity.z).length()
	if _animator != null:
		_animator.update_locomotion(delta, horiz_spd, config.field_run_speed, config.field_sprint_speed, false, 0.0)


func _update_disappointment_motion(delta: float) -> void:
	var to_target: Vector3 = Vector3(
		_disappointment_walk_target.x - global_position.x,
		0.0,
		_disappointment_walk_target.z - global_position.z
	)
	var desired_vel: Vector3 = Vector3.ZERO
	if to_target.length() > 0.85:
		desired_vel = to_target.normalized() * 1.85
	desired_vel += _compute_player_separation_velocity() * 0.85

	var blend: float = 1.0 - exp(-8.0 * delta)
	velocity.x = lerpf(velocity.x, desired_vel.x, blend)
	velocity.z = lerpf(velocity.z, desired_vel.z, blend)
	velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
	move_and_slide()
	_enforce_player_separation()

	var horiz_vel: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	var horiz_spd: float = horiz_vel.length()
	if horiz_spd > 0.25:
		var des_face: Vector3 = horiz_vel / horiz_spd
		var cur_ang: float = atan2(_facing_dir.x, _facing_dir.z)
		var des_ang: float = atan2(des_face.x, des_face.z)
		var next_ang: float = cur_ang + wrapf(des_ang - cur_ang, -PI, PI) * (1.0 - exp(-6.0 * delta))
		_facing_dir = Vector3(sin(next_ang), 0.0, cos(next_ang)).normalized()
		if _visual_root != null:
			_visual_root.rotation = Vector3(0.0, atan2(-_facing_dir.x, -_facing_dir.z), 0.0)

	if _animator != null:
		_animator.update_locomotion(delta, horiz_spd, config.field_run_speed, config.field_sprint_speed, false, 0.0)


func _update_possession(delta: float) -> void:
	var ball_pos: Vector3 = _ball.global_position
	var flat_dist: float = Vector2(ball_pos.x - global_position.x, ball_pos.z - global_position.z).length()
	var ball_low: bool = ball_pos.y <= 0.62
	var ball_speed: float = _ball.linear_velocity.length()

	var user_has_ball: bool = _user_player != null and _user_player.is_dribbling()
	if team_id == "RED" and user_has_ball:
		_carrier_press_timer += delta
	else:
		_carrier_press_timer = 0.0

	if _dribble_cooldown > 0.0 or not ball_low:
		_is_dribbling = false
		return

	if team_id == "BLUE" and user_has_ball:
		_is_dribbling = false
		return

	if team_id == "RED" and user_has_ball:
		_is_dribbling = false
		if _user_player.is_performing_skill_move():
			return
		var user_dist: float = Vector2(
			_user_player.global_position.x - global_position.x,
			_user_player.global_position.z - global_position.z
		).length()
		var user_aiming: bool = _user_player.get_movement_state() == "AIM"
		var horiz_spd: float = Vector3(velocity.x, 0.0, velocity.z).length()
		var to_ball_xz: Vector3 = Vector3(ball_pos.x - global_position.x, 0.0, ball_pos.z - global_position.z)
		var to_ball_dir: Vector3 = to_ball_xz.normalized() if to_ball_xz.length_squared() > 0.01 else _facing_dir

		if _tackle_cooldown <= 0.0:
			# Active FC defense: closes shooting lane and steals/blocks if carrier hesitates charging right in front
			if user_aiming:
				if _user_aim_elapsed >= 1.75 and flat_dist <= 1.38 and user_dist >= 0.88:
					_execute_controlled_tackle()
				return
			# Dynamic Slide Tackle when sprinting straight into an open challenge lane
			if _override_target == Vector3.INF and _carrier_press_timer >= 0.72 and flat_dist >= 1.95 and flat_dist <= 3.15 and user_dist >= 1.65 and horiz_spd >= 5.2 and to_ball_dir.dot(_facing_dir) > 0.76:
				_start_ai_slide_tackle(to_ball_dir)
				return
			# Crisp Standing Tackle inside immediate reach
			if flat_dist <= config.tackle_reach and user_dist >= 0.88:
				_execute_controlled_tackle()
		return

	# Check if a teammate or opponent AI already controls the ball
	for peer: FieldPlayerAI in _peer_ai_agents:
		if peer != self and is_instance_valid(peer) and peer.is_dribbling():
			if peer.team_id == team_id:
				_is_dribbling = false
				return
			elif flat_dist <= config.tackle_reach and _tackle_cooldown <= 0.0:
				var peer_dist: float = Vector2(peer.global_position.x - global_position.x, peer.global_position.z - global_position.z).length()
				if peer_dist >= 0.88:
					_execute_controlled_tackle()
				return

	# Never magnetically trap/brake a freshly blasted high-speed shot (>17.5 m/s) mid-flight
	if not _is_dribbling and ball_speed > 17.5:
		return

	var was_dribbling: bool = _is_dribbling
	var blue_receiving: bool = team_id == "BLUE" and (_through_run_active or _incoming_ground_pass_timer > 0.0)
	var capture_r: float = 1.62 if blue_receiving else 1.32
	if _is_dribbling:
		if flat_dist > 1.85:
			_is_dribbling = false
	elif flat_dist <= capture_r:
		_is_dribbling = true
		if not was_dribbling and team_id == "BLUE":
			# Cushion fast through-ball reception cleanly
			var inc_xz: Vector3 = Vector3(_ball.linear_velocity.x, 0.0, _ball.linear_velocity.z)
			if inc_xz.length() > 6.5:
				var cushioned: Vector3 = Vector3(velocity.x, 0.0, velocity.z) * 0.45 + inc_xz * 0.22
				_ball.linear_velocity = Vector3(cushioned.x, minf(_ball.linear_velocity.y, 0.35), cushioned.z)
			if _through_run_active:
				_through_run_active = false
				_through_run_timer = 0.0
				_wall_pass_delay = 0.14
				through_ball_received.emit(self)
			elif _incoming_ground_pass_timer > 0.0 and _wall_pass_pending:
				_incoming_ground_pass_timer = 0.0
				_wall_pass_delay = 0.22


func _execute_controlled_tackle() -> void:
	_tackle_cooldown = config.tackle_cooldown
	var poke_dir: Vector3 = Vector3(
		clampf(global_position.x * -0.15, -0.35, 0.35),
		0.0,
		attack_dir_z
	).normalized()
	if _animator != null:
		_animator.trigger_standing_tackle(0.38)
	_dislodge_and_poke_ball(poke_dir, 6.8, "STANDING")


func force_lose_possession(cooldown_sec: float = 0.45) -> void:
	_is_dribbling = false
	_dribble_cooldown = maxf(_dribble_cooldown, cooldown_sec)


func _choose_tactical_target() -> Vector3:
	if _override_target != Vector3.INF:
		_state = "DRIBBLE_ATTACK" if _is_dribbling else "SUPPORT_RUN"
		return _override_target

	var ball_pos: Vector3 = _ball.global_position
	var user_pos: Vector3 = _user_player.global_position if _user_player != null else Vector3.ZERO
	var user_vel: Vector3 = Vector3(_user_player.velocity.x, 0.0, _user_player.velocity.z) if _user_player != null else Vector3.ZERO
	var user_has_ball: bool = _user_player != null and _user_player.is_dribbling()

	# Blue explosive sprint onto an active Through Ball!
	if team_id == "BLUE" and _through_run_active and not _is_dribbling:
		_state = "THROUGH_SPRINT"
		var ball_horiz: Vector3 = Vector3(_ball.linear_velocity.x, 0.0, _ball.linear_velocity.z)
		var lead_ball: Vector3 = Vector3(ball_pos.x, 0.0, ball_pos.z) + ball_horiz * 0.24
		var b_dist: float = Vector2(lead_ball.x - global_position.x, lead_ball.z - global_position.z).length()
		if b_dist <= 11.5:
			return Vector3(clampf(lead_ball.x, -25.0, 25.0), 0.0, clampf(lead_ball.z, -40.0, 36.0))
		return _through_run_target

	if _is_dribbling:
		_state = "DRIBBLE_ATTACK"
		if team_id == "BLUE":
			if role_name == "STRIKER":
				var cut_x: float = clampf(minf(global_position.x, -6.5), -14.0, -5.5)
				var cut_z: float = clampf(global_position.z - 8.5, -31.0, 20.0)
				return Vector3(cut_x, 0.0, cut_z)
			var wing_x: float = clampf(maxf(global_position.x, 8.2), 7.5, 14.5)
			var wing_z: float = clampf(global_position.z - 8.0, -32.0, 20.0)
			return Vector3(wing_x, 0.0, wing_z)
		else:
			var atk_x: float = clampf(global_position.x * 0.65, -7.5, 7.5)
			var atk_z: float = clampf(global_position.z + 9.0, -20.0, 34.0)
			return Vector3(atk_x, 0.0, atk_z)

	if team_id == "BLUE":
		# If a ground pass is coming directly toward us, step toward the ball to meet it
		if _incoming_ground_pass_timer > 0.0:
			var bdist: float = Vector2(ball_pos.x - global_position.x, ball_pos.z - global_position.z).length()
			if bdist < 10.5:
				_state = "CHASE_BALL"
				return Vector3(ball_pos.x, 0.0, ball_pos.z)

		# Diagonal attacking runs into space reading user's stride (calling for Through Ball)
		if role_name == "STRIKER":
			_state = "SUPPORT_RUN"
			var diag_x: float = clampf(-7.2 - clampf(user_vel.x * 0.25, -2.5, 2.5) if user_pos.x >= -1.5 else 7.2, -16.0, 16.0)
			var diag_z: float = clampf(minf(user_pos.z, ball_pos.z) - 8.2, -35.0, 18.0)
			return Vector3(diag_x, 0.0, diag_z)

		if user_has_ball:
			_state = "SUPPORT_RUN"
			var flank_sign: float = 1.0 if user_pos.x <= 6.5 else -1.0
			var target_x: float = clampf(flank_sign * (config.support_spacing * 0.88), -17.5, 17.5)
			var target_z: float = clampf(user_pos.z - 10.5, -35.5, 22.0)
			return Vector3(target_x, 0.0, target_z)
		else:
			var my_dist: float = global_position.distance_to(ball_pos)
			var user_dist: float = user_pos.distance_to(ball_pos)
			if my_dist + 1.5 < user_dist:
				_state = "CHASE_BALL"
				return Vector3(ball_pos.x, 0.0, ball_pos.z)
			_state = "SUPPORT_RUN"
			return Vector3(clampf(home_position.x, -16.0, 16.0), 0.0, clampf(ball_pos.z - 6.0, -32.0, 22.0))
	else:
		# RED team: closest defender actively presses & closes shooting lanes; second defender marks passing lane & central axis!
		var is_closest_red: bool = true
		var my_ball_dist: float = global_position.distance_to(ball_pos)
		for peer: FieldPlayerAI in _peer_ai_agents:
			if peer != self and is_instance_valid(peer) and peer.team_id == "RED" and peer.is_active():
				if peer.global_position.distance_to(ball_pos) + 0.35 < my_ball_dist:
					is_closest_red = false
					break

		# Urgent shot-threat interception: when user enters AIM anywhere within shooting range (<= 26m),
		# the closest Red defender sprints immediately onto the ball-to-goal line to close down or block the strike!
		var user_aiming_threat: bool = (
			_user_player != null
			and _user_player.get_movement_state() == "AIM"
			and (user_has_ball or Vector2(ball_pos.x - user_pos.x, ball_pos.z - user_pos.z).length() <= 3.2)
		)
		if is_closest_red and user_aiming_threat and my_ball_dist <= 26.0:
			if not _aim_pressure_active:
				_aim_pressure_active = true
				_aim_pressure_triggered_count += 1
				_aim_pressure_start_dist = Vector2(ball_pos.x - global_position.x, ball_pos.z - global_position.z).length()
			_state = "PRESS_SHOT_BLOCK"
			var goal_center: Vector3 = Vector3(0.0, 0.0, -42.0)
			var ball_to_goal: Vector3 = Vector3(goal_center.x - ball_pos.x, 0.0, goal_center.z - ball_pos.z)
			var goal_dir: Vector3 = ball_to_goal.normalized() if ball_to_goal.length_squared() > 0.04 else Vector3.FORWARD
			# Intercept directly on the line between ball and goal ~1.45m in front of the ball (closing the shot window!)
			var block_pt: Vector3 = Vector3(ball_pos.x, 0.0, ball_pos.z) + goal_dir * 1.45
			block_pt.x = clampf(block_pt.x, -26.0, 26.0)
			block_pt.z = clampf(block_pt.z, -40.5, 36.0)
			return block_pt

		_aim_pressure_active = false

		if is_closest_red and my_ball_dist <= config.press_radius + 14.0:
			var carrier_pos: Vector3 = Vector3.INF
			if user_has_ball:
				carrier_pos = user_pos
			else:
				for peer: FieldPlayerAI in _peer_ai_agents:
					if is_instance_valid(peer) and peer.team_id == "BLUE" and peer.is_dribbling():
						carrier_pos = peer.global_position
						break

			if carrier_pos != Vector3.INF:
				_state = "PRESS_CARRIER"
				var from_carrier: Vector3 = Vector3(global_position.x - carrier_pos.x, 0.0, global_position.z - carrier_pos.z)
				var goal_side: Vector3 = Vector3(0.0 - carrier_pos.x, 0.0, -42.0 - carrier_pos.z)
				var approach_dir: Vector3 = from_carrier.normalized() if from_carrier.length_squared() > 0.04 else Vector3.RIGHT
				var goal_dir: Vector3 = goal_side.normalized() if goal_side.length_squared() > 0.04 else Vector3.FORWARD

				# Phase 3: dynamic closing-down — inside 16m of goal the defender biases harder onto
				# the shooting angle so the shot window closes BEFORE the strike, not after it.
				var goal_weight: float = 0.28
				var carrier_goal_dist: float = goal_side.length()
				if carrier_goal_dist < 16.0:
					goal_weight = lerpf(0.40, 0.28, clampf(carrier_goal_dist / 16.0, 0.0, 1.0))
				var standoff_dir: Vector3 = (approach_dir * (1.0 - goal_weight) + goal_dir * goal_weight).normalized()
				var standoff_pt: Vector3 = carrier_pos + standoff_dir * TACKLE_STANDOFF_DIST
				standoff_pt.y = 0.0
				return standoff_pt

			_state = "CHASE_BALL"
			return Vector3(ball_pos.x, 0.0, ball_pos.z)

		# Phase 3: beaten-recovery goal-side sprint — if the ball carrier has run past the presser,
		# is inside 16m of goal, and this COVER defender is no longer goal-side of the carrier,
		# sprint onto the ball->goal line ~6m out to re-block the shot window (FC recovery defence).
		var cover_carrier: Vector3 = Vector3.INF
		if user_has_ball:
			cover_carrier = user_pos
		else:
			for peer_cb: FieldPlayerAI in _peer_ai_agents:
				if is_instance_valid(peer_cb) and peer_cb.team_id == "BLUE" and peer_cb.is_dribbling():
					cover_carrier = peer_cb.global_position
					break
		if cover_carrier != Vector3.INF and role_name == "COVER":
			var cover_goal: Vector3 = Vector3(0.0, 0.0, -42.0)
			var carrier_goal_dist: float = cover_carrier.distance_to(cover_goal)
			var to_goal_dir: Vector3 = (cover_goal - cover_carrier).normalized() if carrier_goal_dist > 0.01 else Vector3.FORWARD
			var cover_along: float = (Vector3(global_position.x, 0.0, global_position.z) - cover_carrier).dot(to_goal_dir)
			if carrier_goal_dist < 16.0 and cover_along < 1.0:
				_state = "RECOVER_COVER"
				var recovery_pt: Vector3 = cover_goal + (cover_carrier - cover_goal).normalized() * 6.0
				recovery_pt.x = clampf(recovery_pt.x, -14.0, 14.0)
				recovery_pt.z = clampf(recovery_pt.z, -41.0, 10.0)
				recovery_pt.y = 0.0
				return recovery_pt

		# Second Red defender (COVER / RED_WING): mark passing lane to most dangerous open Blue runner goal-side + guard central axis
		_state = "MARK_LANE"
		var goal_pos: Vector3 = Vector3(0.0, 0.0, -40.0)
		var danger_blue: FieldPlayerAI = _find_most_dangerous_blue_runner()
		if role_name == "COVER" and danger_blue != null:
			var lane_mid: Vector3 = ball_pos.lerp(danger_blue.global_position, 0.50)
			var central_bias: Vector3 = lane_mid.lerp(goal_pos, 0.42)
			central_bias.x = clampf(central_bias.x * 0.72, -13.0, 13.0)
			central_bias.z = clampf(minf(central_bias.z, ball_pos.z - 5.2), -36.5, 16.0)
			central_bias.y = 0.0
			return central_bias

		var cover_pos: Vector3 = ball_pos.lerp(goal_pos, 0.40 if role_name == "COVER" else 0.28)
		var lateral_shade: float = -4.5 if role_name == "RED_WING" else (3.6 if ball_pos.x <= 0.0 else -3.6)
		cover_pos.x = clampf(cover_pos.x + lateral_shade, -18.0, 18.0)
		cover_pos.z = clampf(cover_pos.z, -35.0, 18.0)
		cover_pos.y = 0.0
		return cover_pos


func _find_most_dangerous_blue_runner() -> FieldPlayerAI:
	var best: FieldPlayerAI = null
	var best_z: float = 999.0
	for peer: FieldPlayerAI in _peer_ai_agents:
		if is_instance_valid(peer) and peer.team_id == "BLUE" and peer.is_active() and not peer.is_dribbling():
			if peer.global_position.z < best_z:
				best_z = peer.global_position.z
				best = peer
	return best


func _update_desmarque_chevron(delta: float) -> void:
	if _chevron_root == null:
		return
	if team_id != "BLUE" or not _active or _match_frozen or _is_dribbling or _state == "CELEBRATE" or _state == "DISAPPOINTED":
		_calling_for_through_ball = false
		_chevron_root.visible = false
		return

	var user_has_ball: bool = _user_player != null and _user_player.is_dribbling()
	var is_open_run: bool = false
	if _through_run_active:
		is_open_run = true
	elif user_has_ball and _user_player != null:
		var ahead_of_user: bool = global_position.z <= _user_player.global_position.z + 2.5
		var dist_from_user: float = Vector2(global_position.x - _user_player.global_position.x, global_position.z - _user_player.global_position.z).length()
		var nearest_red: float = 99.0
		for peer: FieldPlayerAI in _peer_ai_agents:
			if is_instance_valid(peer) and peer.team_id == "RED" and peer.is_active():
				var rd: float = Vector2(peer.global_position.x - global_position.x, peer.global_position.z - global_position.z).length()
				nearest_red = minf(nearest_red, rd)
		is_open_run = ahead_of_user and dist_from_user >= 4.0 and dist_from_user <= 26.0 and nearest_red >= 2.8

	_calling_for_through_ball = is_open_run
	_chevron_root.visible = is_open_run
	if is_open_run:
		_chevron_bob_phase = fmod(_chevron_bob_phase + delta * 6.5, TAU)
		_chevron_root.position.y = 2.34 + sin(_chevron_bob_phase) * 0.08
		_chevron_root.rotation.y = fmod(_chevron_root.rotation.y + delta * 2.2, TAU)


func _evaluate_ball_carrier_actions(delta: float) -> void:
	if _pass_cooldown > 0.0:
		return

	if team_id == "BLUE":
		if _pending_requested_pass:
			_pending_requested_pass = false
			_wall_pass_pending = false
			_execute_pass_to_user(_pending_requested_cross)
			return
		# Automatic crisp one-two wall pass ("pared") after receiving a through ball or give-and-go!
		if _wall_pass_pending and _user_player != null:
			_wall_pass_delay = maxf(0.0, _wall_pass_delay - delta)
			if _wall_pass_delay <= 0.0:
				_wall_pass_pending = false
				_execute_wall_pass_to_user()
			return
		if global_position.z <= -27.5 and _user_player != null:
			var user_in_box: bool = _user_player.global_position.z <= -25.5
			_execute_pass_to_user(user_in_box)
			return
	else:
		var target_goal_z: float = 42.0
		var dist_to_goal: float = Vector2(global_position.x, target_goal_z - global_position.z).length()
		if dist_to_goal <= config.ai_shot_range and global_position.z >= 14.0:
			_execute_ai_shot_on_goal(target_goal_z)


func _execute_wall_pass_to_user() -> void:
	if _ball == null or _user_player == null:
		return
	_is_dribbling = false
	_dribble_cooldown = 0.65
	_pass_cooldown = 1.15
	_state = "WALL_PASS"

	var user_pos: Vector3 = _user_player.global_position
	var user_vel: Vector3 = Vector3(_user_player.velocity.x, 0.0, _user_player.velocity.z)
	var origin: Vector3 = _ball.global_position
	var dist: float = origin.distance_to(user_pos)
	var travel_t: float = clampf(dist / maxf(config.pass_speed + 1.5, 10.0), 0.22, 0.90)
	# Crisp return pass right onto #10's stride toward the edge of the penalty box
	var lead_pt: Vector3 = user_pos + user_vel * (travel_t * 0.40) + Vector3(0.0, 0.12, -0.75)
	var flat_dir: Vector3 = Vector3(lead_pt.x - origin.x, 0.0, lead_pt.z - origin.z)
	if flat_dir.length_squared() < 0.01:
		flat_dir = Vector3.FORWARD
	else:
		flat_dir = flat_dir.normalized()

	var speed: float = clampf(dist / maxf(travel_t, 0.25) * 1.15, 12.2, config.pass_speed + 2.0)
	var launch_vel: Vector3 = Vector3(flat_dir.x * speed, 0.88, flat_dir.z * speed)
	_facing_dir = flat_dir
	if _visual_root != null:
		_visual_root.rotation = Vector3(0.0, atan2(-_facing_dir.x, -_facing_dir.z), 0.0)
	_ball.apply_kick(launch_vel, Vector3.ZERO, 0.32)
	if _animator != null:
		_animator.trigger_kick_profile(0.54, 0.0, "FINESSE")
	ball_passed.emit(self, false, launch_vel)
	wall_pass_returned.emit(self, launch_vel)


func _execute_pass_to_user(aerial_cross: bool) -> void:
	if _ball == null or _user_player == null:
		return
	_is_dribbling = false
	_dribble_cooldown = 0.65
	_pass_cooldown = 1.25
	_state = "PASS_TO_TARGET"

	var user_pos: Vector3 = _user_player.global_position
	var user_vel: Vector3 = Vector3(_user_player.velocity.x, 0.0, _user_player.velocity.z)
	var origin: Vector3 = _ball.global_position

	if aerial_cross:
		var ftime: float = config.cross_flight_time
		var lead_target: Vector3 = user_pos + user_vel * (ftime * 0.45) + Vector3(0.0, 2.05, -0.6)
		lead_target.x = clampf(lead_target.x, -12.0, 12.0)
		lead_target.z = clampf(lead_target.z, -36.0, 36.0)
		var spin: Vector3 = Vector3(0.0, -14.0 if origin.x >= lead_target.x else 14.0, 0.0)
		var vel: Vector3 = _solve_ballistic_pass(origin, lead_target, ftime, spin)
		_facing_dir = Vector3(vel.x, 0.0, vel.z).normalized()
		_ball.apply_kick(vel, spin, 0.34)
		if _animator != null:
			_animator.trigger_kick(0.65, -0.4)
		ball_passed.emit(self, true, vel)
	else:
		var dist: float = origin.distance_to(user_pos)
		var travel_t: float = clampf(dist / maxf(config.pass_speed, 8.0), 0.25, 1.05)
		var lead_pt: Vector3 = user_pos + user_vel * (travel_t * 0.42) + Vector3(0.0, 0.14, -0.5)
		var flat_dir: Vector3 = Vector3(lead_pt.x - origin.x, 0.0, lead_pt.z - origin.z)
		if flat_dir.length_squared() < 0.01:
			flat_dir = Vector3.FORWARD
		else:
			flat_dir = flat_dir.normalized()
		var speed: float = clampf(dist / maxf(travel_t, 0.28) * 1.12, 11.5, config.pass_speed)
		var launch_vel: Vector3 = Vector3(flat_dir.x * speed, 1.05, flat_dir.z * speed)
		_facing_dir = flat_dir
		_ball.apply_kick(launch_vel, Vector3.ZERO, 0.28)
		if _animator != null:
			_animator.trigger_kick(0.50, 0.0)
		ball_passed.emit(self, false, launch_vel)


func _execute_ai_shot_on_goal(goal_z: float) -> void:
	if _ball == null:
		return
	_is_dribbling = false
	_dribble_cooldown = 0.75
	_pass_cooldown = 1.6
	_state = "SHOOT_ON_GOAL"

	var origin: Vector3 = _ball.global_position
	var corner_x: float = -2.2 if global_position.x > 0.0 else 2.2
	var target: Vector3 = Vector3(corner_x, 1.45, goal_z)
	var dist: float = origin.distance_to(target)
	var flight_t: float = clampf(dist / maxf(config.ai_shot_speed, 14.0), 0.45, 1.35)
	var spin: Vector3 = Vector3(0.0, 14.0 if corner_x < 0.0 else -14.0, 0.0)
	var vel: Vector3 = _solve_ballistic_pass(origin, target, flight_t, spin)
	_facing_dir = Vector3(vel.x, 0.0, vel.z).normalized()
	_ball.apply_kick(vel, spin, 0.78)
	if _animator != null:
		_animator.trigger_kick(0.85, 0.35)
	ball_shot.emit(self, vel)


func _solve_ballistic_pass(origin: Vector3, target_point: Vector3, flight_time: float, spin_rad_s: Vector3) -> Vector3:
	var t_flight: float = maxf(flight_time, 0.30)
	var grav: Vector3 = BallTrajectorySolver.get_gravity_vector(_ball.config)
	var vel: Vector3 = (target_point - origin - 0.5 * grav * t_flight * t_flight) / t_flight
	var dt: float = BallTrajectorySolver.get_fixed_dt()
	for _i: int in range(4):
		var sim: BallTrajectorySolver.TrajectoryResult = BallTrajectorySolver.simulate_trajectory(
			origin, vel, spin_rad_s, _ball.config, t_flight + dt * 2.0, dt, -10.0, null, 0
		)
		var reached: Vector3 = BallTrajectorySolver.sample_position_at_time(sim, t_flight)
		vel += (target_point - reached) / t_flight
	return vel


func _compute_player_separation_velocity() -> Vector3:
	var push_total: Vector3 = Vector3.ZERO
	if _user_player != null and is_instance_valid(_user_player):
		push_total += _single_body_push(_user_player.global_position, SOFT_PUSH_RADIUS, 7.6)
	for peer: FieldPlayerAI in _peer_ai_agents:
		if peer != self and is_instance_valid(peer) and peer.is_active():
			push_total += _single_body_push(peer.global_position, SOFT_PUSH_RADIUS, 7.4)
	var gks: Array[Node] = get_tree().get_nodes_in_group("goalkeeper")
	for gk_node: Node in gks:
		if gk_node is CharacterBody3D:
			var gk: CharacterBody3D = gk_node as CharacterBody3D
			if gk.visible:
				push_total += _single_body_push(gk.global_position, SOFT_PUSH_RADIUS * 0.95, 7.4)
	if push_total.length() > 9.5:
		push_total = push_total.normalized() * 9.5
	return push_total


func _single_body_push(other_pos: Vector3, radius_m: float, strength: float) -> Vector3:
	var diff: Vector3 = Vector3(global_position.x - other_pos.x, 0.0, global_position.z - other_pos.z)
	var d: float = diff.length()
	if d >= radius_m:
		return Vector3.ZERO
	var dir: Vector3 = (diff / d) if d > 0.001 else Vector3(1.0, 0.0, 0.0)
	var w: float = clampf((radius_m - d) / maxf(radius_m - MIN_BODY_SEPARATION, 0.15), 0.0, 1.65)
	return dir * (w * strength)


func _enforce_player_separation() -> void:
	# Hard symmetric body-separation floor across User, AI teammates/rivals, and Goalkeepers (zero clipping!)
	if _user_player != null and is_instance_valid(_user_player):
		_separate_from_body(_user_player, 1.0)

	for peer: FieldPlayerAI in _peer_ai_agents:
		if peer != self and is_instance_valid(peer) and peer.is_active():
			_separate_from_body(peer, 0.58)

	var gks: Array[Node] = get_tree().get_nodes_in_group("goalkeeper")
	for gk_node: Node in gks:
		if gk_node is CharacterBody3D:
			var gk: CharacterBody3D = gk_node as CharacterBody3D
			if gk.visible:
				_separate_from_body(gk, 1.0)


func _separate_from_body(other: CharacterBody3D, share: float) -> void:
	var diff: Vector3 = Vector3(global_position.x - other.global_position.x, 0.0, global_position.z - other.global_position.z)
	var d: float = diff.length()
	if d >= MIN_BODY_SEPARATION:
		return
	var push_dir: Vector3 = (diff / d) if d > 0.001 else Vector3(1.0, 0.0, 0.0)
	var pen: float = (MIN_BODY_SEPARATION - d) * share
	global_position.x = clampf(global_position.x + push_dir.x * pen, -30.5, 30.5)
	global_position.z = clampf(global_position.z + push_dir.z * pen, -44.5, 44.5)
	var inward: float = Vector3(velocity.x, 0.0, velocity.z).dot(-push_dir)
	if inward > 0.0:
		velocity.x += push_dir.x * inward
		velocity.z += push_dir.z * inward


func _steer_along_nav(delta: float, world_target: Vector3, wants_sprint: bool) -> void:
	var clamped_target: Vector3 = Vector3(
		clampf(world_target.x, -29.5, 29.5),
		0.0,
		clampf(world_target.z, -40.5, 40.5)
	)
	var next_wp: Vector3 = clamped_target
	if _nav_agent != null:
		var nav_map: RID = _nav_agent.get_navigation_map()
		if nav_map.is_valid() and NavigationServer3D.map_get_iteration_id(nav_map) > 0:
			if _nav_repath_timer <= 0.0:
				_nav_repath_timer = 0.14
				_nav_agent.target_position = clamped_target
			if not _nav_agent.is_navigation_finished():
				var candidate: Vector3 = _nav_agent.get_next_path_position()
				if candidate.distance_squared_to(global_position) > 0.04:
					next_wp = candidate

	var to_wp: Vector3 = Vector3(next_wp.x - global_position.x, 0.0, next_wp.z - global_position.z)
	var dist_to_goal_pt: float = Vector2(clamped_target.x - global_position.x, clamped_target.z - global_position.z).length()
	var desired_vel: Vector3 = Vector3.ZERO
	if dist_to_goal_pt > 0.30 and to_wp.length_squared() > 0.01:
		var dir: Vector3 = to_wp.normalized()
		var max_spd: float = config.field_sprint_speed if wants_sprint else config.field_run_speed
		if _state == "THROUGH_SPRINT" or _state == "PRESS_SHOT_BLOCK":
			max_spd *= 1.15
		if _is_dribbling:
			max_spd *= 0.88
		var brake_radius: float = 1.05 if _state == "PRESS_SHOT_BLOCK" else 2.2
		var slow_r: float = clampf(dist_to_goal_pt / brake_radius, 0.28, 1.0)
		desired_vel = dir * (max_spd * slow_r)

	# Smooth personal-space push-out keeps physical contests clean and prevents body overlap
	desired_vel += _compute_player_separation_velocity()

	# If pressing the user and already within realistic tackling distance (<= 1.06m), brake inward surge cleanly
	if _state == "PRESS_CARRIER" and _user_player != null:
		var to_user: Vector3 = Vector3(_user_player.global_position.x - global_position.x, 0.0, _user_player.global_position.z - global_position.z)
		var udist: float = to_user.length()
		if udist <= TACKLE_STANDOFF_DIST and udist > 0.01:
			var udir: Vector3 = to_user / udist
			var inward_v: float = desired_vel.dot(udir)
			if inward_v > 0.0:
				desired_vel -= udir * inward_v

	var blend: float = 1.0 - exp(-config.field_acceleration * delta)
	velocity.x = lerpf(velocity.x, desired_vel.x, blend)
	velocity.z = lerpf(velocity.z, desired_vel.z, blend)
	velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
	move_and_slide()
	_enforce_player_separation()

	var horiz_vel: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	var horiz_spd: float = horiz_vel.length()
	var turn_bank: float = 0.0
	var desired_face: Vector3 = _facing_dir
	if horiz_spd > 0.35:
		desired_face = horiz_vel / horiz_spd
	elif _ball != null:
		var to_b: Vector3 = Vector3(_ball.global_position.x - global_position.x, 0.0, _ball.global_position.z - global_position.z)
		if to_b.length_squared() > 0.05:
			desired_face = to_b.normalized()

	var cur_ang: float = atan2(_facing_dir.x, _facing_dir.z)
	var des_ang: float = atan2(desired_face.x, desired_face.z)
	var ang_diff: float = wrapf(des_ang - cur_ang, -PI, PI)
	# Sprint 12: tight cuts while jogging, wider inertial arcs while sprinting (matches user player feel)
	var speed_ratio_ai: float = clampf(horiz_spd / maxf(config.field_sprint_speed, 0.1), 0.0, 1.0)
	var turn_rate_ai: float = config.field_turn_speed * lerpf(
		config.field_turn_rate_jog_multiplier,
		config.field_turn_rate_sprint_multiplier,
		speed_ratio_ai
	)
	var next_ang: float = cur_ang + ang_diff * LocomotionSmoothing.frame_blend(turn_rate_ai, delta)
	_facing_dir = Vector3(sin(next_ang), 0.0, cos(next_ang)).normalized()
	# Smoothed angular velocity drives proportional body banking (identical to user player, zero jitter)
	var raw_ang_vel_ai: float = wrapf(next_ang - cur_ang, -PI, PI) / maxf(delta, 0.001)
	_ang_vel_smooth = lerpf(
		_ang_vel_smooth,
		raw_ang_vel_ai,
		LocomotionSmoothing.frame_blend(config.field_bank_response_rate, delta)
	)
	turn_bank = LocomotionSmoothing.compute_bank(
		_ang_vel_smooth,
		speed_ratio_ai,
		config.field_bank_gain,
		config.field_bank_max_rad
	)

	if _visual_root != null:
		_visual_root.rotation = Vector3(0.0, atan2(-_facing_dir.x, -_facing_dir.z), 0.0)

	if _animator != null:
		_animator.update_locomotion(
			delta,
			horiz_spd,
			config.field_run_speed,
			config.field_sprint_speed,
			wants_sprint and horiz_spd > config.field_run_speed * 0.9,
			turn_bank
		)


func _apply_ai_dribble_force() -> void:
	if _ball == null:
		return
	var anchor: Vector3 = global_position + _facing_dir * 0.92
	anchor.y = _ball.get_radius()
	var pos_err: Vector3 = anchor - _ball.global_position
	pos_err.y = 0.0
	var rel_vel: Vector3 = _ball.linear_velocity - velocity
	rel_vel.y = 0.0
	var force: Vector3 = pos_err * 30.0 - rel_vel * 7.0
	if force.length() > 36.0:
		force = force.normalized() * 36.0
	_ball.apply_dribble_force(force, true)


func is_dribbling() -> bool:
	return _is_dribbling


func is_active() -> bool:
	return _active


func get_ai_state() -> String:
	return _state
