class_name FollowCamera
extends Node3D
## Dynamic stadium camera supporting PRO_CAM (3rd-person SpringArm3D), TV_BROADCAST (EA FC elevated sideline),
## and REPLAY_GOAL_CAM (cinematic slow-motion Instant Replay), with smooth transitions and auto-adapted control yaw.

signal camera_mode_changed(mode_name: String)

enum CameraMode {
	PRO_CAM,
	TV_BROADCAST,
	REPLAY_GOAL_CAM,
}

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

@export_group("TV Broadcast Camera (EA FC Style)")
@export_range(18.0, 31.2, 0.2) var tv_sideline_x: float = 29.8
@export_range(10.0, 22.0, 0.2) var tv_height_y: float = 16.5
@export_range(34.0, 58.0, 0.5) var tv_base_fov: float = 48.0
@export_range(30.0, 48.0, 0.5) var tv_box_zoom_fov: float = 40.0
@export_range(1.5, 12.0, 0.2) var tv_pos_smooth: float = 4.5
@export_range(2.0, 14.0, 0.2) var tv_look_smooth: float = 6.0

@onready var _yaw_pivot: Node3D = $YawPivot as Node3D
@onready var _pitch_pivot: Node3D = $YawPivot/PitchPivot as Node3D
@onready var _spring_arm: SpringArm3D = $YawPivot/PitchPivot/SpringArm3D as SpringArm3D
@onready var _camera: Camera3D = $YawPivot/PitchPivot/SpringArm3D/CameraMount/Camera3D as Camera3D

var _target: Node3D = null
var _ball: Node3D = null

var _camera_mode: int = CameraMode.PRO_CAM
var _pre_replay_mode: int = CameraMode.PRO_CAM
var _mode_blend_t: float = 1.0
var _mode_blend_duration: float = 0.38
var _blend_from_xform: Transform3D = Transform3D.IDENTITY
var _blend_from_fov: float = 62.0

var _tv_cam_pos: Vector3 = Vector3(27.6, 14.4, 0.0)
var _tv_look_target: Vector3 = Vector3(0.0, 1.0, 0.0)
var _tv_yaw_rad: float = PI * 0.5
var _tv_initialized: bool = false

var _replay_cam_pos: Vector3 = Vector3(4.5, 1.35, -34.0)
var _replay_look_target: Vector3 = Vector3(0.0, 1.1, -41.5)
var _replay_fov: float = 38.0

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
	if _camera != null and enabled:
		_camera.top_level = false
		_camera.position = Vector3.ZERO
		_camera.rotation = Vector3.ZERO
	if not enabled and _target != null:
		global_position = _target.global_position + target_offset + _compute_shoulder_world_offset()
		if _spring_arm != null:
			_spring_arm.spring_length = spring_length
		_target_yaw_rad = 0.0
		_current_yaw_rad = 0.0
		_target_pitch_rad = deg_to_rad(default_pitch_deg)
		_current_pitch_rad = _target_pitch_rad
		_tv_initialized = false
		if _camera != null:
			_camera.top_level = (_camera_mode == CameraMode.TV_BROADCAST or _camera_mode == CameraMode.REPLAY_GOAL_CAM)
			if not _camera.top_level:
				_camera.position = Vector3.ZERO
				_camera.rotation = Vector3.ZERO
				_camera.fov = base_fov


func is_menu_orbit_mode() -> bool:
	return _menu_orbit_mode


func get_camera_mode_name() -> String:
	match _camera_mode:
		CameraMode.TV_BROADCAST:
			return "TV_BROADCAST"
		CameraMode.REPLAY_GOAL_CAM:
			return "REPLAY_GOAL_CAM"
		_:
			return "PRO_CAM"


func is_tv_broadcast_mode() -> bool:
	return _camera_mode == CameraMode.TV_BROADCAST


func is_replay_camera_active() -> bool:
	return _camera_mode == CameraMode.REPLAY_GOAL_CAM


func toggle_camera_mode() -> String:
	if _camera_mode == CameraMode.REPLAY_GOAL_CAM:
		return get_camera_mode_name()
	if _camera_mode == CameraMode.PRO_CAM:
		set_camera_mode("TV_BROADCAST")
	else:
		set_camera_mode("PRO_CAM")
	return get_camera_mode_name()


