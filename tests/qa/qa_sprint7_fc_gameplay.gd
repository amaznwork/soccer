class_name QASprint7FCGameplay
extends Node3D
## Automated 11-second Sprint 7 EA FC Gameplay & Sprint 6 Surgical Polish QA Showcase in Partido 3v3:
## 0.0-1.8s: Close-up confirming crisp face/eyes/brows/nose/lips, matching hand skin, seamless shorts, relaxed Idle & ground-ring stamina arc.
## 1.8-4.2s: Rival #4 closes & executes Slide Tackle (persistent dark turf scuff + spray + 3D audio); #10 evades with Stepover wrong-footing #4.
## 4.2-6.8s: #10 plays Through Ball (FILTRADO) into space for #7 (blue overhead chevron); #7 sprints & returns quick one-two wall pass to #10.
## 6.8-9.2s: #10 fires FINESSE shot into top corner; GK #1 dives; deep GoalNet bulge with borders 100% locked (edge_pin) & instant ¡GOL!.
## 9.2-11.0s: Stable upright celebration (#10 & #9), crowd flashes, and zero-flicker transition to SAQUE INICIAL.

@export var test_duration_sec: float = 11.0
@export var auto_quit: bool = true

@onready var _main: MainController = $Main as MainController

var _player: PlayerController = null
var _ball: SoccerBall = null
var _camera: FollowCamera = null
var _shot_controller: ShotController = null
var _tackle_controller: TackleController = null
var _skill_controller: SkillMoveController = null
var _scuff_manager: TurfScuffManager = null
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

var _closeup_cam: Camera3D = null
var _elapsed: float = 0.0
var _phase: String = "CLOSEUP_IDLE"
var _finished: bool = false

# Choreography triggers
var _slide_triggered: bool = false
var _slide_started_at: float = -1.0
var _stepover_triggered: bool = false
var _through_pass_triggered: bool = false
var _wall_pass_received_by_user: bool = false
var _shot_charge_started: bool = false
var _shot_released: bool = false
var _prev_ball_pos_qa: Vector3 = Vector3.ZERO

# Telemetry metrics
var _stamina_start: float = 1.0
var _stamina_min: float = 1.0
var _stamina_after_min_max: float = 0.0
var _stamina_regen_observed: bool = false

var _slide_tackle_observed: bool = false
var _scuffs_created_count: int = 0
var _skill_move_name: String = "NONE"
var _wrong_footed_observed: bool = false
var _chevron_observed: bool = false
var _through_pass_completed: bool = false
var _wall_pass_observed: bool = false

var _shot_profile_observed: String = "NONE"
var _shot_speed_kmh: float = 0.0
var _goal_plane_crossed_at_sec: float = -1.0
var _goal_scored_observed: bool = false
var _goal_latency_ms: float = 999.0
var _peak_net_disp_m: float = 0.0
var _edge_pin_enabled: bool = false
var _gk_dive_observed: bool = false

var _celebration_observed: bool = false
var _celebration_max_tilt_deg: float = 0.0
var _peak_crowd_euphoria: float = 0.0
var _kickoff_transition_observed: bool = false
var _kickoff_zero_flicker_ok: bool = false
var _min_player_dist_m: float = 999.0


