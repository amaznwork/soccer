class_name PlayerController
extends CharacterBody3D
## Third-person soccer player controller with smooth locomotion, aim-lock charging, and physical magnetic dribbling.

signal movement_state_changed(state_name: String, speed_mps: float, is_sprinting: bool)
signal dribble_state_changed(is_dribbling: bool, ball_distance: float)
signal ball_reset_requested()
signal pass_or_switch_requested()

const DEFAULT_CONFIG_PATH: String = "res://resources/tuning/default_player_movement.tres"
const GRAVITY: float = 22.0

@export var config: PlayerMovementConfig
@export var camera_rig_path: NodePath
@export var ball_path: NodePath
@export_range(1, 99, 1) var jersey_number: int = 10

@onready var _visual_root: Node3D = $VisualRoot as Node3D
@onready var _animator: PlayerProceduralAnimator = $ProceduralAnimator as PlayerProceduralAnimator

var _camera_rig: Node3D = null
var _ball: SoccerBall = null
var _selection_ring: MeshInstance3D = null

var _facing_dir: Vector3 = Vector3.FORWARD
var _is_dribbling: bool = false
var _dribble_cooldown: float = 0.0
var _current_state_name: String = "IDLE"
var _last_ball_distance: float = 999.0
var _is_sprinting_now: bool = false
var _controls_locked: bool = false

var _celebration_elapsed: float = 0.0
var _celebration_duration: float = 2.2
var _celebration_run_dir: Vector3 = Vector3(0.65, 0.0, -0.76)

# Aim-lock state while ShotController is charging a shot
var _aim_lock_active: bool = false
var _aim_lock_dir: Vector3 = Vector3.FORWARD
var _aim_move_scale: float = 1.0

# Aerial jump-to-ball approach magnetism (~0.18s)
var _aerial_snap_active: bool = false
var _aerial_snap_mode: String = "NONE"
var _aerial_snap_target_ball: Vector3 = Vector3.ZERO
var _aerial_snap_aim_dir: Vector3 = Vector3.FORWARD
var _aerial_snap_remaining: float = 0.0

# Optional programmatic input override for deterministic QA tests
var _use_override_input: bool = false
var _override_move_vec: Vector2 = Vector2.ZERO
var _override_sprint: bool = false


func _ready() -> void:
	add_to_group("player")
	# Enable real physical body-to-body collision on Player layer (layer 2)
	set_collision_layer_value(2, true)
	set_collision_mask_value(2, true)
	if config == null:
		config = load(DEFAULT_CONFIG_PATH) as PlayerMovementConfig

	_resolve_references()
	_selection_ring = get_node_or_null("VisualRoot/SelectionRingMesh") as MeshInstance3D
	set_jersey_number(jersey_number)
	if _visual_root != null:
		_facing_dir = -_visual_root.global_basis.z
		_facing_dir.y = 0.0
		if _facing_dir.length_squared() < 0.001:
			_facing_dir = Vector3.FORWARD
		else:
			_facing_dir = _facing_dir.normalized()


func set_jersey_number(num: int) -> void:
	jersey_number = clampi(num, 1, 99)
	var torso_mesh: MeshInstance3D = get_node_or_null("VisualRoot/PelvisPivot/TorsoPivot/JerseyTorsoMesh") as MeshInstance3D
	if torso_mesh != null and torso_mesh.material_override is ShaderMaterial:
		var smat: ShaderMaterial = (torso_mesh.material_override as ShaderMaterial).duplicate() as ShaderMaterial
		smat.set_shader_parameter("jersey_number", jersey_number)
		torso_mesh.material_override = smat


func get_jersey_number() -> int:
	return jersey_number


