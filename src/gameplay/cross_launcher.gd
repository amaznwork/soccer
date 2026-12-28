class_name CrossLauncher
extends Node3D
## Reusable aerodynamic cross/lob emitter that launches curved balls accurately toward a target 3D point in the box.

signal cross_launched(origin: Vector3, target: Vector3, launch_velocity: Vector3, spin_vector: Vector3)

@export var ball_path: NodePath
@export var default_target: Vector3 = Vector3(0.0, 2.0, -30.5)
@export_range(0.6, 3.0, 0.05) var default_flight_time: float = 1.55
@export var default_spin_rad_s: Vector3 = Vector3(0.0, 14.0, 0.0)

var _ball: SoccerBall = null


func _ready() -> void:
	add_to_group("cross_launcher")
	_resolve_ball()


func _resolve_ball() -> void:
	if not ball_path.is_empty():
		var b: Node = get_node_or_null(ball_path)
		if b is SoccerBall:
			_ball = b as SoccerBall
	if _ball == null:
		var balls: Array[Node] = get_tree().get_nodes_in_group("soccer_ball")
		if balls.size() > 0 and balls[0] is SoccerBall:
			_ball = balls[0] as SoccerBall


func set_ball(ball: SoccerBall) -> void:
	_ball = ball


func solve_cross_velocity(
	origin: Vector3,
	target_point: Vector3,
	flight_time: float,
	spin_rad_s: Vector3,
	ball_config: BallPhysicsConfig
) -> Vector3:
	var t_flight: float = maxf(flight_time, 0.35)
	var grav: Vector3 = BallTrajectorySolver.get_gravity_vector(ball_config)
	# Initial analytic vacuum ballistic guess
	var vel: Vector3 = (target_point - origin - 0.5 * grav * t_flight * t_flight) / t_flight

	# Iterative refinement against the exact shared aerodynamic + Magnus solver (5 passes -> <2cm accuracy)
	var dt: float = BallTrajectorySolver.get_fixed_dt()
	for _iter: int in range(5):
		var sim: BallTrajectorySolver.TrajectoryResult = BallTrajectorySolver.simulate_trajectory(
			origin,
			vel,
			spin_rad_s,
			ball_config,
			t_flight + dt * 2.0,
			dt,
			-10.0,
			null,
			0
		)
		var reached: Vector3 = BallTrajectorySolver.sample_position_at_time(sim, t_flight)
		var err: Vector3 = target_point - reached
		vel += err / t_flight

	return vel


func launch_cross(
	target_point: Vector3 = Vector3.INF,
	flight_time: float = -1.0,
	spin_rad_s: Vector3 = Vector3.INF,
	reposition_ball_to_launcher: bool = true
) -> Vector3:
	if _ball == null:
		_resolve_ball()
	if _ball == null:
		return Vector3.ZERO

	var tgt: Vector3 = default_target if target_point == Vector3.INF else target_point
	var ftime: float = default_flight_time if flight_time <= 0.0 else flight_time
	var spin: Vector3 = default_spin_rad_s if spin_rad_s == Vector3.INF else spin_rad_s

	var origin: Vector3 = global_position if reposition_ball_to_launcher else _ball.global_position
	var launch_vel: Vector3 = solve_cross_velocity(origin, tgt, ftime, spin, _ball.config)
	# Power ratio 0.05 avoids premature camera shake/follow while incoming cross arcs toward the box
	if reposition_ball_to_launcher:
		_ball.launch_from_position(origin, launch_vel, spin, 0.05)
	else:
		_ball.apply_kick(launch_vel, spin, 0.05)
	cross_launched.emit(origin, tgt, launch_vel, spin)
	return launch_vel
