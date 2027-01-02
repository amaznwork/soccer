class_name MatchManager
extends Node
## 3v3 match lifecycle manager: Main Menu / Free Training / Match 3v3 (03:00 clock, unique dorsals #10/#7/#9/#1 vs #4/#8/#11/#1, through-ball & wall-pass coordination, pitch out-of-bounds quick restarts, zero-flicker kickoff transitions, and full-time stats).

signal mode_changed(mode_name: String)
signal score_changed(blue_score: int, red_score: int)
signal clock_updated(seconds_remaining: float)
signal match_event_banner(title: String, subtitle: String, accent_color: Color)
signal match_ended(blue_score: int, red_score: int, stats: Dictionary)
signal pass_context_changed(button_label: String)
signal kickoff_whistle()
signal goal_whistle(scoring_team: String)
signal fulltime_whistle()
signal user_pass_executed(launch_velocity: Vector3, impact_position: Vector3)
signal through_pass_executed(passer_name: String, receiver: FieldPlayerAI, target_space: Vector3, launch_velocity: Vector3)
signal restart_triggered(restart_type: String, team_id: String, restart_pos: Vector3)
signal kickoff_reset_completed()
signal ai_slide_tackle_requested(tackler: FieldPlayerAI, start_pos: Vector3, end_pos: Vector3, dir_xz: Vector3)
signal ai_tackle_intercept_reported(tackler: FieldPlayerAI, tackle_type: String, ball_pos: Vector3)
signal ai_tackle_fouled_opponent(tackler: FieldPlayerAI, victim: Node3D, hit_ball_first: bool, tackle_dir: Vector3, contact_pos: Vector3, is_slide: bool)
signal instant_replay_requested(goal_id: String, impact_pos: Vector3)
## Phase 6 (Sprint 17): fired once per goal right when GOAL_CELEBRATION starts,
## carrying the scoring team so the celebration broadcast camera can lock onto the celebrant.
signal celebration_started(scoring_team: String)
signal instant_replay_mode_changed(active: bool)

const AI_PLAYER_SCENE_PATH: String = "res://scenes/entities/ai_player.tscn"
const GOALKEEPER_SCENE_PATH: String = "res://scenes/entities/goalkeeper.tscn"
const REFEREE_SCENE_PATH: String = "res://scenes/entities/referee.tscn"
const DEFAULT_AI_CONFIG_PATH: String = "res://resources/tuning/default_ai_config.tres"

const PITCH_OUT_X: float = 27.35
const PITCH_OUT_Z: float = 42.35
const GOAL_MOUTH_HALF_X: float = 3.74
const GOAL_MOUTH_MAX_Y: float = 2.54

@export var ai_config: AIConfig
@export_range(30.0, 600.0, 10.0) var match_duration_sec: float = 180.0
@export_range(1.0, 4.0, 0.1) var celebration_duration_sec: float = 2.2
@export_range(0.6, 4.0, 0.05) var pre_replay_celebration_sec: float = 2.6
@export var instant_replay_enabled: bool = true
@export var celebration_camera_enabled: bool = true
@export var out_of_bounds_enabled: bool = true

var _mode: String = "FREE_TRAINING" # MENU | FREE_TRAINING | MATCH_3V3 | PENALTY_SHOOTOUT
var _phase: String = "IDLE" # IDLE | KICKOFF | PLAYING | FOUL_PAUSE | SET_PIECE | PENALTY | RESTART_PAUSE | GOAL_CELEBRATION | INSTANT_REPLAY | FULL_TIME
var _last_playable_mode: String = "MATCH_3V3"

var _world_root: Node3D = null
var _player: PlayerController = null
var _ball: SoccerBall = null
var _camera: FollowCamera = null
var _shot_controller: ShotController = null
var _aerial_controller: AerialController = null
var _set_piece_manager: SetPieceManager = null
var _penalty_controller: PenaltyController = null
var _audio_manager: StadiumAudioManager = null

var _roster_container: Node3D = null
var _blue_teammate: FieldPlayerAI = null
var _blue_striker: FieldPlayerAI = null
var _red_presser: FieldPlayerAI = null
var _red_cover: FieldPlayerAI = null
var _red_wing: FieldPlayerAI = null
var _blue_gk: GoalkeeperAI = null
var _red_gk: GoalkeeperAI = null
var _referee: RefereeAI = null
var _field_ai_list: Array[FieldPlayerAI] = []

var _blue_score: int = 0
var _red_score: int = 0
var _blue_shots: int = 0
var _red_shots: int = 0
var _blue_saves: int = 0
var _red_saves: int = 0
var _blue_passes: int = 0
var _red_passes: int = 0
var _blue_fouls: int = 0
var _red_fouls: int = 0
var _blue_yellows: int = 0
var _red_yellows: int = 0
var _blue_reds: int = 0
var _red_reds: int = 0
var _blue_possession_sec: float = 0.0
var _red_possession_sec: float = 0.0
var _through_passes_count: int = 0
var _restarts_count: int = 0
var _clock_remaining: float = 180.0
var _celebration_timer: float = 0.0
var _kickoff_pause_timer: float = 0.0
var _restart_pause_timer: float = 0.0
var _restart_grace_timer: float = 0.0
var _pending_set_piece_timer: float = 0.0
var _pending_set_piece_data: Dictionary = {}
var _last_touch_team: String = "BLUE"
var _last_touch_player_name: String = "BLUE_USER_10"
var _last_pass_label: String = "PASE / PEDIR"
var _last_goal_id: String = "NorthGoal"
var _last_goal_impact_pos: Vector3 = Vector3(0.0, 1.2, -42.0)
var _roster_spawned: bool = false


func _ready() -> void:
	if ai_config == null:
		ai_config = load(DEFAULT_AI_CONFIG_PATH) as AIConfig


func setup_references(
	world_root: Node3D,
	player: PlayerController,
	ball: SoccerBall,
	camera: FollowCamera,
	shot_ctrl: ShotController,
	aerial_ctrl: AerialController
) -> void:
	_world_root = world_root
	_player = player
	_ball = ball
	_camera = camera
	_shot_controller = shot_ctrl
	_aerial_controller = aerial_ctrl
	if _player != null:
		_player.set_jersey_number(10)
	_ensure_roster_spawned()


func set_set_piece_controllers(
	set_piece_mgr: SetPieceManager,
	penalty_ctrl: PenaltyController,
	audio_mgr: StadiumAudioManager
) -> void:
	_set_piece_manager = set_piece_mgr
	_penalty_controller = penalty_ctrl
	_audio_manager = audio_mgr
	if _referee != null and is_instance_valid(_referee):
		_referee.set_references(_ball, _player, _field_ai_list, _audio_manager)


