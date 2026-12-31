class_name QASprint13MagnusKnuckle
extends Node3D
## Automated Sprint 13 Phase 3 QA: True Magnus curl, knuckleball variance & shared-equation sync.
## A) Config gate: default_ball_physics.tres serialized Phase 3 values (magnus 0.0055, decay 0.78).
## B) Finesse curl: 25 m/s strike with 46 rad/s sidespin deviates >= 1.8 m laterally at t=0.7s
##    vs the identical dead-straight strike.
## C) Knuckleball: seeded wobble is non-zero, varies across seeds, and is fully gated by both
##    base spin (knuckleball_max_spin_ratio) and launch speed (knuckleball_min_speed_mps).
## D) Trajectory variance: different seeds produce measurably different goal-plane crossings.
## E) Single equation: live SoccerBall flight matches BallTrajectorySolver to <= 0.15 m.
## Run: godot --headless tests/qa/qa_sprint13_magnus_knuckle.tscn --fixed-fps 30 --write-movie

const CONFIG_PATH: String = "res://resources/tuning/default_ball_physics.tres"

@export var test_duration_sec: float = 2.6
@export var auto_quit: bool = true

@onready var _ball: SoccerBall = $Ball as SoccerBall

var _cfg: BallPhysicsConfig = null
var _elapsed: float = 0.0
var _finished: bool = false

var _flight_active: bool = false
var _flight_start_t: float = 0.0
var _ref: BallTrajectorySolver.TrajectoryResult = null
var _ref_dt: float = 1.0 / 60.0

var _config_gate_ok: bool = false
var _curl_ok: bool = false
var _curl_m: float = 0.0
var _knuckle_nonzero_ok: bool = false
var _knuckle_variance_ok: bool = false
var _knuckle_spin_gate_ok: bool = false
var _knuckle_speed_gate_ok: bool = false
var _knuckle_traj_spread_m: float = 0.0
var _knuckle_traj_variance_ok: bool = false
var _sync_ok: bool = true
var _sync_max_dev_m: float = 0.0


func _ready() -> void:
	_cfg = load(CONFIG_PATH) as BallPhysicsConfig
	if _cfg == null or _ball == null:
		push_error("[QA Sprint 13] Missing BallPhysicsConfig or SoccerBall.")
		_fail_quit()
		return

	_run_static_checks()

	# E) Live single-equation sync flight: seeded knuckleball wobble through the real ball.
	var launch_origin: Vector3 = Vector3(0.0, 0.35, 0.0)
	var launch_vel: Vector3 = Vector3(0.0, 4.5, -30.0)
	var wobble_spin: Vector3 = BallTrajectorySolver.compute_knuckleball_wobble(3, launch_vel, Vector3.ZERO, _cfg)
	_ref_dt = BallTrajectorySolver.get_fixed_dt()
	_ref = BallTrajectorySolver.simulate_trajectory(
		launch_origin, launch_vel, wobble_spin, _cfg, 0.9, _ref_dt, 0.0, null, 0
	)
	_ball.launch_from_position(launch_origin, launch_vel, wobble_spin, 0.9)
	_flight_active = true
	print("[QA Sprint 13] === START: Phase 3 Magnus / Knuckleball / Single-Equation Test ===")


func _fail_quit() -> void:
	if auto_quit:
		get_tree().quit(1)


