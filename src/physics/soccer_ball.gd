class_name SoccerBall
extends RigidBody3D
## Physically simulated soccer ball driven by BallPhysicsConfig and BallTrajectorySolver.

signal kicked(power_ratio: float, impact_position: Vector3)
signal ball_kicked(impulse: Vector3, spin: Vector3)
signal ball_reset(new_position: Vector3)
signal post_hit(world_position: Vector3, speed_mps: float)
signal ground_bounced(world_position: Vector3, impact_speed: float, motion_dir: Vector3)

const DEFAULT_CONFIG_PATH: String = "res://resources/tuning/default_ball_physics.tres"

@export var config: BallPhysicsConfig
@export var ground_plane_y: float = 0.0

@onready var _mesh_instance: MeshInstance3D = $BallMesh as MeshInstance3D
@onready var _collider: CollisionShape3D = $BallCollider as CollisionShape3D
@onready var _contact_shadow: MeshInstance3D = $ContactShadow as MeshInstance3D

var _grounded: bool = false
var _was_grounded: bool = true
var _ground_normal: Vector3 = Vector3.UP
var _pending_dribble_force: Vector3 = Vector3.ZERO
var _is_dribbled_this_tick: bool = false
var _post_kick_air_ticks: int = 0

var _has_pending_kick: bool = false
var _has_pending_kick_origin: bool = false
var _pending_kick_origin: Vector3 = Vector3.ZERO
var _pending_kick_velocity: Vector3 = Vector3.ZERO
var _pending_kick_is_velocity: bool = true
var _pending_kick_spin: Vector3 = Vector3.ZERO
var _pending_kick_power_ratio: float = 0.5
var _last_kick_speed_mps: float = 0.0

var _has_pending_reset: bool = false
var _pending_reset_pos: Vector3 = Vector3.ZERO
var _ignore_player_timer: float = 0.0
var _post_hit_cooldown: float = 0.0
var _bounce_signal_cooldown: float = 0.0
var _shadow_material: ShaderMaterial

var prev_global_position: Vector3 = Vector3.ZERO
var _has_prev_position: bool = false
var _skip_next_sweep: bool = false
var _replay_mode: bool = false

# Weather wet-turf modifiers (only affect ground contact/rolling; airborne flight stays 100% BallTrajectorySolver!)
var _weather_wetness: float = 0.0
var _wet_friction_scale: float = 1.0
var _wet_rolling_damping_scale: float = 1.0
var _wet_bounce_skid_boost: float = 1.0


func _ready() -> void:
	add_to_group("soccer_ball")
	if config == null:
		config = load(DEFAULT_CONFIG_PATH) as BallPhysicsConfig

	_apply_config()
	continuous_cd = true
	prev_global_position = global_position
	_has_prev_position = true

	if _contact_shadow != null:
		_contact_shadow.top_level = true
		var mat: Material = _contact_shadow.material_override
		if mat is ShaderMaterial:
			_shadow_material = mat as ShaderMaterial


func set_weather_wetness(
	wetness: float,
	friction_scale: float = 0.78,
	rolling_damping_scale: float = 0.80,
	bounce_skid_boost: float = 1.11
) -> void:
	_weather_wetness = clampf(wetness, 0.0, 1.0)
	_wet_friction_scale = lerpf(1.0, clampf(friction_scale, 0.45, 1.0), _weather_wetness)
	_wet_rolling_damping_scale = lerpf(1.0, clampf(rolling_damping_scale, 0.45, 1.0), _weather_wetness)
	_wet_bounce_skid_boost = lerpf(1.0, clampf(bounce_skid_boost, 1.0, 1.25), _weather_wetness)
	if physics_material_override != null and config != null:
		physics_material_override.friction = config.turf_friction * _wet_friction_scale


