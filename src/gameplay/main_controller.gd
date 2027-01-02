class_name MainController
extends Node3D
## Root gameplay coordinator wiring player, ball, camera (PRO/TV/REPLAY), shooting, tackles, skill moves,
## scuffs, realistic turf/water VFX, night rain weather, 30Hz Instant Replay, goals, and Broadcast TV HUD.

signal goal_scored(goal_id: String, impact_position: Vector3, speed_kmh: float)

@export var show_menu_on_launch: bool = true

@onready var _player: PlayerController = $Player as PlayerController
@onready var _ball: SoccerBall = $SoccerBall as SoccerBall
@onready var _camera: FollowCamera = $FollowCamera as FollowCamera
@onready var _shot_controller: ShotController = $ShotController as ShotController
@onready var _aerial_controller: AerialController = $AerialController as AerialController
@onready var _tackle_controller: TackleController = $TackleController as TackleController
@onready var _skill_move_controller: SkillMoveController = $SkillMoveController as SkillMoveController
@onready var _trajectory_arc: TrajectoryArc3D = $TrajectoryArc3D as TrajectoryArc3D
@onready var _ball_trail: BallTrail3D = $BallTrail3D as BallTrail3D
@onready var _kick_impact_vfx: KickImpactVFX = $KickImpactVFX as KickImpactVFX
@onready var _aerial_shockwave_vfx: AerialShockwaveVFX = $AerialShockwaveVFX as AerialShockwaveVFX
@onready var _turf_scuff_manager: TurfScuffManager = $TurfScuffManager as TurfScuffManager
@onready var _weather_manager: WeatherManager = $WeatherManager as WeatherManager
@onready var _instant_replay: InstantReplayManager = $InstantReplayManager as InstantReplayManager
@onready var _hud: TouchControls = $TouchControls as TouchControls
@onready var _match_manager: MatchManager = $MatchManager as MatchManager
@onready var _audio_manager: StadiumAudioManager = $StadiumAudioManager as StadiumAudioManager
@onready var _match_hud: MatchHUD = $MatchHUD as MatchHUD

const MAIN_MENU_SCENE_PATH: String = "res://scenes/ui/main_menu.tscn"

var _intro_director: MatchIntroDirector = null
var _celebration_camera_director: CelebrationCameraDirector = null
var _set_piece_manager: SetPieceManager = null
var _penalty_controller: PenaltyController = null
var _main_menu_ctrl: MainMenuController = null
var _summary_overlay: MatchSummaryOverlay = null
var _touch_hud_mobile: TouchControlsHUD = null
var _audio_director: StadiumAudioDirector = null
var _graphics_quality: GraphicsQualityManager = null
var _last_goal_style_tag: String = ""
var _last_goal_style_timer: float = 0.0
# Phase 4: last aerial contact quality (drives shockwave scale, camera punch & PERFECT banner)
var _last_aerial_quality: String = "GOOD"
var _last_aerial_quality_mult: float = 1.0
var _qa_replay_lead_override_sec: float = -1.0
var _qa_replay_max_wall_sec: float = 0.0


