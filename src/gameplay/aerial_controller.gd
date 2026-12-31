class_name AerialController
extends Node
## Contextual aerial controller: flick-up self-lob (sombrerito), Volley / Chilena detection, jump magnetism, and hitstop.

signal aerial_window_changed(mode_name: String, ball_height: float, distance: float)
signal flick_up_executed(ball_position: Vector3, launch_velocity: Vector3)
signal aerial_strike_started(mode_name: String, predicted_contact_pos: Vector3)
signal aerial_strike_connected(
	mode_name: String,
	impact_position: Vector3,
	launch_velocity: Vector3,
	spin_vector: Vector3,
	contact_height: float
)
# Phase 4: contact quality rating ("PERFECT" | "GOOD" | "POOR") with the applied speed multiplier.
signal aerial_strike_quality(mode_name: String, quality: String, speed_mult: float)

const DEFAULT_AERIAL_CONFIG_PATH: String = "res://resources/tuning/default_aerial_config.tres"

@export var config: AerialTuningConfig
@export var player_path: NodePath
@export var ball_path: NodePath
@export var camera_rig_path: NodePath
@export var shot_controller_path: NodePath

var _player: PlayerController = null
var _ball: SoccerBall = null
var _camera_rig: FollowCamera = null
var _shot_controller: ShotController = null

var _current_window_mode: String = "NONE"
var _last_reported_mode: String = "NONE"
var _current_ball_height: float = 0.0
var _current_ball_distance: float = 999.0

var _flick_cooldown: float = 0.0
var _aerial_cooldown: float = 0.0

var _pending_strike_active: bool = false
var _pending_strike_mode: String = "NONE"
var _pending_strike_timer: float = 0.0
var _pending_aim_dir: Vector3 = Vector3.FORWARD
var _pending_spin_2d: Vector2 = Vector2.ZERO
var _pending_height_ratio: float = 0.50

# Optional QA aim override
var _use_aim_override: bool = false
var _aim_override_dir: Vector3 = Vector3.FORWARD

var _hitstop_active: bool = false
var _hitstop_token: int = 0


func _ready() -> void:
	if config == null:
		config = load(DEFAULT_AERIAL_CONFIG_PATH) as AerialTuningConfig
	_resolve_references()


func _exit_tree() -> void:
	if _hitstop_active or not is_equal_approx(Engine.time_scale, 1.0):
		Engine.time_scale = 1.0
		_hitstop_active = false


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

	if not shot_controller_path.is_empty():
		var s: Node = get_node_or_null(shot_controller_path)
		if s is ShotController:
			_shot_controller = s as ShotController


func set_references(
	player: PlayerController,
	ball: SoccerBall,
	camera_rig: FollowCamera,
	shot_ctrl: ShotController
) -> void:
	_player = player
	_ball = ball
	_camera_rig = camera_rig
	_shot_controller = shot_ctrl


func set_aim_override(enabled: bool, aim_dir_xz: Vector3 = Vector3.FORWARD) -> void:
	_use_aim_override = enabled
	var flat: Vector3 = Vector3(aim_dir_xz.x, 0.0, aim_dir_xz.z)
	if flat.length_squared() > 0.0001:
		_aim_override_dir = flat.normalized()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("aerial_action"):
		trigger_aerial_action()


func on_touch_aerial_pressed() -> void:
	trigger_aerial_action()


func try_trigger_from_shoot() -> bool:
	if config == null or _pending_strike_active or _aerial_cooldown > 0.0:
		return false
	if _current_window_mode == "VOLEA" or _current_window_mode == "CHILENA" or _current_window_mode == "CABEZA":
		return _start_aerial_strike(_current_window_mode)
	return false