func _ensure_roster_spawned() -> void:
	if _roster_spawned or _world_root == null:
		return
	_roster_spawned = true

	_roster_container = Node3D.new()
	_roster_container.name = "Match3v3Roster"
	_world_root.add_child(_roster_container)

	var ai_packed: PackedScene = load(AI_PLAYER_SCENE_PATH) as PackedScene
	var gk_packed: PackedScene = load(GOALKEEPER_SCENE_PATH) as PackedScene
	var ref_packed: PackedScene = load(REFEREE_SCENE_PATH) as PackedScene

	if ai_packed != null:
		_blue_teammate = ai_packed.instantiate() as FieldPlayerAI
		_blue_teammate.name = "BlueWingRight"
		_blue_teammate.config = ai_config
		_roster_container.add_child(_blue_teammate)

		_blue_striker = ai_packed.instantiate() as FieldPlayerAI
		_blue_striker.name = "BlueStriker"
		_blue_striker.config = ai_config
		_roster_container.add_child(_blue_striker)

		_red_presser = ai_packed.instantiate() as FieldPlayerAI
		_red_presser.name = "RedPresser"
		_red_presser.config = ai_config
		_roster_container.add_child(_red_presser)

		_red_cover = ai_packed.instantiate() as FieldPlayerAI
		_red_cover.name = "RedCover"
		_red_cover.config = ai_config
		_roster_container.add_child(_red_cover)

		_red_wing = ai_packed.instantiate() as FieldPlayerAI
		_red_wing.name = "RedWing"
		_red_wing.config = ai_config
		_roster_container.add_child(_red_wing)

		_field_ai_list = [_blue_teammate, _blue_striker, _red_presser, _red_cover, _red_wing]
		for ai_agent: FieldPlayerAI in _field_ai_list:
			ai_agent.set_references(_ball, _player, _field_ai_list)
			ai_agent.ball_shot.connect(_on_ai_ball_shot)
			ai_agent.ball_passed.connect(_on_ai_ball_passed)
			ai_agent.slide_tackle_started.connect(_on_ai_slide_tackle_started)
			ai_agent.tackle_intercepted_ball.connect(_on_ai_tackle_intercepted)
			ai_agent.tackle_fouled_opponent.connect(_on_ai_tackle_fouled_opponent)

		# Unique dorsals by role: Blue (10, 7, 9), Red (4, 8, 11)
		_blue_teammate.configure_agent("BLUE", "WING_RIGHT", Vector3(9.5, 0.0, 2.5), -1.0, 7)
		_blue_striker.configure_agent("BLUE", "STRIKER", Vector3(-9.0, 0.0, 1.5), -1.0, 9)
		_red_presser.configure_agent("RED", "PRESSER", Vector3(-2.5, 0.0, -7.5), 1.0, 4)
		_red_cover.configure_agent("RED", "COVER", Vector3(5.5, 0.0, -16.5), 1.0, 8)
		_red_wing.configure_agent("RED", "RED_WING", Vector3(-11.0, 0.0, -11.5), 1.0, 11)

	if gk_packed != null:
		_red_gk = gk_packed.instantiate() as GoalkeeperAI
		_red_gk.name = "RedGoalkeeper"
		_red_gk.config = ai_config
		_roster_container.add_child(_red_gk)
		_red_gk.set_ball(_ball)
		_red_gk.configure_keeper("RED", -42.0, 1.0, 1)
		_red_gk.shot_saved.connect(_on_goalkeeper_save)

		_blue_gk = gk_packed.instantiate() as GoalkeeperAI
		_blue_gk.name = "BlueGoalkeeper"
		_blue_gk.config = ai_config
		_roster_container.add_child(_blue_gk)
		_blue_gk.set_ball(_ball)
		_blue_gk.configure_keeper("BLUE", 42.0, -1.0, 1)
		_blue_gk.shot_saved.connect(_on_goalkeeper_save)

	if ref_packed != null:
		_referee = ref_packed.instantiate() as RefereeAI
		_referee.name = "MatchReferee"
		_roster_container.add_child(_referee)
		_referee.set_references(_ball, _player, _field_ai_list, _audio_manager)
		_referee.apply_ai_config(ai_config)

	_set_roster_active(false)


func _on_ai_ball_passed(passer: FieldPlayerAI, _is_aerial_cross: bool, _launch_velocity: Vector3) -> void:
	_last_touch_team = passer.team_id
	_last_touch_player_name = "%s_%d" % [passer.team_id, passer.get_jersey_number()]
	if _mode == "MATCH_3V3" and (_phase == "PLAYING" or _phase == "SET_PIECE"):
		if passer.team_id == "BLUE":
			_blue_passes += 1
		else:
			_red_passes += 1


func _on_ai_slide_tackle_started(tackler: FieldPlayerAI, start_pos: Vector3, end_pos: Vector3, dir_xz: Vector3) -> void:
	ai_slide_tackle_requested.emit(tackler, start_pos, end_pos, dir_xz)


func _on_ai_tackle_intercepted(tackler: FieldPlayerAI, tackle_type: String, ball_pos: Vector3) -> void:
	_last_touch_team = tackler.team_id
	_last_touch_player_name = "%s_%d" % [tackler.team_id, tackler.get_jersey_number()]
	ai_tackle_intercept_reported.emit(tackler, tackle_type, ball_pos)


func _on_ai_tackle_fouled_opponent(
	tackler: FieldPlayerAI,
	victim: Node3D,
	hit_ball_first: bool,
	tackle_dir: Vector3,
	contact_pos: Vector3,
	is_slide: bool
) -> void:
	ai_tackle_fouled_opponent.emit(tackler, victim, hit_ball_first, tackle_dir, contact_pos, is_slide)


func _set_roster_active(active: bool) -> void:
	for ai_agent: FieldPlayerAI in _field_ai_list:
		if is_instance_valid(ai_agent):
			ai_agent.set_active(active and not ai_agent.is_sent_off())
	if is_instance_valid(_red_gk):
		_red_gk.set_active(active)
	if is_instance_valid(_blue_gk):
		_blue_gk.set_active(active)
	if is_instance_valid(_referee):
		_referee.set_active(active)


func _set_roster_frozen(frozen: bool) -> void:
	for ai_agent: FieldPlayerAI in _field_ai_list:
		if is_instance_valid(ai_agent):
			ai_agent.set_match_frozen(frozen)
	if is_instance_valid(_referee):
		_referee.set_match_frozen(frozen)


func set_out_of_bounds_enabled(enabled: bool) -> void:
	out_of_bounds_enabled = enabled


func set_instant_replay_enabled(enabled: bool) -> void:
	instant_replay_enabled = enabled


func is_instant_replay_enabled() -> bool:
	return instant_replay_enabled


func notify_instant_replay_finished() -> void:
	if _phase != "INSTANT_REPLAY":
		return
	instant_replay_mode_changed.emit(false)
	_reset_after_goal()


func set_intro_hold(active: bool) -> void:
	if _mode != "MATCH_3V3":
		return
	if active:
		_phase = "KICKOFF"
		_kickoff_pause_timer = 10.0
		_set_roster_frozen(true)
		if _player != null:
			_player.set_controls_locked(true)
	else:
		_phase = "PLAYING"
		_kickoff_pause_timer = 0.0
		_set_roster_frozen(false)
		if _player != null:
			_player.set_controls_locked(false)


