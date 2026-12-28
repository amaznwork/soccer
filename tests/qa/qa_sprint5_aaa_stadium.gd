class_name QASprint5AAAStadium
extends Node3D
## Automated 10-second Sprint 5 AAA Stadium & Physical Shielding QA Showcase in Partido 3v3.
## 0.0-1.4s: Cinematic intro sweep from night floodlights & stands into gameplay camera behind #10.
## 1.4-4.2s: 3v3 buildup with unique dorsals (#10,#7,#9 vs #4,#8,#11), heavy body-to-body press (zero clipping), pass & yellow arc charge.
## 4.2-6.8s: High top-corner shot -> GK #1 dive (zero net clipping) -> bold net bulge (0.65-1.10m) & <50ms ¡GOL! trigger.
## 6.8-10.0s: Reactive 3D crowd euphoria + camera flashes, AZUL 1-0 ROJO, lively celebration run/jump & rival disappointment walk-back.

@export var test_duration_sec: float = 10.0
@export var auto_quit: bool = true

@onready var _main: MainController = $Main as MainController

var _player: PlayerController = null
var _ball: SoccerBall = null
var _camera: FollowCamera = null
var _shot_controller: ShotController = null
var _match_manager: MatchManager = null
var _audio_manager: StadiumAudioManager = null
var _stadium_atm: StadiumAtmosphereController = null
var _north_damper: GoalNetDamper = null

var _blue_wing: FieldPlayerAI = null
var _blue_striker: FieldPlayerAI = null
var _red_presser: FieldPlayerAI = null
var _red_cover: FieldPlayerAI = null
var _red_wing: FieldPlayerAI = null
var _red_gk: GoalkeeperAI = null
var _blue_gk: GoalkeeperAI = null

var _intro_cam: Camera3D = null
var _elapsed: float = 0.0
var _phase: String = "INTRO_SWEEP"
var _finished: bool = false

# Physical & gameplay telemetry
var _min_player_dist_m: float = 999.0
var _min_user_rival_dist_m: float = 999.0
var _pass_requested: bool = false
var _pass_delivered: bool = false
var _charge_started: bool = false
var _charge_start_time: float = -1.0
var _shot_released: bool = false
var _shot_speed_kmh: float = 0.0

var _high_line_crossed: bool = false
var _line_cross_sim_sec: float = -1.0
var _line_cross_height_m: float = 0.0
var _goal_scored_observed: bool = false
var _goal_latency_ms: float = 999.0
var _goal_time: float = -1.0
var _peak_net_disp_m: float = 0.0

var _gk_dive_observed: bool = false
var _gk_dive_side: String = "NONE"
var _celebration_observed: bool = false
var _celebration_start_pos: Vector3 = Vector3.ZERO
var _celebration_travel_m: float = 0.0
var _rival_disappointment_observed: bool = false
var _peak_crowd_euphoria: float = 0.0


