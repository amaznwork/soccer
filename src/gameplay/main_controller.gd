class_name MainController
extends Node3D
## Root gameplay coordinator wiring player, ball, camera, shooting, tackles, skill moves, scuffs, VFX, goals, and hybrid HUD via decoupled signals.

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
@onready var _hud: TouchControls = $TouchControls as TouchControls
@onready var _match_manager: MatchManager = $MatchManager as MatchManager
@onready var _audio_manager: StadiumAudioManager = $StadiumAudioManager as StadiumAudioManager
@onready var _match_hud: MatchHUD = $MatchHUD as MatchHUD

var _last_goal_style_tag: String = ""
var _last_goal_style_timer: float = 0.0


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

	if _skill_move_controller != null:
		_skill_move_controller.set_references(_player, _ball, _audio_manager)

	if _ball_trail != null:
		_ball_trail.set_ball(_ball)
		_ball_trail.set_camera_rig(_camera)

	if _hud != null:
		_hud.set_world_references(_player, _camera)

	# Player -> Camera, HUD, TackleController & SkillMoveController
	if _player != null and _camera != null:
		_player.movement_state_changed.connect(_camera.on_player_movement_state)

	if _player != null and _hud != null:
		_player.movement_state_changed.connect(_hud.on_player_movement_state)
		_player.dribble_state_changed.connect(_hud.on_player_dribble_state)
		_player.stamina_changed.connect(_hud.on_stamina_changed)
		_player.ball_reset_requested.connect(_on_reset_ball_requested)
		_hud.on_stamina_changed(_player.get_stamina_ratio(), _player.is_stamina_exhausted())

	if _player != null and _tackle_controller != null:
		_player.tackle_pressed.connect(_tackle_controller.on_tackle_pressed)
		_player.tackle_released.connect(_tackle_controller.on_tackle_released)

	if _player != null and _skill_move_controller != null:
		_player.skill_move_requested.connect(_skill_move_controller.on_skill_move_pressed)

	# Ball -> Camera & 3D Post Audio
	if _ball != null:
		if _camera != null:
			_ball.kicked.connect(_camera.on_ball_kicked)
		if _audio_manager != null:
			_ball.post_hit.connect(_audio_manager.play_post_clang)

	# ShotController <-> HUD, VFX, Camera & Audio
	if _shot_controller != null:
		if _hud != null:
			_shot_controller.charge_started.connect(_hud.on_shot_charge_started)
			_shot_controller.charge_updated.connect(_hud.on_shot_charge_updated)
			_shot_controller.charge_cancelled.connect(_hud.on_shot_charge_ended)
			_shot_controller.shot_executed.connect(_hud.on_shot_charge_ended)
			_shot_controller.shot_profile_changed.connect(_hud.on_shot_profile_changed)
			_shot_controller.height_changed.connect(_hud.on_height_synced)
			_shot_controller.spin_changed.connect(_hud.on_spin_synced)

			_hud.shoot_charge_pressed.connect(_shot_controller.on_touch_shoot_pressed)
			_hud.shoot_charge_released.connect(_shot_controller.on_touch_shoot_released)
			_hud.height_changed.connect(_shot_controller.set_height_ratio)
			_hud.spin_changed.connect(_shot_controller.set_spin_vector)

			_hud.on_height_synced(_shot_controller.get_height_ratio())
			_hud.on_spin_synced(_shot_controller.get_spin_vector())

		_shot_controller.shot_executed.connect(_on_shot_executed_vfx)
		_shot_controller.shot_executed_typed.connect(_on_shot_executed_typed)

	# Contextual Touch Controls -> TackleController & SkillMoveController
	if _hud != null:
		if _tackle_controller != null:
			_hud.tackle_button_pressed.connect(_tackle_controller.on_tackle_pressed)
			_hud.tackle_button_released.connect(_tackle_controller.on_tackle_released)
		if _skill_move_controller != null:
			_hud.skill_button_pressed.connect(_skill_move_controller.on_skill_move_pressed)

	# AerialController <-> HUD, VFX, Camera & Audio
	if _aerial_controller != null:
		_aerial_controller.aerial_strike_connected.connect(_on_aerial_strike_connected)
		if _hud != null:
			_aerial_controller.aerial_window_changed.connect(_hud.on_aerial_window_changed)
			_hud.aerial_action_pressed.connect(_aerial_controller.on_touch_aerial_pressed)

	# HUD -> Camera & Reset
	if _hud != null and _camera != null:
		_hud.camera_drag_delta.connect(_camera.apply_look_delta)

	if _hud != null:
		_hud.reset_ball_pressed.connect(_on_reset_ball_requested)

	# MatchManager <-> MatchHUD, TouchControls, TackleController, 3v3 Roster & 3D Audio
	if _match_manager != null:
		_match_manager.setup_references(self, _player, _ball, _camera, _shot_controller, _aerial_controller)
		_match_manager.mode_changed.connect(_on_match_mode_changed)
		_match_manager.match_ended.connect(_on_match_ended)
		_match_manager.ai_slide_tackle_requested.connect(_on_ai_slide_tackle_requested)
		_match_manager.ai_tackle_intercept_reported.connect(_on_ai_tackle_intercept_reported)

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
			_match_hud.play_free_training_pressed.connect(start_free_training)
			_match_hud.rematch_pressed.connect(start_match_3v3)
			_match_hud.return_to_menu_pressed.connect(enter_main_menu)

		if _audio_manager != null:
			_match_manager.kickoff_whistle.connect(func() -> void: _audio_manager.play_referee_whistle("kickoff"))
			_match_manager.goal_whistle.connect(func(_team: String) -> void: _audio_manager.play_referee_whistle("goal"))
			_match_manager.fulltime_whistle.connect(func() -> void: _audio_manager.play_referee_whistle("fulltime"))
			_match_manager.user_pass_executed.connect(func(_vel: Vector3, pos: Vector3) -> void:
				_audio_manager.play_ball_kick(pos, 0.34, 0.0, false)
			)

		_connect_roster_audio()

	# Connect stadium goal triggers (GoalNetDamper on Trigger layer)
	_connect_goal_triggers()

	# Open live cinematic Main Menu when launched directly as main scene; keep Free Training when instanced by QA scenes
	var launched_directly: bool = (get_parent() == get_tree().root)
	if _match_manager != null:
		if show_menu_on_launch and launched_directly:
			_match_manager.enter_main_menu()
		else:
			_match_manager.start_free_training()