func trigger_aerial_action() -> bool:
	if config == null or _pending_strike_active:
		return false
	if _player == null or _ball == null:
		_resolve_references()
	if _player == null or _ball == null:
		return false

	# 1. If ball is currently inside a valid Volley, Header or Chilena window -> strike acrobatically!
	if _aerial_cooldown <= 0.0 and (
		_current_window_mode == "VOLEA"
		or _current_window_mode == "CHILENA"
		or _current_window_mode == "CABEZA"
	):
		return _start_aerial_strike(_current_window_mode)

	# 2. Otherwise, if ball is near the player's feet on the turf -> execute Flick-Up (sombrerito)!
	if _flick_cooldown <= 0.0:
		var flat_dist: float = Vector2(
			_ball.global_position.x - _player.global_position.x,
			_ball.global_position.z - _player.global_position.z
		).length()
		var ball_height: float = _ball.global_position.y
		if flat_dist <= config.flick_reach_radius and ball_height <= config.flick_max_ball_height:
			_execute_flick_up()
			return true

	return false


func _physics_process(delta: float) -> void:
	if config == null:
		return
	if _player == null or _ball == null:
		_resolve_references()
		if _player == null or _ball == null:
			return

	if _flick_cooldown > 0.0:
		_flick_cooldown = maxf(0.0, _flick_cooldown - delta)
	if _aerial_cooldown > 0.0:
		_aerial_cooldown = maxf(0.0, _aerial_cooldown - delta)

	# Advance jump-to-ball approach magnetism (~0.18s) and connect cleanly at apex
	if _pending_strike_active:
		_pending_strike_timer -= delta
		if _pending_strike_timer <= 0.0:
			_execute_aerial_contact()
		else:
			var updated_contact: Vector3 = _predict_ball_position(_pending_strike_timer)
			_player.update_aerial_target(updated_contact)
		return

	_evaluate_aerial_window()


func _evaluate_aerial_window() -> void:
	var ball_pos: Vector3 = _ball.global_position
	var player_pos: Vector3 = _player.global_position
	var flat_dist: float = Vector2(ball_pos.x - player_pos.x, ball_pos.z - player_pos.z).length()
	var ball_height: float = ball_pos.y

	_current_ball_height = ball_height
	_current_ball_distance = flat_dist

	var next_mode: String = "NONE"
	var eligible: bool = (
		_aerial_cooldown <= 0.0
		and not _player.is_dribbling()
		and not _ball.is_grounded()
		and flat_dist <= config.aerial_reach_radius
	)
	if eligible:
		if ball_height >= config.bicycle_min_height and ball_height <= config.bicycle_max_height:
			# Phase 4: a ball clearly falling through head height is a HEADER window; a hanging or
			# rising ball stays a CHILENA (preserves the classic flick-up overhead bicycle setup).
			if ball_height <= config.header_max_height and _ball.linear_velocity.y <= config.header_fall_min_vy:
				next_mode = "CABEZA"
			else:
				next_mode = "CHILENA"
		elif ball_height >= config.volley_min_height and ball_height < config.volley_max_height:
			next_mode = "VOLEA"

	_current_window_mode = next_mode
	if next_mode != _last_reported_mode:
		_last_reported_mode = next_mode
		aerial_window_changed.emit(next_mode, ball_height, flat_dist)


func _execute_flick_up() -> void:
	if _shot_controller != null:
		_shot_controller.cancel_charge()

	_flick_cooldown = config.flick_cooldown
	var aim_dir: Vector3 = _get_aim_direction_xz()
	var right_dir: Vector3 = aim_dir.cross(Vector3.UP).normalized()

	var grav_mag: float = absf(BallTrajectorySolver.get_gravity_vector(_ball.config).y)
	var rise_m: float = maxf(config.flick_target_peak_height - _ball.global_position.y, 0.85)
	# Slight 4.5% drag compensation so peak reliably lands cleanly in 1.7m-2.3m chilena/volley sweet spot
	var vertical_speed: float = sqrt(2.0 * grav_mag * rise_m) * 1.045

	var player_horiz: Vector3 = Vector3(_player.velocity.x, 0.0, _player.velocity.z)
	var forward_vel: Vector3 = aim_dir * config.flick_forward_speed + player_horiz * 0.30
	var launch_vel: Vector3 = Vector3(forward_vel.x, vertical_speed, forward_vel.z)
	var backspin: Vector3 = right_dir * config.flick_backspin_rad_s

	_player.notify_flick_up(aim_dir)
	_ball.apply_kick(launch_vel, backspin, 0.12)
	flick_up_executed.emit(_ball.global_position, launch_vel)