func enter_main_menu() -> void:
	_ensure_roster_spawned()
	if _set_piece_manager != null:
		_set_piece_manager.cancel_set_piece(true)
	if _penalty_controller != null and _penalty_controller.is_penalty_active():
		_penalty_controller.stop_penalty_mode()
	_pending_set_piece_timer = 0.0
	_pending_set_piece_data.clear()
	for ai_agent: FieldPlayerAI in _field_ai_list:
		if is_instance_valid(ai_agent):
			ai_agent.set_sent_off(false)
	_mode = "MENU"
	_phase = "IDLE"
	_set_roster_active(true)
	_set_roster_frozen(true)
	_place_kickoff_formation(false)
	if _player != null:
		_player.set_controls_locked(true)
		_player.set_selection_ring_visible(false)
	if _shot_controller != null:
		_shot_controller.cancel_charge()
	if _camera != null:
		_camera.set_menu_orbit_mode(true)
	mode_changed.emit(_mode)


func start_free_training() -> void:
	_ensure_roster_spawned()
	if _set_piece_manager != null:
		_set_piece_manager.cancel_set_piece(true)
	if _penalty_controller != null and _penalty_controller.is_penalty_active():
		_penalty_controller.stop_penalty_mode()
	_pending_set_piece_timer = 0.0
	_pending_set_piece_data.clear()
	_mode = "FREE_TRAINING"
	_phase = "IDLE"
	_set_roster_active(false)
	if _camera != null:
		_camera.set_menu_orbit_mode(false)
	if _player != null:
		_player.set_controls_locked(false)
		_player.set_selection_ring_visible(false)
		_player.reset_stamina()
	mode_changed.emit(_mode)


func start_penalty_shootout(seed_blue_results: Array[int] = [], seed_red_results: Array[int] = []) -> void:
	_ensure_roster_spawned()
	if _set_piece_manager != null:
		_set_piece_manager.cancel_set_piece(true)
	if _penalty_controller != null and _penalty_controller.is_penalty_active():
		_penalty_controller.stop_penalty_mode()
	_pending_set_piece_timer = 0.0
	_pending_set_piece_data.clear()
	for ai_agent: FieldPlayerAI in _field_ai_list:
		if is_instance_valid(ai_agent):
			ai_agent.set_sent_off(false)

	_mode = "PENALTY_SHOOTOUT"
	_last_playable_mode = "PENALTY_SHOOTOUT"
	_phase = "PENALTY"
	_set_roster_active(true)
	_set_roster_frozen(true)
	if _camera != null:
		_camera.set_menu_orbit_mode(false)
	if _shot_controller != null:
		_shot_controller.cancel_charge()
	if _player != null:
		_player.set_jersey_number(10)
		_player.reset_stamina()
		_player.set_controls_locked(true)
	if _referee != null and is_instance_valid(_referee):
		_referee.reset_for_match()

	mode_changed.emit(_mode)
	if _penalty_controller != null:
		_penalty_controller.start_shootout_mode(seed_blue_results, seed_red_results)


func start_match_3v3(skip_kickoff_freeze: bool = false) -> void:
	_ensure_roster_spawned()
	if _set_piece_manager != null:
		_set_piece_manager.cancel_set_piece(true)
	if _penalty_controller != null and _penalty_controller.is_penalty_active():
		_penalty_controller.stop_penalty_mode()
	_pending_set_piece_timer = 0.0
	_pending_set_piece_data.clear()
	for ai_agent: FieldPlayerAI in _field_ai_list:
		if is_instance_valid(ai_agent):
			ai_agent.set_sent_off(false)
			ai_agent.clear_set_piece_role()

	_mode = "MATCH_3V3"
	_last_playable_mode = "MATCH_3V3"
	_blue_score = 0
	_red_score = 0
	_blue_shots = 0
	_red_shots = 0
	_blue_saves = 0
	_red_saves = 0
	_blue_passes = 0
	_red_passes = 0
	_blue_fouls = 0
	_red_fouls = 0
	_blue_yellows = 0
	_red_yellows = 0
	_blue_reds = 0
	_red_reds = 0
	_blue_possession_sec = 0.0
	_red_possession_sec = 0.0
	_through_passes_count = 0
	_restarts_count = 0
	_clock_remaining = match_duration_sec
	_celebration_timer = 0.0
	_restart_grace_timer = 0.6
	_last_touch_team = "BLUE"
	_last_touch_player_name = "BLUE_USER_10"

	_set_roster_active(true)
	if _referee != null and is_instance_valid(_referee):
		_referee.reset_for_match()
	if _camera != null:
		_camera.set_menu_orbit_mode(false)

	# Teleport ALL 6 field players + 2 GKs + referee + ball + camera BEFORE showing SAQUE INICIAL
	_place_kickoff_formation(true)

	if _player != null:
		_player.set_jersey_number(10)
		_player.set_selection_ring_visible(true)
		_player.reset_stamina()
		_player.set_controls_locked(not skip_kickoff_freeze)
	if _shot_controller != null:
		_shot_controller.cancel_charge()

	if skip_kickoff_freeze:
		_phase = "PLAYING"
		_kickoff_pause_timer = 0.0
		_set_roster_frozen(false)
	else:
		_phase = "KICKOFF"
		_kickoff_pause_timer = 1.05
		_set_roster_frozen(true)

	mode_changed.emit(_mode)
	score_changed.emit(_blue_score, _red_score)
	clock_updated.emit(_clock_remaining)
	match_event_banner.emit("¡SAQUE INICIAL!", "PARTIDO 3v3", Color(1.0, 0.86, 0.22, 1.0))
	kickoff_whistle.emit()
	kickoff_reset_completed.emit()


func _place_kickoff_formation(snap_camera: bool = true) -> void:
	# Strictly teleport all active field players + 2 GKs + referee + ball immediately so zero empty-pitch flicker ever occurs
	var kickoff_player_pos: Vector3 = Vector3(0.0, 0.0, 2.2)
	if _player != null:
		_player.stop_celebration()
		_player.reset_to_position(kickoff_player_pos, Vector3.FORWARD)
	if _blue_teammate != null and not _blue_teammate.is_sent_off():
		_blue_teammate.home_position = Vector3(9.5, 0.0, 3.0)
		_blue_teammate.reset_to_home()
	if _blue_striker != null and not _blue_striker.is_sent_off():
		_blue_striker.home_position = Vector3(-9.0, 0.0, 2.6)
		_blue_striker.reset_to_home()
	if _red_presser != null and not _red_presser.is_sent_off():
		_red_presser.home_position = Vector3(-2.5, 0.0, -7.8)
		_red_presser.reset_to_home()
	if _red_cover != null and not _red_cover.is_sent_off():
		_red_cover.home_position = Vector3(5.2, 0.0, -17.5)
		_red_cover.reset_to_home()
	if _red_wing != null and not _red_wing.is_sent_off():
		_red_wing.home_position = Vector3(-11.0, 0.0, -12.0)
		_red_wing.reset_to_home()
	if _red_gk != null:
		_red_gk.reset_to_goal()
	if _blue_gk != null:
		_blue_gk.reset_to_goal()
	if _referee != null and is_instance_valid(_referee):
		_referee.resume_open_play()
		_referee.reset_to_position(Vector3(7.2, 0.0, 1.5), Vector3(-1.0, 0.0, -0.3))
	if _ball != null:
		var kickoff_ball_pos: Vector3 = Vector3(0.0, _ball.get_radius() + 0.02, 0.0)
		_ball.global_position = kickoff_ball_pos
		_ball.linear_velocity = Vector3.ZERO
		_ball.angular_velocity = Vector3.ZERO
		_ball.reset_ball(kickoff_ball_pos)
		_ball.force_update_transform()
	if snap_camera and _camera != null and _player != null:
		_camera.snap_to_kickoff_framing(kickoff_player_pos, 0.0)


