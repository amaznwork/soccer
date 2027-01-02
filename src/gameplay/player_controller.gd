class_name PlayerController
extends CharacterBody3D
## Third-person soccer player controller with smooth locomotion, aim-lock charging, and physical magnetic dribbling.

signal movement_state_changed(state_name: String, speed_mps: float, is_sprinting: bool)
signal dribble_state_changed(is_dribbling: bool, ball_distance: float)
signal stamina_changed(ratio: float, is_exhausted: bool)
signal ball_reset_requested()
signal pass_or_switch_requested()
signal through_pass_requested()
signal tackle_pressed()
signal tackle_released()
signal skill_move_requested()
signal knee_slide_spray(world_pos: Vector3, slide_dir: Vector3)

const DEFAULT_CONFIG_PATH: String = "res://resources/tuning/default_player_movement.tres"
const DEFAULT_STAMINA_CONFIG_PATH: String = "res://resources/tuning/default_stamina_config.tres"
const DEFAULT_SKILL_MOVE_CONFIG_PATH: String = "res://resources/tuning/default_skill_move_config.tres"
const GRAVITY: float = 22.0
const PASS_HOLD_THROUGH_SEC: float = 0.22

@export var config: PlayerMovementConfig
@export var stamina_config: StaminaConfig
@export var skill_move_config: SkillMoveConfig
@export var camera_rig_path: NodePath
@export var ball_path: NodePath
@export_range(1, 99, 1) var jersey_number: int = 10

@onready var _visual_root: Node3D = $VisualRoot as Node3D
@onready var _animator: PlayerAnimator = $PlayerAnimator as PlayerAnimator

var _camera_rig: Node3D = null
var _ball: SoccerBall = null
var _selection_ring: MeshInstance3D = null
var _selection_ring_mat: ShaderMaterial = null

var _facing_dir: Vector3 = Vector3.FORWARD
var _is_dribbling: bool = false
var _dribble_cooldown: float = 0.0
var _current_state_name: String = "IDLE"
var _last_ball_distance: float = 999.0
var _is_sprinting_now: bool = false
var _controls_locked: bool = false
var _replay_mode: bool = false

# Tactical Stamina (EA FC style)
var _stamina: float = 100.0
var _stamina_regen_delay: float = 0.0
var _is_exhausted: bool = false

# Hold-Q for Through Ball vs Tap-Q for Ground Pass
var _pass_key_holding: bool = false
var _pass_key_hold_time: float = 0.0
var _pass_hold_triggered: bool = false

# Active Tackle / Slide Tackle motion state
var _tackle_active: bool = false
var _tackle_type: String = "NONE"
var _tackle_remaining: float = 0.0
var _tackle_dir: Vector3 = Vector3.FORWARD
var _tackle_speed: float = 0.0

# Active Skill Move (Stepover / Roulette 360) motion state
var _skill_active: bool = false
var _skill_name: String = "NONE"
var _skill_remaining: float = 0.0
var _skill_duration: float = 0.44
var _skill_elapsed: float = 0.0
var _skill_dir: Vector3 = Vector3.FORWARD
var _skill_speed: float = 0.0
var _skill_cut_side: float = 1.0

var _celebration_elapsed: float = 0.0
var _celebration_duration: float = 2.2
var _celebration_run_dir: Vector3 = Vector3(0.65, 0.0, -0.76)
var _celebration_use_knee_slide: bool = true
var _knee_slide_spray_timer: float = 0.0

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

# Sprint 12 Phase 2 (player fluidity): smoothed angular velocity banking + smoothed visual yaw
var _ang_vel_smooth: float = 0.0
var _prev_horiz_vel: Vector3 = Vector3.ZERO
var _visual_yaw: float = 0.0