func _connect_roster_audio() -> void:
	if _match_manager == null or _audio_manager == null:
		return
	var red_gk: GoalkeeperAI = _match_manager.get_red_goalkeeper()
	if red_gk != null and not red_gk.shot_saved.is_connected(_on_keeper_saved_audio):
		red_gk.shot_saved.connect(_on_keeper_saved_audio)
	var blue_gk: GoalkeeperAI = _match_manager.get_blue_goalkeeper()
	if blue_gk != null and not blue_gk.shot_saved.is_connected(_on_keeper_saved_audio):
		blue_gk.shot_saved.connect(_on_keeper_saved_audio)

	var ai_agents: Array[FieldPlayerAI] = [
		_match_manager.get_blue_teammate(),
		_match_manager.get_blue_striker(),
		_match_manager.get_red_presser(),
		_match_manager.get_red_cover(),
		_match_manager.get_red_wing(),
	]
	for ai_agent: FieldPlayerAI in ai_agents:
		if ai_agent != null:
			if not ai_agent.ball_passed.is_connected(_on_ai_passed_audio):
				ai_agent.ball_passed.connect(_on_ai_passed_audio)
			if not ai_agent.ball_shot.is_connected(_on_ai_shot_audio):
				ai_agent.ball_shot.connect(_on_ai_shot_audio)


func _on_ai_slide_tackle_requested(tackler: FieldPlayerAI, start_pos: Vector3, end_pos: Vector3, dir_xz: Vector3) -> void:
	if _tackle_controller != null:
		var actor_label: String = "%s_%d" % [tackler.team_id, tackler.get_jersey_number()]
		_tackle_controller.notify_ai_slide_tackle(actor_label, start_pos, end_pos, dir_xz)


func _on_ai_tackle_intercept_reported(tackler: FieldPlayerAI, tackle_type: String, ball_pos: Vector3) -> void:
	if _tackle_controller != null:
		var actor_label: String = "%s_%d" % [tackler.team_id, tackler.get_jersey_number()]
		_tackle_controller.notify_ai_tackle_intercept(tackle_type, actor_label, ball_pos)


func _on_keeper_saved_audio(keeper_team: String, save_position: Vector3, _deflection_velocity: Vector3) -> void:
	if _audio_manager != null:
		_audio_manager.play_glove_save(save_position, keeper_team)


func _on_ai_passed_audio(_passer: FieldPlayerAI, is_aerial_cross: bool, _vel: Vector3) -> void:
	if _audio_manager != null and _ball != null:
		_audio_manager.play_ball_kick(_ball.global_position, 0.42 if is_aerial_cross else 0.30, 14.0 if is_aerial_cross else 0.0, is_aerial_cross)


func _on_ai_shot_audio(_shooter: FieldPlayerAI, _vel: Vector3) -> void:
	if _audio_manager != null and _ball != null:
		_audio_manager.play_ball_kick(_ball.global_position, 0.78, 14.0, false)


