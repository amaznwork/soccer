class_name FieldPlayerAI
extends CharacterBody3D
## Tactical 3v3 Recast NavigationAgent3D outfield AI for Blue teammates and Red opponents.

signal ball_passed(passer: FieldPlayerAI, is_aerial_cross: bool, launch_velocity: Vector3)
signal ball_shot(shooter: FieldPlayerAI, launch_velocity: Vector3)
signal tackle_executed(tackler: FieldPlayerAI, ball_pos: Vector3)

const DEFAULT_AI_CONFIG_PATH: String = "res://resources/tuning/default_ai_config.tres"
const GRAVITY: float = 24.0

@export var config: AIConfig
@export var team_id: String = "RED" # "BLUE" or "RED"
@export var role_name: String = "PRESSER" # "WING_RIGHT" | "PRESSER" | "COVER"
@export var home_position: Vector3 = Vector3(0.0, 0.0, -10.0)
@export var attack_dir_z: float = 1.0 # -1.0 for BLUE (-> NorthGoal -42), +1.0 for RED (-> SouthGoal +42)

@onready var _visual_root: Node3D = $VisualRoot as Node3D
@onready var _animator: PlayerProceduralAnimator = $ProceduralAnimator as PlayerProceduralAnimator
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
var _tackle_cooldown: float = 0.0
var _pass_cooldown: float = 0.0
var _decision_timer: float = 0.0
var _nav_repath_timer: float = 0.0
var _pending_requested_pass: bool = false
var _pending_requested_cross: bool = false
var _override_target: Vector3 = Vector3.INF


func _ready() -> void:
	add_to_group("ai_field_player")
	if config == null:
		config = load(DEFAULT_AI_CONFIG_PATH) as AIConfig
	if _nav_agent != null:
		_nav_agent.path_desired_distance = 0.65
		_nav_agent.target_desired_distance = 0.60
		_nav_agent.radius = 0.45
		_nav_agent.max_speed = config.field_sprint_speed if config != null else 8.4
	_facing_dir = Vector3(0.0, 0.0, attack_dir_z).normalized()
	apply_team_kit(team_id)


func set_references(ball: SoccerBall, user_player: PlayerController, peers: Array[FieldPlayerAI]) -> void:
	_ball = ball
	_user_player = user_player
	_peer_ai_agents = peers


func configure_agent(p_team_id: String, p_role_name: String, p_home_pos: Vector3, p_attack_dir_z: float) -> void:
	team_id = p_team_id
	role_name = p_role_name
	home_position = p_home_pos
	attack_dir_z = p_attack_dir_z
	_facing_dir = Vector3(0.0, 0.0, attack_dir_z).normalized()
	apply_team_kit(team_id)
	reset_to_home()


func set_active(enabled: bool) -> void:
	_active = enabled
	visible = enabled
	set_physics_process(enabled)
	var col: CollisionShape3D = get_node_or_null("AIPlayerCollider") as CollisionShape3D
	if col != null:
		col.disabled = not enabled


func set_match_frozen(frozen: bool) -> void:
	_match_frozen = frozen
	if frozen:
		velocity = Vector3.ZERO
		_is_dribbling = false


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
	_state = "IDLE"
	_facing_dir = Vector3(0.0, 0.0, attack_dir_z).normalized()
	if _visual_root != null:
		_visual_root.rotation.y = atan2(-_facing_dir.x, -_facing_dir.z)
	if _animator != null:
		_animator.stop_celebration()