func set_replay_mode(enabled: bool) -> void:
	_replay_mode = enabled
	freeze = enabled
	_skip_next_sweep = true
	if enabled:
		_pending_dribble_force = Vector3.ZERO
		_is_dribbled_this_tick = false
		_has_pending_kick = false
	else:
		prev_global_position = global_position
		_has_prev_position = true


func _apply_config() -> void:
	if config == null:
		return
	mass = config.mass_kg
	# Gravity is integrated explicitly via BallTrajectorySolver.compute_total_flight_acceleration()
	# so both RigidBody3D and TrajectoryArc3D share the exact same step order without engine drift.
	gravity_scale = 0.0
	continuous_cd = true
	contact_monitor = true
	max_contacts_reported = 6
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp = 0.0
	can_sleep = false

	var phys_mat: PhysicsMaterial = PhysicsMaterial.new()
	phys_mat.bounce = config.bounce
	phys_mat.friction = config.turf_friction * _wet_friction_scale
	physics_material_override = phys_mat

	if _collider != null and _collider.shape is SphereShape3D:
		var sphere: SphereShape3D = _collider.shape as SphereShape3D
		sphere.radius = config.radius_m

	if _mesh_instance != null and _mesh_instance.mesh is SphereMesh:
		var smesh: SphereMesh = _mesh_instance.mesh as SphereMesh
		smesh.radius = config.radius_m
		smesh.height = config.radius_m * 2.0


func _physics_process(delta: float) -> void:
	if _replay_mode:
		return
	if _ignore_player_timer > 0.0:
		_ignore_player_timer = maxf(0.0, _ignore_player_timer - delta)
		if _ignore_player_timer <= 0.0:
			set_collision_mask_value(2, true)
	if _post_hit_cooldown > 0.0:
		_post_hit_cooldown = maxf(0.0, _post_hit_cooldown - delta)
	if _bounce_signal_cooldown > 0.0:
		_bounce_signal_cooldown = maxf(0.0, _bounce_signal_cooldown - delta)

	var curr_pos: Vector3 = global_position
	if _has_prev_position and not _skip_next_sweep:
		_run_analytical_goal_and_net_sweep(prev_global_position, curr_pos)
	_skip_next_sweep = false
	prev_global_position = curr_pos
	_has_prev_position = true


func _run_analytical_goal_and_net_sweep(prev_pos: Vector3, curr_pos: Vector3) -> void:
	var triggers: Array[Node] = get_tree().get_nodes_in_group("goal_trigger")
	for node: Node in triggers:
		if node is GoalNetDamper:
			var damper: GoalNetDamper = node as GoalNetDamper
			damper.evaluate_ball_segment(self, prev_pos, curr_pos)


