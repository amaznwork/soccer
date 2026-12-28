class_name QASprint1Dribble
extends Node3D
## Automated 6-second Sprint 1 QA test: sprint 4m pickup + S-curve dribble toward rival box + telemetry verification.

@export var test_duration_sec: float = 6.0
@export var auto_quit: bool = true

@onready var _main: MainController = $Main as MainController

var _player: PlayerController = null
var _ball: SoccerBall = null
var _camera: FollowCamera = null

var _elapsed: float = 0.0
var _next_log_sec: float = 1.0
var _finished: bool = false

var _captured_ball: bool = false
var _capture_time: float = -1.0

var _dribble_ticks: int = 0
var _post_capture_ticks: int = 0
var _anchor_dist_sum: float = 0.0
var _anchor_dist_max: float = 0.0
var _player_dist_sum: float = 0.0
var _speed_sum: float = 0.0
var _speed_samples: int = 0
var _peak_speed: float = 0.0

var _min_fov: float = 999.0
var _max_fov: float = 0.0
var _min_ball_y: float = 999.0
var _max_ball_y: float = -999.0
var _camera_clipped: bool = false
var _out_of_bounds: bool = false


func _ready() -> void:
	if _main == null:
		push_error("[QA Sprint 1] MainController child not found.")
		if auto_quit:
			get_tree().quit(1)
		return

	_player = _main.get_player()
	_ball = _main.get_ball()
	_camera = _main.get_camera()

	if _player == null or _ball == null or _camera == null:
		push_error("[QA Sprint 1] Missing required references (player/ball/camera).")
		if auto_quit:
			get_tree().quit(1)
		return

	# Setup exact QA initial condition: player 4.0m behind the ball facing rival goal (-Z)
	_ball.global_position = Vector3(0.0, _ball.get_radius() + 0.01, 0.0)
	_ball.reset_ball(Vector3(0.0, _ball.get_radius() + 0.01, 0.0))
	_player.global_position = Vector3(0.0, 0.0, 4.0)
	_camera.set_target(_player)

	print("[QA Sprint 1] === START: 6.0s Automated Dribble & S-Curve Test ===")
	print("[QA Sprint 1] Spawn: Player=(0.0, 0.0, 4.0) | Ball=(0.0, %.2f, 0.0) | Dist=4.00m" % _ball.global_position.y)


func _physics_process(delta: float) -> void:
	if _finished or _player == null or _ball == null or _camera == null:
		return

	_elapsed += delta

	# Drive deterministic input:
	# Phase 1: Sprint straight to ball (4m away)
	# Phase 2: S-curve dribble toward rival penalty area (-Z)
	var move_input: Vector2 = Vector2(0.0, -1.0)
	var sprint_on: bool = true

	if not _captured_ball:
		if _player.is_dribbling():
			_captured_ball = true
			_capture_time = _elapsed
			print("[QA Sprint 1] Ball captured at t=%.2fs (player_z=%.2f, ball_z=%.2f)" % [
				_capture_time, _player.global_position.z, _ball.global_position.z
			])
	else:
		var t_curve: float = _elapsed - _capture_time
		# Smooth S-curve steering right -> left -> center toward rival penalty box (-Z)
		var lateral: float = sin(t_curve * 2.45) * 0.52
		move_input = Vector2(lateral, -1.0).normalized()
		# Brief run phase in middle to verify smooth sprint->run->sprint transitions and dynamic FOV
		sprint_on = not (t_curve > 2.2 and t_curve < 3.4)

	_player.set_override_input(move_input, sprint_on)

	# Collect telemetry
	var speed: float = _player.get_horizontal_speed()
	_speed_sum += speed
	_speed_samples += 1
	_peak_speed = maxf(_peak_speed, speed)

	var fov: float = _camera.get_camera_fov()
	_min_fov = minf(_min_fov, fov)
	_max_fov = maxf(_max_fov, fov)

	if _elapsed > 0.15 and _camera.get_effective_spring_length() < 1.0:
		_camera_clipped = true

	var ball_pos: Vector3 = _ball.global_position
	_min_ball_y = minf(_min_ball_y, ball_pos.y)
	_max_ball_y = maxf(_max_ball_y, ball_pos.y)
	if absf(ball_pos.x) > 32.0 or absf(ball_pos.z) > 47.0 or ball_pos.y < -0.2:
		_out_of_bounds = true

	if _captured_ball:
		_post_capture_ticks += 1
		if _player.is_dribbling():
			_dribble_ticks += 1
		var anchor_pos: Vector3 = _player.get_dribble_anchor_world()
		var anchor_err: float = Vector2(ball_pos.x - anchor_pos.x, ball_pos.z - anchor_pos.z).length()
		var p_dist: float = Vector2(ball_pos.x - _player.global_position.x, ball_pos.z - _player.global_position.z).length()
		_anchor_dist_sum += anchor_err
		_anchor_dist_max = maxf(_anchor_dist_max, anchor_err)
		_player_dist_sum += p_dist

	# Periodic 1-second telemetry log
	if _elapsed >= _next_log_sec:
		var dist_now: float = Vector2(ball_pos.x - _player.global_position.x, ball_pos.z - _player.global_position.z).length()
		print("[QA Sprint 1] t=%.1fs | Pos=(%.2f, %.2f) | Ball=(%.2f, %.2f, %.2f) | Speed=%.2f m/s | Dribble=%s (dist=%.2fm) | FOV=%.1f" % [
			_elapsed,
			_player.global_position.x,
			_player.global_position.z,
			ball_pos.x,
			ball_pos.y,
			ball_pos.z,
			speed,
			str(_player.is_dribbling()),
			dist_now,
			fov,
		])
		_next_log_sec += 1.0

	if _elapsed >= test_duration_sec:
		_finish_test()