func _resolve_references() -> void:
	if not camera_rig_path.is_empty():
		var cam_node: Node = get_node_or_null(camera_rig_path)
		if cam_node is Node3D:
			_camera_rig = cam_node as Node3D
	if _camera_rig == null:
		var cams: Array[Node] = get_tree().get_nodes_in_group("follow_camera")
		if cams.size() > 0 and cams[0] is Node3D:
			_camera_rig = cams[0] as Node3D

	if not ball_path.is_empty():
		var ball_node: Node = get_node_or_null(ball_path)
		if ball_node is SoccerBall:
			_ball = ball_node as SoccerBall
	if _ball == null:
		var balls: Array[Node] = get_tree().get_nodes_in_group("soccer_ball")
		if balls.size() > 0 and balls[0] is SoccerBall:
			_ball = balls[0] as SoccerBall


func set_camera_rig(rig: Node3D) -> void:
	_camera_rig = rig


func set_ball(ball: SoccerBall) -> void:
	_ball = ball


func set_override_input(move_input: Vector2, sprint_active: bool) -> void:
	_use_override_input = true
	_override_move_vec = move_input
	_override_sprint = sprint_active


func clear_override_input() -> void:
	_use_override_input = false
	_override_move_vec = Vector2.ZERO
	_override_sprint = false


func set_aim_lock(active: bool, aim_dir_xz: Vector3 = Vector3.FORWARD, move_scale: float = 0.55) -> void:
	_aim_lock_active = active
	_aim_move_scale = clampf(move_scale, 0.15, 1.0) if active else 1.0
	var flat: Vector3 = Vector3(aim_dir_xz.x, 0.0, aim_dir_xz.z)
	if flat.length_squared() > 0.0001:
		_aim_lock_dir = flat.normalized()


func set_charge_windup(power_ratio: float, spin_x: float = 0.0) -> void:
	if _animator != null:
		_animator.set_charge_windup(power_ratio, spin_x)


func trigger_kick_animation(power_ratio: float, spin_x: float = 0.0) -> void:
	if _animator != null:
		_animator.trigger_kick(power_ratio, spin_x)


func notify_flick_up(aim_dir_xz: Vector3) -> void:
	_dribble_cooldown = 0.44
	_is_dribbling = false
	_aim_lock_active = false
	var flat: Vector3 = Vector3(aim_dir_xz.x, 0.0, aim_dir_xz.z)
	if flat.length_squared() > 0.0001:
		_facing_dir = flat.normalized()
	if _ball != null:
		_ball.clear_dribble_force()
	if _animator != null:
		_animator.trigger_flick_up()


func start_aerial_maneuver(
	mode_name: String,
	target_ball_pos: Vector3,
	snap_duration: float,
	aim_dir_xz: Vector3,
	spin_x: float = 0.0
) -> void:
	_dribble_cooldown = 0.72
	_is_dribbling = false
	_aim_lock_active = false
	_aim_move_scale = 1.0
	if _ball != null:
		_ball.clear_dribble_force()

	var flat: Vector3 = Vector3(aim_dir_xz.x, 0.0, aim_dir_xz.z)
	if flat.length_squared() > 0.0001:
		_aerial_snap_aim_dir = flat.normalized()
		_facing_dir = _aerial_snap_aim_dir
	else:
		_aerial_snap_aim_dir = _facing_dir

	_aerial_snap_active = true
	_aerial_snap_mode = mode_name
	_aerial_snap_target_ball = target_ball_pos
	_aerial_snap_remaining = maxf(snap_duration, 0.08)

	if _animator != null:
		_animator.trigger_aerial_kick(mode_name, _aerial_snap_remaining, target_ball_pos.y, spin_x)


func update_aerial_target(target_ball_pos: Vector3) -> void:
	if _aerial_snap_active:
		_aerial_snap_target_ball = target_ball_pos


func notify_aerial_contact_complete() -> void:
	_aerial_snap_active = false
	_aerial_snap_remaining = 0.0
	velocity.x *= 0.35
	velocity.z *= 0.35


func set_selection_ring_visible(enabled: bool) -> void:
	if _selection_ring == null:
		_selection_ring = get_node_or_null("VisualRoot/SelectionRingMesh") as MeshInstance3D
	if _selection_ring != null:
		_selection_ring.visible = enabled


func set_controls_locked(locked: bool) -> void:
	_controls_locked = locked
	if locked:
		velocity.x = 0.0
		velocity.z = 0.0
		_is_dribbling = false
		_aim_lock_active = false


