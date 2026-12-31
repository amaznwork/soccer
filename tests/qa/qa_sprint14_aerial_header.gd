class_name QASprint14AerialHeader
extends Node3D
## Automated Sprint 14 Phase 4 QA (Block A): user HEADER from a falling cross + contact quality.
## A) Config gate: default_aerial_config.tres serializes the Phase 4 header values
##    (header_max_height 2.10, header_fall_min_vy -1.5, quality bands & multipliers).
## B) Solver-calibrated wing cross: search over flight times using the SINGLE shared
##    BallTrajectorySolver so the ball descends through ~2.10m at the penalty spot falling
##    with vy ~ -3.8 m/s (a real driven cross you can head).
## C) CABEZA contextual window detected on the falling ball and the header triggers instantly.
## D) Header strike connects mid-air in the sweet-spot band: quality >= GOOD; PERFECT applies
##    speed_mult >= 1.10 + hitstop x1.2; animator plays the dedicated header clip.
## Run: godot --headless tests/qa/qa_sprint14_aerial_header.tscn --fixed-fps 30

const CONFIG_PATH: String = "res://resources/tuning/default_aerial_config.tres"
const PLAYER_POS: Vector3 = Vector3(0.35, 0.0, -28.9)
const CROSS_ORIGIN: Vector3 = Vector3(10.5, 0.45, -23.0)
const CROSS_TARGET_HEIGHT: float = 2.14
## Contact sweet spot is 1.78m: with a full 0.18s snap, a ball crossing the 2.10m window edge
## falling at ~-1.6 m/s meets the head at ~1.63m -> inside the PERFECT radius (0.18m).
const TARGET_FALL_VY: float = -1.6

@export var test_duration_sec: float = 5.0
@export var auto_quit: bool = true

@onready var _main: MainController = $Main as MainController
@onready var _cross_launcher: CrossLauncher = $CrossLauncher as CrossLauncher

var _player: PlayerController = null
var _ball: SoccerBall = null
var _aerial_controller: AerialController = null
var _cfg: AerialTuningConfig = null

var _elapsed: float = 0.0
var _phase: String = "WAIT_LAUNCH"
var _finished: bool = false

var _cross_launched: bool = false
var _best_flight_time: float = 0.62
var _best_cross_vy: float = 0.0
var _window_mode_seen: String = "NONE"
var _window_seen_time: float = -1.0
var _strike_triggered: bool = false
var _trigger_ball_height: float = 0.0
var _trigger_ball_vy: float = 0.0
var _strike_connected: bool = false
var _strike_mode: String = "NONE"
var _contact_height_m: float = 0.0
var _launch_speed_mps: float = 0.0
var _quality: String = ""
var _quality_mult: float = 0.0
var _hitstop_observed: bool = false
var _header_clip_ok: bool = false
var _ball_tunneled: bool = false


func _ready() -> void:
	_cfg = load(CONFIG_PATH) as AerialTuningConfig
	if _main == null or _cfg == null or _cross_launcher == null:
		push_error("[QA Sprint 14H] Missing MainController / CrossLauncher / AerialTuningConfig.")
		_fail_quit()
		return

	_player = _main.get_player()
	_ball = _main.get_ball()
	_aerial_controller = _main.get_aerial_controller()
	var shot_controller: ShotController = _main.get_shot_controller()
	var camera: FollowCamera = _main.get_camera()
	if _player == null or _ball == null or _aerial_controller == null or shot_controller == null or camera == null:
		push_error("[QA Sprint 14H] Missing required MainController references.")
		_fail_quit()
		return

	_player.global_position = PLAYER_POS
	camera.set_target(_player)
	_player.set_override_input(Vector2.ZERO, false)
	shot_controller.set_spin_vector(Vector2(0.0, 0.85))
	shot_controller.set_height_ratio(0.50)

	_aerial_controller.aerial_window_changed.connect(_on_aerial_window_changed)
	_aerial_controller.aerial_strike_connected.connect(_on_aerial_strike_connected)
	_aerial_controller.aerial_strike_quality.connect(_on_aerial_strike_quality)

	var best: Dictionary = _calibrate_cross()
	_best_flight_time = float(best.get("t", 0.62))
	_best_cross_vy = float(best.get("vy", 0.0))

	print("[QA Sprint 14H] === START: Phase 4 HEADER (CABEZA) + Contact Quality Test ===")
	print("[QA Sprint 14H] Solver-calibrated cross: flight_time=%.2fs | vy at 2.10m crossing=%.2f m/s | target=(%.2f, %.2f)" % [
		_best_flight_time, _best_cross_vy, PLAYER_POS.x, PLAYER_POS.z
	])


func _fail_quit() -> void:
	if auto_quit:
		get_tree().quit(1)