func _physics_process(delta: float) -> void:
	if _mode != "MATCH_3V3":
		return

	if _restart_grace_timer > 0.0:
		_restart_grace_timer = maxf(0.0, _restart_grace_timer - delta)

	match _phase:
		"KICKOFF":
			_kickoff_pause_timer = maxf(0.0, _kickoff_pause_timer - delta)
			if _kickoff_pause_timer <= 0.0:
				_phase = "PLAYING"
				_set_roster_frozen(false)
				if _player != null:
					_player.set_controls_locked(false)

		"FOUL_PAUSE":
			# Match clock stays paused while referee displays card before staging Free Kick / Penalty
			_pending_set_piece_timer = maxf(0.0, _pending_set_piece_timer - delta)
			if _pending_set_piece_timer <= 0.0:
				_dispatch_pending_foul_restart()

		"SET_PIECE":
			# Match clock paused while aiming free kick / corner / goal kick
			pass

		"PENALTY":
			# Match clock paused during in-match penalty kick
			pass

		"RESTART_PAUSE":
			_restart_pause_timer = maxf(0.0, _restart_pause_timer - delta)
			if _restart_pause_timer <= 0.0:
				_phase = "PLAYING"
				_set_roster_frozen(false)
				if _player != null:
					_player.set_controls_locked(false)

		"PLAYING":
			_clock_remaining = maxf(0.0, _clock_remaining - delta)
			clock_updated.emit(_clock_remaining)
			_track_last_touch()
			if _last_touch_team == "BLUE":
				_blue_possession_sec += delta
			else:
				_red_possession_sec += delta
			_update_pass_button_context()
			if out_of_bounds_enabled and _restart_grace_timer <= 0.0:
				_check_pitch_boundaries()
			if _clock_remaining <= 0.0:
				_finish_match()

		"GOAL_CELEBRATION":
			_celebration_timer = maxf(0.0, _celebration_timer - delta)
			if _celebration_timer <= 0.0:
				if instant_replay_enabled:
					_phase = "INSTANT_REPLAY"
					instant_replay_mode_changed.emit(true)
					instant_replay_requested.emit(_last_goal_id, _last_goal_impact_pos)
				else:
					_reset_after_goal()

		"INSTANT_REPLAY":
			pass


func on_foul_called(
	fouled_team: String,
	foul_pos: Vector3,
	is_penalty: bool,
	card_type: String,
	offender_team: String,
	offender_number: int,
	delay_override_sec: float = -1.0
) -> void:
	if _mode != "MATCH_3V3":
		return
	if _phase != "PLAYING" and _phase != "FOUL_PAUSE":
		return

	if _shot_controller != null:
		_shot_controller.cancel_charge()
	_set_roster_frozen(true)
	if _player != null:
		_player.set_controls_locked(true)

	# Track real match disciplinary statistics
	if offender_team == "BLUE":
		_blue_fouls += 1
		if card_type == "yellow":
			_blue_yellows += 1
		elif card_type == "red":
			_blue_reds += 1
	else:
		_red_fouls += 1
		if card_type == "yellow":
			_red_yellows += 1
		elif card_type == "red":
			_red_reds += 1

	# Dismiss red-carded AI player from the pitch immediately
	if card_type == "red":
		for ai_agent: FieldPlayerAI in _field_ai_list:
			if is_instance_valid(ai_agent) and ai_agent.team_id == offender_team and ai_agent.get_jersey_number() == offender_number:
				ai_agent.set_sent_off(true)
				break

	_phase = "FOUL_PAUSE"
	_pending_set_piece_data = {
		"fouled_team": fouled_team,
		"foul_pos": foul_pos,
		"is_penalty": is_penalty,
		"card_type": card_type,
	}
	if delay_override_sec >= 0.0:
		_pending_set_piece_timer = delay_override_sec
	else:
		_pending_set_piece_timer = 1.25 if (card_type == "yellow" or card_type == "red") else 0.55

	if is_penalty and card_type != "yellow" and card_type != "red":
		var sub: String = "EQUIPO AZUL" if fouled_team == "BLUE" else "EQUIPO ROJO"
		match_event_banner.emit("PENALTI", sub, Color(1.0, 0.86, 0.16, 1.0))
	elif card_type == "none":
		var sub_f: String = "TIRO LIBRE AZUL" if fouled_team == "BLUE" else "TIRO LIBRE ROJO"
		match_event_banner.emit("FALTA", sub_f, Color(1.0, 0.86, 0.22, 1.0))


func _dispatch_pending_foul_restart() -> void:
	if _pending_set_piece_data.is_empty():
		_phase = "PLAYING"
		_set_roster_frozen(false)
		if _player != null:
			_player.set_controls_locked(false)
		return

	var fouled_team: String = str(_pending_set_piece_data.get("fouled_team", "BLUE"))
	var foul_pos: Vector3 = _pending_set_piece_data.get("foul_pos", Vector3(0.0, 0.0, -24.0)) as Vector3
	var is_penalty: bool = bool(_pending_set_piece_data.get("is_penalty", false))
	_pending_set_piece_data.clear()

	if is_penalty and _penalty_controller != null:
		_phase = "PENALTY"
		var sub_p: String = "EQUIPO AZUL" if fouled_team == "BLUE" else "EQUIPO ROJO"
		match_event_banner.emit("PENALTI", sub_p, Color(1.0, 0.86, 0.16, 1.0))
		_penalty_controller.start_match_penalty(fouled_team, fouled_team == "BLUE")
	elif _set_piece_manager != null:
		_phase = "SET_PIECE"
		_restarts_count += 1
		_restart_grace_timer = 1.25
		var sub_fk: String = "EQUIPO AZUL" if fouled_team == "BLUE" else "EQUIPO ROJO"
		var acc_fk: Color = Color(0.28, 0.78, 1.0, 1.0) if fouled_team == "BLUE" else Color(1.0, 0.44, 0.36, 1.0)
		match_event_banner.emit("TIRO LIBRE", sub_fk, acc_fk)
		_set_piece_manager.start_free_kick(fouled_team, foul_pos, 2)
		restart_triggered.emit("TIRO LIBRE", fouled_team, foul_pos)
	else:
		_phase = "PLAYING"
		_set_roster_frozen(false)
		if _player != null:
			_player.set_controls_locked(false)


func notify_set_piece_started(_piece_type: String) -> void:
	if _mode != "MATCH_3V3":
		return
	_pending_set_piece_timer = 0.0
	_pending_set_piece_data.clear()
	_phase = "SET_PIECE"


func notify_set_piece_executed(_piece_type: String, kicking_team: String) -> void:
	_last_touch_team = kicking_team
	_last_touch_player_name = "BLUE_USER_10" if kicking_team == "BLUE" else "RED_SET_PIECE"
	if _mode == "MATCH_3V3" and _phase == "SET_PIECE":
		_phase = "PLAYING"
		_restart_grace_timer = 0.55


func notify_set_piece_finished(_piece_type: String) -> void:
	if _mode == "MATCH_3V3" and _phase == "SET_PIECE":
		_phase = "PLAYING"
		_set_roster_frozen(false)
		if _player != null:
			_player.set_controls_locked(false)