func set_camera_mode(mode_name: String, instant: bool = false) -> void:
	var target_mode: int = CameraMode.PRO_CAM
	if mode_name == "TV_BROADCAST" or mode_name == "TV":
		target_mode = CameraMode.TV_BROADCAST
	elif mode_name == "REPLAY_GOAL_CAM":
		target_mode = CameraMode.REPLAY_GOAL_CAM

	if target_mode == _camera_mode and not instant:
		return

	if _camera != null:
		_blend_from_xform = _camera.global_transform
		_blend_from_fov = _camera.fov

	_camera_mode = target_mode
	if _camera_mode != CameraMode.REPLAY_GOAL_CAM:
		_pre_replay_mode = _camera_mode

	if instant:
		_mode_blend_t = 1.0
	else:
		_mode_blend_t = 0.0

	if _camera_mode == CameraMode.TV_BROADCAST:
		_tv_initialized = false
		if _camera != null:
			_camera.top_level = true
	elif _camera_mode == CameraMode.PRO_CAM:
		if _camera != null:
			if instant:
				_camera.top_level = false
				_camera.position = Vector3.ZERO
				_camera.rotation = Vector3.ZERO
			else:
				_camera.top_level = true

	camera_mode_changed.emit(get_camera_mode_name())


func enter_replay_camera(cam_pos: Vector3, look_target: Vector3, fov_deg: float = 38.0) -> void:
	if _camera_mode != CameraMode.REPLAY_GOAL_CAM:
		_pre_replay_mode = _camera_mode
	_camera_mode = CameraMode.REPLAY_GOAL_CAM
	_replay_cam_pos = cam_pos
	_replay_look_target = look_target
	_replay_fov = clampf(fov_deg, 24.0, 75.0)
	_mode_blend_t = 1.0
	if _camera != null:
		_camera.top_level = true
		_apply_replay_camera_now()
	camera_mode_changed.emit("REPLAY_GOAL_CAM")


func update_replay_camera(cam_pos: Vector3, look_target: Vector3, fov_deg: float = 38.0) -> void:
	_replay_cam_pos = cam_pos
	_replay_look_target = look_target
	_replay_fov = clampf(fov_deg, 24.0, 75.0)
	if _camera_mode == CameraMode.REPLAY_GOAL_CAM and _camera != null:
		_apply_replay_camera_now()


func exit_replay_camera() -> void:
	if _camera_mode != CameraMode.REPLAY_GOAL_CAM:
		return
	var restore_name: String = "TV_BROADCAST" if _pre_replay_mode == CameraMode.TV_BROADCAST else "PRO_CAM"
	set_camera_mode(restore_name, true)


var _cinematic_override: bool = false


func enter_cinematic_override(cam_pos: Vector3, look_target: Vector3, fov_deg: float = 46.0) -> void:
	_cinematic_override = true
	if _camera != null:
		_camera.top_level = true
		_camera.current = true
	update_cinematic_override(cam_pos, look_target, fov_deg)


func update_cinematic_override(cam_pos: Vector3, look_target: Vector3, fov_deg: float = 46.0) -> void:
	if not _cinematic_override or _camera == null:
		return
	_camera.global_position = cam_pos
	if cam_pos.distance_squared_to(look_target) > 0.002:
		_camera.look_at(look_target, Vector3.UP)
	_camera.fov = clampf(fov_deg, 24.0, 82.0)
	_camera.h_offset = 0.0
	_camera.v_offset = 0.0


func update_cinematic_transform(xform: Transform3D, fov_deg: float) -> void:
	if not _cinematic_override or _camera == null:
		return
	_camera.global_transform = xform
	_camera.fov = clampf(fov_deg, 24.0, 82.0)
	_camera.h_offset = 0.0
	_camera.v_offset = 0.0


func exit_cinematic_override() -> void:
	if not _cinematic_override:
		return
	_cinematic_override = false
	if _camera != null:
		if _camera_mode == CameraMode.PRO_CAM:
			_camera.top_level = false
			_camera.position = Vector3.ZERO
			_camera.rotation = Vector3.ZERO
			_camera.fov = base_fov
		elif _camera_mode == CameraMode.TV_BROADCAST:
			_camera.top_level = true
			_tv_initialized = false