func _process(_delta: float) -> void:
	_update_contact_shadow()


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if _replay_mode:
		return
	var dt: float = state.step
	if dt <= 0.00001:
		return

	# Clean physics-safe reset
	if _has_pending_reset:
		var xf: Transform3D = state.transform
		xf.origin = _pending_reset_pos
		xf.basis = Basis.IDENTITY
		state.transform = xf
		state.linear_velocity = Vector3.ZERO
		state.angular_velocity = Vector3.ZERO
		_pending_dribble_force = Vector3.ZERO
		_is_dribbled_this_tick = false
		_post_kick_air_ticks = 0
		_has_pending_reset = false
		_has_pending_kick = false
		_last_kick_speed_mps = 0.0
		prev_global_position = _pending_reset_pos
		_has_prev_position = true
		_skip_next_sweep = true
		ball_reset.emit(_pending_reset_pos)
		return

	# Clean deterministic kick execution using the exact same step 0 as BallTrajectorySolver
	if _has_pending_kick:
		if _has_pending_kick_origin:
			var kick_xf: Transform3D = state.transform
			kick_xf.origin = _pending_kick_origin
			kick_xf.basis = Basis.IDENTITY
			state.transform = kick_xf
			prev_global_position = _pending_kick_origin
			_has_prev_position = true
			_skip_next_sweep = true
			_has_pending_kick_origin = false

		var launch_vel: Vector3 = _pending_kick_velocity
		if not _pending_kick_is_velocity:
			var inv_mass: float = 1.0 / maxf(mass, 0.01)
			launch_vel = state.linear_velocity + _pending_kick_velocity * inv_mass

		var clamped_spin: Vector3 = BallTrajectorySolver.clamp_spin(_pending_kick_spin, config)
		var step0_vel: Vector3 = launch_vel
		var step0_spin: Vector3 = clamped_spin
		if config != null:
			var step0_accel: Vector3 = BallTrajectorySolver.compute_total_flight_acceleration(step0_vel, step0_spin, config)
			step0_vel += step0_accel * dt
			step0_spin = BallTrajectorySolver.decay_spin(step0_spin, dt, config)

		state.linear_velocity = step0_vel
		state.angular_velocity = step0_spin
		_pending_dribble_force = Vector3.ZERO
		_is_dribbled_this_tick = false
		_grounded = false
		_was_grounded = false
		_post_kick_air_ticks = 4
		_last_kick_speed_mps = launch_vel.length()

		var impact_pos: Vector3 = state.transform.origin
		var kick_power: float = _pending_kick_power_ratio
		_has_pending_kick = false

		kicked.emit(kick_power, impact_pos)
		ball_kicked.emit(launch_vel * mass, clamped_spin)
		return

	# Detect ground contact (skip brief liftoff grace window after kick)
	_was_grounded = _grounded
	if _post_kick_air_ticks > 0:
		_post_kick_air_ticks -= 1
		_grounded = false
		_ground_normal = Vector3.UP
	else:
		_detect_ground(state)

	var vel: Vector3 = state.linear_velocity
	var ang: Vector3 = state.angular_velocity

	# Wet turf bounce skid: ball skims faster across slick wet grass on touchdown & emits splash signal
	if _grounded and not _was_grounded:
		var horiz_touch: Vector3 = Vector3(vel.x, 0.0, vel.z)
		var touch_spd: float = horiz_touch.length()
		if _weather_wetness > 0.05 and touch_spd > 2.2:
			vel.x *= _wet_bounce_skid_boost
			vel.z *= _wet_bounce_skid_boost
		if _bounce_signal_cooldown <= 0.0 and (touch_spd > 2.5 or absf(vel.y) > 1.2):
			_bounce_signal_cooldown = 0.14
			var b_dir: Vector3 = horiz_touch.normalized() if touch_spd > 0.1 else Vector3.FORWARD
			ground_bounced.emit(state.transform.origin, maxf(touch_spd, absf(vel.y)), b_dir)

	# Apply external smooth dribble attraction force
	if _pending_dribble_force.length_squared() > 0.0001:
		var accel_dribble: Vector3 = _pending_dribble_force / maxf(mass, 0.01)
		vel += accel_dribble * dt
		_pending_dribble_force = Vector3.ZERO

	# Shared gravity, aerodynamic drag & 3D Magnus effect from BallTrajectorySolver
	if config != null:
		if not _grounded:
			var total_accel: Vector3 = BallTrajectorySolver.compute_total_flight_acceleration(vel, ang, config)
			vel += total_accel * dt
			ang = BallTrajectorySolver.decay_spin(ang, dt, config)
		else:
			vel += BallTrajectorySolver.get_gravity_vector(config) * dt
			var drag_accel: Vector3 = BallTrajectorySolver.compute_drag_acceleration(vel, config)
			vel += drag_accel * dt

			var horiz: Vector3 = Vector3(vel.x, 0.0, vel.z)
			var rolling_rate: float = config.turf_rolling_damping * _wet_rolling_damping_scale * (0.25 if _is_dribbled_this_tick else 1.0)
			horiz *= exp(-rolling_rate * dt)

			# Stop micro-drift cleanly when nearly stationary and not dribbled
			if not _is_dribbled_this_tick and horiz.length() < 0.06:
				horiz = Vector3.ZERO

			vel.x = horiz.x
			vel.z = horiz.z

			var target_roll_ang: Vector3 = BallTrajectorySolver.compute_rolling_angular_velocity(
				horiz, _ground_normal, config.radius_m
			)
			var roll_blend: float = 1.0 - exp(-14.0 * dt)
			ang = ang.lerp(target_roll_ang, roll_blend)

		ang = BallTrajectorySolver.clamp_spin(ang, config)
	else:
		vel += BallTrajectorySolver.get_gravity_vector(null) * dt

	_is_dribbled_this_tick = false
	state.linear_velocity = vel
	state.angular_velocity = ang


