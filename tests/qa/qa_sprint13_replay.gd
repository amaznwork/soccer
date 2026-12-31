class_name QASprint13Replay
extends Node3D
## Automated Sprint 13 Phase 3 QA: Broadcast Instant Replay system end-to-end.
## Goal 1 (straight upper-corner strike, ~18 m): replay must auto-trigger at 0.35x from the
## GOAL_SIDE cinematic preset, buffer capped at 120 frames (4 s @ 30 Hz), and the skip button
## must interrupt playback in <= 0.45 s.
## Goal 2 (finesse curl with 46 rad/s sidespin): the dramatic angle director must select the
## elevated CRANE preset because the shot bends > 0.9 m around the keeper.
## Run: godot --headless tests/qa/qa_sprint13_replay.tscn --fixed-fps 30 --write-movie

@export var test_duration_sec: float = 16.0
@export var auto_quit: bool = true

@onready var _main: MainController = $Main as MainController

var _ball: SoccerBall = null
var _player: PlayerController = null
var _camera: FollowCamera = null
var _match_manager: MatchManager = null
var _replay: InstantReplayManager = null
var _red_gk: GoalkeeperAI = null
var _cfg: BallPhysicsConfig = null

var _elapsed: float = 0.0
var _finished: bool = false
var _state: String = "WAIT1"

var _goals_scored: int = 0
var _replays_started: int = 0
var _buffer_cap_ok: bool = true
var _max_buffer_frames: int = 0

var _replay1_speed_ok: bool = false
var _replay1_speed: float = -1.0
var _replay1_angle: String = "NONE"
var _replay1_angle_ok: bool = false
var _replay2_speed_ok: bool = false
var _replay2_speed: float = -1.0
var _replay2_angle: String = "NONE"
var _replay2_angle_ok: bool = false

var _skip_called: bool = false
var _skip_called_t: float = -1.0
var _last_replay_end_t: float = -1.0
var _skip1_latency_ok: bool = false
var _skip2_latency_ok: bool = false
var _goal2_arm_t: float = -1.0


func _ready() -> void:
	if _main == null:
		push_error("[QA Sprint 13 RP] MainController child not found.")
		_fail_quit()
		return

	_player = _main.get_player()
	_ball = _main.get_ball()
	_camera = _main.get_camera()
	_match_manager = _main.get_match_manager()
	_red_gk = _match_manager.get_red_goalkeeper()
	_cfg = _ball.config
	var replay_nodes: Array[Node] = get_tree().get_nodes_in_group("instant_replay_manager")
	if replay_nodes.size() > 0 and replay_nodes[0] is InstantReplayManager:
		_replay = replay_nodes[0] as InstantReplayManager
	if _player == null or _ball == null or _replay == null or _cfg == null or _red_gk == null:
		push_error("[QA Sprint 13 RP] Missing required references.")
		_fail_quit()
		return

	# Clean live match immediately (skip intro cinematic + kickoff freeze), replay ENABLED.
	var intro_dir: MatchIntroDirector = _main.get_intro_director()
	if intro_dir != null and intro_dir.is_intro_active():
		intro_dir.skip_intro()
	_main.start_match_3v3(true)
	_match_manager.set_instant_replay_enabled(true)
	# Red keeper deactivated so the calibrated strikes are guaranteed goals (deterministic QA).
	_red_gk.set_active(false)

	_main.goal_scored.connect(_on_goal_scored)
	_replay.replay_started.connect(_on_replay_started)
	_replay.replay_finished.connect(_on_replay_finished)

	_camera.set_target(_player)
	print("[QA Sprint 13 RP] === START: Broadcast Instant Replay 0.35x / Multi-Angle Test ===")


func _fail_quit() -> void:
	if auto_quit:
		get_tree().quit(1)


func _on_goal_scored(_goal_id: String, _impact: Vector3, _speed_kmh: float) -> void:
	_goals_scored += 1


func _on_replay_started(_speed_scale: float, _clip_len: float) -> void:
	_replays_started += 1
	_skip_called = false
	_skip_called_t = -1.0
	if _replays_started == 1:
		_replay1_speed = _replay.get_replay_speed()
		_replay1_speed_ok = is_equal_approx(_replay1_speed, 0.35)
		_replay1_angle = _replay.get_last_replay_angle_id()
		_replay1_angle_ok = _replay1_angle == "GOAL_SIDE"
	elif _replays_started == 2:
		_replay2_speed = _replay.get_replay_speed()
		_replay2_speed_ok = is_equal_approx(_replay2_speed, 0.35)
		_replay2_angle = _replay.get_last_replay_angle_id()
		_replay2_angle_ok = _replay2_angle == "CRANE"


