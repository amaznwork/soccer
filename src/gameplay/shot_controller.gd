class_name ShotController
extends Node
## Modular shot-charging, Height elevation, 3D Magnus spin, and real-time trajectory preview controller.

signal charge_started()
signal charge_updated(power_ratio: float, height_ratio: float, spin_vec: Vector2)
signal charge_cancelled()
signal height_changed(height_ratio: float)
signal spin_changed(spin_vec: Vector2)
signal shot_profile_changed(profile_name: String)
signal shot_executed(power_ratio: float, launch_velocity: Vector3, spin_vector: Vector3, impact_position: Vector3)
signal shot_executed_typed(profile_name: String, power_ratio: float, launch_velocity: Vector3, spin_vector: Vector3, impact_position: Vector3)

const DEFAULT_SHOT_CONFIG_PATH: String = "res://resources/tuning/default_shot_config.tres"

@export var config: ShotTuningConfig
@export var player_path: NodePath
@export var ball_path: NodePath
@export var camera_rig_path: NodePath
@export var trajectory_arc_path: NodePath

var _player: PlayerController = null
var _ball: SoccerBall = null
var _camera_rig: FollowCamera = null
var _trajectory_arc: Node3D = null
var _aerial_controller: AerialController = null

var _is_charging: bool = false
var _power_ratio: float = 0.0
var _height_ratio: float = 0.35
var _spin_vec: Vector2 = Vector2.ZERO
var _active_shot_profile: String = "STANDARD"
var _last_shot_profile: String = "STANDARD"

# Separate input source tracking so mouse, keyboard, touch, and QA never fight each other
var _world_input_holding: bool = false
var _touch_button_holding: bool = false

# QA / programmatic override hooks
var _qa_override_active: bool = false
var _qa_hold_charge: bool = false
var _qa_cap_power_ratio: float = 1.0
var _use_aim_override: bool = false
var _aim_override_dir: Vector3 = Vector3.FORWARD


func _ready() -> void:
	if config == null:
		config = load(DEFAULT_SHOT_CONFIG_PATH) as ShotTuningConfig
	if config != null:
		_height_ratio = clampf(config.default_height_ratio, 0.0, 1.0)
	_resolve_references()
	height_changed.emit(_height_ratio)
	spin_changed.emit(_spin_vec)


func _resolve_references() -> void:
	if not player_path.is_empty():
		var p: Node = get_node_or_null(player_path)
		if p is PlayerController:
			_player = p as PlayerController
	if _player == null:
		var players: Array[Node] = get_tree().get_nodes_in_group("player")
		if players.size() > 0 and players[0] is PlayerController:
			_player = players[0] as PlayerController

	if not ball_path.is_empty():
		var b: Node = get_node_or_null(ball_path)
		if b is SoccerBall:
			_ball = b as SoccerBall
	if _ball == null:
		var balls: Array[Node] = get_tree().get_nodes_in_group("soccer_ball")
		if balls.size() > 0 and balls[0] is SoccerBall:
			_ball = balls[0] as SoccerBall

	if not camera_rig_path.is_empty():
		var c: Node = get_node_or_null(camera_rig_path)
		if c is FollowCamera:
			_camera_rig = c as FollowCamera
	if _camera_rig == null:
		var cams: Array[Node] = get_tree().get_nodes_in_group("follow_camera")
		if cams.size() > 0 and cams[0] is FollowCamera:
			_camera_rig = cams[0] as FollowCamera

	if not trajectory_arc_path.is_empty():
		var a: Node = get_node_or_null(trajectory_arc_path)
		if a is Node3D:
			_trajectory_arc = a as Node3D


func set_references(player: PlayerController, ball: SoccerBall, camera_rig: FollowCamera, arc: Node3D) -> void:
	_player = player
	_ball = ball
	_camera_rig = camera_rig
	_trajectory_arc = arc


func set_aerial_controller(aerial_ctrl: AerialController) -> void:
	_aerial_controller = aerial_ctrl


func _unhandled_input(event: InputEvent) -> void:
	if config == null:
		return

	# Mouse wheel or one-shot height adjustment
	if event.is_action_pressed("height_up"):
		set_height_ratio(_height_ratio + config.height_scroll_step)
	elif event.is_action_pressed("height_down"):
		set_height_ratio(_height_ratio - config.height_scroll_step)

	# World-level shoot_charge (LMB not consumed by HUD, or Spacebar)
	if event.is_action_pressed("shoot_charge"):
		_world_input_holding = true
		_try_begin_charge()
	elif event.is_action_released("shoot_charge"):
		if _world_input_holding:
			_world_input_holding = false
			if _is_charging and not _touch_button_holding and not _qa_hold_charge:
				release_shot()


