class_name BallAerodynamics
extends RefCounted
## Compatibility facade delegating to BallTrajectorySolver to preserve a single physics equation source.


static func compute_drag_acceleration(velocity: Vector3, config: BallPhysicsConfig) -> Vector3:
	return BallTrajectorySolver.compute_drag_acceleration(velocity, config)


static func compute_magnus_acceleration(velocity: Vector3, spin: Vector3, config: BallPhysicsConfig) -> Vector3:
	return BallTrajectorySolver.compute_magnus_acceleration(velocity, spin, config)


static func compute_total_flight_acceleration(velocity: Vector3, spin: Vector3, config: BallPhysicsConfig) -> Vector3:
	return BallTrajectorySolver.compute_total_flight_acceleration(velocity, spin, config)


static func decay_spin(spin: Vector3, delta: float, config: BallPhysicsConfig) -> Vector3:
	return BallTrajectorySolver.decay_spin(spin, delta, config)


static func compute_rolling_angular_velocity(horizontal_velocity: Vector3, ground_normal: Vector3, radius: float) -> Vector3:
	return BallTrajectorySolver.compute_rolling_angular_velocity(horizontal_velocity, ground_normal, radius)