func force_lose_possession(cooldown_sec: float = 0.45) -> void:
	_is_dribbling = false
	_dribble_cooldown = maxf(_dribble_cooldown, cooldown_sec)
	if _ball != null:
		_ball.clear_dribble_force()


func trigger_celebration(duration_sec: float = 2.2) -> void:
	_is_dribbling = false
	_aim_lock_active = false
	_aerial_snap_active = false
	_celebration_elapsed = 0.0
	_celebration_duration = maxf(duration_sec, 0.8)
	# Curve celebration run toward nearest corner/sideline stand
	var side_sign: float = 1.0 if global_position.x >= 0.0 else -1.0
	var stand_dir: Vector3 = Vector3(side_sign * 0.78, 0.0, -0.62).normalized()
	_celebration_run_dir = stand_dir
	if _animator != null:
		_animator.trigger_celebration(_celebration_duration)


func trigger_disappointment(duration_sec: float = 2.2) -> void:
	_is_dribbling = false
	_aim_lock_active = false
	_aerial_snap_active = false
	if _animator != null:
		_animator.trigger_disappointment(duration_sec)


func stop_celebration() -> void:
	if _animator != null:
		_animator.stop_celebration()
		_animator.stop_disappointment()


func is_celebrating() -> bool:
	return _animator != null and _animator.is_celebrating()


func reset_to_position(world_pos: Vector3, face_dir: Vector3 = Vector3.FORWARD) -> void:
	global_position = world_pos
	velocity = Vector3.ZERO
	_is_dribbling = false
	_dribble_cooldown = 0.0
	_aim_lock_active = false
	_aerial_snap_active = false
	var flat: Vector3 = Vector3(face_dir.x, 0.0, face_dir.z)
	_facing_dir = flat.normalized() if flat.length_squared() > 0.001 else Vector3.FORWARD
	if _visual_root != null:
		_visual_root.rotation.y = atan2(-_facing_dir.x, -_facing_dir.z)
	stop_celebration()


func execute_ground_pass(target_pos: Vector3, pass_speed: float = 16.5) -> Vector3:
	if _ball == null:
		return Vector3.ZERO
	force_lose_possession(0.55)
	var origin: Vector3 = _ball.global_position
	var to_t: Vector3 = Vector3(target_pos.x - origin.x, 0.0, target_pos.z - origin.z)
	var dist: float = to_t.length()
	var dir: Vector3 = to_t.normalized() if dist > 0.05 else _facing_dir
	var spd: float = clampf(dist * 1.15 + 5.5, 11.0, pass_speed)
	var launch_vel: Vector3 = Vector3(dir.x * spd, 0.95, dir.z * spd)
	_facing_dir = dir
	if _visual_root != null:
		_visual_root.rotation.y = atan2(-_facing_dir.x, -_facing_dir.z)
	_ball.apply_kick(launch_vel, Vector3.ZERO, 0.30)
	trigger_kick_animation(0.45, 0.0)
	return launch_vel


func _unhandled_input(event: InputEvent) -> void:
	if _controls_locked:
		return
	if event.is_action_pressed("reset_ball"):
		ball_reset_requested.emit()
	elif event.is_action_pressed("pass_or_switch"):
		pass_or_switch_requested.emit()