func trigger_celebration(duration_sec: float = 2.0) -> void:
	_state = "CELEBRATE"
	_is_dribbling = false
	velocity = Vector3.ZERO
	if _animator != null:
		_animator.trigger_celebration(duration_sec)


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
	var is_red: bool = (p_team_id == "RED")
	var primary_col: Color = Color(0.84, 0.12, 0.16) if is_red else Color(0.09, 0.34, 0.86)
	var stripe_col: Color = Color(0.56, 0.06, 0.10) if is_red else Color(0.05, 0.20, 0.58)
	var accent_col: Color = Color(0.98, 0.98, 1.0) if is_red else Color(0.98, 0.78, 0.14)
	var shorts_col: Color = Color(0.94, 0.95, 0.98) if is_red else Color(0.06, 0.11, 0.24)
	var sock_band_col: Color = Color(0.84, 0.12, 0.16) if is_red else Color(0.09, 0.34, 0.86)
	var boot_col: Color = Color(0.14, 0.16, 0.22) if is_red else Color(0.99, 0.66, 0.08)

	var torso_mesh: MeshInstance3D = get_node_or_null("VisualRoot/PelvisPivot/TorsoPivot/JerseyTorsoMesh") as MeshInstance3D
	if torso_mesh != null and torso_mesh.material_override is ShaderMaterial:
		var smat: ShaderMaterial = (torso_mesh.material_override as ShaderMaterial).duplicate() as ShaderMaterial
		smat.set_shader_parameter("primary_color", primary_col)
		smat.set_shader_parameter("stripe_color", stripe_col)
		smat.set_shader_parameter("accent_color", accent_col)
		smat.set_shader_parameter("number_color", Color(0.98, 0.99, 1.0))
		torso_mesh.material_override = smat

	var mat_primary: StandardMaterial3D = StandardMaterial3D.new()
	mat_primary.albedo_color = primary_col
	mat_primary.roughness = 0.56
	for sp: String in PackedStringArray([
		"VisualRoot/PelvisPivot/TorsoPivot/ShoulderYokeMesh",
		"VisualRoot/PelvisPivot/TorsoPivot/LeftArmPivot/LeftShoulderCap",
		"VisualRoot/PelvisPivot/TorsoPivot/LeftArmPivot/LeftSleeve",
		"VisualRoot/PelvisPivot/TorsoPivot/RightArmPivot/RightShoulderCap",
		"VisualRoot/PelvisPivot/TorsoPivot/RightArmPivot/RightSleeve",
	]):
		var m: MeshInstance3D = get_node_or_null(sp) as MeshInstance3D
		if m != null:
			m.material_override = mat_primary

	var mat_shorts: StandardMaterial3D = StandardMaterial3D.new()
	mat_shorts.albedo_color = shorts_col
	mat_shorts.roughness = 0.62
	for hp: String in PackedStringArray([
		"VisualRoot/PelvisPivot/ShortsHipMesh",
		"VisualRoot/PelvisPivot/LeftLegPivot/LeftShortLeg",
		"VisualRoot/PelvisPivot/RightLegPivot/RightShortLeg",
	]):
		var hm: MeshInstance3D = get_node_or_null(hp) as MeshInstance3D
		if hm != null:
			hm.material_override = mat_shorts

	var mat_sock_band: StandardMaterial3D = StandardMaterial3D.new()
	mat_sock_band.albedo_color = sock_band_col
	mat_sock_band.roughness = 0.58
	for sbp: String in PackedStringArray([
		"VisualRoot/PelvisPivot/LeftLegPivot/LeftKneePivot/LeftSockBand",
		"VisualRoot/PelvisPivot/RightLegPivot/RightKneePivot/RightSockBand",
	]):
		var sbm: MeshInstance3D = get_node_or_null(sbp) as MeshInstance3D
		if sbm != null:
			sbm.material_override = mat_sock_band

	var mat_boot: StandardMaterial3D = StandardMaterial3D.new()
	mat_boot.albedo_color = boot_col
	mat_boot.roughness = 0.34
	mat_boot.metallic = 0.16
	for bp: String in PackedStringArray([
		"VisualRoot/PelvisPivot/LeftLegPivot/LeftKneePivot/LeftBootUpper",
		"VisualRoot/PelvisPivot/RightLegPivot/RightKneePivot/RightBootUpper",
	]):
		var bm: MeshInstance3D = get_node_or_null(bp) as MeshInstance3D
		if bm != null:
			bm.material_override = mat_boot


func _physics_process(delta: float) -> void:
	if not _active or config == null:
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

	if _match_frozen or _state == "CELEBRATE":
		velocity.x *= exp(-12.0 * delta)
		velocity.z *= exp(-12.0 * delta)
		velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
		move_and_slide()
		if _animator != null:
			_animator.update_locomotion(delta, 0.0, config.field_run_speed, config.field_sprint_speed, false, 0.0)
		return

	if _ball == null:
		return

	# 1. Check ball capture / dribble state
	_update_possession(delta)

	# 2. Decide tactical state & navigation target
	var target_pos: Vector3 = _choose_tactical_target()
	var wants_sprint: bool = (_state == "CHASE_BALL" or _state == "PRESS_CARRIER" or _state == "DRIBBLE_ATTACK")

	# 3. Execute pass / cross / shot when carrying ball in tactical window
	if _is_dribbling:
		_evaluate_ball_carrier_actions()

	# 4. Steer cleanly along Recast NavigationAgent3D path
	_steer_along_nav(delta, target_pos, wants_sprint)

	# 5. Apply soft magnetic dribble force if still possessing after action check
	if _is_dribbling:
		_apply_ai_dribble_force()