func notify_penalty_started() -> void:
	if _mode == "MATCH_3V3":
		_pending_set_piece_timer = 0.0
		_pending_set_piece_data.clear()
		_phase = "PENALTY"


func notify_penalty_resolved(scored: bool) -> void:
	if _mode == "MATCH_3V3" and _phase == "PENALTY" and not scored:
		_phase = "PLAYING"
		_restart_grace_timer = 0.65
		_set_roster_frozen(false)
		if _player != null:
			_player.set_controls_locked(false)


func _track_last_touch() -> void:
	if _player != null and _player.is_dribbling():
		_last_touch_team = "BLUE"
		_last_touch_player_name = "BLUE_USER_%d" % _player.get_jersey_number()
		return
	for ai_agent: FieldPlayerAI in _field_ai_list:
		if is_instance_valid(ai_agent) and ai_agent.is_active() and ai_agent.is_dribbling():
			_last_touch_team = ai_agent.team_id
			_last_touch_player_name = "%s_%d" % [ai_agent.team_id, ai_agent.get_jersey_number()]
			return


func _check_pitch_boundaries() -> void:
	if _ball == null or _phase != "PLAYING":
		return
	var bpos: Vector3 = _ball.global_position
	var out_side: bool = absf(bpos.x) > PITCH_OUT_X
	var out_end: bool = absf(bpos.z) > PITCH_OUT_Z
	if not out_side and not out_end:
		return

	# Never intercept valid goals entering the goal mouth!
	if out_end and absf(bpos.x) <= GOAL_MOUTH_HALF_X and bpos.y <= GOAL_MOUTH_MAX_Y:
		return

	var ball_y: float = _ball.get_radius() + 0.02
	if out_side and not out_end:
		var throw_team: String = "RED" if _last_touch_team == "BLUE" else "BLUE"
		var side_sign: float = 1.0 if bpos.x >= 0.0 else -1.0
		var r_pos: Vector3 = Vector3(side_sign * 25.4, ball_y, clampf(bpos.z, -38.0, 38.0))
		_execute_quick_restart("SAQUE DE BANDA", throw_team, r_pos)
	elif bpos.z < -PITCH_OUT_Z:
		# North endline (Red defends): Red last touch -> Blue Corner Kick; Blue last touch -> Red Goal Kick
		if _last_touch_team == "RED":
			_trigger_corner_kick("BLUE", true, bpos.x >= 0.0)
		else:
			_trigger_goal_kick("RED", true)
	else:
		# South endline (Blue defends): Blue last touch -> Red Corner Kick; Red last touch -> Blue Goal Kick
		if _last_touch_team == "BLUE":
			_trigger_corner_kick("RED", false, bpos.x >= 0.0)
		else:
			_trigger_goal_kick("BLUE", false)


func _trigger_corner_kick(kicking_team: String, is_north_end: bool, is_right_side: bool) -> void:
	var side_x: float = 1.0 if is_right_side else -1.0
	var end_z: float = -1.0 if is_north_end else 1.0
	var ball_y: float = _ball.get_radius() + 0.02 if _ball != null else 0.13
	var spot: Vector3 = Vector3(side_x * 26.20, ball_y, end_z * 41.20)
	if _set_piece_manager != null:
		_restarts_count += 1
		_restart_grace_timer = 1.35
		_phase = "SET_PIECE"
		var team_sub: String = "EQUIPO AZUL" if kicking_team == "BLUE" else "EQUIPO ROJO"
		var accent: Color = Color(0.28, 0.78, 1.0, 1.0) if kicking_team == "BLUE" else Color(1.0, 0.44, 0.36, 1.0)
		match_event_banner.emit("TIRO DE ESQUINA", team_sub, accent)
		_set_piece_manager.start_corner_kick(kicking_team, is_north_end, is_right_side)
		restart_triggered.emit("TIRO DE ESQUINA", kicking_team, spot)
	else:
		_execute_quick_restart("TIRO DE ESQUINA", kicking_team, Vector3(side_x * 24.8, ball_y, end_z * 39.8))


func _trigger_goal_kick(kicking_team: String, is_north_end: bool) -> void:
	var end_z: float = -1.0 if is_north_end else 1.0
	var ball_y: float = _ball.get_radius() + 0.02 if _ball != null else 0.13
	var spot: Vector3 = Vector3(3.0, ball_y, end_z * 37.2)
	if _set_piece_manager != null:
		_restarts_count += 1
		_restart_grace_timer = 1.35
		_phase = "SET_PIECE"
		var team_sub: String = "EQUIPO AZUL" if kicking_team == "BLUE" else "EQUIPO ROJO"
		var accent: Color = Color(0.28, 0.78, 1.0, 1.0) if kicking_team == "BLUE" else Color(1.0, 0.44, 0.36, 1.0)
		match_event_banner.emit("SAQUE DE PUERTA", team_sub, accent)
		_set_piece_manager.start_goal_kick(kicking_team, is_north_end)
		restart_triggered.emit("SAQUE DE PUERTA", kicking_team, spot)
	else:
		_execute_quick_restart("SAQUE DE PUERTA", kicking_team, Vector3(0.0, ball_y, end_z * 35.8))


func _execute_quick_restart(restart_type: String, restart_team: String, restart_pos: Vector3) -> void:
	_restarts_count += 1
	_restart_grace_timer = 1.10
	if _shot_controller != null:
		_shot_controller.cancel_charge()

	if _ball != null:
		_ball.global_position = restart_pos
		_ball.linear_velocity = Vector3.ZERO
		_ball.angular_velocity = Vector3.ZERO
		_ball.reset_ball(restart_pos)
		_ball.force_update_transform()

	var toward_center: Vector3 = Vector3(-restart_pos.x, 0.0, -restart_pos.z)
	var face_in: Vector3 = toward_center.normalized() if toward_center.length_squared() > 0.05 else Vector3.FORWARD

	if restart_team == "BLUE" and _player != null:
		var taker_pos: Vector3 = restart_pos - face_in * 1.15
		taker_pos.x = clampf(taker_pos.x, -26.4, 26.4)
		taker_pos.z = clampf(taker_pos.z, -41.0, 41.0)
		taker_pos.y = 0.0
		_player.reset_to_position(taker_pos, face_in)
		# Give nearby Red defenders fair 4.5m restart spacing
		for ai_agent: FieldPlayerAI in _field_ai_list:
			if is_instance_valid(ai_agent) and ai_agent.team_id == "RED":
				var d: float = Vector2(ai_agent.global_position.x - restart_pos.x, ai_agent.global_position.z - restart_pos.z).length()
				if d < 5.0:
					ai_agent.global_position = Vector3(
						clampf(restart_pos.x + face_in.x * 5.6, -24.0, 24.0),
						0.0,
						clampf(restart_pos.z + face_in.z * 5.6, -38.0, 38.0)
					)
					ai_agent.force_update_transform()
	elif restart_team == "RED" and _red_presser != null:
		var red_taker: Vector3 = restart_pos - face_in * 1.10
		red_taker.x = clampf(red_taker.x, -26.4, 26.4)
		red_taker.z = clampf(red_taker.z, -41.0, 41.0)
		red_taker.y = 0.0
		_red_presser.global_position = red_taker
		_red_presser.velocity = Vector3.ZERO
		_red_presser.force_update_transform()

	_phase = "RESTART_PAUSE"
	_restart_pause_timer = 0.55
	_set_roster_frozen(true)
	if _player != null:
		_player.set_controls_locked(true)

	var team_sub: String = "EQUIPO AZUL" if restart_team == "BLUE" else "EQUIPO ROJO"
	var accent: Color = Color(0.28, 0.78, 1.0, 1.0) if restart_team == "BLUE" else Color(1.0, 0.44, 0.36, 1.0)
	match_event_banner.emit(restart_type, team_sub, accent)
	restart_triggered.emit(restart_type, restart_team, restart_pos)