func _ready() -> void:
	add_to_group("player")
	# Enable real physical body-to-body collision on Player layer (layer 2)
	set_collision_layer_value(2, true)
	set_collision_mask_value(2, true)
	if config == null:
		config = load(DEFAULT_CONFIG_PATH) as PlayerMovementConfig
	if stamina_config == null:
		stamina_config = load(DEFAULT_STAMINA_CONFIG_PATH) as StaminaConfig
	if skill_move_config == null:
		skill_move_config = load(DEFAULT_SKILL_MOVE_CONFIG_PATH) as SkillMoveConfig
	if stamina_config != null:
		_stamina = stamina_config.max_stamina

	_resolve_references()
	_selection_ring = get_node_or_null("VisualRoot/SelectionRingMesh") as MeshInstance3D
	if _selection_ring != null and _selection_ring.material_override is ShaderMaterial:
		_selection_ring_mat = _selection_ring.material_override as ShaderMaterial
		_sync_stamina_ring_uniforms()
	set_jersey_number(jersey_number)
	if _visual_root != null:
		_facing_dir = -_visual_root.global_basis.z
		_facing_dir.y = 0.0
		if _facing_dir.length_squared() < 0.001:
			_facing_dir = Vector3.FORWARD
		else:
			_facing_dir = _facing_dir.normalized()
		_visual_yaw = _visual_root.rotation.y

	# Sprint 12: sync stride-sync tuning from the data-driven PlayerMovementConfig into the animator
	if _animator != null and config != null:
		_animator.anim_walk_speed_threshold = config.anim_walk_speed_threshold
		_animator.anim_ref_stride_speed = config.anim_ref_stride_speed
		_animator.anim_walk_play_speed_floor = config.anim_walk_play_speed_floor
		_animator.anim_sprint_play_speed_cap = config.anim_sprint_play_speed_cap
	stamina_changed.emit(get_stamina_ratio(), _is_exhausted)


## Sprint 12: single visual yaw write point. The logical _facing_dir may snap instantly (pass aim,
## tackle launch), but the mesh always swings toward it through a frame-rate-independent lerp_angle.
func _sync_visual_yaw(delta: float, rate: float) -> void:
	if _visual_root == null:
		return
	var target_yaw: float = atan2(-_facing_dir.x, -_facing_dir.z)
	_visual_yaw = LocomotionSmoothing.smooth_yaw(_visual_yaw, target_yaw, delta, rate)
	_visual_root.rotation.y = _visual_yaw


func set_jersey_number(num: int) -> void:
	jersey_number = clampi(num, 1, 99)
	if _animator != null:
		_animator.apply_appearance("BLUE", jersey_number, false)


func get_jersey_number() -> int:
	return jersey_number


func get_animator() -> PlayerAnimator:
	return _animator


func get_skeleton_bone_count() -> int:
	return _animator.get_bone_count() if _animator != null else 0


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


var _pre_replay_ring_visible: bool = false


func is_selection_ring_visible() -> bool:
	if _selection_ring == null:
		_selection_ring = get_node_or_null("VisualRoot/SelectionRingMesh") as MeshInstance3D
	return _selection_ring != null and _selection_ring.visible


func set_replay_mode(enabled: bool) -> void:
	_replay_mode = enabled
	if enabled:
		velocity = Vector3.ZERO
		_is_dribbling = false
		_aim_lock_active = false
		if _selection_ring == null:
			_selection_ring = get_node_or_null("VisualRoot/SelectionRingMesh") as MeshInstance3D
		if _selection_ring != null:
			_pre_replay_ring_visible = _selection_ring.visible
			_selection_ring.visible = false
	else:
		if _selection_ring != null:
			_selection_ring.visible = _pre_replay_ring_visible
	if _animator != null:
		_animator.set_replay_mode(enabled)


func trigger_celebration(duration_sec: float = 2.2, use_knee_slide: bool = true) -> void:
	_is_dribbling = false
	_aim_lock_active = false
	_aerial_snap_active = false
	_celebration_elapsed = 0.0
	_celebration_duration = maxf(duration_sec, 0.8)
	_celebration_use_knee_slide = use_knee_slide
	_knee_slide_spray_timer = 0.0
	# Curve celebration smoothly toward nearest corner/sideline stand in the natural attacking flow (no stiff 180 spin!)
	var side_sign: float = 1.0 if global_position.x >= 0.0 else -1.0
	var stand_dir: Vector3 = Vector3(side_sign * 0.72, 0.0, -0.69).normalized()
	_celebration_run_dir = stand_dir
	if _visual_root != null:
		_visual_root.rotation.x = 0.0
		_visual_root.rotation.z = 0.0
	if _animator != null:
		_animator.trigger_celebration(_celebration_duration, use_knee_slide)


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
	_tackle_active = false
	_tackle_remaining = 0.0
	_skill_active = false
	_skill_remaining = 0.0
	_pass_key_holding = false
	_pass_key_hold_time = 0.0
	_pass_hold_triggered = false
	var flat: Vector3 = Vector3(face_dir.x, 0.0, face_dir.z)
	_facing_dir = flat.normalized() if flat.length_squared() > 0.001 else Vector3.FORWARD
	if _visual_root != null:
		_visual_root.rotation.y = atan2(-_facing_dir.x, -_facing_dir.z)
		_visual_yaw = _visual_root.rotation.y
	if _animator != null:
		_animator.force_idle_instant()
	force_update_transform()