func _update_possession(_delta: float) -> void:
	var ball_pos: Vector3 = _ball.global_position
	var flat_dist: float = Vector2(ball_pos.x - global_position.x, ball_pos.z - global_position.z).length()
	var ball_low: bool = ball_pos.y <= 0.62

	# Respect user possession unless a Red opponent executes a fair controlled tackle!
	var user_has_ball: bool = _user_player != null and _user_player.is_dribbling()
	if _dribble_cooldown > 0.0 or not ball_low:
		_is_dribbling = false
		return

	if team_id == "BLUE" and user_has_ball:
		_is_dribbling = false
		return

	if team_id == "RED" and user_has_ball:
		_is_dribbling = false
		if flat_dist <= config.tackle_reach and _tackle_cooldown <= 0.0:
			_execute_controlled_tackle()
		return

	# Check if a teammate AI already controls the ball
	for peer: FieldPlayerAI in _peer_ai_agents:
		if peer != self and is_instance_valid(peer) and peer.is_dribbling():
			if peer.team_id == team_id:
				_is_dribbling = false
				return
			elif flat_dist <= config.tackle_reach and _tackle_cooldown <= 0.0:
				_execute_controlled_tackle()
				return

	if _is_dribbling:
		if flat_dist > 1.85:
			_is_dribbling = false
	elif flat_dist <= 1.32:
		_is_dribbling = true


func _execute_controlled_tackle() -> void:
	_tackle_cooldown = config.tackle_cooldown
	var poke_dir: Vector3 = Vector3(
		clampf(global_position.x * -0.15, -0.35, 0.35),
		0.12,
		attack_dir_z
	).normalized()
	if _user_player != null and _user_player.is_dribbling():
		_user_player.force_lose_possession(0.45)
	for peer: FieldPlayerAI in _peer_ai_agents:
		if peer != self and is_instance_valid(peer) and peer.team_id != team_id and peer.is_dribbling():
			peer.force_lose_possession(0.45)
	_ball.apply_kick(poke_dir * 6.8, Vector3.ZERO, 0.22)
	if _animator != null:
		_animator.trigger_kick(0.45, 0.0)
	tackle_executed.emit(self, _ball.global_position)


func force_lose_possession(cooldown_sec: float = 0.45) -> void:
	_is_dribbling = false
	_dribble_cooldown = maxf(_dribble_cooldown, cooldown_sec)