func _start_aerial_strike(mode_name: String) -> bool:
	if _shot_controller != null:
		_shot_controller.cancel_charge()

	var snap_t: float = clampf(config.snap_duration, 0.08, 0.28)
	var predicted_contact: Vector3 = _predict_ball_position(snap_t)
	var min_contact_h: float = 1.62 if mode_name == "CHILENA" else (1.35 if mode_name == "CABEZA" else 0.72)
	# If a fast-falling cross would dip below the sweet spot during jump snap, tighten snap_t so contact stays mid-air
	if predicted_contact.y < min_contact_h and _ball.linear_velocity.y < -0.5:
		var candidate_t: float = snap_t
		while candidate_t > 0.085 and predicted_contact.y < min_contact_h:
			candidate_t = maxf(0.08, candidate_t - 0.02)
			predicted_contact = _predict_ball_position(candidate_t)
		snap_t = candidate_t

	var aim_dir: Vector3 = _get_aim_direction_xz()

	_pending_strike_active = true
	_pending_strike_mode = mode_name
	_pending_strike_timer = snap_t
	_pending_aim_dir = aim_dir
	_pending_spin_2d = _shot_controller.get_spin_vector() if _shot_controller != null else Vector2.ZERO
	_pending_height_ratio = _shot_controller.get_height_ratio() if _shot_controller != null else 0.50

	_player.start_aerial_maneuver(mode_name, predicted_contact, snap_t, aim_dir, _pending_spin_2d.x)
	aerial_strike_started.emit(mode_name, predicted_contact)
	return true


func _execute_aerial_contact() -> void:
	_pending_strike_active = false
	_aerial_cooldown = config.aerial_cooldown

	var mode_name: String = _pending_strike_mode
	_pending_strike_mode = "NONE"

	# Hide HUD prompt immediately upon contact
	_current_window_mode = "NONE"
	if _last_reported_mode != "NONE":
		_last_reported_mode = "NONE"
		aerial_window_changed.emit("NONE", _ball.global_position.y, 0.0)

	var impact_pos: Vector3 = _ball.global_position
	var contact_height: float = impact_pos.y
	var aim_dir: Vector3 = _pending_aim_dir

	var is_bicycle: bool = (mode_name == "CHILENA")
	var is_header: bool = (mode_name == "CABEZA")

	# Phase 4 contact quality: PERFECT hits the band sweet spot, POOR catches the bad edge.
	# GOOD reproduces exactly today's physics so legacy strikes stay bit-identical.
	var sweet_spot_h: float = 1.05
	if is_bicycle:
		sweet_spot_h = 2.30
	elif is_header:
		sweet_spot_h = 1.78
	var contact_err_m: float = absf(contact_height - sweet_spot_h)
	var quality: String = "GOOD"
	var speed_mult: float = 1.0
	if contact_err_m <= config.quality_perfect_radius_m:
		quality = "PERFECT"
		speed_mult = config.quality_perfect_speed_mult
	elif contact_err_m > config.quality_poor_radius_m:
		quality = "POOR"
		speed_mult = config.quality_poor_speed_mult
		# Deterministic seeded aim jitter (zero randf) so a scuffed contact sprays offline.
		var jit_seed: float = absf(impact_pos.x * 7.13 + impact_pos.z * 3.71 + contact_height * 5.3)
		var jit_deg: float = sin(jit_seed * 12.9898) * config.quality_poor_jitter_deg
		aim_dir = (Basis(Vector3.UP, deg_to_rad(jit_deg)) * aim_dir).normalized()

	var right_dir: Vector3 = aim_dir.cross(Vector3.UP).normalized()

	var base_speed: float = config.bicycle_shot_speed
	if is_header:
		base_speed = config.header_shot_speed
	elif not is_bicycle:
		base_speed = config.volley_shot_speed

	# Adaptive elevation angle: high overhead contact launches flatter while aggressive topspin bends it under the bar
	var base_elev_deg: float = config.bicycle_elevation_deg
	if is_header:
		base_elev_deg = config.header_elevation_deg
	elif not is_bicycle:
		base_elev_deg = config.volley_elevation_deg
	var height_adjust_deg: float = (_pending_height_ratio - 0.50) * 6.0
	var altitude_comp_deg: float = clampf((1.85 - contact_height) * 4.2, -5.0, 5.0)
	var elev_rad: float = deg_to_rad(clampf(base_elev_deg + height_adjust_deg + altitude_comp_deg, 1.5, 22.0))

	var launch_dir: Vector3 = (aim_dir * cos(elev_rad) + Vector3.UP * sin(elev_rad)).normalized()
	var launch_vel: Vector3 = launch_dir * (base_speed * speed_mult)

	# Strong Magnus sidespin from HUD selector + aggressive downward topspin dip so elevated strikes dive into goal
	var sidespin: Vector3 = Vector3.UP * (-_pending_spin_2d.x * config.aerial_magnus_sidespin_rad_s)
	var topspin_rate: float = config.header_topspin_rad_s if is_header else config.aerial_topspin_rad_s
	var effective_topspin: float = clampf(maxf(_pending_spin_2d.y, 0.72), 0.50, 1.25)
	var pitchspin: Vector3 = -right_dir * (effective_topspin * topspin_rate)
	var spin_3d: Vector3 = sidespin + pitchspin

	_player.notify_aerial_contact_complete()
	_ball.apply_kick(launch_vel, spin_3d, 1.0)

	_trigger_hitstop(config.perfect_hitstop_mult if quality == "PERFECT" else 1.0)
	# Quality first so MainController's connected handler (shockwave/camera punch) reads THIS strike's mult.
	aerial_strike_quality.emit(mode_name, quality, speed_mult)
	aerial_strike_connected.emit(mode_name, impact_pos, launch_vel, spin_3d, contact_height)