func _ready() -> void:
	if _player != null:
		if _camera != null:
			_player.set_camera_rig(_camera)
		if _ball != null:
			_player.set_ball(_ball)

	if _camera != null:
		if _player != null:
			_camera.set_target(_player)
		if _ball != null:
			_camera.set_ball(_ball)

	if _shot_controller != null:
		_shot_controller.set_references(_player, _ball, _camera, _trajectory_arc)
		if _aerial_controller != null:
			_shot_controller.set_aerial_controller(_aerial_controller)

	if _aerial_controller != null:
		_aerial_controller.set_references(_player, _ball, _camera, _shot_controller)

	if _tackle_controller != null:
		_tackle_controller.set_references(_player, _ball, _turf_scuff_manager, _kick_impact_vfx, _audio_manager)
		_tackle_controller.user_tackle_fouled_opponent.connect(_on_user_tackle_fouled_opponent)

	if _skill_move_controller != null:
		_skill_move_controller.set_references(_player, _ball, _audio_manager)

	if _ball_trail != null:
		_ball_trail.set_ball(_ball)
		_ball_trail.set_camera_rig(_camera)

	if _hud != null:
		_hud.set_world_references(_player, _camera)

	# WeatherManager (CLEAR_NIGHT / RAIN_NIGHT)
	if _weather_manager != null:
		var stadium_node: Node = get_node_or_null("Stadium")
		_weather_manager.set_references(stadium_node, _ball, _kick_impact_vfx, _audio_manager, _ball)
		if _match_hud != null:
			_weather_manager.weather_changed.connect(func(_id: String, _wet: float) -> void:
				_match_hud.update_weather_label(_weather_manager.get_weather_display_name())
			)
			_match_hud.weather_toggle_pressed.connect(func() -> void:
				_weather_manager.toggle_weather()
			)
			_match_hud.update_weather_label(_weather_manager.get_weather_display_name())

	# Broadcast TV Pre-Match Intro Director (2.4s skippable crane intro -> seamless blend to live camera)
	_intro_director = get_node_or_null("MatchIntroDirector") as MatchIntroDirector
	if _intro_director == null:
		_intro_director = MatchIntroDirector.new()
		_intro_director.name = "MatchIntroDirector"
		add_child(_intro_director)
	_intro_director.set_references(_camera, _match_hud, _hud, _weather_manager)
	_intro_director.intro_finished.connect(_on_broadcast_intro_finished)

	# Phase 6 (Sprint 17): Dynamic goal celebration broadcast close-up camera director
	_celebration_camera_director = get_node_or_null("CelebrationCameraDirector") as CelebrationCameraDirector
	if _celebration_camera_director == null:
		_celebration_camera_director = CelebrationCameraDirector.new()
		_celebration_camera_director.name = "CelebrationCameraDirector"
		add_child(_celebration_camera_director)
	_celebration_camera_director.set_references(_camera)

	# Player -> Camera, HUD, VFX, TackleController & SkillMoveController
	if _player != null and _camera != null:
		_player.movement_state_changed.connect(_camera.on_player_movement_state)

	if _player != null and _hud != null:
		_player.movement_state_changed.connect(_hud.on_player_movement_state)
		_player.dribble_state_changed.connect(_hud.on_player_dribble_state)
		_player.stamina_changed.connect(_hud.on_stamina_changed)
		_player.ball_reset_requested.connect(_on_reset_ball_requested)
		_hud.on_stamina_changed(_player.get_stamina_ratio(), _player.is_stamina_exhausted())

	if _player != null and _match_hud != null:
		_player.stamina_changed.connect(func(ratio: float, exh: bool) -> void:
			_match_hud.update_active_player_indicator(_player.get_jersey_number(), "MARQUÉ", ratio, exh)
		)
		_match_hud.update_active_player_indicator(_player.get_jersey_number(), "MARQUÉ", _player.get_stamina_ratio(), _player.is_stamina_exhausted())

	if _player != null and _kick_impact_vfx != null:
		_player.knee_slide_spray.connect(_on_knee_slide_spray)

	if _player != null and _tackle_controller != null:
		_player.tackle_pressed.connect(_tackle_controller.on_tackle_pressed)
		_player.tackle_released.connect(_tackle_controller.on_tackle_released)

	if _player != null and _skill_move_controller != null:
		_player.skill_move_requested.connect(_skill_move_controller.on_skill_move_pressed)
		# Phase 6 (Sprint 17): skill-move HUD feedback (cooldown dim + success flash + broadcast tag)
		_skill_move_controller.skill_move_executed.connect(_on_skill_move_executed)
		_skill_move_controller.skill_cooldown_changed.connect(_on_skill_cooldown_changed)
		_player.stamina_changed.connect(func(_ratio: float, _exh: bool) -> void: _refresh_skill_move_feedback())
		_refresh_skill_move_feedback()

	# Ball -> Camera, Wet Turf Splashes & 3D Post Audio
	if _ball != null:
		if _camera != null:
			_ball.kicked.connect(_camera.on_ball_kicked)
			_ball.post_hit.connect(_camera.on_post_hit)
		if _audio_manager != null:
			_ball.post_hit.connect(_audio_manager.play_post_clang)
		if _kick_impact_vfx != null:
			_ball.ground_bounced.connect(_on_ball_ground_bounced)

	# Camera <-> Broadcast HUD toggle
	if _camera != null and _match_hud != null:
		_camera.camera_mode_changed.connect(_match_hud.update_camera_mode_label)
		_match_hud.camera_toggle_pressed.connect(_camera.toggle_camera_mode)
		_match_hud.update_camera_mode_label(_camera.get_camera_mode_name())

	# ShotController <-> HUD, Broadcast Player Card Shot Tags, VFX, Camera & Audio
	if _shot_controller != null:
		if _hud != null:
			_shot_controller.charge_started.connect(_hud.on_shot_charge_started)
			_shot_controller.charge_updated.connect(_hud.on_shot_charge_updated)
			_shot_controller.charge_cancelled.connect(_hud.on_shot_charge_ended)
			_shot_controller.shot_executed.connect(_hud.on_shot_charge_ended)
			_shot_controller.shot_profile_changed.connect(_hud.on_shot_profile_changed)
			_shot_controller.height_changed.connect(_hud.on_height_synced)
			_shot_controller.spin_changed.connect(_hud.on_spin_synced)

			_hud.shoot_charge_pressed.connect(_on_hud_shoot_pressed)
			_hud.shoot_charge_released.connect(_on_hud_shoot_released)
			_hud.height_changed.connect(_shot_controller.set_height_ratio)
			_hud.spin_changed.connect(_shot_controller.set_spin_vector)

			_hud.on_height_synced(_shot_controller.get_height_ratio())
			_hud.on_spin_synced(_shot_controller.get_spin_vector())

		if _match_hud != null:
			_shot_controller.shot_profile_changed.connect(_on_match_hud_shot_profile_changed)
			_shot_controller.charge_cancelled.connect(func() -> void: _match_hud.set_active_shot_tag(""))
			_shot_controller.shot_executed.connect(func(_p: float, _v: Vector3, _s: Vector3, _pos: Vector3) -> void: _match_hud.set_active_shot_tag(""))
			# Phase 4: FC 27 curved shot power gauge mirrors the charge live.
			_shot_controller.charge_started.connect(_match_hud.on_shot_gauge_charge_started)
			_shot_controller.charge_updated.connect(func(_p: float, _h: float, _s: Vector2) -> void: _match_hud.on_shot_gauge_charge_updated(_p))
			_shot_controller.shot_executed.connect(func(p: float, _v: Vector3, _s: Vector3, _pos: Vector3) -> void: _match_hud.on_shot_gauge_shot_released(p))
			_shot_controller.charge_cancelled.connect(_match_hud.on_shot_gauge_charge_cancelled)

		_shot_controller.shot_executed.connect(_on_shot_executed_vfx)
		_shot_controller.shot_executed_typed.connect(_on_shot_executed_typed)

	# Contextual Touch Controls -> TackleController & SkillMoveController
	if _hud != null:
		if _tackle_controller != null:
			_hud.tackle_button_pressed.connect(_tackle_controller.on_tackle_pressed)
			_hud.tackle_button_released.connect(_tackle_controller.on_tackle_released)
		if _skill_move_controller != null:
			_hud.skill_button_pressed.connect(_skill_move_controller.on_skill_move_pressed)

	# AerialController <-> HUD, Broadcast Player Card Aerial Tag, VFX, Camera & Audio
	if _aerial_controller != null:
		_aerial_controller.aerial_strike_connected.connect(_on_aerial_strike_connected)
		_aerial_controller.aerial_strike_quality.connect(_on_aerial_strike_quality)
		if _hud != null:
			_aerial_controller.aerial_window_changed.connect(_hud.on_aerial_window_changed)
			_hud.aerial_action_pressed.connect(_aerial_controller.on_touch_aerial_pressed)
		if _match_hud != null:
			_aerial_controller.aerial_window_changed.connect(_on_match_hud_aerial_window_changed)

	# HUD -> Camera & Reset
	if _hud != null and _camera != null:
		_hud.camera_drag_delta.connect(_camera.apply_look_delta)

	if _hud != null:
		_hud.reset_ball_pressed.connect(_on_reset_ball_requested)

	# SetPieceManager & PenaltyController (Sprint 9B: Free Kicks w/ wall+spray, Corners, Penalties & Shootout)
	_set_piece_manager = get_node_or_null("SetPieceManager") as SetPieceManager
	if _set_piece_manager == null:
		_set_piece_manager = SetPieceManager.new()
		_set_piece_manager.name = "SetPieceManager"
		add_child(_set_piece_manager)

	_penalty_controller = get_node_or_null("PenaltyController") as PenaltyController
	if _penalty_controller == null:
		_penalty_controller = PenaltyController.new()
		_penalty_controller.name = "PenaltyController"
		add_child(_penalty_controller)

	# MatchManager <-> MatchHUD, TouchControls, TackleController, 3v3 Roster, Referee, Set Pieces, Radar, Replay & 3D Audio
	if _match_manager != null:
		_match_manager.setup_references(self, _player, _ball, _camera, _shot_controller, _aerial_controller)
		_match_manager.set_set_piece_controllers(_set_piece_manager, _penalty_controller, _audio_manager)
		_match_manager.mode_changed.connect(_on_match_mode_changed)
		_match_manager.match_ended.connect(_on_match_ended)
		_match_manager.ai_slide_tackle_requested.connect(_on_ai_slide_tackle_requested)
		_match_manager.ai_tackle_intercept_reported.connect(_on_ai_tackle_intercept_reported)
		_match_manager.ai_tackle_fouled_opponent.connect(_on_ai_tackle_fouled_opponent)
		_match_manager.instant_replay_requested.connect(_on_instant_replay_requested)
		# Phase 6 (Sprint 17): celebration broadcast close-up camera + non-replay reset handoff
		_match_manager.celebration_started.connect(_on_celebration_started)
		_match_manager.kickoff_reset_completed.connect(_on_kickoff_reset_completed)

		if _player != null:
			_player.pass_or_switch_requested.connect(_match_manager.handle_pass_or_switch)
			_player.through_pass_requested.connect(_match_manager.handle_through_pass)
		if _hud != null:
			_hud.pass_or_switch_pressed.connect(_match_manager.handle_pass_or_switch)
			_hud.through_pass_pressed.connect(_match_manager.handle_through_pass)
			_match_manager.pass_context_changed.connect(_hud.update_pass_button_label)

		if _match_hud != null:
			_match_manager.score_changed.connect(_match_hud.on_score_changed)
			_match_manager.clock_updated.connect(_match_hud.on_clock_updated)
			_match_manager.match_event_banner.connect(_on_match_event_banner)
			_match_hud.play_match_3v3_pressed.connect(start_match_3v3)
			_match_hud.play_penalty_shootout_pressed.connect(start_penalty_shootout)
			_match_hud.play_free_training_pressed.connect(start_free_training)
			_match_hud.rematch_pressed.connect(_on_rematch_pressed)
			_match_hud.return_to_menu_pressed.connect(enter_main_menu)
			_match_hud.penalty_keeper_dive_pressed.connect(_on_penalty_keeper_dive_pressed)
			_match_hud.set_radar_entities(_player, _match_manager.get_field_ai_list(), _match_manager.get_goalkeepers(), _ball)

		if _audio_manager != null:
			_match_manager.kickoff_whistle.connect(func() -> void: _audio_manager.play_referee_whistle("kickoff"))
			_match_manager.goal_whistle.connect(func(_team: String) -> void: _audio_manager.play_referee_whistle("goal"))
			_match_manager.fulltime_whistle.connect(func() -> void: _audio_manager.play_referee_whistle("fulltime"))
			_match_manager.user_pass_executed.connect(_on_user_pass_executed)

		_connect_roster_audio()

		# Wire RefereeAI signals (cards, advantage rule, fouls)
		var ref: RefereeAI = _match_manager.get_referee()
		if ref != null:
			ref.card_issued.connect(_on_referee_card_issued)
			ref.advantage_started.connect(_on_referee_advantage_started)
			ref.foul_called.connect(_on_referee_foul_called)
			# Phase 4: natural stoppages flush the referee's deferred advantage card.
			_match_manager.restart_triggered.connect(_on_restart_triggered_stoppage)

		# Wire SetPieceManager & PenaltyController references + lifecycle signals
		_set_piece_manager.set_references(
			_player,
			_ball,
			_camera,
			_shot_controller,
			_trajectory_arc,
			_match_manager.get_field_ai_list(),
			_match_manager.get_goalkeepers(),
			ref,
			_audio_manager,
			_instant_replay
		)
		_set_piece_manager.set_piece_started.connect(_on_set_piece_started)
		_set_piece_manager.set_piece_executed.connect(_on_set_piece_executed)
		_set_piece_manager.set_piece_finished.connect(_on_set_piece_finished)

		_penalty_controller.set_references(
			_player,
			_ball,
			_camera,
			_shot_controller,
			_match_manager.get_field_ai_list(),
			_match_manager.get_red_goalkeeper(),
			_match_manager.get_blue_goalkeeper(),
			ref,
			_audio_manager,
			_instant_replay
		)
		_penalty_controller.penalty_started.connect(_on_penalty_started)
		_penalty_controller.penalty_aim_updated.connect(_on_penalty_aim_updated)
		_penalty_controller.penalty_resolved.connect(_on_penalty_resolved)
		_penalty_controller.shootout_score_updated.connect(_on_shootout_score_updated)
		_penalty_controller.shootout_finished.connect(_on_shootout_finished)

	# Connect stadium goal triggers (GoalNetDamper on Trigger layer)
	var dampers: Array[GoalNetDamper] = _connect_goal_triggers()

	# InstantReplayManager (30 Hz ring buffer -> automatic 0.42x slow-motion goal replay)
	if _instant_replay != null and _match_manager != null:
		_instant_replay.set_references(
			_ball,
			_player,
			_match_manager.get_field_ai_list(),
			_match_manager.get_goalkeepers(),
			_camera,
			_ball_trail,
			dampers
		)
		_instant_replay.set_referee(_match_manager.get_referee())
		_instant_replay.replay_wipe_started.connect(_on_replay_wipe_started)
		_instant_replay.replay_started.connect(_on_replay_started)
		_instant_replay.replay_finished.connect(_on_replay_finished)
		if _match_hud != null:
			_match_hud.skip_replay_pressed.connect(_instant_replay.skip_replay)

	# Sprint 10: Adaptive Graphics Quality Manager (AUTO -> MOBILE on Web/Mobile, HIGH on Desktop)
	_graphics_quality = get_node_or_null("GraphicsQualityManager") as GraphicsQualityManager
	if _graphics_quality == null:
		_graphics_quality = GraphicsQualityManager.new()
		_graphics_quality.name = "GraphicsQualityManager"
		add_child(_graphics_quality)
	_graphics_quality.set_references(get_node_or_null("Stadium"), _weather_manager)

	# Sprint 10: Dynamic Stadium Broadcast Audio Director (reactive crowd, rain, ducking, master vol)
	_audio_director = get_node_or_null("StadiumAudioDirector") as StadiumAudioDirector
	if _audio_director == null:
		_audio_director = StadiumAudioDirector.new()
		_audio_director.name = "StadiumAudioDirector"
		add_child(_audio_director)
	_audio_director.set_references(_audio_manager, _ball, _shot_controller, _weather_manager)

	# Sprint 10: Broadcast 3D Live-Stadium Main Menu & Pause Menu (ESC / '||' button)
	_main_menu_ctrl = get_node_or_null("MainMenu") as MainMenuController
	if _main_menu_ctrl == null:
		var menu_packed: PackedScene = load(MAIN_MENU_SCENE_PATH) as PackedScene
		if menu_packed != null:
			_main_menu_ctrl = menu_packed.instantiate() as MainMenuController
		else:
			_main_menu_ctrl = MainMenuController.new()
		_main_menu_ctrl.name = "MainMenu"
		add_child(_main_menu_ctrl)

	# Sprint 10: Broadcast Post-Match Summary Plate with Real Tracked Stats
	_summary_overlay = get_node_or_null("MatchSummaryOverlay") as MatchSummaryOverlay
	if _summary_overlay == null:
		_summary_overlay = MatchSummaryOverlay.new()
		_summary_overlay.name = "MatchSummaryOverlay"
		add_child(_summary_overlay)

	# Sprint 10: Contextual Mobile Multitouch HUD (AUTO / ON / OFF + touch_preview)
	_touch_hud_mobile = get_node_or_null("TouchControlsHUD") as TouchControlsHUD
	if _touch_hud_mobile == null:
		_touch_hud_mobile = TouchControlsHUD.new()
		_touch_hud_mobile.name = "TouchControlsHUD"
		add_child(_touch_hud_mobile)

	if _match_hud != null:
		_match_hud.set_use_external_menu_and_summary(true)

	# Wire MainMenuController signals & settings synchronization
	_main_menu_ctrl.play_quick_match_pressed.connect(func() -> void: start_match_3v3(false))
	_main_menu_ctrl.play_penalty_shootout_pressed.connect(func() -> void: start_penalty_shootout())
	_main_menu_ctrl.play_free_kick_practice_pressed.connect(start_free_kick_practice)
	_main_menu_ctrl.weather_setting_changed.connect(_on_menu_weather_changed)
	_main_menu_ctrl.camera_setting_changed.connect(_on_menu_camera_changed)
	_main_menu_ctrl.graphics_setting_changed.connect(_on_menu_graphics_changed)
	_main_menu_ctrl.touch_setting_changed.connect(_on_menu_touch_changed)
	_main_menu_ctrl.master_volume_changed.connect(_on_menu_volume_changed)
	_main_menu_ctrl.pause_resume_pressed.connect(_on_pause_resume_pressed)
	_main_menu_ctrl.pause_toggle_camera_pressed.connect(_on_pause_toggle_camera_pressed)
	_main_menu_ctrl.pause_restart_pressed.connect(_on_pause_restart_pressed)
	_main_menu_ctrl.pause_main_menu_pressed.connect(_on_pause_main_menu_pressed)
	_main_menu_ctrl.pause_state_changed.connect(_on_pause_state_changed)

	if _weather_manager != null:
		_main_menu_ctrl.sync_weather_label(_weather_manager.get_weather_id())
		_weather_manager.weather_changed.connect(func(wid: String, _wet: float) -> void:
			_main_menu_ctrl.sync_weather_label(wid)
		)
	if _camera != null:
		_main_menu_ctrl.sync_camera_label(_camera.get_camera_mode_name())
		_camera.camera_mode_changed.connect(_main_menu_ctrl.sync_camera_label)
	_main_menu_ctrl.sync_graphics_label(_graphics_quality.get_preset_mode(), _graphics_quality.get_effective_preset())
	_graphics_quality.quality_changed.connect(_main_menu_ctrl.sync_graphics_label)
	_main_menu_ctrl.sync_touch_label(_touch_hud_mobile.get_touch_setting_mode())

	# Wire MatchSummaryOverlay buttons
	_summary_overlay.rematch_pressed.connect(_on_rematch_pressed)
	_summary_overlay.main_menu_pressed.connect(enter_main_menu)

	# Wire Contextual Mobile TouchControlsHUD actions
	if _camera != null:
		_touch_hud_mobile.camera_drag_delta.connect(_camera.apply_look_delta)
	if _match_manager != null:
		_touch_hud_mobile.pass_pressed.connect(_match_manager.handle_pass_or_switch)
		_touch_hud_mobile.through_pass_pressed.connect(_match_manager.handle_through_pass)
	_touch_hud_mobile.shoot_pressed.connect(_on_hud_shoot_pressed)
	_touch_hud_mobile.shoot_released.connect(_on_hud_shoot_released)
	if _skill_move_controller != null:
		_touch_hud_mobile.skill_move_pressed.connect(_skill_move_controller.on_skill_move_pressed)
	if _tackle_controller != null:
		_touch_hud_mobile.tackle_pressed.connect(_tackle_controller.on_tackle_pressed)
		_touch_hud_mobile.tackle_released.connect(_tackle_controller.on_tackle_released)
	_touch_hud_mobile.set_piece_adjust_pressed.connect(_on_touch_set_piece_adjust_pressed)
	_touch_hud_mobile.set_piece_charge_pressed.connect(_on_touch_set_piece_charge_pressed)
	_touch_hud_mobile.set_piece_charge_released.connect(_on_touch_set_piece_charge_released)

	# Open live cinematic Main Menu when launched directly as main scene; keep Free Training when instanced by QA scenes
	var launched_directly: bool = (get_parent() == get_tree().root)
	if _match_manager != null:
		if show_menu_on_launch and launched_directly:
			_match_manager.enter_main_menu()
		else:
			_match_manager.start_free_training()


