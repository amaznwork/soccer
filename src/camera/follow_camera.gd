class_name FollowCamera
extends Node3D
## Dynamic third-person stadium camera with SpringArm3D, independent damping, orbit look, and sprint FOV kick.

@export var target_path: NodePath
@export var ball_path: NodePath

@export_group("Follow & Framing")
@export var target_offset: Vector3 = Vector3(0.0, 2.05, 0.0)
@export_range(-1.5, 1.5, 0.02) var shoulder_offset_x: float = 1.08
@export_range(1.0, 25.0, 0.5) var position_smooth_speed: float = 9.5
@export_range(1.0, 25.0, 0.5) var rotation_smooth_speed: float = 12.0
@export_range(0.0, 2.0, 0.05) var velocity_lookahead: float = 0.22
@export_range(0.0, 0.45, 0.02) var ball_focus_weight: float = 0.18

@export_group("Orbit & Tilt")
@export_range(-45.0, -5.0, 0.5) var default_pitch_deg: float = -23.0
@export_range(-60.0, -10.0, 0.5) var min_pitch_deg: float = -44.0
@export_range(-20.0, 10.0, 0.5) var max_pitch_deg: float = -5.0
@export_range(0.05, 1.0, 0.01) var mouse_sensitivity: float = 0.22
@export_range(0.05, 1.0, 0.01) var touch_sensitivity: float = 0.28
@export_range(3.0, 12.0, 0.1) var spring_length: float = 6.35

@export_group("Dynamic FOV & Game Feel")
@export_range(45.0, 80.0, 0.5) var base_fov: float = 62.0
@export_range(55.0, 95.0, 0.5) var sprint_fov: float = 72.0
@export_range(1.0, 20.0, 0.5) var fov_smooth_speed: float = 6.5
@export_range(0.5, 3.0, 0.05) var post_shot_follow_duration: float = 1.40

@onready var _yaw_pivot: Node3D = $YawPivot as Node3D
@onready var _pitch_pivot: Node3D = $YawPivot/PitchPivot as Node3D
@onready var _spring_arm: SpringArm3D = $YawPivot/PitchPivot/SpringArm3D as SpringArm3D
@onready var _camera: Camera3D = $YawPivot/PitchPivot/SpringArm3D/Camera3D as Camera3D

var _target: Node3D = null
var _ball: Node3D = null

var _target_yaw_rad: float = 0.0
var _current_yaw_rad: float = 0.0
var _target_pitch_rad: float = deg_to_rad(-23.0)
var _current_pitch_rad: float = deg_to_rad(-23.0)

var _is_sprinting: bool = false
var _base_smoothed_fov: float = 62.0
var _fov_kick_current: float = 0.0
var _fov_kick_impulse: float = 0.0

var _shake_active: bool = false
var _shake_elapsed: float = 0.0
var _shake_duration: float = 0.25
var _shake_amplitude: float = 0.0
var _shake_roll_rad: float = 0.0

var _shot_follow_active: bool = false
var _shot_follow_elapsed: float = 0.0
var _rmb_dragging: bool = false
var _menu_orbit_mode: bool = false
var _menu_orbit_angle: float = 0.35


func set_menu_orbit_mode(enabled: bool) -> void:
	_menu_orbit_mode = enabled
	if not enabled and _target != null:
		global_position = _target.global_position + target_offset + _compute_shoulder_world_offset()
		if _spring_arm != null:
			_spring_arm.spring_length = spring_length
		_target_yaw_rad = 0.0
		_current_yaw_rad = 0.0
		_target_pitch_rad = deg_to_rad(default_pitch_deg)
		_current_pitch_rad = _target_pitch_rad


func _ready() -> void:
	add_to_group("follow_camera")
	_target_pitch_rad = deg_to_rad(default_pitch_deg)
	_current_pitch_rad = _target_pitch_rad
	_base_smoothed_fov = base_fov

	if _spring_arm != null:
		_spring_arm.spring_length = spring_length
		_spring_arm.collision_mask = 1 # World layer only

	if _camera != null:
		_camera.fov = base_fov

	_resolve_targets()
	_snap_to_target()