func _physics_process(delta: float) -> void:
	if config == null:
		return
	if _ball == null or _camera_rig == null:
		_resolve_references()

	if _dribble_cooldown > 0.0:
		_dribble_cooldown = maxf(0.0, _dribble_cooldown - delta)

	if _animator != null and _animator.is_celebrating():
		_celebration_elapsed += delta
		var u: float = clampf(_celebration_elapsed / maxf(_celebration_duration, 0.8), 0.0, 1.0)
		var desired_vel: Vector3 = Vector3.ZERO
		if u < 0.44:
			# Energetic short celebration run curving toward the cheering corner stand
			desired_vel = _celebration_run_dir * 4.35
		elif u < 0.68:
			# Decelerate smoothly into the joyful celebratory leap
			desired_vel = _celebration_run_dir * lerpf(2.8, 0.4, (u - 0.44) / 0.24)
		var cel_blend: float = 1.0 - exp(-10.0 * delta)
		velocity.x = lerpf(velocity.x, desired_vel.x, cel_blend)
		velocity.z = lerpf(velocity.z, desired_vel.z, cel_blend)
		velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
		move_and_slide()
		_enforce_body_separation()

		# Rotate smoothly toward run direction first, then turn toward the crowd during jump/fist-pump
		var stand_side: float = 1.0 if _celebration_run_dir.x >= 0.0 else -1.0
		var crowd_face: Vector3 = Vector3(stand_side * 0.92, 0.0, -0.38).normalized()
		var target_face: Vector3 = _celebration_run_dir if u < 0.50 else crowd_face
		var cur_a: float = atan2(_facing_dir.x, _facing_dir.z)
		var des_a: float = atan2(target_face.x, target_face.z)
		var next_a: float = cur_a + wrapf(des_a - cur_a, -PI, PI) * (1.0 - exp(-7.5 * delta))
		_facing_dir = Vector3(sin(next_a), 0.0, cos(next_a)).normalized()
		if _visual_root != null:
			_visual_root.rotation.y = atan2(-_facing_dir.x, -_facing_dir.z)

		var cel_spd: float = Vector3(velocity.x, 0.0, velocity.z).length()
		_animator.update_locomotion(delta, cel_spd, config.base_speed, config.sprint_speed, false, 0.0)
		_current_state_name = "CELEBRATE"
		return

	if _animator != null and _animator.is_disappointed():
		var to_center: Vector3 = Vector3(-global_position.x, 0.0, 2.0 - global_position.z)
		var walk_vel: Vector3 = to_center.normalized() * 1.65 if to_center.length() > 1.2 else Vector3.ZERO
		var d_blend: float = 1.0 - exp(-8.0 * delta)
		velocity.x = lerpf(velocity.x, walk_vel.x, d_blend)
		velocity.z = lerpf(velocity.z, walk_vel.z, d_blend)
		velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
		move_and_slide()
		_enforce_body_separation()
		if walk_vel.length_squared() > 0.05:
			_facing_dir = walk_vel.normalized()
			if _visual_root != null:
				_visual_root.rotation.y = atan2(-_facing_dir.x, -_facing_dir.z)
		_animator.update_locomotion(delta, Vector3(velocity.x, 0.0, velocity.z).length(), config.base_speed, config.sprint_speed, false, 0.0)
		_current_state_name = "DISAPPOINTED"
		return

	if _controls_locked:
		velocity.x *= exp(-12.0 * delta)
		velocity.z *= exp(-12.0 * delta)
		velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
		move_and_slide()
		if _animator != null:
			_animator.update_locomotion(delta, 0.0, config.base_speed, config.sprint_speed, false, 0.0)
		return

	# 0. Smooth jump-to-ball approach magnetism while leaping into Volley / Chilena contact
	if _aerial_snap_active:
		_aerial_snap_remaining = maxf(0.0, _aerial_snap_remaining - delta)
		var right_v: Vector3 = _aerial_snap_aim_dir.cross(Vector3.UP).normalized()
		var desired_body_pos: Vector3
		if _aerial_snap_mode == "CHILENA":
			# Position pelvis slightly behind the overhead ball so right cleat meets ball cleanly without obstructing launch
			desired_body_pos = _aerial_snap_target_ball - _aerial_snap_aim_dir * 0.22 - right_v * 0.12
		else:
			# Position pelvis slightly left/behind so sideways extended right volley leg connects cleanly
			desired_body_pos = _aerial_snap_target_ball - _aerial_snap_aim_dir * 0.28 - right_v * 0.42

		var to_anchor: Vector3 = Vector3(
			desired_body_pos.x - global_position.x,
			0.0,
			desired_body_pos.z - global_position.z
		)
		var snap_time: float = maxf(_aerial_snap_remaining, 0.045)
		var req_vel: Vector3 = to_anchor / snap_time
		if req_vel.length() > 14.5:
			req_vel = req_vel.normalized() * 14.5
		var snap_blend: float = 1.0 - exp(-22.0 * delta)
		velocity.x = lerpf(velocity.x, req_vel.x, snap_blend)
		velocity.z = lerpf(velocity.z, req_vel.z, snap_blend)
		velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
		move_and_slide()

		_facing_dir = _aerial_snap_aim_dir
		if _visual_root != null:
			_visual_root.rotation.y = atan2(-_facing_dir.x, -_facing_dir.z)
		if _animator != null:
			_animator.update_locomotion(delta, 0.0, config.base_speed, config.sprint_speed, false, 0.0)

		_current_state_name = _aerial_snap_mode
		movement_state_changed.emit(_current_state_name, Vector3(velocity.x, 0.0, velocity.z).length(), false)
		dribble_state_changed.emit(false, _ball.global_position.distance_to(global_position) if _ball != null else 99.0)
		return

	# 1. Read unified input (same Input Map for keyboard + touch controls, or QA override)
	var input_vec: Vector2 = Vector2.ZERO
	var wants_sprint: bool = false
	if _use_override_input:
		input_vec = _override_move_vec
		wants_sprint = _override_sprint
	else:
		input_vec = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		wants_sprint = Input.is_action_pressed("sprint")

	if input_vec.length() > 1.0:
		input_vec = input_vec.normalized()

	var is_aerial_recovering: bool = _animator != null and _animator.is_aerial_animating()
	if is_aerial_recovering:
		input_vec *= 0.25
		wants_sprint = false

	# 2. Compute world movement direction relative to camera yaw
	var cam_yaw: float = 0.0
	if _camera_rig != null and _camera_rig.has_method("get_yaw"):
		cam_yaw = float(_camera_rig.call("get_yaw"))
	var yaw_basis: Basis = Basis(Vector3.UP, cam_yaw)
	var move_dir: Vector3 = (yaw_basis * Vector3(input_vec.x, 0.0, input_vec.y))
	move_dir.y = 0.0
	var input_mag: float = clampf(move_dir.length(), 0.0, 1.0)
	if input_mag > 0.001:
		move_dir /= input_mag

	# 3. Accelerate / decelerate smoothly (framerate-independent)
	_is_sprinting_now = wants_sprint and input_mag > 0.25 and not _aim_lock_active
	var max_spd: float = config.sprint_speed if _is_sprinting_now else config.base_speed
	if _aim_lock_active:
		max_spd *= _aim_move_scale
	var target_vel_xz: Vector3 = move_dir * (max_spd * input_mag)
	var current_vel_xz: Vector3 = Vector3(velocity.x, 0.0, velocity.z)

	var accel_rate: float = config.acceleration if input_mag > 0.05 else config.deceleration
	var vel_blend: float = 1.0 - exp(-accel_rate * delta)
	current_vel_xz = current_vel_xz.lerp(target_vel_xz, vel_blend)
	if input_mag <= 0.05 and current_vel_xz.length() < 0.04:
		current_vel_xz = Vector3.ZERO

	velocity.x = current_vel_xz.x
	velocity.z = current_vel_xz.z
	if is_on_floor():
		velocity.y = 0.0
	else:
		velocity.y -= GRAVITY * delta

	move_and_slide()
	_enforce_body_separation()

	# 4. Smooth character facing & turn banking (faces aim direction while charging)
	var horiz_vel: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	var horiz_speed: float = horiz_vel.length()
	var turn_bank: float = 0.0

	var desired_facing: Vector3 = _facing_dir
	var should_turn: bool = false
	if _aim_lock_active:
		desired_facing = _aim_lock_dir
		should_turn = true
	elif horiz_speed > 0.25 and not is_aerial_recovering:
		desired_facing = horiz_vel / horiz_speed
		should_turn = true

	if should_turn:
		var current_angle: float = atan2(_facing_dir.x, _facing_dir.z)
		var desired_angle: float = atan2(desired_facing.x, desired_facing.z)
		var angle_diff: float = wrapf(desired_angle - current_angle, -PI, PI)
		var turn_rate: float = config.turn_speed * (1.35 if _aim_lock_active else 1.0)
		var turn_blend: float = 1.0 - exp(-turn_rate * delta)
		var next_angle: float = current_angle + angle_diff * turn_blend
		_facing_dir = Vector3(sin(next_angle), 0.0, cos(next_angle)).normalized()
		turn_bank = clampf(-angle_diff * 0.45, -0.22, 0.22)

	if _visual_root != null:
		var visual_yaw: float = atan2(-_facing_dir.x, -_facing_dir.z)
		_visual_root.rotation.y = visual_yaw

	# 5. Update procedural animation
	if _animator != null:
		_animator.update_locomotion(
			delta,
			horiz_speed,
			config.base_speed,
			config.sprint_speed,
			_is_sprinting_now,
			turn_bank
		)

	# 6. Physical magnetic dribbling
	_update_dribbling(delta, horiz_vel)

	# 7. Emit decoupled state telemetry for HUD & Camera
	var next_state: String = "IDLE"
	if is_aerial_recovering:
		next_state = _aerial_snap_mode if _aerial_snap_mode != "NONE" else "AERIAL"
	elif _aim_lock_active:
		next_state = "AIM"
	elif horiz_speed > 0.35:
		next_state = "SPRINT" if _is_sprinting_now else "RUN"
	_current_state_name = next_state
	movement_state_changed.emit(_current_state_name, horiz_speed, _is_sprinting_now)