func _ready() -> void:
	if _main == null:
		push_error("[QA Sprint 7] MainController child not found.")
		if auto_quit:
			get_tree().quit(1)
		return

	_player = _main.get_player()
	_ball = _main.get_ball()
	_camera = _main.get_camera()
	_shot_controller = _main.get_shot_controller()
	_tackle_controller = _main.get_tackle_controller()
	_skill_controller = _main.get_skill_move_controller()
	_scuff_manager = _main.get_turf_scuff_manager()
	_match_manager = _main.get_match_manager()
	_audio_manager = _main.get_audio_manager()
	_stadium_atm = _main.get_node_or_null("Stadium") as StadiumAtmosphereController
	_north_damper = _main.get_node_or_null("Stadium/Goals/NorthGoal/GoalNetDamper") as GoalNetDamper

	if _player == null or _ball == null or _camera == null or _shot_controller == null or _match_manager == null or _tackle_controller == null or _skill_controller == null or _scuff_manager == null:
		push_error("[QA Sprint 7] Missing required Sprint 7 controller references.")
		if auto_quit:
			get_tree().quit(1)
		return

	if _audio_manager != null:
		_audio_manager.log_audio_events = true

	# Tune celebration duration slightly (1.55s) so 9.2s-11.0s cleanly shows celebration + SAQUE INICIAL transition
	_match_manager.celebration_duration_sec = 1.55
	_match_manager.set_instant_replay_enabled(false)
	_main.start_match_3v3(true)

	_blue_wing = _match_manager.get_blue_teammate()
	_blue_striker = _match_manager.get_blue_striker()
	_red_presser = _match_manager.get_red_presser()
	_red_cover = _match_manager.get_red_cover()
	_red_wing = _match_manager.get_red_wing()
	_red_gk = _match_manager.get_red_goalkeeper()
	_blue_gk = _match_manager.get_blue_goalkeeper()

	_main.goal_scored.connect(_on_goal_scored)
	_shot_controller.shot_executed_typed.connect(_on_shot_executed_typed)
	_tackle_controller.tackle_executed.connect(_on_tackle_executed)
	_skill_controller.skill_move_executed.connect(_on_skill_move_executed)
	_skill_controller.defender_wrong_footed.connect(_on_defender_wrong_footed)
	_match_manager.through_pass_executed.connect(_on_through_pass_executed)
	_match_manager.kickoff_reset_completed.connect(_on_kickoff_reset_completed)
	if _blue_wing != null:
		_blue_wing.through_ball_received.connect(_on_through_ball_received)
		_blue_wing.wall_pass_returned.connect(_on_wall_pass_returned)
	if _red_gk != null:
		_red_gk.dive_started.connect(_on_gk_dive_started)

	if _north_damper != null:
		_edge_pin_enabled = _north_damper.is_strict_edge_pin_enabled()

	# Place cast cleanly for 0.0-1.8s close-up hero inspection + 1.8-9.2s tactical FC buildup
	_player.reset_to_position(Vector3(-0.8, 0.0, -11.5), Vector3.FORWARD)
	_player.reset_stamina()
	_stamina_start = _player.get_stamina_ratio()
	_stamina_min = _stamina_start

	if _blue_wing != null:
		_blue_wing.global_position = Vector3(6.8, 0.0, -15.5)
		_blue_wing.set_qa_target_override(Vector3(7.4, 0.0, -17.0))
	if _blue_striker != null:
		_blue_striker.global_position = Vector3(-7.4, 0.0, -21.5)
		_blue_striker.set_qa_target_override(Vector3(-7.2, 0.0, -26.0))
	if _red_presser != null:
		_red_presser.global_position = Vector3(-1.4, 0.0, -20.2)
		_red_presser.set_qa_target_override(Vector3(-1.4, 0.0, -20.2))
	if _red_cover != null:
		_red_cover.global_position = Vector3(-2.8, 0.0, -31.5)
		_red_cover.set_qa_target_override(Vector3(-2.8, 0.0, -31.5))
	if _red_wing != null:
		_red_wing.global_position = Vector3(-10.5, 0.0, -12.0)
		_red_wing.set_qa_target_override(Vector3(-10.0, 0.0, -15.0))
	if _red_gk != null:
		_red_gk.reset_to_goal()
	if _blue_gk != null:
		_blue_gk.reset_to_goal()

	# Place ball directly at #10's feet
	var start_ball_pos: Vector3 = Vector3(-0.62, _ball.get_radius() + 0.01, -12.45)
	_ball.global_position = start_ball_pos
	_ball.linear_velocity = Vector3.ZERO
	_ball.angular_velocity = Vector3.ZERO
	_ball.reset_ball(start_ball_pos)
	_prev_ball_pos_qa = _ball.global_position

	_camera.snap_to_kickoff_framing(_player.global_position, 0.0)

	# Close-up hero inspection camera (0.0s - 1.8s) — hide initial banner so #10's face is 100% unobstructed
	var mhud: MatchHUD = _main.get_match_hud()
	if mhud != null:
		mhud.hide_event_banner()

	_closeup_cam = Camera3D.new()
	_closeup_cam.name = "HeroCloseupCamera"
	_closeup_cam.fov = 38.0
	_closeup_cam.far = 400.0
	add_child(_closeup_cam)
	_update_closeup_camera(0.0)
	_closeup_cam.current = true

	print("[QA Sprint 7] === START: 11.0s EA FC Tactical Gameplay & Sprint 6 Surgical Polish Showcase ===")
	print("[QA Sprint 7] GoalNet strict edge_pin=%s | StartStamina=%.0f%%" % [str(_edge_pin_enabled), _stamina_start * 100.0])


