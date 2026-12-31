class_name QASprint13GKReactive
extends Node3D
## Automated Sprint 13 Phase 3 QA: reactive goalkeeper dive bands, Magnus curve tracking & recovery.
## 0.6s-2.9s:   LOW band dive  -> solver-calibrated strike crossing at (3.9, 0.45) -> band "LOW", side LEFT.
## 3.3s-5.6s:   MID band dive  -> strike crossing at (-3.9, 0.95) -> band "MID", side RIGHT.
## 6.0s-8.3s:   HIGH band dive -> strike crossing at (3.9, 1.80) -> band "HIGH", side LEFT_HIGH.
## 8.7s-11.4s:  Finesse curl tracking -> GK final predicted cross within 0.45 m of the true
##               BallTrajectorySolver crossing despite late-breaking 46 rad/s Magnus curl.
## Also verifies DIVING -> RECOVER -> PATROL recovery state flow and >= 4 dives total.
## Run: godot --headless tests/qa/qa_sprint13_gk_reactive.tscn --fixed-fps 30 --write-movie

@export var test_duration_sec: float = 12.5
@export var auto_quit: bool = true

@onready var _main: MainController = $Main as MainController

var _ball: SoccerBall = null
var _player: PlayerController = null
var _camera: FollowCamera = null
var _match_manager: MatchManager = null
var _red_gk: GoalkeeperAI = null
var _cfg: BallPhysicsConfig = null

var _elapsed: float = 0.0
var _finished: bool = false
var _phase: String = "SETUP"

var _dives_total: int = 0
var _last_band: String = "NONE"
var _last_side_label: String = "NONE"
var _last_predicted_cross: Vector3 = Vector3.ZERO
var _saw_diving: bool = false
var _saw_recover: bool = false
var _saw_patrol_return: bool = false

var _band_low_ok: bool = false
var _band_mid_ok: bool = false
var _band_high_ok: bool = false
var _side_low_ok: bool = false
var _side_mid_ok: bool = false
var _side_high_ok: bool = false
var _curl_track_ok: bool = false
var _curl_track_err_m: float = 999.0
var _curl_reference_cross: Vector3 = Vector3.ZERO
var _dive_done: bool = false
var _round_recorded: bool = false


func _ready() -> void:
	if _main == null:
		push_error("[QA Sprint 13 GK] MainController child not found.")
		_fail_quit()
		return

	_player = _main.get_player()
	_ball = _main.get_ball()
	_camera = _main.get_camera()
	_match_manager = _main.get_match_manager()
	_red_gk = _match_manager.get_red_goalkeeper()
	_cfg = _ball.config

	if _player == null or _ball == null or _red_gk == null or _cfg == null:
		push_error("[QA Sprint 13 GK] Missing required references.")
		_fail_quit()
		return

	# Force a clean, immediately-live 3v3 match (skip broadcast intro + kickoff freeze) so the
	# reactive keeper is ACTIVE from the very first physics tick of the test.
	var intro_dir: MatchIntroDirector = _main.get_intro_director()
	if intro_dir != null and intro_dir.is_intro_active():
		intro_dir.skip_intro()
	_main.start_match_3v3(true)

	# Isolate the test: no replay, no out-of-bounds restarts, no field AI interference.
	_match_manager.set_instant_replay_enabled(false)
	_match_manager.set_out_of_bounds_enabled(false)
	var field_ai: Array[FieldPlayerAI] = _match_manager.get_field_ai_list()
	for i: int in range(field_ai.size()):
		var ai: FieldPlayerAI = field_ai[i]
		if ai != null and is_instance_valid(ai):
			ai.set_match_frozen(true)
			ai.global_position = Vector3(-20.0 - float(i) * 1.6, 0.0, 20.0)

	_player.reset_to_position(Vector3(24.0, 0.0, 18.0), Vector3.FORWARD)
	_camera.set_target(_player)
	_red_gk.reset_to_goal()
	_red_gk.dive_started.connect(_on_dive_started)
	_park_ball()

	_phase = "LOW"
	print("[QA Sprint 13 GK] === START: Reactive Goalkeeper Dive Bands / Curve Tracking Test ===")


func _fail_quit() -> void:
	if auto_quit:
		get_tree().quit(1)


