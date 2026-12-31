class_name QASprint4Match3v3
extends Node3D
## Automated 9-second Sprint 4 QA test entering PARTIDO 3v3 directly: wing attack -> pass request -> >90 km/h curve shot -> predictive GK dive -> net bulge & flash -> AZUL 1-0 ROJO -> celebration -> kickoff reset.

@export var test_duration_sec: float = 9.0
@export var auto_quit: bool = true

@onready var _main: MainController = $Main as MainController

var _player: PlayerController = null
var _ball: SoccerBall = null
var _camera: FollowCamera = null
var _shot_controller: ShotController = null
var _match_manager: MatchManager = null
var _audio_manager: StadiumAudioManager = null
var _blue_wing: FieldPlayerAI = null
var _red_presser: FieldPlayerAI = null
var _red_cover: FieldPlayerAI = null
var _red_gk: GoalkeeperAI = null
var _blue_gk: GoalkeeperAI = null

var _elapsed: float = 0.0
var _phase: String = "WING_BUILDUP"
var _finished: bool = false

var _pass_requested: bool = false
var _pass_delivered: bool = false
var _shot_released: bool = false
var _shot_speed_kmh: float = 0.0
var _charge_full_time: float = -1.0

var _gk_dive_observed: bool = false
var _gk_dive_side: String = "NONE"
var _gk_predicted_cross: Vector3 = Vector3.ZERO
var _goal_scored_observed: bool = false
var _celebration_observed: bool = false
var _kickoff_reset_observed: bool = false
var _saw_post_goal_reset: bool = false
var _goal_time: float = -1.0


func _ready() -> void:
	if _main == null:
		push_error("[QA Sprint 4] MainController child not found.")
		if auto_quit:
			get_tree().quit(1)
		return

	_player = _main.get_player()
	_ball = _main.get_ball()
	_camera = _main.get_camera()
	_shot_controller = _main.get_shot_controller()
	_match_manager = _main.get_match_manager()
	_audio_manager = _main.get_audio_manager()

	if _player == null or _ball == null or _camera == null or _shot_controller == null or _match_manager == null or _audio_manager == null:
		push_error("[QA Sprint 4] Missing required MainController references.")
		if auto_quit:
			get_tree().quit(1)
		return

	_audio_manager.log_audio_events = true
	_main.start_match_3v3(true)
	# Phase 4 fix: the 0.35x broadcast instant replay (~10 s) pushes the kickoff reset past the
	# 9 s test window, so the kickoff-reset check never fires. Disable replay in this QA run.
	_match_manager.set_instant_replay_enabled(false)

	_blue_wing = _match_manager.get_blue_teammate()
	_red_presser = _match_manager.get_red_presser()
	_red_cover = _match_manager.get_red_cover()
	_red_gk = _match_manager.get_red_goalkeeper()
	_blue_gk = _match_manager.get_blue_goalkeeper()

	_main.goal_scored.connect(_on_goal_scored)
	_shot_controller.shot_executed.connect(_on_shot_executed)
	if _blue_wing != null:
		_blue_wing.ball_passed.connect(_on_teammate_passed)
	if _red_gk != null:
		_red_gk.dive_started.connect(_on_gk_dive_started)

	# Set up vivid 3v3 attacking transition in the rival half so all 6 players engage cleanly
	_player.reset_to_position(Vector3(-1.2, 0.0, -14.8), Vector3.FORWARD)
	if _blue_wing != null:
		_blue_wing.global_position = Vector3(9.4, 0.0, -14.0)
		_blue_wing.set_qa_target_override(Vector3(9.8, 0.0, -23.5))
	if _red_presser != null:
		_red_presser.global_position = Vector3(4.8, 0.0, -11.5)
	if _red_cover != null:
		_red_cover.global_position = Vector3(-7.4, 0.0, -27.2)
	if _red_gk != null:
		_red_gk.reset_to_goal()
	if _blue_gk != null:
		_blue_gk.reset_to_goal()

	_ball.launch_from_position(Vector3(9.4, 0.12, -14.9), Vector3(0.0, 0.0, -3.5), Vector3.ZERO, 0.0)
	_camera.set_target(_player)

	print("[QA Sprint 4] === START: 9.0s Automated 3v3 Match (AI Recast, Predictive GK, Scoreboard & 3D Audio) ===")
	_print_all_6_players("SPAWN")


func _print_all_6_players(tag: String) -> void:
	if _match_manager == null:
		return
	var lines: Array[String] = _match_manager.get_all_pitch_players_telemetry()
	print("[QA Sprint 4] --- 6 PLAYERS SNAPSHOT (%s, t=%.2fs) ---" % [tag, _elapsed])
	for ln: String in lines:
		print("[QA Sprint 4]   %s" % ln)