func _get_best_blue_teammate() -> FieldPlayerAI:
	var candidates: Array[FieldPlayerAI] = []
	if _blue_teammate != null and _blue_teammate.is_active():
		candidates.append(_blue_teammate)
	if _blue_striker != null and _blue_striker.is_active():
		candidates.append(_blue_striker)
	if candidates.is_empty():
		return null
	for c: FieldPlayerAI in candidates:
		if c.is_dribbling():
			return c
	var best: FieldPlayerAI = candidates[0]
	if _ball != null:
		var best_d: float = best.global_position.distance_to(_ball.global_position)
		for c: FieldPlayerAI in candidates:
			var d: float = c.global_position.distance_to(_ball.global_position)
			if d < best_d:
				best_d = d
				best = c
	return best


func _get_best_through_pass_target() -> FieldPlayerAI:
	var candidates: Array[FieldPlayerAI] = []
	if _blue_teammate != null and _blue_teammate.is_active():
		candidates.append(_blue_teammate)
	if _blue_striker != null and _blue_striker.is_active():
		candidates.append(_blue_striker)
	if candidates.is_empty() or _player == null:
		return null

	var user_pos: Vector3 = _player.global_position
	var look_dir: Vector3 = _player.get_active_input_world_direction()
	if look_dir.length_squared() < 0.01:
		look_dir = _player.get_facing_direction()

	var best: FieldPlayerAI = candidates[0]
	var best_score: float = -9999.0
	for c: FieldPlayerAI in candidates:
		var to_c: Vector3 = Vector3(c.global_position.x - user_pos.x, 0.0, c.global_position.z - user_pos.z)
		var dist: float = maxf(to_c.length(), 0.1)
		var dir_c: Vector3 = to_c / dist
		var align_score: float = dir_c.dot(look_dir) * 4.5
		var chevron_bonus: float = 4.0 if c.is_calling_for_through_ball() else 0.0
		var forward_bonus: float = clampf((user_pos.z - c.global_position.z) * 0.25, -2.0, 4.0)
		var score: float = align_score + chevron_bonus + forward_bonus
		if score > best_score:
			best_score = score
			best = c
	return best


func handle_through_pass(forced_receiver: FieldPlayerAI = null) -> bool:
	if _mode != "MATCH_3V3" or _phase != "PLAYING" or _player == null or _ball == null:
		return false
	if not _player.can_strike_ball(1.95):
		return false

	var target_mate: FieldPlayerAI = forced_receiver if forced_receiver != null else _get_best_through_pass_target()
	if target_mate == null:
		return false

	var mate_vel: Vector3 = Vector3(target_mate.velocity.x, 0.0, target_mate.velocity.z)
	var run_dir: Vector3 = mate_vel.normalized() if mate_vel.length() > 1.0 else Vector3(0.0, 0.0, -1.0)
	# Ensure through pass always penetrates forward toward NorthGoal (-Z)
	if run_dir.z > -0.25:
		run_dir = Vector3(run_dir.x * 0.45, 0.0, -0.90).normalized()

	var dist_to_mate: float = _player.global_position.distance_to(target_mate.global_position)
	var lead_dist: float = clampf(dist_to_mate * 0.30 + mate_vel.length() * 0.52, 3.6, 7.2)
	var lead_space: Vector3 = target_mate.global_position + run_dir * lead_dist
	lead_space.x = clampf(lead_space.x, -22.0, 22.0)
	lead_space.z = clampf(lead_space.z, -37.5, 32.0)
	lead_space.y = 0.0

	var spd: float = (ai_config.pass_speed + 4.5) if ai_config != null else 21.0
	var launch_v: Vector3 = _player.execute_through_pass(lead_space, spd)
	target_mate.receive_through_ball_command(lead_space, true)
	_last_touch_team = "BLUE"
	_blue_passes += 1
	_through_passes_count += 1

	user_pass_executed.emit(launch_v, _ball.global_position)
	through_pass_executed.emit("BLUE_USER_%d" % _player.get_jersey_number(), target_mate, lead_space, launch_v)
	return true


func _update_pass_button_context() -> void:
	if _player == null:
		return
	var next_label: String = "PASE / PEDIR"
	var best_mate: FieldPlayerAI = _get_best_blue_teammate()
	if _player.is_dribbling():
		next_label = "PASE"
	elif best_mate != null and best_mate.is_dribbling():
		next_label = "PEDIR"
	elif _ball != null and best_mate != null:
		var user_d: float = _player.global_position.distance_to(_ball.global_position)
		var mate_d: float = best_mate.global_position.distance_to(_ball.global_position)
		if mate_d + 1.5 < user_d:
			next_label = "CAMBIAR"
		else:
			next_label = "PEDIR"

	if next_label != _last_pass_label:
		_last_pass_label = next_label
		pass_context_changed.emit(next_label)


func is_user_in_defense_phase() -> bool:
	if _mode != "MATCH_3V3" or _phase != "PLAYING" or _player == null:
		return false
	if _player.is_dribbling():
		return false
	if _shot_controller != null and _shot_controller.is_charging():
		return false
	if _aerial_controller != null and _aerial_controller.get_current_window_mode() != "NONE":
		return false
	# If user is already right next to an uncontested loose ball ready to strike, keep SHOOT; otherwise DEFENSE (BARRIDA)!
	var red_has_ball: bool = (
		(_red_presser != null and _red_presser.is_dribbling())
		or (_red_cover != null and _red_cover.is_dribbling())
		or (_red_wing != null and _red_wing.is_dribbling())
	)
	if red_has_ball:
		return true
	var blue_mate_has_ball: bool = (
		(_blue_teammate != null and _blue_teammate.is_dribbling())
		or (_blue_striker != null and _blue_striker.is_dribbling())
	)
	if blue_mate_has_ball:
		return false
	return not _player.can_strike_ball(1.85)


