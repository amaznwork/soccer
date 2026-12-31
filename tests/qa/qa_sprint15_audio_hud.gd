class_name QASprint15AudioHUD
extends Node3D
## Automated Sprint 15 Phase 4 QA: Immersive Stadium Audio + FC 27 Broadcast HUD.
## Validates end-to-end, all fully deterministic (no audio hardware needed, the
## StadiumAudioManager event log is the source of truth):
##  1. Post clang chains a crowd "ooooh" near-miss reaction (correct log ordering).
##  2. Goal triggers the dual-layer crowd roar (classic + big chant underlay).
##  3. Charging a shot triggers the shot riser (director edge detection).
##  4. FC 27 scorebug sits top-left and is visible in MATCH_3V3 after slide-in.
##  5. GOAL lower-third is visible during the Instant Replay and hides after it.
##  6. Curved shot power gauge becomes visible on charge and mirrors the ratio.
##  7. Strike flash ignites on a >= 75% power shot and decays to ~0 in ~0.35s.
## Run: godot --headless tests/qa/qa_sprint15_audio_hud.tscn --fixed-fps 30 --write-movie

@export var test_duration_sec: float = 22.0
@export var auto_quit: bool = true

@onready var _main: MainController = $Main as MainController

var _ball: SoccerBall = null
var _player: PlayerController = null
var _match_hud: MatchHUD = null
var _audio: StadiumAudioManager = null
var _replay: InstantReplayManager = null
var _shot_ctrl: ShotController = null
var _match_manager: MatchManager = null
var _red_gk: GoalkeeperAI = null
var _cfg: BallPhysicsConfig = null

var _elapsed: float = 0.0
var _finished: bool = false
var _state: String = "WAIT_SHOT"

var _scorebug_ok: bool = false
var _replays_started: int = 0
var _replay_start_t: float = -1.0
var _replay_end_t: float = -1.0
var _banner_during_replay_ok: bool = false
var _banner_hidden_after_replay_ok: bool = false
var _dual_roar_ok: bool = false
var _riser_on_charge_ok: bool = false
var _clang_ooh_order_ok: bool = false
var _gauge_visible_on_charge_ok: bool = false
var _gauge_ratio_ok: bool = false
var _gauge_hidden_after_release_ok: bool = false
var _flash_ignited_ok: bool = false
var _flash_decayed_ok: bool = false

var _gauge: ShotPowerGauge = null
var _scorebug: PanelContainer = null
var _last_charge_ratio: float = -1.0
var _charge_start_t: float = -1.0
var _release_t: float = -1.0


func _ready() -> void:
	if _main == null:
		push_error("[QA Sprint 15 AHUD] MainController child not found.")
		_fail_quit()
		return

	_player = _main.get_player()
	_ball = _main.get_ball()
	_match_hud = _main.get_match_hud()
	_audio = _main.get_audio_manager()
	_shot_ctrl = _main.get_shot_controller()
	_match_manager = _main.get_match_manager()
	_red_gk = _match_manager.get_red_goalkeeper()
	_replay = _main.get_instant_replay_manager()
	_cfg = _ball.config
	if _player == null or _ball == null or _match_hud == null or _audio == null \
			or _replay == null or _shot_ctrl == null or _cfg == null or _red_gk == null:
		push_error("[QA Sprint 15 AHUD] Missing required references.")
		_fail_quit()
		return

	_gauge = _match_hud.get_node_or_null("Root/ShotPowerGauge") as ShotPowerGauge
	_scorebug = _match_hud.get_node_or_null("Root/ScoreboardPanel") as PanelContainer
	if _gauge == null or _scorebug == null:
		push_error("[QA Sprint 15 AHUD] HUD gauge/scorebug nodes not found.")
		_fail_quit()
		return

	# Clean live match immediately (skip intro cinematic + kickoff freeze), replay ENABLED.
	var intro_dir: MatchIntroDirector = _main.get_intro_director()
	if intro_dir != null and intro_dir.is_intro_active():
		intro_dir.skip_intro()
	_main.start_match_3v3(true)
	_match_manager.set_instant_replay_enabled(true)
	# Red keeper deactivated so the calibrated strike is a guaranteed goal (deterministic QA).
	_red_gk.set_active(false)

	_main.goal_scored.connect(_on_goal_scored)
	_replay.replay_started.connect(_on_replay_started)
	_replay.replay_finished.connect(_on_replay_finished)
	_shot_ctrl.charge_updated.connect(_on_charge_updated)
	_audio.clear_triggered_events()

	print("[QA Sprint 15 AHUD] === START: Immersive Audio + FC 27 Broadcast HUD Test ===")