func _park_ball() -> void:
	_ball.reset_ball(Vector3(30.0, 0.12, 20.0))


func _reset_round() -> void:
	_park_ball()
	_red_gk.reset_to_goal()
	_dive_done = false
	_round_recorded = false
	_saw_diving = false


func _on_dive_started(_team: String, side: String, predicted_target: Vector3) -> void:
	_dives_total += 1
	_last_side_label = side
	_last_predicted_cross = predicted_target
	if _red_gk.get_animator() != null:
		_last_band = _red_gk.get_animator().get_last_gk_dive_height_band()
	_dive_done = true


func _physics_process(delta: float) -> void:
	if _finished or _ball == null or _red_gk == null:
		return
	_elapsed += delta

	# Observe the DIVING -> RECOVER -> PATROL recovery flow after every dive.
	var gk_state: String = _red_gk.get_keeper_state()
	if gk_state == "DIVING":
		_saw_diving = true
	elif gk_state == "RECOVER" and _saw_diving:
		_saw_recover = true
	elif gk_state == "PATROL" and _saw_recover:
		_saw_patrol_return = true

	match _phase:
		"LOW":
			if _elapsed >= 0.55 and not _dive_done:
				_fire_calibration_shot(Vector3(0.0, 0.11, -26.0), Vector3(3.9, 0.45, -42.0), 24.0, Vector3.ZERO)
			if _dive_done and not _round_recorded:
				_round_recorded = true
				_band_low_ok = _last_band == "LOW"
				_side_low_ok = _last_side_label == "LEFT"
				print("[QA Sprint 13 GK] LOW dive: band=%s side=%s pred=(%.2f, %.2f) -> band_ok=%s side_ok=%s" % [
					_last_band, _last_side_label, _last_predicted_cross.x, _last_predicted_cross.y,
					str(_band_low_ok), str(_side_low_ok)
				])
			if _elapsed >= 2.9:
				_reset_round()
				_phase = "MID"
		"MID":
			if _elapsed >= 3.3 and not _dive_done:
				_fire_calibration_shot(Vector3(0.0, 0.11, -26.0), Vector3(-3.9, 0.95, -42.0), 24.0, Vector3.ZERO)
			if _dive_done and not _round_recorded:
				_round_recorded = true
				_band_mid_ok = _last_band == "MID"
				_side_mid_ok = _last_side_label == "RIGHT_MID"
				print("[QA Sprint 13 GK] MID dive: band=%s side=%s pred=(%.2f, %.2f) -> band_ok=%s side_ok=%s" % [
					_last_band, _last_side_label, _last_predicted_cross.x, _last_predicted_cross.y,
					str(_band_mid_ok), str(_side_mid_ok)
				])
			if _elapsed >= 5.6:
				_reset_round()
				_phase = "HIGH"
		"HIGH":
			if _elapsed >= 6.0 and not _dive_done:
				_fire_calibration_shot(Vector3(0.0, 0.11, -26.0), Vector3(3.9, 1.80, -42.0), 25.0, Vector3.ZERO)
			if _dive_done and not _round_recorded:
				_round_recorded = true
				_band_high_ok = _last_band == "HIGH"
				_side_high_ok = _last_side_label == "LEFT_HIGH"
				print("[QA Sprint 13 GK] HIGH dive: band=%s side=%s pred=(%.2f, %.2f) -> band_ok=%s side_ok=%s" % [
					_last_band, _last_side_label, _last_predicted_cross.x, _last_predicted_cross.y,
					str(_band_high_ok), str(_side_high_ok)
				])
			if _elapsed >= 8.3:
				_reset_round()
				_phase = "CURL"
		"CURL":
			if _elapsed >= 8.7 and not _dive_done:
				_fire_calibration_shot(Vector3(9.0, 0.11, -24.0), Vector3(3.85, 1.30, -42.0), 24.0, Vector3(0.0, 46.0, 0.0))
			if _dive_done and not _round_recorded:
				_round_recorded = true
				_curl_track_err_m = Vector2(
					_last_predicted_cross.x - _curl_reference_cross.x,
					_last_predicted_cross.y - _curl_reference_cross.y
				).length()
				_curl_track_ok = _curl_track_err_m <= 0.45
				print("[QA Sprint 13 GK] CURL dive: pred=(%.2f, %.2f) vs true=(%.2f, %.2f) | err=%.3f m (<= 0.45) -> %s" % [
					_last_predicted_cross.x, _last_predicted_cross.y,
					_curl_reference_cross.x, _curl_reference_cross.y,
					_curl_track_err_m, str(_curl_track_ok)
				])
			if _elapsed >= 12.0:
				_finish_test()
		_:
			pass