func _connect_roster_audio() -> void:
	if _match_manager == null:
		return
	var red_gk: GoalkeeperAI = _match_manager.get_red_goalkeeper()
	if red_gk != null:
		if _audio_manager != null and not red_gk.shot_saved.is_connected(_on_keeper_saved_audio):
			red_gk.shot_saved.connect(_on_keeper_saved_audio)
		if not red_gk.dive_landed.is_connected(_on_keeper_dive_landed):
			red_gk.dive_landed.connect(_on_keeper_dive_landed)
	var blue_gk: GoalkeeperAI = _match_manager.get_blue_goalkeeper()
	if blue_gk != null:
		if _audio_manager != null and not blue_gk.shot_saved.is_connected(_on_keeper_saved_audio):
			blue_gk.shot_saved.connect(_on_keeper_saved_audio)
		if not blue_gk.dive_landed.is_connected(_on_keeper_dive_landed):
			blue_gk.dive_landed.connect(_on_keeper_dive_landed)

	var ai_agents: Array[FieldPlayerAI] = _match_manager.get_field_ai_list()
	for ai_agent: FieldPlayerAI in ai_agents:
		if ai_agent != null:
			if not ai_agent.ball_passed.is_connected(_on_ai_passed_audio):
				ai_agent.ball_passed.connect(_on_ai_passed_audio)
			if not ai_agent.ball_shot.is_connected(_on_ai_shot_audio):
				ai_agent.ball_shot.connect(_on_ai_shot_audio)