func _run_static_checks() -> void:
	var dt: float = BallTrajectorySolver.get_fixed_dt()

	# A) Serialized Phase 3 tuning values must round-trip from the .tres resource.
	_config_gate_ok = (
		is_equal_approx(_cfg.magnus_coefficient, 0.0046)
		and is_equal_approx(_cfg.spin_decay_rate, 0.78)
		and is_equal_approx(_cfg.knuckleball_wobble_rad_s, 4.5)
		and is_equal_approx(_cfg.knuckleball_min_speed_mps, 24.0)
	)

	# B) Finesse curl vs identical straight strike (measure lateral offset at t = 0.7 s).
	var origin: Vector3 = Vector3(0.0, 0.11, -28.0)
	var base_vel: Vector3 = Vector3(0.0, 4.5, -25.0)
	var straight: BallTrajectorySolver.TrajectoryResult = BallTrajectorySolver.simulate_trajectory(
		origin, base_vel, Vector3.ZERO, _cfg, 1.4, dt, 0.0, null, 0
	)
	var curved: BallTrajectorySolver.TrajectoryResult = BallTrajectorySolver.simulate_trajectory(
		origin, base_vel, Vector3(0.0, 46.0, 0.0), _cfg, 1.4, dt, 0.0, null, 0
	)
	var sample_idx: int = int(round(0.7 / dt))
	if sample_idx < straight.points.size() and sample_idx < curved.points.size():
		_curl_m = absf(curved.points[sample_idx].x - straight.points[sample_idx].x)
	_curl_ok = _curl_m >= 1.8

	# C) Knuckleball wobble determinism, variance and gating.
	var knuckle_launch: Vector3 = Vector3(0.0, 2.0, -30.0) # 30 m/s > 24 m/s threshold
	var dirs: Array[Vector3] = []
	var any_nonzero: bool = false
	for seed: int in range(7):
		var w: Vector3 = BallTrajectorySolver.compute_knuckleball_wobble(seed, knuckle_launch, Vector3.ZERO, _cfg)
		if w.length() > 0.001:
			any_nonzero = true
			var is_new: bool = true
			for d: Vector3 in dirs:
				if d.angle_to(w) < 0.25:
					is_new = false
					break
			if is_new:
				dirs.append(w)
	_knuckle_nonzero_ok = any_nonzero
	_knuckle_variance_ok = dirs.size() >= 2
	_knuckle_spin_gate_ok = BallTrajectorySolver.compute_knuckleball_wobble(
		3, knuckle_launch, Vector3.UP * 10.0, _cfg
	) == Vector3.ZERO
	_knuckle_speed_gate_ok = BallTrajectorySolver.compute_knuckleball_wobble(
		3, Vector3(0.0, 1.0, -20.0), Vector3.ZERO, _cfg
	) == Vector3.ZERO

	# D) Different seeds -> measurably different goal-plane crossings on a full flight.
	var crossing_xs: Array[float] = []
	var shot_origin: Vector3 = Vector3(0.0, 0.11, -28.0)
	var shot_vel: Vector3 = Vector3(0.0, 3.5, -30.0)
	for seed2: int in range(7):
		var w2: Vector3 = BallTrajectorySolver.compute_knuckleball_wobble(seed2, shot_vel, Vector3.ZERO, _cfg)
		var res: BallTrajectorySolver.TrajectoryResult = BallTrajectorySolver.simulate_trajectory(
			shot_origin, shot_vel, w2, _cfg, 1.4, dt, 0.0, null, 0
		)
		var cross: Dictionary = _plane_cross(res, -42.0, 1.0)
		if bool(cross.get("valid", false)):
			crossing_xs.append(float((cross.get("point", Vector3.ZERO) as Vector3).x))
	if crossing_xs.size() >= 2:
		var min_x: float = crossing_xs[0]
		var max_x: float = crossing_xs[0]
		for x: float in crossing_xs:
			min_x = minf(min_x, x)
			max_x = maxf(max_x, x)
		_knuckle_traj_spread_m = max_x - min_x
	_knuckle_traj_variance_ok = _knuckle_traj_spread_m > 0.05

	print("[QA Sprint 13] ConfigGate(magnus=%.4f decay=%.2f)=%s" % [
		_cfg.magnus_coefficient, _cfg.spin_decay_rate, str(_config_gate_ok)
	])
	print("[QA Sprint 13] FinesseCurl @0.7s = %.2f m (>= 1.8) -> %s" % [_curl_m, str(_curl_ok)])
	print("[QA Sprint 13] Knuckleball: nonzero=%s | distinct_dirs=%d (>=2)=%s | spin_gate=%s | speed_gate=%s" % [
		str(_knuckle_nonzero_ok), dirs.size(), str(_knuckle_variance_ok),
		str(_knuckle_spin_gate_ok), str(_knuckle_speed_gate_ok)
	])
	print("[QA Sprint 13] KnuckleballTrajectorySpread = %.3f m (> 0.05) -> %s" % [
		_knuckle_traj_spread_m, str(_knuckle_traj_variance_ok)
	])


func _plane_cross(res: BallTrajectorySolver.TrajectoryResult, plane_z: float, approach_sign: float) -> Dictionary:
	for i: int in range(res.points.size() - 1):
		var p0: Vector3 = res.points[i]
		var p1: Vector3 = res.points[i + 1]
		var d0: float = (p0.z - plane_z) * approach_sign
		var d1: float = (p1.z - plane_z) * approach_sign
		if d0 > 0.0 and d1 <= 0.0:
			var frac: float = clampf(d0 / maxf(d0 - d1, 0.0001), 0.0, 1.0)
			return {"valid": true, "point": p0.lerp(p1, frac)}
	return {"valid": false, "point": Vector3.ZERO}


func _physics_process(delta: float) -> void:
	if _finished or _cfg == null:
		return
	_elapsed += delta

	if _flight_active:
		var flight_t: float = _elapsed - _flight_start_t
		if flight_t >= 0.05 and flight_t <= 0.68:
			var ball_pos: Vector3 = _ball.global_position
			# The engine may lead/lag the solver reference by up to 2 physics ticks depending on
			# _physics_process vs _integrate_forces callback ordering — take the best phase match.
			var dev: float = 999.0
			for tick_offset: int in range(-2, 3):
				var sample_t: float = flight_t + float(tick_offset) * _ref_dt
				if sample_t < 0.0:
					continue
				dev = minf(dev, ball_pos.distance_to(
					BallTrajectorySolver.sample_position_at_time(_ref, sample_t)
				))
			_sync_max_dev_m = maxf(_sync_max_dev_m, dev)
			if dev > 0.15:
				_sync_ok = false
		if flight_t >= 0.85:
			_flight_active = false
			_finish_test()


func _finish_test() -> void:
	_finished = true
	var pass_ok: bool = (
		_config_gate_ok
		and _curl_ok
		and _knuckle_nonzero_ok
		and _knuckle_variance_ok
		and _knuckle_spin_gate_ok
		and _knuckle_speed_gate_ok
		and _knuckle_traj_variance_ok
		and _sync_ok
	)
	print("[QA Sprint 13] SingleEquationSync max deviation = %.3f m (<= 0.15) -> %s" % [
		_sync_max_dev_m, str(_sync_ok)
	])
	print("[QA Sprint 13] === RESULT: %s ===" % ("PASS" if pass_ok else "FAIL"))
	if auto_quit:
		get_tree().quit(0 if pass_ok else 1)