## Fires a solver-calibrated strike: iterates yaw/elevation against BallTrajectorySolver so the
## ball genuinely crosses the goal plane at the requested target point (spin included!).
func _fire_calibration_shot(origin: Vector3, target: Vector3, speed: float, spin: Vector3) -> void:
	var vel: Vector3 = _solve_launch(origin, target, speed, spin)
	var dt: float = BallTrajectorySolver.get_fixed_dt()
	var res: BallTrajectorySolver.TrajectoryResult = BallTrajectorySolver.simulate_trajectory(
		origin, vel, spin, _cfg, 2.4, dt, 0.0, null, 0
	)
	var approach: float = signf(origin.z - target.z)
	var cross: Dictionary = _plane_cross(res, target.z, approach)
	if bool(cross.get("valid", false)):
		_curl_reference_cross = cross.get("point", Vector3.ZERO) as Vector3
	_ball.launch_from_position(origin, vel, spin, 0.85)


func _solve_launch(origin: Vector3, target: Vector3, speed: float, spin: Vector3) -> Vector3:
	var dt: float = BallTrajectorySolver.get_fixed_dt()
	var aim_flat: Vector3 = Vector3(target.x - origin.x, 0.0, target.z - origin.z)
	var flat_len: float = maxf(aim_flat.length(), 1.0)
	var yaw_dir: Vector3 = aim_flat / flat_len
	var elev: float = 0.16
	var best_vel: Vector3 = yaw_dir * speed
	var best_err: float = 999.0
	for i: int in range(14):
		var dir: Vector3 = (yaw_dir * cos(elev) + Vector3.UP * sin(elev)).normalized()
		var vel: Vector3 = dir * speed
		var res: BallTrajectorySolver.TrajectoryResult = BallTrajectorySolver.simulate_trajectory(
			origin, vel, spin, _cfg, 2.4, dt, 0.0, null, 0
		)
		var approach: float = signf(origin.z - target.z)
		var cross: Dictionary = _plane_cross(res, target.z, approach)
		if not bool(cross.get("valid", false)):
			elev = clampf(elev + 0.06, 0.03, 0.62)
			continue
		var cp: Vector3 = cross.get("point", Vector3.ZERO) as Vector3
		var dx: float = cp.x - target.x
		var dy: float = cp.y - target.y
		var err: float = Vector2(dx, dy).length()
		if err < best_err:
			best_err = err
			best_vel = vel
		if err < 0.10:
			return vel
		var right: Vector3 = yaw_dir.cross(Vector3.UP)
		if right.length_squared() < 0.25:
			right = Vector3.RIGHT
		else:
			right = right.normalized()
		yaw_dir = (yaw_dir - right * clampf(dx / flat_len, -0.35, 0.35)).normalized()
		# Crossing too LOW (dy < 0) must RAISE elevation, so the correction is -dy.
		elev = clampf(elev + clampf(-dy * 0.075, -0.06, 0.06), 0.03, 0.62)
	return best_vel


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


func _finish_test() -> void:
	_finished = true
	var recovery_ok: bool = _saw_recover and _saw_patrol_return
	var pass_ok: bool = (
		_band_low_ok
		and _band_mid_ok
		and _band_high_ok
		and _side_low_ok
		and _side_mid_ok
		and _side_high_ok
		and _curl_track_ok
		and recovery_ok
		and _dives_total >= 4
	)
	print("[QA Sprint 13 GK] RecoveryFlow: DIVING=%s RECOVER=%s PATROL=%s -> %s" % [
		str(_saw_diving), str(_saw_recover), str(_saw_patrol_return), str(recovery_ok)
	])
	print("[QA Sprint 13 GK] TotalDives=%d (>=4)" % [_dives_total])
	print("[QA Sprint 13 GK] === RESULT: %s ===" % ("PASS" if pass_ok else "FAIL"))
	if auto_quit:
		get_tree().quit(0 if pass_ok else 1)