func _update_dribbling(_delta: float, player_horiz_vel: Vector3) -> void:
	if _ball == null or config == null:
		return

	var ball_pos: Vector3 = _ball.global_position
	var player_pos: Vector3 = global_position
	var to_ball_xz: Vector3 = Vector3(ball_pos.x - player_pos.x, 0.0, ball_pos.z - player_pos.z)
	var dist_to_player: float = to_ball_xz.length()
	_last_ball_distance = dist_to_player

	var max_ball_height: float = _ball.get_radius() + 0.55
	var capture_r: float = config.dribble_capture_radius + (0.30 if _is_dribbling else 0.0)
	var can_control: bool = (
		_dribble_cooldown <= 0.0
		and ball_pos.y <= max_ball_height
		and dist_to_player <= capture_r
	)

	if not can_control:
		if _is_dribbling:
			_is_dribbling = false
		dribble_state_changed.emit(false, dist_to_player)
		return

	var was_dribbling: bool = _is_dribbling
	_is_dribbling = true

	# Realistic first-touch reception cushion when trapping an incoming teammate pass at speed
	if not was_dribbling:
		var incoming_xz: Vector3 = Vector3(_ball.linear_velocity.x, 0.0, _ball.linear_velocity.z)
		var incoming_rel: Vector3 = incoming_xz - player_horiz_vel
		if incoming_rel.length() > 5.5:
			var cushioned_xz: Vector3 = player_horiz_vel + incoming_rel * 0.28
			_ball.linear_velocity = Vector3(
				cushioned_xz.x,
				minf(_ball.linear_velocity.y, 0.6),
				cushioned_xz.z
			)

	# Dynamic dribble anchor ahead of dominant foot (+0.30m extra lead while running so ball is never hidden)
	var speed: float = player_horiz_vel.length()
	var run_lead_ratio: float = clampf(speed / maxf(config.base_speed, 0.1), 0.0, 1.0)
	var anchor_forward_dist: float = config.dribble_anchor_distance + run_lead_ratio * 0.30 + clampf(speed * 0.015, 0.0, 0.12)
	var right_vec: Vector3 = _facing_dir.cross(Vector3.UP).normalized()
	var anchor_pos: Vector3 = Vector3(
		player_pos.x + _facing_dir.x * anchor_forward_dist + right_vec.x * config.dribble_lateral_offset,
		_ball.get_radius(),
		player_pos.z + _facing_dir.z * anchor_forward_dist + right_vec.z * config.dribble_lateral_offset
	)

	var pos_error: Vector3 = anchor_pos - ball_pos
	pos_error.y = 0.0

	var ball_horiz_vel: Vector3 = Vector3(_ball.linear_velocity.x, 0.0, _ball.linear_velocity.z)
	var rel_vel: Vector3 = ball_horiz_vel - player_horiz_vel

	# Smooth spring-damper attraction toward the foot anchor
	var force: Vector3 = pos_error * config.dribble_attraction_strength - rel_vel * config.dribble_damping

	# On tight 180-degree cuts when the ball momentarily trails behind the player,
	# gently guide the ball laterally around the player's capsule instead of straight through shins.
	var forward_dot: float = to_ball_xz.dot(_facing_dir)
	if forward_dot < 0.05 and dist_to_player < 0.85:
		var side_sign: float = 1.0 if to_ball_xz.dot(right_vec) >= 0.0 else -1.0
		force += right_vec * (side_sign * 7.5)

	if force.length() > config.dribble_max_force:
		force = force.normalized() * config.dribble_max_force

	_ball.apply_dribble_force(force, true)
	dribble_state_changed.emit(true, dist_to_player)