func on_touch_shoot_pressed() -> void:
	_touch_button_holding = true
	_try_begin_charge()


func on_touch_shoot_released() -> void:
	_touch_button_holding = false
	if _is_charging and not _world_input_holding and not _qa_hold_charge:
		release_shot()


func set_height_ratio(value: float) -> void:
	var clamped: float = clampf(value, 0.0, 1.0)
	if not is_equal_approx(clamped, _height_ratio):
		_height_ratio = clamped
		height_changed.emit(_height_ratio)


func set_spin_vector(spin_2d: Vector2) -> void:
	var clamped: Vector2 = spin_2d
	if clamped.length() > 1.0:
		clamped = clamped.normalized()
	if not clamped.is_equal_approx(_spin_vec):
		_spin_vec = clamped
		spin_changed.emit(_spin_vec)


func set_aim_override(enabled: bool, aim_dir_xz: Vector3 = Vector3.FORWARD) -> void:
	_use_aim_override = enabled
	var flat: Vector3 = Vector3(aim_dir_xz.x, 0.0, aim_dir_xz.z)
	if flat.length_squared() > 0.0001:
		_aim_override_dir = flat.normalized()


func start_qa_charge(target_power_cap: float = 1.0) -> void:
	_qa_override_active = true
	_qa_hold_charge = true
	_qa_cap_power_ratio = clampf(target_power_cap, 0.05, 1.0)
	_try_begin_charge()


func release_qa_shot() -> void:
	_qa_hold_charge = false
	_qa_override_active = false
	_qa_cap_power_ratio = 1.0
	if _is_charging:
		release_shot()


func _try_begin_charge() -> void:
	if _is_charging or config == null:
		return
	if _player == null or _ball == null:
		_resolve_references()
	if _player == null or _ball == null:
		return

	# Delegate immediately to contextual Volley / Chilena if player is inside a valid aerial window
	if not _qa_override_active and _aerial_controller != null and _aerial_controller.try_trigger_from_shoot():
		return

	if not _player.can_strike_ball(config.kick_reach_radius):
		return

	_is_charging = true
	_power_ratio = config.min_release_power_ratio
	charge_started.emit()


func cancel_charge() -> void:
	if not _is_charging:
		return
	_is_charging = false
	_power_ratio = 0.0
	_set_active_shot_profile("STANDARD")
	if _player != null:
		_player.set_aim_lock(false)
		_player.set_charge_windup(0.0)
	if _trajectory_arc != null and _trajectory_arc.has_method("hide_arc"):
		_trajectory_arc.call("hide_arc")
	charge_cancelled.emit()


func _set_active_shot_profile(profile_name: String) -> void:
	if _active_shot_profile != profile_name:
		_active_shot_profile = profile_name
		shot_profile_changed.emit(_active_shot_profile)


func _physics_process(delta: float) -> void:
	if config == null:
		return
	if _player == null or _ball == null or _camera_rig == null:
		_resolve_references()

	# Continuous keyboard adjustment for Height (Y/G + wheel) and Spin (Z/X) works both before and during charge
	if not _qa_override_active:
		var height_delta: float = 0.0
		if Input.is_action_pressed("height_up"):
			height_delta += config.height_key_speed * delta
		if Input.is_action_pressed("height_down"):
			height_delta -= config.height_key_speed * delta
		if absf(height_delta) > 0.0001:
			set_height_ratio(_height_ratio + height_delta)

		var spin_dx: float = 0.0
		if Input.is_action_pressed("spin_left"):
			spin_dx -= config.spin_key_speed * delta
		if Input.is_action_pressed("spin_right"):
			spin_dx += config.spin_key_speed * delta
		if absf(spin_dx) > 0.0001:
			set_spin_vector(Vector2(_spin_vec.x + spin_dx, _spin_vec.y))

	# Auto-begin charge if player holds shoot button while approaching the ball
	var any_holding: bool = _world_input_holding or _touch_button_holding or _qa_hold_charge
	if not _is_charging and any_holding:
		_try_begin_charge()

	if not _is_charging:
		return

	# Cancel if ball rolled completely out of strike range
	if _player == null or _ball == null or not _player.can_strike_ball(config.kick_reach_radius + 0.55):
		cancel_charge()
		return

	# Advance charge power smoothly
	var charge_rate: float = 1.0 / maxf(config.charge_duration, 0.1)
	var max_cap: float = _qa_cap_power_ratio if _qa_override_active else 1.0
	_power_ratio = minf(_power_ratio + charge_rate * delta, max_cap)

	var current_profile: String = get_shot_profile(_power_ratio, _spin_vec)
	_set_active_shot_profile(current_profile)

	var aim_dir: Vector3 = get_aim_direction_xz()
	_player.set_aim_lock(true, aim_dir, config.charge_move_speed_scale)
	# Amplify windup feel subtly when crossing into Power Shot zone
	var windup_ratio: float = minf(_power_ratio * (1.12 if current_profile == "POWER" else 1.0), 1.0)
	_player.set_charge_windup(windup_ratio, _spin_vec.x)

	# Compute live shot velocity & Magnus spin using shared solver and update 3D yellow arc
	var launch_vel: Vector3 = compute_launch_velocity(_power_ratio, _height_ratio, aim_dir)
	var spin_3d: Vector3 = compute_spin_angular_velocity(_power_ratio, _spin_vec, aim_dir)

	if _trajectory_arc != null and _trajectory_arc.has_method("update_arc"):
		var start_pos: Vector3 = _ball.global_position
		var cam_node: Camera3D = _camera_rig.get_camera() if _camera_rig != null else null
		_trajectory_arc.call(
			"update_arc",
			start_pos,
			launch_vel,
			spin_3d,
			_ball.config,
			_power_ratio,
			config.prediction_duration_sec,
			BallTrajectorySolver.get_fixed_dt(),
			cam_node
		)

	charge_updated.emit(_power_ratio, _height_ratio, _spin_vec)