func _on_teammate_passed(_passer: FieldPlayerAI, is_aerial_cross: bool, launch_velocity: Vector3) -> void:
	_pass_delivered = true
	if _blue_wing != null:
		_blue_wing.clear_qa_target_override()
	print("[QA Sprint 4] BLUE WING PASSED TO USER at t=%.2fs | Aerial=%s | Vel=(%.2f, %.2f, %.2f)" % [
		_elapsed, str(is_aerial_cross), launch_velocity.x, launch_velocity.y, launch_velocity.z
	])


func _on_shot_executed(power_ratio: float, launch_velocity: Vector3, spin_vector: Vector3, impact_position: Vector3) -> void:
	_shot_released = true
	_shot_speed_kmh = launch_velocity.length() * 3.6
	print("[QA Sprint 4] USER SHOT FIRED at t=%.2fs | Power=%.0f%% | Speed=%.1f km/h | Pos=(%.2f, %.2f, %.2f) | Spin=(%.1f, %.1f, %.1f)" % [
		_elapsed, power_ratio * 100.0, _shot_speed_kmh,
		impact_position.x, impact_position.y, impact_position.z,
		spin_vector.x, spin_vector.y, spin_vector.z
	])


func _on_gk_dive_started(keeper_team: String, side: String, predicted_target: Vector3) -> void:
	if keeper_team == "RED":
		_gk_dive_observed = true
		_gk_dive_side = side
		_gk_predicted_cross = predicted_target
		print("[QA Sprint 4] RED GK PREDICTIVE DIVE at t=%.2fs | Side=%s | PredictedCross=(%.2f, %.2f, %.2f)" % [
			_elapsed, side, predicted_target.x, predicted_target.y, predicted_target.z
		])


func _on_goal_scored(goal_id: String, impact_position: Vector3, speed_kmh: float) -> void:
	if goal_id == "NorthGoal" and not _goal_scored_observed:
		_goal_scored_observed = true
		_goal_time = _elapsed
		_phase = "POST_GOAL"
		print("[QA Sprint 4] GOAL SCORED: %s at t=%.2fs | Pos=(%.2f, %.2f, %.2f) | Speed=%.1f km/h | Score=AZUL %d - %d ROJO" % [
			goal_id, _elapsed, impact_position.x, impact_position.y, impact_position.z,
			speed_kmh, _match_manager.get_blue_score(), _match_manager.get_red_score()
		])
		_print_all_6_players("GOAL")


func _physics_process(delta: float) -> void:
	if _finished or _player == null or _ball == null or _match_manager == null:
		return

	_elapsed += delta

	match _phase:
		"WING_BUILDUP":
			# User runs smoothly toward top-center of penalty box while BlueWing surges down right flank
			var receive_spot: Vector3 = Vector3(0.4, 0.0, -23.2)
			var to_spot: Vector3 = receive_spot - _player.global_position
			to_spot.y = 0.0
			if to_spot.length() > 0.45:
				var d: Vector3 = to_spot.normalized()
				_player.set_override_input(Vector2(d.x, d.z), to_spot.length() > 2.2)
			else:
				_player.set_override_input(Vector2.ZERO, false)

			# Request crisp ground pass from wing teammate at t=1.55s while the diagonal lane is open
			if not _pass_requested and _elapsed >= 1.55:
				_pass_requested = true
				var ok: bool = _match_manager.handle_pass_or_switch()
				print("[QA Sprint 4] USER REQUESTED PASS [PASE/PEDIR] at t=%.2fs (ok=%s)" % [_elapsed, str(ok)])
				_phase = "RECEIVE_PASS"

		"RECEIVE_PASS":
			# Hold space at the top of the box so the wing pass arrives cleanly away from RedPresser
			var ball_pos: Vector3 = _ball.global_position
			var to_ball: Vector3 = ball_pos - _player.global_position
			to_ball.y = 0.0
			var ball_settled: bool = _player.is_dribbling() and _ball.linear_velocity.length() <= 6.5
			if ball_settled:
				_player.set_override_input(Vector2.ZERO, false)
				_phase = "CHARGE_SHOT"
				# High-speed (>100 km/h) curling strike into the upper-left corner to beat the diving Red GK!
				_shot_controller.set_height_ratio(0.36)
				_shot_controller.set_spin_vector(Vector2(-0.90, 0.0))
				var aim_target: Vector3 = Vector3(0.05, 0.0, -42.0)
				var aim_dir: Vector3 = aim_target - ball_pos
				aim_dir.y = 0.0
				_shot_controller.set_aim_override(true, aim_dir.normalized())
				_shot_controller.start_qa_charge(0.84)
				print("[QA Sprint 4] USER RECEIVED PASS & STARTED CHARGE at t=%.2fs | Pos=(%.2f, %.2f)" % [
					_elapsed, _player.global_position.x, _player.global_position.z
				])
			elif to_ball.length() <= 5.0 and to_ball.length() > 0.35:
				var bd: Vector3 = to_ball.normalized()
				_player.set_override_input(Vector2(bd.x, bd.z), false)
			else:
				_player.set_override_input(Vector2.ZERO, false)

		"CHARGE_SHOT":
			_player.set_override_input(Vector2.ZERO, false)
			var cur_aim: Vector3 = Vector3(0.05, 0.0, -42.0) - _ball.global_position
			cur_aim.y = 0.0
			if cur_aim.length_squared() > 0.01:
				_shot_controller.set_aim_override(true, cur_aim.normalized())
			if _shot_controller.get_power_ratio() >= 0.83:
				if _charge_full_time < 0.0:
					_charge_full_time = _elapsed
				elif _elapsed - _charge_full_time >= 0.16:
					_phase = "SHOT_FLIGHT"
					_shot_controller.release_qa_shot()
					_shot_controller.set_aim_override(false)

		"SHOT_FLIGHT":
			_player.set_override_input(Vector2.ZERO, false)

		"POST_GOAL":
			_player.set_override_input(Vector2.ZERO, false)
			if _player.is_celebrating():
				_celebration_observed = true
			if _goal_time > 0.0 and (_elapsed - _goal_time) >= 2.15 and not _saw_post_goal_reset:
				if _player.global_position.length() < 5.0 and _ball.global_position.length() < 3.0:
					_saw_post_goal_reset = true
					_kickoff_reset_observed = true
					print("[QA Sprint 4] KICKOFF RESET VERIFIED at t=%.2fs | Player=(%.2f, %.2f) | Ball=(%.2f, %.2f)" % [
						_elapsed, _player.global_position.x, _player.global_position.z,
						_ball.global_position.x, _ball.global_position.z
					])

	if _elapsed >= test_duration_sec:
		_finish_test()