func _on_keeper_dive_landed(_keeper_team: String, landing_pos: Vector3, impact_vel: Vector3) -> void:
	if _kick_impact_vfx != null:
		_kick_impact_vfx.play_slide_turf_spray(landing_pos, impact_vel)
		if _weather_manager != null and _weather_manager.is_raining():
			_kick_impact_vfx.play_water_splash(landing_pos, impact_vel, 0.96)
	if _audio_manager != null and _audio_manager.has_method("play_tackle_thud"):
		_audio_manager.call("play_tackle_thud", landing_pos)


func _on_match_hud_shot_profile_changed(profile_name: String) -> void:
	if _match_hud == null:
		return
	if profile_name == "FINESSE":
		_match_hud.set_active_shot_tag("COLOCADO", Color(0.10, 0.66, 0.44, 0.95))
	elif profile_name == "POWER":
		_match_hud.set_active_shot_tag("POTENTE", Color(0.92, 0.26, 0.10, 0.96))
	elif profile_name == "STANDARD":
		_match_hud.set_active_shot_tag("")


func _on_match_hud_aerial_window_changed(mode_name: String, _h: float = 0.0, _d: float = 0.0) -> void:
	if _match_hud == null:
		return
	if mode_name == "CHILENA":
		_match_hud.set_active_shot_tag("CHILENA", Color(0.94, 0.66, 0.08, 0.96))
	elif mode_name == "CABEZA":
		_match_hud.set_active_shot_tag("CABEZA", Color(0.96, 0.42, 0.18, 0.96))
	elif mode_name == "VOLEA":
		_match_hud.set_active_shot_tag("VOLEA", Color(0.08, 0.64, 0.88, 0.96))
	else:
		_match_hud.set_active_shot_tag("")


func _refresh_skill_move_feedback() -> void:
	## Phase 6 (Sprint 17): keeps both touch HUDs in sync with skill cooldown + stamina state.
	var ratio: float = 1.0
	if _skill_move_controller != null:
		ratio = _skill_move_controller.get_cooldown_ratio()
	var can_use: bool = ratio >= 1.0 and (_player == null or not _player.is_stamina_exhausted())
	if _hud != null:
		_hud.update_skill_feedback(can_use, ratio)
	if _touch_hud_mobile != null:
		_touch_hud_mobile.update_skill_feedback(can_use, ratio)


func _on_skill_cooldown_changed(_ratio: float) -> void:
	_refresh_skill_move_feedback()


func _on_skill_move_executed(move_name: String, _world_pos: Vector3, _exit_dir: Vector3) -> void:
	# Phase 6 (Sprint 17): FC 27 broadcast skill-move tag on the player card + crisp HUD accent flash.
	if _match_hud != null:
		var tag: String = "REGATE"
		var tag_col: Color = Color(0.16, 0.78, 0.98, 0.96)
		if move_name == "STEPOVER":
			tag = "BICICLETA"
		elif move_name == "ROULETTE":
			tag = "ROULETTE"
			tag_col = Color(0.94, 0.66, 0.08, 0.96)
		elif move_name == "ELASTICO":
			tag = "ELÁSTICO"
			tag_col = Color(0.42, 0.96, 0.62, 0.96)
		_match_hud.set_active_shot_tag(tag, tag_col)
	if _hud != null:
		_hud.flash_skill_move_success()
	if _touch_hud_mobile != null:
		_touch_hud_mobile.flash_skill_move_success()


func _on_celebration_started(scoring_team: String) -> void:
	# Phase 6 (Sprint 17): lock the broadcast close-up onto the celebrating scorer.
	if _celebration_camera_director == null or _match_manager == null:
		return
	if not _match_manager.celebration_camera_enabled:
		return
	var celebrant: Node3D = null
	if scoring_team == "RED":
		celebrant = _match_manager.get_red_presser()
	else:
		celebrant = _player
	if celebrant == null:
		celebrant = _player
	if celebrant == null:
		return
	var dur: float = _match_manager.pre_replay_celebration_sec
	if not _match_manager.instant_replay_enabled:
		dur = _match_manager.celebration_duration_sec
	_celebration_camera_director.start_celebration_focus(celebrant, dur)
	if _audio_director != null:
		_audio_director.notify_celebration_peak(dur)


func _on_kickoff_reset_completed() -> void:
	# Non-replay goal flow: the celebration close-up must end with the kickoff reset.
	if _celebration_camera_director != null:
		_celebration_camera_director.stop_celebration_focus()


func _on_broadcast_intro_finished(_skipped: bool) -> void:
	if _match_manager != null and _match_manager.get_mode() == "MATCH_3V3":
		if _match_manager.has_method("set_intro_hold"):
			_match_manager.call("set_intro_hold", false)
		if _player != null:
			_player.set_controls_locked(false)
		if _match_hud != null:
			_match_hud.show_event_banner("¡SAQUE INICIAL!", "PARTIDO 3v3", Color(1.0, 0.86, 0.22, 1.0))
	if _audio_director != null:
		_audio_director.set_duck_mode("LIVE")
	_refresh_touch_hud_visibility()


func _on_user_pass_executed(launch_vel: Vector3, pos: Vector3) -> void:
	if _instant_replay != null and _player != null and _player.get_animator() != null:
		_instant_replay.mark_kick_moment(_player.get_instance_id(), _player.get_animator().get_last_kick_clip())
	if _audio_director != null:
		_audio_director.play_dry_pass(pos, 0.34)
	elif _audio_manager != null:
		_audio_manager.play_ball_kick(pos, 0.34, 0.0, false)
	if _kick_impact_vfx != null and _weather_manager != null and _weather_manager.is_raining():
		_kick_impact_vfx.play_water_splash(pos, launch_vel, 0.72)


func _on_hud_shoot_pressed() -> void:
	if _penalty_controller != null and _penalty_controller.is_penalty_active():
		_penalty_controller.on_touch_shoot_pressed()
		return
	if _set_piece_manager != null and _set_piece_manager.is_set_piece_active():
		_set_piece_manager.on_touch_set_piece_charge_pressed()
		return
	if _shot_controller != null:
		_shot_controller.on_touch_shoot_pressed()


func _on_hud_shoot_released() -> void:
	if _penalty_controller != null and _penalty_controller.is_penalty_active():
		_penalty_controller.on_touch_shoot_released()
		return
	if _set_piece_manager != null and _set_piece_manager.is_set_piece_active():
		_set_piece_manager.on_touch_set_piece_charge_released()
		return
	if _shot_controller != null:
		_shot_controller.on_touch_shoot_released()


func _on_touch_set_piece_adjust_pressed() -> void:
	if _set_piece_manager != null and _set_piece_manager.is_set_piece_active():
		var preset_txt: String = _set_piece_manager.cycle_set_piece_curve_and_height()
		if _match_hud != null and not preset_txt.is_empty():
			_match_hud.show_event_banner("EFECTO / ALTURA", preset_txt, Color(0.32, 0.90, 1.0, 1.0))
	elif _shot_controller != null:
		var next_h: float = fposmod(_shot_controller.get_height_ratio() + 0.25, 1.0)
		_shot_controller.set_height_ratio(next_h)


func _on_touch_set_piece_charge_pressed() -> void:
	if _penalty_controller != null and _penalty_controller.is_penalty_active():
		_penalty_controller.on_touch_shoot_pressed()
		return
	if _set_piece_manager != null and _set_piece_manager.is_set_piece_active():
		_set_piece_manager.on_touch_set_piece_charge_pressed()
		return
	if _shot_controller != null:
		_shot_controller.on_touch_shoot_pressed()


