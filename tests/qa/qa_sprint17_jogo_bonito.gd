class_name QASprint17JogoBonito
extends Node3D
## Automated Sprint 17 Phase 6 QA: Jogo Bonito skill moves + celebration broadcast camera + intro sweep.
## Fully deterministic & headless-safe:
##  1. Forced STEPOVER / ROULETTE / ELASTICO all execute (3 distinct moves), the active
##     cooldown blocks an immediate re-trigger, and the ball stays tethered (<= 2.6 m flat)
##     to the exit lane for the whole move.
##  2. A solver-calibrated goal triggers GOAL_CELEBRATION with the celebration close-up
##     camera active (cinematic override on) and the crowd peak held; after the 2.6 s
##     window the shot hands off cleanly to the FC REPLAY (celebration cam off).
##  3. The broadcast intro plays for ~2.5 s and skips instantly on request.
## Run: godot --headless tests/qa/qa_sprint17_jogo_bonito.tscn --fixed-fps 30

@export var test_duration_sec: float = 30.0
@export var auto_quit: bool = true

@onready var _main: MainController = $Main as MainController

var _player: PlayerController = null
var _ball: SoccerBall = null
var _skills: SkillMoveController = null
var _match_manager: MatchManager = null
var _camera: FollowCamera = null
var _audio_director: StadiumAudioDirector = null
var _celebration_cam: CelebrationCameraDirector = null
var _intro: MatchIntroDirector = null
var _replay: InstantReplayManager = null
var _red_gk: GoalkeeperAI = null
var _cfg: BallPhysicsConfig = null

var _elapsed: float = 0.0
var _finished: bool = false
var _state: String = "WAIT_SETTLE"
var _state_t: float = -1.0

# --- Checks ---
var _hud_api_ok: bool = false
var _stepover_ok: bool = false
var _roulette_ok: bool = false
var _elastico_ok: bool = false
var _cooldown_block_ok: bool = false
var _tether_ok: bool = true
var _max_ball_gap: float = 0.0
var _tether_samples: int = 0
var _distinct_moves: PackedStringArray = PackedStringArray()
var _celebration_cam_ok: bool = false
var _crowd_peak_ok: bool = false
var _celebration_handoff_ok: bool = false
var _replay_seen: bool = false
var _replay_requested: bool = false
var _intro_duration_ok: bool = false
var _intro_skip_ok: bool = false
var _intro_duration: float = -1.0
var _intro_finished_count: int = 0
var _intro_expect: String = "FULL"
var _intro_start_t: float = -1.0
var _intro_skip_call_t: float = -1.0


func _ready() -> void:
	if _main == null:
		push_error("[QA Sprint 17 JB] MainController child not found.")
		_fail_quit()
		return

	_player = _main.get_player()
	_ball = _main.get_ball()
	_camera = _main.get_camera()
	_skills = _main.get_skill_move_controller()
	_match_manager = _main.get_match_manager()
	_audio_director = _main.get_audio_director()
	_celebration_cam = _main.get_celebration_camera_director()
	_intro = _main.get_intro_director()
	_replay = _main.get_instant_replay_manager()
	_red_gk = _match_manager.get_red_goalkeeper()
	_cfg = _ball.config
	if _player == null or _ball == null or _skills == null or _match_manager == null \
			or _camera == null or _celebration_cam == null or _intro == null \
			or _replay == null or _red_gk == null or _cfg == null:
		push_error("[QA Sprint 17 JB] Missing required references.")
		_fail_quit()
		return

	# Clean live match immediately (skip intro cinematic + kickoff freeze), replay ENABLED.
	if _intro.is_intro_active():
		_intro.skip_intro()
	_main.start_match_3v3(true)
	_match_manager.set_instant_replay_enabled(true)
	# Red keeper deactivated so the calibrated strike is a guaranteed goal (deterministic QA).
	_red_gk.set_active(false)

	# HUD feedback API must exist on both the mobile HUD and the legacy touch HUD.
	var mobile_hud: TouchControlsHUD = _main.get_touch_controls_hud()
	var legacy_hud: TouchControls = _main.get_hud()
	_hud_api_ok = (
		mobile_hud != null
		and mobile_hud.has_method("update_skill_feedback")
		and mobile_hud.has_method("flash_skill_move_success")
		and legacy_hud != null
		and legacy_hud.has_method("update_skill_feedback")
		and legacy_hud.has_method("flash_skill_move_success")
	)

	_match_manager.instant_replay_requested.connect(_on_replay_requested)
	_intro.intro_finished.connect(_on_intro_finished)
	print("[QA Sprint 17 JB] === START: Jogo Bonito + Celebration Cam + Intro Sweep Test ===")