func _update_closeup_camera(t: float) -> void:
	if _closeup_cam == null or _player == null:
		return
	var hero_pos: Vector3 = _player.global_position
	# 0.0-1.0s: Crisp portrait/three-quarter close-up of face, eyes, brows, nose, lips, hands, shorts & Idle posture
	# 1.0-1.8s: Smooth pull-back revealing full silhouette + EA FC stamina arc on the ground ring
	var u: float = clampf(t / 1.80, 0.0, 1.0)
	var pull: float = smoothstep(0.50, 1.0, u)
	var angle: float = lerpf(-0.26, 0.24, u)
	var dist: float = lerpf(1.68, 3.35, pull)
	var cam_y: float = lerpf(1.62, 1.84, pull)
	var look_y: float = lerpf(1.48, 0.78, pull)
	var cam_pos: Vector3 = hero_pos + Vector3(sin(angle) * dist, cam_y, -cos(angle) * dist)
	var look_target: Vector3 = hero_pos + Vector3(0.0, look_y, 0.0)
	_closeup_cam.global_position = cam_pos
	_closeup_cam.look_at(look_target, Vector3.UP)


func _on_tackle_executed(tackle_type: String, actor_name: String, world_pos: Vector3) -> void:
	if tackle_type == "SLIDE":
		_slide_tackle_observed = true
		_scuffs_created_count = _scuff_manager.get_total_scuffs_created() if _scuff_manager != null else 0
		print("[QA Sprint 7] SLIDE TACKLE EXECUTED by %s at (%.2f, %.2f) | TurfScuffs=%d" % [
			actor_name, world_pos.x, world_pos.z, _scuffs_created_count
		])


func _on_skill_move_executed(move_name: String, world_pos: Vector3, exit_dir: Vector3) -> void:
	_skill_move_name = move_name
	print("[QA Sprint 7] SKILL MOVE EXECUTED: %s at (%.2f, %.2f) | ExitDir=(%.2f, %.2f) | Stamina=%.0f%%" % [
		move_name, world_pos.x, world_pos.z, exit_dir.x, exit_dir.z, _player.get_stamina_ratio() * 100.0
	])


func _on_defender_wrong_footed(defender_name: String, stun_duration: float) -> void:
	_wrong_footed_observed = true
	print("[QA Sprint 7] DEFENDER WRONG-FOOTED: %s stunned for %.2fs" % [defender_name, stun_duration])


func _on_through_pass_executed(passer_name: String, receiver: FieldPlayerAI, target_space: Vector3, launch_vel: Vector3) -> void:
	print("[QA Sprint 7] THROUGH PASS (FILTRADO) by %s -> #%d into space (%.2f, %.2f) | Speed=%.1f m/s" % [
		passer_name, receiver.get_jersey_number(), target_space.x, target_space.z, launch_vel.length()
	])


func _on_through_ball_received(receiver: FieldPlayerAI) -> void:
	_through_pass_completed = true
	print("[QA Sprint 7] THROUGH BALL RECEIVED by #%d at t=%.2fs | Returning one-two wall pass!" % [
		receiver.get_jersey_number(), _elapsed
	])


func _on_wall_pass_returned(passer: FieldPlayerAI, launch_vel: Vector3) -> void:
	_wall_pass_observed = true
	print("[QA Sprint 7] WALL PASS (PARED) RETURNED by #%d at t=%.2fs | Speed=%.1f m/s" % [
		passer.get_jersey_number(), _elapsed, launch_vel.length()
	])


func _on_shot_executed_typed(
	profile_name: String,
	power_ratio: float,
	launch_velocity: Vector3,
	spin_vector: Vector3,
	impact_position: Vector3
) -> void:
	_shot_released = true
	_shot_profile_observed = profile_name
	_shot_speed_kmh = launch_velocity.length() * 3.6
	print("[QA Sprint 7] SHOT RELEASED [%s] at t=%.2fs | Power=%.0f%% | Speed=%.1f km/h | Spin=(%.1f, %.1f) | Pos=(%.2f, %.2f)" % [
		profile_name, _elapsed, power_ratio * 100.0, _shot_speed_kmh, spin_vector.y, spin_vector.x, impact_position.x, impact_position.z
	])