func _on_touch_set_piece_charge_released() -> void:
	if _penalty_controller != null and _penalty_controller.is_penalty_active():
		_penalty_controller.on_touch_shoot_released()
		return
	if _set_piece_manager != null and _set_piece_manager.is_set_piece_active():
		_set_piece_manager.on_touch_set_piece_charge_released()
		return
	if _shot_controller != null:
		_shot_controller.on_touch_shoot_released()


func _on_menu_weather_changed(weather_id: String) -> void:
	if _weather_manager != null:
		_weather_manager.set_weather(weather_id)


func _on_menu_camera_changed(camera_mode: String) -> void:
	if _camera != null and _camera.get_camera_mode_name() != camera_mode:
		_camera.toggle_camera_mode()


func _on_menu_graphics_changed(preset_mode: String) -> void:
	if _graphics_quality != null:
		_graphics_quality.set_quality_preset(preset_mode)


func _on_menu_touch_changed(touch_mode: String) -> void:
	if _touch_hud_mobile != null:
		_touch_hud_mobile.set_touch_setting_mode(touch_mode)
	_refresh_touch_hud_visibility()


func _on_menu_volume_changed(volume_linear: float) -> void:
	if _audio_director != null:
		_audio_director.set_master_volume(volume_linear)


func _on_pause_resume_pressed() -> void:
	if _main_menu_ctrl != null:
		_main_menu_ctrl.set_paused(false)


func _on_pause_toggle_camera_pressed() -> void:
	if _camera != null:
		_camera.toggle_camera_mode()


func _on_pause_restart_pressed() -> void:
	if _main_menu_ctrl != null:
		_main_menu_ctrl.set_paused(false)
	_on_rematch_pressed()


func _on_pause_main_menu_pressed() -> void:
	if _main_menu_ctrl != null:
		_main_menu_ctrl.set_paused(false)
	enter_main_menu()


func _on_pause_state_changed(is_paused: bool) -> void:
	if _audio_director != null:
		if is_paused:
			_audio_director.set_duck_mode("PAUSE")
		elif _instant_replay != null and _instant_replay.is_replaying():
			_audio_director.set_duck_mode("REPLAY")
		elif _summary_overlay != null and _summary_overlay.is_summary_visible():
			_audio_director.set_duck_mode("SUMMARY")
		elif _match_manager != null and _match_manager.get_mode() == "MENU":
			_audio_director.set_duck_mode("MENU")
		else:
			_audio_director.set_duck_mode("LIVE")
	_refresh_touch_hud_visibility()


func _on_rematch_pressed() -> void:
	if _summary_overlay != null:
		_summary_overlay.hide_summary()
	if _match_hud != null:
		_match_hud.set_external_summary_visible(false)
	var last_m: String = _match_manager.get_last_playable_mode() if _match_manager != null else "MATCH_3V3"
	if last_m == "PENALTY_SHOOTOUT":
		start_penalty_shootout()
	elif last_m == "FREE_KICK_PRACTICE":
		start_free_kick_practice()
	else:
		start_match_3v3()


func _on_penalty_keeper_dive_pressed(side_sign: float) -> void:
	if _penalty_controller != null:
		_penalty_controller.choose_keeper_dive(side_sign)


func _on_user_tackle_fouled_opponent(
	tackler: PlayerController,
	victim: FieldPlayerAI,
	hit_ball_first: bool,
	tackle_dir: Vector3,
	contact_pos: Vector3,
	is_slide: bool
) -> void:
	if _match_manager == null or _match_manager.get_mode() != "MATCH_3V3" or _match_manager.get_phase() != "PLAYING":
		return
	var ref: RefereeAI = _match_manager.get_referee()
	if ref == null or victim == null:
		return
	ref.evaluate_tackle_foul(
		"BLUE",
		tackler.get_jersey_number(),
		tackler,
		victim.team_id,
		victim,
		hit_ball_first,
		tackle_dir,
		victim.get_facing_direction(),
		contact_pos,
		is_slide,
		true
	)


func _on_ai_tackle_fouled_opponent(
	tackler: FieldPlayerAI,
	victim: Node3D,
	hit_ball_first: bool,
	tackle_dir: Vector3,
	contact_pos: Vector3,
	is_slide: bool
) -> void:
	if _match_manager == null or _match_manager.get_mode() != "MATCH_3V3" or _match_manager.get_phase() != "PLAYING":
		return
	var ref: RefereeAI = _match_manager.get_referee()
	if ref == null or victim == null:
		return
	var victim_team: String = "RED" if tackler.team_id == "BLUE" else "BLUE"
	var victim_face: Vector3 = Vector3.FORWARD
	if victim is PlayerController:
		victim_team = "BLUE"
		victim_face = (victim as PlayerController).get_facing_direction()
	elif victim is FieldPlayerAI:
		victim_team = (victim as FieldPlayerAI).team_id
		victim_face = (victim as FieldPlayerAI).get_facing_direction()
	ref.evaluate_tackle_foul(
		tackler.team_id,
		tackler.get_jersey_number(),
		tackler,
		victim_team,
		victim,
		hit_ball_first,
		tackle_dir,
		victim_face,
		contact_pos,
		is_slide,
		true
	)


func _on_referee_card_issued(card_type: String, offender_team: String, offender_number: int, reason_text: String) -> void:
	if _match_hud != null:
		_match_hud.show_card_plate(card_type, offender_team, offender_number, reason_text)
	if _audio_director != null:
		_audio_director.notify_foul_or_card("card_%s" % card_type)


func _on_referee_advantage_started(benefiting_team: String, _foul_position: Vector3) -> void:
	if _match_hud != null:
		var team_sub: String = "AZUL FC SIGUE" if benefiting_team == "BLUE" else "ROJO FC SIGUE"
		_match_hud.show_event_banner("LEY DE LA VENTAJA", team_sub, Color(0.28, 0.96, 0.56, 1.0))


func _on_referee_foul_called(
	fouled_team: String,
	foul_position: Vector3,
	is_penalty: bool,
	card_type: String,
	offender_team: String,
	offender_number: int
) -> void:
	if _audio_director != null:
		_audio_director.notify_foul_or_card("penalty" if is_penalty else "foul")
	if _match_manager != null:
		_match_manager.on_foul_called(fouled_team, foul_position, is_penalty, card_type, offender_team, offender_number)


func _on_set_piece_started(piece_type: String, _kicking_team: String, _ball_pos: Vector3) -> void:
	if _match_manager != null:
		_match_manager.notify_set_piece_started(piece_type)
	if _audio_director != null:
		_audio_director.notify_set_piece_tension(piece_type)
	_refresh_touch_hud_visibility()


func _on_set_piece_executed(piece_type: String, kicking_team: String, launch_vel: Vector3) -> void:
	if _match_manager != null:
		_match_manager.notify_set_piece_executed(piece_type, kicking_team)
	if _kick_impact_vfx != null and _ball != null:
		_kick_impact_vfx.play_impact(_ball.global_position, launch_vel, 0.82)
	if piece_type == "FREE_KICK" and _ball_trail != null:
		_ball_trail.trigger_finesse_trail(1.30)


func _on_set_piece_finished(piece_type: String) -> void:
	if _match_manager != null:
		_match_manager.notify_set_piece_finished(piece_type)
	_refresh_touch_hud_visibility()


func _on_penalty_started(is_shootout: bool, _kicking_team: String, player_is_keeper: bool) -> void:
	if _match_manager != null:
		_match_manager.notify_penalty_started()
	if _audio_director != null:
		_audio_director.notify_set_piece_tension("PENALTY")
	if _match_hud != null:
		_match_hud.set_shootout_board_visible(is_shootout)
		_match_hud.set_penalty_hud_state(true, player_is_keeper)
	if _hud != null:
		_hud.hide_goal_banner()
		_hud.set_hud_visible(false)
	_refresh_touch_hud_visibility()


func _on_penalty_aim_updated(_reticle_norm: Vector2, power_ratio: float, is_charging: bool) -> void:
	if _match_hud != null:
		_match_hud.update_penalty_meter(power_ratio, is_charging)
	if _touch_hud_mobile != null:
		_touch_hud_mobile.update_charge_progress(power_ratio, is_charging)


func _on_penalty_resolved(kicking_team: String, scored: bool, outcome_label: String) -> void:
	if _match_hud != null:
		_match_hud.set_penalty_hud_state(false, false)
		if _match_manager != null and _match_manager.get_mode() == "PENALTY_SHOOTOUT":
			var accent: Color = Color(0.24, 0.96, 0.56, 1.0) if scored else Color(1.0, 0.34, 0.30, 1.0)
			var sub: String = "AZUL FC" if kicking_team == "BLUE" else "ROJO FC"
			_match_hud.show_event_banner(outcome_label, sub, accent)
	if _match_manager != null:
		_match_manager.notify_penalty_resolved(scored)
	if _hud != null and _match_manager != null and _match_manager.get_mode() == "MATCH_3V3" and not scored:
		_hud.set_hud_visible(true)
	_refresh_touch_hud_visibility()