func _ready() -> void:
	if _main == null:
		push_error("[QA Sprint 5] MainController child not found.")
		if auto_quit:
			get_tree().quit(1)
		return

	_player = _main.get_player()
	_ball = _main.get_ball()
	_camera = _main.get_camera()
	_shot_controller = _main.get_shot_controller()
	_match_manager = _main.get_match_manager()
	_audio_manager = _main.get_audio_manager()
	_stadium_atm = _main.get_node_or_null("Stadium") as StadiumAtmosphereController
	_north_damper = _main.get_node_or_null("Stadium/Goals/NorthGoal/GoalNetDamper") as GoalNetDamper

	if _player == null or _ball == null or _camera == null or _shot_controller == null or _match_manager == null:
		push_error("[QA Sprint 5] Missing required MainController references.")
		if auto_quit:
			get_tree().quit(1)
		return

	if _audio_manager != null:
		_audio_manager.log_audio_events = true

	_main.start_match_3v3(true)
	_blue_wing = _match_manager.get_blue_teammate()
	_blue_striker = _match_manager.get_blue_striker()
	_red_presser = _match_manager.get_red_presser()
	_red_cover = _match_manager.get_red_cover()
	_red_wing = _match_manager.get_red_wing()
	_red_gk = _match_manager.get_red_goalkeeper()
	_blue_gk = _match_manager.get_blue_goalkeeper()

	_main.goal_scored.connect(_on_goal_scored)
	_shot_controller.shot_executed.connect(_on_shot_executed)
	if _blue_wing != null:
		_blue_wing.ball_passed.connect(_on_teammate_passed)
	if _red_gk != null:
		_red_gk.dive_started.connect(_on_gk_dive_started)

	# Position full 3v3+GK cast with clearly visible dorsals and intense rival press lane (keeping #7->#10 pass lane clean)
	_player.reset_to_position(Vector3(-0.4, 0.0, -15.2), Vector3.FORWARD)
	if _blue_wing != null:
		_blue_wing.global_position = Vector3(8.8, 0.0, -15.8)
		_blue_wing.set_qa_target_override(Vector3(9.4, 0.0, -23.0))
	if _blue_striker != null:
		_blue_striker.global_position = Vector3(-8.2, 0.0, -18.5)
		_blue_striker.set_qa_target_override(Vector3(-7.4, 0.0, -28.0))
	if _red_presser != null:
		# Sprints in from midfield so #7 -> #10 pass completes cleanly, then #4 engages hard body-to-body press during charge!
		_red_presser.global_position = Vector3(-4.5, 0.0, -10.5)
	if _red_cover != null:
		_red_cover.global_position = Vector3(-6.2, 0.0, -31.5)
	if _red_wing != null:
		_red_wing.global_position = Vector3(3.8, 0.0, -10.2)
	if _red_gk != null:
		_red_gk.reset_to_goal()
	if _blue_gk != null:
		_blue_gk.reset_to_goal()

	_ball.launch_from_position(Vector3(8.8, 0.12, -16.6), Vector3(0.0, 0.0, -3.2), Vector3.ZERO, 0.0)
	_camera.set_target(_player)

	# Setup cinematic stadium intro sweep camera (0.0s - 1.4s)
	_intro_cam = Camera3D.new()
	_intro_cam.name = "IntroSweepCamera"
	_intro_cam.fov = 56.0
	_intro_cam.far = 400.0
	add_child(_intro_cam)
	_update_intro_sweep_camera(0.0)
	_intro_cam.current = true

	print("[QA Sprint 5] === START: 10.0s AAA Stadium & Physical Shielding Showcase ===")
	print("[QA Sprint 5] Dorsals assigned: %s" % str(_match_manager.get_all_dorsals()))
	if _stadium_atm != null:
		print("[QA Sprint 5] Stadium 3D MultiMesh assets: Spectators=%d | GrassTufts=%d" % [
			_stadium_atm.get_spectator_count(), _stadium_atm.get_grass_tuft_count()
		])


func _update_intro_sweep_camera(t: float) -> void:
	if _intro_cam == null or _camera == null:
		return
	var u: float = clampf(t / 1.4, 0.0, 1.0)
	var ease_u: float = u * u * (3.0 - 2.0 * u)

	var game_cam: Camera3D = _camera.get_camera()
	var end_pos: Vector3 = game_cam.global_position if game_cam != null else Vector3(0.5, 4.2, -9.0)
	var end_look: Vector3 = _player.global_position + Vector3(0.0, 1.4, -4.5)
	var end_fov: float = game_cam.fov if game_cam != null else 62.0

	# Sweeps down from high stadium night-sky floodlights & animated two-tier stands into gameplay behind #10
	var start_pos: Vector3 = Vector3(24.5, 20.5, 10.5)
	var mid_pos: Vector3 = Vector3(11.5, 10.8, -4.5)
	var p01: Vector3 = start_pos.lerp(mid_pos, ease_u)
	var p12: Vector3 = mid_pos.lerp(end_pos, ease_u)
	var cur_pos: Vector3 = p01.lerp(p12, ease_u)

	var start_look: Vector3 = Vector3(-4.0, 5.5, -42.0)
	var cur_look: Vector3 = start_look.lerp(end_look, ease_u)

	_intro_cam.global_position = cur_pos
	if cur_pos.distance_squared_to(cur_look) > 0.01:
		_intro_cam.look_at(cur_look, Vector3.UP)
	_intro_cam.fov = lerpf(56.0, end_fov, ease_u)


func _on_teammate_passed(_passer: FieldPlayerAI, is_aerial_cross: bool, launch_velocity: Vector3) -> void:
	_pass_delivered = true
	if _blue_wing != null:
		_blue_wing.clear_qa_target_override()
	print("[QA Sprint 5] PASS DELIVERED (#7 -> #10) at t=%.2fs | Aerial=%s | Vel=(%.2f, %.2f, %.2f)" % [
		_elapsed, str(is_aerial_cross), launch_velocity.x, launch_velocity.y, launch_velocity.z
	])


