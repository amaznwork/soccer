class_name BallTrajectorySolver
extends RefCounted
## Pure deterministic aerodynamic & 3D Magnus trajectory solver shared by SoccerBall and TrajectoryArc3D.


class TrajectoryResult extends RefCounted:
	var points: PackedVector3Array = PackedVector3Array()
	var timestamps: PackedFloat32Array = PackedFloat32Array()
	var velocities: PackedVector3Array = PackedVector3Array()
	var hit_detected: bool = false
	var hit_position: Vector3 = Vector3.ZERO
	var hit_normal: Vector3 = Vector3.UP
	var goal_plane_crossed: bool = false
	var goal_plane_position: Vector3 = Vector3.ZERO
	var goal_plane_normal: Vector3 = Vector3.BACK
	var flight_time: float = 0.0
	var final_velocity: Vector3 = Vector3.ZERO
	var max_lateral_curve: float = 0.0


const GOAL_LINE_Z: float = 42.0
const GOAL_HALF_WIDTH: float = 3.66
const GOAL_HEIGHT: float = 2.44


static func get_fixed_dt() -> float:
	var ticks: int = maxi(Engine.physics_ticks_per_second, 1)
	return 1.0 / float(ticks)


static func get_gravity_vector(config: BallPhysicsConfig) -> Vector3:
	var gravity_mag: float = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	var scale: float = config.gravity_scale if config != null else 1.0
	return Vector3(0.0, -gravity_mag * scale, 0.0)


static func clamp_spin(spin: Vector3, config: BallPhysicsConfig) -> Vector3:
	if config == null:
		return spin
	var max_w: float = config.max_angular_speed
	if spin.length_squared() > max_w * max_w:
		return spin.normalized() * max_w
	return spin


static func compute_drag_acceleration(linear_velocity: Vector3, config: BallPhysicsConfig) -> Vector3:
	if config == null or config.mass_kg <= 0.001:
		return Vector3.ZERO
	var speed: float = linear_velocity.length()
	if speed <= 0.0001:
		return Vector3.ZERO
	return -(config.air_drag_coefficient / config.mass_kg) * speed * linear_velocity


static func compute_magnus_acceleration(linear_velocity: Vector3, angular_velocity: Vector3, config: BallPhysicsConfig) -> Vector3:
	if config == null or config.mass_kg <= 0.001:
		return Vector3.ZERO
	if linear_velocity.length_squared() <= 0.0001 or angular_velocity.length_squared() <= 0.0001:
		return Vector3.ZERO
	return (config.magnus_coefficient / config.mass_kg) * angular_velocity.cross(linear_velocity)


static func compute_air_forces_acceleration(linear_velocity: Vector3, angular_velocity: Vector3, config: BallPhysicsConfig) -> Vector3:
	return compute_drag_acceleration(linear_velocity, config) + compute_magnus_acceleration(linear_velocity, angular_velocity, config)


static func compute_total_flight_acceleration(linear_velocity: Vector3, angular_velocity: Vector3, config: BallPhysicsConfig) -> Vector3:
	return get_gravity_vector(config) + compute_air_forces_acceleration(linear_velocity, angular_velocity, config)


static func decay_spin(angular_velocity: Vector3, dt: float, config: BallPhysicsConfig) -> Vector3:
	if config == null:
		return angular_velocity
	var decayed: Vector3 = angular_velocity * exp(-config.spin_decay_rate * dt)
	return clamp_spin(decayed, config)


static func compute_rolling_angular_velocity(horizontal_velocity: Vector3, ground_normal: Vector3, radius: float) -> Vector3:
	if radius <= 0.001:
		return Vector3.ZERO
	return ground_normal.cross(horizontal_velocity) / radius