func _on_shootout_score_updated(blue_results: Array[int], red_results: Array[int], round_num: int, turn_hint: String) -> void:
	if _match_hud != null:
		_match_hud.set_shootout_board_visible(true)
		_match_hud.update_shootout_board(blue_results, red_results, round_num, turn_hint)


func _on_shootout_finished(blue_goals: int, red_goals: int, blue_results: Array[int], red_results: Array[int]) -> void:
	if _audio_manager != null:
		_audio_manager.play_referee_whistle("fulltime")
	if _audio_director != null:
		_audio_director.set_duck_mode("SUMMARY")
	if _hud != null:
		_hud.set_hud_visible(false)
	if _main_menu_ctrl != null:
		_main_menu_ctrl.set_pause_button_allowed(false)
	var b_parts: PackedStringArray = PackedStringArray()
	for v: int in blue_results:
		b_parts.append("●" if v == 1 else "○")
	var r_parts: PackedStringArray = PackedStringArray()
	for v: int in red_results:
		r_parts.append("●" if v == 1 else "○")
	var stats: Dictionary = {
		"is_shootout": true,
		"blue_dots": " ".join(b_parts),
		"red_dots": " ".join(r_parts),
		"blue_possession_pct": 50,
		"red_possession_pct": 50,
		"blue_shots": blue_results.size(),
		"red_shots": red_results.size(),
		"blue_passes": 0,
		"red_passes": 0,
		"blue_fouls": 0,
		"red_fouls": 0,
	}
	if _match_hud != null:
		_match_hud.show_full_time(blue_goals, red_goals, stats)
	if _summary_overlay != null:
		_summary_overlay.show_summary(blue_goals, red_goals, stats)
	_refresh_touch_hud_visibility()


func _on_ball_ground_bounced(world_pos: Vector3, impact_speed: float, motion_dir: Vector3) -> void:
	if _kick_impact_vfx != null and _weather_manager != null and _weather_manager.is_raining():
		var inten: float = clampf(impact_speed / 12.0, 0.35, 1.0)
		_kick_impact_vfx.play_water_splash(world_pos, motion_dir * impact_speed, inten)


func _on_knee_slide_spray(world_pos: Vector3, slide_vel: Vector3) -> void:
	if _kick_impact_vfx == null:
		return
	_kick_impact_vfx.play_slide_turf_spray(world_pos, slide_vel)
	if _weather_manager != null and _weather_manager.is_raining():
		_kick_impact_vfx.play_water_splash(world_pos, slide_vel, 0.92)


func _on_ai_slide_tackle_requested(tackler: FieldPlayerAI, start_pos: Vector3, end_pos: Vector3, dir_xz: Vector3) -> void:
	if _tackle_controller != null:
		var actor_label: String = "%s_%d" % [tackler.team_id, tackler.get_jersey_number()]
		_tackle_controller.notify_ai_slide_tackle(actor_label, start_pos, end_pos, dir_xz)
	if _kick_impact_vfx != null and _weather_manager != null and _weather_manager.is_raining():
		_kick_impact_vfx.play_water_splash(start_pos, dir_xz * 8.5, 0.95)


func _on_ai_tackle_intercept_reported(tackler: FieldPlayerAI, tackle_type: String, ball_pos: Vector3) -> void:
	if _tackle_controller != null:
		var actor_label: String = "%s_%d" % [tackler.team_id, tackler.get_jersey_number()]
		_tackle_controller.notify_ai_tackle_intercept(tackle_type, actor_label, ball_pos)


func _on_keeper_saved_audio(keeper_team: String, save_position: Vector3, _deflection_velocity: Vector3) -> void:
	if _audio_manager != null:
		_audio_manager.play_glove_save(save_position, keeper_team)


func _on_ai_passed_audio(_passer: FieldPlayerAI, is_aerial_cross: bool, vel: Vector3) -> void:
	if _ball != null:
		if _audio_director != null and not is_aerial_cross:
			_audio_director.play_dry_pass(_ball.global_position, 0.30)
		elif _audio_manager != null:
			_audio_manager.play_ball_kick(_ball.global_position, 0.42 if is_aerial_cross else 0.30, 14.0 if is_aerial_cross else 0.0, is_aerial_cross)
		if _kick_impact_vfx != null and _weather_manager != null and _weather_manager.is_raining():
			_kick_impact_vfx.play_water_splash(_ball.global_position, vel, 0.65)


func _on_ai_shot_audio(_shooter: FieldPlayerAI, vel: Vector3) -> void:
	if _ball != null:
		if _audio_manager != null:
			_audio_manager.play_ball_kick(_ball.global_position, 0.78, 14.0, false)
		if _kick_impact_vfx != null and _weather_manager != null and _weather_manager.is_raining():
			_kick_impact_vfx.play_water_splash(_ball.global_position, vel, 0.90)


func _process(delta: float) -> void:
	if _last_goal_style_timer > 0.0:
		_last_goal_style_timer = maxf(0.0, _last_goal_style_timer - delta)
		if _last_goal_style_timer <= 0.0:
			_last_goal_style_tag = ""


func _physics_process(_delta: float) -> void:
	if _player != null and _match_manager != null:
		if _instant_replay != null and _instant_replay.is_replaying():
			return
		var is_match: bool = (_match_manager.get_mode() == "MATCH_3V3")
		var in_defense: bool = _match_manager.is_user_in_defense_phase()
		var has_ball: bool = _player.is_dribbling() or _player.is_performing_skill_move()
		if _hud != null:
			_hud.set_tactical_context(in_defense, has_ball, is_match)

		# Update EA FC Mobile contextual touch cluster (ATTACK / DEFENSE / SET_PIECE) & charge ring
		if _touch_hud_mobile != null:
			var in_set_piece: bool = (
				(_set_piece_manager != null and _set_piece_manager.is_set_piece_active())
				or (_penalty_controller != null and _penalty_controller.is_penalty_active())
			)
			if in_set_piece:
				_touch_hud_mobile.set_context("SET_PIECE")
			elif in_defense:
				_touch_hud_mobile.set_context("DEFENSE")
			else:
				_touch_hud_mobile.set_context("ATTACK")

			if _shot_controller != null and _shot_controller.is_charging():
				_touch_hud_mobile.update_charge_progress(_shot_controller.get_power_ratio(), true)
			elif _penalty_controller == null or not _penalty_controller.is_penalty_active():
				_touch_hud_mobile.update_charge_progress(0.0, false)


func _connect_goal_triggers() -> Array[GoalNetDamper]:
	var dampers: Array[GoalNetDamper] = []
	var triggers: Array[Node] = get_tree().get_nodes_in_group("goal_trigger")
	for node: Node in triggers:
		if node is GoalNetDamper:
			var damper: GoalNetDamper = node as GoalNetDamper
			dampers.append(damper)
			if not damper.goal_scored.is_connected(_on_goal_scored):
				damper.goal_scored.connect(_on_goal_scored)
			if not damper.net_impacted.is_connected(_on_net_impacted):
				damper.net_impacted.connect(_on_net_impacted)
	return dampers


func _refresh_touch_hud_visibility() -> void:
	var mode_name: String = _match_manager.get_mode() if _match_manager != null else "MENU"
	var in_menu: bool = (mode_name == "MENU") or (_main_menu_ctrl != null and _main_menu_ctrl.is_menu_visible())
	var paused: bool = (_main_menu_ctrl != null and _main_menu_ctrl.is_paused())
	var summary_on: bool = (_summary_overlay != null and _summary_overlay.is_summary_visible())
	var intro_on: bool = (_intro_director != null and _intro_director.is_intro_active())
	var replay_on: bool = (_instant_replay != null and _instant_replay.is_replaying())
	var gameplay_live: bool = (not in_menu and not paused and not summary_on and not intro_on and not replay_on)

	if _touch_hud_mobile != null:
		_touch_hud_mobile.set_gameplay_visible(gameplay_live)

	# Keep desktop broadcast ultra-clean without duplicate legacy touch circles during Match 3v3 / Shootout
	if _hud != null:
		var use_legacy_touch: bool = (mode_name == "FREE_TRAINING") and (_touch_hud_mobile == null or not _touch_hud_mobile.is_touch_hud_active())
		_hud.set_legacy_touch_widgets_visible(use_legacy_touch)