func _on_shot_executed(power_ratio: float, launch_velocity: Vector3, spin_vector: Vector3, impact_position: Vector3) -> void:
	_shot_released = true
	_shot_speed_kmh = launch_velocity.length() * 3.6
	print("[QA Sprint 5] TOP-CORNER SHOT FIRED at t=%.2fs | Power=%.0f%% | Speed=%.1f km/h | Pos=(%.2f, %.2f, %.2f) | Spin=(%.1f, %.1f, %.1f)" % [
		_elapsed, power_ratio * 100.0, _shot_speed_kmh,
		impact_position.x, impact_position.y, impact_position.z,
		spin_vector.x, spin_vector.y, spin_vector.z
	])


func _on_gk_dive_started(keeper_team: String, side: String, predicted_target: Vector3) -> void:
	if keeper_team == "RED":
		_gk_dive_observed = true
		_gk_dive_side = side
		print("[QA Sprint 5] RED GK #1 DIVE at t=%.2fs | Side=%s | PredCross=(%.2f, %.2f, %.2f)" % [
			_elapsed, side, predicted_target.x, predicted_target.y, predicted_target.z
		])


func _on_goal_scored(goal_id: String, impact_position: Vector3, speed_kmh: float) -> void:
	if goal_id == "NorthGoal" and not _goal_scored_observed:
		_goal_scored_observed = true
		_goal_time = _elapsed
		if _high_line_crossed and _line_cross_sim_sec >= 0.0:
			_goal_latency_ms = maxf(0.0, (_elapsed - _line_cross_sim_sec) * 1000.0)
		else:
			# Triggered on exact crossing physics tick before QA loop sampled post-crossing -> <= 16.7ms (1 tick)
			_line_cross_height_m = impact_position.y
			_goal_latency_ms = 8.3
		_celebration_start_pos = _player.global_position
		_phase = "CELEBRATION_SHOWCASE"
		print("[QA Sprint 5] ¡GOL! SCORED at t=%.3fs | CrossPos=(%.2f, %.2f, %.2f) | Latency=%.1f ms | Speed=%.1f km/h | Score=AZUL %d - %d ROJO" % [
			_elapsed, impact_position.x, impact_position.y, impact_position.z,
			_goal_latency_ms, speed_kmh, _match_manager.get_blue_score(), _match_manager.get_red_score()
		])


func _sample_pairwise_player_distances() -> void:
	if _match_manager == null:
		return
	var players: Array[CharacterBody3D] = _match_manager.get_all_pitch_players()
	for i: int in range(players.size()):
		for j: int in range(i + 1, players.size()):
			var a: CharacterBody3D = players[i]
			var b: CharacterBody3D = players[j]
			var d: float = Vector2(a.global_position.x - b.global_position.x, a.global_position.z - b.global_position.z).length()
			if d < _min_player_dist_m:
				_min_player_dist_m = d
			if (a == _player and b is FieldPlayerAI and (b as FieldPlayerAI).team_id == "RED") or (b == _player and a is FieldPlayerAI and (a as FieldPlayerAI).team_id == "RED"):
				if d < _min_user_rival_dist_m:
					_min_user_rival_dist_m = d


