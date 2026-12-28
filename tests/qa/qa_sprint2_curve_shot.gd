class_name QASprint2CurveShot
extends Node3D
## Automated 7-second Sprint 2 QA test: dribble -> charge to 55% (Height=0.55, Spin.x=-0.85) -> hold yellow arc 1.5s -> curve shot into top corner.

@export var test_duration_sec: float = 7.0
@export var auto_quit: bool = true

@onready var _main: MainController = $Main as MainController

var _player: PlayerController = null
var _ball: SoccerBall = null
var _camera: FollowCamera = null
var _shot_controller: ShotController = null
var _trajectory_arc: TrajectoryArc3D = null

var _elapsed: float = 0.0
var _phase: String = "DRIBBLE"
var _charge_full_time: float = -1.0
var _arc_visible_duration: float = 0.0
var _shot_release_time: float = -1.0
var _finished: bool = false

var _predicted_result: BallTrajectorySolver.TrajectoryResult = null
var _launch_velocity: Vector3 = Vector3.ZERO
var _launch_spin: Vector3 = Vector3.ZERO
var _launch_speed_kmh: float = 0.0
var _launch_pos: Vector3 = Vector3.ZERO

var _sample_times: Array[float] = [0.25, 0.50, 0.75, 0.95]
var _next_sample_idx: int = 0
var _prediction_errors: Array[float] = []
var _max_real_lateral_curve: float = 0.0

var _prev_ball_pos: Vector3 = Vector3.ZERO
var _crossed_goal_line: bool = false
var _goal_line_pos: Vector3 = Vector3.ZERO
var _goal_line_cross_time: float = -1.0
var _goal_signal_received: bool = false
var _goal_signal_time: float = -1.0
var _goal_signal_id: String = ""
var _goal_signal_kmh: float = 0.0
var _ball_tunneled: bool = false
var _pre_kick_fov: float = 62.0
var _peak_post_kick_fov: float = 0.0


func _ready() -> void:
	if _main == null:
		push_error("[QA Sprint 2] MainController child not found.")
		if auto_quit:
			get_tree().quit(1)
		return

	_player = _main.get_player()
	_ball = _main.get_ball()
	_camera = _main.get_camera()
	_shot_controller = _main.get_shot_controller()
	_trajectory_arc = _main.get_trajectory_arc()

	if _player == null or _ball == null or _camera == null or _shot_controller == null or _trajectory_arc == null:
		push_error("[QA Sprint 2] Missing required references.")
		if auto_quit:
			get_tree().quit(1)
		return

	_main.goal_scored.connect(_on_goal_scored)
	_shot_controller.shot_executed.connect(_on_shot_executed)

	# Start slightly right of center outside the rival penalty box (-Z is NorthGoal at z = -42.0)
	_ball.global_position = Vector3(1.6, _ball.get_radius() + 0.01, -20.6)
	_ball.reset_ball(Vector3(1.6, _ball.get_radius() + 0.01, -20.6))
	_player.global_position = Vector3(1.6, 0.0, -19.4)
	_camera.set_target(_player)
	_prev_ball_pos = _ball.global_position

	print("[QA Sprint 2] === START: 7.0s Automated Curve-Shot & Trajectory Prediction Test ===")
	print("[QA Sprint 2] Spawn: Player=(1.60, 0.00, -19.40) | Ball=(1.60, 0.12, -20.60) | Target=NorthGoal Top-Left Corner")