func notify_shot_released(power_ratio: float = 0.5, spin_x: float = 0.0) -> void:
	if config != null:
		_dribble_cooldown = maxf(config.dribble_post_shot_cooldown, 0.36)
	else:
		_dribble_cooldown = 0.36
	_is_dribbling = false
	_aim_lock_active = false
	_aim_move_scale = 1.0
	if _ball != null:
		_ball.clear_dribble_force()
	trigger_kick_animation(power_ratio, spin_x)


func can_strike_ball(reach_radius: float) -> bool:
	if _ball == null or _dribble_cooldown > 0.0:
		return false
	if _is_dribbling:
		return true
	var ball_pos: Vector3 = _ball.global_position
	var flat_dist: float = Vector2(ball_pos.x - global_position.x, ball_pos.z - global_position.z).length()
	var height_diff: float = ball_pos.y - global_position.y
	return flat_dist <= reach_radius and height_diff >= -0.2 and height_diff <= 1.25


func get_dribble_anchor_world() -> Vector3:
	var base_dist: float = config.dribble_anchor_distance if config != null else 0.88
	var base_spd: float = config.base_speed if config != null else 6.5
	var lateral: float = config.dribble_lateral_offset if config != null else 0.18
	var speed: float = Vector3(velocity.x, 0.0, velocity.z).length()
	var run_lead_ratio: float = clampf(speed / maxf(base_spd, 0.1), 0.0, 1.0)
	var anchor_dist: float = base_dist + run_lead_ratio * 0.30 + clampf(speed * 0.015, 0.0, 0.12)
	var right_vec: Vector3 = _facing_dir.cross(Vector3.UP).normalized()
	return global_position + _facing_dir * anchor_dist + right_vec * lateral