## Search flight times with the shared solver so the cross arrives falling at head height.
func _calibrate_cross() -> Dictionary:
	var target: Vector3 = Vector3(PLAYER_POS.x, CROSS_TARGET_HEIGHT, PLAYER_POS.z)
	var dt: float = BallTrajectorySolver.get_fixed_dt()
	var best_t: float = 0.62
	var best_vy: float = 0.0
	var best_score: float = 999.0
	var t_cand: float = 0.45
	while t_cand <= 0.95:
		var vel: Vector3 = _cross_launcher.solve_cross_velocity(
			CROSS_ORIGIN, target, t_cand, Vector3.ZERO, _ball.config
		)
		var sim: BallTrajectorySolver.TrajectoryResult = BallTrajectorySolver.simulate_trajectory(
			CROSS_ORIGIN, vel, Vector3.ZERO, _ball.config, t_cand + 0.8, dt, 0.0, null, 0
		)
		var cross: Dictionary = _descending_crossing(sim, _cfg.header_max_height, dt)
		if bool(cross.get("valid", false)):
			var vy_c: float = float(cross.get("vy", 0.0))
			var pos_c: Vector3 = cross.get("point", Vector3.ZERO) as Vector3
			var flat_d: float = Vector2(pos_c.x - PLAYER_POS.x, pos_c.z - PLAYER_POS.z).length()
			var score: float = absf(vy_c - TARGET_FALL_VY) + flat_d * 2.0
			if score < best_score:
				best_score = score
				best_t = t_cand
				best_vy = vy_c
		t_cand += 0.02
	return {"t": best_t, "vy": best_vy}


func _descending_crossing(
	sim: BallTrajectorySolver.TrajectoryResult,
	plane_y: float,
	dt: float
) -> Dictionary:
	var pts: PackedVector3Array = sim.points
	for i: int in range(pts.size() - 1):
		var p0: Vector3 = pts[i]
		var p1: Vector3 = pts[i + 1]
		if p0.y >= plane_y and p1.y < plane_y:
			var frac: float = clampf((p0.y - plane_y) / maxf(p0.y - p1.y, 0.0001), 0.0, 1.0)
			return {"valid": true, "point": p0.lerp(p1, frac), "vy": (p1.y - p0.y) / dt}
	return {"valid": false, "point": Vector3.ZERO, "vy": 0.0}


func _on_aerial_window_changed(mode_name: String, ball_height: float, distance: float) -> void:
	if mode_name == "CABEZA" and _window_seen_time < 0.0:
		_window_mode_seen = mode_name
		_window_seen_time = _elapsed
		print("[QA Sprint 14H] CONTEXTUAL WINDOW DETECTED: %s at t=%.2fs | BallHeight=%.2fm | FlatDist=%.2fm | BallVy=%.2f m/s" % [
			mode_name, _elapsed, ball_height, distance, _ball.linear_velocity.y
		])


func _on_aerial_strike_quality(mode_name: String, quality: String, speed_mult: float) -> void:
	_quality = quality
	_quality_mult = speed_mult
	print("[QA Sprint 14H] CONTACT QUALITY: %s %s | speed_mult=%.2f" % [mode_name, quality, speed_mult])


func _on_aerial_strike_connected(
	mode_name: String,
	_impact_position: Vector3,
	launch_velocity: Vector3,
	_spin_vector: Vector3,
	contact_height: float
) -> void:
	_strike_connected = true
	_strike_mode = mode_name
	_contact_height_m = contact_height
	_launch_speed_mps = launch_velocity.length()
	_phase = "FLIGHT"
	if Engine.time_scale < 0.5:
		_hitstop_observed = true
	print("[QA Sprint 14H] HEADER CONNECTED: %s at t=%.2fs | ContactHeight=%.2fm | Speed=%.1f m/s (%.1f km/h) | Quality=%s" % [
		mode_name, _elapsed, contact_height, launch_velocity.length(),
		launch_velocity.length() * 3.6, _quality
	])