func is_cinematic_override_active() -> bool:
	return _cinematic_override


func get_live_gameplay_camera_transform() -> Transform3D:
	if _camera_mode == CameraMode.TV_BROADCAST:
		var focus: Vector3 = _ball.global_position if _ball != null else Vector3.ZERO
		var tv_p: Vector3 = Vector3(tv_sideline_x, tv_height_y, clampf(focus.z * 0.68, -26.0, 26.0))
		var tv_l: Vector3 = Vector3(clampf(focus.x * 0.40, -10.0, 10.0), 1.0, clampf(focus.z * 0.90, -39.0, 39.0))
		return Transform3D(Basis.looking_at((tv_l - tv_p).normalized(), Vector3.UP), tv_p)
	if _spring_arm != null:
		return _spring_arm.global_transform * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, spring_length))
	return _camera.global_transform if _camera != null else Transform3D.IDENTITY


func get_live_gameplay_fov() -> float:
	return tv_base_fov if _camera_mode == CameraMode.TV_BROADCAST else base_fov


func _apply_replay_camera_now() -> void:
	if _camera == null:
		return
	_camera.global_position = _replay_cam_pos
	if _replay_cam_pos.distance_squared_to(_replay_look_target) > 0.002:
		_camera.look_at(_replay_look_target, Vector3.UP)
	_camera.fov = _replay_fov
	_camera.h_offset = 0.0
	_camera.v_offset = 0.0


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
	if _camera_mode != CameraMode.PRO_CAM:
		return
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


func on_post_hit(_world_position: Vector3, speed_mps: float) -> void:
	# Broadcast post-impact micro shake + subtle FOV punch, proportional to impact speed.
	# Wired from SoccerBall.post_hit (GoalFrame layer); the ball's 0.20s cooldown avoids repeats.
	var p: float = clampf(speed_mps / 28.0, 0.0, 1.0)
	if p < 0.12:
		return
	trigger_shake(lerpf(0.10, 0.22, p), 0.22, lerpf(1.0, 2.0, p))
	trigger_fov_kick(lerpf(1.5, 3.0, p))


func snap_to_kickoff_framing(target_pos: Vector3, yaw_rad: float = 0.0) -> void:
	_shot_follow_active = false
	_shot_follow_elapsed = 0.0
	_shake_active = false
	_shake_elapsed = 0.0
	_shake_amplitude = 0.0
	_shake_roll_rad = 0.0
	_fov_kick_impulse = 0.0
	_fov_kick_current = 0.0
	_mode_blend_t = 1.0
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
		if _camera_mode == CameraMode.TV_BROADCAST:
			_tv_initialized = false
			_camera.top_level = true
			_update_tv_broadcast_camera(0.016, true)
		elif _camera_mode == CameraMode.PRO_CAM:
			_camera.top_level = false
			_camera.position = Vector3.ZERO
			_camera.rotation = Vector3.ZERO
			_camera.fov = base_fov
	force_update_transform()
	if _camera != null:
		_camera.force_update_transform()


func on_goal_scored(_goal_id: String, _impact_position: Vector3, speed_kmh: float) -> void:
	var intensity: float = clampf(speed_kmh / 100.0, 0.35, 0.85)
	trigger_fov_kick(3.5 * intensity)
	trigger_shake(0.14 * intensity, 0.25, 1.1 * intensity)


func _unhandled_input(event: InputEvent) -> void:
	if not _menu_orbit_mode and _camera_mode != CameraMode.REPLAY_GOAL_CAM:
		if event.is_action_pressed("toggle_camera"):
			toggle_camera_mode()
			return
	if _camera_mode != CameraMode.PRO_CAM:
		return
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