func _choose_tactical_target() -> Vector3:
	if _override_target != Vector3.INF:
		_state = "DRIBBLE_ATTACK" if _is_dribbling else "SUPPORT_RUN"
		return _override_target

	var ball_pos: Vector3 = _ball.global_position
	var user_pos: Vector3 = _user_player.global_position if _user_player != null else Vector3.ZERO
	var user_has_ball: bool = _user_player != null and _user_player.is_dribbling()

	if _is_dribbling:
		_state = "DRIBBLE_ATTACK"
		if team_id == "BLUE":
			# Surge down right wing toward crossing zone near rival penalty box
			var wing_x: float = clampf(maxf(global_position.x, 9.2), 8.5, 14.5)
			var wing_z: float = clampf(global_position.z - 8.5, -31.0, 20.0)
			return Vector3(wing_x, 0.0, wing_z)
		else:
			# Red carrier attacks SouthGoal (+42)
			var atk_x: float = clampf(global_position.x * 0.65, -7.5, 7.5)
			var atk_z: float = clampf(global_position.z + 9.0, -20.0, 34.0)
			return Vector3(atk_x, 0.0, atk_z)

	if team_id == "BLUE":
		if user_has_ball:
			_state = "SUPPORT_RUN"
			# Smart overlapping run on the opposite wing ahead of user
			var flank_sign: float = 1.0 if user_pos.x <= 2.0 else -1.0
			var target_x: float = clampf(flank_sign * config.support_spacing, -18.0, 18.0)
			var target_z: float = clampf(user_pos.z - 9.5, -33.0, 24.0)
			return Vector3(target_x, 0.0, target_z)
		else:
			# Chase loose ball if significantly closer than user, else support run
			var my_dist: float = global_position.distance_to(ball_pos)
			var user_dist: float = user_pos.distance_to(ball_pos)
			if my_dist + 1.5 < user_dist:
				_state = "CHASE_BALL"
				return Vector3(ball_pos.x, 0.0, ball_pos.z)
			_state = "SUPPORT_RUN"
			return Vector3(clampf(home_position.x, -16.0, 16.0), 0.0, clampf(ball_pos.z - 5.5, -31.0, 22.0))
	else:
		# RED team: closest Red field player presses/chases; second Red player covers defensive channel
		var is_closest_red: bool = true
		var my_ball_dist: float = global_position.distance_to(ball_pos)
		for peer: FieldPlayerAI in _peer_ai_agents:
			if peer != self and is_instance_valid(peer) and peer.team_id == "RED" and peer.is_active():
				if peer.global_position.distance_to(ball_pos) + 0.35 < my_ball_dist:
					is_closest_red = false
					break

		if is_closest_red and my_ball_dist <= config.press_radius + 14.0:
			_state = "PRESS_CARRIER" if (user_has_ball or _any_blue_dribbling()) else "CHASE_BALL"
			return Vector3(ball_pos.x, 0.0, ball_pos.z)

		# Cover defender stays smartly between ball and NorthGoal (-42.0)
		_state = "SUPPORT_RUN"
		var goal_pos: Vector3 = Vector3(0.0, 0.0, -40.0)
		var cover_pos: Vector3 = ball_pos.lerp(goal_pos, 0.42)
		var lateral_shade: float = -3.8 if ball_pos.x > 0.0 else 3.8
		cover_pos.x = clampf(cover_pos.x + lateral_shade, -16.0, 16.0)
		cover_pos.z = clampf(cover_pos.z, -35.0, 18.0)
		cover_pos.y = 0.0
		return cover_pos


func _any_blue_dribbling() -> bool:
	for peer: FieldPlayerAI in _peer_ai_agents:
		if is_instance_valid(peer) and peer.team_id == "BLUE" and peer.is_dribbling():
			return true
	return false


func _evaluate_ball_carrier_actions() -> void:
	if _pass_cooldown > 0.0:
		return

	if team_id == "BLUE":
		if _pending_requested_pass:
			_pending_requested_pass = false
			_execute_pass_to_user(_pending_requested_cross)
			return
		# Auto-deliver a crisp pass/cross once deep on the wing near rival penalty area
		if global_position.z <= -27.5 and _user_player != null:
			var user_in_box: bool = _user_player.global_position.z <= -25.5
			_execute_pass_to_user(user_in_box)
			return
	else:
		# RED team shoots toward SouthGoal (+42) when within ai_shot_range
		var target_goal_z: float = 42.0
		var dist_to_goal: float = Vector2(global_position.x, target_goal_z - global_position.z).length()
		if dist_to_goal <= config.ai_shot_range and global_position.z >= 14.0:
			_execute_ai_shot_on_goal(target_goal_z)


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
		# Crisp ground pass leading slightly ahead of user's stride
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
	if dist_to_goal_pt > 0.45 and to_wp.length_squared() > 0.01:
		var dir: Vector3 = to_wp.normalized()
		var max_spd: float = config.field_sprint_speed if wants_sprint else config.field_run_speed
		if _is_dribbling:
			max_spd *= 0.88
		var slow_r: float = clampf(dist_to_goal_pt / 2.2, 0.25, 1.0)
		desired_vel = dir * (max_spd * slow_r)

	var blend: float = 1.0 - exp(-config.field_acceleration * delta)
	velocity.x = lerpf(velocity.x, desired_vel.x, blend)
	velocity.z = lerpf(velocity.z, desired_vel.z, blend)
	velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
	move_and_slide()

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
	var next_ang: float = cur_ang + ang_diff * (1.0 - exp(-config.field_turn_speed * delta))
	_facing_dir = Vector3(sin(next_ang), 0.0, cos(next_ang)).normalized()
	turn_bank = clampf(-ang_diff * 0.4, -0.20, 0.20)

	if _visual_root != null:
		_visual_root.rotation.y = atan2(-_facing_dir.x, -_facing_dir.z)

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