func _on_shot_executed(power_ratio: float, launch_velocity: Vector3, spin_vector: Vector3, impact_position: Vector3) -> void:
	_shot_release_time = _elapsed
	_launch_velocity = launch_velocity
	_launch_spin = spin_vector
	_launch_pos = impact_position
	_launch_speed_kmh = launch_velocity.length() * 3.6
	_predicted_result = _trajectory_arc.get_last_result()
	_pre_kick_fov = _camera.get_camera_fov()
	_peak_post_kick_fov = _pre_kick_fov

	var pred_goal: Vector3 = _find_crossing_at_z(_predicted_result, -42.0)
	print("[QA Sprint 2] SHOT RELEASED at t=%.2fs | Power=%.0f%% | Speed=%.1f m/s (%.1f km/h)" % [
		_elapsed, power_ratio * 100.0, launch_velocity.length(), _launch_speed_kmh
	])
	print("[QA Sprint 2] Launch Pos=(%.2f, %.2f, %.2f) | Vel=(%.2f, %.2f, %.2f) | Spin=(%.2f, %.2f, %.2f) rad/s" % [
		impact_position.x, impact_position.y, impact_position.z,
		launch_velocity.x, launch_velocity.y, launch_velocity.z,
		spin_vector.x, spin_vector.y, spin_vector.z
	])
	if _predicted_result != null:
		print("[QA Sprint 2] Predicted Arc: %d pts | MaxLateralCurve=%.2fm | PredAtGoalLine(z=-42)=(%.2f, %.2f)" % [
			_predicted_result.points.size(),
			_predicted_result.max_lateral_curve,
			pred_goal.x,
			pred_goal.y
		])


func _on_goal_scored(goal_id: String, impact_position: Vector3, speed_kmh: float) -> void:
	_goal_signal_received = true
	_goal_signal_time = _elapsed
	_goal_signal_id = goal_id
	_goal_signal_kmh = speed_kmh
	var trigger_delay_ms: float = 0.0
	if _goal_line_cross_time >= 0.0:
		trigger_delay_ms = maxf(0.0, (_goal_signal_time - _goal_line_cross_time) * 1000.0)
	print("[QA Sprint 2] GOAL TRIGGER FIRED: %s at (%.2f, %.2f, %.2f) | Reported=%.1f km/h | TriggerDelay=%.1f ms" % [
		goal_id, impact_position.x, impact_position.y, impact_position.z, speed_kmh, trigger_delay_ms
	])


func _physics_process(delta: float) -> void:
	if _finished or _player == null or _ball == null or _shot_controller == null:
		return

	_elapsed += delta

	match _phase:
		"DRIBBLE":
			# Brief dribble forward toward penalty box edge (~0.75s)
			_player.set_override_input(Vector2(0.0, -1.0), false)
			if _elapsed >= 0.78 and _player.is_dribbling():
				_phase = "CHARGE_RAMP"
				_player.set_override_input(Vector2.ZERO, false)
				_shot_controller.set_height_ratio(0.55)
				_shot_controller.set_spin_vector(Vector2(-0.85, 0.0))
				# Aim near center-right so strong left Magnus curve (-0.85) bends into the upper-left corner (escuadra)
				var aim_target: Vector3 = Vector3(-0.15, 0.0, -42.0)
				var aim_dir: Vector3 = (aim_target - _ball.global_position)
				aim_dir.y = 0.0
				_shot_controller.set_aim_override(true, aim_dir.normalized())
				_shot_controller.start_qa_charge(0.55)
				print("[QA Sprint 2] Charge started at t=%.2fs | Height=0.55 | Spin=(-0.85, 0.00)" % _elapsed)

		"CHARGE_RAMP":
			_player.set_override_input(Vector2.ZERO, false)
			if _trajectory_arc.is_arc_visible():
				_arc_visible_duration += delta
			if _shot_controller.get_power_ratio() >= 0.548:
				_phase = "HOLD_ARC"
				_charge_full_time = _elapsed
				print("[QA Sprint 2] Reached 55%% power at t=%.2fs; holding yellow 3D arc for 1.50s..." % _elapsed)

		"HOLD_ARC":
			_player.set_override_input(Vector2.ZERO, false)
			if _trajectory_arc.is_arc_visible():
				_arc_visible_duration += delta
			if _elapsed - _charge_full_time >= 1.50:
				_phase = "FLIGHT"
				_shot_controller.release_qa_shot()
				_shot_controller.set_aim_override(false)

		"FLIGHT":
			_player.set_override_input(Vector2.ZERO, false)
			_track_flight(delta)

	_prev_ball_pos = _ball.global_position

	if _elapsed >= test_duration_sec:
		_finish_test()