func get_stamina_ratio() -> float:
	var max_s: float = stamina_config.max_stamina if stamina_config != null else 100.0
	return clampf(_stamina / maxf(max_s, 1.0), 0.0, 1.0)


func is_stamina_exhausted() -> bool:
	return _is_exhausted


func consume_stamina(amount: float) -> bool:
	if stamina_config == null:
		return true
	if amount <= 0.0:
		return true
	_stamina = maxf(0.0, _stamina - amount)
	_stamina_regen_delay = maxf(_stamina_regen_delay, stamina_config.regen_delay_sec)
	_update_stamina_flags_and_emit()
	return true


func reset_stamina() -> void:
	var max_s: float = stamina_config.max_stamina if stamina_config != null else 100.0
	_stamina = max_s
	_stamina_regen_delay = 0.0
	_update_stamina_flags_and_emit()


func _update_stamina(delta: float, horiz_speed: float, actively_sprinting: bool) -> void:
	if stamina_config == null:
		return
	var max_s: float = maxf(stamina_config.max_stamina, 1.0)
	if actively_sprinting:
		_stamina = maxf(0.0, _stamina - stamina_config.sprint_drain_per_sec * delta)
		_stamina_regen_delay = stamina_config.regen_delay_sec
	else:
		if _stamina_regen_delay > 0.0:
			_stamina_regen_delay = maxf(0.0, _stamina_regen_delay - delta)
		elif not _tackle_active and not _skill_active:
			var regen_rate: float = stamina_config.regen_idle_per_sec if horiz_speed < 0.45 else stamina_config.regen_jog_per_sec
			_stamina = minf(max_s, _stamina + regen_rate * delta)
	_update_stamina_flags_and_emit()


func _update_stamina_flags_and_emit() -> void:
	var ratio: float = get_stamina_ratio()
	var thresh: float = stamina_config.exhausted_threshold if stamina_config != null else 0.20
	_is_exhausted = ratio < thresh
	_sync_stamina_ring_uniforms()
	stamina_changed.emit(ratio, _is_exhausted)


func _sync_stamina_ring_uniforms() -> void:
	if _selection_ring_mat == null and _selection_ring != null and _selection_ring.material_override is ShaderMaterial:
		_selection_ring_mat = _selection_ring.material_override as ShaderMaterial
	if _selection_ring_mat != null:
		_selection_ring_mat.set_shader_parameter("stamina_ratio", get_stamina_ratio())
		_selection_ring_mat.set_shader_parameter("is_exhausted", 1.0 if _is_exhausted else 0.0)


func start_tackle_motion(tackle_type: String, dir_xz: Vector3, initial_speed: float, duration_sec: float) -> void:
	var flat: Vector3 = Vector3(dir_xz.x, 0.0, dir_xz.z)
	_tackle_dir = flat.normalized() if flat.length_squared() > 0.001 else _facing_dir
	_facing_dir = _tackle_dir
	_tackle_type = tackle_type
	_tackle_speed = maxf(initial_speed, 2.0)
	_tackle_remaining = maxf(duration_sec, 0.25)
	_tackle_active = true
	_skill_active = false
	_aim_lock_active = false
	_is_dribbling = false
	_dribble_cooldown = maxf(_dribble_cooldown, 0.28)
	if _ball != null:
		_ball.clear_dribble_force()
	# Sprint 12: no instant visual snap here — the tackle branch smooths the visual swing each tick.
	if _animator != null:
		if tackle_type == "SLIDE":
			_animator.trigger_slide_tackle(_tackle_remaining)
		else:
			_animator.trigger_standing_tackle(_tackle_remaining)


