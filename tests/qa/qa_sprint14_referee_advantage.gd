class_name QASprint14RefereeAdvantage
extends Node3D
## Automated Sprint 14 Phase 4 QA (Block B): PRO referee momentum-aware Advantage Rule.
## A) Config gate: AIConfig advantage params round-trip through default_ai_config.tres
##    (duration 2.2s, momentum 4.5 m/s, closeness 0.8m, recall backstep 1.0m).
## B) Scenario A (advantage completed + DEFERRED card): RED #4 fouls BLUE while the ball races
##    toward the north goal -> advantage granted (no whistle), play flows 2.2s, advantage
##    completed, and the promised yellow is only booked when MainController reports the next
##    natural stoppage via notify_stoppage_reached().
## C) Scenario B (advantage recalled -> free kick): RED #5 fouls BLUE again, then the ball
##    retreats toward BLUE's own goal -> advantage recalled instantly -> foul_called (free
##    kick restored) + immediate yellow card.
## Run: godot --headless tests/qa/qa_sprint14_referee_advantage.tscn --fixed-fps 30

const AI_CONFIG_PATH: String = "res://resources/tuning/default_ai_config.tres"
const REFEREE_SCENE_PATH: String = "res://scenes/entities/referee.tscn"

const A_GRANT_T: float = 0.30
const A_STOPPAGE_T: float = 2.80
const B_GRANT_T: float = 3.20
const B_FLIP_T: float = 3.45
const END_T: float = 4.60

const BALL_A_ORIGIN: Vector3 = Vector3(0.0, 1.2, -4.0)
const BALL_B_ORIGIN: Vector3 = Vector3(0.0, 1.2, -24.0)
const ATTACK_VEL: Vector3 = Vector3(0.0, 0.0, -12.0)
const RETREAT_VEL: Vector3 = Vector3(0.0, 0.0, 8.0)

@export var test_duration_sec: float = 5.2
@export var auto_quit: bool = true

@onready var _ball: SoccerBall = $Ball as SoccerBall

var _referee: RefereeAI = null
var _elapsed: float = 0.0
var _finished: bool = false

var _config_gate_ok: bool = false
var _adv_started_count: int = 0
var _adv_completed_count: int = 0
var _adv_recalled_count: int = 0
var _card_events: Array[String] = []
var _foul_called_count: int = 0
var _foul_called_during_a_window: bool = false
var _a_active_after_grant: bool = false
var _yellow_before_stoppage: int = -1
var _yellow_after_stoppage: int = -1
var _fouls_after_stoppage: int = -1
var _deferred_card_issued: bool = false
var _b_grant_started: bool = false
var _b_recall_time: float = -1.0


func _ready() -> void:
	if _ball == null:
		push_error("[QA Sprint 14R] Missing SoccerBall child.")
		_fail_quit()
		return

	var ref_packed: PackedScene = load(REFEREE_SCENE_PATH) as PackedScene
	if ref_packed == null:
		push_error("[QA Sprint 14R] Referee scene missing.")
		_fail_quit()
		return
	_referee = ref_packed.instantiate() as RefereeAI
	add_child(_referee)

	var empty_ai: Array[FieldPlayerAI] = []
	_referee.set_references(_ball, null, empty_ai, null)

	var ai_cfg: AIConfig = load(AI_CONFIG_PATH) as AIConfig
	if ai_cfg == null:
		push_error("[QA Sprint 14R] AIConfig resource missing.")
		_fail_quit()
		return
	_referee.apply_ai_config(ai_cfg)
	_config_gate_ok = (
		is_equal_approx(_referee.advantage_duration_sec, 2.2)
		and is_equal_approx(_referee.advantage_momentum_min_mps, 4.5)
		and is_equal_approx(_referee.advantage_recall_backstep_m, 1.0)
	)

	_referee.reset_to_position(Vector3(6.5, 0.0, -2.0), Vector3(-0.4, 0.0, -0.9))
	_referee.resume_open_play()

	_referee.advantage_started.connect(_on_advantage_started)
	_referee.advantage_completed.connect(_on_advantage_completed)
	_referee.advantage_recalled.connect(_on_advantage_recalled)
	_referee.card_issued.connect(_on_card_issued)
	_referee.foul_called.connect(_on_foul_called)

	print("[QA Sprint 14R] === START: Phase 4 Referee Momentum Advantage Rule Test ===")
	print("[QA Sprint 14R] ConfigGate(duration=%.2f momentum=%.1f backstep=%.2f)=%s" % [
		_referee.advantage_duration_sec,
		_referee.advantage_momentum_min_mps,
		_referee.advantage_recall_backstep_m,
		str(_config_gate_ok)
	])


func _fail_quit() -> void:
	if auto_quit:
		get_tree().quit(1)


