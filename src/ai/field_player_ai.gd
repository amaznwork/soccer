class_name FieldPlayerAI
extends CharacterBody3D
## Tactical 3v3 Recast NavigationAgent3D outfield AI for Blue teammates and Red opponents with solid body-to-body spacing, unique dorsals, and lively reactions.

signal ball_passed(passer: FieldPlayerAI, is_aerial_cross: bool, launch_velocity: Vector3)
signal ball_shot(shooter: FieldPlayerAI, launch_velocity: Vector3)
signal tackle_executed(tackler: FieldPlayerAI, ball_pos: Vector3)

const DEFAULT_AI_CONFIG_PATH: String = "res://resources/tuning/default_ai_config.tres"
const GRAVITY: float = 24.0
const MIN_BODY_SEPARATION: float = 0.78
const SOFT_PUSH_RADIUS: float = 1.18
const TACKLE_STANDOFF_DIST: float = 0.96

@export var config: AIConfig
@export var team_id: String = "RED" # "BLUE" or "RED"
@export var role_name: String = "PRESSER" # "WING_RIGHT" | "STRIKER" | "PRESSER" | "COVER" | "RED_WING"
@export_range(1, 99, 1) var jersey_number: int = 4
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

var _celebration_elapsed: float = 0.0
var _celebration_duration: float = 2.2
var _celebration_run_dir: Vector3 = Vector3(0.7, 0.0, -0.7)
var _disappointment_walk_target: Vector3 = Vector3.ZERO


func _ready() -> void:
	add_to_group("ai_field_player")
	# Enable real physical collision on Player layer (layer 2) so zero body clipping occurs
	set_collision_layer_value(2, true)
	set_collision_mask_value(2, true)
	if config == null:
		config = load(DEFAULT_AI_CONFIG_PATH) as AIConfig
	if _nav_agent != null:
		_nav_agent.path_desired_distance = 0.65
		_nav_agent.target_desired_distance = 0.60
		_nav_agent.radius = 0.48
		_nav_agent.max_speed = config.field_sprint_speed if config != null else 8.4
	_facing_dir = Vector3(0.0, 0.0, attack_dir_z).normalized()
	apply_team_kit(team_id)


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
	var torso_mesh: MeshInstance3D = get_node_or_null("VisualRoot/PelvisPivot/TorsoPivot/JerseyTorsoMesh") as MeshInstance3D
	if torso_mesh != null and torso_mesh.material_override is ShaderMaterial:
		var smat: ShaderMaterial = (torso_mesh.material_override as ShaderMaterial).duplicate() as ShaderMaterial
		smat.set_shader_parameter("jersey_number", jersey_number)
		torso_mesh.material_override = smat


func get_jersey_number() -> int:
	return jersey_number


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
		_animator.stop_disappointment()


func trigger_celebration(duration_sec: float = 2.2) -> void:
	_state = "CELEBRATE"
	_is_dribbling = false
	_match_frozen = false
	_celebration_elapsed = 0.0
	_celebration_duration = maxf(duration_sec, 0.8)
	var side_sign: float = 1.0 if global_position.x >= 0.0 else -1.0
	_celebration_run_dir = Vector3(side_sign * 0.72, 0.0, attack_dir_z * 0.68).normalized()
	if _animator != null:
		_animator.trigger_celebration(_celebration_duration)