func _detect_ground(state: PhysicsDirectBodyState3D) -> void:
	_grounded = false
	_ground_normal = Vector3.UP

	var contact_count: int = state.get_contact_count()
	for i: int in range(contact_count):
		var col_obj: Object = state.get_contact_collider_object(i)
		if col_obj is CollisionObject3D:
			var co: CollisionObject3D = col_obj as CollisionObject3D
			if (co.collision_layer & 8) != 0 and _post_hit_cooldown <= 0.0:
				var spd: float = maxf(state.linear_velocity.length(), _last_kick_speed_mps * 0.45)
				if spd >= 3.2:
					_post_hit_cooldown = 0.20
					var contact_pos: Vector3 = state.get_contact_collider_position(i)
					post_hit.emit(contact_pos, spd)

		var normal: Vector3 = state.get_contact_local_normal(i)
		if normal.y > 0.55 and state.linear_velocity.y <= 0.65:
			_grounded = true
			_ground_normal = normal.normalized()

	if not _grounded:
		var radius: float = get_radius()
		if state.transform.origin.y <= ground_plane_y + radius + 0.035 and absf(state.linear_velocity.y) < 0.65:
			_grounded = true
			_ground_normal = Vector3.UP


func _update_contact_shadow() -> void:
	if _contact_shadow == null:
		return
	var radius: float = get_radius()
	var height_above_ground: float = maxf(0.0, global_position.y - (ground_plane_y + radius))
	_contact_shadow.global_position = Vector3(global_position.x, ground_plane_y + 0.014, global_position.z)
	_contact_shadow.global_rotation = Vector3.ZERO

	var height_ratio: float = clampf(height_above_ground / 4.2, 0.0, 1.0)
	var shadow_scale: float = lerpf(1.12, 2.25, height_ratio)
	_contact_shadow.scale = Vector3(shadow_scale, 1.0, shadow_scale)

	if _shadow_material != null:
		var opacity: float = lerpf(0.84, 0.10, pow(height_ratio, 0.68))
		var core_op: float = lerpf(0.70, 0.04, pow(height_ratio, 0.55))
		_shadow_material.set_shader_parameter("shadow_opacity", opacity)
		_shadow_material.set_shader_parameter("core_opacity", core_op)
		_shadow_material.set_shader_parameter("core_radius", lerpf(0.48, 0.28, height_ratio))
		_shadow_material.set_shader_parameter("shadow_color", Color(0.006, 0.018, 0.012, 1.0))


func apply_dribble_force(force: Vector3, actively_dribbled: bool = true) -> void:
	_pending_dribble_force += force
	if actively_dribbled:
		_is_dribbled_this_tick = true


func clear_dribble_force() -> void:
	_pending_dribble_force = Vector3.ZERO
	_is_dribbled_this_tick = false


func apply_kick(impulse_velocity: Vector3, spin_angular_velocity: Vector3, power_ratio: float = 0.5) -> void:
	_pending_kick_velocity = impulse_velocity
	_pending_kick_is_velocity = true
	_pending_kick_spin = spin_angular_velocity
	_pending_kick_power_ratio = clampf(power_ratio, 0.0, 1.0)
	_pending_dribble_force = Vector3.ZERO
	_is_dribbled_this_tick = false
	_has_pending_kick_origin = false
	_has_pending_kick = true
	if _pending_kick_power_ratio >= 0.10:
		_ignore_player_timer = 0.22
		set_collision_mask_value(2, false)