func _on_advantage_started(team: String, _foul_pos: Vector3) -> void:
	_adv_started_count += 1
	print("[QA Sprint 14R] ADVANTAGE STARTED t=%.2fs | benefiting=%s | active=%s | fouls=%d | yellows=%d" % [
		_elapsed, team, str(_referee.is_advantage_active()),
		_referee.get_fouls_called_count(), _referee.get_yellow_cards_total()
	])


func _on_advantage_completed(team: String) -> void:
	_adv_completed_count += 1
	print("[QA Sprint 14R] ADVANTAGE COMPLETED t=%.2fs | benefiting=%s | yellows_still=%d (card deferred)" % [
		_elapsed, team, _referee.get_yellow_cards_total()
	])


func _on_advantage_recalled(team: String, foul_pos: Vector3) -> void:
	_adv_recalled_count += 1
	_b_recall_time = _elapsed
	print("[QA Sprint 14R] ADVANTAGE RECALLED t=%.2fs | benefiting=%s | back_to=(%.2f, %.2f)" % [
		_elapsed, team, foul_pos.x, foul_pos.z
	])


func _on_card_issued(card_type: String, offender_team: String, offender_number: int, _reason: String) -> void:
	_card_events.append("%s_%s_%d" % [card_type, offender_team, offender_number])
	if _card_events.size() == 1:
		_deferred_card_issued = true
	print("[QA Sprint 14R] CARD ISSUED t=%.2fs | %s %s#%d | total yellows=%d" % [
		_elapsed, card_type, offender_team, offender_number, _referee.get_yellow_cards_total()
	])


func _on_foul_called(
	_fouled_team: String,
	_foul_pos: Vector3,
	_is_penalty: bool,
	_card_type: String,
	_offender_team: String,
	_offender_number: int
) -> void:
	_foul_called_count += 1
	if _elapsed > A_GRANT_T and _elapsed < A_STOPPAGE_T:
		_foul_called_during_a_window = true
	print("[QA Sprint 14R] FOUL CALLED (free kick restored) t=%.2fs | offender=%s#%d" % [
		_elapsed, _offender_team, _offender_number
	])


func _physics_process(delta: float) -> void:
	if _finished or _referee == null or _ball == null:
		return
	_elapsed += delta

	# The test (parent) drives the ball BEFORE the child referee reads it each tick.
	if _elapsed < A_GRANT_T:
		_ball.global_position = BALL_A_ORIGIN
		_ball.linear_velocity = Vector3.ZERO
		_ball.angular_velocity = Vector3.ZERO
	elif _elapsed < A_STOPPAGE_T:
		# Scenario A: ball keeps racing toward the north goal (BLUE momentum alive).
		var t_a: float = _elapsed - A_GRANT_T
		_ball.global_position = BALL_A_ORIGIN + Vector3(0.0, 0.0, ATTACK_VEL.z * t_a)
		_ball.linear_velocity = ATTACK_VEL
		_ball.angular_velocity = Vector3.ZERO
		if _elapsed < A_STOPPAGE_T - 0.35:
			_yellow_before_stoppage = _referee.get_yellow_cards_total()
	else:
		# Scenario B: flip the ball back toward BLUE's own goal after the second grant.
		if _elapsed < B_FLIP_T:
			var t_b: float = _elapsed - B_GRANT_T
			_ball.global_position = BALL_B_ORIGIN + Vector3(0.0, 0.0, ATTACK_VEL.z * maxf(t_b, 0.0))
			_ball.linear_velocity = ATTACK_VEL
		else:
			var t_r: float = _elapsed - B_FLIP_T
			_ball.global_position = BALL_B_ORIGIN + Vector3(
				0.0, 0.0, ATTACK_VEL.z * (B_FLIP_T - B_GRANT_T) + RETREAT_VEL.z * t_r
			)
			_ball.linear_velocity = RETREAT_VEL
		_ball.angular_velocity = Vector3.ZERO

	# --- Scenario transitions ---
	if _is_at(A_GRANT_T) and _adv_started_count == 0:
		_commit_foul_scenario("RED", 4, _ball.global_position)
		_a_active_after_grant = _referee.is_advantage_active()
	if _is_at(A_STOPPAGE_T) and _yellow_after_stoppage < 0:
		_yellow_after_stoppage = _referee.get_yellow_cards_total()
		_fouls_after_stoppage = _referee.get_fouls_called_count()
		_referee.notify_stoppage_reached()
		print("[QA Sprint 14R] NATURAL STOPPAGE (goal) at t=%.2fs -> deferred card flushed | pre-stoppage yellows=%d fouls=%d" % [
			_elapsed, _yellow_after_stoppage, _fouls_after_stoppage
		])
	if _is_at(B_GRANT_T) and _adv_started_count == 1:
		_commit_foul_scenario("RED", 5, _ball.global_position)
		_b_grant_started = _referee.is_advantage_active()

	if _elapsed >= test_duration_sec:
		_finish_test()