func _trigger_hitstop(duration_mult: float = 1.0) -> void:
	if config == null or config.hitstop_real_duration_sec <= 0.005:
		return
	_hitstop_token += 1
	var my_token: int = _hitstop_token
	_hitstop_active = true
	Engine.time_scale = clampf(config.hitstop_time_scale, 0.02, 0.5)
	var timer: SceneTreeTimer = get_tree().create_timer(
		config.hitstop_real_duration_sec * clampf(duration_mult, 0.5, 2.5), true, false, true
	)
	timer.timeout.connect(_on_hitstop_timeout.bind(my_token))


func _on_hitstop_timeout(token: int) -> void:
	if token != _hitstop_token:
		return
	Engine.time_scale = 1.0
	_hitstop_active = false


func _predict_ball_position(ahead_sec: float) -> Vector3:
	if _ball == null or ahead_sec <= 0.005:
		return _ball.global_position if _ball != null else Vector3.ZERO
	var dt: float = BallTrajectorySolver.get_fixed_dt()
	var sim: BallTrajectorySolver.TrajectoryResult = BallTrajectorySolver.simulate_trajectory(
		_ball.global_position,
		_ball.linear_velocity,
		_ball.angular_velocity,
		_ball.config,
		ahead_sec + dt,
		dt,
		0.0,
		null,
		0
	)
	return BallTrajectorySolver.sample_position_at_time(sim, ahead_sec)


func _get_aim_direction_xz() -> Vector3:
	if _use_aim_override:
		return _aim_override_dir
	if _camera_rig != null:
		var yaw: float = _camera_rig.get_yaw()
		var fwd: Vector3 = Basis(Vector3.UP, yaw) * Vector3.FORWARD
		fwd.y = 0.0
		if fwd.length_squared() > 0.0001:
			return fwd.normalized()
	if _player != null:
		return _player.get_facing_direction()
	return Vector3.FORWARD


func get_current_window_mode() -> String:
	return _current_window_mode


func get_current_ball_height() -> float:
	return _current_ball_height


func is_aerial_strike_pending() -> bool:
	return _pending_strike_active