func get_facing_direction() -> Vector3:
	return _facing_dir


func is_dribbling() -> bool:
	return _is_dribbling


func is_sprinting() -> bool:
	return _is_sprinting_now


func get_horizontal_speed() -> float:
	return Vector3(velocity.x, 0.0, velocity.z).length()


func get_last_ball_distance() -> float:
	return _last_ball_distance


func get_movement_state() -> String:
	return _current_state_name


func _enforce_body_separation() -> void:
	var min_sep: float = 0.74
	var ai_nodes: Array[Node] = get_tree().get_nodes_in_group("ai_field_player")
	for node: Node in ai_nodes:
		if not (node is CharacterBody3D):
			continue
		var other: CharacterBody3D = node as CharacterBody3D
		if not other.visible:
			continue
		var diff: Vector3 = Vector3(global_position.x - other.global_position.x, 0.0, global_position.z - other.global_position.z)
		var d: float = diff.length()
		if d < min_sep:
			var push_dir: Vector3 = (diff / d) if d > 0.001 else Vector3(1.0, 0.0, 0.0)
			var pen: float = (min_sep - d) * 0.55
			global_position.x = clampf(global_position.x + push_dir.x * pen, -30.5, 30.5)
			global_position.z = clampf(global_position.z + push_dir.z * pen, -44.5, 44.5)