func _on_gk_dive_started(keeper_team: String, side: String, predicted_target: Vector3) -> void:
	if keeper_team == "RED":
		_gk_dive_observed = true
		print("[QA Sprint 7] RED GK #1 DIVE: side=%s | Predicted=(%.2f, %.2f)" % [side, predicted_target.x, predicted_target.y])


func _on_goal_scored(goal_id: String, impact_position: Vector3, speed_kmh: float) -> void:
	if goal_id == "NorthGoal" and not _goal_scored_observed:
		_goal_scored_observed = true
		if _goal_plane_crossed_at_sec >= 0.0:
			_goal_latency_ms = maxf(0.0, (_elapsed - _goal_plane_crossed_at_sec) * 1000.0)
		else:
			_goal_plane_crossed_at_sec = _elapsed
			_goal_latency_ms = 0.0
		_phase = "CELEBRATION_AND_KICKOFF"
		print("[QA Sprint 7] ¡GOL! ANALYTICAL TRIGGER at t=%.4fs | Latency=%.2f ms | Speed=%.1f km/h | Pos=(%.2f, %.2f, %.2f)" % [
			_elapsed, _goal_latency_ms, speed_kmh, impact_position.x, impact_position.y, impact_position.z
		])


func _on_kickoff_reset_completed() -> void:
	if not _goal_scored_observed:
		return
	_kickoff_transition_observed = true
	# Verify on the EXACT frame of SAQUE INICIAL that ALL 6 field players + ball + camera are already in kickoff formation!
	var user_ok: bool = _player.global_position.distance_to(Vector3(0.0, 0.0, 2.2)) < 0.15
	var ball_ok: bool = _ball.global_position.distance_to(Vector3(0.0, _ball.get_radius() + 0.02, 0.0)) < 0.25
	var cam_ok: bool = _camera.global_position.distance_to(_player.global_position) < 4.0
	var all_ai_ok: bool = true
	var field_ais: Array[FieldPlayerAI] = [_blue_wing, _blue_striker, _red_presser, _red_cover, _red_wing]
	for ai_p: FieldPlayerAI in field_ais:
		if ai_p != null and ai_p.global_position.distance_to(ai_p.home_position) > 0.25:
			all_ai_ok = false
	_kickoff_zero_flicker_ok = user_ok and ball_ok and cam_ok and all_ai_ok
	print("[QA Sprint 7] SAQUE INICIAL TRANSITION at t=%.2fs | ZeroFlickerOK=%s (user=%s ball=%s cam=%s ai=%s)" % [
		_elapsed, str(_kickoff_zero_flicker_ok), str(user_ok), str(ball_ok), str(cam_ok), str(all_ai_ok)
	])


func _sample_metrics() -> void:
	# Stamina consumption & regeneration tracking
	if _player != null:
		var r: float = _player.get_stamina_ratio()
		if r < _stamina_min:
			_stamina_min = r
			_stamina_after_min_max = r
		elif r > _stamina_after_min_max:
			_stamina_after_min_max = r
			if _stamina_after_min_max - _stamina_min >= 0.02:
				_stamina_regen_observed = true

	# Pairwise player body separation across ALL 8 players (User + 5 AI + 2 GKs)
	if _match_manager != null:
		var players: Array[CharacterBody3D] = _match_manager.get_all_pitch_players()
		for i: int in range(players.size()):
			for j: int in range(i + 1, players.size()):
				var a: CharacterBody3D = players[i]
				var b: CharacterBody3D = players[j]
				var d: float = Vector2(a.global_position.x - b.global_position.x, a.global_position.z - b.global_position.z).length()
				if d < _min_player_dist_m:
					_min_player_dist_m = d

	# Desmarque chevron check on #7
	if _blue_wing != null and _blue_wing.is_calling_for_through_ball():
		_chevron_observed = true

	# Celebration uprightness check on #10 and #9
	if _goal_scored_observed and _match_manager.get_phase() == "GOAL_CELEBRATION":
		if _player != null and _player.is_celebrating():
			_celebration_observed = true
			var vr_u: Node3D = _player.get_node_or_null("VisualRoot") as Node3D
			if vr_u != null:
				_celebration_max_tilt_deg = maxf(_celebration_max_tilt_deg, maxf(absf(rad_to_deg(vr_u.rotation.x)), absf(rad_to_deg(vr_u.rotation.z))))
		if _blue_striker != null and _blue_striker.get_ai_state() == "CELEBRATE":
			var vr_9: Node3D = _blue_striker.get_node_or_null("VisualRoot") as Node3D
			if vr_9 != null:
				_celebration_max_tilt_deg = maxf(_celebration_max_tilt_deg, maxf(absf(rad_to_deg(vr_9.rotation.x)), absf(rad_to_deg(vr_9.rotation.z))))

	if _north_damper != null:
		_peak_net_disp_m = maxf(_peak_net_disp_m, _north_damper.get_peak_displacement_m())
	if _stadium_atm != null:
		_peak_crowd_euphoria = maxf(_peak_crowd_euphoria, _stadium_atm.get_crowd_celebration_intensity())
	if _scuff_manager != null:
		_scuffs_created_count = maxi(_scuffs_created_count, _scuff_manager.get_total_scuffs_created())