func trigger_disappointment(duration_sec: float = 2.2) -> void:
	_state = "DISAPPOINTED"
	_is_dribbling = false
	_match_frozen = false
	# Walk back separately toward distinct spots near center circle with head down
	var spread_x: float = -4.2 if role_name == "PRESSER" else (4.2 if role_name == "COVER" else 0.5)
	var spread_z: float = -2.8 if team_id == "RED" else 2.8
	_disappointment_walk_target = Vector3(spread_x, 0.0, spread_z)
	if _animator != null:
		_animator.trigger_disappointment(duration_sec)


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
		smat.set_shader_parameter("jersey_number", jersey_number)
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

	if _state == "CELEBRATE":
		_update_celebration_motion(delta)
		return

	if _state == "DISAPPOINTED":
		_update_disappointment_motion(delta)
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

	# 1. Check ball capture / dribble state
	_update_possession(delta)

	# 2. Decide tactical state & navigation target (with realistic >= 0.85m tackle standoff)
	var target_pos: Vector3 = _choose_tactical_target()
	var wants_sprint: bool = (_state == "CHASE_BALL" or _state == "PRESS_CARRIER" or _state == "DRIBBLE_ATTACK")

	# 3. Execute pass / cross / shot when carrying ball in tactical window
	if _is_dribbling:
		_evaluate_ball_carrier_actions()

	# 4. Steer cleanly along Recast NavigationAgent3D path + soft body-to-body push-out
	_steer_along_nav(delta, target_pos, wants_sprint)

	# 5. Apply soft magnetic dribble force if still possessing after action check
	if _is_dribbling:
		_apply_ai_dribble_force()


func _update_celebration_motion(delta: float) -> void:
	_celebration_elapsed += delta
	var u: float = clampf(_celebration_elapsed / maxf(_celebration_duration, 0.8), 0.0, 1.0)
	var desired_vel: Vector3 = Vector3.ZERO
	if u < 0.44:
		desired_vel = _celebration_run_dir * 3.85
	elif u < 0.68:
		desired_vel = _celebration_run_dir * lerpf(2.4, 0.3, (u - 0.44) / 0.24)
	desired_vel += _compute_player_separation_velocity() * 0.65

	var blend: float = 1.0 - exp(-10.0 * delta)
	velocity.x = lerpf(velocity.x, desired_vel.x, blend)
	velocity.z = lerpf(velocity.z, desired_vel.z, blend)
	velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
	move_and_slide()
	_enforce_player_separation()

	var stand_side: float = 1.0 if global_position.x >= 0.0 else -1.0
	var crowd_face: Vector3 = Vector3(stand_side * 0.90, 0.0, attack_dir_z * 0.42).normalized()
	var target_face: Vector3 = _celebration_run_dir if u < 0.50 else crowd_face
	var cur_ang: float = atan2(_facing_dir.x, _facing_dir.z)
	var des_ang: float = atan2(target_face.x, target_face.z)
	var next_ang: float = cur_ang + wrapf(des_ang - cur_ang, -PI, PI) * (1.0 - exp(-8.0 * delta))
	_facing_dir = Vector3(sin(next_ang), 0.0, cos(next_ang)).normalized()
	if _visual_root != null:
		_visual_root.rotation.y = atan2(-_facing_dir.x, -_facing_dir.z)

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
			_visual_root.rotation.y = atan2(-_facing_dir.x, -_facing_dir.z)

	if _animator != null:
		_animator.update_locomotion(delta, horiz_spd, config.field_run_speed, config.field_sprint_speed, false, 0.0)