func handle_pass_or_switch() -> bool:
	if _mode != "MATCH_3V3" or _phase != "PLAYING" or _player == null or _ball == null:
		return false

	var best_mate: FieldPlayerAI = _get_best_blue_teammate()

	# 1. User has the ball -> direct ground pass toward best Blue teammate (with give-and-go wall pass readiness)
	if _player.is_dribbling() and best_mate != null:
		var target_pos: Vector3 = best_mate.global_position + Vector3(best_mate.velocity.x, 0.0, best_mate.velocity.z) * 0.32
		var spd: float = ai_config.pass_speed if ai_config != null else 16.5
		var launch_v: Vector3 = _player.execute_ground_pass(target_pos, spd)
		best_mate.notify_incoming_ground_pass(_player.get_horizontal_speed() > 3.5)
		_last_touch_team = "BLUE"
		_last_touch_player_name = "BLUE_USER_%d" % _player.get_jersey_number()
		_blue_passes += 1
		user_pass_executed.emit(launch_v, _ball.global_position)
		return true

	var red_has_ball: bool = (
		(_red_presser != null and _red_presser.is_dribbling())
		or (_red_cover != null and _red_cover.is_dribbling())
		or (_red_wing != null and _red_wing.is_dribbling())
	)

	# 2. Blue teammate has (or is right next to) an uncontested ball -> call for ground pass or aerial cross inside the box
	if not red_has_ball and best_mate != null and (best_mate.is_dribbling() or best_mate.global_position.distance_to(_ball.global_position) < 2.2):
		var user_in_box: bool = _player.global_position.z <= -25.5
		return best_mate.request_pass_to_user(user_in_box)

	# 3. Opponent or free ball -> switch user control seamlessly to the closer Blue field teammate!
	if best_mate != null and best_mate.is_active():
		var user_d: float = _player.global_position.distance_to(_ball.global_position)
		var mate_d: float = best_mate.global_position.distance_to(_ball.global_position)
		if mate_d < user_d:
			_swap_user_with_teammate(best_mate)
			return true
		if not red_has_ball:
			return best_mate.request_pass_to_user(_player.global_position.z <= -25.5)

	return false


func _swap_user_with_teammate(mate: FieldPlayerAI) -> void:
	var old_user_pos: Vector3 = _player.global_position
	var old_user_vel: Vector3 = _player.velocity
	var old_mate_pos: Vector3 = mate.global_position
	var old_mate_vel: Vector3 = mate.velocity

	_player.global_position = old_mate_pos
	_player.velocity = old_mate_vel
	mate.global_position = old_user_pos
	mate.velocity = old_user_vel
	mate.force_lose_possession(0.25)


func on_user_shot_fired() -> void:
	_last_touch_team = "BLUE"
	if _player != null:
		_last_touch_player_name = "BLUE_USER_%d" % _player.get_jersey_number()
	if _mode == "MATCH_3V3" and (_phase == "PLAYING" or _phase == "SET_PIECE" or _phase == "PENALTY"):
		_blue_shots += 1


func _on_ai_ball_shot(shooter: FieldPlayerAI, _launch_velocity: Vector3) -> void:
	_last_touch_team = shooter.team_id
	_last_touch_player_name = "%s_%d" % [shooter.team_id, shooter.get_jersey_number()]
	if _mode != "MATCH_3V3" or _phase != "PLAYING":
		return
	if shooter.team_id == "RED":
		_red_shots += 1
	else:
		_blue_shots += 1


func _on_goalkeeper_save(keeper_team: String, _save_pos: Vector3, _deflect_vel: Vector3) -> void:
	_last_touch_team = keeper_team
	_last_touch_player_name = "%s_GK_1" % keeper_team
	if _mode != "MATCH_3V3":
		return
	if keeper_team == "RED":
		_red_saves += 1
		match_event_banner.emit("¡ATAJADA!", "PORTERO ROJO", Color(0.32, 0.96, 1.0, 1.0))
	else:
		_blue_saves += 1
		match_event_banner.emit("¡ATAJADA!", "PORTERO AZUL", Color(0.32, 0.96, 1.0, 1.0))


func on_goal_scored(goal_id: String, impact_pos: Vector3 = Vector3(0.0, 1.2, -42.0)) -> void:
	if _mode != "MATCH_3V3":
		return
	if _phase != "PLAYING" and _phase != "SET_PIECE" and _phase != "PENALTY":
		return

	if _set_piece_manager != null and _set_piece_manager.is_set_piece_active():
		_set_piece_manager.cancel_set_piece(false)
	if _penalty_controller != null and _penalty_controller.is_penalty_active():
		_penalty_controller.stop_penalty_mode()

	_last_goal_id = goal_id
	_last_goal_impact_pos = impact_pos

	var scoring_team: String = "BLUE" if goal_id == "NorthGoal" else "RED"
	if scoring_team == "BLUE":
		_blue_score += 1
	else:
		_red_score += 1

	score_changed.emit(_blue_score, _red_score)
	goal_whistle.emit(scoring_team)

	_phase = "GOAL_CELEBRATION"
	var cel_dur: float = pre_replay_celebration_sec if instant_replay_enabled else celebration_duration_sec
	_celebration_timer = cel_dur
	# Phase 6 (Sprint 17): celebration broadcast close-up camera hooks onto the celebrant.
	celebration_started.emit(scoring_team)

	# Upright athletic curved celebration for scorer + converging teammates; head-down walk-back for rivals
	if scoring_team == "BLUE":
		if _player != null:
			_player.trigger_celebration(maxf(cel_dur, 1.65), true)
		if _blue_teammate != null and not _blue_teammate.is_sent_off():
			_blue_teammate.trigger_celebration(maxf(cel_dur, 1.65), _player)
		if _blue_striker != null and not _blue_striker.is_sent_off():
			_blue_striker.trigger_celebration(maxf(cel_dur, 1.65), _player)
		if _red_presser != null and not _red_presser.is_sent_off():
			_red_presser.trigger_disappointment(maxf(cel_dur, 1.65))
		if _red_cover != null and not _red_cover.is_sent_off():
			_red_cover.trigger_disappointment(maxf(cel_dur, 1.65))
		if _red_wing != null and not _red_wing.is_sent_off():
			_red_wing.trigger_disappointment(maxf(cel_dur, 1.65))
	else:
		if _red_presser != null and not _red_presser.is_sent_off():
			_red_presser.trigger_celebration(maxf(cel_dur, 1.65), null)
		if _red_cover != null and not _red_cover.is_sent_off():
			_red_cover.trigger_celebration(maxf(cel_dur, 1.65), _red_presser)
		if _red_wing != null and not _red_wing.is_sent_off():
			_red_wing.trigger_celebration(maxf(cel_dur, 1.65), _red_presser)
		if _player != null:
			_player.trigger_disappointment(maxf(cel_dur, 1.65))
		if _blue_teammate != null and not _blue_teammate.is_sent_off():
			_blue_teammate.trigger_disappointment(maxf(cel_dur, 1.65))
		if _blue_striker != null and not _blue_striker.is_sent_off():
			_blue_striker.trigger_disappointment(maxf(cel_dur, 1.65))


func _reset_after_goal() -> void:
	if _mode != "MATCH_3V3":
		return
	# Strictly teleport all active field players + 2 GKs + referee + ball + snap camera BEFORE displaying SAQUE INICIAL!
	_place_kickoff_formation(true)
	_phase = "KICKOFF"
	_kickoff_pause_timer = 0.85
	_restart_grace_timer = 0.85
	_set_roster_frozen(true)
	if _player != null:
		_player.set_controls_locked(true)
	match_event_banner.emit("SAQUE INICIAL", "AZUL %d - %d ROJO" % [_blue_score, _red_score], Color(1.0, 0.86, 0.22, 1.0))
	kickoff_whistle.emit()
	kickoff_reset_completed.emit()