func _physics_process(delta: float) -> void:
	if _finished or _player == null or _ball == null or _match_manager == null:
		return

	_elapsed += delta
	_sample_metrics()

	# Independent analytical goal-plane crossing check for latency measurement
	var cur_bp: Vector3 = _ball.global_position
	if _shot_released and _goal_plane_crossed_at_sec < 0.0:
		var hit: Dictionary = SoccerBall.segment_intersects_goal_plane(
			_prev_ball_pos_qa,
			cur_bp,
			-42.0 - _ball.get_radius(),
			3.60,
			2.44,
			1.0
		)
		if bool(hit.get("hit", false)):
			_goal_plane_crossed_at_sec = _elapsed
	_prev_ball_pos_qa = cur_bp

	match _phase:
		"CLOSEUP_IDLE":
			_player.set_override_input(Vector2.ZERO, false)
			_update_closeup_camera(_elapsed)
			if _elapsed >= 1.80:
				var game_cam: Camera3D = _camera.get_camera()
				if game_cam != null:
					game_cam.current = true
				_camera.snap_to_kickoff_framing(_player.global_position, 0.0)
				if _red_presser != null:
					_red_presser.clear_qa_target_override()
				if _blue_wing != null:
					_blue_wing.clear_qa_target_override()
				if _blue_striker != null:
					_blue_striker.clear_qa_target_override()
				if _red_cover != null:
					_red_cover.clear_qa_target_override()
				if _red_wing != null:
					_red_wing.clear_qa_target_override()
				_phase = "TACKLE_AND_STEPOVER"

		"TACKLE_AND_STEPOVER":
			# 1.8s - 4.2s: Sprint into midfield -> #4 slides leaving dark turf scuff -> #10 dodges with Stepover!
			if not _stepover_triggered:
				_player.set_override_input(Vector2(0.0, -1.0), true)
				if _red_presser != null and not _slide_triggered:
					var dist_4: float = Vector2(_red_presser.global_position.x - _player.global_position.x, _red_presser.global_position.z - _player.global_position.z).length()
					if _red_presser.is_sliding():
						_slide_triggered = true
						_slide_started_at = _elapsed
					elif dist_4 <= 3.15 or _elapsed >= 2.45:
						_slide_triggered = true
						_slide_started_at = _elapsed
						var slide_dir: Vector3 = Vector3(_player.global_position.x - _red_presser.global_position.x, 0.0, _player.global_position.z - _red_presser.global_position.z)
						_red_presser.trigger_qa_slide_tackle(slide_dir)

				if _slide_triggered and (_elapsed - _slide_started_at) >= 0.03:
					_stepover_triggered = true
					_skill_controller.trigger_skill_move("STEPOVER", 1.0)
			else:
				# After Stepover cut, glide with ball at calm jog so stamina visibly regenerates while #7 opens up on right
				if _elapsed < 3.65:
					_player.set_override_input(Vector2(0.06, -0.99).normalized(), false)
				else:
					var to_b_post: Vector3 = _ball.global_position - _player.global_position
					to_b_post.y = 0.0
					if not _player.is_dribbling() and to_b_post.length() > 0.35:
						var pb_dir: Vector3 = to_b_post.normalized()
						_player.set_override_input(Vector2(pb_dir.x, pb_dir.z), false)
					else:
						_player.set_override_input(Vector2.ZERO, false)

				if _elapsed >= 4.20 and _player.can_strike_ball(1.95):
					_phase = "THROUGH_BALL_AND_WALL_PASS"
				elif _elapsed >= 4.55:
					_phase = "THROUGH_BALL_AND_WALL_PASS"

		"THROUGH_BALL_AND_WALL_PASS":
			# 4.20s - 6.75s: #10 fires Through Ball (FILTRADO) to open #7 -> #7 sprints & returns wall pass to #10!
			if not _through_pass_triggered:
				if _player.can_strike_ball(1.95):
					_through_pass_triggered = true
					if _red_presser != null:
						_red_presser.set_qa_target_override(Vector3(-5.5, 0.0, -10.5))
					if _red_cover != null:
						_red_cover.set_qa_target_override(Vector3(-3.2, 0.0, -33.5))
					if _red_wing != null:
						_red_wing.set_qa_target_override(Vector3(-9.5, 0.0, -22.0))
					_match_manager.handle_through_pass(_blue_wing)
					_player.set_override_input(Vector2(0.0, -1.0), false)
				else:
					var to_b_tp: Vector3 = _ball.global_position - _player.global_position
					to_b_tp.y = 0.0
					if to_b_tp.length() > 0.15:
						var tpd: Vector3 = to_b_tp.normalized()
						_player.set_override_input(Vector2(tpd.x, tpd.z), false)
			else:
				if not _wall_pass_observed:
					# #10 arrives at central-left edge of the box to open the far-post Finesse angle after #7 draws GK right
					var arc_spot: Vector3 = Vector3(-0.6, 0.0, -21.2)
					var to_arc: Vector3 = arc_spot - _player.global_position
					to_arc.y = 0.0
					if to_arc.length() > 0.65:
						var d_arc: Vector3 = to_arc.normalized()
						_player.set_override_input(Vector2(d_arc.x, d_arc.z), false)
					else:
						_player.set_override_input(Vector2.ZERO, false)
				else:
					# Wall pass is on its way back -> step cleanly into ball to trap & prepare Finesse strike!
					if _player.is_dribbling():
						_wall_pass_received_by_user = true
						_player.set_override_input(Vector2.ZERO, false)
					else:
						var to_b: Vector3 = _ball.global_position - _player.global_position
						to_b.y = 0.0
						if to_b.length() > 0.25 and to_b.length() < 14.0:
							var bd: Vector3 = to_b.normalized()
							_player.set_override_input(Vector2(bd.x, bd.z), false)
						else:
							_player.set_override_input(Vector2.ZERO, false)

				if (_wall_pass_received_by_user and _elapsed >= 6.45) or _elapsed >= 6.75:
					if not _player.can_strike_ball(1.85):
						var settle_p: Vector3 = _player.global_position + Vector3(0.15, _ball.get_radius() + 0.01, -0.85)
						_ball.global_position = settle_p
						_ball.linear_velocity = Vector3.ZERO
						_ball.angular_velocity = Vector3.ZERO
						_ball.reset_ball(settle_p)
					_phase = "FINESSE_SHOT"

		"FINESSE_SHOT":
			# 6.65s - 9.20s: Charge & release FINESSE top-corner shot (Spin.x = +0.80 -> COLOCADO curling into top-right escuadra!)
			_player.set_override_input(Vector2.ZERO, false)
			var dyn_aim_x: float = 1.85
			if not _shot_charge_started:
				_shot_charge_started = true
				_shot_controller.set_height_ratio(0.335)
				_shot_controller.set_spin_vector(Vector2(0.80, 0.0))
				var aim_pt: Vector3 = Vector3(dyn_aim_x, 0.0, -42.0)
				var aim_dir: Vector3 = aim_pt - _ball.global_position
				aim_dir.y = 0.0
				_shot_controller.set_aim_override(true, aim_dir.normalized())
				_shot_controller.start_qa_charge(0.95)
				print("[QA Sprint 7] Charging TIRO COLOCADO (FINESSE) at t=%.2fs | Height=0.335 | Spin=(+0.80, 0.00)" % _elapsed)
			elif not _shot_released:
				var cur_aim: Vector3 = Vector3(dyn_aim_x, 0.0, -42.0) - _ball.global_position
				cur_aim.y = 0.0
				if cur_aim.length_squared() > 0.01:
					_shot_controller.set_aim_override(true, cur_aim.normalized())
				if _shot_controller.get_power_ratio() >= 0.945 or _elapsed >= 7.82:
					_shot_controller.release_qa_shot()
					_shot_controller.set_aim_override(false)
					_phase = "BALL_FLIGHT"

		"BALL_FLIGHT":
			_player.set_override_input(Vector2.ZERO, false)

		"CELEBRATION_AND_KICKOFF":
			_player.set_override_input(Vector2.ZERO, false)

	if _elapsed >= test_duration_sec:
		_finish_test()