func _fail_quit() -> void:
	if auto_quit:
		get_tree().quit(1)


func _on_replay_requested(_goal_id: String, _impact: Vector3) -> void:
	_replay_requested = true


func _on_intro_finished(skipped: bool) -> void:
	_intro_finished_count += 1
	if _intro_expect == "FULL":
		_intro_duration = _elapsed - _intro_start_t
		_intro_duration_ok = (not skipped) and _intro_duration >= 2.2 and _intro_duration <= 3.0
	elif _intro_expect == "SKIP":
		_intro_skip_ok = skipped and (_elapsed - _intro_skip_call_t) <= 1.0


func _physics_process(delta: float) -> void:
	if _finished or _ball == null:
		return
	_elapsed += delta

	match _state:
		"WAIT_SETTLE":
			if _state_t < 0.0:
				_state_t = _elapsed
			if _elapsed >= _state_t + 0.7:
				_state = "ARM_STEPOVER"
				_state_t = -1.0
		"ARM_STEPOVER":
			if _try_force_skill("STEPOVER"):
				_state = "RUN_STEPOVER"
		"RUN_STEPOVER":
			if _sample_tether():
				return
			_stepover_ok = _skills.get_last_skill_move() == "STEPOVER"
			# Immediate re-trigger MUST be blocked by the active cooldown (0.72 s).
			_cooldown_block_ok = not _skills.trigger_skill_move("ROULETTE", 1.0)
			_state = "COOLDOWN1"
			_state_t = _elapsed
		"COOLDOWN1":
			if _elapsed >= _state_t + 0.95:
				_state = "ARM_ROULETTE"
		"ARM_ROULETTE":
			if _try_force_skill("ROULETTE"):
				_state = "RUN_ROULETTE"
		"RUN_ROULETTE":
			if _sample_tether():
				return
			_roulette_ok = _skills.get_last_skill_move() == "ROULETTE"
			_state = "COOLDOWN2"
			_state_t = _elapsed
		"COOLDOWN2":
			if _elapsed >= _state_t + 0.95:
				_state = "ARM_ELASTICO"
		"ARM_ELASTICO":
			if _try_force_skill("ELASTICO"):
				_state = "RUN_ELASTICO"
		"RUN_ELASTICO":
			if _sample_tether():
				return
			_elastico_ok = _skills.get_last_skill_move() == "ELASTICO"
			_state = "GOAL_ARM"
			_state_t = _elapsed
		"GOAL_ARM":
			if _elapsed >= _state_t + 0.4:
				_replay.mark_kick_moment(-1, "kick_soccerball")
				_fire_goal_shot(Vector3(0.0, 0.11, -24.0), Vector3(0.0, 1.15, -42.3), 26.0, Vector3.ZERO)
				_state = "GOAL_WAIT"
				_state_t = _elapsed
		"GOAL_WAIT":
			if _match_manager.get_phase() == "GOAL_CELEBRATION":
				if not _celebration_cam_ok:
					_celebration_cam_ok = (
						_celebration_cam.is_celebration_camera_active()
						and _camera.is_cinematic_override_active()
					)
				if not _crowd_peak_ok and _audio_director != null:
					_crowd_peak_ok = _audio_director.is_celebration_peak_active()
			if _replay_requested:
				# The celebration close-up must be handed off BEFORE the replay starts.
				_celebration_handoff_ok = not _celebration_cam.is_celebration_camera_active()
				_state = "REPLAY_WAIT"
			elif _elapsed >= _state_t + 6.0:
				push_error("[QA Sprint 17 JB] Goal never registered — celebration checks will fail.")
				_state = "INTRO_FULL"
		"REPLAY_WAIT":
			if _replay.is_replaying():
				_replay_seen = true
				_replay.skip_replay()
			if _replay_seen and not _replay.is_replaying() and _match_manager.get_phase() != "GOAL_CELEBRATION":
				_state = "INTRO_FULL"
		"INTRO_FULL":
			if _intro_start_t < 0.0:
				_intro_expect = "FULL"
				_intro_finished_count = 0
				_intro_start_t = _elapsed
				_main.start_match_3v3(false)
			if _intro_finished_count >= 1:
				_state = "INTRO_SKIP"
				_intro_start_t = -1.0
		"INTRO_SKIP":
			if _intro_start_t < 0.0:
				_intro_expect = "SKIP"
				_intro_finished_count = 0
				_intro_start_t = _elapsed
				_intro_skip_call_t = -1.0
				_main.start_match_3v3(false)
			elif _intro_skip_call_t < 0.0 and _elapsed >= _intro_start_t + 0.5 and _intro.is_intro_active():
				_intro_skip_call_t = _elapsed
				_intro.skip_intro()
			if _intro_finished_count >= 1:
				_state = "DONE"

	if _state == "DONE" or _elapsed >= test_duration_sec:
		_finish_test()