func _on_match_mode_changed(mode_name: String) -> void:
	# Phase 6 (Sprint 17): never carry a celebration close-up across a mode change.
	if _celebration_camera_director != null and _celebration_camera_director.is_celebration_camera_active():
		_celebration_camera_director.stop_celebration_focus()
	if _summary_overlay != null:
		_summary_overlay.hide_summary()
	if _main_menu_ctrl != null:
		_main_menu_ctrl.set_menu_visible(mode_name == "MENU")
		_main_menu_ctrl.set_pause_button_allowed(mode_name != "MENU")
	if _match_hud != null:
		_match_hud.on_mode_changed(mode_name)
	if _hud != null:
		_hud.hide_goal_banner()
		_hud.set_hud_visible(mode_name != "MENU" and mode_name != "PENALTY_SHOOTOUT")
		_hud.set_match_mode_layout(mode_name == "MATCH_3V3")
	if _audio_director != null:
		_audio_director.set_duck_mode("MENU" if mode_name == "MENU" else "LIVE")
	if _instant_replay != null:
		var rec_on: bool = (mode_name == "MATCH_3V3" or mode_name == "PENALTY_SHOOTOUT")
		_instant_replay.set_recording_enabled(rec_on)
		if not rec_on:
			_instant_replay.clear_buffer()
	_refresh_touch_hud_visibility()


func _on_match_event_banner(title: String, subtitle: String, accent_color: Color) -> void:
	if _hud != null:
		_hud.hide_goal_banner()
	if _match_hud != null:
		_match_hud.show_event_banner(title, subtitle, accent_color)


func _on_match_ended(blue_score: int, red_score: int, stats: Dictionary) -> void:
	if _hud != null:
		_hud.set_hud_visible(false)
	if _main_menu_ctrl != null:
		_main_menu_ctrl.set_pause_button_allowed(false)
	if _audio_director != null:
		_audio_director.set_duck_mode("SUMMARY")
	if _match_hud != null:
		_match_hud.show_full_time(blue_score, red_score, stats)
	if _summary_overlay != null:
		_summary_overlay.show_summary(blue_score, red_score, stats)
	_refresh_touch_hud_visibility()


func _on_instant_replay_requested(goal_id: String, impact_pos: Vector3) -> void:
	# Phase 6 (Sprint 17): hand the celebration close-up over to the FC REPLAY camera cleanly.
	if _celebration_camera_director != null:
		_celebration_camera_director.stop_celebration_focus()
	if _instant_replay == null:
		if _match_manager != null:
			_match_manager.notify_instant_replay_finished()
		return
	var started: bool = _instant_replay.start_goal_replay(
		goal_id,
		impact_pos,
		-1.0,
		-1.0,
		_qa_replay_max_wall_sec,
		_qa_replay_lead_override_sec
	)
	if not started and _match_manager != null:
		_match_manager.notify_instant_replay_finished()


func _on_replay_wipe_started(direction: String) -> void:
	if _match_hud != null:
		_match_hud.play_replay_wipe(direction)
	if direction == "IN":
		if _audio_director != null:
			_audio_director.set_duck_mode("REPLAY")
		if _hud != null:
			_hud.hide_goal_banner()
			_hud.set_hud_visible(false)
		_refresh_touch_hud_visibility()


func _on_replay_started(speed_scale: float, _clip_duration_sec: float) -> void:
	if _audio_director != null:
		_audio_director.set_duck_mode("REPLAY")
	if _hud != null:
		_hud.hide_goal_banner()
		_hud.set_hud_visible(false)
	if _match_hud != null:
		_match_hud.set_replay_overlay_visible(true, speed_scale)
	_refresh_touch_hud_visibility()


func _on_replay_finished(_skipped: bool) -> void:
	if _match_hud != null:
		_match_hud.set_replay_overlay_visible(false)
		# Phase 4: FC broadcast lower-third leaves with the replay frame.
		_match_hud.hide_goal_banner()
	if _audio_director != null:
		_audio_director.set_duck_mode("LIVE")
	if _hud != null and _match_manager != null:
		_hud.set_hud_visible(_match_manager.get_mode() != "MENU" and _match_manager.get_mode() != "PENALTY_SHOOTOUT")
	if _match_manager != null:
		_match_manager.notify_instant_replay_finished()
	_refresh_touch_hud_visibility()


func set_qa_replay_timing_override(lead_before_goal_sec: float, max_wall_sec: float = 0.0) -> void:
	_qa_replay_lead_override_sec = lead_before_goal_sec
	_qa_replay_max_wall_sec = max_wall_sec


func start_match_3v3(skip_kickoff_freeze: bool = false) -> void:
	if _summary_overlay != null:
		_summary_overlay.hide_summary()
	if _turf_scuff_manager != null:
		_turf_scuff_manager.clear_all_scuffs()
	if _instant_replay != null:
		_instant_replay.clear_buffer()
	if _match_manager != null:
		_match_manager.set_out_of_bounds_enabled(true)
		_match_manager.start_match_3v3(skip_kickoff_freeze)
	if not skip_kickoff_freeze and _intro_director != null:
		start_broadcast_intro(2.5)
	_refresh_touch_hud_visibility()


func start_free_kick_practice() -> void:
	if _intro_director != null and _intro_director.is_intro_active():
		_intro_director.skip_intro()
	if _summary_overlay != null:
		_summary_overlay.hide_summary()
	if _turf_scuff_manager != null:
		_turf_scuff_manager.clear_all_scuffs()
	if _instant_replay != null:
		_instant_replay.clear_buffer()
	if _match_manager != null:
		_match_manager.set_out_of_bounds_enabled(false)
		_match_manager.start_match_3v3(true)
		_match_manager.set_last_playable_mode("FREE_KICK_PRACTICE")
	if _set_piece_manager != null:
		_set_piece_manager.start_free_kick("BLUE", Vector3(-4.2, 0.0, -23.5), 3)
	if _match_hud != null:
		_match_hud.show_event_banner("PRÁCTICA TIRO LIBRE", "CURVA MAGNUS + BARRERA", Color(0.32, 0.88, 1.0, 1.0))
	_refresh_touch_hud_visibility()


func start_penalty_shootout(seed_blue: Array[int] = [], seed_red: Array[int] = []) -> void:
	if _intro_director != null and _intro_director.is_intro_active():
		_intro_director.skip_intro()
	if _summary_overlay != null:
		_summary_overlay.hide_summary()
	if _turf_scuff_manager != null:
		_turf_scuff_manager.clear_all_scuffs()
	if _instant_replay != null:
		_instant_replay.clear_buffer()
	if _match_manager != null:
		_match_manager.start_penalty_shootout(seed_blue, seed_red)
	_refresh_touch_hud_visibility()


func start_broadcast_intro(duration_sec: float = 2.4) -> void:
	if _intro_director == null:
		return
	if _match_manager != null and _match_manager.has_method("set_intro_hold"):
		_match_manager.call("set_intro_hold", true)
	if _player != null:
		_player.set_controls_locked(true)
	_intro_director.start_intro(duration_sec)
	_refresh_touch_hud_visibility()


func get_intro_director() -> MatchIntroDirector:
	return _intro_director


func get_celebration_camera_director() -> CelebrationCameraDirector:
	return _celebration_camera_director


func start_free_training() -> void:
	if _intro_director != null and _intro_director.is_intro_active():
		_intro_director.skip_intro()
	if _summary_overlay != null:
		_summary_overlay.hide_summary()
	if _turf_scuff_manager != null:
		_turf_scuff_manager.clear_all_scuffs()
	if _match_manager != null:
		_match_manager.start_free_training()
	_refresh_touch_hud_visibility()


func enter_main_menu() -> void:
	if _intro_director != null and _intro_director.is_intro_active():
		_intro_director.skip_intro()
	if _summary_overlay != null:
		_summary_overlay.hide_summary()
	if _match_manager != null:
		_match_manager.enter_main_menu()
	_refresh_touch_hud_visibility()


func _on_shot_executed_vfx(power_ratio: float, launch_velocity: Vector3, spin_vector: Vector3, impact_position: Vector3) -> void:
	if _instant_replay != null and _player != null and _player.get_animator() != null:
		_instant_replay.mark_kick_moment(_player.get_instance_id(), _player.get_animator().get_last_kick_clip())
	if _kick_impact_vfx != null:
		_kick_impact_vfx.play_impact(impact_position, launch_velocity, power_ratio)
	if _match_hud != null:
		# Phase 4: screen-edge strike flash on powerful shots (>= 75% power).
		_match_hud.trigger_strike_flash(power_ratio)
	if _audio_manager != null:
		_audio_manager.play_ball_kick(impact_position, power_ratio, spin_vector.length(), false)
	if _match_manager != null:
		_match_manager.on_user_shot_fired()


