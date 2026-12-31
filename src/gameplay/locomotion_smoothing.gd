class_name LocomotionSmoothing
extends RefCounted
## Pure frame-rate-independent locomotion smoothing math shared by PlayerController, FieldPlayerAI and
## GoalkeeperAI (Sprint 12 - Phase 2 player fluidity). No node logic lives here by studio architecture rules.

const MIN_EFFECTIVE_DELTA: float = 0.0001


## Frame-rate-independent blend factor (same exp-damping convention used across the whole codebase).
static func frame_blend(rate: float, delta: float) -> float:
	return 1.0 - exp(-maxf(rate, 0.0) * maxf(delta, MIN_EFFECTIVE_DELTA))


## Shortest-path angular interpolation toward a desired yaw (rad). Replaces instant visual snaps.
static func smooth_yaw(current_rad: float, desired_rad: float, delta: float, rate: float) -> float:
	var diff: float = wrapf(desired_rad - current_rad, -PI, PI)
	return current_rad + diff * frame_blend(rate, delta)


## Lateral body banking (rotation.z) proportional to the SMOOTHED angular velocity while moving.
## speed_ratio fades the lean in at low speed so idle pivots barely tilt the body (FC-style weight feel).
static func compute_bank(
	ang_vel_rad_s: float,
	speed_ratio: float,
	gain: float,
	max_rad: float
) -> float:
	var speed_gate: float = clampf(speed_ratio, 0.0, 1.0)
	var lean_amount: float = -ang_vel_rad_s * maxf(gain, 0.0) * lerpf(0.35, 1.0, speed_gate)
	return clampf(lean_amount, -maxf(max_rad, 0.01), maxf(max_rad, 0.01))


## Subtle forward torso pitch (rotation.x) from tangential acceleration (sprint launch inertia).
static func compute_accel_pitch(
	accel_mps2: Vector3,
	facing_dir: Vector3,
	max_rad: float
) -> float:
	var facing_flat: Vector3 = Vector3(facing_dir.x, 0.0, facing_dir.z)
	if facing_flat.length_squared() < 0.001:
		return 0.0
	facing_flat = facing_flat.normalized()
	var forward_accel: float = Vector3(accel_mps2.x, 0.0, accel_mps2.z).dot(facing_flat)
	# Positive forward acceleration (launching into a sprint) pitches the body slightly forward.
	return clampf(forward_accel * 0.012, -maxf(max_rad, 0.01), maxf(max_rad, 0.01))