func _process(delta: float) -> void:
	if _last_goal_style_timer > 0.0:
		_last_goal_style_timer = maxf(0.0, _last_goal_style_timer - delta)
		if _last_goal_style_timer <= 0.0:
			_last_goal_style_tag = ""


func _physics_process(_delta: float) -> void:
	if _hud != null and _player != null and _match_manager != null:
		var is_match: bool = (_match_manager.get_mode() == "MATCH_3V3")
		var in_defense: bool = _match_manager.is_user_in_defense_phase()
		var has_ball: bool = _player.is_dribbling() or _player.is_performing_skill_move()
		_hud.set_tactical_context(in_defense, has_ball, is_match)


func _connect_goal_triggers() -> void:
	var triggers: Array[Node] = get_tree().get_nodes_in_group("goal_trigger")
	for node: Node in triggers:
		if node is GoalNetDamper:
			var damper: GoalNetDamper = node as GoalNetDamper
			if not damper.goal_scored.is_connected(_on_goal_scored):
				damper.goal_scored.connect(_on_goal_scored)
			if not damper.net_impacted.is_connected(_on_net_impacted):
				damper.net_impacted.connect(_on_net_impacted)


func _on_match_mode_changed(mode_name: String) -> void:
	if _match_hud != null:
		_match_hud.on_mode_changed(mode_name)
	if _hud != null:
		_hud.hide_goal_banner()
		_hud.set_hud_visible(mode_name != "MENU")
		_hud.set_match_mode_layout(mode_name == "MATCH_3V3")


func _on_match_event_banner(title: String, subtitle: String, accent_color: Color) -> void:
	if _hud != null:
		_hud.hide_goal_banner()
	if _match_hud != null:
		_match_hud.show_event_banner(title, subtitle, accent_color)


func _on_match_ended(blue_score: int, red_score: int, stats: Dictionary) -> void:
	if _hud != null:
		_hud.set_hud_visible(false)
	if _match_hud != null:
		_match_hud.show_full_time(blue_score, red_score, stats)


func start_match_3v3(skip_kickoff_freeze: bool = false) -> void:
	if _turf_scuff_manager != null:
		_turf_scuff_manager.clear_all_scuffs()
	if _match_manager != null:
		_match_manager.start_match_3v3(skip_kickoff_freeze)


func start_free_training() -> void:
	if _turf_scuff_manager != null:
		_turf_scuff_manager.clear_all_scuffs()
	if _match_manager != null:
		_match_manager.start_free_training()


func enter_main_menu() -> void:
	if _match_manager != null:
		_match_manager.enter_main_menu()


func _on_shot_executed_vfx(power_ratio: float, launch_velocity: Vector3, spin_vector: Vector3, impact_position: Vector3) -> void:
	if _kick_impact_vfx != null:
		_kick_impact_vfx.play_impact(impact_position, launch_velocity, power_ratio)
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
	_last_goal_style_tag = mode_name
	_last_goal_style_timer = 5.5
	if _aerial_shockwave_vfx != null:
		_aerial_shockwave_vfx.play_aerial_impact(mode_name, impact_position, launch_velocity)
	if _ball_trail != null:
		_ball_trail.trigger_aerial_boost(1.25)
	if _camera != null:
		_camera.on_aerial_kicked(mode_name, 1.0, impact_position)
	if _audio_manager != null:
		_audio_manager.play_ball_kick(impact_position, 1.0, spin_vector.length(), true)
	if _match_manager != null:
		_match_manager.on_user_shot_fired()


func _on_net_impacted(_goal_id: String, impact_position: Vector3, speed_mps: float) -> void:
	if _ball_trail != null:
		_ball_trail.play_net_impact_flash(impact_position)
	if _audio_manager != null:
		_audio_manager.play_net_swish(impact_position, speed_mps)


func _on_goal_scored(goal_id: String, impact_position: Vector3, speed_kmh: float) -> void:
	var style_tag: String = _last_goal_style_tag if _last_goal_style_timer > 0.0 else ""
	if _match_hud != null:
		_match_hud.hide_event_banner()
	if _hud != null:
		_hud.show_goal_banner(goal_id, impact_position, speed_kmh, style_tag)
	if _camera != null:
		_camera.on_goal_scored(goal_id, impact_position, speed_kmh)
	if _audio_manager != null:
		_audio_manager.play_goal_crowd_roar(goal_id)
	var atm_nodes: Array[Node] = get_tree().get_nodes_in_group("stadium_atmosphere")
	for atm: Node in atm_nodes:
		if atm.has_method("trigger_goal_celebration"):
			atm.call("trigger_goal_celebration", 3.0)
	if _match_manager != null:
		_match_manager.on_goal_scored(goal_id)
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