func is_tackling() -> bool:
	return _tackle_active


func start_skill_move_motion(
	move_name: String,
	exit_dir_xz: Vector3,
	burst_speed: float,
	duration_sec: float,
	cut_side: float = 1.0
) -> void:
	var flat: Vector3 = Vector3(exit_dir_xz.x, 0.0, exit_dir_xz.z)
	_skill_dir = flat.normalized() if flat.length_squared() > 0.001 else _facing_dir
	_skill_name = move_name
	_skill_speed = maxf(burst_speed, 4.5)
	_skill_duration = maxf(duration_sec, 0.30)
	_skill_remaining = _skill_duration
	_skill_elapsed = 0.0
	_skill_cut_side = 1.0 if cut_side >= 0.0 else -1.0
	_skill_active = true
	_tackle_active = false
	_aim_lock_active = false
	# Crisp realistic outside-of-boot touch redirecting the ball smoothly into the skill-move exit lane
	if _ball != null and _ball.global_position.y <= 0.75:
		var flat_d: float = Vector2(_ball.global_position.x - global_position.x, _ball.global_position.z - global_position.z).length()
		if flat_d <= 1.85:
			var tap_scale: float = 0.72
			if skill_move_config != null:
				tap_scale = skill_move_config.get_ball_tap_scale(move_name)
			elif move_name == "STEPOVER":
				tap_scale = 0.86
			var tap_spd: float = _skill_speed * tap_scale
			_ball.linear_velocity = Vector3(_skill_dir.x * tap_spd, 0.12, _skill_dir.z * tap_spd)
	if _animator != null:
		_animator.trigger_skill_move(move_name, _skill_cut_side, _skill_duration)


func is_performing_skill_move() -> bool:
	return _skill_active


func get_active_skill_move_name() -> String:
	return _skill_name if _skill_active else "NONE"


func get_active_input_world_direction() -> Vector3:
	var input_vec: Vector2 = _override_move_vec if _use_override_input else Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if input_vec.length_squared() < 0.02:
		return Vector3.ZERO
	var cam_yaw: float = 0.0
	if _camera_rig != null and _camera_rig.has_method("get_yaw"):
		cam_yaw = float(_camera_rig.call("get_yaw"))
	var dir: Vector3 = Basis(Vector3.UP, cam_yaw) * Vector3(input_vec.x, 0.0, input_vec.y)
	dir.y = 0.0
	return dir.normalized() if dir.length_squared() > 0.001 else Vector3.ZERO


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
	# Sprint 12: logical aim snaps instantly, the visual swing settles on the next physics tick.
	_ball.apply_kick(launch_vel, Vector3.ZERO, 0.30)
	if _animator != null:
		_animator.trigger_kick_profile(0.42, 0.0, "PASS")
	return launch_vel


func execute_through_pass(target_space: Vector3, pass_speed: float = 20.5) -> Vector3:
	if _ball == null:
		return Vector3.ZERO
	force_lose_possession(0.55)
	var origin: Vector3 = _ball.global_position
	var to_t: Vector3 = Vector3(target_space.x - origin.x, 0.0, target_space.z - origin.z)
	var dist: float = to_t.length()
	var dir: Vector3 = to_t.normalized() if dist > 0.05 else _facing_dir
	# Crisp weighted penetrating ground pass into space ahead of the runner's stride
	var spd: float = clampf(dist * 1.12 + 6.2, 13.5, pass_speed)
	var launch_vel: Vector3 = Vector3(dir.x * spd, 1.05, dir.z * spd)
	var gentle_spin: Vector3 = Vector3(0.0, -6.0 if dir.x > 0.1 else 6.0, 0.0)
	_facing_dir = dir
	# Sprint 12: logical aim snaps instantly, the visual swing settles on the next physics tick.
	_ball.apply_kick(launch_vel, gentle_spin, 0.42)
	if _animator != null:
		_animator.trigger_kick_profile(0.58, 0.0, "FINESSE")
	return launch_vel