func launch_from_position(
	origin: Vector3,
	launch_velocity: Vector3,
	spin_angular_velocity: Vector3,
	power_ratio: float = 0.05
) -> void:
	_pending_kick_origin = origin
	_has_pending_kick_origin = true
	_pending_kick_velocity = launch_velocity
	_pending_kick_is_velocity = true
	_pending_kick_spin = spin_angular_velocity
	_pending_kick_power_ratio = clampf(power_ratio, 0.0, 1.0)
	_pending_dribble_force = Vector3.ZERO
	_is_dribbled_this_tick = false
	_has_pending_reset = false
	_has_pending_kick = true


func apply_kick_impulse(linear_impulse: Vector3, spin_vector: Vector3) -> void:
	_pending_kick_velocity = linear_impulse
	_pending_kick_is_velocity = false
	_pending_kick_spin = spin_vector
	_pending_kick_power_ratio = clampf((linear_impulse.length() / maxf(mass, 0.01)) / 32.0, 0.0, 1.0)
	_pending_dribble_force = Vector3.ZERO
	_is_dribbled_this_tick = false
	_has_pending_kick_origin = false
	_has_pending_kick = true
	_ignore_player_timer = 0.22
	set_collision_mask_value(2, false)


func reset_ball(target_position: Vector3) -> void:
	_pending_reset_pos = target_position
	_has_pending_kick_origin = false
	_ignore_player_timer = 0.0
	set_collision_mask_value(2, true)
	_has_pending_reset = true


func get_radius() -> float:
	if config != null:
		return config.radius_m
	return 0.11


func is_grounded() -> bool:
	return _grounded


func get_speed_kmh() -> float:
	return linear_velocity.length() * 3.6


func get_last_kick_speed_kmh() -> float:
	return _last_kick_speed_mps * 3.6


func get_prev_global_position() -> Vector3:
	return prev_global_position


static func segment_intersects_goal_plane(
	prev_pos: Vector3,
	curr_pos: Vector3,
	goal_plane_z: float = -0.11,
	goal_half_width: float = 3.60,
	goal_max_height: float = 2.44,
	approach_sign: float = 1.0
) -> Dictionary:
	## Analytically tests whether the 3D segment [prev_pos -> curr_pos] crosses the goal plane
	## from the pitch side (approach_sign) into the goal mouth across full width and height [0.0..2.44m].
	var d0: float = (prev_pos.z - goal_plane_z) * approach_sign
	var d1: float = (curr_pos.z - goal_plane_z) * approach_sign
	if d0 > 0.0 and d1 <= 0.0:
		var denom: float = maxf(d0 - d1, 0.00001)
		var t: float = clampf(d0 / denom, 0.0, 1.0)
		var hit_pt: Vector3 = prev_pos.lerp(curr_pos, t)
		if absf(hit_pt.x) <= goal_half_width and hit_pt.y >= -0.05 and hit_pt.y <= goal_max_height:
			return {
				"hit": true,
				"t": t,
				"point": hit_pt,
			}
	return {
		"hit": false,
		"t": 1.0,
		"point": curr_pos,
	}