func get_match_stats() -> Dictionary:
	var total_pos: float = _blue_possession_sec + _red_possession_sec
	var blue_pos_pct: int = 50
	if total_pos > 0.05:
		blue_pos_pct = clampi(int(round((_blue_possession_sec / total_pos) * 100.0)), 1, 99)
	var red_pos_pct: int = 100 - blue_pos_pct
	return {
		"blue_goals": _blue_score,
		"red_goals": _red_score,
		"blue_possession_pct": blue_pos_pct,
		"red_possession_pct": red_pos_pct,
		"blue_shots": _blue_shots,
		"red_shots": _red_shots,
		"blue_passes": _blue_passes,
		"red_passes": _red_passes,
		"blue_fouls": _blue_fouls,
		"red_fouls": _red_fouls,
		"blue_yellows": _blue_yellows,
		"red_yellows": _red_yellows,
		"blue_reds": _blue_reds,
		"red_reds": _red_reds,
		"blue_saves": _blue_saves,
		"red_saves": _red_saves,
		"through_passes": _through_passes_count,
		"restarts": _restarts_count,
	}


func trigger_full_time_now() -> void:
	if _mode != "MATCH_3V3":
		return
	if _set_piece_manager != null and _set_piece_manager.is_set_piece_active():
		_set_piece_manager.cancel_set_piece(false)
	if _penalty_controller != null and _penalty_controller.is_penalty_active():
		_penalty_controller.stop_penalty_mode()
	_clock_remaining = 0.0
	clock_updated.emit(0.0)
	_finish_match()


func _finish_match() -> void:
	_phase = "FULL_TIME"
	_set_roster_frozen(true)
	if _player != null:
		_player.set_controls_locked(true)
	if _shot_controller != null:
		_shot_controller.cancel_charge()
	fulltime_whistle.emit()
	var stats: Dictionary = get_match_stats()
	match_ended.emit(_blue_score, _red_score, stats)


func get_mode() -> String:
	return _mode


func get_last_playable_mode() -> String:
	return _last_playable_mode


func set_last_playable_mode(mode_name: String) -> void:
	_last_playable_mode = mode_name


func get_phase() -> String:
	return _phase


func get_blue_score() -> int:
	return _blue_score


func get_red_score() -> int:
	return _red_score


func get_clock_remaining() -> float:
	return _clock_remaining


func get_last_touch_team() -> String:
	return _last_touch_team


func get_last_touch_player() -> String:
	return _last_touch_player_name


func get_through_passes_count() -> int:
	return _through_passes_count


func get_restarts_count() -> int:
	return _restarts_count


func get_blue_teammate() -> FieldPlayerAI:
	return _blue_teammate


func get_blue_striker() -> FieldPlayerAI:
	return _blue_striker


func get_red_presser() -> FieldPlayerAI:
	return _red_presser


func get_red_cover() -> FieldPlayerAI:
	return _red_cover


func get_red_wing() -> FieldPlayerAI:
	return _red_wing


func get_red_goalkeeper() -> GoalkeeperAI:
	return _red_gk


func get_blue_goalkeeper() -> GoalkeeperAI:
	return _blue_gk


func get_referee() -> RefereeAI:
	return _referee


func get_field_ai_list() -> Array[FieldPlayerAI]:
	return _field_ai_list


func get_goalkeepers() -> Array[GoalkeeperAI]:
	var gks: Array[GoalkeeperAI] = []
	if is_instance_valid(_red_gk):
		gks.append(_red_gk)
	if is_instance_valid(_blue_gk):
		gks.append(_blue_gk)
	return gks


func get_all_pitch_players() -> Array[CharacterBody3D]:
	var out: Array[CharacterBody3D] = []
	if _player != null:
		out.append(_player)
	for ai: FieldPlayerAI in _field_ai_list:
		if is_instance_valid(ai) and ai.is_active():
			out.append(ai)
	if is_instance_valid(_blue_gk) and _blue_gk.visible:
		out.append(_blue_gk)
	if is_instance_valid(_red_gk) and _red_gk.visible:
		out.append(_red_gk)
	return out


func get_all_dorsals() -> Dictionary:
	var dorsals: Dictionary = {}
	if _player != null:
		dorsals["BLUE_USER"] = _player.get_jersey_number()
	if _blue_teammate != null:
		dorsals["BLUE_WING"] = _blue_teammate.get_jersey_number()
	if _blue_striker != null:
		dorsals["BLUE_STRIKER"] = _blue_striker.get_jersey_number()
	if _blue_gk != null:
		dorsals["BLUE_GK"] = _blue_gk.get_jersey_number()
	if _red_presser != null:
		dorsals["RED_PRESSER"] = _red_presser.get_jersey_number()
	if _red_cover != null:
		dorsals["RED_COVER"] = _red_cover.get_jersey_number()
	if _red_wing != null:
		dorsals["RED_WING"] = _red_wing.get_jersey_number()
	if _red_gk != null:
		dorsals["RED_GK"] = _red_gk.get_jersey_number()
	return dorsals


func get_all_pitch_players_telemetry() -> Array[String]:
	var lines: Array[String] = []
	if _player != null:
		lines.append("BLUE_USER #%d:    pos=(%.1f, %.1f) state=%s" % [_player.get_jersey_number(), _player.global_position.x, _player.global_position.z, _player.get_movement_state()])
	if _blue_teammate != null:
		lines.append("BLUE_WING #%d:    pos=(%.1f, %.1f) state=%s" % [_blue_teammate.get_jersey_number(), _blue_teammate.global_position.x, _blue_teammate.global_position.z, _blue_teammate.get_ai_state()])
	if _blue_striker != null:
		lines.append("BLUE_STRIKER #%d: pos=(%.1f, %.1f) state=%s" % [_blue_striker.get_jersey_number(), _blue_striker.global_position.x, _blue_striker.global_position.z, _blue_striker.get_ai_state()])
	if _blue_gk != null:
		lines.append("BLUE_GK #%d:      pos=(%.1f, %.1f) state=%s saves=%d" % [_blue_gk.get_jersey_number(), _blue_gk.global_position.x, _blue_gk.global_position.z, _blue_gk.get_keeper_state(), _blue_gk.get_saves_made()])
	if _red_presser != null:
		lines.append("RED_PRESS #%d:    pos=(%.1f, %.1f) state=%s" % [_red_presser.get_jersey_number(), _red_presser.global_position.x, _red_presser.global_position.z, _red_presser.get_ai_state()])
	if _red_cover != null:
		lines.append("RED_COVER #%d:    pos=(%.1f, %.1f) state=%s" % [_red_cover.get_jersey_number(), _red_cover.global_position.x, _red_cover.global_position.z, _red_cover.get_ai_state()])
	if _red_wing != null:
		lines.append("RED_WING #%d:     pos=(%.1f, %.1f) state=%s" % [_red_wing.get_jersey_number(), _red_wing.global_position.x, _red_wing.global_position.z, _red_wing.get_ai_state()])
	if _red_gk != null:
		lines.append("RED_GK #%d:       pos=(%.1f, %.1f) state=%s dives=%d saves=%d" % [_red_gk.get_jersey_number(), _red_gk.global_position.x, _red_gk.global_position.z, _red_gk.get_keeper_state(), _red_gk.get_dives_executed(), _red_gk.get_saves_made()])
	return lines