func _unhandled_input(event: InputEvent) -> void:
	if _controls_locked or _replay_mode:
		return
	if event.is_action_pressed("reset_ball"):
		ball_reset_requested.emit()
	elif event.is_action_pressed("through_pass"):
		through_pass_requested.emit()
	elif event.is_action_pressed("pass_or_switch"):
		if _is_dribbling:
			_pass_key_holding = true
			_pass_key_hold_time = 0.0
			_pass_hold_triggered = false
		else:
			pass_or_switch_requested.emit()
	elif event.is_action_released("pass_or_switch"):
		if _pass_key_holding:
			_pass_key_holding = false
			if not _pass_hold_triggered:
				pass_or_switch_requested.emit()
	elif event.is_action_pressed("tackle"):
		tackle_pressed.emit()
	elif event.is_action_released("tackle"):
		tackle_released.emit()
	elif event.is_action_pressed("skill_move"):
		skill_move_requested.emit()


func _physics_process(delta: float) -> void:
	if config == null or _replay_mode:
		return
	if _ball == null or _camera_rig == null:
		_resolve_references()

	if _dribble_cooldown > 0.0:
		_dribble_cooldown = maxf(0.0, _dribble_cooldown - delta)

	# Hold-Q for Through Ball while dribbling
	if _pass_key_holding and not _pass_hold_triggered:
		_pass_key_hold_time += delta
		if _pass_key_hold_time >= PASS_HOLD_THROUGH_SEC:
			_pass_hold_triggered = true
			_pass_key_holding = false
			through_pass_requested.emit()

	if _animator != null and _animator.is_celebrating():
		_celebration_elapsed += delta
		# Athletic curved sprint/jog arc toward nearest sideline stand, then joyful turn toward camera/teammates (ZERO falling!)
		var u_cel: float = clampf(_celebration_elapsed / maxf(_celebration_duration, 0.8), 0.0, 1.0)
		var curve_sign: float = 1.0 if _celebration_run_dir.x >= 0.0 else -1.0
		var curve_yaw: float = lerpf(0.0, curve_sign * 1.15, smoothstep(0.05, 0.88, u_cel))
		var curved_dir: Vector3 = (Basis(Vector3.UP, curve_yaw) * _celebration_run_dir).normalized()
		var run_spd: float = lerpf(5.65, 3.10, smoothstep(0.55, 1.0, u_cel))
		var desired_vel: Vector3 = curved_dir * run_spd

		var cel_blend: float = 1.0 - exp(-10.0 * delta)
		velocity.x = lerpf(velocity.x, desired_vel.x, cel_blend)
		velocity.z = lerpf(velocity.z, desired_vel.z, cel_blend)
		velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
		move_and_slide()
		_enforce_body_separation()

		# Smoothly turn along the curved celebration arc and toward camera/teammates at the end
		var target_face: Vector3 = curved_dir
		if u_cel > 0.72 and _camera_rig != null:
			var to_cam: Vector3 = Vector3(_camera_rig.global_position.x - global_position.x, 0.0, _camera_rig.global_position.z - global_position.z)
			if to_cam.length_squared() > 0.25:
				target_face = curved_dir.lerp(to_cam.normalized(), smoothstep(0.72, 1.0, u_cel)).normalized()
		var cur_a: float = atan2(_facing_dir.x, _facing_dir.z)
		var des_a: float = atan2(target_face.x, target_face.z)
		var next_a: float = cur_a + wrapf(des_a - cur_a, -PI, PI) * (1.0 - exp(-7.5 * delta))
		_facing_dir = Vector3(sin(next_a), 0.0, cos(next_a)).normalized()
		if _visual_root != null:
			_visual_root.rotation.x = 0.0
			_visual_root.rotation.z = 0.0
			_sync_visual_yaw(delta, 8.0)

		var cel_spd: float = Vector3(velocity.x, 0.0, velocity.z).length()
		_animator.update_locomotion(delta, cel_spd, config.base_speed, config.sprint_speed, u_cel < 0.48, 0.0)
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
			_sync_visual_yaw(delta, 8.0)
		_animator.update_locomotion(delta, Vector3(velocity.x, 0.0, velocity.z).length(), config.base_speed, config.sprint_speed, false, 0.0)
		_current_state_name = "DISAPPOINTED"
		return

	if _controls_locked:
		velocity.x *= exp(-12.0 * delta)
		velocity.z *= exp(-12.0 * delta)
		velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
		move_and_slide()
		_update_stamina(delta, 0.0, false)
		if _animator != null:
			_animator.update_locomotion(delta, 0.0, config.base_speed, config.sprint_speed, false, 0.0)
		return

	# 0A. Active Slide Tackle / Standing Tackle locomotion
	if _tackle_active:
		_tackle_remaining = maxf(0.0, _tackle_remaining - delta)
		var decay_rate: float = 3.2 if _tackle_type == "SLIDE" else 6.8
		_tackle_speed *= exp(-decay_rate * delta)
		velocity.x = _tackle_dir.x * _tackle_speed
		velocity.z = _tackle_dir.z * _tackle_speed
		velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
		move_and_slide()
		_enforce_body_separation()
		_sync_visual_yaw(delta, 18.0)
		if _animator != null:
			_animator.update_locomotion(delta, _tackle_speed, config.base_speed, config.sprint_speed, false, 0.0)
		_update_stamina(delta, _tackle_speed, false)
		_current_state_name = "SLIDE_TACKLE" if _tackle_type == "SLIDE" else "TACKLE"
		movement_state_changed.emit(_current_state_name, _tackle_speed, false)
		dribble_state_changed.emit(false, _ball.global_position.distance_to(global_position) if _ball != null else 99.0)
		if _tackle_remaining <= 0.0:
			_tackle_active = false
			_tackle_type = "NONE"
		return

	# 0B. Active Skill Move (Stepover diagonal burst / Roulette 360 sole drag)
	if _skill_active:
		_skill_elapsed += delta
		_skill_remaining = maxf(0.0, _skill_remaining - delta)
		var u_sk: float = clampf(_skill_elapsed / maxf(_skill_duration, 0.05), 0.0, 1.0)
		var speed_env: float = lerpf(0.75, 1.18, smoothstep(0.18, 0.55, u_sk)) if _skill_name == "STEPOVER" else lerpf(0.78, 1.05, u_sk)
		var cur_sk_vel: Vector3 = _skill_dir * (_skill_speed * speed_env)
		var sk_blend: float = 1.0 - exp(-18.0 * delta)
		velocity.x = lerpf(velocity.x, cur_sk_vel.x, sk_blend)
		velocity.z = lerpf(velocity.z, cur_sk_vel.z, sk_blend)
		velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
		move_and_slide()
		_enforce_body_separation()

		var cur_a_sk: float = atan2(_facing_dir.x, _facing_dir.z)
		var des_a_sk: float = atan2(_skill_dir.x, _skill_dir.z)
		var next_a_sk: float = cur_a_sk + wrapf(des_a_sk - cur_a_sk, -PI, PI) * (1.0 - exp(-14.0 * delta))
		_facing_dir = Vector3(sin(next_a_sk), 0.0, cos(next_a_sk)).normalized()
		_sync_visual_yaw(delta, 16.0)

		var sk_horiz_vel: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
		var sk_spd: float = sk_horiz_vel.length()
		if _animator != null:
			_animator.update_locomotion(delta, sk_spd, config.base_speed, config.sprint_speed, true, 0.0)
		_update_dribbling(delta, sk_horiz_vel)
		# Phase 6 (Sprint 17): continuous tight ball tether keeps the ball glued to the
		# skill-move exit lane for the whole move (config-driven, framerate-independent damping).
		if _ball != null and _ball.global_position.y <= 0.75:
			var t_radius: float = 2.2
			var t_rate: float = 14.0
			var t_lead: float = 0.85
			if skill_move_config != null:
				t_radius = skill_move_config.tether_radius_m
				t_rate = skill_move_config.tether_pull_rate
				t_lead = skill_move_config.tether_lead_ahead_m
			var ball_flat: Vector3 = Vector3(
				_ball.global_position.x - global_position.x,
				0.0,
				_ball.global_position.z - global_position.z
			)
			if ball_flat.length() <= t_radius:
				var lead_world: Vector3 = global_position + _skill_dir * t_lead
				var desired_v: Vector3 = (lead_world - Vector3(_ball.global_position.x, 0.0, _ball.global_position.z)) * t_rate
				var max_tether_spd: float = sk_spd + 4.0
				if desired_v.length() > max_tether_spd:
					desired_v = desired_v.normalized() * max_tether_spd
				desired_v.y = 0.0
				var t_blend: float = 1.0 - exp(-t_rate * delta)
				_ball.linear_velocity = _ball.linear_velocity.lerp(desired_v, t_blend)
		_update_stamina(delta, sk_spd, false)
		_current_state_name = _skill_name
		movement_state_changed.emit(_current_state_name, sk_spd, true)
		if _skill_remaining <= 0.0:
			_skill_active = false
			_skill_name = "NONE"
		return

	# 0C. Smooth jump-to-ball approach magnetism while leaping into Volley / Chilena contact
	if _aerial_snap_active:
		_aerial_snap_remaining = maxf(0.0, _aerial_snap_remaining - delta)
		var right_v: Vector3 = _aerial_snap_aim_dir.cross(Vector3.UP).normalized()
		var desired_body_pos: Vector3
		if _aerial_snap_mode == "CHILENA":
			desired_body_pos = _aerial_snap_target_ball - _aerial_snap_aim_dir * 0.22 - right_v * 0.12
		else:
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
		_sync_visual_yaw(delta, 20.0)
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

	# 3. Accelerate / decelerate smoothly with EA FC stamina pacing
	var min_sprint_r: float = stamina_config.min_sprint_stamina_ratio if stamina_config != null else 0.05
	var can_sprint_sta: bool = get_stamina_ratio() > min_sprint_r
	_is_sprinting_now = wants_sprint and can_sprint_sta and input_mag > 0.25 and not _aim_lock_active
	var max_spd: float = config.sprint_speed if _is_sprinting_now else config.base_speed
	if _is_exhausted and stamina_config != null:
		max_spd *= stamina_config.exhausted_speed_scale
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

	# 4. Smooth character facing & angular-velocity turn banking (Sprint 12: FC-style speed-scaled turns)
	var horiz_vel: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	var horiz_speed: float = horiz_vel.length()
	var speed_ratio: float = clampf(horiz_speed / maxf(config.sprint_speed, 0.1), 0.0, 1.0)
	var turn_bank: float = 0.0

	# Forward inertia pitch from tangential acceleration (subtle sprint-launch lean)
	var accel_vec: Vector3 = (horiz_vel - _prev_horiz_vel) / maxf(delta, 0.001)
	_prev_horiz_vel = horiz_vel
	var body_pitch: float = 0.0

	# Update stamina pool & ground stamina arc
	_update_stamina(delta, horiz_speed, _is_sprinting_now and horiz_speed > 2.0)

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
		# Tight cuts while jogging, wider inertial arcs while sprinting (bigger turn radius at speed)
		var turn_rate: float = config.turn_speed * lerpf(
			config.turn_rate_jog_multiplier,
			config.turn_rate_sprint_multiplier,
			speed_ratio
		)
		if _aim_lock_active:
			turn_rate *= 1.35
		var turn_blend: float = LocomotionSmoothing.frame_blend(turn_rate, delta)
		var next_angle: float = current_angle + angle_diff * turn_blend
		_facing_dir = Vector3(sin(next_angle), 0.0, cos(next_angle)).normalized()
		# Smoothed angular velocity drives proportional body banking (weight feel, zero per-frame jitter)
		var raw_ang_vel: float = wrapf(next_angle - current_angle, -PI, PI) / maxf(delta, 0.001)
		# Phase 4: near-zero turn rates settle the smoothed banking fast so straight-line sprints
		# carry zero residual lean instead of a slowly drifting tilt.
		var bank_rate: float = config.bank_response_rate
		if absf(raw_ang_vel) < config.bank_settle_threshold_rad_s:
			bank_rate = config.bank_settle_rate
		_ang_vel_smooth = lerpf(
			_ang_vel_smooth,
			raw_ang_vel,
			LocomotionSmoothing.frame_blend(bank_rate, delta)
		)
		turn_bank = LocomotionSmoothing.compute_bank(
			_ang_vel_smooth,
			speed_ratio,
			config.bank_gain,
			config.bank_max_rad
		)
		body_pitch = LocomotionSmoothing.compute_accel_pitch(
			accel_vec,
			_facing_dir,
			config.sprint_accel_pitch_rad
		)
	else:
		_ang_vel_smooth = lerpf(
			_ang_vel_smooth,
			0.0,
			LocomotionSmoothing.frame_blend(maxf(config.bank_settle_rate, config.bank_response_rate), delta)
		)

	# Sprint 12: single smoothed visual yaw write point (no instant 180-degree mesh pops)
	_sync_visual_yaw(delta, 30.0)

	# 5. Update procedural animation
	if _animator != null:
		_animator.update_locomotion(
			delta,
			horiz_speed,
			config.base_speed,
			config.sprint_speed,
			_is_sprinting_now,
			turn_bank,
			body_pitch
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
	if _skill_active:
		capture_r += 0.35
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
	var lat_off: float = config.dribble_lateral_offset
	if _skill_active and _skill_name == "STEPOVER":
		lat_off = _skill_cut_side * 0.28
	elif _skill_active and _skill_name == "ROULETTE":
		var u_r: float = clampf(_skill_elapsed / maxf(_skill_duration, 0.05), 0.0, 1.0)
		anchor_forward_dist = lerpf(0.62, 0.96, u_r)
		lat_off = sin(u_r * TAU) * 0.26 * _skill_cut_side
	var anchor_pos: Vector3 = Vector3(
		player_pos.x + _facing_dir.x * anchor_forward_dist + right_vec.x * lat_off,
		_ball.get_radius(),
		player_pos.z + _facing_dir.z * anchor_forward_dist + right_vec.z * lat_off
	)

	var pos_error: Vector3 = anchor_pos - ball_pos
	pos_error.y = 0.0

	var ball_horiz_vel: Vector3 = Vector3(_ball.linear_velocity.x, 0.0, _ball.linear_velocity.z)
	var rel_vel: Vector3 = ball_horiz_vel - player_horiz_vel

	# Smooth spring-damper attraction toward the foot anchor (tighter during skill moves!)
	var attract_k: float = config.dribble_attraction_strength * (1.42 if _skill_active else 1.0)
	var damp_k: float = config.dribble_damping * (1.20 if _skill_active else 1.0)
	var force: Vector3 = pos_error * attract_k - rel_vel * damp_k

	var forward_dot: float = to_ball_xz.dot(_facing_dir)
	if forward_dot < 0.05 and dist_to_player < 0.85:
		var side_sign: float = 1.0 if to_ball_xz.dot(right_vec) >= 0.0 else -1.0
		force += right_vec * (side_sign * 7.5)

	var max_f: float = config.dribble_max_force * (1.35 if _skill_active else 1.0)
	if force.length() > max_f:
		force = force.normalized() * max_f

	_ball.apply_dribble_force(force, true)
	dribble_state_changed.emit(true, dist_to_player)


func notify_shot_released(power_ratio: float = 0.5, spin_x: float = 0.0, shot_profile: String = "STANDARD") -> void:
	if config != null:
		_dribble_cooldown = maxf(config.dribble_post_shot_cooldown, 0.36)
	else:
		_dribble_cooldown = 0.36
	_is_dribbling = false
	_aim_lock_active = false
	_aim_move_scale = 1.0
	if _ball != null:
		_ball.clear_dribble_force()
	if _animator != null:
		_animator.trigger_kick_profile(power_ratio, spin_x, shot_profile)


func can_strike_ball(reach_radius: float) -> bool:
	if _ball == null or _dribble_cooldown > 0.0 or _tackle_active:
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
	var min_sep: float = 0.88
	var groups: PackedStringArray = PackedStringArray(["ai_field_player", "goalkeeper"])
	for gname: String in groups:
		var nodes: Array[Node] = get_tree().get_nodes_in_group(gname)
		for node: Node in nodes:
			if not (node is CharacterBody3D):
				continue
			var other: CharacterBody3D = node as CharacterBody3D
			if not other.visible:
				continue
			var diff: Vector3 = Vector3(global_position.x - other.global_position.x, 0.0, global_position.z - other.global_position.z)
			var d: float = diff.length()
			if d < min_sep:
				var push_dir: Vector3 = (diff / d) if d > 0.001 else Vector3(1.0, 0.0, 0.0)
				var pen: float = (min_sep - d) * 0.58
				global_position.x = clampf(global_position.x + push_dir.x * pen, -30.5, 30.5)
				global_position.z = clampf(global_position.z + push_dir.z * pen, -44.5, 44.5)