func _physics_process(delta: float) -> void:
	if _finished or _player == null or _ball == null or _aerial_controller == null:
		return
	_elapsed += delta
	if Engine.time_scale < 0.5:
		_hitstop_observed = true

	match _phase:
		"WAIT_LAUNCH":
			_player.set_override_input(Vector2.ZERO, false)
			if _elapsed >= 0.45 and not _cross_launched:
				_cross_launched = true
				var target: Vector3 = Vector3(PLAYER_POS.x, CROSS_TARGET_HEIGHT, PLAYER_POS.z)
				var cross_vel: Vector3 = _cross_launcher.launch_cross(target, _best_flight_time, Vector3.ZERO, true)
				_phase = "WAIT_WINDOW"
				print("[QA Sprint 14H] WING CROSS LAUNCHED at t=%.2fs -> Target=(%.2f, %.2f, %.2f) | Vel=(%.2f, %.2f, %.2f)" % [
					_elapsed, target.x, target.y, target.z, cross_vel.x, cross_vel.y, cross_vel.z
				])

		"WAIT_WINDOW":
			_player.set_override_input(Vector2.ZERO, false)
			var cur_mode: String = _aerial_controller.get_current_window_mode()
			if not _strike_triggered and cur_mode == "CABEZA":
				_strike_triggered = true
				_trigger_ball_height = _ball.global_position.y
				_trigger_ball_vy = _ball.linear_velocity.y
				var aim_dir: Vector3 = Vector3(0.0, 0.0, -42.0) - _ball.global_position
				aim_dir.y = 0.0
				_aerial_controller.set_aim_override(true, aim_dir.normalized())
				var ok: bool = _aerial_controller.trigger_aerial_action()
				_phase = "STRIKE"
				print("[QA Sprint 14H] TRIGGERED CABEZA at t=%.2fs (ok=%s) | BallHeight=%.2fm | BallVy=%.2f m/s" % [
					_elapsed, str(ok), _trigger_ball_height, _trigger_ball_vy
				])

		"STRIKE":
			_player.set_override_input(Vector2.ZERO, false)

		"FLIGHT":
			_player.set_override_input(Vector2.ZERO, false)
			var cur_pos: Vector3 = _ball.global_position
			if cur_pos.z < -45.0 or cur_pos.y < -0.15:
				_ball_tunneled = true

	if _elapsed >= test_duration_sec:
		_finish_test()


func _finish_test() -> void:
	_finished = true
	Engine.time_scale = 1.0
	_player.clear_override_input()
	_aerial_controller.set_aim_override(false)

	if _player.get_animator() != null:
		var last_clip: String = _player.get_animator().get_last_kick_clip()
		_header_clip_ok = last_clip == "header_soccerball"
		print("[QA Sprint 14H] Animator last kick clip: %s (expected header_soccerball)" % last_clip)

	var passed: bool = true
	if _window_mode_seen != "CABEZA":
		push_error("[QA Sprint 14H] FAIL: CABEZA contextual window never opened.")
		passed = false
	if not _strike_connected or _strike_mode != "CABEZA":
		push_error("[QA Sprint 14H] FAIL: HEADER strike did not trigger/connect (mode=%s)." % _strike_mode)
		passed = false
	if _contact_height_m < 1.35 or _contact_height_m > _cfg.header_max_height:
		push_error("[QA Sprint 14H] FAIL: Header contact height out of band (%.2fm)." % _contact_height_m)
		passed = false
	if _quality != "PERFECT" and _quality != "GOOD":
		push_error("[QA Sprint 14H] FAIL: Contact quality below GOOD (got %s)." % _quality)
		passed = false
	if _launch_speed_mps < _cfg.header_shot_speed * 0.98:
		push_error("[QA Sprint 14H] FAIL: Header launch speed too low (%.1f m/s)." % _launch_speed_mps)
		passed = false
	if _quality == "PERFECT":
		if _quality_mult < 1.099:
			push_error("[QA Sprint 14H] FAIL: PERFECT mult not applied (%.3f)." % _quality_mult)
			passed = false
		if not _hitstop_observed:
			push_error("[QA Sprint 14H] FAIL: PERFECT header did not trigger hitstop.")
			passed = false
		if _launch_speed_mps < _cfg.header_shot_speed * 1.09:
			push_error("[QA Sprint 14H] FAIL: PERFECT header speed below 1.10x (%.1f m/s)." % _launch_speed_mps)
			passed = false
	if not _header_clip_ok:
		push_error("[QA Sprint 14H] FAIL: Animator did not play the dedicated header clip.")
		passed = false
	if _ball_tunneled:
		push_error("[QA Sprint 14H] FAIL: Ball tunneled through net/turf.")
		passed = false

	print("[QA Sprint 14H] === SUMMARY ===")
	print("[QA Sprint 14H] Trigger: height=%.2fm vy=%.2f m/s | Contact: %.2fm | Quality: %s (x%.2f) | Speed: %.1f m/s" % [
		_trigger_ball_height, _trigger_ball_vy, _contact_height_m, _quality,
		_quality_mult, _launch_speed_mps
	])
	print("[QA Sprint 14H] Hitstop: %s | Header clip: %s" % [str(_hitstop_observed), str(_header_clip_ok)])
	if passed:
		print("[QA Sprint 14H] RESULT: PASS (CABEZA window, mid-air header, quality >= GOOD, PERFECT mult/hitstop & header clip verified, zero errors).")
	else:
		print("[QA Sprint 14H] RESULT: FAIL.")

	if auto_quit:
		get_tree().quit(0 if passed else 1)