func _resolve_targets() -> void:
	if not target_path.is_empty():
		var t: Node = get_node_or_null(target_path)
		if t is Node3D:
			_target = t as Node3D
	if _target == null:
		var players: Array[Node] = get_tree().get_nodes_in_group("player")
		if players.size() > 0 and players[0] is Node3D:
			_target = players[0] as Node3D

	if not ball_path.is_empty():
		var b: Node = get_node_or_null(ball_path)
		if b is Node3D:
			set_ball(b as Node3D)
	if _ball == null:
		var balls: Array[Node] = get_tree().get_nodes_in_group("soccer_ball")
		if balls.size() > 0 and balls[0] is Node3D:
			set_ball(balls[0] as Node3D)


func _compute_shoulder_world_offset() -> Vector3:
	var right_dir: Vector3 = Basis(Vector3.UP, _current_yaw_rad) * Vector3.RIGHT
	return right_dir * shoulder_offset_x


func _snap_to_target() -> void:
	if _target != null:
		global_position = _target.global_position + target_offset + _compute_shoulder_world_offset()
	if _yaw_pivot != null:
		_yaw_pivot.rotation.y = _current_yaw_rad
	if _pitch_pivot != null:
		_pitch_pivot.rotation.x = _current_pitch_rad


func set_target(target_node: Node3D) -> void:
	_target = target_node
	_snap_to_target()


func set_ball(ball_node: Node3D) -> void:
	if _ball == ball_node:
		return
	if _ball is SoccerBall:
		var old_sb: SoccerBall = _ball as SoccerBall
		if old_sb.ball_reset.is_connected(_on_ball_reset):
			old_sb.ball_reset.disconnect(_on_ball_reset)
	_ball = ball_node
	if _ball is SoccerBall:
		var new_sb: SoccerBall = _ball as SoccerBall
		if not new_sb.ball_reset.is_connected(_on_ball_reset):
			new_sb.ball_reset.connect(_on_ball_reset)


func _on_ball_reset(_new_pos: Vector3) -> void:
	_shot_follow_active = false
	_shot_follow_elapsed = 0.0


func on_player_movement_state(_state_name: String, _speed_mps: float, sprinting: bool) -> void:
	_is_sprinting = sprinting


func apply_look_delta(delta_pixels: Vector2) -> void:
	_target_yaw_rad -= deg_to_rad(delta_pixels.x * touch_sensitivity)
	_target_pitch_rad = clampf(
		_target_pitch_rad - deg_to_rad(delta_pixels.y * touch_sensitivity),
		deg_to_rad(min_pitch_deg),
		deg_to_rad(max_pitch_deg)
	)


func trigger_fov_kick(degrees: float) -> void:
	_fov_kick_impulse = maxf(_fov_kick_impulse, degrees)


func trigger_shake(amplitude: float, duration_sec: float = 0.25, roll_deg: float = 1.4) -> void:
	_shake_active = true
	_shake_elapsed = 0.0
	_shake_duration = maxf(duration_sec, 0.08)
	_shake_amplitude = maxf(_shake_amplitude, amplitude)
	_shake_roll_rad = maxf(_shake_roll_rad, deg_to_rad(roll_deg))


func on_ball_kicked(power_ratio: float, _impact_position: Vector3) -> void:
	var p: float = clampf(power_ratio, 0.0, 1.0)
	if p < 0.15:
		return
	# Crisp +6 deg to +10 deg FOV kick that pops rapidly and eases smoothly back
	trigger_fov_kick(lerpf(6.5, 11.2, p))
	# Damped 0.25s screen shake proportional to shot power
	trigger_shake(lerpf(0.11, 0.25, p), 0.25, lerpf(1.0, 2.2, p))
	# Activate 1.4s dynamic ball-flight tracking (rotation + subtle lead keeping player visible below)
	if p >= 0.25:
		_shot_follow_active = true
		_shot_follow_elapsed = 0.0