func _update_possession(_delta: float) -> void:
	var ball_pos: Vector3 = _ball.global_position
	var flat_dist: float = Vector2(ball_pos.x - global_position.x, ball_pos.z - global_position.z).length()
	var ball_low: bool = ball_pos.y <= 0.62

	var user_has_ball: bool = _user_player != null and _user_player.is_dribbling()
	if _dribble_cooldown > 0.0 or not ball_low:
		_is_dribbling = false
		return

	if team_id == "BLUE" and user_has_ball:
		_is_dribbling = false
		return

	if team_id == "RED" and user_has_ball:
		_is_dribbling = false
		var user_dist: float = Vector2(
			_user_player.global_position.x - global_position.x,
			_user_player.global_position.z - global_position.z
		).length()
		var user_aiming: bool = _user_player.get_movement_state() == "AIM"
		# Never cancel the user's shot charge through overlap; apply clean lateral jockey pressure instead
		if user_aiming:
			return
		# Realistic clean tackle during open dribbling only at >= 0.85m spacing
		if flat_dist <= config.tackle_reach and user_dist >= 0.85 and _tackle_cooldown <= 0.0:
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
				if peer_dist >= 0.85:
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
			if role_name == "STRIKER":
				var cut_x: float = clampf(minf(global_position.x, -6.5), -14.0, -5.5)
				var cut_z: float = clampf(global_position.z - 8.5, -31.0, 20.0)
				return Vector3(cut_x, 0.0, cut_z)
			var wing_x: float = clampf(maxf(global_position.x, 9.2), 8.5, 14.5)
			var wing_z: float = clampf(global_position.z - 8.5, -31.0, 20.0)
			return Vector3(wing_x, 0.0, wing_z)
		else:
			var atk_x: float = clampf(global_position.x * 0.65, -7.5, 7.5)
			var atk_z: float = clampf(global_position.z + 9.0, -20.0, 34.0)
			return Vector3(atk_x, 0.0, atk_z)

	if team_id == "BLUE":
		if role_name == "STRIKER":
			_state = "SUPPORT_RUN"
			# Left-channel striker making forward runs opposite the right winger
			var striker_x: float = clampf(-7.5 if user_pos.x >= -2.0 else 7.5, -16.0, 16.0)
			var striker_z: float = clampf(minf(user_pos.z, ball_pos.z) - 6.5, -34.0, 20.0)
			return Vector3(striker_x, 0.0, striker_z)

		if user_has_ball:
			_state = "SUPPORT_RUN"
			var flank_sign: float = 1.0 if user_pos.x <= 2.0 else -1.0
			var target_x: float = clampf(flank_sign * config.support_spacing, -18.0, 18.0)
			var target_z: float = clampf(user_pos.z - 9.5, -33.0, 24.0)
			return Vector3(target_x, 0.0, target_z)
		else:
			var my_dist: float = global_position.distance_to(ball_pos)
			var user_dist: float = user_pos.distance_to(ball_pos)
			if my_dist + 1.5 < user_dist:
				_state = "CHASE_BALL"
				return Vector3(ball_pos.x, 0.0, ball_pos.z)
			_state = "SUPPORT_RUN"
			return Vector3(clampf(home_position.x, -16.0, 16.0), 0.0, clampf(ball_pos.z - 5.5, -31.0, 22.0))
	else:
		# RED team: closest Red field player presses/chases with realistic >=0.95m tackle standoff; others cover channels
		var is_closest_red: bool = true
		var my_ball_dist: float = global_position.distance_to(ball_pos)
		for peer: FieldPlayerAI in _peer_ai_agents:
			if peer != self and is_instance_valid(peer) and peer.team_id == "RED" and peer.is_active():
				if peer.global_position.distance_to(ball_pos) + 0.35 < my_ball_dist:
					is_closest_red = false
					break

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

				if user_has_ball and _user_player != null and _user_player.get_movement_state() == "AIM":
					# Clean lateral shoulder-to-shoulder physical pressure (>= 1.02m away, clear of ball foot anchor)
					var carrier_fwd: Vector3 = _user_player.get_facing_direction()
					var carrier_right: Vector3 = carrier_fwd.cross(Vector3.UP).normalized()
					var side_sign: float = 1.0 if from_carrier.dot(carrier_right) >= 0.0 else -1.0
					var jockey_pt: Vector3 = carrier_pos + carrier_right * (side_sign * 1.06) - carrier_fwd * 0.18
					jockey_pt.y = 0.0
					return jockey_pt

				# Brake at clean lateral/goal-side tackling standoff (>= 0.96m from carrier center) — zero torso clipping!
				var standoff_dir: Vector3 = (approach_dir * 0.72 + goal_dir * 0.28).normalized()
				var standoff_pt: Vector3 = carrier_pos + standoff_dir * TACKLE_STANDOFF_DIST
				standoff_pt.y = 0.0
				return standoff_pt

			_state = "CHASE_BALL"
			return Vector3(ball_pos.x, 0.0, ball_pos.z)

		_state = "SUPPORT_RUN"
		var goal_pos: Vector3 = Vector3(0.0, 0.0, -40.0)
		var cover_pos: Vector3 = ball_pos.lerp(goal_pos, 0.42 if role_name == "COVER" else 0.28)
		var lateral_shade: float = -4.5 if role_name == "RED_WING" else (4.2 if ball_pos.x <= 0.0 else -4.2)
		cover_pos.x = clampf(cover_pos.x + lateral_shade, -18.0, 18.0)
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
		if global_position.z <= -27.5 and _user_player != null:
			var user_in_box: bool = _user_player.global_position.z <= -25.5
			_execute_pass_to_user(user_in_box)
			return
	else:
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
		push_total += _single_body_push(_user_player.global_position, SOFT_PUSH_RADIUS, 6.2)
	for peer: FieldPlayerAI in _peer_ai_agents:
		if peer != self and is_instance_valid(peer) and peer.is_active():
			push_total += _single_body_push(peer.global_position, SOFT_PUSH_RADIUS * 0.95, 5.2)
	if push_total.length() > 7.5:
		push_total = push_total.normalized() * 7.5
	return push_total