## True while the skill move is still animating (samples the ball tether every tick).
func _sample_tether() -> bool:
	if not _player.is_performing_skill_move():
		return false
	if _ball.global_position.y <= 0.75:
		var gap: float = Vector2(
			_ball.global_position.x - _player.global_position.x,
			_ball.global_position.z - _player.global_position.z
		).length()
		_max_ball_gap = maxf(_max_ball_gap, gap)
		_tether_samples += 1
		if gap > 2.6:
			_tether_ok = false
	return true


## Places the ball right at the player's feet and requests a forced skill move.
func _try_force_skill(move_name: String) -> bool:
	if _state_t < 0.0 or _elapsed >= _state_t + 0.4:
		_state_t = _elapsed
		_place_ball_at_feet()
	if _skills.trigger_skill_move(move_name, 1.0):
		if not _distinct_moves.has(move_name):
			_distinct_moves.append(move_name)
		return true
	return false


func _place_ball_at_feet() -> void:
	var facing: Vector3 = _player.get_facing_direction()
	var pos: Vector3 = _player.global_position + facing * 0.75
	pos.y = 0.11
	_ball.launch_from_position(pos, Vector3.ZERO, Vector3.ZERO, 0.9)


## Solver-calibrated strike that genuinely crosses the goal plane at the requested target.
func _fire_goal_shot(origin: Vector3, target: Vector3, speed: float, spin: Vector3) -> void:
	var vel: Vector3 = _solve_launch(origin, target, speed, spin)
	_ball.launch_from_position(origin, vel, spin, 0.9)
	print("[QA Sprint 17 JB] Shot armed: origin=(%.1f, %.1f) target=(%.1f, %.1f) | t=%.2fs" % [
		origin.x, origin.z, target.x, target.y, _elapsed
	])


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
	if _finished:
		return
	_finished = true
	var all_ok: bool = (
		_hud_api_ok
		and _stepover_ok and _roulette_ok and _elastico_ok
		and _cooldown_block_ok
		and _tether_ok and _tether_samples >= 8 and _distinct_moves.size() >= 3
		and _celebration_cam_ok and _crowd_peak_ok and _celebration_handoff_ok
		and _replay_seen
		and _intro_duration_ok and _intro_skip_ok
	)
	print("[QA Sprint 17 JB] HUD feedback API: %s" % ("OK" if _hud_api_ok else "FAIL"))
	print("[QA Sprint 17 JB] STEPOVER: %s | ROULETTE: %s | ELASTICO: %s | distinct=%d" % [
		"OK" if _stepover_ok else "FAIL", "OK" if _roulette_ok else "FAIL",
		"OK" if _elastico_ok else "FAIL", _distinct_moves.size()
	])
	print("[QA Sprint 17 JB] Cooldown block: %s | tether: %s (max gap %.2f m, %d samples)" % [
		"OK" if _cooldown_block_ok else "FAIL", "OK" if _tether_ok else "FAIL",
		_max_ball_gap, _tether_samples
	])
	print("[QA Sprint 17 JB] Celebration cam: %s | crowd peak: %s | replay handoff: %s | replay seen: %s" % [
		"OK" if _celebration_cam_ok else "FAIL", "OK" if _crowd_peak_ok else "FAIL",
		"OK" if _celebration_handoff_ok else "FAIL", "OK" if _replay_seen else "FAIL"
	])
	print("[QA Sprint 17 JB] Intro duration: %s (%.2fs) | intro skip: %s" % [
		"OK" if _intro_duration_ok else "FAIL", _intro_duration,
		"OK" if _intro_skip_ok else "FAIL"
	])
	if all_ok:
		print("[QA Sprint 17 JB] === PASS: Jogo Bonito Phase 6 verified ===")
	else:
		push_error("[QA Sprint 17 JB] === FAIL: one or more checks did not pass ===")
	if auto_quit:
		get_tree().quit(0 if all_ok else 1)