func _track_flight(delta: float) -> void:
	if _shot_release_time < 0.0:
		return

	var flight_t: float = _elapsed - _shot_release_time
	var cur_pos: Vector3 = _ball.global_position
	if _camera != null and flight_t <= 0.65:
		_peak_post_kick_fov = maxf(_peak_post_kick_fov, _camera.get_camera_fov())

	# Measure real lateral curve perpendicular to initial horizontal launch direction
	var init_flat: Vector3 = Vector3(_launch_velocity.x, 0.0, _launch_velocity.z)
	if init_flat.length_squared() > 0.001:
		var fwd: Vector3 = init_flat.normalized()
		var right_v: Vector3 = fwd.cross(Vector3.UP).normalized()
		var lat: float = absf((cur_pos - _launch_pos).dot(right_v))
		if not _crossed_goal_line:
			_max_real_lateral_curve = maxf(_max_real_lateral_curve, lat)

	# Detect exact goal-line crossing at z = -42.0
	if not _crossed_goal_line and _prev_ball_pos.z > -42.0 and cur_pos.z <= -42.0:
		var denom: float = maxf(_prev_ball_pos.z - cur_pos.z, 0.0001)
		var frac: float = clampf((_prev_ball_pos.z - (-42.0)) / denom, 0.0, 1.0)
		var cross_p: Vector3 = _prev_ball_pos.lerp(cur_pos, frac)
		if absf(cross_p.x) <= 3.66 and cross_p.y >= 0.0 and cross_p.y <= 2.44:
			_crossed_goal_line = true
			_goal_line_pos = cross_p
			_goal_line_cross_time = (_elapsed - delta) + frac * delta
			var pred_goal: Vector3 = _find_crossing_at_z(_predicted_result, -42.0)
			var goal_err: float = cross_p.distance_to(pred_goal)
			print("[QA Sprint 2] CROSSED GOAL LINE at flight_t=%.3fs | Real=(%.2f, %.2f, -42.00) | Pred=(%.2f, %.2f) | GoalPlaneErr=%.3fm" % [
				flight_t, cross_p.x, cross_p.y, pred_goal.x, pred_goal.y, goal_err
			])

	# Verify ball did not tunnel through back net (z = -44.2) or pitch floor (y = 0)
	if cur_pos.z < -45.0 or cur_pos.y < -0.15:
		_ball_tunneled = true

	# Sample predicted vs real positions during free flight (before impact/goal)
	while _next_sample_idx < _sample_times.size() and flight_t >= _sample_times[_next_sample_idx]:
		var target_t: float = _sample_times[_next_sample_idx]
		_next_sample_idx += 1
		if _predicted_result != null and not _crossed_goal_line and target_t <= _predicted_result.flight_time:
			var pred_p: Vector3 = BallTrajectorySolver.sample_position_at_time(_predicted_result, target_t)
			var err: float = pred_p.distance_to(cur_pos)
			_prediction_errors.append(err)
			print("[QA Sprint 2] Flight t+%.2fs | Pred=(%.2f, %.2f, %.2f) | Real=(%.2f, %.2f, %.2f) | Err=%.3fm" % [
				target_t, pred_p.x, pred_p.y, pred_p.z, cur_pos.x, cur_pos.y, cur_pos.z, err
			])


func _find_crossing_at_z(res: BallTrajectorySolver.TrajectoryResult, z_plane: float) -> Vector3:
	if res == null or res.points.size() < 2:
		return Vector3.ZERO
	if res.goal_plane_crossed and is_equal_approx(absf(z_plane), 42.0):
		return res.goal_plane_position
	for i: int in range(res.points.size() - 1):
		var p0: Vector3 = res.points[i]
		var p1: Vector3 = res.points[i + 1]
		if p0.z > z_plane and p1.z <= z_plane:
			var frac: float = clampf((p0.z - z_plane) / maxf(p0.z - p1.z, 0.0001), 0.0, 1.0)
			return p0.lerp(p1, frac)
	return res.hit_position