func _on_replay_finished(_skipped: bool) -> void:
	_last_replay_end_t = _elapsed
	if _skip_called_t > 0.0:
		var latency: float = _last_replay_end_t - _skip_called_t
		if _replays_started == 1:
			_skip1_latency_ok = latency <= 0.45
		elif _replays_started == 2:
			_skip2_latency_ok = latency <= 0.45
	if _replays_started == 1:
		_goal2_arm_t = _elapsed + 1.4


func _physics_process(delta: float) -> void:
	if _finished or _ball == null or _replay == null:
		return
	_elapsed += delta

	# 30 Hz ring buffer must NEVER exceed the 120-frame (4 s) cap while recording.
	if not _replay.is_replaying():
		var frames: int = _replay.get_recorded_frame_count()
		_max_buffer_frames = maxf(_max_buffer_frames, frames)
		if frames > 120:
			_buffer_cap_ok = false

	match _state:
		"WAIT1":
			if _elapsed >= 0.8:
				_replay.mark_kick_moment(-1, "kick_soccerball")
				_fire_goal_shot(Vector3(0.0, 0.11, -24.0), Vector3(0.0, 1.15, -42.3), 26.0, Vector3.ZERO)
				_state = "GOAL1"
		"GOAL1":
			if _replays_started == 1 and _replay.is_replaying() and not _skip_called and _skip_called_t < 0.0:
				_skip_called_t = _elapsed
				_skip_called = true
				_replay.skip_replay()
			if _replays_started == 1 and not _replay.is_replaying() and _last_replay_end_t > 0.0:
				_state = "INTERMISSION"
		"INTERMISSION":
			if _goal2_arm_t > 0.0 and _elapsed >= _goal2_arm_t:
				_goal2_arm_t = -1.0
				_replay.mark_kick_moment(-1, "kick_soccerball")
				_fire_goal_shot(Vector3(9.0, 0.11, -26.0), Vector3(-1.2, 1.30, -42.0), 25.0, Vector3(0.0, 46.0, 0.0))
				_state = "GOAL2"
		"GOAL2":
			if _replays_started == 2 and _replay.is_replaying() and not _skip_called:
				_skip_called_t = _elapsed
				_skip_called = true
				_replay.skip_replay()
			if _replays_started == 2 and not _replay.is_replaying() and _skip2_latency_ok:
				_state = "DONE"

	if _state == "DONE" or _elapsed >= test_duration_sec:
		_finish_test()


## Solver-calibrated strike that genuinely crosses the goal plane at the requested target.
func _fire_goal_shot(origin: Vector3, target: Vector3, speed: float, spin: Vector3) -> void:
	var vel: Vector3 = _solve_launch(origin, target, speed, spin)
	var dt: float = BallTrajectorySolver.get_fixed_dt()
	var res: BallTrajectorySolver.TrajectoryResult = BallTrajectorySolver.simulate_trajectory(
		origin, vel, spin, _cfg, 2.4, dt, 0.0, null, 0
	)
	var approach: float = signf(origin.z - target.z)
	var cross: Dictionary = _plane_cross(res, target.z, approach)
	var cross_pt: Vector3 = cross.get("point", Vector3.ZERO) as Vector3
	print("[QA Sprint 13 RP] Shot armed: origin=(%.1f, %.1f) target=(%.1f, %.1f) -> predicted cross=(%.2f, %.2f) | t=%.2fs" % [
		origin.x, origin.z, target.x, target.y, cross_pt.x, cross_pt.y, _elapsed
	])
	_ball.launch_from_position(origin, vel, spin, 0.9)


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
	var pass_ok: bool = (
		_goals_scored >= 2
		and _replays_started == 2
		and _replay1_speed_ok
		and _replay1_angle_ok
		and _replay2_speed_ok
		and _replay2_angle_ok
		and _skip1_latency_ok
		and _skip2_latency_ok
		and _buffer_cap_ok
	)
	print("[QA Sprint 13 RP] Goals=%d (>=2) | Replays=%d (==2) | MaxBufferFrames=%d (<=120) -> %s" % [
		_goals_scored, _replays_started, _max_buffer_frames, str(_buffer_cap_ok)
	])
	print("[QA Sprint 13 RP] Replay1: speed=%.2fx angle=%s -> speed_ok=%s angle_ok=%s" % [
		_replay1_speed, _replay1_angle, str(_replay1_speed_ok), str(_replay1_angle_ok)
	])
	print("[QA Sprint 13 RP] Replay2: speed=%.2fx angle=%s -> speed_ok=%s angle_ok=%s" % [
		_replay2_speed, _replay2_angle, str(_replay2_speed_ok), str(_replay2_angle_ok)
	])
	print("[QA Sprint 13 RP] Skip1 latency_ok=%s | Skip2 latency_ok=%s" % [
		str(_skip1_latency_ok), str(_skip2_latency_ok)
	])
	print("[QA Sprint 13 RP] === RESULT: %s ===" % ("PASS" if pass_ok else "FAIL"))
	if auto_quit:
		get_tree().quit(0 if pass_ok else 1)