func release_shot() -> void:
	if not _is_charging or config == null:
		return
	if _player == null or _ball == null:
		cancel_charge()
		return

	var final_power: float = clampf(_power_ratio, config.min_release_power_ratio, 1.0)
	var final_profile: String = get_shot_profile(final_power, _spin_vec)
	_last_shot_profile = final_profile
	var aim_dir: Vector3 = get_aim_direction_xz()

	# Slight inaccuracy when firing exhausted (<20% stamina); Finesse shots mitigate half the fatigue jitter
	if _player.is_stamina_exhausted() and _player.stamina_config != null and not _qa_override_active:
		var max_err_deg: float = _player.stamina_config.exhausted_shot_inaccuracy_deg
		if final_profile == "FINESSE":
			max_err_deg *= 0.45
		var jitter_rad: float = deg_to_rad(randf_range(-max_err_deg, max_err_deg))
		aim_dir = (Basis(Vector3.UP, jitter_rad) * aim_dir).normalized()

	var launch_vel: Vector3 = compute_launch_velocity(final_power, _height_ratio, aim_dir)
	var spin_3d: Vector3 = compute_spin_angular_velocity(final_power, _spin_vec, aim_dir)
	var impact_pos: Vector3 = _ball.global_position

	# Phase 3: subtle seeded knuckleball wobble on low-spin POWER shots. It is pure spin, so the
	# shared Magnus equation keeps the preview arc, the live ball, the trail and GK predictions in sync.
	if final_profile == "POWER" and config.power_shot_knuckleball_enabled and _ball.config != null:
		var wobble_seed: int = absi(hash(str(Time.get_ticks_msec()) + "|" + str(int(round(final_power * 100.0))))) % maxi(config.knuckleball_seed_variance, 1)
		spin_3d += BallTrajectorySolver.compute_knuckleball_wobble(wobble_seed, launch_vel, spin_3d, _ball.config)

	# Refresh prediction once more at exact release frame so QA telemetry captures exact release curve
	if _trajectory_arc != null and _trajectory_arc.has_method("update_arc"):
		var cam_node: Camera3D = _camera_rig.get_camera() if _camera_rig != null else null
		_trajectory_arc.call(
			"update_arc",
			impact_pos,
			launch_vel,
			spin_3d,
			_ball.config,
			final_power,
			config.prediction_duration_sec,
			BallTrajectorySolver.get_fixed_dt(),
			cam_node
		)

	_is_charging = false
	_power_ratio = 0.0
	_set_active_shot_profile("STANDARD")

	# Release player dribbling magnet first so the foot does not brake the shot
	_player.notify_shot_released(final_power, _spin_vec.x, final_profile)
	_ball.apply_kick(launch_vel, spin_3d, final_power)

	if _trajectory_arc != null and _trajectory_arc.has_method("hide_arc"):
		_trajectory_arc.call("hide_arc")

	shot_executed.emit(final_power, launch_vel, spin_3d, impact_pos)
	shot_executed_typed.emit(final_profile, final_power, launch_vel, spin_3d, impact_pos)