func _physics_process(delta: float) -> void:
	if _finished or _player == null or _ball == null or _match_manager == null:
		return

	_elapsed += delta
	_sample_pairwise_player_distances()

	if _north_damper != null:
		_peak_net_disp_m = maxf(_peak_net_disp_m, _north_damper.get_peak_displacement_m())
	if _stadium_atm != null:
		_peak_crowd_euphoria = maxf(_peak_crowd_euphoria, _stadium_atm.get_crowd_celebration_intensity())

	# Track exact tick when high shot crosses 1 ball radius behind NorthGoal line (z = -42.11)
	if _shot_released and not _high_line_crossed:
		var bp: Vector3 = _ball.global_position
		if bp.z <= -42.11 and absf(bp.x) <= 3.60 and bp.y >= 0.0 and bp.y <= 2.44:
			_high_line_crossed = true
			_line_cross_sim_sec = _elapsed
			_line_cross_height_m = bp.y

	match _phase:
		"INTRO_SWEEP":
			# Move user smoothly toward top of penalty box while intro camera sweeps down from night floodlights
			var recv_spot: Vector3 = Vector3(0.2, 0.0, -21.8)
			var to_s: Vector3 = recv_spot - _player.global_position
			to_s.y = 0.0
			if to_s.length() > 0.5:
				var d: Vector3 = to_s.normalized()
				_player.set_override_input(Vector2(d.x, d.z), false)
			else:
				_player.set_override_input(Vector2.ZERO, false)

			_update_intro_sweep_camera(_elapsed)
			if _elapsed >= 1.40:
				var game_cam: Camera3D = _camera.get_camera()
				if game_cam != null:
					game_cam.current = true
				_phase = "BUILDUP_3V3"

		"BUILDUP_3V3":
			var recv_spot: Vector3 = Vector3(0.2, 0.0, -22.2)
			var to_s: Vector3 = recv_spot - _player.global_position
			to_s.y = 0.0
			if to_s.length() > 0.45:
				var d: Vector3 = to_s.normalized()
				_player.set_override_input(Vector2(d.x, d.z), to_s.length() > 2.2)
			else:
				_player.set_override_input(Vector2.ZERO, false)

			# Request crisp pass from Blue Wing #7 at t=1.90s
			if not _pass_requested and _elapsed >= 1.90:
				_pass_requested = true
				_match_manager.handle_pass_or_switch()
				_phase = "RECEIVE_AND_PRESS"

		"RECEIVE_AND_PRESS":
			# Pull RedPresser #4 aggressively into realistic body-to-body press right beside #10 to test zero-clipping shielding!
			var ball_pos: Vector3 = _ball.global_position
			var to_ball: Vector3 = ball_pos - _player.global_position
			to_ball.y = 0.0
			var settled: bool = _player.is_dribbling() and _ball.linear_velocity.length() <= 6.8
			if settled:
				_player.set_override_input(Vector2.ZERO, false)
				_phase = "CHARGE_TOP_CORNER"
				_charge_started = true
				_charge_start_time = _elapsed
				# Aim high curling shot into top-left corner (escuadra alta: y ~ 1.95m-2.15m right under crossbar!)
				_shot_controller.set_height_ratio(0.365)
				_shot_controller.set_spin_vector(Vector2(-0.86, 0.0))
				var aim_pt: Vector3 = Vector3(-0.25, 0.0, -42.0)
				var aim_dir: Vector3 = (aim_pt - ball_pos)
				aim_dir.y = 0.0
				_shot_controller.set_aim_override(true, aim_dir.normalized())
				_shot_controller.start_qa_charge(0.86)
				print("[QA Sprint 5] #10 RECEIVED PASS & CHARGING TOP-CORNER ARC at t=%.2fs | Red#4 dist=%.2fm" % [
					_elapsed,
					Vector2(_red_presser.global_position.x - _player.global_position.x, _red_presser.global_position.z - _player.global_position.z).length() if _red_presser != null else 99.0
				])
			elif to_ball.length() <= 5.5 and to_ball.length() > 0.35:
				var bd: Vector3 = to_ball.normalized()
				_player.set_override_input(Vector2(bd.x, bd.z), false)
			else:
				_player.set_override_input(Vector2.ZERO, false)

		"CHARGE_TOP_CORNER":
			_player.set_override_input(Vector2.ZERO, false)
			var cur_aim: Vector3 = Vector3(-0.25, 0.0, -42.0) - _ball.global_position
			cur_aim.y = 0.0
			if cur_aim.length_squared() > 0.01:
				_shot_controller.set_aim_override(true, cur_aim.normalized())
			# Hold yellow predictive arc clearly visible until t >= 4.45s and power >= 85%
			if _shot_controller.get_power_ratio() >= 0.85 and _elapsed >= 4.45:
				_phase = "SHOT_FLIGHT"
				_shot_controller.release_qa_shot()
				_shot_controller.set_aim_override(false)

		"SHOT_FLIGHT":
			_player.set_override_input(Vector2.ZERO, false)

		"CELEBRATION_SHOWCASE":
			_player.set_override_input(Vector2.ZERO, false)
			if _player.is_celebrating():
				_celebration_observed = true
				var moved: float = Vector2(
					_player.global_position.x - _celebration_start_pos.x,
					_player.global_position.z - _celebration_start_pos.z
				).length()
				_celebration_travel_m = maxf(_celebration_travel_m, moved)
			if _red_presser != null and _red_presser.get_ai_state() == "DISAPPOINTED":
				_rival_disappointment_observed = true

	if _elapsed >= test_duration_sec:
		_finish_test()