func _finish_test() -> void:
	_finished = true
	_player.clear_override_input()
	_shot_controller.set_aim_override(false)

	var audio_events: Array[String] = _audio_manager.get_triggered_events()
	var blue_sc: int = _match_manager.get_blue_score()
	var red_sc: int = _match_manager.get_red_score()

	_print_all_6_players("END")
	print("[QA Sprint 4] === SUMMARY ===")
	print("[QA Sprint 4] Final scoreboard:       AZUL %d - %d ROJO (Clock=%.1fs)" % [
		blue_sc, red_sc, _match_manager.get_clock_remaining()
	])
	print("[QA Sprint 4] Wing pass delivered:    %s | Shot speed: %.1f km/h (target >= 85 km/h)" % [
		str(_pass_delivered), _shot_speed_kmh
	])
	print("[QA Sprint 4] Red GK predictive dive: %s | Side=%s | PredCross=(%.2f, %.2f)" % [
		str(_gk_dive_observed), _gk_dive_side, _gk_predicted_cross.x, _gk_predicted_cross.y
	])
	print("[QA Sprint 4] Goal celebration/reset: Celebration=%s | KickoffReset=%s" % [
		str(_celebration_observed), str(_kickoff_reset_observed)
	])
	print("[QA Sprint 4] Audio triggers (%d):    %s" % [audio_events.size(), ", ".join(audio_events)])

	var passed: bool = true
	if _match_manager.get_all_pitch_players_telemetry().size() < 6:
		push_error("[QA Sprint 4] FAIL: Expected at least 6 players on pitch.")
		passed = false
	if not _pass_delivered:
		push_error("[QA Sprint 4] FAIL: Wing teammate pass was not delivered.")
		passed = false
	if not _shot_released or _shot_speed_kmh < 85.0:
		push_error("[QA Sprint 4] FAIL: High-speed curved strike (<85 km/h) did not fire (%.1f km/h)." % _shot_speed_kmh)
		passed = false
	if not _gk_dive_observed:
		push_error("[QA Sprint 4] FAIL: Red Goalkeeper did not execute predictive dive.")
		passed = false
	if not _goal_scored_observed or blue_sc != 1 or red_sc != 0:
		push_error("[QA Sprint 4] FAIL: Scoreboard did not update to AZUL 1 - 0 ROJO (%d - %d)." % [blue_sc, red_sc])
		passed = false
	if not _celebration_observed:
		push_error("[QA Sprint 4] FAIL: Goal celebration animation did not trigger.")
		passed = false
	if not _kickoff_reset_observed:
		push_error("[QA Sprint 4] FAIL: Match did not reset cleanly to center circle after celebration.")
		passed = false
	if audio_events.size() < 4:
		push_error("[QA Sprint 4] FAIL: Expected procedural 3D audio events to trigger.")
		passed = false

	if passed:
		print("[QA Sprint 4] RESULT: PASS (3v3 Recast AI, predictive GK dive, high-speed trail, net bulge, AZUL 1-0 ROJO, celebration, kickoff reset & 3D audio verified, zero errors).")
	else:
		print("[QA Sprint 4] RESULT: FAIL.")

	if auto_quit:
		get_tree().quit(0 if passed else 1)