static func simulate_trajectory(
	start_position: Vector3,
	initial_velocity: Vector3,
	initial_spin: Vector3,
	config: BallPhysicsConfig,
	duration_sec: float = 1.65,
	step_dt: float = 1.0 / 60.0,
	ground_plane_y: float = 0.0,
	space_state: PhysicsDirectSpaceState3D = null,
	collision_mask: int = 25
) -> TrajectoryResult:
	var result: TrajectoryResult = TrajectoryResult.new()
	var dt: float = step_dt if step_dt > 0.002 else get_fixed_dt()
	var total_steps: int = maxi(2, int(ceil(duration_sec / dt)))
	var radius: float = config.radius_m if config != null else 0.11

	var pos: Vector3 = start_position
	var vel: Vector3 = initial_velocity
	var spin: Vector3 = clamp_spin(initial_spin, config)
	var elapsed: float = 0.0

	var initial_flat: Vector3 = Vector3(initial_velocity.x, 0.0, initial_velocity.z)
	var forward_xz: Vector3 = initial_flat.normalized() if initial_flat.length_squared() > 0.0001 else Vector3.FORWARD
	var right_xz: Vector3 = forward_xz.cross(Vector3.UP).normalized()

	result.points.append(pos)
	result.timestamps.append(elapsed)
	result.velocities.append(vel)

	for step_idx: int in range(total_steps):
		var prev_pos: Vector3 = pos

		# Shared deterministic semi-implicit Euler step identical to SoccerBall._integrate_forces()
		var total_accel: Vector3 = compute_total_flight_acceleration(vel, spin, config)
		vel += total_accel * dt
		spin = decay_spin(spin, dt, config)

		var next_pos: Vector3 = prev_pos + vel * dt
		elapsed += dt

		# Detect clean goal-plane crossing (NorthGoal z = -42, SouthGoal z = +42) for target ring placement
		if not result.goal_plane_crossed:
			if prev_pos.z > -GOAL_LINE_Z and next_pos.z <= -GOAL_LINE_Z:
				var frac_n: float = clampf((prev_pos.z - (-GOAL_LINE_Z)) / maxf(prev_pos.z - next_pos.z, 0.0001), 0.0, 1.0)
				var cross_n: Vector3 = prev_pos.lerp(next_pos, frac_n)
				if absf(cross_n.x) <= GOAL_HALF_WIDTH and cross_n.y >= 0.0 and cross_n.y <= GOAL_HEIGHT:
					result.goal_plane_crossed = true
					result.goal_plane_position = cross_n
					result.goal_plane_normal = Vector3(0.0, 0.0, 1.0)
			elif prev_pos.z < GOAL_LINE_Z and next_pos.z >= GOAL_LINE_Z:
				var frac_s: float = clampf((GOAL_LINE_Z - prev_pos.z) / maxf(next_pos.z - prev_pos.z, 0.0001), 0.0, 1.0)
				var cross_s: Vector3 = prev_pos.lerp(next_pos, frac_s)
				if absf(cross_s.x) <= GOAL_HALF_WIDTH and cross_s.y >= 0.0 and cross_s.y <= GOAL_HEIGHT:
					result.goal_plane_crossed = true
					result.goal_plane_position = cross_s
					result.goal_plane_normal = Vector3(0.0, 0.0, -1.0)

		# Optional physics raycast against World (1) | GoalFrame (8) | GoalNet (16) = 25
		if space_state != null and next_pos.distance_squared_to(prev_pos) > 0.000001:
			var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(prev_pos, next_pos, collision_mask)
			query.collide_with_areas = false
			query.collide_with_bodies = true
			var hit: Dictionary = space_state.intersect_ray(query)
			if not hit.is_empty():
				var hit_pos: Vector3 = hit["position"] as Vector3
				var hit_nrm: Vector3 = hit["normal"] as Vector3
				result.points.append(hit_pos)
				result.timestamps.append(elapsed)
				result.velocities.append(vel)
				result.hit_detected = true
				result.hit_position = hit_pos
				result.hit_normal = hit_nrm.normalized()
				result.flight_time = elapsed
				result.final_velocity = vel
				return result

		# Analytic ground plane check (always active even without space_state)
		var min_y: float = ground_plane_y + radius
		if next_pos.y <= min_y and vel.y < 0.0 and step_idx > 2:
			var denom: float = maxf(prev_pos.y - next_pos.y, 0.0001)
			var frac: float = clampf((prev_pos.y - min_y) / denom, 0.0, 1.0)
			var ground_hit: Vector3 = prev_pos.lerp(next_pos, frac)
			ground_hit.y = ground_plane_y
			result.points.append(ground_hit)
			result.timestamps.append(elapsed - dt * (1.0 - frac))
			result.velocities.append(vel)
			result.hit_detected = true
			result.hit_position = ground_hit
			result.hit_normal = Vector3.UP
			result.flight_time = elapsed - dt * (1.0 - frac)
			result.final_velocity = vel
			return result

		pos = next_pos
		var lateral_offset: float = absf((pos - start_position).dot(right_xz))
		if lateral_offset > result.max_lateral_curve:
			result.max_lateral_curve = lateral_offset

		result.points.append(pos)
		result.timestamps.append(elapsed)
		result.velocities.append(vel)

	result.hit_position = pos
	result.hit_normal = Vector3.UP
	result.flight_time = elapsed
	result.final_velocity = vel
	return result


static func sample_position_at_time(result: TrajectoryResult, query_time: float) -> Vector3:
	if result == null or result.points.is_empty():
		return Vector3.ZERO
	if query_time <= result.timestamps[0]:
		return result.points[0]
	var last_idx: int = result.points.size() - 1
	if query_time >= result.timestamps[last_idx]:
		return result.points[last_idx]

	for i: int in range(last_idx):
		var t0: float = result.timestamps[i]
		var t1: float = result.timestamps[i + 1]
		if query_time >= t0 and query_time <= t1:
			var span: float = maxf(t1 - t0, 0.00001)
			var alpha: float = clampf((query_time - t0) / span, 0.0, 1.0)
			return result.points[i].lerp(result.points[i + 1], alpha)
	return result.points[last_idx]