func _update_tv_broadcast_camera(delta: float, snap_now: bool = false) -> void:
	if _camera == null:
		return

	# Predictive ball focus blended gently with controlled player for EA FC sideline clarity
	var focus_pt: Vector3 = Vector3.ZERO
	if _ball != null and is_instance_valid(_ball):
		focus_pt = _ball.global_position
		if _ball is SoccerBall:
			var sb: SoccerBall = _ball as SoccerBall
			var bv: Vector3 = Vector3(sb.linear_velocity.x, 0.0, sb.linear_velocity.z)
			if bv.length() > 14.0:
				bv = bv.normalized() * 14.0
			focus_pt += bv * 0.26
		if _target != null and is_instance_valid(_target) and _target.global_position.distance_to(_ball.global_position) < 12.0:
			focus_pt = focus_pt.lerp(_target.global_position, 0.16)
	elif _target != null and is_instance_valid(_target):
		focus_pt = _target.global_position

	# Dynamic broadcast zoom when play enters either penalty box (|Z| in [20..36])
	var box_t: float = smoothstep(19.0, 36.0, absf(focus_pt.z))
	var goal_z: float = -42.0 if focus_pt.z <= 0.0 else 42.0

	# Elevated East sideline gantry camera (inside EastLEDBoard X=31.7, clear unobstructed sightline!)
	var desired_cam_pos: Vector3 = Vector3(
		lerpf(tv_sideline_x, tv_sideline_x - 4.4, box_t) + clampf(focus_pt.x * 0.14, -2.2, 2.2),
		lerpf(tv_height_y, tv_height_y - 2.6, box_t),
		clampf(focus_pt.z * 0.86, -31.0, 31.0)
	)
	var desired_look: Vector3 = Vector3(
		clampf(focus_pt.x * 0.85, -18.0, 18.0),
		clampf(focus_pt.y * 0.40 + 0.85, 0.85, 3.2),
		lerpf(focus_pt.z, goal_z, 0.18 * box_t)
	)

	if snap_now or not _tv_initialized:
		_tv_cam_pos = desired_cam_pos
		_tv_look_target = desired_look
		_tv_initialized = true
	else:
		var p_alpha: float = 1.0 - exp(-tv_pos_smooth * delta)
		var l_alpha: float = 1.0 - exp(-tv_look_smooth * delta)
		_tv_cam_pos = _tv_cam_pos.lerp(desired_cam_pos, p_alpha)
		_tv_look_target = _tv_look_target.lerp(desired_look, l_alpha)

	var desired_fov: float = lerpf(tv_base_fov, tv_box_zoom_fov, box_t)
	if _fov_kick_impulse > 0.01 or _fov_kick_current > 0.01:
		_fov_kick_current = lerpf(_fov_kick_current, _fov_kick_impulse * 0.45, 1.0 - exp(-36.0 * delta))
		_fov_kick_impulse *= exp(-5.0 * delta)
	else:
		_fov_kick_current = 0.0

	# Compute exact broadcast transform
	var tv_basis: Basis = Transform3D(Basis.IDENTITY, _tv_cam_pos).looking_at(_tv_look_target, Vector3.UP).basis
	var tv_xform: Transform3D = Transform3D(tv_basis, _tv_cam_pos)
	var final_fov: float = clampf(desired_fov + _fov_kick_current, 26.0, 56.0)

	# Smooth glide when transitioning from PRO_CAM -> TV_BROADCAST
	if _mode_blend_t < 1.0:
		_mode_blend_t = minf(1.0, _mode_blend_t + delta / maxf(_mode_blend_duration, 0.05))
		var u: float = smoothstep(0.0, 1.0, _mode_blend_t)
		_camera.global_transform = _blend_from_xform.interpolate_with(tv_xform, u)
		_camera.fov = lerpf(_blend_from_fov, final_fov, u)
	else:
		_camera.global_transform = tv_xform
		_camera.fov = lerpf(_camera.fov, final_fov, 1.0 - exp(-6.0 * delta))

	# Keep camera yaw synced so WASD & Touch Joystick map seamlessly to screen directions!
	var cam_fwd_xz: Vector3 = -tv_basis.z
	cam_fwd_xz.y = 0.0
	if cam_fwd_xz.length_squared() > 0.0001:
		cam_fwd_xz = cam_fwd_xz.normalized()
		_tv_yaw_rad = atan2(-cam_fwd_xz.x, -cam_fwd_xz.z)

	# Subtle screen shake on booming TV shots
	if _shake_active:
		_shake_elapsed += delta
		if _shake_elapsed >= _shake_duration:
			_shake_active = false
			_shake_elapsed = 0.0
			_shake_amplitude = 0.0
			_camera.h_offset = 0.0
			_camera.v_offset = 0.0
		else:
			var progress: float = _shake_elapsed / _shake_duration
			var env: float = exp(-7.0 * _shake_elapsed) * (1.0 - progress) * 0.55
			_camera.h_offset = sin(_shake_elapsed * 62.0) * _shake_amplitude * env
			_camera.v_offset = cos(_shake_elapsed * 74.0 + 0.6) * _shake_amplitude * env
	else:
		_camera.h_offset = 0.0
		_camera.v_offset = 0.0