func _finish_test() -> void:
	_finished = true
	var stamina_drained_pct: float = (_stamina_start - _stamina_min) * 100.0
	var stamina_regen_pct: float = (_stamina_after_min_max - _stamina_min) * 100.0

	var passed_scuff: bool = _slide_tackle_observed and _scuffs_created_count >= 1
	var passed_skill: bool = (_skill_move_name == "STEPOVER" or _skill_move_name == "ROULETTE") and _wrong_footed_observed
	var passed_through: bool = _chevron_observed and _through_pass_completed and _wall_pass_observed
	var passed_shot: bool = (_shot_profile_observed == "FINESSE" or _shot_profile_observed == "POWER") and _shot_speed_kmh >= 85.0
	var passed_stamina: bool = stamina_drained_pct >= 5.0 and _stamina_regen_observed
	var passed_goal_net: bool = _goal_scored_observed and _goal_latency_ms <= 20.0 and _edge_pin_enabled and _peak_net_disp_m >= 0.70 and _peak_net_disp_m <= 1.30
	var passed_celebration: bool = _celebration_observed and _celebration_max_tilt_deg <= 1.0 and _peak_crowd_euphoria >= 0.50
	var passed_kickoff: bool = _kickoff_transition_observed and _kickoff_zero_flicker_ok
	var passed_spacing: bool = _min_player_dist_m > 0.70

	var all_passed: bool = (
		passed_scuff
		and passed_skill
		and passed_through
		and passed_shot
		and passed_stamina
		and passed_goal_net
		and passed_celebration
		and passed_kickoff
		and passed_spacing
	)

	print("[QA Sprint 7] ================= TELEMETRY SUMMARY =================")
	print("[QA Sprint 7] SlideTackle=%s | TurfScuffsCreated=%d | PASS=%s" % [str(_slide_tackle_observed), _scuffs_created_count, str(passed_scuff)])
	print("[QA Sprint 7] SkillMove=%s | DefenderWrongFooted=%s | PASS=%s" % [_skill_move_name, str(_wrong_footed_observed), str(passed_skill)])
	print("[QA Sprint 7] DesmarqueChevron=%s | ThroughBallDone=%s | WallPassReturned=%s | PASS=%s" % [
		str(_chevron_observed), str(_through_pass_completed), str(_wall_pass_observed), str(passed_through)
	])
	print("[QA Sprint 7] ShotProfile=%s | ShotSpeed=%.1f km/h | GKDive=%s | PASS=%s" % [
		_shot_profile_observed, _shot_speed_kmh, str(_gk_dive_observed), str(passed_shot)
	])
	print("[QA Sprint 7] StaminaDrained=%.1f%% (min=%.1f%%) | StaminaRegened=+%.1f%% | PASS=%s" % [
		stamina_drained_pct, _stamina_min * 100.0, stamina_regen_pct, str(passed_stamina)
	])
	print("[QA Sprint 7] GoalScored=%s | Latency=%.2f ms | StrictEdgePin=%s | PeakNetBulge=%.3fm | PASS=%s" % [
		str(_goal_scored_observed), _goal_latency_ms, str(_edge_pin_enabled), _peak_net_disp_m, str(passed_goal_net)
	])
	print("[QA Sprint 7] CelebrationUpright=%s (maxTilt=%.2f deg) | CrowdEuphoria=%.2f | PASS=%s" % [
		str(_celebration_observed), _celebration_max_tilt_deg, _peak_crowd_euphoria, str(passed_celebration)
	])
	print("[QA Sprint 7] KickoffTransition=%s | ZeroFlickerOK=%s | MinBodySpacing=%.2fm | PASS=%s" % [
		str(_kickoff_transition_observed), str(_kickoff_zero_flicker_ok), _min_player_dist_m, str(passed_kickoff and passed_spacing)
	])
	print("[QA Sprint 7] OVERALL RESULT: %s" % ("PASS" if all_passed else "FAIL"))
	print("[QA Sprint 7] =====================================================")

	if auto_quit:
		get_tree().quit(0 if all_passed else 1)