## Fire a deterministic tackle foul with a forced yellow through the public referee API.
func _commit_foul_scenario(offender_team: String, offender_number: int, contact_pos: Vector3) -> void:
	var rec: Dictionary = _referee.evaluate_tackle_foul(
		offender_team,
		offender_number,
		self,
		"BLUE",
		null,
		false,
		Vector3(0.0, 0.0, -1.0),
		Vector3(0.0, 0.0, -1.0),
		Vector3(contact_pos.x, 0.0, contact_pos.z),
		true,
		true,
		"yellow"
	)
	print("[QA Sprint 14R] TACKLE FOUL SUBMITTED t=%.2fs | %s#%d on BLUE | foul=%s | card=%s | penalty=%s" % [
		_elapsed, offender_team, offender_number,
		str(rec.get("foul", false)), str(rec.get("card_type", "none")), str(rec.get("is_penalty", false))
	])


func _is_at(t_target: float) -> bool:
	return _elapsed >= t_target and _elapsed - t_target < 0.0333 * 1.5


func _finish_test() -> void:
	_finished = true
	var yellow_total: int = _referee.get_yellow_cards_total()
	var foul_total: int = _referee.get_fouls_called_count()
	var last_card: String = _referee.get_last_card_shown()

	var passed: bool = true
	if not _config_gate_ok:
		push_error("[QA Sprint 14R] FAIL: AIConfig advantage params did not round-trip.")
		passed = false
	if _adv_started_count < 1 or not _a_active_after_grant:
		push_error("[QA Sprint 14R] FAIL: Scenario A advantage not granted (started=%d active=%s)." % [
			_adv_started_count, str(_a_active_after_grant)
		])
		passed = false
	if _foul_called_during_a_window:
		push_error("[QA Sprint 14R] FAIL: Referee whistled during the A advantage window.")
		passed = false
	if _adv_completed_count < 1:
		push_error("[QA Sprint 14R] FAIL: Scenario A advantage never completed.")
		passed = false
	if _yellow_before_stoppage != 0:
		push_error("[QA Sprint 14R] FAIL: Card booked during live advantage (yellow=%d)." % _yellow_before_stoppage)
		passed = false
	if _yellow_after_stoppage != 0 or _fouls_after_stoppage != 0:
		push_error("[QA Sprint 14R] FAIL: Stoppage pre-state wrong (yellow=%d fouls=%d)." % [
			_yellow_after_stoppage, _fouls_after_stoppage
		])
		passed = false
	if not _deferred_card_issued or _card_events.is_empty() or not _card_events[0].begins_with("yellow_RED_4"):
		push_error("[QA Sprint 14R] FAIL: Deferred card not booked at stoppage (%s)." % str(_card_events))
		passed = false
	if _adv_started_count < 2 or not _b_grant_started:
		push_error("[QA Sprint 14R] FAIL: Scenario B advantage not granted (started=%d)." % _adv_started_count)
		passed = false
	if _adv_recalled_count < 1:
		push_error("[QA Sprint 14R] FAIL: Ball retreat did not recall the advantage.")
		passed = false
	if _b_recall_time >= 0.0 and _b_recall_time - B_FLIP_T > 0.35:
		push_error("[QA Sprint 14R] FAIL: Recall too slow (%.2fs after retreat)." % (_b_recall_time - B_FLIP_T))
		passed = false
	if _foul_called_count < 1:
		push_error("[QA Sprint 14R] FAIL: Recalled advantage never restored the free kick.")
		passed = false
	if yellow_total != 2 or foul_total != 2:
		push_error("[QA Sprint 14R] FAIL: Ledger wrong (yellows=%d expected 2 | fouls=%d expected 2)." % [
			yellow_total, foul_total
		])
		passed = false
	if last_card != "yellow":
		push_error("[QA Sprint 14R] FAIL: Last card shown is %s (expected yellow)." % last_card)
		passed = false
	if _referee.is_advantage_active():
		push_error("[QA Sprint 14R] FAIL: Advantage still active at test end.")
		passed = false

	print("[QA Sprint 14R] === SUMMARY ===")
	print("[QA Sprint 14R] Advantage: started=%d completed=%d recalled=%d | foul_called=%d | cards=%s" % [
		_adv_started_count, _adv_completed_count, _adv_recalled_count,
		_foul_called_count, str(_card_events)
	])
	print("[QA Sprint 14R] Ledger: yellows=%d fouls=%d last_card=%s | deferred flushed at stoppage=%s" % [
		yellow_total, foul_total, last_card, str(_deferred_card_issued)
	])
	if passed:
		print("[QA Sprint 14R] RESULT: PASS (momentum advantage granted/completed, deferred yellow booked at stoppage, retreat recall restored free kick, ledger correct).")
	else:
		print("[QA Sprint 14R] RESULT: FAIL.")

	if auto_quit:
		get_tree().quit(0 if passed else 1)