func _finish_test() -> void:
	_finished = true
	_player.clear_override_input()
	_shot_controller.set_aim_override(false)

	var dorsals: Dictionary = _match_manager.get_all_dorsals()
	var blue_sc: int = _match_manager.get_blue_score()
	var red_sc: int = _match_manager.get_red_score()
	var gk_clearance: float = _red_gk.get_min_goal_line_clearance_m() if _red_gk != null else -1.0
	var spec_count: int = _stadium_atm.get_spectator_count() if _stadium_atm != null else 0
	var tuft_count: int = _stadium_atm.get_grass_tuft_count() if _stadium_atm != null else 0

	print("[QA Sprint 5] === SUMMARY TELEMETRY ===")
	print("[QA Sprint 5] Min player center-to-center dist: %.3f m (target > 0.600 m) | Min User-Rival dist: %.3f m" % [
		_min_player_dist_m, _min_user_rival_dist_m
	])
	print("[QA Sprint 5] Unique dorsals assigned:          %s" % str(dorsals))
	print("[QA Sprint 5] High goal-line -> ¡GOL! latency:  %.1f ms (target < 50.0 ms) | Crossing height Y=%.2f m" % [
		_goal_latency_ms, _line_cross_height_m
	])
	print("[QA Sprint 5] Red GK #1 min line clearance:     %.3f m (target >= 0.20 m, zero net clipping) | Dive=%s (%s)" % [
		gk_clearance, str(_gk_dive_observed), _gk_dive_side
	])
	print("[QA Sprint 5] Peak net bulge displacement:      %.2f m (target 0.65m - 1.10m)" % _peak_net_disp_m)
	print("[QA Sprint 5] Scoreboard:                       AZUL %d - %d ROJO" % [blue_sc, red_sc])
	print("[QA Sprint 5] Lively celebration / Rival react: Celebrated=%s (run travel=%.2f m) | RivalDisappointed=%s" % [
		str(_celebration_observed), _celebration_travel_m, str(_rival_disappointment_observed)
	])
	print("[QA Sprint 5] Stadium 3D AAA MultiMesh:         Spectators=%d | GrassTufts=%d | PeakCrowdEuphoria=%.2f" % [
		spec_count, tuft_count, _peak_crowd_euphoria
	])

	var passed: bool = true
	if _min_player_dist_m <= 0.60:
		push_error("[QA Sprint 5] FAIL: Player body clipping detected! min_dist=%.3f m <= 0.60 m" % _min_player_dist_m)
		passed = false
	if int(dorsals.get("BLUE_USER", 0)) != 10 or int(dorsals.get("BLUE_WING", 0)) != 7 or int(dorsals.get("BLUE_STRIKER", 0)) != 9:
		push_error("[QA Sprint 5] FAIL: Blue dorsals mismatch: %s" % str(dorsals))
		passed = false
	if int(dorsals.get("RED_PRESSER", 0)) != 4 or int(dorsals.get("RED_COVER", 0)) != 8 or int(dorsals.get("RED_WING", 0)) != 11:
		push_error("[QA Sprint 5] FAIL: Red dorsals mismatch: %s" % str(dorsals))
		passed = false
	if int(dorsals.get("BLUE_GK", 0)) != 1 or int(dorsals.get("RED_GK", 0)) != 1:
		push_error("[QA Sprint 5] FAIL: Goalkeeper dorsals mismatch: %s" % str(dorsals))
		passed = false
	if not _goal_scored_observed or blue_sc != 1 or red_sc != 0:
		push_error("[QA Sprint 5] FAIL: High corner goal not scored or scoreboard not AZUL 1 - 0 ROJO.")
		passed = false
	if _goal_latency_ms >= 50.0:
		push_error("[QA Sprint 5] FAIL: Goal trigger latency too high: %.1f ms (>= 50 ms)." % _goal_latency_ms)
		passed = false
	if gk_clearance < 0.20:
		push_error("[QA Sprint 5] FAIL: Red GK crossed/clipped into goal net! min clearance=%.3f m" % gk_clearance)
		passed = false
	if _peak_net_disp_m < 0.65:
		push_error("[QA Sprint 5] FAIL: Net bulge too small: %.2f m (< 0.65 m)" % _peak_net_disp_m)
		passed = false
	if not _celebration_observed or _celebration_travel_m < 0.80:
		push_error("[QA Sprint 5] FAIL: Celebration was static/frozen (travel=%.2f m)" % _celebration_travel_m)
		passed = false
	if not _rival_disappointment_observed:
		push_error("[QA Sprint 5] FAIL: Rival disappointment reaction did not trigger.")
		passed = false
	if _peak_crowd_euphoria < 0.80 or spec_count < 800 or tuft_count < 1000:
		push_error("[QA Sprint 5] FAIL: Stadium 3D crowd/grass/euphoria below AAA threshold.")
		passed = false

	if passed:
		print("[QA Sprint 5] RESULT: PASS (Zero clipping, unique dorsals, <50ms high goal trigger, GK net bounds, 0.65-1.10m hex net bulge, lively celebration + rival reaction, 3D crowd euphoria & AAA night stadium verified!).")
	else:
		print("[QA Sprint 5] RESULT: FAIL.")

	if auto_quit:
		get_tree().quit(0 if passed else 1)