func _finish_test() -> void:
	_finished = true
	_player.clear_override_input()

	var avg_speed: float = _speed_sum / maxf(float(_speed_samples), 1.0)
	var avg_anchor_err: float = _anchor_dist_sum / maxf(float(_post_capture_ticks), 1.0)
	var avg_player_dist: float = _player_dist_sum / maxf(float(_post_capture_ticks), 1.0)
	var dribble_ratio: float = float(_dribble_ticks) / maxf(float(_post_capture_ticks), 1.0)
	var fov_span: float = _max_fov - _min_fov
	var final_z: float = _ball.global_position.z

	print("[QA Sprint 1] === SUMMARY ===")
	print("[QA Sprint 1] Ball capture time:        %.2fs" % _capture_time)
	print("[QA Sprint 1] Avg ball-to-foot dist:    %.3fm (avg anchor err: %.3fm, max err: %.3fm)" % [
		avg_player_dist, avg_anchor_err, _anchor_dist_max
	])
	print("[QA Sprint 1] Dribble retention ratio:  %.1f%% (%d/%d ticks)" % [
		dribble_ratio * 100.0, _dribble_ticks, _post_capture_ticks
	])
	print("[QA Sprint 1] Player speed:             avg=%.2f m/s | peak=%.2f m/s" % [avg_speed, _peak_speed])
	print("[QA Sprint 1] Camera FOV range:         %.1f -> %.1f deg (delta=%.1f deg)" % [_min_fov, _max_fov, fov_span])
	print("[QA Sprint 1] Ball Z progress:          %.2fm (rival penalty box starts at -28.0m)" % final_z)
	print("[QA Sprint 1] Ball Y range / Bounds:    [%.3f, %.3f] | OOB=%s | CamClip=%s" % [
		_min_ball_y, _max_ball_y, str(_out_of_bounds), str(_camera_clipped)
	])

	var passed: bool = true
	if not _captured_ball or _capture_time > 1.2:
		push_error("[QA Sprint 1] FAIL: Ball was not captured within 1.2s.")
		passed = false
	if dribble_ratio < 0.85:
		push_error("[QA Sprint 1] FAIL: Dribble retention ratio below 85%% (%.1f%%)." % (dribble_ratio * 100.0))
		passed = false
	if avg_anchor_err > 0.55:
		push_error("[QA Sprint 1] FAIL: Average ball-to-anchor error too high (%.3fm)." % avg_anchor_err)
		passed = false
	if _peak_speed < 8.5:
		push_error("[QA Sprint 1] FAIL: Player did not reach sprint speed (peak %.2f m/s)." % _peak_speed)
		passed = false
	if fov_span < 3.5:
		push_error("[QA Sprint 1] FAIL: Dynamic sprint FOV delta too small (%.2f deg)." % fov_span)
		passed = false
	if final_z > -20.0:
		push_error("[QA Sprint 1] FAIL: Did not advance far enough toward rival penalty area (z=%.2f)." % final_z)
		passed = false
	if _out_of_bounds or _min_ball_y < 0.0:
		push_error("[QA Sprint 1] FAIL: Ball left pitch bounds or tunneled through ground.")
		passed = false

	if passed:
		print("[QA Sprint 1] RESULT: PASS (All Sprint 1 physics, dribbling, camera, and collision checks succeeded).")
	else:
		print("[QA Sprint 1] RESULT: FAIL.")

	if auto_quit:
		get_tree().quit(0 if passed else 1)