func _on_shot_executed_typed(
	profile_name: String,
	power_ratio: float,
	_launch_velocity: Vector3,
	_spin_vector: Vector3,
	_impact_position: Vector3
) -> void:
	if profile_name == "POWER":
		_last_goal_style_tag = "DISPARO POTENTE"
		_last_goal_style_timer = 4.5
		if _ball_trail != null:
			_ball_trail.trigger_power_shot_boost(1.45)
			_ball_trail.trigger_knuckleball_shimmer(1.25)
		if _camera != null:
			_camera.on_shot_profile_fired("POWER", power_ratio)
	elif profile_name == "FINESSE":
		_last_goal_style_tag = "TIRO COLOCADO"
		_last_goal_style_timer = 4.5
		if _ball_trail != null:
			_ball_trail.trigger_finesse_trail(1.25)
	else:
		_last_goal_style_tag = ""
		_last_goal_style_timer = 0.0


func _on_aerial_strike_connected(
	mode_name: String,
	impact_position: Vector3,
	launch_velocity: Vector3,
	spin_vector: Vector3,
	_contact_height: float
) -> void:
	if _instant_replay != null and _player != null and _player.get_animator() != null:
		_instant_replay.mark_kick_moment(_player.get_instance_id(), _player.get_animator().get_last_kick_clip())
	_last_goal_style_tag = mode_name
	_last_goal_style_timer = 5.5
	if _aerial_shockwave_vfx != null:
		_aerial_shockwave_vfx.play_aerial_impact(mode_name, impact_position, launch_velocity, _last_aerial_quality_mult)
	if _ball_trail != null:
		_ball_trail.trigger_aerial_boost(1.25)
	if _camera != null:
		_camera.on_aerial_kicked(mode_name, _last_aerial_quality_mult, impact_position)
	if _audio_manager != null:
		_audio_manager.play_ball_kick(impact_position, 1.0, spin_vector.length(), true)
	if _match_manager != null:
		_match_manager.on_user_shot_fired()


func _on_aerial_strike_quality(mode_name: String, quality: String, speed_mult: float) -> void:
	_last_aerial_quality = quality
	_last_aerial_quality_mult = speed_mult
	if quality == "PERFECT" and _match_hud != null:
		var mode_label: String = "CABEZA" if mode_name == "CABEZA" else ("CHILENA" if mode_name == "CHILENA" else "VOLEA")
		_match_hud.show_event_banner("¡PERFECTO!", mode_label, Color(1.0, 0.86, 0.12, 1.0))


func _on_restart_triggered_stoppage(
	_restart_type: String,
	_team_id: String,
	_restart_pos: Vector3
) -> void:
	# Phase 4: throw-ins / corners / goal kicks are natural stoppages — book the deferred card.
	var ref_flush: RefereeAI = get_referee()
	if ref_flush != null and ref_flush.has_method("notify_stoppage_reached"):
		ref_flush.notify_stoppage_reached()


func _on_net_impacted(_goal_id: String, impact_position: Vector3, speed_mps: float) -> void:
	if _ball_trail != null:
		_ball_trail.play_net_impact_flash(impact_position)
	if _audio_manager != null:
		_audio_manager.play_net_swish(impact_position, speed_mps)


func _on_goal_scored(goal_id: String, impact_position: Vector3, speed_kmh: float) -> void:
	# Phase 4: a goal is a natural stoppage — flush any yellow deferred from a completed advantage.
	var ref_flush: RefereeAI = get_referee()
	if ref_flush != null and ref_flush.has_method("notify_stoppage_reached"):
		ref_flush.notify_stoppage_reached()
	if _instant_replay != null:
		_instant_replay.mark_goal_moment()

	if _penalty_controller != null and _penalty_controller.is_penalty_active():
		_penalty_controller.notify_goal_scored(goal_id)
		if _match_manager != null and _match_manager.get_mode() == "PENALTY_SHOOTOUT":
			if _audio_director != null:
				_audio_director.notify_goal_scored(goal_id)
			elif _audio_manager != null:
				_audio_manager.play_goal_crowd_roar(goal_id)
			var atm_pen: Array[Node] = get_tree().get_nodes_in_group("stadium_atmosphere")
			for atm_node: Node in atm_pen:
				if atm_node.has_method("trigger_goal_celebration"):
					atm_node.call("trigger_goal_celebration", 2.2)
			goal_scored.emit(goal_id, impact_position, speed_kmh)
			return

	var style_tag: String = _last_goal_style_tag if _last_goal_style_timer > 0.0 else ""
	if _match_hud != null:
		_match_hud.hide_event_banner()
		# Phase 4: FC 27 animated GOAL lower-third, persistent through the Instant Replay.
		_match_hud.show_goal_banner(goal_id, speed_kmh, style_tag)
	if _hud != null:
		_hud.show_goal_banner(goal_id, impact_position, speed_kmh, style_tag)
	if _camera != null:
		_camera.on_goal_scored(goal_id, impact_position, speed_kmh)
	if _audio_director != null:
		_audio_director.notify_goal_scored(goal_id)
	elif _audio_manager != null:
		_audio_manager.play_goal_crowd_roar(goal_id)
	var atm_nodes: Array[Node] = get_tree().get_nodes_in_group("stadium_atmosphere")
	for atm: Node in atm_nodes:
		if atm.has_method("trigger_goal_celebration"):
			# Phase 6 (Sprint 17): synced to the 2.6s pre-replay celebration window.
			atm.call("trigger_goal_celebration", 2.6)
	if _match_manager != null:
		_match_manager.on_goal_scored(goal_id, impact_position)
	goal_scored.emit(goal_id, impact_position, speed_kmh)


func _on_reset_ball_requested() -> void:
	_last_goal_style_tag = ""
	_last_goal_style_timer = 0.0
	if _shot_controller != null:
		_shot_controller.cancel_charge()
	if _ball == null:
		return
	var reset_pos: Vector3 = Vector3(0.0, _ball.get_radius() + 0.04, 0.0)
	if _player != null:
		var fwd: Vector3 = _player.get_facing_direction()
		var candidate: Vector3 = _player.global_position + fwd * 1.45
		candidate.x = clampf(candidate.x, -26.0, 26.0)
		candidate.z = clampf(candidate.z, -40.0, 40.0)
		candidate.y = _ball.get_radius() + 0.04
		reset_pos = candidate
	_ball.reset_ball(reset_pos)


func get_player() -> PlayerController:
	return _player


func get_ball() -> SoccerBall:
	return _ball


func get_camera() -> FollowCamera:
	return _camera


func get_hud() -> TouchControls:
	return _hud


func get_shot_controller() -> ShotController:
	return _shot_controller


func get_aerial_controller() -> AerialController:
	return _aerial_controller


func get_tackle_controller() -> TackleController:
	return _tackle_controller


func get_skill_move_controller() -> SkillMoveController:
	return _skill_move_controller


func get_turf_scuff_manager() -> TurfScuffManager:
	return _turf_scuff_manager


func get_weather_manager() -> WeatherManager:
	return _weather_manager


func get_instant_replay_manager() -> InstantReplayManager:
	return _instant_replay


func get_kick_impact_vfx() -> KickImpactVFX:
	return _kick_impact_vfx


func get_trajectory_arc() -> TrajectoryArc3D:
	return _trajectory_arc


func get_ball_trail() -> BallTrail3D:
	return _ball_trail


func get_aerial_shockwave_vfx() -> AerialShockwaveVFX:
	return _aerial_shockwave_vfx


func get_match_manager() -> MatchManager:
	return _match_manager


func get_match_hud() -> MatchHUD:
	return _match_hud


func get_audio_manager() -> StadiumAudioManager:
	return _audio_manager


func get_referee() -> RefereeAI:
	return _match_manager.get_referee() if _match_manager != null else null


func get_set_piece_manager() -> SetPieceManager:
	return _set_piece_manager


func get_penalty_controller() -> PenaltyController:
	return _penalty_controller


func get_main_menu_controller() -> MainMenuController:
	return _main_menu_ctrl


func get_match_summary_overlay() -> MatchSummaryOverlay:
	return _summary_overlay


func get_touch_controls_hud() -> TouchControlsHUD:
	return _touch_hud_mobile


func get_audio_director() -> StadiumAudioDirector:
	return _audio_director


func get_graphics_quality_manager() -> GraphicsQualityManager:
	return _graphics_quality
