class_name SoccerBall
extends RigidBody3D
## Physically simulated soccer ball driven by BallPhysicsConfig and BallTrajectorySolver.

signal kicked(power_ratio: float, impact_position: Vector3)
signal ball_kicked(impulse: Vector3, spin: Vector3)
signal ball_reset(new_position: Vector3)
signal post_hit(world_position: Vector3, speed_mps: float)

const DEFAULT_CONFIG_PATH: String = "res://resources/tuning/default_ball_physics.tres"

@export var config: BallPhysicsConfig
@export var ground_plane_y: float = 0.0

@onready var _mesh_instance: MeshInstance3D = $BallMesh as MeshInstance3D
@onready var _collider: CollisionShape3D = $BallCollider as CollisionShape3D
@onready var _contact_shadow: MeshInstance3D = $ContactShadow as MeshInstance3D

var _grounded: bool = false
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
var _shadow_material: ShaderMaterial


func _ready() -> void:
	add_to_group("soccer_ball")
	if config == null:
		config = load(DEFAULT_CONFIG_PATH) as BallPhysicsConfig

	_apply_config()

	if _contact_shadow != null:
		_contact_shadow.top_level = true
		var mat: Material = _contact_shadow.material_override
		if mat is ShaderMaterial:
			_shadow_material = mat as ShaderMaterial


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
	phys_mat.friction = config.turf_friction
	physics_material_override = phys_mat

	if _collider != null and _collider.shape is SphereShape3D:
		var sphere: SphereShape3D = _collider.shape as SphereShape3D
		sphere.radius = config.radius_m

	if _mesh_instance != null and _mesh_instance.mesh is SphereMesh:
		var smesh: SphereMesh = _mesh_instance.mesh as SphereMesh
		smesh.radius = config.radius_m
		smesh.height = config.radius_m * 2.0


func _physics_process(delta: float) -> void:
	if _ignore_player_timer > 0.0:
		_ignore_player_timer = maxf(0.0, _ignore_player_timer - delta)
		if _ignore_player_timer <= 0.0:
			set_collision_mask_value(2, true)
	if _post_hit_cooldown > 0.0:
		_post_hit_cooldown = maxf(0.0, _post_hit_cooldown - delta)


func _process(_delta: float) -> void:
	_update_contact_shadow()


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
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
		ball_reset.emit(_pending_reset_pos)
		return

	# Clean deterministic kick execution using the exact same step 0 as BallTrajectorySolver
	if _has_pending_kick:
		if _has_pending_kick_origin:
			var kick_xf: Transform3D = state.transform
			kick_xf.origin = _pending_kick_origin
			kick_xf.basis = Basis.IDENTITY
			state.transform = kick_xf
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
		_post_kick_air_ticks = 4
		_last_kick_speed_mps = launch_vel.length()

		var impact_pos: Vector3 = state.transform.origin
		var kick_power: float = _pending_kick_power_ratio
		_has_pending_kick = false

		kicked.emit(kick_power, impact_pos)
		ball_kicked.emit(launch_vel * mass, clamped_spin)
		return

	# Detect ground contact (skip brief liftoff grace window after kick)
	if _post_kick_air_ticks > 0:
		_post_kick_air_ticks -= 1
		_grounded = false
		_ground_normal = Vector3.UP
	else:
		_detect_ground(state)

	var vel: Vector3 = state.linear_velocity
	var ang: Vector3 = state.angular_velocity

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
			var rolling_rate: float = config.turf_rolling_damping * (0.25 if _is_dribbled_this_tick else 1.0)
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
	_contact_shadow.global_position = Vector3(global_position.x, ground_plane_y + 0.015, global_position.z)
	_contact_shadow.global_rotation = Vector3.ZERO

	var height_ratio: float = clampf(height_above_ground / 4.5, 0.0, 1.0)
	var shadow_scale: float = lerpf(1.0, 2.05, height_ratio)
	_contact_shadow.scale = Vector3(shadow_scale, 1.0, shadow_scale)

	if _shadow_material != null:
		var opacity: float = lerpf(0.64, 0.08, pow(height_ratio, 0.72))
		_shadow_material.set_shader_parameter("shadow_opacity", opacity)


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
