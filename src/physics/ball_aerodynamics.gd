class_name BallAerodynamics
extends RefCounted
## Pure stateless aerodynamics & Magnus force equations shared by the real ball and trajectory predictor.

const GRAVITY_VECTOR: Vector3 = Vector3(0.0, -9.81, 0.0)


static func compute_drag_acceleration(velocity: Vector3, config: BallPhysicsConfig) -> Vector3:
	if config == null or config.mass_kg <= 0.001:
		return Vector3.ZERO
	var speed: float = velocity.length()
	if speed <= 0.0001:
		return Vector3.ZERO
	return -(config.air_drag_coefficient / config.mass_kg) * speed * velocity


static func compute_magnus_acceleration(velocity: Vector3, spin: Vector3, config: BallPhysicsConfig) -> Vector3:
	if config == null or config.mass_kg <= 0.001:
		return Vector3.ZERO
	if velocity.length_squared() <= 0.0001 or spin.length_squared() <= 0.0001:
		return Vector3.ZERO
	return (config.magnus_coefficient / config.mass_kg) * spin.cross(velocity)


static func compute_total_flight_acceleration(velocity: Vector3, spin: Vector3, config: BallPhysicsConfig) -> Vector3:
	var grav_scale: float = config.gravity_scale if config != null else 1.0
	var grav: Vector3 = GRAVITY_VECTOR * grav_scale
	var drag: Vector3 = compute_drag_acceleration(velocity, config)
	var magnus: Vector3 = compute_magnus_acceleration(velocity, spin, config)
	return grav + drag + magnus


static func decay_spin(spin: Vector3, delta: float, config: BallPhysicsConfig) -> Vector3:
	if config == null:
		return spin
	var decayed: Vector3 = spin * exp(-config.spin_decay_rate * delta)
	var max_w: float = config.max_angular_speed
	if decayed.length_squared() > max_w * max_w:
		decayed = decayed.normalized() * max_w
	return decayed


static func compute_rolling_angular_velocity(horizontal_velocity: Vector3, ground_normal: Vector3, radius: float) -> Vector3:
	if radius <= 0.001:
		return Vector3.ZERO
	return ground_normal.cross(horizontal_velocity) / radius