func _single_body_push(other_pos: Vector3, radius_m: float, strength: float) -> Vector3:
	var diff: Vector3 = Vector3(global_position.x - other_pos.x, 0.0, global_position.z - other_pos.z)
	var d: float = diff.length()
	if d >= radius_m:
		return Vector3.ZERO
	var dir: Vector3 = (diff / d) if d > 0.001 else Vector3(1.0, 0.0, 0.0)
	var w: float = clampf((radius_m - d) / maxf(radius_m - MIN_BODY_SEPARATION, 0.15), 0.0, 1.5)
	return dir * (w * strength)


func _enforce_player_separation() -> void:
	# Hard physical safety floor guaranteeing zero torso clipping even under simultaneous sprints
	if _user_player != null and is_instance_valid(_user_player):
		var diff: Vector3 = Vector3(global_position.x - _user_player.global_position.x, 0.0, global_position.z - _user_player.global_position.z)
		var d: float = diff.length()
		if d < MIN_BODY_SEPARATION:
			var push_dir: Vector3 = (diff / d) if d > 0.001 else Vector3(1.0, 0.0, 0.0)
			var corr: float = MIN_BODY_SEPARATION - d
			global_position.x = clampf(global_position.x + push_dir.x * corr, -30.5, 30.5)
			global_position.z = clampf(global_position.z + push_dir.z * corr, -44.5, 44.5)
			# Cancel inward radial velocity so rival doesn't jitter against the user
			var inward: float = Vector3(velocity.x, 0.0, velocity.z).dot(-push_dir)
			if inward > 0.0:
				velocity.x += push_dir.x * inward
				velocity.z += push_dir.z * inward

	for peer: FieldPlayerAI in _peer_ai_agents:
		if peer != self and is_instance_valid(peer) and peer.is_active():
			var diff: Vector3 = Vector3(global_position.x - peer.global_position.x, 0.0, global_position.z - peer.global_position.z)
			var d: float = diff.length()
			if d < MIN_BODY_SEPARATION:
				var push_dir: Vector3 = (diff / d) if d > 0.001 else Vector3(0.0, 0.0, 1.0)
				var corr: float = (MIN_BODY_SEPARATION - d) * 0.55
				global_position.x = clampf(global_position.x + push_dir.x * corr, -30.5, 30.5)
				global_position.z = clampf(global_position.z + push_dir.z * corr, -44.5, 44.5)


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
	if dist_to_goal_pt > 0.35 and to_wp.length_squared() > 0.01:
		var dir: Vector3 = to_wp.normalized()
		var max_spd: float = config.field_sprint_speed if wants_sprint else config.field_run_speed
		if _is_dribbling:
			max_spd *= 0.88
		var slow_r: float = clampf(dist_to_goal_pt / 2.2, 0.25, 1.0)
		desired_vel = dir * (max_spd * slow_r)

	# Smooth personal-space push-out keeps physical contests clean and prevents body overlap
	desired_vel += _compute_player_separation_velocity()

	# If pressing the user and already within realistic tackling distance (<= 0.96m), brake inward surge cleanly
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