static func segment_intersects_net_panels(
	prev_local: Vector3,
	curr_local: Vector3,
	half_width: float = 3.66,
	max_height: float = 2.44,
	depth: float = 2.20,
	ball_radius: float = 0.11
) -> Dictionary:
	## Analytically tests segment [prev_local -> curr_local] in goal-local space (+Z pitch, -Z net)
	## against the back, top, left, and right goal net panels.
	var best_hit: bool = false
	var best_t: float = 2.0
	var best_panel: String = "NONE"
	var best_pt: Vector3 = curr_local
	var best_dir: Vector3 = Vector3(0.0, 0.12, -1.0).normalized()

	var back_z: float = -(depth - ball_radius)
	var top_y: float = max_height - ball_radius
	var left_x: float = -(half_width - ball_radius)
	var right_x: float = half_width - ball_radius

	# 1. Back net panel (z = back_z)
	if prev_local.z > back_z and curr_local.z <= back_z:
		var t_back: float = clampf((prev_local.z - back_z) / maxf(prev_local.z - curr_local.z, 0.00001), 0.0, 1.0)
		var pt_back: Vector3 = prev_local.lerp(curr_local, t_back)
		if absf(pt_back.x) <= half_width + 0.15 and pt_back.y >= -0.05 and pt_back.y <= max_height + 0.15:
			if t_back < best_t:
				best_hit = true
				best_t = t_back
				best_panel = "BACK"
				best_pt = Vector3(clampf(pt_back.x, -half_width, half_width), clampf(pt_back.y, 0.18, max_height - 0.06), -depth)
				best_dir = Vector3(0.0, 0.12, -1.0).normalized()

	# 2. Top net panel (y = top_y, inside goal z <= -0.15)
	if prev_local.y < top_y and curr_local.y >= top_y:
		var t_top: float = clampf((top_y - prev_local.y) / maxf(curr_local.y - prev_local.y, 0.00001), 0.0, 1.0)
		var pt_top: Vector3 = prev_local.lerp(curr_local, t_top)
		if pt_top.z <= -0.15 and pt_top.z >= -depth - 0.15 and absf(pt_top.x) <= half_width + 0.15:
			if t_top < best_t:
				best_hit = true
				best_t = t_top
				best_panel = "TOP"
				best_pt = Vector3(clampf(pt_top.x, -half_width, half_width), max_height, clampf(pt_top.z, -depth, -0.25))
				best_dir = Vector3(0.0, 0.62, -0.78).normalized()

	# 3. Left side net panel (x = left_x, inside goal z <= -0.15)
	if prev_local.x > left_x and curr_local.x <= left_x:
		var t_left: float = clampf((prev_local.x - left_x) / maxf(prev_local.x - curr_local.x, 0.00001), 0.0, 1.0)
		var pt_left: Vector3 = prev_local.lerp(curr_local, t_left)
		if pt_left.z <= -0.15 and pt_left.z >= -depth - 0.15 and pt_left.y >= -0.05 and pt_left.y <= max_height + 0.15:
			if t_left < best_t:
				best_hit = true
				best_t = t_left
				best_panel = "LEFT"
				best_pt = Vector3(-half_width, clampf(pt_left.y, 0.18, max_height - 0.06), clampf(pt_left.z, -depth, -0.25))
				best_dir = Vector3(-0.74, 0.12, -0.66).normalized()

	# 4. Right side net panel (x = right_x, inside goal z <= -0.15)
	if prev_local.x < right_x and curr_local.x >= right_x:
		var t_right: float = clampf((right_x - prev_local.x) / maxf(curr_local.x - prev_local.x, 0.00001), 0.0, 1.0)
		var pt_right: Vector3 = prev_local.lerp(curr_local, t_right)
		if pt_right.z <= -0.15 and pt_right.z >= -depth - 0.15 and pt_right.y >= -0.05 and pt_right.y <= max_height + 0.15:
			if t_right < best_t:
				best_hit = true
				best_t = t_right
				best_panel = "RIGHT"
				best_pt = Vector3(half_width, clampf(pt_right.y, 0.18, max_height - 0.06), clampf(pt_right.z, -depth, -0.25))
				best_dir = Vector3(0.74, 0.12, -0.66).normalized()

	return {
		"hit": best_hit,
		"t": best_t if best_hit else 1.0,
		"panel": best_panel,
		"local_point": best_pt,
		"outward_local_dir": best_dir,
	}