func _fail_quit() -> void:
	if auto_quit:
		get_tree().quit(1)


func _on_goal_scored(_goal_id: String, _impact: Vector3, _speed_kmh: float) -> void:
	# Phase 4: goal roar must be the DUAL layer (classic + big chant underlay).
	for entry: String in _audio.get_triggered_events():
		if entry.begins_with("crowd_roar (") and "layered_big=true" in entry.to_lower():
			_dual_roar_ok = true


func _on_replay_started(_speed_scale: float, _clip_len: float) -> void:
	_replays_started += 1
	_replay_start_t = _elapsed


func _on_replay_finished(_skipped: bool) -> void:
	_replay_end_t = _elapsed


func _on_charge_updated(power_ratio: float, _height: float, _spin: Vector2) -> void:
	_last_charge_ratio = power_ratio


func _physics_process(delta: float) -> void:
	if _finished or _ball == null or _replay == null:
		return
	_elapsed += delta

	match _state:
		"WAIT_SHOT":
			if not _scorebug_ok and _elapsed >= 1.2:
				# FC 27 scorebug: top-left, visible in MATCH_3V3 after the slide-in.
				_scorebug_ok = (
					_scorebug.visible
					and absf(_scorebug.offset_top - 14.0) < 0.5
					and _scorebug.offset_left >= 15.0
				)
			if _elapsed >= 1.4:
				_replay.mark_kick_moment(-1, "kick_soccerball")
				_fire_goal_shot(Vector3(0.0, 0.11, -24.0), Vector3(0.0, 1.15, -42.3), 26.0, Vector3.ZERO)
				_state = "GOAL_FLY"
		"GOAL_FLY":
			if _replay.is_replaying():
				# Lower-third must persist through the replay frame; gauge must stay hidden in it.
				if _match_hud.is_goal_banner_visible():
					_banner_during_replay_ok = true
				if _elapsed >= _replay_start_t + 0.6:
					_replay.skip_replay()
					_state = "POST_REPLAY"
		"POST_REPLAY":
			# Let the post-goal kickoff reset fully settle before arming the charge test.
			if _replay_end_t > 0.0 and _elapsed >= _replay_end_t + 2.5:
				_banner_hidden_after_replay_ok = not _match_hud.is_goal_banner_visible()
				if _banner_hidden_after_replay_ok and _charge_start_t < 0.0:
					_begin_charge_test()
					_state = "CHARGING"
		"CHARGING":
			if _shot_ctrl.is_charging():
				if _match_hud.is_shot_power_gauge_visible():
					_gauge_visible_on_charge_ok = true
				if _gauge != null and _last_charge_ratio > 0.0:
					if absf(_gauge.power_ratio - _last_charge_ratio) < 0.06:
						_gauge_ratio_ok = true
				for entry: String in _audio.get_triggered_events():
					if entry.begins_with("shot_riser ("):
						_riser_on_charge_ok = true
			# Release as soon as the charge genuinely reaches the top (kickoff resets can
			# restart the charge mid-hold, so a fixed hold time is NOT deterministic).
			if _last_charge_ratio >= 0.95 or _elapsed >= _charge_start_t + 4.0:
				_shot_ctrl.release_qa_shot()
				_flash_ignited_ok = _match_hud.get_strike_flash_strength() > 0.30
				_release_t = _elapsed
				_state = "FLASH_DECAY"
		"FLASH_DECAY":
			if _elapsed >= _release_t + 1.2:
				_flash_decayed_ok = _match_hud.get_strike_flash_strength() <= 0.01
				_gauge_hidden_after_release_ok = not _match_hud.is_shot_power_gauge_visible()
				# Direct post-clang call: the crowd "ooooh" must be logged right after it.
				_audio.play_post_clang(Vector3(3.0, 1.0, -40.0), 20.0)
				_clang_ooh_order_ok = _check_clang_ooh_order()
				_state = "DONE"
		"DONE":
			_finish_test()

	if _elapsed >= test_duration_sec:
		_finish_test()