func _finish_test() -> void:
	_finished = true
	_player.clear_override_input()

	var avg_err: float = 0.0
	var max_err: float = 0.0
	for e: float in _prediction_errors:
		avg_err += e
		max_err = maxf(max_err, e)
	if _prediction_errors.size() > 0:
		avg_err /= float(_prediction_errors.size())

	var pred_goal_pos: Vector3 = _find_crossing_at_z(_predicted_result, -42.0)
	var goal_plane_error_m: float = _goal_line_pos.distance_to(pred_goal_pos) if _crossed_goal_line else 99.0
	var trigger_delay_ms: float = -1.0
	if _crossed_goal_line and _goal_signal_received and _goal_line_cross_time >= 0.0 and _goal_signal_time >= 0.0:
		trigger_delay_ms = maxf(0.0, (_goal_signal_time - _goal_line_cross_time) * 1000.0)
	var fov_kick_delta: float = _peak_post_kick_fov - _pre_kick_fov

	print("[QA Sprint 2] === SUMMARY ===")
	print("[QA Sprint 2] Arc held visible:         %.2fs (target >= 1.50s)" % _arc_visible_duration)
	print("[QA Sprint 2] Initial launch speed:     %.1f km/h (%.2f m/s)" % [_launch_speed_kmh, _launch_velocity.length()])
	print("[QA Sprint 2] Magnus lateral curve:     real=%.2fm | pred=%.2fm" % [
		_max_real_lateral_curve,
		_predicted_result.max_lateral_curve if _predicted_result != null else 0.0
	])
	print("[QA Sprint 2] Pred vs Real flight err:  avg=%.3fm | max=%.3fm (%d samples)" % [
		avg_err, max_err, _prediction_errors.size()
	])
	print("[QA Sprint 2] Goal-plane pred error:    %.3fm (target < 0.400m) | Real=(%.2f, %.2f) | Pred=(%.2f, %.2f)" % [
		goal_plane_error_m,
		_goal_line_pos.x, _goal_line_pos.y,
		pred_goal_pos.x, pred_goal_pos.y
	])
	print("[QA Sprint 2] Goal trigger latency:     %.1f ms from goal-line crossing (target <= 60.0 ms)" % trigger_delay_ms)
	print("[QA Sprint 2] Camera FOV kick delta:    +%.1f deg (%.1f -> %.1f deg)" % [
		fov_kick_delta, _pre_kick_fov, _peak_post_kick_fov
	])
	print("[QA Sprint 2] Goal trigger & net:       Triggered=%s (%s, %.1f km/h) | Tunneled=%s" % [
		str(_goal_signal_received), _goal_signal_id, _goal_signal_kmh, str(_ball_tunneled)
	])

	var passed: bool = true
	if _arc_visible_duration < 1.45:
		push_error("[QA Sprint 2] FAIL: Trajectory arc was not held visible for 1.5s (%.2fs)." % _arc_visible_duration)
		passed = false
	if _launch_speed_kmh < 50.0:
		push_error("[QA Sprint 2] FAIL: Launch speed too low (%.1f km/h)." % _launch_speed_kmh)
		passed = false
	if _max_real_lateral_curve < 0.85:
		push_error("[QA Sprint 2] FAIL: Magnus lateral curve too weak (%.2fm)." % _max_real_lateral_curve)
		passed = false
	if _prediction_errors.is_empty() or max_err > 0.40:
		push_error("[QA Sprint 2] FAIL: Predicted vs real flight error too high (max=%.3fm)." % max_err)
		passed = false
	if not _crossed_goal_line or goal_plane_error_m >= 0.40:
		push_error("[QA Sprint 2] FAIL: Goal-plane prediction error >= 0.40m (%.3fm)." % goal_plane_error_m)
		passed = false
	if not _goal_signal_received or trigger_delay_ms < 0.0 or trigger_delay_ms > 60.0:
		push_error("[QA Sprint 2] FAIL: Goal trigger did not fire instantaneously on goal-line crossing (delay=%.1f ms)." % trigger_delay_ms)
		passed = false
	if fov_kick_delta < 4.0:
		push_error("[QA Sprint 2] FAIL: Camera kick FOV punch too weak (+%.1f deg)." % fov_kick_delta)
		passed = false
	if _ball_tunneled:
		push_error("[QA Sprint 2] FAIL: Ball tunneled through goal net or ground.")
		passed = false

	if passed:
		print("[QA Sprint 2] RESULT: PASS (Exact Magnus sync, <0.40m goal-plane accuracy, instant ¡GOL! trigger & game feel verified).")
	else:
		print("[QA Sprint 2] RESULT: FAIL.")

	if auto_quit:
		get_tree().quit(0 if passed else 1)