func on_aerial_kicked(kick_mode: String, power_ratio: float, _impact_position: Vector3) -> void:
	var p: float = clampf(power_ratio, 0.5, 1.0)
	var is_bicycle: bool = (kick_mode == "CHILENA")
	trigger_fov_kick(lerpf(8.5, 11.8, p) if is_bicycle else lerpf(7.5, 10.5, p))
	trigger_shake(0.30 if is_bicycle else 0.24, 0.28, 2.5 if is_bicycle else 1.8)
	_shot_follow_active = true
	_shot_follow_elapsed = 0.0


func on_shot_profile_fired(profile_name: String, power_ratio: float) -> void:
	var p: float = clampf(power_ratio, 0.0, 1.0)
	if profile_name == "POWER":
		trigger_fov_kick(lerpf(11.0, 13.6, p))
		trigger_shake(lerpf(0.28, 0.38, p), 0.34, lerpf(2.2, 3.1, p))
		_shot_follow_active = true
		_shot_follow_elapsed = 0.0


func snap_to_kickoff_framing(target_pos: Vector3, yaw_rad: float = 0.0) -> void:
	_shot_follow_active = false
	_shot_follow_elapsed = 0.0
	_shake_active = false
	_shake_elapsed = 0.0
	_shake_amplitude = 0.0
	_shake_roll_rad = 0.0
	_fov_kick_impulse = 0.0
	_fov_kick_current = 0.0
	_target_yaw_rad = yaw_rad
	_current_yaw_rad = yaw_rad
	_target_pitch_rad = deg_to_rad(default_pitch_deg)
	_current_pitch_rad = _target_pitch_rad
	global_position = target_pos + target_offset + _compute_shoulder_world_offset()
	if _yaw_pivot != null:
		_yaw_pivot.rotation.y = _current_yaw_rad
	if _pitch_pivot != null:
		_pitch_pivot.rotation.x = _current_pitch_rad
	if _spring_arm != null:
		_spring_arm.spring_length = spring_length
	if _camera != null:
		_camera.h_offset = 0.0
		_camera.v_offset = 0.0
		_camera.rotation.z = 0.0
		_camera.fov = base_fov
	force_update_transform()
	if _camera != null:
		_camera.force_update_transform()


func on_goal_scored(_goal_id: String, _impact_position: Vector3, speed_kmh: float) -> void:
	var intensity: float = clampf(speed_kmh / 100.0, 0.35, 0.85)
	trigger_fov_kick(3.5 * intensity)
	trigger_shake(0.14 * intensity, 0.25, 1.1 * intensity)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			_rmb_dragging = mb.pressed
	elif event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		if _rmb_dragging or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			_target_yaw_rad -= deg_to_rad(mm.relative.x * mouse_sensitivity)
			_target_pitch_rad = clampf(
				_target_pitch_rad - deg_to_rad(mm.relative.y * mouse_sensitivity),
				deg_to_rad(min_pitch_deg),
				deg_to_rad(max_pitch_deg)
			)


func _compute_shot_follow_envelope() -> float:
	if not _shot_follow_active or post_shot_follow_duration <= 0.05:
		return 0.0
	var t: float = _shot_follow_elapsed
	var dur: float = post_shot_follow_duration
	if t >= dur:
		return 0.0
	var ramp_in: float = smoothstep(0.0, 0.22, t)
	var ramp_out: float = 1.0 - smoothstep(dur - 0.45, dur, t)
	return clampf(ramp_in * ramp_out, 0.0, 1.0)


