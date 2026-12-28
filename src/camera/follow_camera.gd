class_name FollowCamera
extends Node3D
## Dynamic third-person stadium camera with SpringArm3D, independent damping, orbit look, and sprint FOV kick.

@export var target_path: NodePath
@export var ball_path: NodePath

@export_group("Follow & Framing")
@export var target_offset: Vector3 = Vector3(0.0, 1.55, 0.0)
@export_range(1.0, 25.0, 0.5) var position_smooth_speed: float = 9.5
@export_range(1.0, 25.0, 0.5) var rotation_smooth_speed: float = 12.0
@export_range(0.0, 2.0, 0.05) var velocity_lookahead: float = 0.22
@export_range(0.0, 0.45, 0.02) var ball_focus_weight: float = 0.14

@export_group("Orbit & Tilt")
@export_range(-45.0, -5.0, 0.5) var default_pitch_deg: float = -16.5
@export_range(-60.0, -10.0, 0.5) var min_pitch_deg: float = -42.0
@export_range(-20.0, 10.0, 0.5) var max_pitch_deg: float = -4.0
@export_range(0.05, 1.0, 0.01) var mouse_sensitivity: float = 0.22
@export_range(0.05, 1.0, 0.01) var touch_sensitivity: float = 0.28
@export_range(3.0, 12.0, 0.1) var spring_length: float = 6.2

@export_group("Dynamic FOV & Game Feel")
@export_range(45.0, 80.0, 0.5) var base_fov: float = 62.0
@export_range(55.0, 95.0, 0.5) var sprint_fov: float = 72.0
@export_range(1.0, 20.0, 0.5) var fov_smooth_speed: float = 6.5

@onready var _yaw_pivot: Node3D = $YawPivot as Node3D
@onready var _pitch_pivot: Node3D = $YawPivot/PitchPivot as Node3D
@onready var _spring_arm: SpringArm3D = $YawPivot/PitchPivot/SpringArm3D as SpringArm3D
@onready var _camera: Camera3D = $YawPivot/PitchPivot/SpringArm3D/Camera3D as Camera3D

var _target: Node3D = null
var _ball: Node3D = null

var _target_yaw_rad: float = 0.0
var _current_yaw_rad: float = 0.0
var _target_pitch_rad: float = deg_to_rad(-16.5)
var _current_pitch_rad: float = deg_to_rad(-16.5)

var _is_sprinting: bool = false
var _fov_kick_offset: float = 0.0
var _shake_trauma: float = 0.0
var _shake_time: float = 0.0
var _rmb_dragging: bool = false


func _ready() -> void:
	add_to_group("follow_camera")
	_target_pitch_rad = deg_to_rad(default_pitch_deg)
	_current_pitch_rad = _target_pitch_rad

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
			_ball = b as Node3D
	if _ball == null:
		var balls: Array[Node] = get_tree().get_nodes_in_group("soccer_ball")
		if balls.size() > 0 and balls[0] is Node3D:
			_ball = balls[0] as Node3D


func _snap_to_target() -> void:
	if _target != null:
		global_position = _target.global_position + target_offset
	if _yaw_pivot != null:
		_yaw_pivot.rotation.y = _current_yaw_rad
	if _pitch_pivot != null:
		_pitch_pivot.rotation.x = _current_pitch_rad


func set_target(target_node: Node3D) -> void:
	_target = target_node
	_snap_to_target()


func set_ball(ball_node: Node3D) -> void:
	_ball = ball_node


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
	_fov_kick_offset = maxf(_fov_kick_offset, degrees)


func trigger_shake(amount: float) -> void:
	_shake_trauma = clampf(_shake_trauma + amount, 0.0, 1.0)


func on_ball_kicked(power_ratio: float, _impact_position: Vector3) -> void:
	var p: float = clampf(power_ratio, 0.0, 1.0)
	trigger_fov_kick(lerpf(1.4, 6.2, p))
	if p >= 0.22:
		trigger_shake(lerpf(0.10, 0.44, p))


func on_goal_scored(_goal_id: String, _impact_position: Vector3, speed_kmh: float) -> void:
	var intensity: float = clampf(speed_kmh / 110.0, 0.25, 0.75)
	trigger_fov_kick(3.2 * intensity)
	trigger_shake(0.32 * intensity)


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


func _physics_process(delta: float) -> void:
	if _target == null:
		_resolve_targets()
		if _target == null:
			return

	# Smoothly track player position with subtle velocity look-ahead and slight play focus toward ball
	var desired_focus: Vector3 = _target.global_position + target_offset
	if _target is CharacterBody3D:
		var cb: CharacterBody3D = _target as CharacterBody3D
		var horiz_vel: Vector3 = Vector3(cb.velocity.x, 0.0, cb.velocity.z)
		desired_focus += horiz_vel * velocity_lookahead

	if _ball != null:
		var to_ball: Vector3 = _ball.global_position - _target.global_position
		if to_ball.length() < 8.0:
			var flat_offset: Vector3 = Vector3(to_ball.x, 0.0, to_ball.z)
			desired_focus += flat_offset * ball_focus_weight

	var pos_alpha: float = 1.0 - exp(-position_smooth_speed * delta)
	global_position = global_position.lerp(desired_focus, pos_alpha)

	# Independent smooth rotation damping
	var rot_alpha: float = 1.0 - exp(-rotation_smooth_speed * delta)
	_current_yaw_rad = lerp_angle(_current_yaw_rad, _target_yaw_rad, rot_alpha)
	_current_pitch_rad = lerpf(_current_pitch_rad, _target_pitch_rad, rot_alpha)

	if _yaw_pivot != null:
		_yaw_pivot.rotation.y = _current_yaw_rad
	if _pitch_pivot != null:
		_pitch_pivot.rotation.x = _current_pitch_rad

	# Dynamic sprint FOV + decaying FOV kick + screen shake
	if _camera != null:
		_fov_kick_offset *= exp(-5.5 * delta)
		var desired_fov: float = (sprint_fov if _is_sprinting else base_fov) + _fov_kick_offset
		var fov_alpha: float = 1.0 - exp(-fov_smooth_speed * delta)
		_camera.fov = lerpf(_camera.fov, desired_fov, fov_alpha)

		if _shake_trauma > 0.001:
			_shake_time += delta * 42.0
			var shake_mag: float = _shake_trauma * _shake_trauma * 0.16
			_camera.h_offset = sin(_shake_time * 1.3) * shake_mag
			_camera.v_offset = cos(_shake_time * 1.7) * shake_mag
			_shake_trauma = maxf(0.0, _shake_trauma - delta * 2.2)
		else:
			_camera.h_offset = 0.0
			_camera.v_offset = 0.0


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