func _physics_process(delta: float) -> void:
	if _menu_orbit_mode:
		_menu_orbit_angle = fmod(_menu_orbit_angle + delta * 0.24, TAU)
		var hero_pos: Vector3 = _target.global_position if (_target != null and is_instance_valid(_target)) else Vector3(0.0, 0.0, 2.2)
		var orbit_r: float = 4.95
		var cam_pos: Vector3 = hero_pos + Vector3(sin(_menu_orbit_angle) * orbit_r, 1.72 + sin(_menu_orbit_angle * 2.0) * 0.14, cos(_menu_orbit_angle) * orbit_r)
		# Frame #10 slightly right-of-center so the left Broadcast Menu rail sits over clean illuminated stadium depth!
		var to_hero: Vector3 = (hero_pos - cam_pos)
		to_hero.y = 0.0
		var cam_right: Vector3 = Vector3.RIGHT
		if to_hero.length_squared() > 0.01:
			cam_right = to_hero.normalized().cross(Vector3.UP).normalized()
		var look_pt: Vector3 = hero_pos + Vector3(0.0, 1.18, 0.0) - cam_right * 0.92
		if _camera != null:
			_camera.top_level = true
			_camera.current = true
			_camera.global_position = _camera.global_position.lerp(cam_pos, 1.0 - exp(-5.0 * delta)) if _camera.global_position.distance_to(cam_pos) < 12.0 else cam_pos
			if _camera.global_position.distance_squared_to(look_pt) > 0.01:
				_camera.look_at(look_pt, Vector3.UP)
			_camera.fov = lerpf(_camera.fov, 42.0, 1.0 - exp(-4.5 * delta))
			_camera.h_offset = 0.0
			_camera.v_offset = 0.0
		return

	if _cinematic_override:
		return

	if _camera_mode == CameraMode.REPLAY_GOAL_CAM:
		_apply_replay_camera_now()
		return

	if _target == null:
		_resolve_targets()
		if _target == null and _ball == null:
			return

	if _camera_mode == CameraMode.TV_BROADCAST:
		_update_tv_broadcast_camera(delta, false)
		return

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

		var kick_attack: float = 1.0 - exp(-42.0 * delta)
		_fov_kick_current = lerpf(_fov_kick_current, _fov_kick_impulse, kick_attack)
		_fov_kick_impulse *= exp(-4.5 * delta)
		if _fov_kick_impulse < 0.02 and _fov_kick_current < 0.02:
			_fov_kick_impulse = 0.0
			_fov_kick_current = 0.0

		var flight_zoom_deg: float = -3.6 * shot_env * smoothstep(0.18, 0.48, _shot_follow_elapsed)
		var pro_fov: float = clampf(_base_smoothed_fov + _fov_kick_current + flight_zoom_deg, 50.0, 92.0)

		# Smoothly blend back into PRO_CAM SpringArm3D after toggling out of TV_BROADCAST
		if _mode_blend_t < 1.0:
			_mode_blend_t = minf(1.0, _mode_blend_t + delta / maxf(_mode_blend_duration, 0.05))
			var u: float = smoothstep(0.0, 1.0, _mode_blend_t)
			var rig_xform: Transform3D = _spring_arm.global_transform * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, _spring_arm.get_hit_length()))
			_camera.top_level = true
			_camera.global_transform = _blend_from_xform.interpolate_with(rig_xform, u)
			_camera.fov = lerpf(_blend_from_fov, pro_fov, u)
			if _mode_blend_t >= 1.0:
				_camera.top_level = false
				_camera.position = Vector3.ZERO
				_camera.rotation = Vector3.ZERO
		else:
			if _camera.top_level:
				_camera.top_level = false
				_camera.position = Vector3.ZERO
				_camera.rotation = Vector3.ZERO
			_camera.fov = pro_fov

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
	if _camera_mode == CameraMode.TV_BROADCAST:
		return _tv_yaw_rad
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