func _physics_process(delta: float) -> void:
	if _menu_orbit_mode:
		_menu_orbit_angle = fmod(_menu_orbit_angle + delta * 0.14, TAU)
		var orbit_center: Vector3 = Vector3(0.0, 2.8, -8.0)
		var orbit_r: float = 28.0
		var cam_pos: Vector3 = orbit_center + Vector3(sin(_menu_orbit_angle) * orbit_r, 9.2, cos(_menu_orbit_angle) * orbit_r)
		global_position = global_position.lerp(orbit_center, 1.0 - exp(-4.0 * delta))
		if _yaw_pivot != null:
			_yaw_pivot.rotation.y = atan2(cam_pos.x - orbit_center.x, cam_pos.z - orbit_center.z)
		if _pitch_pivot != null:
			_pitch_pivot.rotation.x = deg_to_rad(-19.5)
		if _spring_arm != null:
			_spring_arm.spring_length = orbit_r
		if _camera != null:
			_camera.fov = lerpf(_camera.fov, 54.0, 1.0 - exp(-4.0 * delta))
			_camera.position = Vector3.ZERO
			_camera.rotation = Vector3.ZERO
		return

	if _target == null:
		_resolve_targets()
		if _target == null:
			return

	# Advance post-shot 1.4s dynamic follow timer
	var shot_env: float = 0.0
	if _shot_follow_active:
		_shot_follow_elapsed += delta
		if _shot_follow_elapsed >= post_shot_follow_duration:
			_shot_follow_active = false
			_shot_follow_elapsed = 0.0
			shot_env = 0.0
		else:
			shot_env = _compute_shot_follow_envelope()

	# Smoothly track player with elevated over-the-shoulder framing so ball & player always stay clearly framed
	var desired_focus: Vector3 = _target.global_position + target_offset + _compute_shoulder_world_offset()
	if _target is CharacterBody3D:
		var cb: CharacterBody3D = _target as CharacterBody3D
		var horiz_vel: Vector3 = Vector3(cb.velocity.x, 0.0, cb.velocity.z)
		desired_focus += horiz_vel * velocity_lookahead

	var flight_yaw_lead: float = 0.0
	var flight_pitch_lead: float = 0.0
	if _ball != null:
		var to_ball: Vector3 = _ball.global_position - _target.global_position
		if shot_env > 0.001:
			# Keep translation modest (~max 2.1m) so the player stays visible in the lower frame,
			# while gently rotating yaw & pitch to accompany the curved ball flight into the goal!
			var horiz_ball: Vector3 = Vector3(to_ball.x, 0.0, to_ball.z)
			var clamped_lead: Vector3 = horiz_ball * 0.13
			if clamped_lead.length() > 2.1:
				clamped_lead = clamped_lead.normalized() * 2.1
			var flight_bias: Vector3 = Vector3(
				clamped_lead.x,
				clampf(to_ball.y * 0.14, 0.0, 0.42),
				clamped_lead.z
			)
			desired_focus += flight_bias * shot_env

			if horiz_ball.length_squared() > 1.0:
				var ball_yaw: float = atan2(-horiz_ball.x, -horiz_ball.z)
				var yaw_diff: float = wrapf(ball_yaw - _target_yaw_rad, -PI, PI)
				flight_yaw_lead = clampf(yaw_diff * 0.35, deg_to_rad(-8.5), deg_to_rad(8.5)) * shot_env
			var elev_factor: float = clampf((to_ball.y - 0.5) / 3.5, 0.0, 1.0)
			flight_pitch_lead = deg_to_rad(lerpf(3.2, 6.2, elev_factor)) * shot_env
		elif to_ball.length() < 8.0:
			var flat_offset: Vector3 = Vector3(to_ball.x, 0.0, to_ball.z)
			desired_focus += flat_offset * ball_focus_weight

	var pos_rate: float = lerpf(position_smooth_speed, 7.5, shot_env)
	var pos_alpha: float = 1.0 - exp(-pos_rate * delta)
	global_position = global_position.lerp(desired_focus, pos_alpha)

	# Smooth rotation damping + subtle look-toward ball flight arc
	var rot_alpha: float = 1.0 - exp(-rotation_smooth_speed * delta)
	var dynamic_yaw_target: float = _target_yaw_rad + flight_yaw_lead
	var dynamic_pitch_target: float = clampf(_target_pitch_rad + flight_pitch_lead, deg_to_rad(min_pitch_deg), deg_to_rad(-8.0))
	_current_yaw_rad = lerp_angle(_current_yaw_rad, dynamic_yaw_target, rot_alpha)
	_current_pitch_rad = lerpf(_current_pitch_rad, dynamic_pitch_target, rot_alpha)

	if _yaw_pivot != null:
		_yaw_pivot.rotation.y = _current_yaw_rad
	if _pitch_pivot != null:
		_pitch_pivot.rotation.x = _current_pitch_rad

	# Gentle spring-arm adjustment keeping player fully in view
	if _spring_arm != null:
		var target_arm_len: float = spring_length - 0.25 * shot_env
		var arm_alpha: float = 1.0 - exp(-7.5 * delta)
		_spring_arm.spring_length = lerpf(_spring_arm.spring_length, target_arm_len, arm_alpha)

	# Dynamic sprint FOV + snappy FOV kick (+6..+10 deg) + subtle broadcast zoom + 0.25s damped screen shake
	if _camera != null:
		var target_base_fov: float = sprint_fov if _is_sprinting else base_fov
		var base_alpha: float = 1.0 - exp(-fov_smooth_speed * delta)
		_base_smoothed_fov = lerpf(_base_smoothed_fov, target_base_fov, base_alpha)

		# Fast attack on kick impulse so the +6..10 deg punch is immediately felt, then smooth exponential decay
		var kick_attack: float = 1.0 - exp(-42.0 * delta)
		_fov_kick_current = lerpf(_fov_kick_current, _fov_kick_impulse, kick_attack)
		_fov_kick_impulse *= exp(-4.5 * delta)
		if _fov_kick_impulse < 0.02 and _fov_kick_current < 0.02:
			_fov_kick_impulse = 0.0
			_fov_kick_current = 0.0

		var flight_zoom_deg: float = -3.6 * shot_env * smoothstep(0.18, 0.48, _shot_follow_elapsed)
		_camera.fov = clampf(_base_smoothed_fov + _fov_kick_current + flight_zoom_deg, 50.0, 92.0)

		if _shake_active:
			_shake_elapsed += delta
			if _shake_elapsed >= _shake_duration:
				_shake_active = false
				_shake_elapsed = 0.0
				_shake_amplitude = 0.0
				_shake_roll_rad = 0.0
				_camera.h_offset = 0.0
				_camera.v_offset = 0.0
				_camera.rotation.z = 0.0
			else:
				var progress: float = _shake_elapsed / _shake_duration
				var env: float = exp(-6.5 * _shake_elapsed) * (1.0 - progress)
				_camera.h_offset = sin(_shake_elapsed * 62.0) * _shake_amplitude * env
				_camera.v_offset = cos(_shake_elapsed * 74.0 + 0.6) * _shake_amplitude * 0.85 * env
				_camera.rotation.z = sin(_shake_elapsed * 52.0 + 1.2) * _shake_roll_rad * env
		else:
			_camera.h_offset = 0.0
			_camera.v_offset = 0.0
			_camera.rotation.z = 0.0


func get_yaw() -> float:
	return _current_yaw_rad


func get_camera_fov() -> float:
	if _camera != null:
		return _camera.fov
	return base_fov


func get_camera() -> Camera3D:
	return _camera


func get_effective_spring_length() -> float:
	if _spring_arm != null:
		return _spring_arm.get_hit_length()
	return spring_length


func is_shaking() -> bool:
	return _shake_active


func is_shot_following() -> bool:
	return _shot_follow_active