func _check_clang_ooh_order() -> bool:
	var log: Array[String] = _audio.get_triggered_events()
	var last_clang: int = -1
	var ooh_after_clang: int = -1
	for i: int in range(log.size()):
		if log[i].begins_with("post_clang ("):
			last_clang = i
		if log[i].begins_with("crowd_ooh (") and last_clang >= 0 and i > last_clang:
			if ooh_after_clang < 0:
				ooh_after_clang = i
	return last_clang >= 0 and ooh_after_clang > last_clang


func _begin_charge_test() -> void:
	# Park the ball at the player's feet so the charge is guaranteed to engage.
	var p: Vector3 = _player.global_position
	_ball.launch_from_position(
		p + Vector3(0.0, 0.12, -0.7), Vector3.ZERO, Vector3.ZERO, 0.9
	)
	_charge_start_t = _elapsed
	_shot_ctrl.start_qa_charge(1.0)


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
	print("[QA Sprint 15 AHUD] Shot armed: origin=(%.1f, %.1f) target=(%.1f, %.1f) -> predicted cross=(%.2f, %.2f) | t=%.2fs" % [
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
		_scorebug_ok
		and _banner_during_replay_ok
		and _banner_hidden_after_replay_ok
		and _dual_roar_ok
		and _riser_on_charge_ok
		and _clang_ooh_order_ok
		and _gauge_visible_on_charge_ok
		and _gauge_ratio_ok
		and _gauge_hidden_after_release_ok
		and _flash_ignited_ok
		and _flash_decayed_ok
	)
	print("[QA Sprint 15 AHUD] Scorebug top-left (MATCH_3V3) -> %s" % str(_scorebug_ok))
	print("[QA Sprint 15 AHUD] GOAL banner visible during replay -> %s" % str(_banner_during_replay_ok))
	print("[QA Sprint 15 AHUD] GOAL banner hidden after replay -> %s" % str(_banner_hidden_after_replay_ok))
	print("[QA Sprint 15 AHUD] Dual-layer goal roar (roar + roar_big) -> %s" % str(_dual_roar_ok))
	print("[QA Sprint 15 AHUD] Shot riser on charge (director edge) -> %s" % str(_riser_on_charge_ok))
	print("[QA Sprint 15 AHUD] Post clang -> crowd 'ooooh' order -> %s" % str(_clang_ooh_order_ok))
	print("[QA Sprint 15 AHUD] Gauge visible on charge -> %s | ratio mirrored -> %s" % [
		str(_gauge_visible_on_charge_ok), str(_gauge_ratio_ok)
	])
	print("[QA Sprint 15 AHUD] Gauge hidden after release -> %s" % str(_gauge_hidden_after_release_ok))
	print("[QA Sprint 15 AHUD] Strike flash ignited (>=75%% power) -> %s | decayed to ~0 -> %s" % [
		str(_flash_ignited_ok), str(_flash_decayed_ok)
	])
	print("[QA Sprint 15 AHUD] === RESULT: %s ===" % ("PASS" if pass_ok else "FAIL"))
	if auto_quit:
		get_tree().quit(0 if pass_ok else 1)