func get_aim_direction_xz() -> Vector3:
	if _use_aim_override:
		return _aim_override_dir
	if _camera_rig != null and _camera_rig.is_tv_broadcast_mode():
		if _player != null:
			var input_dir: Vector3 = _player.get_active_input_world_direction()
			if input_dir.length_squared() > 0.01:
				return input_dir.normalized()
			return _player.get_facing_direction()
		return Vector3.FORWARD
	if _camera_rig != null:
		var yaw: float = _camera_rig.get_yaw()
		var fwd: Vector3 = Basis(Vector3.UP, yaw) * Vector3.FORWARD
		fwd.y = 0.0
		if fwd.length_squared() > 0.0001:
			return fwd.normalized()
	if _player != null:
		return _player.get_facing_direction()
	return Vector3.FORWARD


func get_shot_profile(power_ratio: float, spin_2d: Vector2) -> String:
	if config == null:
		return "STANDARD"
	if absf(spin_2d.x) >= config.finesse_spin_threshold:
		return "FINESSE"
	if absf(spin_2d.x) <= config.power_shot_spin_max and power_ratio >= config.power_shot_threshold:
		return "POWER"
	return "STANDARD"


func compute_launch_velocity(power_ratio: float, height_ratio: float, aim_dir_xz: Vector3) -> Vector3:
	if config == null:
		return aim_dir_xz * 18.0
	var curved_power: float = pow(clampf(power_ratio, 0.0, 1.0), config.charge_curve_exponent)
	var speed: float = lerpf(config.min_shot_speed, config.max_shot_speed, curved_power)

	var profile: String = get_shot_profile(power_ratio, _spin_vec)
	if profile == "FINESSE":
		speed *= config.finesse_speed_multiplier
	elif profile == "POWER":
		speed *= config.power_shot_speed_multiplier

	if _player != null and _player.is_stamina_exhausted() and _player.stamina_config != null:
		speed *= _player.stamina_config.exhausted_shot_power_scale

	var elev_deg: float = lerpf(config.min_elevation_deg, config.max_elevation_deg, clampf(height_ratio, 0.0, 1.0))
	var elev_rad: float = deg_to_rad(elev_deg)

	var flat_dir: Vector3 = Vector3(aim_dir_xz.x, 0.0, aim_dir_xz.z)
	if flat_dir.length_squared() < 0.0001:
		flat_dir = Vector3.FORWARD
	else:
		flat_dir = flat_dir.normalized()

	var launch_dir: Vector3 = (flat_dir * cos(elev_rad) + Vector3.UP * sin(elev_rad)).normalized()
	return launch_dir * speed


func compute_spin_angular_velocity(power_ratio: float, spin_2d: Vector2, aim_dir_xz: Vector3) -> Vector3:
	if config == null:
		return Vector3.ZERO
	var flat_dir: Vector3 = Vector3(aim_dir_xz.x, 0.0, aim_dir_xz.z)
	if flat_dir.length_squared() < 0.0001:
		flat_dir = Vector3.FORWARD
	else:
		flat_dir = flat_dir.normalized()

	var right_dir: Vector3 = flat_dir.cross(Vector3.UP).normalized()
	var curved_power: float = pow(clampf(power_ratio, 0.0, 1.0), config.charge_curve_exponent)
	var spin_scale: float = lerpf(config.min_power_spin_scale, 1.0, curved_power)

	var profile: String = get_shot_profile(power_ratio, spin_2d)
	var magnus_mult: float = config.finesse_magnus_multiplier if profile == "FINESSE" else 1.0

	# Spin.x < 0 => positive +Y angular velocity => angular_vel x forward points LEFT (-right_dir)
	# Spin.y > 0 => topspin (-right_dir axis) => angular_vel x forward points DOWN (dipping shot)
	# Spin.y < 0 => backspin (+right_dir axis) => angular_vel x forward points UP (floating shot)
	var sidespin: Vector3 = Vector3.UP * (-spin_2d.x * config.max_sidespin_rad_s * spin_scale * magnus_mult)
	var pitchspin: Vector3 = -right_dir * (spin_2d.y * config.max_topspin_rad_s * spin_scale)
	return sidespin + pitchspin


func is_charging() -> bool:
	return _is_charging


func get_power_ratio() -> float:
	return _power_ratio


func get_height_ratio() -> float:
	return _height_ratio


func get_spin_vector() -> Vector2:
	return _spin_vec


func get_active_shot_profile() -> String:
	return _active_shot_profile


func get_last_shot_profile() -> String:
	return _last_shot_profile
